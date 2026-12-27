// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {StdConstants} from "forge-std-1.17.0/src/StdConstants.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";

// `DeployDependency` is imported rather than declared here, and is therefore
// importable FROM here: this is the path every declaration and every generated
// released lib names, and the struct lives beside `deployToNetworks`, which is
// what holds a declared pair to a chain.
import {LibDeploySuiteCopy} from "../lib/LibDeploySuiteCopy.sol";
import {LazyBytes, LazyDependencies, LazyKeyOutOfRange, LibLazyBytes} from "../lib/LibLazyBytes.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency, SupportedNetwork} from "../lib/LibRainDeploy.sol";
import {LibRainDeploySnapshot} from "../lib/LibRainDeploySnapshot.sol";
import {LibRainDeployMemory} from "../lib/LibRainDeployMemory.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration, LocalDeployContext} from "../lib/LibRainDeployDeclaration.sol";
import {MetaBoardUndeclared} from "../lib/LibRainDeployDescribedByMeta.sol";

/// Thrown when two suites share a key. The key selects what gets broadcast, so
/// a duplicate makes the selection ambiguous and one of the two unreachable.
/// @param suite The key declared more than once.
error DuplicateDeploySuite(string suite);

/// Thrown when a suite declares a key outside the key alphabet.
///
/// A key is a NAME, or a name and a release TAG joined by an at sign: the name
/// lowercase letters and hyphens, the tag those plus digits and underscores,
/// neither half empty and at most one at sign. Digits and underscores after the
/// at sign only, which is where a tag needs them and where nothing else does.
///
/// That is the kebab case a repo declares by hand, and it is what
/// `LibRainDeploySnapshot` emits a released entry as — the generated contract's key the
/// release was cut from, the at sign, and the record directory's tag, which
/// `isTag` already holds to `X_Y_Z` — so a generated declaration needs no
/// exemption from the rule a hand written one is held to. The at sign cannot
/// appear in a name, so that emission carries exactly one however many releases
/// a repo cuts.
///
/// The key list is why an alphabet exists at all. `suiteNames()` joins the
/// declared keys on `", "` for `UnknownDeploymentSuite`, which exists so a
/// caller who does NOT already know the valid keys is told them; a key free to
/// carry either of those characters renders as two, so the reader is told a
/// different number of suites exist than do and is sent after a key that is
/// declared nowhere. A list that cannot be read back as the set it names is the
/// hardcoded string the registry exists to replace, spelled differently.
///
/// The EMPTY key is refused by the same rule, and is the one refusal with a
/// broadcast behind it: it is the value `RainDeployBroadcast.run()` substitutes
/// for an absent `DEPLOYMENT_SUITE`, so a declaration allowed to answer it
/// turns "told nothing" into a selection, and `CREATE2` under a zero salt puts
/// those bytes at their own permanent address on every chain that dispatch
/// reached. An alphabet admitting no zero byte key already says that; a length
/// check beside it would be a second rule for one property, free to drift.
///
/// Held on the DECLARATION rather than beside the substitution, because
/// a rule bound in the consumer is a rule most
/// consumers do not run, and here every `suiteByName` caller pays for it rather
/// than only `run()`.
/// @param index Position in `allSuites()`: the released suites in declaration
/// order. An empty key names nothing, so the position is
/// the only thing that can.
/// @param suite The refused key.
error InvalidDeploySuiteKey(uint256 index, string suite);

/// Thrown when `DEPLOYMENT_SUITE` names no declared suite. Carries the valid
/// keys, because the whole point of a registry is that the answer is not one
/// hardcoded string the caller has to already know.
/// @param requested The key that was asked for.
/// @param validSuites The released keys, comma separated.
error UnknownDeploymentSuite(string requested, string validSuites);

/// Thrown when the state snapshot taken around a local deploy could not be
/// reverted. A local deploy plants code at the derived address, clears its
/// nonce and etches the suite's dependency closure; if that cannot be
/// undone, every later local deploy reads state this one created, and the
/// chain-anchored checks compare a locally planted deployment against itself,
/// and the broadcast seat check reads a deployment planted under an earlier
/// target's chain id.
/// There is no safe way to continue.
/// @param suite The suite deployed locally when the revert failed.
/// @param snapshotId The snapshot that could not be reverted.
error DerivationSnapshotRevertFailed(string suite, uint256 snapshotId);

