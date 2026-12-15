// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {FrozenDependenciesCanonicaliser} from "./FrozenDependenciesCanonicaliser.sol";
import {RAIN_COPYRIGHT_TEXT, RAIN_SPDX_LICENSE_IDENTIFIER} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {
    DeployDeclaration,
    DeploySuite,
    DuplicateDeploySuite,
    NetworkDependency,
    RainDeploySuitesBase
} from "./RainDeploySuitesBase.sol";
import {LibLazyBytes} from "../lib/LibLazyBytes.sol";
import {LibRainDeploy} from "../lib/LibRainDeploy.sol";
import {LibRainDeployConfig} from "../lib/LibRainDeployConfig.sol";
import {LibRainDeploySnapshot, ReleasedLibConfig} from "../lib/LibRainDeploySnapshot.sol";

/// One contract a deploy repo builds into `candidate/`: build-only input, carrying no code.
struct GeneratedContract {
    /// Names its build output and every lib generated for it. For an anchored contract, the contract its
    /// `artifactPath` names.
    string contractName;
    /// Prefix for the constants its alias lib exports, e.g. `CONFIG_REGISTRY`. Empty for no alias lib.
    string constantPrefix;
    /// The suite key its releases are cut under.
    string suite;
    /// `<path>:<Name>`, the artifact the build compiles.
    string artifactPath;
    /// What its code reaches: each address once, the runtime code that MUST be at it, and the networks it is
    /// required on.
    NetworkDependency[] dependencies;
    /// What its mechanism needs.
    bytes mechanismData;
    /// Why no compiler produces its source. Empty for an ordinary contract.
    string unanchorableReason;
}

/// A contract a repo no longer builds, whose released-suites lib is still
/// generated from its frozen record.
struct RetiredContract {
    /// Names its record files and its released-suites lib.
    string contractName;
    /// The suite key and artifact path its released entries are emitted with.
    /// Every other field is read from the record.
    DeploySuite template;
}

/// Thrown when an anchored contract is generated under a name other than the
/// contract its artifact path names, so its pins land in another contract's
/// files.
/// @param contractName The generated name.
/// @param artifactPath Its artifact path.
error GeneratedContractNameNotArtifact(string contractName, string artifactPath);

/// Thrown when two generated or retired contracts share a name, so one file is
/// written for both.
/// @param contractName The shared name.
error DuplicateGeneratedContractName(string contractName);

/// Thrown when two alias libs would export their constants under one prefix.
/// @param constantPrefix The shared prefix.
error DuplicateConstantPrefix(string constantPrefix);

/// Thrown when a generated contract's `artifactPath` is not `<path>.sol:<Name>`, which `vm.getCode` would resolve to
/// whichever same-named artifact comes first.
/// @param contractName The generated contract.
/// @param artifactPath The refused path.
error UnqualifiedGeneratedArtifactPath(string contractName, string artifactPath);

/// Thrown when a generated contract declares an `unanchorableReason` and its `artifactPath` resolves anyway.
/// @param contractName The generated contract.
/// @param artifactPath The artifact id that resolved.
error GeneratedSourceCompiles(string contractName, string artifactPath);

/// Thrown when a generated contract's compiled runtime code exceeds EIP-170.
/// @param contractName The generated contract.
/// @param length Its runtime code length.
error GeneratedRuntimeCodeExceedsEip170(string contractName, uint256 length);

