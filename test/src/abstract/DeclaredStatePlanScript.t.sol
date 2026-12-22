// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredStates} from "../../../src/abstract/DeclaredStates.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";
import {MultiChainDeclaredStatePlanScript} from "../../concrete/MultiChainDeclaredStatePlanScript.sol";

/// Each test declares its own chain ids, so no two tests share a file.
contract DeclaredStatePlanScriptTest is Test {
    function path(MultiChainDeclaredStatePlanScript script, uint256 chainId) internal view returns (string memory) {
        return string.concat(script.EXPECTED_STATE_DIR(), "/", vm.toString(chainId), ".json");
    }

    function planScript(uint256[] memory chainIds) internal returns (MultiChainDeclaredStatePlanScript) {
        address[] memory rootSafes = new address[](chainIds.length);
        for (uint256 i = 0; i < chainIds.length; i++) {
            rootSafes[i] = makeAddr(vm.toString(i));
        }
        MultiChainDeclaredStatePlanScript script = new MultiChainDeclaredStatePlanScript(chainIds, rootSafes);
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

    function assertEveryChainWritten(MultiChainDeclaredStatePlanScript script, uint256[] memory chainIds) internal {
        assertEveryChainWritten(script, chainIds, "");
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
                    Strings.toChecksumHexString(makeAddr(vm.toString(i))),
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
        MockPlannedCallsResourceKind kind = new MockPlannedCallsResourceKind();
        Resource[] memory resources = new Resource[](1);
        for (uint256 i = 0; i < count; i++) {
            resources[0] = kind.declaringSafe("root safe", makeAddr(vm.toString(i)));
            script.setResources(i, resources);
        }
        return string.concat(
            "{\"label\":\"root safe\",\"kind\":\"", kind.name(), "\",", kind.emitJson(resources[0].data), "}"
        );
    }

    function testWriteExpectedStatesWritesEveryDeclaredChainFromAnUndeclaredOne() external {
        uint256[] memory chainIds = three(9101, 9102, 9103);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        vm.chainId(9199);
        script.writeExpectedStates();
        assertEveryChainWritten(script, chainIds);
    }

    function testWriteExpectedStatesRefusesADuplicateChainBeforeWriting() external {
        uint256[] memory chainIds = three(9201, 9202, 9201);
        MultiChainDeclaredStatePlanScript script = planScript(chainIds);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.DuplicateDeclaredStateForChain.selector, 9201));
        script.writeExpectedStates();
        assertFalse(vm.exists(path(script, 9201)));
        assertFalse(vm.exists(path(script, 9202)));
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
        MultiChainDeclaredStatePlanScript script = planScript(three(9401, 9402, 9403));
        vm.chainId(9499);
        vm.expectRevert(abi.encodeWithSelector(DeclaredStates.NoDeclaredStateForChain.selector, 9499));
        script.run();
    }
}