/// Thrown when the pure `LibRainDeploy.zoltuAddress` formula and an actual deploy through the
/// etched Zoltu factory bytecode disagree about where a creation code lands.
/// @param suite The suite whose creation code was being derived.
/// @param formulaAddress The address `zoltuAddress` computed.
/// @param factoryAddress The address the factory bytecode actually deployed to.
error ZoltuDerivationMismatch(string suite, address formulaAddress, address factoryAddress);

/// Thrown when a Zoltu suite carries mechanism data other than Zoltu's own.
/// @param suite The suite carrying the data.
error UnexpectedMechanismData(string suite);

/// Thrown when the local twin of a suite's deploy step puts its per-network data somewhere other than
/// `deployedAddress` for that chain id.
error DeployStepAddressMismatch(string suite, uint256 chainId, address expected, address actual);

/// Thrown when a Zoltu release's frozen record declares `MECHANISM_DATA`.
/// @param path The record file.
error FrozenSnapshotMechanismDataUnexpected(string path);

/// Thrown when no mechanism in the declaration has the id a suite or a released record declares.
/// @param suite The suite's key, or the record file.
error MechanismUnclaimed(string suite);

/// Thrown when more than one mechanism's `legacyRecordId` claims a released record whose `MECHANISM_DATA` leads
/// with no declared mechanism's id.
/// @param path The record file.
error LegacyRecordAmbiguous(string path);

/// Thrown when two of the declaration's mechanisms share an id.
/// @param id The shared id.
error DuplicateMechanism(bytes32 id);

/// @param suite The suite.
/// @param dependency A declared dependency that is neither a sibling nor an external deployment.
error UnknownDependency(string suite, address dependency);

/// @param suite The suite whose dependency closure reaches its own address.
error DependencyCycle(string suite);

/// @param suite The suite whose local deploy placed `dependency`, or whose dependency closure etches it.
/// @param dependency The dependency address.
/// @param expectedCodeHash The hash of the dependency's declared runtime code.
/// @param actualCodeHash The hash of the code the suite's local deploy left there, or of the runtime code to etch.
error DependencyRuntimeCodeMismatch(string suite, address dependency, bytes32 expectedCodeHash, bytes32 actualCodeHash);

/// @param suite The suite.
/// @param chainId A chain its mechanism records no address for it on.
error UnrecordedOnNetwork(string suite, uint256 chainId);

/// @param suite The suite.
/// @param chainId A chain it has no expected code hash on.
error NoExpectedBytecodeHash(string suite, uint256 chainId);

/// One deployable unit.
struct DeploySuite {
    /// The key. Unique across every suite a repo declares, and held to the key
    /// alphabet — see `InvalidDeploySuiteKey`. It is what
    /// `DEPLOYMENT_SUITE` selects for broadcasting, the label every
    /// verification error names, and what the valid-key list an unknown suite
    /// reports has to read back as.
    ///
    /// A repo with one contract and several frozen releases gives each release
    /// its own key, because each is separately deployable — a chain added after
    /// a release is exactly the case where an OLD snapshot has to be broadcast
    /// on its own.
    string suite;
    /// The creation code this suite is a snapshot of. The only parameter.
    ///
    /// A frozen generated `CREATION_CODE` constant. Frozen matters: a released
    /// suite broadcasts the exact bytes its audit covered, whatever the current
    /// source now compiles to.
    LazyBytes creationCode;
    /// The deploy address recorded for this suite, on every network.
    address storedDeployedAddress;
    /// The deployed code hash recorded for this suite.
    bytes32 storedBytecodeHash;
    /// The runtime code recorded for this suite. A generated `RUNTIME_CODE`
    /// constant.
    LazyBytes storedRuntimeCode;
    /// `<path>:<Name>`: the contract this suite is a snapshot OF.
    ///
    /// Declared rather than derived from the contract name. `src/concrete/`
    /// holds only the flattest repos; a repo that groups concretes into
    /// subdirectories has paths no naming convention recovers.
    string artifactPath;
    /// What this suite's own code or mechanism data reaches: each address once, the runtime code that MUST be at it,
    /// and the networks it is required on; local deploys and broadcast fork checks hold the transitive closure of these.
    LazyDependencies dependencies;
    /// What the suite's mechanism needs: `abi.encode(id, payload)` for the mechanism with that id, Zoltu's included.
    LazyBytes mechanismData;
    /// The networks, as `[rpc_endpoints]` aliases, the suite has an address on and the broadcast deploys it to.
    string[] networks;
    /// The Rain meta the deployment's `describedByMetaV1()` hashes to, emitted on the declaration's `metaBoard`,
    /// frozen with each release. Empty for a suite that describes nothing.
    LazyBytes describedByMeta;
}

