// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {RoleSetDeclaration} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";

contract LibDeclaredStateExpectedStateJsonTest is AllResourceKindsFixture {
    function testExpectedStateJsonParsesChainIdAndEveryResource() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        assertEq(vm.parseJsonUint(json, ".chainId"), block.chainid);
        assertTrue(vm.keyExistsJson(json, ".resources[5]"));
        assertFalse(vm.keyExistsJson(json, ".resources[6]"));
    }

    function testExpectedStateJsonResourcesAreObjects() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        for (uint256 i = 0; i < 6; i++) {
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
        assertEq(vm.parseJsonBytes32(json, ".resources[1].adminRoleHash"), accessControl.DEFAULT_ADMIN_ROLE());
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
        assertEq(vm.parseJsonBytes32(json, ".resources[3].beaconCodehash"), keccak256(address(beacon).code));
        assertEq(vm.parseJsonAddress(json, ".resources[3].implementation"), declaredImplementation);
    }

    function testExpectedStateJsonCodeResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        bytes32 codehash = keccak256(type(MockImplementation).runtimeCode);
        assertEq(vm.parseJsonKeys(json, ".resources[4]").length, 4);
        assertEq(vm.parseJsonString(json, ".resources[4].label"), "vault-code");
        assertEq(vm.parseJsonString(json, ".resources[4].kind"), "code");
        assertEq(vm.parseJsonAddress(json, ".resources[4].target"), codeTarget);
        assertEq(vm.parseJsonString(json, ".resources[4].target"), vm.toString(codeTarget));
        assertEq(vm.parseJsonBytes32(json, ".resources[4].codehash"), codehash);
        assertEq(vm.parseJsonString(json, ".resources[4].codehash"), vm.toString(codehash));
    }

    function testExpectedStateJsonReadResourceFields() external view {
        string memory json = LibDeclaredState.expectedStateJson(driftedState());
        bytes memory call = abi.encodePacked(bytes4(keccak256("implementation()")));
        bytes memory answer = abi.encode(declaredImplementation);
        assertEq(vm.parseJsonKeys(json, ".resources[5]").length, 5);
        assertEq(vm.parseJsonString(json, ".resources[5].label"), "vault-implementation");
        assertEq(vm.parseJsonString(json, ".resources[5].kind"), "read");
        assertEq(vm.parseJsonAddress(json, ".resources[5].target"), address(beacon));
        assertEq(vm.parseJsonString(json, ".resources[5].target"), vm.toString(address(beacon)));
        assertEq(vm.parseJsonBytes(json, ".resources[5].data"), call);
        assertEq(vm.parseJsonString(json, ".resources[5].data"), vm.toString(call));
        assertEq(vm.parseJsonBytes(json, ".resources[5].answer"), answer);
        assertEq(vm.parseJsonString(json, ".resources[5].answer"), vm.toString(answer));
    }

    function testExpectedStateJsonLabelWithQuoteRoundTrips() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownerResource("vault \"main\"");
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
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
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "{\"a\":1}");
    }

    function testExpectedStateJsonNumericLabelStaysAString() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownerResource("42");
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].label"), "42");
    }

    function testExpectedStateJsonNumericRoleNameStaysAString() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = roleSetKind.resource(
            "token",
            RoleSetDeclaration({
                target: address(accessControl),
                roleName: "42",
                role: ROLE,
                adminRole: accessControl.DEFAULT_ADMIN_ROLE(),
                members: members()
            })
        );
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
            })
        );
        assertEq(vm.parseJsonString(json, ".resources[0].role"), "42");
    }

    function testExpectedStateJsonRoleSetAdminRoleHashIsTheDeclaredAdminRole(bytes32 adminRole) external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = roleSetKind.resource(
            "token",
            RoleSetDeclaration({
                target: address(accessControl), roleName: "MINTER", role: ROLE, adminRole: adminRole, members: members()
            })
        );
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
            })
        );
        assertEq(vm.parseJsonBytes32(json, ".resources[0].adminRoleHash"), adminRole);
        assertEq(vm.parseJsonString(json, ".resources[0].adminRoleHash"), vm.toString(adminRole));
        assertEq(vm.parseJsonBytes32(json, ".resources[0].roleHash"), ROLE);
    }

    function testExpectedStateJsonNoResourcesIsEmptyArray() external view {
        string memory json = LibDeclaredState.expectedStateJson(
            DeclaredState({
                chainId: block.chainid,
                rootSafe: ROOT_SAFE,
                resources: new Resource[](0),
                dataSources: new DataSource[](0)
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
                resources: new Resource[](0),
                dataSources: new DataSource[](0)
            })
        );
        assertEq(
            json,
            string.concat(
                "{\"chainId\":",
                vm.toString(block.chainid),
                ",\"rootSafe\":\"",
                vm.toString(rootSafe),
                "\",\"resources\":[]}"
            )
        );
    }
}
