// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IERC5313} from "@openzeppelin-contracts-5.7.0/interfaces/IERC5313.sol";

import {
    DeployDeclaration,
    DeploySuite,
    DerivationSnapshotRevertFailed,
    RainDeploySuitesBase
} from "./RainDeploySuitesBase.sol";
import {DeployDependency, LibRainDeploy, NetworkDeploys, SupportedNetwork} from "../lib/LibRainDeploy.sol";
import {LibDeploySuiteCopy} from "../lib/LibDeploySuiteCopy.sol";
import {LibRainDeployDescribedByMeta} from "../lib/LibRainDeployDescribedByMeta.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "../lib/LibRainDeployDeclaration.sol";

/// @notice A suite deployed as the deploy key would deploy it MUST NOT answer `owner()` with a first word whose low
/// 160 bits are the deploy key. Roles, pending owners, admin slots and contracts the suite's constructors create are
/// not read.
/// @param suite The suite being broadcast.
/// @param deployed The address, deployed locally as the deploy key would, that answers `owner()` with a first word
/// whose low 160 bits are the deploy key.
error SuiteSeatsDeployKey(string suite, address deployed);

/// @notice The address a suite deploys to on a chain id MUST hold code after the local deploy, and an `owner()` that
/// succeeds there MUST return at least a word, so the seat check never passes on an address it cannot read.
/// @param suite The suite being broadcast.
/// @param deployed The address with no code, or whose `owner()` succeeded with less than a word.
/// @param chainId The chain id deployed under.
error SuiteOwnerUnreadable(string suite, address deployed, uint256 chainId);

/// @notice Every network a run deploys to MUST be one of the declaration's networks.
/// @param network The entry of `d.deployNetworks` missing from `d.networks`.
error DeployNetworkUndeclared(string network);

