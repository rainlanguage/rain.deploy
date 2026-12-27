// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";

/// One network the Rain org deploys to, as everything generated from the roster
/// needs it. The roster is the single statement of the set: `foundry.toml`'s
/// `[rpc_endpoints]` and `[etherscan]` sections and `.env.example` are written
/// from it by `BuildScript`, so a network arrives everywhere by being added
/// here.
/// @param name The `[rpc_endpoints]` alias, the `[etherscan]` key, and the stem
/// of both the `<NAME>_RPC_URL` and `CI_DEPLOY_<NAME>_ETHERSCAN_API_KEY`
/// variables the generated entries interpolate.
/// @param chainId The chain id the bound endpoint reports. Generation cannot
/// settle this one — it is a claim about the world, checked by
/// `RainDeployVerifyChain` against `block.chainid` on a fork.
/// @param explorerUrl The explorer API `--verify` posts to, or empty for the
/// one Etherscan V2 resolves from `chainId`.
/// @param defaultRpcUrl The public endpoint `.env.example` binds for a local
/// run. CI binds its own, so this is a convenience rather than a contract.
/// @param graphNetwork The network's id in a subgraph manifest.
struct SupportedNetwork {
    string name;
    uint256 chainId;
    string explorerUrl;
    string defaultRpcUrl;
    string graphNetwork;
}

/// One address a suite's deployment requires and the code that must be at it:
/// the depended-on snapshot's own published `DEPLOYED_ADDRESS` and
/// `RUNTIME_CODE`, written out by the declarer. Nothing here resolves an address
/// back to a suite that owns it — a dependency need not be a suite of the
/// declaring repo at all.
///
/// Here rather than on the declaration that carries it, because this is the
/// file that checks a declared pair against a chain. `RainDeploySuitesBase`
/// imports it and therefore re-exports it, which keeps that the one path every
/// declaration and every generated released lib names.
struct DeployDependency {
    /// The address that MUST already have code on a network before the suite
    /// declaring it is broadcast there.
    address deployedAddress;
    /// The hash of the runtime code that MUST be at `deployedAddress` on each forked chain before a broadcast. A local
    /// deploy places the code declared at `deployedAddress`: the suite recorded there or the external deployment.
    bytes32 codeHash;
}

/// A dependency as a record's `DEPENDENCIES` constant, the format before `DEPENDENCY_HASHES`, encodes it.
struct EncodedDeployDependency {
    address deployedAddress;
    bytes runtimeCode;
}

/// A `DeployDependency` required only on the `[rpc_endpoints]` aliases `networks`.
struct NetworkDependency {
    string[] networks;
    DeployDependency dependency;
}

/// What `LibRainDeploy.deployStepsToNetworks` deploys on each network, per row.
struct NetworkDeploys {
    /// Whatever the step needs on each network.
    bytes[] deployStepData;
    /// The recorded address on each network.
    address[] expectedAddresses;
    /// The address the mechanism derives on each network from that network's step data, which is
    /// where the step deploys to there.
    address[] derivedAddresses;
}

/// One step of a `LibRainDeploy.deployStepsToNetworks` batch.
struct DeployStepRow {
    /// What the step deploys on each network.
    NetworkDeploys deploys;
    /// The code hash expected on every network.
    bytes32 expectedCodeHash;
}

/// Thrown when a check asks for a suite's derived code on a chain its derivation has no code for.
/// @param suite The suite derived.
/// @param chainId The chain asked for.
error NotDerivedOnChain(string suite, uint256 chainId);

/// What a suite derives, by itself, through its own mechanism, on each of its `networks`.
struct DerivedDeploy {
    /// The suite the derivation came from.
    string suite;
    /// The chain id of each of the suite's `networks`, in order.
    uint256[] chainIds;
    /// The address the suite's mechanism deploys it to on each of its `networks`, in order. `address(0)` where a
    /// per-network mechanism records nothing on that network.
    address[] deployedAddresses;
    /// The code hash that chain's deploy step data leaves at that address, in order. `bytes32(0)` where the address
    /// is `address(0)`.
    bytes32[] bytecodeHashes;
}

