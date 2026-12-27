// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../../src/abstract/DeclaredStates.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MultiChainDeclaredStatePlanScript} from "../../concrete/MultiChainDeclaredStatePlanScript.sol";

/// Each test declares its own chain ids, so no two tests share a file.
contract DeclaredStatePlanScriptTest is Test {
    MockPlannedCallsResourceKind internal kind;

    function setUp() public {
        LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        kind = new MockPlannedCallsResourceKind();
    }

    function path(MultiChainDeclaredStatePlanScript script, uint256 chainId) internal view returns (string memory) {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), ".json");
    }

    function rootSafe(uint256 index) internal returns (address) {
        return makeAddr(vm.toString(index));
    }

    function rootSafes(uint256 count) internal returns (address[] memory) {
        address[] memory safes = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            safes[i] = rootSafe(i);
        }
        return safes;
    }

    function planScript(uint256[] memory chainIds) internal returns (MultiChainDeclaredStatePlanScript) {
        return planScript(chainIds, rootSafes(chainIds.length));
    }

    function planScript(uint256[] memory chainIds, address[] memory safes)
        internal
        returns (MultiChainDeclaredStatePlanScript)
    {
        MultiChainDeclaredStatePlanScript script = new MultiChainDeclaredStatePlanScript(chainIds, safes);
        vm.createDir(script.EXPECTED_STATE_DIR(), true);
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (vm.exists(path(script, chainIds[i]))) vm.removeFile(path(script, chainIds[i]));
        }
        return script;
    }

    function three(uint256 a, uint256 b, uint256 c) internal pure returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](3);
        ids[0] = a;
        ids[1] = b;
        ids[2] = c;
        return ids;
    }

    function assertEveryChainWritten(
        MultiChainDeclaredStatePlanScript script,
        uint256[] memory chainIds,
        string memory resourcesJson
    ) internal {
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(
                vm.readFile(path(script, chainIds[i])),
                string.concat(
                    "{\"chainId\":",
                    vm.toString(chainIds[i]),
                    ",\"rootSafe\":\"",
                    Strings.toChecksumHexString(rootSafe(i)),
                    "\",\"resources\":[",
                    resourcesJson,
                    "]}"
                )
            );
        }
    }

    /// The mock's JSON does not name the Safe, so every state's resource reads the same.
    function declareRootSafes(MultiChainDeclaredStatePlanScript script, uint256 count)
        internal
        returns (string memory)
    {
        Resource[] memory resources = new Resource[](1);
        for (uint256 i = 0; i < count; i++) {
            resources[0] = kind.declaringSafe("root safe", rootSafe(i));
            script.setResources(i, resources);
        }
        return string.concat(
            "{\"label\":\"root safe\",\"kind\":\"", kind.name(), "\",", kind.emitJson(resources[0].data), "}"
        );
    }

    function declareOnly(MultiChainDeclaredStatePlanScript script, uint256 index, address safe) internal {
        Resource[] memory resources = new Resource[](1);
        resources[0] = kind.declaringSafe("only safe", safe);
        script.setResources(index, resources);
    }

    /// Planning the state at `index` refuses on its check, so a refusal naming a root Safe came before planning.
    function declareWithFailingCheck(MultiChainDeclaredStatePlanScript script, uint256 index) internal {
        Resource[] memory resources = new Resource[](2);
        resources[0] = kind.declaringSafe("root safe", rootSafe(index));
        resources[1] = kind.resource("failing", "refused", new PlannedCall[](0));
        script.setResources(index, resources);
    }

    /// The state at `zero` has a zero root Safe, which its only resource declares.
    function planScriptWithZeroRootSafe(uint256[] memory chainIds, uint256 zero)
        internal
        returns (MultiChainDeclaredStatePlanScript)
    {
        address[] memory safes = rootSafes(chainIds.length);
        safes[zero] = address(0);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds, safes);
        declareRootSafes(script, chainIds.length);
        declareOnly(script, zero, address(0));
        return script;
    }

    function rootSafeNotDeclared(uint256 index) internal returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.RootSafeNotDeclared.selector, rootSafe(index));
    }

    function zeroRootSafe() internal pure returns (bytes memory) {
        return abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector);
    }

    function stale(uint256 chainId) internal pure returns (string memory) {
        return string.concat("stale ", vm.toString(chainId));
    }

    function viaWriteExpectedStates(MultiChainDeclaredStatePlanScript script) internal {
        script.writeExpectedStates();
    }

    function viaRun(MultiChainDeclaredStatePlanScript script) internal {
        script.run();
    }

    function assertRefusedWritingNothing(
        function(MultiChainDeclaredStatePlanScript) internal entry,
        MultiChainDeclaredStatePlanScript script,
        uint256[] memory chainIds,
        bytes memory refusal
    ) internal {
        vm.expectRevert(refusal);
        entry(script);
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertFalse(vm.exists(path(script, chainIds[i])));
        }
    }

    function assertRefusedLeavingStaleFiles(
        function(MultiChainDeclaredStatePlanScript) internal entry,
        MultiChainDeclaredStatePlanScript script,
        uint256[] memory chainIds,
        bytes memory refusal
    ) internal {
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.writeFile(path(script, chainIds[i]), stale(chainIds[i]));
        }
        vm.expectRevert(refusal);
        entry(script);
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(vm.readFile(path(script, chainIds[i])), stale(chainIds[i]));
        }
    }

    function assertUndeclaredRootSafeOnTheCurrentChainRefusedWritingNothing(
        function(MultiChainDeclaredStatePlanScript) internal entry,
        uint256[] memory chainIds
    ) internal {
        for (uint256 undeclared = 0; undeclared < chainIds.length; undeclared++) {
            MultiChainDeclaredStatePlanScript script = planScript(chainIds);
            declareRootSafes(script, chainIds.length);
            script.setResources(undeclared, new Resource[](0));
            vm.chainId(chainIds[undeclared]);
            assertRefusedWritingNothing(entry, script, chainIds, rootSafeNotDeclared(undeclared));
        }
    }

    function assertRefusalsLeaveStaleFiles(
        function(MultiChainDeclaredStatePlanScript) internal entry,
        uint256[] memory chainIds
    ) internal {
        for (uint256 refused = 0; refused < chainIds.length; refused++) {
            vm.chainId(chainIds[(refused + 1) % chainIds.length]);

            MultiChainDeclaredStatePlanScript undeclared = planScript(chainIds);
            declareRootSafes(undeclared, chainIds.length);
            undeclared.setResources(refused, new Resource[](0));
            assertRefusedLeavingStaleFiles(entry, undeclared, chainIds, rootSafeNotDeclared(refused));

            MultiChainDeclaredStatePlanScript zero = planScriptWithZeroRootSafe(chainIds, refused);
            assertRefusedLeavingStaleFiles(entry, zero, chainIds, zeroRootSafe());
        }
    }

    function testWriteExpectedStatesWritesEveryDeclaredChainFromAnUndeclaredOne() external {
        uint256[] memory chainIds = three(9101, 9102, 9103);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        string memory resourcesJson = declareRootSafes(script, chainIds.length);
        vm.chainId(9199);
        script.writeExpectedStates();
        assertEveryChainWritten(script, chainIds, resourcesJson);
    }

    function testWriteExpectedStatesRefusesADuplicateChainBeforeWriting() external {
        uint256[] memory chainIds = three(9201, 9202, 9201);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.DuplicateDeclaredStateForChain.selector, 9201));
        script.writeExpectedStates();
        assertFalse(vm.exists(path(script, 9201)));
        assertFalse(vm.exists(path(script, 9202)));
    }

    function testWriteExpectedStatesRefusesAnUndeclaredRootSafeOnTheCurrentChainBeforeWriting() external {
        assertUndeclaredRootSafeOnTheCurrentChainRefusedWritingNothing(viaWriteExpectedStates, three(9501, 9502, 9503));
    }

    /// The refused state declares the current chain's root Safe and not its own.
    function testWriteExpectedStatesRefusesAnUndeclaredRootSafeOnAnotherChainBeforeWritingAnyChain() external {
        uint256[] memory chainIds = three(9601, 9602, 9603);
        for (uint256 undeclared = 0; undeclared < chainIds.length; undeclared++) {
            uint256 current = (undeclared + 1) % chainIds.length;
            MultiChainDeclaredStatePlanScript script = planScript(chainIds);
            declareRootSafes(script, chainIds.length);
            declareOnly(script, undeclared, rootSafe(current));
            vm.chainId(chainIds[current]);
            assertRefusedWritingNothing(viaWriteExpectedStates, script, chainIds, rootSafeNotDeclared(undeclared));
        }
    }

    function testWriteExpectedStatesRefusesAZeroRootSafeBeforeWriting() external {
        uint256[] memory chainIds = three(9701, 9702, 9703);
        for (uint256 zero = 0; zero < chainIds.length; zero++) {
            for (uint256 current = 0; current < chainIds.length; current++) {
                MultiChainDeclaredStatePlanScript script = planScriptWithZeroRootSafe(chainIds, zero);
                vm.chainId(chainIds[current]);
                assertRefusedWritingNothing(viaWriteExpectedStates, script, chainIds, zeroRootSafe());
            }
        }
    }

    function testWriteExpectedStatesRefusalLeavesStaleFilesAsTheyWere() external {
        assertRefusalsLeaveStaleFiles(viaWriteExpectedStates, three(9801, 9802, 9803));
    }

    function testWriteExpectedStatesWritesExpectedStateJsonOfEveryDeclaredChainOverStaleFiles() external {
        uint256[] memory chainIds = three(9901, 9902, 9903);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        DeclaredState[] memory states = new DeclaredState[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            Resource[] memory resources = new Resource[](i + 1);
            for (uint256 j = 0; j < i; j++) {
                resources[j] = kind.resource(vm.toString(j), "", new PlannedCall[](j));
            }
            resources[i] = kind.declaringSafe(string.concat("root safe ", vm.toString(i)), rootSafe(i));
            script.setResources(i, resources);
            states[i] = DeclaredState({
                chainId: chainIds[i], rootSafe: rootSafe(i), resources: resources, dataSources: new DataSource[](0)
            });
            vm.writeFile(path(script, chainIds[i]), stale(chainIds[i]));
        }
        vm.chainId(chainIds[1]);
        script.writeExpectedStates();
        for (uint256 i = 0; i < chainIds.length; i++) {
            assertEq(vm.readFile(path(script, chainIds[i])), LibDeclaredState.expectedStateJson(states[i]));
        }
    }

    function testRunWritesEveryDeclaredChainAndPlansTheCurrentOne() external {
        uint256[] memory chainIds = three(9301, 9302, 9303);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        string memory resourcesJson = declareRootSafes(script, chainIds.length);
        vm.chainId(9302);
        script.run();
        assertEveryChainWritten(script, chainIds, resourcesJson);
    }

    function testRunRefusesAnUndeclaredChain() external {
        uint256[] memory chainIds = three(9401, 9402, 9403);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        declareRootSafes(script, chainIds.length);
        vm.chainId(9499);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.NoDeclaredStateForChain.selector, 9499));
        script.run();
    }

    function testRunRefusesAnUndeclaredRootSafeOnTheCurrentChainBeforeWriting() external {
        assertUndeclaredRootSafeOnTheCurrentChainRefusedWritingNothing(viaRun, three(10001, 10002, 10003));
    }

    /// The refused state declares the current chain's root Safe and not its own.
    function testRunRefusesAnUndeclaredRootSafeOnAnotherChainBeforeWritingOrPlanning() external {
        uint256[] memory chainIds = three(10101, 10102, 10103);
        for (uint256 undeclared = 0; undeclared < chainIds.length; undeclared++) {
            uint256 current = (undeclared + 1) % chainIds.length;
            MultiChainDeclaredStatePlanScript script = planScript(chainIds);
            declareRootSafes(script, chainIds.length);
            declareWithFailingCheck(script, current);
            declareOnly(script, undeclared, rootSafe(current));
            vm.chainId(chainIds[current]);
            assertRefusedWritingNothing(viaRun, script, chainIds, rootSafeNotDeclared(undeclared));

            declareOnly(script, undeclared, rootSafe(undeclared));
            vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "failing", "refused"));
            script.run();
        }
    }

    function testRunRefusesAnUndeclaredRootSafeBeforeAnUndeclaredChain() external {
        uint256[] memory chainIds = three(10201, 10202, 10203);
        for (uint256 undeclared = 0; undeclared < chainIds.length; undeclared++) {
            MultiChainDeclaredStatePlanScript script = planScript(chainIds);
            declareRootSafes(script, chainIds.length);
            script.setResources(undeclared, new Resource[](0));
            vm.chainId(10299);
            assertRefusedWritingNothing(viaRun, script, chainIds, rootSafeNotDeclared(undeclared));
        }
    }

    function testRunRefusesAZeroRootSafeBeforeWritingOrPlanning() external {
        uint256[] memory chainIds = three(10301, 10302, 10303);
        for (uint256 zero = 0; zero < chainIds.length; zero++) {
            for (uint256 current = 0; current < chainIds.length; current++) {
                MultiChainDeclaredStatePlanScript script = planScriptWithZeroRootSafe(chainIds, zero);
                if (current != zero) declareWithFailingCheck(script, current);
                vm.chainId(chainIds[current]);
                assertRefusedWritingNothing(viaRun, script, chainIds, zeroRootSafe());
            }
        }
    }

    function testRunRefusalLeavesStaleFilesAsTheyWere() external {
        assertRefusalsLeaveStaleFiles(viaRun, three(10401, 10402, 10403));
    }
}