/// @title RainDeployBroadcast
/// @notice The broadcast, inherited rather than rewritten per repo.
abstract contract RainDeployBroadcast is RainDeploySuitesBase, Script {
    /// Broadcasts the suite `DEPLOYMENT_SUITE` names.
    ///
    /// The source anchor runs FIRST, before a suite is selected and before the
    /// key is read. A snapshot the deploy reads and nothing anchors is a deploy
    /// of unknown bytes: everything else asked of a snapshot is internal to it,
    /// and the recorded-address guard `LibRainDeploy` applies before it forks
    /// anything compares two values out of the same generated file. That guard
    /// is what catches a stale PIN; only the anchor catches a snapshot of the
    /// wrong CONTRACT, and `CREATE2` at a zero salt means the wrong bytes take
    /// their own permanent address on every chain this reaches. It is run over
    /// the whole declaration rather than over the selected suite because the
    /// declaration is what a repo maintains and regenerates as a unit — a
    /// dispatch of one suite from a tree where another candidate has gone stale
    /// is a tree nobody should be broadcasting from at all.
    ///
    /// The suite is resolved before the key is read, so a mistyped suite fails
    /// in seconds listing the valid ones rather than failing on a missing
    /// `DEPLOYMENT_KEY` and sending the reader after the wrong thing.
    ///
    /// One suite per run, deliberately. Deploying through a shared factory in a
    /// single run couples every deployment to the others' success, and a suite
    /// that depends on another needs that other to be on chain first — which
    /// `dependencies` enforces per network, and which a caller satisfies by
    /// dispatching in order.
    function run() external {
        DeployDeclaration memory d = declaration();
        checkCandidatesAnchoredToSource(d);

        DeploySuite memory suite = suiteByName(d, vm.envOr("DEPLOYMENT_SUITE", string("")));

        uint256 deployerPrivateKey = vm.envUint("DEPLOYMENT_KEY");

        checkDeployNetworksDeclared(d);
        broadcastSuite(d, suite, d.deployNetworks, deployerPrivateKey);
    }

    /// Refuses `DeployNetworkUndeclared` for the first entry of `d.deployNetworks` not in `d.networks`.
    /// @param d The declaration.
    function checkDeployNetworksDeclared(DeployDeclaration memory d) internal pure {
        for (uint256 i = 0; i < d.deployNetworks.length; i++) {
            bytes32 deployNetwork = keccak256(bytes(d.deployNetworks[i]));
            bool declared = false;
            for (uint256 j = 0; j < d.networks.length; j++) {
                if (keccak256(bytes(d.networks[j])) == deployNetwork) {
                    declared = true;
                    break;
                }
            }
            if (!declared) {
                revert DeployNetworkUndeclared(d.deployNetworks[i]);
            }
        }
    }

    /// `broadcastSuite` forking through the script's own cheatcodes.
    function broadcastSuite(
        DeployDeclaration memory d,
        DeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) internal returns (address[] memory, uint256[] memory) {
        return broadcastSuite(d, vm, suite, networks, deployerPrivateKey);
    }

    /// Broadcasts the selected suite by ITS mechanism, through the mechanism hooks — the same dispatch every
    /// verification group derives through, so what is broadcast is what was verified. `suite` is not changed.
    /// Before any fork, refuses every mechanism's `checkBroadcastSeat` on each of `seatTargets`, then a suite
    /// carrying a described-by meta with no metaboard `MetaBoardUndeclared`. Then forks each of `seatTargets`
    /// together, and refuses `checkSeatsNoDeployKey`'s refusals on those forks before broadcasting to any network, so
    /// the suite's constructor runs against each network's real state, and one network seating the deploy key
    /// refuses the broadcast to every network. Then deploys to each of `networks` on its fork from those, and once
    /// deployed on each network skips the described-by meta where its declared emission block holds the emission,
    /// refuses where that block does not, and emits where no block is declared.
    /// @param forkVm The Vm to fork and broadcast with.
    /// @param suite The selected suite, as `DEPLOYMENT_SUITE` named it.
    /// @param networks The networks to broadcast to, as `d.deployNetworks` gave them.
    /// @param deployerPrivateKey The key from `DEPLOYMENT_KEY`.
    /// @return Where the suite is on each network, positionally paired with `networks`.
    /// @return The fork each network was deployed on.
    function broadcastSuite(
        DeployDeclaration memory d,
        Vm forkVm,
        DeploySuite memory suite,
        string[] memory networks,
        uint256 deployerPrivateKey
    ) internal returns (address[] memory, uint256[] memory) {
        address deployer = vm.addr(deployerPrivateKey);
        DeploySuite memory frozen = suite;
        (DeploySuite memory candidate, bool found) = candidateOf(d, frozen.suite);
        if (!found) {
            candidate = LibDeploySuiteCopy.copy(frozen);
        }
        DeploySuite memory seated = LibDeploySuiteCopy.copy(frozen);
        addUnrecordedNetworks(d, seated, candidate, suiteChainIds(candidate));
        SupportedNetwork[] memory targets = seatTargets(seated, candidate, networks);
        for (uint256 i = 0; i < targets.length; i++) {
            checkBroadcastSeat(d, seated, targets[i].chainId, deployer);
        }
        address board = checkedMetaBoard(d, frozen);
        uint256[] memory targetForkIds = LibRainDeploy.createForks(forkVm, LibRainDeploy.networkNames(targets));
        checkSeatsNoDeployKey(d, forkVm, seated, targets, targetForkIds, deployer);
        (address[] memory deployed, uint256[] memory forkIds) = deployAndBroadcastOnForks(
            d, forkVm, networks, networkForkIds(targets, targetForkIds, networks), deployerPrivateKey, frozen, candidate
        );
        if (frozen.describedByMeta.length != 0) {
            emitDescribedByMeta(d, forkVm, networks, board, forkIds, deployed, frozen, deployer);
        }
        return (deployed, forkIds);
    }

    /// @param targets The networks forked.
    /// @param targetForkIds Their forks, positionally paired with `targets`.
    /// @param networks Networks each of whose chain id is one of `targets`'.
    /// @return The fork of each of `networks`, positionally paired.
    function networkForkIds(SupportedNetwork[] memory targets, uint256[] memory targetForkIds, string[] memory networks)
        internal
        pure
        returns (uint256[] memory)
    {
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks);
        uint256[] memory forkIds = new uint256[](configs.length);
        for (uint256 i = 0; i < configs.length; i++) {
            uint256 j = 0;
            while (targets[j].chainId != configs[i].chainId) {
                j++;
            }
            forkIds[i] = targetForkIds[j];
        }
        return forkIds;
    }

    /// On each of `networks`, selects its fork and emits `frozen`'s described-by meta to `board` unless its declared
    /// emission block holds the emission, refusing where that block does not.
    /// @param d The declaration.
    /// @param networks The networks broadcast to.
    /// @param board The metaboard.
    /// @param forkIds The fork each network was deployed on, positionally paired with `networks`.
    /// @param deployed Where the suite is on each network, positionally paired with `networks`.
    /// @param frozen The release with its recorded networks.
    /// @param deployer The deploy key's address.
    function emitDescribedByMeta(
        DeployDeclaration memory d,
        string[] memory networks,
        address board,
        uint256[] memory forkIds,
        address[] memory deployed,
        DeploySuite memory frozen,
        address deployer
    ) internal {
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks);
        for (uint256 i = 0; i < networks.length; i++) {
            vm.selectFork(forkIds[i]);
            (bool declared, uint256 blockNumber) = describedByMetaEmissionBlock(d, frozen.suite, configs[i].chainId);
            LibRainDeployDescribedByMeta.emitUnlessDeclared(
                vm,
                frozen.suite,
                networks[i],
                configs[i].chainId,
                board,
                declared,
                blockNumber,
                deployed[i],
                frozen.describedByMeta,
                deployer
            );
        }
    }

    /// Broadcasts `frozen`, with every network in play its candidate adds, to each of `networks` by its mechanism,
    /// then logs how to verify it. `frozen` is not changed.
    /// @param vm The Vm instance to broadcast with.
    /// @param networks The networks to broadcast to.
    /// @param deployerPrivateKey The deploy key.
    /// @param frozen The release with its recorded networks.
    /// @param candidate Its candidate, or a copy of `frozen` when it has none.
    /// @return Where the suite is on each network, positionally paired with `networks`.
    /// @return The fork each network was deployed on.
    function deployAndBroadcast(
        DeployDeclaration memory d,
        Vm vm,
        string[] memory networks,
        uint256 deployerPrivateKey,
        DeploySuite memory frozen,
        DeploySuite memory candidate
    ) internal returns (address[] memory, uint256[] memory) {
        if (networks.length == 0) {
            revert LibRainDeploy.NoNetworks();
        }
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(networks);
        DeploySuite memory suite = LibDeploySuiteCopy.copy(frozen);
        addUnrecordedNetworks(d, suite, candidate, LibRainDeploy.networkChainIds(configs));
        checkNetworksFrozen(d, frozen, suite, networks);
        NetworkDeploys memory deploys = networkDeploys(d, suite, configs);
        uint256[] memory forkIds = deployToConfigs(d, vm, configs, deployerPrivateKey, suite, deploys);
        logVerification(d, vm, networks, suite, deploys.expectedAddresses);
        return (deploys.expectedAddresses, forkIds);
    }

    /// `LibRainDeploy.deployStepToNetworks` with every mechanism's `checkNetworks` run before any fork, and on each
    /// network's fork, after its chain id and dependency checks and before its step, every mechanism's `checkNetwork`,
    /// the suite's `checkOnChain` at its address there, then `preDeployCheck`. A refusal aborts the broadcast.
    /// @param d The declaration.
    /// @param vm The Vm instance to broadcast with.
    /// @param configs The networks.
    /// @param deployerPrivateKey The deploy key.
    /// @param suite The suite, on every network in `configs`.
    /// @param deploys Its deploy step data and addresses on each network.
    /// @return The fork each network was deployed on.
    function deployToConfigs(
        DeployDeclaration memory d,
        Vm vm,
        SupportedNetwork[] memory configs,
        uint256 deployerPrivateKey,
        DeploySuite memory suite,
        NetworkDeploys memory deploys
    ) internal returns (uint256[] memory) {
        LibRainDeploy.checkNetworkDeploys(configs, deploys);
        address deployer = LibRainDeploy.rememberDeployer(vm, deployerPrivateKey);
        for (uint256 k = 0; k < d.mechanisms.length; k++) {
            d.mechanisms[k].checkNetworks(d, configs);
        }
        function(Vm, string memory, address, bytes memory) internal returns (address) step = deployStep(d, suite);
        uint256[] memory forkIds = LibRainDeploy.createForks(vm, LibRainDeploy.networkNames(configs));
        DeployDependency[] memory closure = LibRainDeployDeclaration.dependencyClosure(
            d, LibRainDeployDeclaration.emptyIndex(), suite, deploys.expectedAddresses
        );
        for (uint256 i = 0; i < configs.length; i++) {
            LibRainDeploy.selectCheckedFork(vm, configs[i], forkIds[i], closure);
            deployToSelectedFork(d, vm, suite, configs[i], deployer, step, deploys, i);
        }
        return forkIds;
    }

    function deployToSelectedFork(
        DeployDeclaration memory d,
        Vm vm,
        DeploySuite memory suite,
        SupportedNetwork memory config,
        address deployer,
        function(Vm, string memory, address, bytes memory) internal returns (address) step,
        NetworkDeploys memory deploys,
        uint256 i
    ) private {
        for (uint256 k = 0; k < d.mechanisms.length; k++) {
            d.mechanisms[k].checkNetwork(d, config.name, config.chainId);
        }
        checkOnChain(d, suite, config.name, config.chainId, deploys.expectedAddresses[i]);
        preDeployCheck(d, suite, config);
        bytes32 expectedHash = checkedExpectedBytecodeHash(d, suite, config.chainId);
        LibRainDeploy.deployStepToSelectedFork(
            vm, config.name, deployer, step, deploys.deployStepData[i], deploys.expectedAddresses[i], expectedHash
        );
    }

    /// Asserts `network`'s state on its selected fork before `suite` is deployed there; a revert aborts the
    /// broadcast. A no-op unless overridden.
    /// @param d The declaration.
    /// @param suite The suite about to be deployed.
    /// @param network The network whose fork is selected.
    function preDeployCheck(DeployDeclaration memory d, DeploySuite memory suite, SupportedNetwork memory network)
        internal
        virtual {}

    /// @param d The declaration.
    /// @param suite The suite, on every network in `configs`.
    /// @param configs The networks.
    /// @return The deploy step data, recorded address and derived address on each network.
    function networkDeploys(DeployDeclaration memory d, DeploySuite memory suite, SupportedNetwork[] memory configs)
        internal
        view
        returns (NetworkDeploys memory)
    {
        NetworkDeploys memory deploys = NetworkDeploys({
            deployStepData: new bytes[](configs.length),
            expectedAddresses: new address[](configs.length),
            derivedAddresses: new address[](configs.length)
        });
        for (uint256 i = 0; i < configs.length; i++) {
            deploys.deployStepData[i] = deployStepData(d, suite, configs[i].chainId);
            deploys.expectedAddresses[i] = recordedAddress(d, suite, configs[i].chainId);
            deploys.derivedAddresses[i] = deployedAddress(d, suite, configs[i].chainId);
        }
        return deploys;
    }

    /// The chain ids `checkSeatsNoDeployKey` deploys under: those of `suite`'s networks, then of `candidate`'s not
    /// among them, then of `networks` not among those, so one network seating the deploy key refuses the broadcast
    /// to every network.
    /// @param suite The suite to broadcast, with its recorded networks and every network its candidate adds.
    /// @param candidate Its candidate.
    /// @param networks The networks this broadcast reaches.
    /// @return The chain ids.
    function seatTargets(DeploySuite memory suite, DeploySuite memory candidate, string[] memory networks)
        internal
        pure
        returns (uint256[] memory)
    {
        uint256[] memory own = suiteChainIds(suite);
        uint256[] memory candidates = suiteChainIds(candidate);
        uint256[] memory dispatched = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(networks));
        uint256[] memory targets = new uint256[](own.length + candidates.length + dispatched.length);
        uint256 count = 0;
        for (uint256 i = 0; i < targets.length; i++) {
            uint256 chainId = i < own.length
                ? own[i]
                : i < own.length + candidates.length
                    ? candidates[i - own.length]
                    : dispatched[i - own.length - candidates.length];
            bool seen = false;
            for (uint256 j = 0; j < count; j++) {
                if (targets[j] == chainId) {
                    seen = true;
                    break;
                }
            }
            if (!seen) {
                targets[count++] = chainId;
            }
        }
        assembly ("memory-safe") {
            mstore(targets, count)
        }
        return targets;
    }

    /// Deploys `deployStepData` for each of `chainIds` locally, under that chain id, through the local twin of the
    /// suite's deploy step with `deployer` as sender and origin, and refuses
    /// `SuiteSeatsDeployKey` when the address deployed for that chain id answers `owner()` with a first word whose
    /// low 160 bits are `deployer`. The suite's constructor runs on the local EVM with its dependency closure
    /// etched, so it MUST succeed there under each chain id: one that reverts locally (say, by calling an undeclared
    /// contract under one chain id) refuses the broadcast to every network with its revert.
    /// @param suite The suite to broadcast, with its recorded networks and every network its candidate adds.
    /// @param chainIds The chain ids to deploy under.
    /// @param deployer The deploy key's address.
    function checkSeatsNoDeployKey(
        DeployDeclaration memory d,
        DeploySuite memory suite,
        uint256[] memory chainIds,
        address deployer
    ) internal {
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshotId = vm.snapshotState();
            vm.chainId(chainIds[i]);
            vm.startPrank(deployer, deployer);
            address deployed = deployStepDataLocally(d, index, vm, suite, chainIds[i], deployer);
            vm.stopPrank();
            // slither-disable-next-line low-level-calls
            (bool answered, bytes memory owner) = deployed.staticcall(abi.encodeCall(IERC5313.owner, ()));
            bool hasCode = deployed.code.length > 0;
            // Restores the chain id with the state.
            if (!vm.revertToState(snapshotId)) {
                revert DerivationSnapshotRevertFailed(suite.suite, snapshotId);
            }
            // A revert is a suite without `owner()`; an empty success is unreadable.
            if (!hasCode || (answered && owner.length < 0x20)) {
                revert SuiteOwnerUnreadable(suite.suite, deployed, chainIds[i]);
            }
            if (answered && address(uint160(abi.decode(owner, (uint256)))) == deployer) {
                revert SuiteSeatsDeployKey(suite.suite, deployed);
            }
        }
    }
}