/// Where a suite's snapshot is written and the header it carries. Read-only input to `writeSuiteSnapshot`.
struct SnapshotFile {
    string root;
    string dir;
    string contractName;
    string spdxLicenseIdentifier;
    string copyrightText;
}

/// Everything a repo declares, as data. A declaration starts empty and every contribution is a layer's `extend(d)`.
struct DeployDeclaration {
    /// Every FROZEN released suite, in any order, never regenerated nor anchored to current source.
    DeploySuite[] released;
    /// The mechanisms its suites deploy through, in any order, ids unique.
    DeployMechanismHandler[] mechanisms;
    /// Every network this repo deals with, as `[rpc_endpoints]` aliases: what a broadcast targets, what every
    /// network-scoped assertion is made over, and what the network config is generated from.
    string[] networks;
    /// The workflow whose `suite` input lists the dispatch choices.
    string dispatchWorkflow;
    /// The names of the frozen code records, each a parameterised contract's snapshot matched by file name, e.g.
    /// `TimelockController`. A deploy record named here is refused for its address and a code record not named here
    /// is refused as unreadable.
    string[] frozenCodeRecordNames;
    /// The networks one broadcast goes to, as `[rpc_endpoints]` aliases. A repo bootstrapping one chain per dispatch
    /// narrows this; one deploying to fewer networks at all narrows `networks`.
    string[] deployNetworks;
    /// Every deterministic deployment outside this repo that a suite may embed.
    ExternalDeployment[] externalDeployments;
    /// The metaboard every suite's `describedByMeta` is emitted on and checked against, on every network. Zero
    /// unless declared; a declaration with a suite carrying a described-by meta MUST name one.
    address metaBoard;
    /// The block each suite's `describedByMeta` was emitted on `metaBoard` in, per chain. Empty unless declared; the
    /// broadcast emits where none is declared.
    DescribedByMetaEmission[] describedByMetaEmissions;
}

/// The block a suite's described-by meta was emitted in on a chain.
struct DescribedByMetaEmission {
    string suite;
    uint256 chainId;
    uint256 blockNumber;
}

/// A deterministic deployment outside the repo that a suite may reach.
struct ExternalDeployment {
    address deployedAddress;
    bytes32 codeHash;
    /// The code a local deploy etches at `deployedAddress`; MUST hash to `codeHash`.
    LazyBytes runtimeCode;
}