/// @title BuildScript
/// @notice The two entry points of a deploy repo's `script/Build.sol`, concrete
/// here:
///
/// - `run()` regenerates and freezes nothing. This is the one CI runs.
/// - `cutRelease()` regenerates, freezes the rolling snapshots as
///   `<recordRoot()>/<tag>/`, then regenerates the libs from the record that
///   now holds the release being cut.
///
/// Neither is `virtual`, so a repo inheriting this implements the hooks below
/// and has no entry point to cut a release from other than `cutRelease()`.
///
/// The network config is generated here rather than through a hook a repo
/// implements: the facts come out of `LibRainDeploy.supportedNetworkConfigs()`,
/// this package's own catalogue, and which of them are emitted comes out of
/// `supportedNetworks()` — the one hook on the declaration this inherits, which
/// `RainDeployBroadcast` deploys to and the chain id check forks. So a network
/// arrives in a consumer's `foundry.toml` and `.env.example` by a version bump,
/// a repo narrowing the set narrows what it deploys to and what it is verified
/// on by the same answer, and there is no second place to spell either.
///
/// Inheriting the declaration is what makes that one answer: a hook of its own
/// here would be a second statement of the repo's network set, and the config
/// generated from it could cover networks nothing verifies with nothing red.
///
/// `run()` stages those two files rather than writing them, because foundry
/// refuses a cheatcode write to the project root's own `foundry.toml`.
/// `rainix-copy-artifacts` installs what was staged — see `LibRainDeployConfig`.
abstract contract BuildScript is RainDeploySuitesBase, Script {
    /// Rewrite the rolling `candidate/` snapshots from what this repo currently
    /// compiles. Run by `cutRelease()` inside `freeze`, after its guards and
    /// before it copies anything.
    function regenerateSnapshots() internal virtual;

    /// Every contract this repo generates pins for, in the order its libs are
    /// aggregated. Read through `checkedGeneratedContracts`.
    /// @param d The declaration.
    /// @return The generated contracts.
    function generatedContracts(DeployDeclaration memory d) internal view virtual returns (GeneratedContract[] memory);

    /// Contracts this repo no longer builds whose frozen releases stay
    /// declared, in the order they were released. Defaults to none.
    /// @return The retired contracts.
    function retiredContracts() internal view virtual returns (RetiredContract[] memory) {
        return new RetiredContract[](0);
    }

    /// The SPDX licence identifier the generated libs declare. Defaults to
    /// `RAIN_SPDX_LICENSE_IDENTIFIER`, for a repo this org owns.
    /// @return The SPDX licence identifier.
    function libSpdxLicenseIdentifier() internal view virtual returns (string memory) {
        return RAIN_SPDX_LICENSE_IDENTIFIER;
    }

    /// The copyright text the generated libs declare. Defaults to
    /// `RAIN_COPYRIGHT_TEXT`, for a repo this org owns.
    /// @return The copyright text.
    function libCopyrightText() internal view virtual returns (string memory) {
        return RAIN_COPYRIGHT_TEXT;
    }

    /// `generatedContracts(d)`, refusing a repeated suite key, an anchored contract named for another contract, a
    /// name shared with another generated or retired contract, and a non-empty constant prefix shared by two
    /// contracts.
    /// @param d The declaration.
    /// @return The generated contracts.
    function checkedGeneratedContracts(DeployDeclaration memory d) internal view returns (GeneratedContract[] memory) {
        GeneratedContract[] memory generated = generatedContracts(d);
        for (uint256 i = 0; i < generated.length; i++) {
            checkGeneratedArtifact(generated[i]);
            for (uint256 j = i + 1; j < generated.length; j++) {
                if (keccak256(bytes(generated[j].suite)) == keccak256(bytes(generated[i].suite))) {
                    revert DuplicateDeploySuite(generated[i].suite);
                }
                if (keccak256(bytes(generated[j].contractName)) == keccak256(bytes(generated[i].contractName))) {
                    revert DuplicateGeneratedContractName(generated[i].contractName);
                }
                if (
                    bytes(generated[i].constantPrefix).length > 0
                        && keccak256(bytes(generated[j].constantPrefix))
                            == keccak256(bytes(generated[i].constantPrefix))
                ) {
                    revert DuplicateConstantPrefix(generated[i].constantPrefix);
                }
            }
        }
        RetiredContract[] memory retired = retiredContracts();
        for (uint256 i = 0; i < retired.length; i++) {
            for (uint256 j = i + 1; j < retired.length; j++) {
                if (keccak256(bytes(retired[j].contractName)) == keccak256(bytes(retired[i].contractName))) {
                    revert DuplicateGeneratedContractName(retired[i].contractName);
                }
            }
            for (uint256 j = 0; j < generated.length; j++) {
                if (keccak256(bytes(generated[j].contractName)) == keccak256(bytes(retired[i].contractName))) {
                    revert DuplicateGeneratedContractName(retired[i].contractName);
                }
            }
        }
        return generated;
    }

    /// Refuses a generated contract whose artifact path is not `<path>.sol:<Name>`, an unanchorable one whose
    /// artifact resolves, and an anchored one whose artifact does not resolve or whose runtime code exceeds EIP-170.
    /// @param generated The generated contract.
    function checkGeneratedArtifact(GeneratedContract memory generated) internal view {
        if (!vm.contains(generated.artifactPath, ".sol:")) {
            revert UnqualifiedGeneratedArtifactPath(generated.contractName, generated.artifactPath);
        }
        if (bytes(generated.unanchorableReason).length != 0) {
            try vm.getCode(generated.artifactPath) returns (bytes memory) {
                revert GeneratedSourceCompiles(generated.contractName, generated.artifactPath);
            } catch {}
            return;
        }
        checkGeneratedContractName(generated);
        vm.getCode(generated.artifactPath);
        uint256 length = vm.getDeployedCode(generated.artifactPath).length;
        if (length > 0x6000) {
            revert GeneratedRuntimeCodeExceedsEip170(generated.contractName, length);
        }
    }

    /// Refuses a generated contract whose name is not the contract its
    /// artifact path names.
    /// @param generated The generated contract.
    function checkGeneratedContractName(GeneratedContract memory generated) internal pure {
        string[] memory components = vm.split(generated.artifactPath, ":");
        if (keccak256(bytes(components[components.length - 1])) != keccak256(bytes(generated.contractName))) {
            revert GeneratedContractNameNotArtifact(generated.contractName, generated.artifactPath);
        }
    }

    /// The template a generated contract's released entries are emitted with: its key, artifact path, dependencies
    /// and mechanism data. Every other field is read from the record.
    /// @param generated The generated contract.
    /// @return The template.
    function releaseTemplate(GeneratedContract memory generated) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: generated.suite,
            creationCode: LibLazyBytes.empty(),
            storedDeployedAddress: address(0),
            storedBytecodeHash: bytes32(0),
            storedRuntimeCode: LibLazyBytes.empty(),
            artifactPath: generated.artifactPath,
            dependencies: LibLazyBytes.inlined(generated.dependencies),
            mechanismData: LibLazyBytes.inlined(generated.mechanismData),
            networks: new string[](0),
            describedByMeta: LibLazyBytes.empty()
        });
    }

    /// The names of `generated`, in order: the contracts whose rolling
    /// snapshots a release freezes.
    /// @param generated `checkedGeneratedContracts(d)`.
    /// @return The contract names.
    function snapshotContractNames(GeneratedContract[] memory generated) internal pure returns (string[] memory) {
        string[] memory names = new string[](generated.length);
        for (uint256 i = 0; i < generated.length; i++) {
            names[i] = generated[i].contractName;
        }
        return names;
    }

    /// Every contract with a released-suites lib, in the order the aggregate
    /// lists them: `retiredContracts()`, then `generated`, skipping any with no record.
    /// @param generated `checkedGeneratedContracts(d)`.
    /// @return The contract names.
    function releasedContractNames(GeneratedContract[] memory generated) internal view returns (string[] memory) {
        RetiredContract[] memory retired = retiredContracts();
        string[] memory names = new string[](retired.length + generated.length);
        uint256 count = 0;
        for (uint256 i = 0; i < names.length; i++) {
            string memory name =
                i < retired.length ? retired[i].contractName : generated[i - retired.length].contractName;
            if (LibRainDeploySnapshot.recordPathsForContract(vm, recordRoot(), name).length > 0) {
                names[count] = name;
                count++;
            }
        }
        string[] memory released = new string[](count);
        for (uint256 i = 0; i < count; i++) {
            released[i] = names[i];
        }
        return released;
    }

    /// Rewrite every generated lib under `libDir()`: each retired contract's
    /// released-suites lib, each generated contract's alias lib (when it has a
    /// prefix) and released-suites lib, then the aggregate over
    /// `releasedContractNames(generated)`. Run last, after a `cutRelease()`
    /// freeze has written the record, so a lib emitted from that record holds
    /// the release just cut.
    /// @param d The declaration.
    /// @param generated `checkedGeneratedContracts(d)`.
    function regenerateLibs(DeployDeclaration memory d, GeneratedContract[] memory generated) internal {
        RetiredContract[] memory retired = retiredContracts();
        string memory dir = libDir();
        string memory spdxLicenseIdentifier = libSpdxLicenseIdentifier();
        string memory copyrightText = libCopyrightText();
        string[] memory contractNames = new string[](retired.length + generated.length);
        DeploySuite[] memory templates = new DeploySuite[](contractNames.length);
        for (uint256 i = 0; i < retired.length; i++) {
            contractNames[i] = retired[i].contractName;
            templates[i] = retired[i].template;
        }
        for (uint256 i = 0; i < generated.length; i++) {
            if (hasAliasLib(generated[i])) {
                LibRainDeploySnapshot.writeAliasLib(
                    vm,
                    dir,
                    generated[i].contractName,
                    generated[i].constantPrefix,
                    LibRainDeploySnapshot.aliasDir(vm, recordRoot(), generated[i].contractName),
                    spdxLicenseIdentifier,
                    copyrightText
                );
            }
            contractNames[retired.length + i] = generated[i].contractName;
            templates[retired.length + i] = releaseTemplate(generated[i]);
        }
        LibRainDeploySnapshot.writeReleasedSuitesLibs(
            vm,
            ReleasedLibConfig({
                libDir: dir,
                spdxLicenseIdentifier: spdxLicenseIdentifier,
                copyrightText: copyrightText,
                d: d,
                suitesImportPath: LibRainDeploySnapshot.derivedSuitesImportPath(vm)
            }),
            recordRoot(),
            contractNames,
            templates
        );
        LibRainDeploySnapshot.writeReleasedSuitesAggregate(
            vm, dir, spdxLicenseIdentifier, copyrightText, releasedContractNames(generated)
        );
    }

    /// Every rolling snapshot a release freezes into its record: the
    /// `snapshotContractNames()` deploy suites and any other snapshot the repo
    /// regenerates into the candidate, so the frozen record holds the WHOLE
    /// candidate the release guard compares it against. Defaults to
    /// `snapshotContractNames()` for a repo whose candidate holds nothing else.
    /// @return The snapshot names.
    /// @param generated `checkedGeneratedContracts(d)`.
    function releaseRecordNames(DeployDeclaration memory, GeneratedContract[] memory generated)
        internal
        view
        virtual
        returns (string[] memory)
    {
        return snapshotContractNames(generated);
    }

    /// The record root a release is frozen into, and the one the rolling
    /// snapshots are read from.
    ///
    /// Overridable so a `cutRelease()` can be exercised against a record other
    /// than the repo's own, which is append-only and cannot hold a test's
    /// release.
    /// @return The record root.
    function recordRoot() internal view virtual returns (string memory) {
        return LibRainDeploySnapshot.LIB_FS_ROOT;
    }

    /// The root holding the `foundry.toml` and `.env.example` whose network
    /// blocks are generated, and the parent of the staging directory they are
    /// written to.
    ///
    /// Overridable for the same reason `recordRoot` is: a writer that can only
    /// be pointed at the committed tree can only be exercised against it. The
    /// hazard is the same too — a repo pointing this anywhere but its own root
    /// generates config nothing reads, and `Git is clean` then sees a tree that
    /// never drifts because nothing regenerates it.
    /// @return The config root.
    function configRoot() internal view virtual returns (string memory) {
        return LibRainDeployConfig.CONFIG_ROOT;
    }

    /// Rewrite the delimited network config blocks from the declared networks'
    /// catalogue entries.
    ///
    /// Run by `run()` and not by `cutRelease()`: the config is not part of a
    /// release record, and `run()` is what `Git is clean` calls on every push,
    /// so a tree whose config has drifted from the declaration it pins fails
    /// there.
    ///
    /// This STAGES the files; `rainix-copy-artifacts` installs them. See
    /// `LibRainDeployConfig` for why a script cannot write `foundry.toml`
    /// itself.
    function regenerateConfig(DeployDeclaration memory d) internal {
        LibRainDeployConfig.writeStagedConfig(vm, configRoot(), LibRainDeploy.declaredNetworkConfigs(d.networks));
    }

    /// The directory `regenerateLibs` writes every generated lib into, and the
    /// one `generatedPaths()` declares them under.
    ///
    /// Overridable for the reason `recordRoot` is: a hook that can only be
    /// pointed at the committed tree can only be RUN by overwriting files the
    /// rest of the suite compiles and reads, and forge runs test contracts in
    /// parallel. Only the per-contract libs and the aggregate go here —
    /// `regenerateSnapshots` has no equivalent, because `LibFs` confines every
    /// snapshot it writes to `src/generated/`.
    /// @return The lib directory.
    function libDir() internal view virtual returns (string memory) {
        return LibRainDeploySnapshot.LIB_DIR;
    }

    /// Every path the repo's own hooks write that `generatedPaths()` does not
    /// already name, e.g. alias libs or retired contracts' released-suites libs.
    /// Defaults to none.
    /// @return The paths.
    function buildGeneratedPaths() internal view virtual returns (string[] memory) {
        return new string[](0);
    }

    /// Every path `run()` must rewrite, the installed staged config included.
    /// @return The paths.
    function generatedPaths(DeployDeclaration memory d, GeneratedContract[] memory generated)
        internal
        view
        returns (string[] memory)
    {
        string[] memory base = LibRainDeploySnapshot.generatedPaths(
            libDir(), recordRoot(), releaseRecordNames(d, generated), releasedContractNames(generated)
        );
        string[] memory aliases = aliasLibPaths(generated);
        string[] memory own = buildGeneratedPaths();
        string[] memory paths = new string[](base.length + aliases.length + 2 + own.length);
        uint256 offset = 0;
        for (uint256 i = 0; i < base.length; i++) {
            paths[offset++] = base[i];
        }
        for (uint256 i = 0; i < aliases.length; i++) {
            paths[offset++] = aliases[i];
        }
        paths[offset++] = LibRainDeployConfig.CONFIG_NAME;
        paths[offset++] = LibRainDeployConfig.ENV_EXAMPLE_NAME;
        for (uint256 i = 0; i < own.length; i++) {
            paths[offset++] = own[i];
        }
        return paths;
    }

    /// Whether `regenerateLibs` writes an alias lib for `generated`: it has a
    /// constant prefix and a frozen release to alias.
    /// @param generated One of `checkedGeneratedContracts(d)`.
    /// @return True when the alias lib is written.
    function hasAliasLib(GeneratedContract memory generated) internal view returns (bool) {
        return bytes(generated.constantPrefix).length > 0
            && LibRainDeploySnapshot.recordPathsForContract(vm, recordRoot(), generated.contractName).length > 0;
    }

    /// The alias lib `regenerateLibs` writes for each generated contract that
    /// `hasAliasLib`.
    /// @param generated `checkedGeneratedContracts(d)`.
    /// @return The paths.
    function aliasLibPaths(GeneratedContract[] memory generated) internal view returns (string[] memory) {
        string memory dir = libDir();
        string[] memory written = new string[](generated.length);
        uint256 count = 0;
        for (uint256 i = 0; i < generated.length; i++) {
            if (hasAliasLib(generated[i])) {
                written[count++] = LibRainDeploySnapshot.pathForLib(
                    dir, LibRainDeploySnapshot.aliasLibraryName(generated[i].contractName)
                );
            }
        }
        string[] memory paths = new string[](count);
        for (uint256 i = 0; i < count; i++) {
            paths[i] = written[i];
        }
        return paths;
    }

    /// Prints `generatedPaths()` for `rainix-copy-artifacts` to fail a run that
    /// leaves one unwritten.
    function declareGeneratedPaths(DeployDeclaration memory d, GeneratedContract[] memory generated) internal view {
        LibRainDeploySnapshot.declareGenerated(generatedPaths(d, generated));
    }

    /// Rewrites every frozen record's dependency declaration in canonical form, in its own call frame.
    /// @param d The declaration whose networks a pre-0.1.57 record's dependencies apply on.
    function canonicaliseFrozenDependencies(DeployDeclaration memory d) internal {
        new FrozenDependenciesCanonicaliser().canonicalise(recordRoot(), d.networks);
    }

    /// @notice Regenerate everything this repo generates. Freezes nothing.
    function run() external {
        DeployDeclaration memory d = declaration();
        GeneratedContract[] memory generated = checkedGeneratedContracts(d);
        declareGeneratedPaths(d, generated);
        regenerateConfig(d);
        regenerateSnapshots();
        canonicaliseFrozenDependencies(d);
        regenerateLibs(d, generated);
    }

    /// @notice Regenerate the rolling snapshots, freeze them as this release's
    /// record, then regenerate the libs from the record.
    function cutRelease() external {
        DeployDeclaration memory d = declaration();
        GeneratedContract[] memory generated = checkedGeneratedContracts(d);
        LibRainDeploySnapshot.freeze(vm, recordRoot(), regenerateSnapshots, releaseRecordNames(d, generated));
        regenerateLibs(d, generated);
    }
}