/// @title LibRainDeploy
/// Library for deploying contracts via the Zoltu factory across all the networks
/// currently supported by Rain by default. The Rain contracts can be deployed
/// permissionlessly to other networks by end users, using the same patterns
/// here, but the Rain organization only (re)deploys contracts periodically to
/// networks that have specific adoption and use cases.
library LibRainDeploy {
    /// Thrown when deployment via Zoltu factory fails. This could be either an
    /// explicit revert that manifests as non success, or a silent failure that
    /// results in the deployed address being empty somehow. `deployedAddress`
    /// is zero whenever `success` is false: a failed call leaves revert data in
    /// the output buffer rather than an address, so it is never read there.
    error DeployFailed(bool success, address deployedAddress);

    /// Thrown when a dependency is missing on a network before deployment.
    error MissingDependency(string network, address dependency);

    /// Thrown when an address does not match the address the deploy expects.
    /// @param expected The address expected on the network.
    /// @param actual The address the mechanism derives, before any fork, or the address actually
    /// deployed to, after broadcasting.
    error UnexpectedDeployedAddress(address expected, address actual);

    /// Thrown when the deployed code hash does not match the expected code hash.
    error UnexpectedDeployedCodeHash(bytes32 expected, bytes32 actual);

    /// Thrown when a dependency's code hash does not match the expected value.
    ///
    /// Raised for the Zoltu factory against `ZOLTU_FACTORY_CODEHASH`, and for
    /// every DECLARED dependency against the hash of the `runtimeCode` its
    /// declaration carries. The declared half is not decoration: a derivation
    /// etches it to run the constructor, so the code hash a suite records — and
    /// a release freezes — is a function of what the declaration SAYS is at
    /// that address. Nothing else ever compares that claim to a chain, so
    /// without this the first thing to disagree is the deployed contract's own
    /// code hash, after the gas.
    /// @param network The network name, as configured in `[rpc_endpoints]`.
    /// @param dependency The address checked.
    /// @param expectedCodeHash The hash of the code that must be at it.
    /// @param actualCodeHash The hash of the code actually at it on this
    /// network.
    error DependencyChanged(string network, address dependency, bytes32 expectedCodeHash, bytes32 actualCodeHash);

    /// Thrown when no networks are provided for deployment.
    error NoNetworks();

    /// Thrown when no deploy steps are provided for deployment.
    error NoDeploySteps();

    /// Thrown when a fork id list does not pair up with its network names. The
    /// name is what a failure reports and the id is what it reads, so an
    /// unpaired list reports one network's result under another's name.
    /// @param networksLength How many networks were named.
    /// @param forkIdsLength How many fork ids were given.
    error ForkIdsLengthMismatch(uint256 networksLength, uint256 forkIdsLength);

    /// Thrown when a `DEPENDENCIES` or `DEPENDENCY_HASHES` encoding's networks and dependencies do not pair up.
    /// @param networksLength How many network lists were encoded.
    /// @param dependenciesLength How many dependencies were encoded.
    error DependenciesLengthMismatch(uint256 networksLength, uint256 dependenciesLength);

    /// Thrown when a `DEPENDENCIES` or `DEPENDENCY_HASHES` encoding points outside itself or holds an address wider
    /// than 160 bits.
    error DependenciesMalformed();

    /// Thrown when the per-network step data, expected addresses or derived addresses handed to
    /// `deployStepToNetworks` do not pair up with its networks.
    /// @param networksLength How many networks were given.
    /// @param deployStepDataLength How many step data entries were given.
    /// @param expectedAddressesLength How many expected addresses were given.
    /// @param derivedAddressesLength How many derived addresses were given.
    error DeployStepNetworksMismatch(
        uint256 networksLength,
        uint256 deployStepDataLength,
        uint256 expectedAddressesLength,
        uint256 derivedAddressesLength
    );

    /// Thrown when a declared network name has no entry in
    /// `supportedNetworkConfigs()`. The catalogue is where a network's chain
    /// id, explorer and default endpoint come from, so a name it says nothing
    /// about is a name the generated config cannot state anything for — and
    /// emitting the name alone is an `[etherscan]` entry with no `chain`,
    /// which takes `--verify` down for every other entry in the section.
    ///
    /// This is the refusal that replaces comparing two hand-maintained lists:
    /// a declaration naming a network this package does not support is red on
    /// the build that generates from it rather than on an assertion somebody
    /// had to think of.
    /// @param network The declared name with no catalogue entry.
    error NetworkNotInCatalogue(string network);
    error ChainIdNotInCatalogue(uint256 chainId);

    /// Thrown when the chain id a network's catalogue entry declares is not the chain id the
    /// endpoint bound to its `[rpc_endpoints]` alias reports.
    /// @param network The network name, as configured in `[rpc_endpoints]`.
    /// @param declared The chain id the catalogue entry states.
    /// @param reported The chain id the endpoint answers with.
    error NetworkChainIdMismatch(string network, uint256 declared, uint256 reported);

    /// Thrown when an address that must hold a deployment has no code on a network.
    /// @param network The network name, as configured in `[rpc_endpoints]`.
    /// @param deployedAddress The address that should hold the deployment.
    error NotDeployedOnNetwork(string network, address deployedAddress);

    /// Thrown when an address holds code other than the deployment's on a network.
    /// @param network The network name, as configured in `[rpc_endpoints]`.
    /// @param deployedAddress The address checked.
    /// @param expectedCodeHash The deployment's code hash.
    /// @param actualCodeHash The code hash at the address on this network.
    error CodeHashMismatchOnNetwork(
        string network, address deployedAddress, bytes32 expectedCodeHash, bytes32 actualCodeHash
    );

    /// Thrown when a deployed contract holds an address other than the one the
    /// deployment expects, on a network.
    error UnexpectedResolvedAddress(string network, address target, uint256 index, address expected, address actual);

    /// Thrown when the read calls and expected addresses of a post-deploy check
    /// do not pair up.
    error ResolvedAddressesLengthMismatch(uint256 readCallsLength, uint256 expectedAddressesLength);

    /// Thrown when a post-deploy check is given no reads. A check with nothing
    /// to read passes on every network having asserted nothing, which is
    /// indistinguishable from every read checking out.
    error NoResolvedAddressReads(address target);

    /// Thrown when a post-deploy read reverts, or answers with something that is
    /// not a single address-sized word.
    error ResolvedAddressReadFailed(string network, address target, uint256 index, bytes returnData);

    /// Thrown when a deployed contract answers a read with bytes other than the
    /// ones the deployment expects, on a network.
    /// @param network The network the read was made on.
    /// @param target The deployed contract that was read.
    /// @param index The position of the read in the read calls.
    /// @param expected The bytes the deployment expects.
    /// @param actual The bytes the read answered.
    error UnexpectedResolvedValue(string network, address target, uint256 index, bytes expected, bytes actual);

    /// Thrown when the read calls and expected values of a post-deploy check do
    /// not pair up.
    /// @param readCallsLength The number of read calls.
    /// @param expectedValuesLength The number of expected values.
    error ResolvedValuesLengthMismatch(uint256 readCallsLength, uint256 expectedValuesLength);

    /// Thrown when a value check is given no reads, for the reason
    /// `NoResolvedAddressReads` gives.
    /// @param target The deployed contract the check was for.
    error NoResolvedValueReads(address target);

    /// Thrown when a post-deploy value read reverts or answers nothing.
    /// @param network The network the read was made on.
    /// @param target The deployed contract that was read.
    /// @param index The position of the read in the read calls.
    /// @param returnData What the read returned, the revert data if it reverted.
    error ResolvedValueReadFailed(string network, address target, uint256 index, bytes returnData);

    /// Zoltu factory is the same on every network.
    address constant ZOLTU_FACTORY = 0x7A0D94F55792C434d74a40883C6ed8545E406D12;

    /// Expected codehash of the Zoltu factory contract.
    bytes32 constant ZOLTU_FACTORY_CODEHASH = 0x5acaad953250bec20933f7c72a25bb03bfa54767ebd3a750396276512c46a79c;

    /// Runtime bytecode of the Zoltu factory, for use with `vm.etch`.
    bytes constant ZOLTU_FACTORY_BYTECODE = hex"60003681823780368234f58015156014578182fd5b80825250506014600cf3";

    /// Config name for Arbitrum One network.
    string constant ARBITRUM_ONE = "arbitrum";

    /// Config name for Base network.
    string constant BASE = "base";

    /// Config name for BNB Smart Chain (chain id 56). The Zoltu factory is
    /// deployed there with the canonical runtime, so deterministic deploys
    /// land at the same addresses as on every other supported network.
    string constant BSC = "bsc";

    /// Config name for Base Sepolia testnet.
    string constant BASE_SEPOLIA = "base_sepolia";

    /// Config name for Ethereum mainnet.
    string constant ETHEREUM = "ethereum";

    /// Config name for Flare network.
    string constant FLARE = "flare";

    /// Config name for HyperEVM network.
    string constant HYPEREVM = "hyperevm";

    /// Config name for Polygon network.
    string constant POLYGON = "polygon";

    /// Config name for Robinhood Chain (chain id 4663), an Arbitrum Orbit L2
    /// settling to Ethereum. The Zoltu factory is deployed there with the
    /// canonical runtime, so deterministic deploys land at the same addresses
    /// as on every other supported network.
    string constant ROBINHOOD = "robinhood";

    /// Config name for 0G mainnet (chain id 16661). Spelled `zerog` because a
    /// name starting with a digit cannot be the `ZEROG_RPC_URL` env var the
    /// alias maps to. The Zoltu factory is deployed there with the canonical
    /// runtime, so deterministic deploys land at the same addresses as on every
    /// other supported network.
    string constant ZEROG = "zerog";

    /// Etches the Zoltu factory bytecode into the factory address. Useful for
    /// networks where the factory is not yet deployed.
    /// @param vm The Vm instance to use for etching.
    function etchZoltuFactory(Vm vm) internal {
        vm.etch(ZOLTU_FACTORY, ZOLTU_FACTORY_BYTECODE);
    }

    /// Deploys the given creation code via the Zoltu factory in the current
    /// EVM, etching the factory first so the deploy does not depend on the
    /// factory already being there. A local EVM and a simulated fork are what
    /// it is for: the etch is a cheatcode, so a broadcast never carries it.
    /// @param vm The Vm instance to etch the factory with.
    /// @param creationCode The creation code to deploy.
    /// @return The address of the deployed contract.
    function etchAndDeployZoltu(Vm vm, bytes memory creationCode) internal returns (address) {
        etchZoltuFactory(vm);
        return deployZoltu(creationCode);
    }

    /// @param derived A suite's derivation.
    /// @param chainId The chain.
    /// @return The code hash derived for the suite on `chainId`, refusing `NotDerivedOnChain` where there is none.
    function derivedBytecodeHash(DerivedDeploy memory derived, uint256 chainId) internal pure returns (bytes32) {
        for (uint256 i = 0; i < derived.chainIds.length; i++) {
            if (derived.chainIds[i] == chainId && derived.deployedAddresses[i] != address(0)) {
                return derived.bytecodeHashes[i];
            }
        }
        revert NotDerivedOnChain(derived.suite, chainId);
    }

    /// Derives the address the Zoltu factory deploys the given creation code
    /// to. The factory is CREATE2 over its calldata with a zero salt, so the
    /// address is a pure function of the creation code and is identical on
    /// every network.
    /// @param creationCode The creation code to derive the address for.
    /// @return The address the creation code deploys to.
    function zoltuAddress(bytes memory creationCode) internal pure returns (address) {
        return zoltuAddressOfCodeHash(keccak256(creationCode));
    }

    /// @param creationCodeHash `keccak256` of the creation code.
    /// @return The address the Zoltu factory deploys that creation code to.
    function zoltuAddressOfCodeHash(bytes32 creationCodeHash) internal pure returns (address) {
        return address(
            uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), ZOLTU_FACTORY, bytes32(0), creationCodeHash))))
        );
    }

    /// Deploys the given creation code via the Zoltu factory.
    /// Handles the return data and errors appropriately.
    /// @param creationCode The creation code to deploy.
    /// @return The address of the deployed contract.
    function deployZoltu(bytes memory creationCode) internal returns (address) {
        address zoltuFactory = ZOLTU_FACTORY;
        address deployedAddress;
        bool success;
        assembly ("memory-safe") {
            // Zero scratch space so mload(0) reads a clean 32-byte word.
            mstore(0, 0)
            // The Zoltu factory returns a raw 20-byte address (not ABI-encoded).
            // Writing 20 bytes at offset 12 (= 32 - 20) right-aligns the address
            // in scratch space so that mload(0) produces a correctly padded value.
            success := call(gas(), zoltuFactory, 0, add(creationCode, 0x20), mload(creationCode), 12, 20)
            // The EVM copies revert data into the output region too, so only a
            // successful call leaves an address there. A failed call leaves
            // `deployedAddress` zero rather than reporting revert bytes as an
            // address.
            if success { deployedAddress := mload(0) }
        }
        if (!success || deployedAddress == address(0) || deployedAddress.code.length == 0) {
            console2.log("Zoltu deployment failed. Success:", success, "Deployed Address:", deployedAddress);
            console2.log("Code length at Deployed Address:", deployedAddress.code.length);
            console2.log("Codehash at Deployed Address:");
            console2.logBytes32(deployedAddress.codehash);
            revert DeployFailed(success, deployedAddress);
        }
        return deployedAddress;
    }

    /// Creates a fork for every network, returning their ids in list order.
    /// Nothing is selected here: the caller selects each in turn.
    ///
    /// Creating them all BEFORE the first one is selected is the whole point.
    /// Foundry captures the account set of the pre-fork EVM when the first fork
    /// is selected, and seeds every fork CREATED after that capture with it, so
    /// any address the calling script touched beforehand is carried onto the
    /// second and later networks as the empty account the default 31337 EVM has
    /// for it. A `dep.code.length` read added to a deploy script for logging is
    /// enough. Forks created before the capture read their chain, which is why
    /// the first network was always right and every one after it was wrong.
    ///
    /// Closed here rather than by a rule about what a deploy script may read,
    /// because the trap is invisible from where a consumer sits: the read is
    /// ordinary, the failure names a real address on a network that really has
    /// it, and nothing connects the two.
    /// @param vm The Vm instance to fork with.
    /// @param networks The network names to fork, as `[rpc_endpoints]` aliases.
    /// @return The fork id of each network, positionally paired.
    function createForks(Vm vm, string[] memory networks) internal returns (uint256[] memory) {
        uint256[] memory forkIds = new uint256[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            forkIds[i] = vm.createFork(networks[i]);
        }
        return forkIds;
    }

    /// Every network Rain deployments support, with everything the generated
    /// config states about each.
    ///
    /// The CATALOGUE: what is true of a network, not which networks a repo
    /// deals with. That second question is
    /// `RainDeploySuitesBase.supportedNetworks()`, the one hook on the
    /// declaration both sides read, and this is what its names select from —
    /// `declaredNetworkConfigs` is the selection, `LibRainDeployConfig` writes
    /// the config sections from it, and `RainDeployVerifyChain` forks it. So
    /// the config cannot disagree with the declaration without `Git is clean`
    /// failing the tree that says so, and there is nothing left for a test to
    /// compare.
    ///
    /// Deriving the catalogue from the config instead would be the same facts
    /// spelled once as well, and wrong: a repo that deleted an alias would
    /// deploy to and verify fewer chains, green, because the thing that would
    /// notice reads the same file.
    /// @return The supported networks.
    function supportedNetworkConfigs() internal pure returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory networks = new SupportedNetwork[](10);
        networks[0] = SupportedNetwork({
            name: ARBITRUM_ONE,
            chainId: 42161,
            explorerUrl: "",
            defaultRpcUrl: "https://arb1.arbitrum.io/rpc",
            graphNetwork: "arbitrum-one"
        });
        networks[1] = SupportedNetwork({
            name: BASE, chainId: 8453, explorerUrl: "", defaultRpcUrl: "https://mainnet.base.org", graphNetwork: "base"
        });
        networks[2] = SupportedNetwork({
            name: BASE_SEPOLIA,
            chainId: 84532,
            explorerUrl: "",
            defaultRpcUrl: "https://sepolia.base.org",
            graphNetwork: "base-sepolia"
        });
        networks[3] = SupportedNetwork({
            name: BSC,
            chainId: 56,
            explorerUrl: "",
            defaultRpcUrl: "https://bsc-dataseed.binance.org",
            graphNetwork: "bsc"
        });
        networks[4] = SupportedNetwork({
            name: ETHEREUM,
            chainId: 1,
            explorerUrl: "",
            defaultRpcUrl: "https://eth-pokt.nodies.app",
            graphNetwork: "mainnet"
        });
        networks[5] = SupportedNetwork({
            name: FLARE,
            chainId: 14,
            explorerUrl: "",
            defaultRpcUrl: "https://flare-api.flare.network/ext/C/rpc",
            graphNetwork: "flare"
        });
        networks[6] = SupportedNetwork({
            name: HYPEREVM,
            chainId: 999,
            explorerUrl: "",
            defaultRpcUrl: "https://rpc.hyperliquid.xyz/evm",
            graphNetwork: "hyperevm"
        });
        networks[7] = SupportedNetwork({
            name: POLYGON,
            chainId: 137,
            explorerUrl: "",
            defaultRpcUrl: "https://polygon-bor-rpc.publicnode.com",
            graphNetwork: "matic"
        });
        // Robinhood Chain is not indexed by Etherscan V2, so `--verify` is
        // pointed at its Blockscout explorer, which speaks the Etherscan API
        // and ignores the key. Blockscout sits behind a browser challenge that
        // has rejected non-browser clients, so if `--verify` fails on this
        // network after a broadcast, verify afterwards through Sourcify (which
        // supports 4663 and which Blockscout imports):
        // `forge verify-contract --verifier sourcify --chain 4663 ...`.
        networks[8] = SupportedNetwork({
            name: ROBINHOOD,
            chainId: 4663,
            explorerUrl: "https://robinhoodchain.blockscout.com/api",
            defaultRpcUrl: "https://rpc.mainnet.chain.robinhood.com",
            graphNetwork: "robinhood"
        });
        // 0G is not indexed by Etherscan V2, so `--verify` is pointed at its
        // chainscan explorer, which speaks the Etherscan API and ignores the
        // key. forge still needs a non-empty key or it drops the entry, so CI
        // passes `PLACEHOLDER`.
        // Sourcify also supports 16661 as a fallback:
        // `forge verify-contract --verifier sourcify --chain 16661 ...`.
        networks[9] = SupportedNetwork({
            name: ZEROG,
            chainId: 16661,
            explorerUrl: "https://chainscan.0g.ai/open/api",
            defaultRpcUrl: "https://evmrpc.0g.ai",
            graphNetwork: "0g"
        });
        return networks;
    }

    /// The names of the networks currently supported by Rain deployments, in
    /// catalogue order.
    /// @return The list of supported network names.
    function supportedNetworks() internal pure returns (string[] memory) {
        SupportedNetwork[] memory configs = supportedNetworkConfigs();
        string[] memory networks = new string[](configs.length);
        for (uint256 i = 0; i < configs.length; i++) {
            networks[i] = configs[i].name;
        }
        return networks;
    }

    /// The catalogue entries a declaration names, in the order it names them.
    ///
    /// Everything generated or forked per network goes through here, so a
    /// declaration that narrows `supportedNetworks()` narrows the config, the
    /// chain id checks and the deploy together, from one answer. The names a
    /// repo declares are the selection and the catalogue is the facts, so there
    /// are never two statements of either to drift apart.
    ///
    /// A name the catalogue says nothing about is refused rather than skipped:
    /// skipping it would generate config for fewer networks than the repo
    /// deploys to and verifies on, which is the silent green the whole
    /// mechanism exists to remove.
    /// @param networks The declared network names.
    /// @return The catalogue entry for each, in declaration order.
    function declaredNetworkConfigs(string[] memory networks) internal pure returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory catalogue = supportedNetworkConfigs();
        SupportedNetwork[] memory declared = new SupportedNetwork[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            bool found = false;
            for (uint256 j = 0; j < catalogue.length; j++) {
                if (keccak256(bytes(networks[i])) == keccak256(bytes(catalogue[j].name))) {
                    declared[i] = catalogue[j];
                    found = true;
                    break;
                }
            }
            if (!found) {
                revert NetworkNotInCatalogue(networks[i]);
            }
        }
        return declared;
    }

    /// The catalogue entry of a chain id.
    function networkOfChainId(uint256 chainId) internal pure returns (SupportedNetwork memory) {
        SupportedNetwork[] memory catalogue = supportedNetworkConfigs();
        for (uint256 i = 0; i < catalogue.length; i++) {
            if (catalogue[i].chainId == chainId) {
                return catalogue[i];
            }
        }
        revert ChainIdNotInCatalogue(chainId);
    }

    /// The name of each network, in order.
    /// @param networks The networks.
    /// @return Each network's name, positionally paired with `networks`.
    function networkNames(SupportedNetwork[] memory networks) internal pure returns (string[] memory) {
        string[] memory names = new string[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            names[i] = networks[i].name;
        }
        return names;
    }

    /// The chain id of each network, in order.
    /// @param networks The networks.
    /// @return Each network's chain id, positionally paired with `networks`.
    function networkChainIds(SupportedNetwork[] memory networks) internal pure returns (uint256[] memory) {
        uint256[] memory chainIds = new uint256[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            chainIds[i] = networks[i].chainId;
        }
        return chainIds;
    }

    /// @param networks The networks.
    /// @param chainId The chain id.
    /// @return Whether one of `networks` has `chainId`.
    function hasChainId(SupportedNetwork[] memory networks, uint256 chainId) internal pure returns (bool) {
        for (uint256 i = 0; i < networks.length; i++) {
            if (networks[i].chainId == chainId) {
                return true;
            }
        }
        return false;
    }

    /// Requires the currently selected fork to report the chain id a network's catalogue entry
    /// declares.
    /// @param network The catalogue entry of the network the selected fork is meant to be.
    function checkNetworkChainId(SupportedNetwork memory network) internal view {
        if (block.chainid != network.chainId) {
            revert NetworkChainIdMismatch(network.name, network.chainId, block.chainid);
        }
    }

    /// The selected fork MUST hold code at `deployedAddress` hashing to `expectedCodeHash`.
    /// @param network The network name, for the refusal to name.
    /// @param deployedAddress The address that must hold the deployment.
    /// @param expectedCodeHash The deployment's code hash.
    function checkDeployedCode(string memory network, address deployedAddress, bytes32 expectedCodeHash) internal view {
        if (deployedAddress.code.length == 0) {
            revert NotDeployedOnNetwork(network, deployedAddress);
        }
        bytes32 actualCodeHash = deployedAddress.codehash;
        if (actualCodeHash != expectedCodeHash) {
            revert CodeHashMismatchOnNetwork(network, deployedAddress, expectedCodeHash, actualCodeHash);
        }
    }

    /// The read-set refusals every resolved-address check makes before it reads
    /// anything, so they are reportable without an RPC round trip.
    ///
    /// An empty read set is REFUSED: a check with nothing to read returns having
    /// asserted nothing, which no caller can tell from every read checking out.
    /// Checked AFTER pairing, because the empty pair is the one mispairing that
    /// pairing cannot see — zero against zero says nothing.
    /// @param target The deployed contract the reads are aimed at, for the
    /// refusal to name.
    /// @param readCalls The calldata for each read.
    /// @param expectedAddresses The address each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedAddressReads(address target, bytes[] memory readCalls, address[] memory expectedAddresses)
        private
        pure
    {
        if (readCalls.length != expectedAddresses.length) {
            revert ResolvedAddressesLengthMismatch(readCalls.length, expectedAddresses.length);
        }
        if (readCalls.length == 0) {
            revert NoResolvedAddressReads(target);
        }
    }

    /// Asserts that an already-deployed contract holds the addresses the
    /// deployment expects, on whichever network is currently selected.
    ///
    /// This runs AFTER the deploy, deliberately. What it checks is state the
    /// deployed contract has already settled — a value it resolved once, in its
    /// constructor, and stored — so nothing it reads can move underneath it. The
    /// same check run BEFORE a deploy would be worth nothing: it would read a
    /// source that can change between the check and the constructor that
    /// consumes it.
    ///
    /// It is deliberately source-agnostic. It says the deployed contract holds
    /// the expected address, not where that address came from, because the
    /// config registry is only one way a deployment acquires one, and because
    /// re-reading the registry here would assert a value that can move rather
    /// than the value this deployment actually took.
    ///
    /// Only the consumer knows where it stored what it resolved, so the consumer
    /// supplies the reads. Each entry in `readCalls` is static-called against
    /// `target` and MUST answer with exactly one address.
    /// @param network The network name, for the error only.
    /// @param target The deployed contract to read.
    /// @param readCalls The calldata for each read, e.g.
    /// `abi.encodeCall(IERC5313.owner, ())`.
    /// @param expectedAddresses The address each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedAddresses(
        string memory network,
        address target,
        bytes[] memory readCalls,
        address[] memory expectedAddresses
    ) internal view {
        checkResolvedAddressReads(target, readCalls, expectedAddresses);
        for (uint256 i = 0; i < readCalls.length; i++) {
            // The consumer supplies the reads, so the call is low level by
            // construction: there is no interface here to call through. Excluded
            // at the site rather than repo-wide so a low-level call added
            // anywhere else is still reported.
            // slither-disable-next-line low-level-calls
            (bool success, bytes memory returnData) = target.staticcall(readCalls[i]);
            // A read that reverts, answers nothing (no code at `target`), or
            // answers something that is not one word cannot be compared, and is
            // never a pass.
            if (!success || returnData.length != 0x20) {
                revert ResolvedAddressReadFailed(network, target, i, returnData);
            }
            // Decoded as a word and range checked here rather than decoded as an
            // address, because `abi.decode(_, (address))` reverts with no data
            // of its own when the word's upper 96 bits are dirty. A read that
            // answers with a word that is not an address is exactly the case
            // `ResolvedAddressReadFailed` is for, so it is reported as that
            // rather than as a bare revert nothing can diagnose.
            uint256 word = abi.decode(returnData, (uint256));
            if (word > type(uint160).max) {
                revert ResolvedAddressReadFailed(network, target, i, returnData);
            }
            // Casting to `uint160` is safe because the range check directly
            // above rejects every word with dirty upper 96 bits, so the low 160
            // bits are the whole of the word and the cast keeps every one.
            // Excluded at the site rather than repo-wide so an unchecked cast
            // added anywhere else is still reported.
            // forge-lint: disable-next-line(unsafe-typecast)
            address actual = address(uint160(word));
            if (actual != expectedAddresses[i]) {
                revert UnexpectedResolvedAddress(network, target, i, expectedAddresses[i], actual);
            }
        }
    }

    /// The fork checks' network refusals: an empty network set, and fork ids
    /// not paired one to one with the networks.
    /// @param networks The network names.
    /// @param forkIds The fork ids, positionally paired with `networks`.
    function checkNetworkForks(string[] memory networks, uint256[] memory forkIds) private pure {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        if (forkIds.length != networks.length) {
            revert ForkIdsLengthMismatch(networks.length, forkIds.length);
        }
    }

    /// SIMULATION verification: runs `checkResolvedAddresses` on forks that
    /// ALREADY EXIST, which `deployToNetworks` returns the ids for.
    ///
    /// A deploy script broadcasts nothing itself — it simulates on each fork and
    /// records transactions, and forge submits them only once the script has
    /// returned. So during the script the deployment exists on the deploy's own
    /// forks and nowhere else, and this is the only way a first-time deploy can
    /// be verified in the run that deploys it. Once the transactions confirm,
    /// `checkResolvedAddressesOnNetworks` is the stage to use.
    ///
    /// An empty network set, an unpaired fork id list and an empty read set are
    /// all REFUSED before any fork is selected.
    /// @param vm The Vm instance to select forks with.
    /// @param networks The list of network names to check, naming the fork ids
    /// positionally. The name is what a failure reports.
    /// @param forkIds The fork to check each network on, positionally paired
    /// with `networks`.
    /// @param target The deployed contract to read on each network.
    /// @param readCalls The calldata for each read.
    /// @param expectedAddresses The address each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedAddressesOnForks(
        Vm vm,
        string[] memory networks,
        uint256[] memory forkIds,
        address target,
        bytes[] memory readCalls,
        address[] memory expectedAddresses
    ) internal {
        checkNetworkForks(networks, forkIds);
        checkResolvedAddressReads(target, readCalls, expectedAddresses);
        for (uint256 i = 0; i < networks.length; i++) {
            vm.selectFork(forkIds[i]);
            console2.log("Checking resolved addresses on network:", networks[i]);
            checkResolvedAddresses(networks[i], target, readCalls, expectedAddresses);
        }
    }

    /// CONFIRMED-DEPLOYMENT verification: runs `checkResolvedAddresses` on a
    /// FRESH fork of every network, a run of its own once the deploy's
    /// transactions have been mined. A network holding something other than
    /// expected is a burned deterministic address, found while nothing points
    /// at it yet.
    ///
    /// It CANNOT verify a deploy made earlier in the same script. Nothing is
    /// mined when `deployAndBroadcast` returns, so a fresh fork has no code at
    /// the address, every read answers nothing, and `ResolvedAddressReadFailed`
    /// takes the run down before forge submits what it collected. Same-script
    /// verification is `checkResolvedAddressesOnForks`, on the ids the deploy
    /// hands back.
    ///
    /// An empty network set and an empty read set are both REFUSED before
    /// anything is forked.
    /// @param vm The Vm instance to use for forking.
    /// @param networks The list of network names to check.
    /// @param target The deployed contract to read on each network.
    /// @param readCalls The calldata for each read.
    /// @param expectedAddresses The address each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedAddressesOnNetworks(
        Vm vm,
        string[] memory networks,
        address target,
        bytes[] memory readCalls,
        address[] memory expectedAddresses
    ) internal {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        // Repeated here rather than left to the fork loop, so a mispaired or
        // empty read set is reported without an RPC round trip.
        checkResolvedAddressReads(target, readCalls, expectedAddresses);
        checkResolvedAddressesOnForks(vm, networks, createForks(vm, networks), target, readCalls, expectedAddresses);
    }

    /// The value checks' read-set refusals, for the reasons
    /// `checkResolvedAddressReads` gives.
    /// @param target The deployed contract the reads are aimed at, for the
    /// refusal to name.
    /// @param readCalls The calldata for each read.
    /// @param expectedValues The return data each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedValueReads(address target, bytes[] memory readCalls, bytes[] memory expectedValues)
        private
        pure
    {
        if (readCalls.length != expectedValues.length) {
            revert ResolvedValuesLengthMismatch(readCalls.length, expectedValues.length);
        }
        if (readCalls.length == 0) {
            revert NoResolvedValueReads(target);
        }
    }

    /// `checkResolvedAddresses` for a value of any type: each read MUST answer
    /// with exactly the bytes expected, e.g. `abi.encode(uint256(3))` for a
    /// threshold or `abi.encode(signers)` for an `address[]`. A `bytes` or
    /// `string` getter answers `abi.encode(raw)`, not `raw`.
    /// @param network The network name, for the error only.
    /// @param target The deployed contract to read.
    /// @param readCalls The calldata for each read.
    /// @param expectedValues The return data each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedValues(
        string memory network,
        address target,
        bytes[] memory readCalls,
        bytes[] memory expectedValues
    ) internal view {
        checkResolvedValueReads(target, readCalls, expectedValues);
        for (uint256 i = 0; i < readCalls.length; i++) {
            // slither-disable-next-line low-level-calls
            (bool success, bytes memory returnData) = target.staticcall(readCalls[i]);
            // A codeless `target`, or a read of a function returning nothing,
            // answers empty: a failed read, never a match, so an empty expected
            // value can never pass.
            if (!success || returnData.length == 0) {
                revert ResolvedValueReadFailed(network, target, i, returnData);
            }
            if (keccak256(returnData) != keccak256(expectedValues[i])) {
                revert UnexpectedResolvedValue(network, target, i, expectedValues[i], returnData);
            }
        }
    }

    /// SIMULATION verification for `checkResolvedValues`, on the forks the
    /// deploy simulated on, as `checkResolvedAddressesOnForks` is for
    /// addresses. Mispaired networks and forks, and a mispaired or empty read
    /// set, are refused before any fork is selected.
    /// @param vm The Vm instance to select forks with.
    /// @param networks The list of network names to check.
    /// @param forkIds The fork to check each network on, positionally paired
    /// with `networks`.
    /// @param target The deployed contract to read on each network.
    /// @param readCalls The calldata for each read.
    /// @param expectedValues The return data each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedValuesOnForks(
        Vm vm,
        string[] memory networks,
        uint256[] memory forkIds,
        address target,
        bytes[] memory readCalls,
        bytes[] memory expectedValues
    ) internal {
        checkNetworkForks(networks, forkIds);
        checkResolvedValueReads(target, readCalls, expectedValues);
        for (uint256 i = 0; i < networks.length; i++) {
            vm.selectFork(forkIds[i]);
            console2.log("Checking resolved values on network:", networks[i]);
            checkResolvedValues(networks[i], target, readCalls, expectedValues);
        }
    }

    /// CONFIRMED-DEPLOYMENT verification for `checkResolvedValues`, on a FRESH
    /// fork of every network, as `checkResolvedAddressesOnNetworks` is for
    /// addresses. An empty network set and a mispaired or empty read set are
    /// refused before anything is forked. Every fork is created before the
    /// first is selected. In the same script as the deploy it reads no code at
    /// the address and reverts `ResolvedValueReadFailed`.
    /// @param vm The Vm instance to use for forking.
    /// @param networks The list of network names to check.
    /// @param target The deployed contract to read on each network.
    /// @param readCalls The calldata for each read.
    /// @param expectedValues The return data each read MUST answer with,
    /// positionally paired with `readCalls`.
    function checkResolvedValuesOnNetworks(
        Vm vm,
        string[] memory networks,
        address target,
        bytes[] memory readCalls,
        bytes[] memory expectedValues
    ) internal {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        // Repeated here rather than left to the fork loop, so a mispaired or
        // empty read set is reported without an RPC round trip.
        checkResolvedValueReads(target, readCalls, expectedValues);
        checkResolvedValuesOnForks(vm, networks, createForks(vm, networks), target, readCalls, expectedValues);
    }

    /// What the ZOLTU mechanism needs on a network before it can deploy there.
    /// @param network The network being checked, for the refusal to name.
    function checkZoltuFactory(string memory network) internal view {
        console2.log(" - Zoltu Factory:", ZOLTU_FACTORY);
        if (ZOLTU_FACTORY.code.length == 0) {
            revert MissingDependency(network, ZOLTU_FACTORY);
        }
        if (ZOLTU_FACTORY.codehash != ZOLTU_FACTORY_CODEHASH) {
            revert DependencyChanged(network, ZOLTU_FACTORY, ZOLTU_FACTORY_CODEHASH, ZOLTU_FACTORY.codehash);
        }
    }

    /// Every DECLARED dependency that MUST already be on a network before the suite declaring it is
    /// broadcast there, with the code its declaration carries.
    /// @param network The network being checked, for the refusal to name.
    /// @param dependencies The declared dependencies.
    function checkDeclaredDependencies(string memory network, DeployDependency[] memory dependencies) internal view {
        for (uint256 j = 0; j < dependencies.length; j++) {
            address dependency = dependencies[j].deployedAddress;
            console2.log(" - Dependency:", dependency);
            if (dependency.code.length == 0) {
                revert MissingDependency(network, dependency);
            }
            bytes32 expectedDependencyCodeHash = dependencies[j].codeHash;
            if (dependency.codehash != expectedDependencyCodeHash) {
                revert DependencyChanged(network, dependency, expectedDependencyCodeHash, dependency.codehash);
            }
        }
    }

    /// Checks each of `dependencies` required on `network`, and none other.
    /// @param network The network being checked.
    /// @param dependencies Each dependency with the networks it is required on.
    function checkNetworkDependencies(string memory network, NetworkDependency[] memory dependencies) internal view {
        for (uint256 j = 0; j < dependencies.length; j++) {
            if (requiredOn(dependencies[j], network)) {
                DeployDependency[] memory one = new DeployDependency[](1);
                one[0] = dependencies[j].dependency;
                checkDeclaredDependencies(network, one);
            }
        }
    }

    /// @param dependency The dependency.
    /// @param network The `[rpc_endpoints]` alias.
    /// @return Whether `dependency` is required on `network`.
    function requiredOn(NetworkDependency memory dependency, string memory network) internal pure returns (bool) {
        bytes32 needle = keccak256(bytes(network));
        for (uint256 i = 0; i < dependency.networks.length; i++) {
            if (keccak256(bytes(dependency.networks[i])) == needle) {
                return true;
            }
        }
        return false;
    }

    /// Each of `dependencies` required on all of `networks`.
    /// @param dependencies The frozen record's dependencies.
    /// @param networks The networks the frozen record was released on.
    /// @return The dependencies, one entry each.
    function onNetworks(DeployDependency[] memory dependencies, string[] memory networks)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        NetworkDependency[] memory out = new NetworkDependency[](dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            out[i] = NetworkDependency(networks, dependencies[i]);
        }
        return out;
    }

    /// A record's `DEPENDENCY_HASHES` constant, decoded with each network name a view into `encoded`.
    /// @param encoded The `abi.encode`d networks and dependencies, as `encodedDependencyHashes` writes them.
    /// @return The dependencies.
    function decodedDependencyHashes(bytes memory encoded) internal pure returns (NetworkDependency[] memory) {
        uint256 base;
        assembly ("memory-safe") {
            base := add(encoded, 0x20)
        }
        uint256 end = base + encoded.length;
        uint256 networksAt = encodedOffset(base, base, end);
        uint256 dependenciesAt = encodedOffset(base, base + 0x20, end);
        uint256 count = encodedWord(networksAt, end);
        if (count != encodedWord(dependenciesAt, end)) {
            revert DependenciesLengthMismatch(count, encodedWord(dependenciesAt, end));
        }
        if (count > (end - networksAt) / 0x20 || count > (end - dependenciesAt) / 0x40) {
            revert DependenciesMalformed();
        }
        NetworkDependency[] memory out = new NetworkDependency[](count);
        for (uint256 i = 0; i < count; i++) {
            uint256 tuple = dependenciesAt + 0x20 + 0x40 * i;
            uint256 word = encodedWord(tuple, end);
            if (word > type(uint160).max) {
                revert DependenciesMalformed();
            }
            address deployedAddress;
            assembly ("memory-safe") {
                deployedAddress := word
            }
            out[i] = NetworkDependency(
                decodedNetworks(encodedOffset(networksAt + 0x20, networksAt + 0x20 * (i + 1), end), end),
                DeployDependency(deployedAddress, bytes32(encodedWord(tuple + 0x20, end)))
            );
        }
        return out;
    }

    /// A record's `DEPENDENCIES` constant, the format before `DEPENDENCY_HASHES`, decoded in place: each network name
    /// and runtime code is a view into `encoded` rather than a copy, and each code is hashed there.
    /// @param encoded The `abi.encode`d networks and `EncodedDeployDependency[]` dependencies.
    /// @return The dependencies.
    function decodedDependencies(bytes memory encoded) internal pure returns (NetworkDependency[] memory) {
        uint256 base;
        assembly ("memory-safe") {
            base := add(encoded, 0x20)
        }
        uint256 end = base + encoded.length;
        return decodedPairs(encodedOffset(base, base, end), encodedOffset(base, base + 0x20, end), end);
    }

    /// @return The network lists encoded at `networksAt` paired by index with the dependencies at `dependenciesAt`.
    function decodedPairs(uint256 networksAt, uint256 dependenciesAt, uint256 end)
        private
        pure
        returns (NetworkDependency[] memory)
    {
        uint256 count = encodedWord(networksAt, end);
        if (count != encodedWord(dependenciesAt, end)) {
            revert DependenciesLengthMismatch(count, encodedWord(dependenciesAt, end));
        }
        if (count > (end - networksAt) / 0x20) {
            revert DependenciesMalformed();
        }
        NetworkDependency[] memory out = new NetworkDependency[](count);
        for (uint256 i = 0; i < count; i++) {
            out[i] = NetworkDependency(
                decodedNetworks(encodedOffset(networksAt + 0x20, networksAt + 0x20 * (i + 1), end), end),
                decodedDependency(encodedOffset(dependenciesAt + 0x20, dependenciesAt + 0x20 * (i + 1), end), end)
            );
        }
        return out;
    }

    /// @return The `string[]` encoded at `list`, each name in place.
    function decodedNetworks(uint256 list, uint256 end) private pure returns (string[] memory) {
        uint256 names = encodedWord(list, end);
        if (names > (end - list) / 0x20) {
            revert DependenciesMalformed();
        }
        string[] memory networks = new string[](names);
        for (uint256 j = 0; j < names; j++) {
            networks[j] = string(encodedBytes(encodedOffset(list + 0x20, list + 0x20 * (j + 1), end), end));
        }
        return networks;
    }

    /// @return The `DeployDependency` encoded at `tuple`, its runtime code in place.
    function decodedDependency(uint256 tuple, uint256 end) private pure returns (DeployDependency memory) {
        uint256 word = encodedWord(tuple, end);
        if (word > type(uint160).max) {
            revert DependenciesMalformed();
        }
        address deployedAddress;
        assembly ("memory-safe") {
            deployedAddress := word
        }
        return DeployDependency(deployedAddress, keccak256(encodedBytes(encodedOffset(tuple, tuple + 0x20, end), end)));
    }

    /// @return The word at `at`, refusing `DependenciesMalformed` unless it lies before `end`.
    function encodedWord(uint256 at, uint256 end) private pure returns (uint256) {
        if (at + 0x20 > end) {
            revert DependenciesMalformed();
        }
        uint256 word;
        assembly ("memory-safe") {
            word := mload(at)
        }
        return word;
    }

    /// @return `origin` plus the offset held at `at`, refusing `DependenciesMalformed` unless it lies by `end`.
    function encodedOffset(uint256 origin, uint256 at, uint256 end) private pure returns (uint256) {
        uint256 offset = encodedWord(at, end);
        if (offset > end - origin) {
            revert DependenciesMalformed();
        }
        return origin + offset;
    }

    /// @return The length-prefixed bytes at `at`, in place, refusing `DependenciesMalformed` unless they end by `end`.
    function encodedBytes(uint256 at, uint256 end) private pure returns (bytes memory) {
        uint256 length = encodedWord(at, end);
        if (length > end - at - 0x20) {
            revert DependenciesMalformed();
        }
        bytes memory slice;
        assembly ("memory-safe") {
            slice := at
        }
        return slice;
    }

    /// The `DEPENDENCY_HASHES` encoding of `dependencies`: `abi.encode`d parallel `string[][]` networks and
    /// `DeployDependency[]`.
    /// @param dependencies The dependencies.
    /// @return The encoding.
    function encodedDependencyHashes(NetworkDependency[] memory dependencies) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](dependencies.length);
        DeployDependency[] memory deps = new DeployDependency[](dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            networks[i] = dependencies[i].networks;
            deps[i] = dependencies[i].dependency;
        }
        return abi.encode(networks, deps);
    }

    /// The ZOLTU mechanism as a `deployStepToNetworks` step.
    /// @param vm The Vm instance to broadcast with.
    /// @param network The network being deployed to, for a refusal to name.
    /// @param deployer The deployer address to broadcast as.
    /// @param creationCode The step data.
    /// @return The address the Zoltu factory deployed to.
    function zoltuDeployStep(Vm vm, string memory network, address deployer, bytes memory creationCode)
        internal
        returns (address)
    {
        checkZoltuFactory(network);

        console2.log(" - Deploying via Zoltu");
        vm.startBroadcast(deployer);
        address zoltuDeployedAddress = deployZoltu(creationCode);
        vm.stopBroadcast();
        return zoltuDeployedAddress;
    }

    /// Refuses an empty network set, step data, expected or derived addresses not paired one to one with `networks`,
    /// and any derived address that is not its expected address.
    /// @param networks The networks, as catalogue entries.
    /// @param deploys The per-network step data, expected and derived addresses.
    function checkNetworkDeploys(SupportedNetwork[] memory networks, NetworkDeploys memory deploys) internal pure {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        if (
            deploys.deployStepData.length != networks.length || deploys.expectedAddresses.length != networks.length
                || deploys.derivedAddresses.length != networks.length
        ) {
            revert DeployStepNetworksMismatch(
                networks.length,
                deploys.deployStepData.length,
                deploys.expectedAddresses.length,
                deploys.derivedAddresses.length
            );
        }
        for (uint256 i = 0; i < networks.length; i++) {
            if (deploys.derivedAddresses[i] != deploys.expectedAddresses[i]) {
                revert UnexpectedDeployedAddress(deploys.expectedAddresses[i], deploys.derivedAddresses[i]);
            }
        }
    }

    /// Selects `forkId` and refuses it unless it is `network`'s chain with every declared dependency in place.
    /// @param vm The Vm instance to select the fork with.
    /// @param network The network, as a catalogue entry.
    /// @param forkId Its fork.
    /// @param dependencies Those required on `network` checked whether the step deploys or not.
    function selectCheckedFork(
        Vm vm,
        SupportedNetwork memory network,
        uint256 forkId,
        NetworkDependency[] memory dependencies
    ) internal {
        selectNetworkFork(vm, network, forkId);
        checkNetworkDependencies(network.name, dependencies);
    }

    /// Selects `forkId` and refuses it unless it is `network`'s chain with every one of its own dependencies in place.
    /// @param vm The Vm instance to select the fork with.
    /// @param network The network, as a catalogue entry.
    /// @param forkId Its fork.
    /// @param dependencies `network`'s own dependencies, checked whether the step deploys or not.
    function selectCheckedFork(
        Vm vm,
        SupportedNetwork memory network,
        uint256 forkId,
        DeployDependency[] memory dependencies
    ) internal {
        selectNetworkFork(vm, network, forkId);
        checkDeclaredDependencies(network.name, dependencies);
    }

    function selectNetworkFork(Vm vm, SupportedNetwork memory network, uint256 forkId) private {
        vm.selectFork(forkId);
        console2.log("Deploying to network:", network.name);
        console2.log("Block number:", block.number);
        checkNetworkChainId(network);
    }

    /// On the selected fork, runs `deployStep` unless code is already at `expectedAddress`, then refuses any code
    /// there whose hash is not `expectedCodeHash`.
    /// @param vm The Vm instance to broadcast with.
    /// @param network The network being deployed to, for a refusal to name.
    /// @param deployer The address to broadcast as.
    /// @param deployStep Puts code at the expected address on the selected fork.
    /// @param deployStepData The step data.
    /// @param expectedAddress The address the step MUST deploy to.
    /// @param expectedCodeHash The code hash expected at `expectedAddress`.
    function deployStepToSelectedFork(
        Vm vm,
        string memory network,
        address deployer,
        function(Vm, string memory, address, bytes memory) internal returns (address) deployStep,
        bytes memory deployStepData,
        address expectedAddress,
        bytes32 expectedCodeHash
    ) internal {
        if (expectedAddress.code.length == 0) {
            address stepDeployedAddress = deployStep(vm, network, deployer, deployStepData);
            if (stepDeployedAddress != expectedAddress) {
                revert UnexpectedDeployedAddress(expectedAddress, stepDeployedAddress);
            }
        } else {
            console2.log(" - Code already exists at expected address, skipping deployment");
        }
        console2.log(" - Final Address:", expectedAddress);
        checkDeployedCode(network, expectedAddress, expectedCodeHash);
    }

    /// The one per-network loop for every mechanism, as a one-row `deployStepsToNetworks`.
    /// @param vm The Vm instance to fork and broadcast with.
    /// @param networks The networks, as catalogue entries.
    /// @param deployer The address to broadcast as.
    /// @param deployStep Puts code at the expected address on the selected fork.
    /// @param deploys The per-network step data, expected and derived addresses.
    /// @param expectedCodeHash The code hash expected on every network.
    /// @param dependencies Each checked only on the networks it is required on, deployed or not.
    /// @return The fork of each network.
    function deployStepToNetworks(
        Vm vm,
        SupportedNetwork[] memory networks,
        address deployer,
        function(Vm, string memory, address, bytes memory) internal returns (address) deployStep,
        NetworkDeploys memory deploys,
        bytes32 expectedCodeHash,
        NetworkDependency[] memory dependencies
    ) internal returns (uint256[] memory) {
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = DeployStepRow({deploys: deploys, expectedCodeHash: expectedCodeHash});
        return deployStepsToNetworks(vm, networks, deployer, deployStep, rows, dependencies);
    }

    /// Deploys every row in order on each network's one fork, so a broadcast's
    /// nonce advances across rows rather than each row replaying a fresh fork.
    /// @param vm The Vm instance to fork and broadcast with.
    /// @param networks The networks, as catalogue entries.
    /// @param deployer The address to broadcast as.
    /// @param deployStep Puts code at the expected address on the selected fork.
    /// @param rows The steps, in deploy order.
    /// @param dependencies Each checked only on the networks it is required on, deployed or not.
    /// @return The fork of each network.
    function deployStepsToNetworks(
        Vm vm,
        SupportedNetwork[] memory networks,
        address deployer,
        function(Vm, string memory, address, bytes memory) internal returns (address) deployStep,
        DeployStepRow[] memory rows,
        NetworkDependency[] memory dependencies
    ) internal returns (uint256[] memory) {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        if (rows.length == 0) {
            revert NoDeploySteps();
        }
        for (uint256 r = 0; r < rows.length; r++) {
            checkNetworkDeploys(networks, rows[r].deploys);
        }
        uint256[] memory forkIds = createForks(vm, networkNames(networks));
        for (uint256 i = 0; i < networks.length; i++) {
            selectCheckedFork(vm, networks[i], forkIds[i], dependencies);
            for (uint256 r = 0; r < rows.length; r++) {
                console2.log(" - Step:", r);
                deployStepToSelectedFork(
                    vm,
                    networks[i].name,
                    deployer,
                    deployStep,
                    rows[r].deploys.deployStepData[i],
                    rows[r].deploys.expectedAddresses[i],
                    rows[r].expectedCodeHash
                );
            }
        }
        return forkIds;
    }

    /// The same step data, expected and derived address on every network.
    /// @param networksLength How many networks.
    /// @param deployStepData The step data on every network.
    /// @param expectedAddress The expected address on every network.
    /// @param derivedAddress The derived address on every network.
    /// @return The per-network lists.
    function everyNetwork(
        uint256 networksLength,
        bytes memory deployStepData,
        address expectedAddress,
        address derivedAddress
    ) internal pure returns (NetworkDeploys memory) {
        NetworkDeploys memory deploys = NetworkDeploys({
            deployStepData: new bytes[](networksLength),
            expectedAddresses: new address[](networksLength),
            derivedAddresses: new address[](networksLength)
        });
        for (uint256 i = 0; i < networksLength; i++) {
            deploys.deployStepData[i] = deployStepData;
            deploys.expectedAddresses[i] = expectedAddress;
            deploys.derivedAddresses[i] = derivedAddress;
        }
        return deploys;
    }

    /// Deploys creation code to each network via the Zoltu factory, then prints the verify
    /// commands.
    /// @param vm The Vm instance to fork and broadcast with.
    /// @param networks The network names.
    /// @param deployer The address to broadcast as.
    /// @param creationCode The creation code.
    /// @param contractPath The contract path the verify commands name.
    /// @param expectedAddress The expected address on every network.
    /// @param expectedCodeHash The expected code hash.
    /// @param dependencies Each checked before deploying on each network it is required on.
    /// @return The deployed address.
    /// @return The fork of each network.
    function deployToNetworks(
        Vm vm,
        string[] memory networks,
        address deployer,
        bytes memory creationCode,
        string memory contractPath,
        address expectedAddress,
        bytes32 expectedCodeHash,
        NetworkDependency[] memory dependencies
    ) internal returns (address, uint256[] memory) {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        NetworkDeploys memory deploys =
            everyNetwork(networks.length, creationCode, expectedAddress, zoltuAddress(creationCode));
        uint256[] memory forkIds = deployStepToNetworks(
            vm, declaredNetworkConfigs(networks), deployer, zoltuDeployStep, deploys, expectedCodeHash, dependencies
        );
        logVerifyCommands(vm, networks, expectedAddress, contractPath);
        return (expectedAddress, forkIds);
    }

    /// Prints the `verifyCommands` for a compiled source at an address, one per network.
    /// @param vm The Vm instance to format the address with.
    /// @param networks The networks the source is deployed on.
    /// @param deployedAddress Where it is deployed on every one of them.
    /// @param contractPath The contract path the commands name.
    function logVerifyCommands(Vm vm, string[] memory networks, address deployedAddress, string memory contractPath)
        internal
        pure
    {
        string[] memory commands = verifyCommands(vm, networks, deployedAddress, contractPath);
        for (uint256 i = 0; i < commands.length; i++) {
            console2.log("manual verification command:");
            console2.log(commands[i]);
        }
    }

    /// The `forge verify-contract` command for a compiled source at an address, one per network.
    /// @param vm The Vm instance to format the address with.
    /// @param networks The networks the source is deployed on.
    /// @param deployedAddress Where it is deployed on every one of them.
    /// @param contractPath The contract path the commands name.
    /// @return The command for each network, positionally paired with `networks`.
    function verifyCommands(Vm vm, string[] memory networks, address deployedAddress, string memory contractPath)
        internal
        pure
        returns (string[] memory)
    {
        string[] memory commands = new string[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            commands[i] = string.concat(
                "forge verify-contract --chain ", networks[i], " ", vm.toString(deployedAddress), " ", contractPath
            );
        }
        return commands;
    }

    /// Deploys the given creation code via the Zoltu factory to the given
    /// networks, broadcasting the deployment transaction using the given private
    /// key.
    /// @param vm The Vm instance to use for forking and broadcasting.
    /// @param networks The list of network names to deploy to.
    /// @param deployerPrivateKey The private key to use for broadcasting.
    /// @param creationCode The creation code to deploy.
    /// @param contractPath The contract path for verification commands.
    /// @param expectedAddress The expected deterministic address, which MUST be
    /// the address the Zoltu factory derives for `creationCode`.
    /// @param expectedCodeHash The expected code hash of the deployed contract.
    /// @param dependencies The dependencies to check, each on the networks it is required on.
    /// @return The address of the deployed contract.
    /// @return The fork each network was deployed on, as
    /// `deployToNetworks` returns them.
    function deployAndBroadcast(
        Vm vm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        bytes memory creationCode,
        string memory contractPath,
        address expectedAddress,
        bytes32 expectedCodeHash,
        NetworkDependency[] memory dependencies
    ) internal returns (address, uint256[] memory) {
        if (networks.length == 0) {
            revert NoNetworks();
        }
        return deployToNetworks(
            vm,
            networks,
            rememberDeployer(vm, deployerPrivateKey),
            creationCode,
            contractPath,
            expectedAddress,
            expectedCodeHash,
            dependencies
        );
    }

    /// Takes the deploy key up as a wallet and reports the address it derives.
    /// @param vm The Vm instance to remember the key with.
    /// @param deployerPrivateKey The private key to broadcast as.
    /// @return The address the key derives.
    function rememberDeployer(Vm vm, uint256 deployerPrivateKey) internal returns (address) {
        address deployer = vm.rememberKey(deployerPrivateKey);
        console2.log("Deploying from address:", deployer);
        return deployer;
    }
}