/// A deploy mechanism, one function per mechanism step. It handles exactly the suites and records declaring its `id`
/// as the first word of their `mechanismData`. The `add*` steps mutate the suite they are given. `references` lists, for each
/// chain id it is given, the values its deploy step on that network references: a deployment it embeds there is one
/// of them. `placeForDeployStep` places what the suite's local deploy step on a chain id runs against beyond its
/// dependency closure.
struct DeployMechanismHandler {
    bytes32 id;
    bytes config;
    function(DeployDeclaration memory, DeploySuite memory, uint256) internal view returns (address) deployedAddress;
    function(DeployDeclaration memory, DeploySuite memory, uint256) internal view returns (bool, address)
        recordedAddress;
    function(DeployDeclaration memory, DeploySuite memory, uint256) internal view returns (bytes memory) deployStepData;
    function(DeployDeclaration memory, DeploySuite memory, uint256[] memory) internal view returns (uint256[][] memory)
        references;
    function(DeployDeclaration memory, DeploySuite memory)
        internal
        view returns (function(Vm, string memory, address, bytes memory) internal returns (address)) deployStep;
    function(DeployDeclaration memory, DeploySuite memory)
        internal
        view returns (function(Vm, address, bytes memory) internal returns (address)) deployStepLocally;
    function(LocalDeployContext memory, DeploySuite memory) internal returns (address) deployLocally;
    function(LocalDeployContext memory, DeploySuite memory) internal deployLocallyOnChain;
    function(LocalDeployContext memory, DeploySuite memory, uint256) internal placeForDeployStep;
    function(DeployDeclaration memory, DeploySuite memory) internal view addRecordedNetworks;
    function(DeployDeclaration memory, DeploySuite memory, string memory, uint256, address) internal view
        checkNetworkFrozen;
    function(DeployDeclaration memory, DeploySuite memory, string memory, uint256, address) internal checkOnChain;
    function(DeployDeclaration memory, DeploySuite memory, uint256, address) internal checkBroadcastSeat;
    function(DeployDeclaration memory) internal checkDeclaration;
    function(DeployDeclaration memory, string memory, uint256) internal checkNetwork;
    function(DeployDeclaration memory, Vm, string[] memory, DeploySuite memory, address[] memory) internal
        logVerification;
    function(DeployDeclaration memory, DeploySuiteIndex memory, Vm, SnapshotFile memory, DeploySuite memory)
        internal returns (string memory) writeSuiteSnapshot;
    function(DeployDeclaration memory, Vm, string memory, bool, string memory) internal view returns (string memory)
        releasedMechanismData;
    function(DeployDeclaration memory, string memory) internal pure returns (string memory) releasedImport;
    function(DeployDeclaration memory, Vm, string memory) internal view returns (bytes32) legacyRecordId;
    function(DeployDeclaration memory, SupportedNetwork[] memory) internal returns (uint256[] memory) checkNetworks;
}

