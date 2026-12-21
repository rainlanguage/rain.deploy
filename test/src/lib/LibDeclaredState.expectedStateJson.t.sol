// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource, SafetyRule} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, LibDeclaredState, ReleasedRecordRef} from "../../../src/lib/LibDeclaredState.sol";
import {RoleSetDeclaration} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";
import {LibSafetyRuleBuild} from "../../lib/LibSafetyRuleBuild.sol";

contract LibDeclaredStateExpectedStateJsonTest is AllResourceKindsFixture {
    function testExpectedStateJsonParsesChainIdAndEveryResource() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonUint(json, ".chainId"), block.chainid);
        assertTrue(vm.keyExistsJson(json, ".resources[3]"));
        assertFalse(vm.keyExistsJson(json, ".resources[4]"));
    }

    function testExpectedStateJsonResourcesAreObjects() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        for (uint256 i = 0; i < 4; i++) {
            string memory path = string.concat(".resources[", vm.toString(i), "]");
            assertGt(vm.parseJsonKeys(json, path).length, 2);
            assertTrue(vm.keyExistsJson(json, string.concat(path, ".label")));
            assertTrue(vm.keyExistsJson(json, string.concat(path, ".kind")));
        }
    }

    function testExpectedStateJsonOwnerResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "vault");
        assertEq(vm.parseJsonString(json, ".resources[0].kind"), "owner");
        assertEq(vm.parseJsonAddress(json, ".resources[0].target"), address(ownable));
        assertEq(vm.parseJsonAddress(json, ".resources[0].owner"), DECLARED_OWNER);
    }

    function testExpectedStateJsonRoleSetResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonString(json, ".resources[1].label"), "token");
        assertEq(vm.parseJsonString(json, ".resources[1].kind"), "role-set");
        assertEq(vm.parseJsonAddress(json, ".resources[1].target"), address(accessControl));
        assertEq(vm.parseJsonString(json, ".resources[1].role"), "MINTER");
        assertEq(vm.parseJsonBytes32(json, ".resources[1].roleHash"), ROLE);
        address[] memory parsed = vm.parseJsonAddressArray(json, ".resources[1].members");
        assertEq(parsed.length, 2);
        assertEq(parsed[0], MEMBER_A);
        assertEq(parsed[1], MEMBER_B);
    }

    function testExpectedStateJsonRegistryBindingResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonString(json, ".resources[2].label"), BINDING_NAME);
        assertEq(vm.parseJsonString(json, ".resources[2].kind"), "registry-binding");
        assertEq(vm.parseJsonAddress(json, ".resources[2].authority"), AUTHORITY);
        assertEq(vm.parseJsonString(json, ".resources[2].name"), BINDING_NAME);
        assertEq(vm.parseJsonString(json, ".resources[2].valueType"), "address");
        assertEq(vm.parseJsonBytes(json, ".resources[2].value"), abi.encode(DECLARED_OWNER));
    }

    function testExpectedStateJsonBeaconImplementationResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonString(json, ".resources[3].label"), "vault-beacon");
        assertEq(vm.parseJsonString(json, ".resources[3].kind"), "beacon-implementation");
        assertEq(vm.parseJsonAddress(json, ".resources[3].beacon"), address(beacon));
        assertEq(vm.parseJsonAddress(json, ".resources[3].implementation"), declaredImplementation);
    }

    function testExpectedStateJsonLabelWithQuoteRoundTrips() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownerResource("vault \"main\"");
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: resources
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "vault \"main\"");
        assertEq(vm.parseJsonAddress(json, ".resources[0].owner"), DECLARED_OWNER);
    }

    function testExpectedStateJsonLabelThatIsJsonStaysAString() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownerResource("{\"a\":1}");
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: resources
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "{\"a\":1}");
    }

    function testExpectedStateJsonNumericLabelStaysAString() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownerResource("42");
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: resources
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "42");
    }

    function testExpectedStateJsonNumericRoleNameStaysAString() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = roleSetKind.resource(
            "token",
            RoleSetDeclaration({target: address(accessControl), roleName: "42", role: ROLE, members: members()})
        );
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: resources
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].role"), "42");
    }

    function testExpectedStateJsonNoResourcesIsEmptyArray() external view {
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: new Resource[](0)
            })
        );
        assertEq(vm.parseJsonUint(json, ".chainId"), block.chainid);
        assertTrue(vm.keyExistsJson(json, ".resources"));
        assertFalse(vm.keyExistsJson(json, ".resources[0]"));
    }

    function testExpectedStateJsonRootSafeIsAChecksumString() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonAddress(json, ".rootSafe"), ROOT_SAFE);
        assertEq(vm.parseJsonString(json, ".rootSafe"), vm.toString(ROOT_SAFE));
    }

    function testExpectedStateJsonNoResourcesIsExact(address rootSafe) external view {
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: rootSafe,
                releasedRecords: new ReleasedRecordRef[](0),
                safetyRules: new SafetyRule[](0),
                resources: new Resource[](0)
            })
        );
        assertEq(
            json,
            string.concat(
                "{\"chainId\":",
                vm.toString(block.chainid),
                ",\"rootSafe\":\"",
                vm.toString(rootSafe),
                "\",\"releasedRecords\":[],\"safetyRules\":[],\"resources\":[]}"
            )
        );
    }

    function emptyState() internal view returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid,
            rootSafe: ROOT_SAFE,
            releasedRecords: new ReleasedRecordRef[](0),
            safetyRules: new SafetyRule[](0),
            resources: new Resource[](0)
        });
    }

    function testExpectedStateJsonEmitsReleasedRecords() external view {
        DeclaredState memory state = emptyState();
        state.releasedRecords = new ReleasedRecordRef[](2);
        state.releasedRecords[0] = ReleasedRecordRef({
            suite: "Registry \"v1\"", deployedAddress: address(0xAbC1), bytecodeHash: keccak256("a")
        });
        state.releasedRecords[1] =
            ReleasedRecordRef({suite: "Checker", deployedAddress: address(0xD2), bytecodeHash: bytes32(uint256(1))});
        string memory json = LibDeclaredState.expectedStateJson(state);
        assertEq(vm.parseJsonString(json, ".releasedRecords[0].suite"), "Registry \"v1\"");
        assertEq(vm.parseJsonAddress(json, ".releasedRecords[0].deployedAddress"), address(0xAbC1));
        assertEq(vm.parseJsonString(json, ".releasedRecords[0].deployedAddress"), vm.toString(address(0xAbC1)));
        assertEq(vm.parseJsonBytes32(json, ".releasedRecords[0].bytecodeHash"), keccak256("a"));
        assertEq(vm.parseJsonString(json, ".releasedRecords[1].suite"), "Checker");
        assertEq(vm.parseJsonAddress(json, ".releasedRecords[1].deployedAddress"), address(0xD2));
        assertEq(
            vm.parseJsonString(json, ".releasedRecords[1].bytecodeHash"),
            "0x0000000000000000000000000000000000000000000000000000000000000001"
        );
        assertFalse(vm.keyExistsJson(json, ".releasedRecords[2]"));
    }

    function testExpectedStateJsonEmitsEverySafetyRuleKindAndData() external view {
        DeclaredState memory state = emptyState();
        state.safetyRules = new SafetyRule[](5);
        state.safetyRules[0] = LibSafetyRuleBuild.noDeployKey(address(0xDE));
        state.safetyRules[1] = LibSafetyRuleBuild.authorityIsSafe();
        state.safetyRules[2] = LibSafetyRuleBuild.minSafeThreshold(2);
        state.safetyRules[3] = LibSafetyRuleBuild.minTimelockDelay(2 days);
        state.safetyRules[4] = LibSafetyRuleBuild.timelockExecutorOpen();
        string memory json = LibDeclaredState.expectedStateJson(state);
        string[5] memory names =
            ["NoDeployKey", "AuthorityIsSafe", "MinSafeThreshold", "MinTimelockDelay", "TimelockExecutorOpen"];
        for (uint256 i = 0; i < 5; i++) {
            string memory path = string.concat(".safetyRules[", vm.toString(i), "]");
            assertEq(vm.parseJsonString(json, string.concat(path, ".kind")), names[i]);
            assertEq(vm.parseJsonBytes(json, string.concat(path, ".data")), state.safetyRules[i].data);
        }
        assertEq(vm.parseJsonString(json, ".safetyRules[1].data"), "0x");
        assertFalse(vm.keyExistsJson(json, ".safetyRules[5]"));
    }

    function testExpectedStateJsonWithOneRecordAndOneRuleIsExact() external view {
        DeclaredState memory state = emptyState();
        state.releasedRecords = new ReleasedRecordRef[](1);
        state.releasedRecords[0] =
            ReleasedRecordRef({suite: "S", deployedAddress: address(0xAbC1), bytecodeHash: bytes32(uint256(0xff))});
        state.safetyRules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.minSafeThreshold(2));
        assertEq(
            LibDeclaredState.expectedStateJson(state),
            string.concat(
                "{\"chainId\":",
                vm.toString(block.chainid),
                ",\"rootSafe\":\"",
                vm.toString(ROOT_SAFE),
                "\",\"releasedRecords\":[{\"suite\":\"S\",\"deployedAddress\":\"",
                vm.toString(address(0xAbC1)),
                "\",\"bytecodeHash\":\"0x00000000000000000000000000000000000000000000000000000000000000ff\"}]",
                ",\"safetyRules\":[{\"kind\":\"MinSafeThreshold\",\"data\":\"",
                vm.toString(abi.encode(uint256(2))),
                "\"}],\"resources\":[]}"
            )
        );
    }

    function testRulesOnlyChangeAltersExpectedStateJsonAndHash() external view {
        DeclaredState memory state = driftedState();
        string memory before = LibDeclaredState.expectedStateJson(state);

        state.safetyRules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.minSafeThreshold(2));
        string memory added = LibDeclaredState.expectedStateJson(state);
        assertTrue(keccak256(bytes(added)) != keccak256(bytes(before)));

        state.safetyRules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.minSafeThreshold(3));
        string memory dataChanged = LibDeclaredState.expectedStateJson(state);
        assertTrue(keccak256(bytes(dataChanged)) != keccak256(bytes(added)));

        state.safetyRules = LibSafetyRuleBuild.only(LibSafetyRuleBuild.minTimelockDelay(2));
        string memory kindChanged = LibDeclaredState.expectedStateJson(state);
        assertTrue(keccak256(bytes(kindChanged)) != keccak256(bytes(added)));

        state.safetyRules = new SafetyRule[](0);
        assertEq(LibDeclaredState.expectedStateJson(state), before);
    }

    function testReleasedRecordsOnlyChangeAltersExpectedStateHash() external view {
        DeclaredState memory state = driftedState();
        bytes32 before = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        state.releasedRecords = new ReleasedRecordRef[](1);
        state.releasedRecords[0] =
            ReleasedRecordRef({suite: "S", deployedAddress: address(0xAbC1), bytecodeHash: bytes32(uint256(1))});
        bytes32 added = keccak256(bytes(LibDeclaredState.expectedStateJson(state)));
        assertTrue(added != before);
        state.releasedRecords[0].bytecodeHash = bytes32(uint256(2));
        assertTrue(keccak256(bytes(LibDeclaredState.expectedStateJson(state))) != added);
    }
}