/// @title RainDeploySuitesBase
/// @notice The ONE declaration of what a repo deploys, consumed by both the
/// broadcasting abstract and the verification abstracts.
///
/// That sharing is the point. A repo that declared its suites twice — once for
/// the deploy script, once for the verification tests — could broadcast one
/// contract while verifying another and have every test pass, because nothing
/// would connect the two lists. Here there is one list, so the deployment and
/// the thing checked against the chain cannot disagree: not because it is
/// checked, but because there is nothing to disagree with.
///
/// The networks are here for the same reason, and are one list for the same
/// reason: `supportedNetworks` is what the broadcast targets, what every
/// network-scoped assertion is made over, and what the generated
/// `[rpc_endpoints]`, `[etherscan]` and `.env.example` blocks are emitted from,
/// so a repo cannot be verified on a different set of networks than it deploys
/// to, nor configured for a set it does neither on.
///
/// A repo implements `declaration` on one abstract contract and inherits that into its deploy script, its build
/// script and its test contracts. It is the one override: the roles read every declared fact through it.
abstract contract RainDeploySuitesBase {
    /// Everything this repo declares.
    /// @return The declaration.
    function declaration() internal view virtual returns (DeployDeclaration memory);

    /// Whether a suite declares a network among its `networks`.
    /// @param suite The suite.
    /// @param network The network, as an `[rpc_endpoints]` alias.
    /// @return True if the suite MUST be live on the network.
    function requiresSuiteOn(DeploySuite memory suite, string memory network) internal pure returns (bool) {
        for (uint256 i = 0; i < suite.networks.length; i++) {
            if (keccak256(bytes(suite.networks[i])) == keccak256(bytes(network))) {
                return true;
            }
        }
        return false;
    }

    /// @param suite The suite.
    /// @return The chain id of each of its `networks`, in order.
    function suiteChainIds(DeploySuite memory suite) internal pure returns (uint256[] memory) {
        return LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(suite.networks));
    }

    /// Refuses `MetaBoardUndeclared` when `suite` carries a described-by meta and `d.metaBoard` is zero.
    /// @param d The declaration.
    /// @param suite The suite.
    /// @return The metaboard.
    function checkedMetaBoard(DeployDeclaration memory d, DeploySuite memory suite) internal view returns (address) {
        if (suite.describedByMeta.length() != 0 && d.metaBoard == address(0)) {
            revert MetaBoardUndeclared(suite.suite);
        }
        return d.metaBoard;
    }

    /// The block `d` declares `suite`'s described-by meta was emitted in on `chainId`.
    /// @param d The declaration.
    /// @param suite The suite.
    /// @param chainId The chain.
    /// @return Whether `d` declares one.
    /// @return The block, zero when none is declared.
    function describedByMetaEmissionBlock(DeployDeclaration memory d, string memory suite, uint256 chainId)
        internal
        pure
        returns (bool, uint256)
    {
        bytes32 suiteHash = keccak256(bytes(suite));
        uint256 length = d.describedByMetaEmissions.length;
        uint256 i = 0;
        for (; i < length; i++) {
            DescribedByMetaEmission memory emission = d.describedByMetaEmissions[i];
            if (emission.chainId == chainId && keccak256(bytes(emission.suite)) == suiteHash) {
                break;
            }
        }
        bool found = i < length;
        return (found, found ? d.describedByMetaEmissions[i].blockNumber : 0);
    }

    /// The mechanism id a suite's `mechanismData` declares: its first word. Refuses `MechanismUnclaimed` for data
    /// shorter than a word.
    /// @param suite The suite.
    /// @return The id.
    function mechanismIdOf(DeploySuite memory suite) internal view returns (bytes32) {
        return LibRainDeployDeclaration.mechanismIdOf(suite);
    }

    /// @param d The declaration.
    /// @param suite The suite.
    /// @return The index in `d.mechanisms` of the mechanism its data declares.
    function mechanismIndexOf(DeployDeclaration memory d, DeploySuite memory suite) internal view returns (uint256) {
        return LibRainDeployDeclaration.mechanismIndexOf(d, suite);
    }

    function deployedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        virtual
        returns (address)
    {
        return d.mechanisms[mechanismIndexOf(d, suite)].deployedAddress(d, suite, chainId);
    }

    function recordedAddress(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (address)
    {
        return LibRainDeployDeclaration.recordedAddress(d, suite, chainId);
    }

    /// The code hash `suite` must have on a chain; override for a suite whose code differs per chain.
    /// @param suite The suite.
    /// @return The expected code hash, zero when it has none.
    function expectedBytecodeHash(DeployDeclaration memory, DeploySuite memory suite, uint256)
        internal
        view
        virtual
        returns (bytes32)
    {
        return suite.storedBytecodeHash;
    }

    /// `expectedBytecodeHash`, refusing a chain without one.
    /// @param d The declaration.
    /// @param suite The suite.
    /// @param chainId The chain id.
    /// @return The expected code hash.
    function checkedExpectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        returns (bytes32)
    {
        bytes32 expected = expectedBytecodeHash(d, suite, chainId);
        if (expected == bytes32(0)) {
            revert NoExpectedBytecodeHash(suite.suite, chainId);
        }
        return expected;
    }

    function deployStepData(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        virtual
        returns (bytes memory)
    {
        return d.mechanisms[mechanismIndexOf(d, suite)].deployStepData(d, suite, chainId);
    }

    function deployStep(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (function(Vm, string memory, address, bytes memory) internal returns (address))
    {
        return d.mechanisms[mechanismIndexOf(d, suite)].deployStep(d, suite);
    }

    function deployLocally(LocalDeployContext memory ctx, DeploySuite memory suite) internal returns (address) {
        return ctx.d.mechanisms[mechanismIndexOf(ctx.d, suite)].deployLocally(ctx, suite);
    }

    /// Deploys `deployStepData(ctx.d, suite, chainId)` through the local twin of the suite's deploy step with its
    /// dependency closure on `ctx.network` etched, refusing `DeployStepAddressMismatch` unless it lands at
    /// `deployedAddress(ctx.d, suite, chainId)`.
    /// @return The address deployed for `chainId`.
    function deployStepDataLocally(
        LocalDeployContext memory ctx,
        DeploySuite memory suite,
        uint256 chainId,
        address deployer
    ) internal returns (address) {
        return deployStepDataLocallyAt(ctx, suite, chainId, deployer, prepareDeployStepLocally(ctx, suite, chainId));
    }

    /// Etches `suite`'s dependency closure on `ctx.network`, places what its deploy step on `chainId` runs against
    /// beyond it, and clears its address for the deploy step.
    /// @return `deployedAddress(ctx.d, suite, chainId)`.
    function prepareDeployStepLocally(LocalDeployContext memory ctx, DeploySuite memory suite, uint256 chainId)
        internal
        returns (address)
    {
        address expected = deployedAddress(ctx.d, suite, chainId);
        clearForDeployStep(ctx, suite, chainId, expected);
        return expected;
    }

    /// `deployStepDataLocally` after `prepareDeployStepLocally` returned `expected`.
    function deployStepDataLocallyAt(
        LocalDeployContext memory ctx,
        DeploySuite memory suite,
        uint256 chainId,
        address deployer,
        address expected
    ) internal returns (address) {
        address actual = runDeployStepLocally(ctx.d, ctx.vm, suite, chainId, deployer);
        if (actual != expected) {
            revert DeployStepAddressMismatch(suite.suite, chainId, expected, actual);
        }
        return actual;
    }

    function clearForDeployStep(
        LocalDeployContext memory ctx,
        DeploySuite memory suite,
        uint256 chainId,
        address expected
    ) private {
        address[] memory own = new address[](1);
        own[0] = expected;
        LibRainDeployDeclaration.etchDependencyClosure(ctx, suite, own);
        ctx.d.mechanisms[mechanismIndexOf(ctx.d, suite)].placeForDeployStep(ctx, suite, chainId);
        ctx.vm.etch(expected, hex"");
        ctx.vm.resetNonce(expected);
    }

    function runDeployStepLocally(
        DeployDeclaration memory d,
        Vm vm,
        DeploySuite memory suite,
        uint256 chainId,
        address deployer
    ) private returns (address) {
        uint256 mechanism = mechanismIndexOf(d, suite);
        return d.mechanisms[mechanism].deployStepLocally(d, suite)(vm, deployer, deployStepData(d, suite, chainId));
    }

    function deployLocallyOnChain(LocalDeployContext memory ctx, DeploySuite memory suite) internal {
        ctx.d.mechanisms[mechanismIndexOf(ctx.d, suite)].deployLocallyOnChain(ctx, suite);
    }

    function addRecordedNetworks(DeployDeclaration memory d, DeploySuite memory suite) internal view {
        d.mechanisms[mechanismIndexOf(d, suite)].addRecordedNetworks(d, suite);
    }

    function checkNetworkFrozen(
        DeployDeclaration memory d,
        DeploySuite memory frozen,
        string memory network,
        uint256 chainId,
        address where
    ) internal view {
        d.mechanisms[mechanismIndexOf(d, frozen)].checkNetworkFrozen(d, frozen, network, chainId, where);
    }

    function checkOnChain(
        DeployDeclaration memory d,
        DeploySuite memory suite,
        string memory network,
        uint256 chainId,
        address deployed
    ) internal {
        d.mechanisms[mechanismIndexOf(d, suite)].checkOnChain(d, suite, network, chainId, deployed);
    }

    function checkBroadcastSeat(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId, address deployer)
        internal
    {
        d.mechanisms[mechanismIndexOf(d, suite)].checkBroadcastSeat(d, suite, chainId, deployer);
    }

    function logVerification(
        DeployDeclaration memory d,
        Vm vm,
        string[] memory networks,
        DeploySuite memory suite,
        address[] memory deployed
    ) internal {
        d.mechanisms[mechanismIndexOf(d, suite)].logVerification(d, vm, networks, suite, deployed);
    }

    /// Frees everything the write allocates but the returned path, so a caller writing one snapshot per suite pays for
    /// no earlier snapshot's memory. `index` is built first, so its arrays outlive the write.
    function writeSuiteSnapshot(
        DeployDeclaration memory d,
        DeploySuiteIndex memory index,
        Vm vm,
        SnapshotFile memory file,
        DeploySuite memory suite
    ) internal returns (string memory) {
        LibRainDeployDeclaration.buildIndex(d, index);
        uint256 mark = LibRainDeployMemory.freeMemoryPointer();
        string memory path = d.mechanisms[mechanismIndexOf(d, suite)].writeSuiteSnapshot(d, index, vm, file, suite);
        return string(LibRainDeployMemory.reclaimKeeping(mark, bytes(path)));
    }

    /// @param suite The suite.
    /// @return The address its mechanism derives for it on each of its `networks`, in order.
    function deployedAddresses(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (address[] memory)
    {
        uint256[] memory chainIds = suiteChainIds(suite);
        address[] memory addresses = new address[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            addresses[i] = deployedAddress(d, suite, chainIds[i]);
        }
        return addresses;
    }

    /// @param suite The suite.
    /// @return Whether it records an address for itself on each of its `networks`, in order.
    /// @return That address where it does, in the same order.
    function recordedAddresses(DeployDeclaration memory d, DeploySuite memory suite)
        internal
        view
        returns (bool[] memory, address[] memory)
    {
        return LibRainDeployDeclaration.recordedAddresses(d, suite);
    }

    /// `checkNetworkFrozen` on each of `networks` among `onNetworks`' networks, with its recorded address there.
    /// @param frozen The release with its recorded networks.
    /// @param onNetworks The release as it would be broadcast.
    /// @param networks The networks to broadcast to.
    function checkNetworksFrozen(
        DeployDeclaration memory d,
        DeploySuite memory frozen,
        DeploySuite memory onNetworks,
        string[] memory networks
    ) internal view {
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks);
        for (uint256 i = 0; i < configs.length; i++) {
            if (requiresSuiteOn(onNetworks, networks[i])) {
                checkNetworkFrozen(
                    d, frozen, networks[i], configs[i].chainId, recordedAddress(d, onNetworks, configs[i].chainId)
                );
            }
        }
    }

    /// The name half of a suite key.
    /// @param suite The suite key.
    /// @return The name half.
    function suiteKeyName(string memory suite) internal pure returns (string memory) {
        return LibRainDeployDeclaration.suiteKeyName(suite);
    }

    /// Refuses a key the registry cannot carry — see `InvalidDeploySuiteKey`.
    ///
    /// Held against the WHOLE key rather than against a name a released key is
    /// derived from, because `releasedSuites()` declares finished keys: a rule
    /// that only knew the name half could not be asked about a released entry
    /// at all, and this is the one place every key a repo declares is read.
    /// @param index Position in `allSuites()`, for the refusal to name.
    /// @param suite The key to check.
    function checkSuiteKey(uint256 index, string memory suite) internal pure {
        LibRainDeployDeclaration.checkSuiteKey(index, suite);
    }

    /// Every suite this repo declares: the released ones. This is the verification set and the deploy registry, which
    /// are the same set because they are the same declaration.
    ///
    /// Keys are checked here rather than anywhere more specific, so both sides
    /// pay for the check and neither can be handed a registry that is ambiguous
    /// or that answers the absent-sentinel. One pass over the whole set, so a key
    /// colliding with another is caught there, and a key the
    /// alphabet refuses is refused wherever in the declaration it was spelled —
    /// there is no second rule to keep in step.
    ///
    /// Unique AND in the alphabet, because neither implies the other: a lone
    /// unreadable key collides with nothing, and two keys can be spelled
    /// perfectly and still be the same key.
    /// @return A fresh array of the released suites themselves.
    function allSuites(DeployDeclaration memory d) internal pure returns (DeploySuite[] memory) {
        return LibRainDeployDeclaration.allSuites(d);
    }

    /// Every declared key, comma separated, for the unknown-suite error.
    ///
    /// Splitting the result on `", "` recovers exactly the declared keys,
    /// because the alphabet `allSuites` holds them to carries neither of those
    /// two characters anywhere but between two keys.
    /// @return The declared keys.
    function suiteNames(DeployDeclaration memory d) internal pure returns (string memory) {
        DeploySuite[] memory suites = allSuites(d);
        string memory names;
        for (uint256 i = 0; i < suites.length; i++) {
            names = i == 0 ? suites[i].suite : string.concat(names, ", ", suites[i].suite);
        }
        return names;
    }

    /// The declared suite a key selects, refusing `UnknownDeploymentSuite` for a key that is not declared.
    /// @param requested The key to select, from `DEPLOYMENT_SUITE`.
    /// @return A copy of the selected suite.
    function suiteByName(DeployDeclaration memory d, string memory requested)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite[] memory suites = allSuites(d);
        uint256 index = suiteIndex(suites, requested);
        if (index == suites.length) {
            revert UnknownDeploymentSuite(requested, suiteNames(d));
        }
        return LibDeploySuiteCopy.copy(suites[index]);
    }

    /// @param suites The suites to search.
    /// @param requested The key to select.
    /// @return The index in `suites` of the suite `requested` selects, `suites.length` if none.
    function suiteIndex(DeploySuite[] memory suites, string memory requested) internal pure returns (uint256) {
        return LibRainDeployDeclaration.suiteIndex(suites, requested);
    }
}
