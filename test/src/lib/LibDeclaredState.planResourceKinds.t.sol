// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "../../../src/lib/LibConfigRegistryDeploy.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {OwnerDeclaration} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";

contract LibDeclaredStatePlanResourceKindsTest is AllResourceKindsFixture {
    function externalPlan(DeclaredState memory state) external view returns (PlannedCall[] memory) {
        return LibDeclaredState.plan(state);
    }

    function testPlanDriftedKindsOrdersUpgradeBindGrantTransfer() external view {
        PlannedCall[] memory calls = this.externalPlan(driftedState());
        assertEq(calls.length, 5);

        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Upgrade));
        assertEq(calls[0].target, address(beacon));
        assertEq(calls[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation)));

        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Bind));
        assertEq(calls[1].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(
            calls[1].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (AUTHORITY, keccak256(bytes(BINDING_NAME)), "address", abi.encode(DECLARED_OWNER), bytes(""))
            )
        );

        assertEq(uint256(calls[2].ordering), uint256(CallOrdering.Grant));
        assertEq(calls[2].target, address(accessControl));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_A)));

        assertEq(uint256(calls[3].ordering), uint256(CallOrdering.Grant));
        assertEq(calls[3].target, address(accessControl));
        assertEq(calls[3].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_B)));

        assertEq(uint256(calls[4].ordering), uint256(CallOrdering.Transfer));
        assertEq(calls[4].target, address(ownable));
        assertEq(calls[4].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED_OWNER)));
    }

    function testPlanExecutedConvergesToNoChanges() external {
        PlannedCall[] memory calls = this.externalPlan(driftedState());
        vm.warp(1000);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(calls[i].target == LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS ? AUTHORITY : ADMIN);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        PlannedCall[] memory remaining = this.externalPlan(driftedState());
        assertEq(remaining.length, 0);
        assertEq(LibDeclaredState.describePlan(vm, remaining), "no changes");
    }

    function testDescribePlanDriftedKindsIsNumberedLines() external view {
        assertEq(
            LibDeclaredState.describePlan(vm, this.externalPlan(driftedState())),
            string.concat(
                "1. [upgrade] upgrade beacon vault-beacon to ",
                vm.toLowercase(vm.toString(declaredImplementation)),
                " (",
                vm.toString(address(beacon)),
                ")\n",
                "2. [bind] bind rain.declared-owner under 0x00000000000000000000000000000000000a11ce as address ",
                vm.toString(abi.encode(DECLARED_OWNER)),
                " (",
                vm.toString(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS),
                ")\n",
                string.concat(
                    "3. [grant] grant MINTER on token to 0x00000000000000000000000000000000000000a1 (",
                    vm.toString(address(accessControl)),
                    ")\n",
                    "4. [grant] grant MINTER on token to 0x00000000000000000000000000000000000000b2 (",
                    vm.toString(address(accessControl)),
                    ")\n",
                    "5. [transfer] transfer ownership of vault to 0x00000000000000000000000000000000000000d0 (",
                    vm.toString(address(ownable)),
                    ")\n"
                )
            )
        );
    }

    function testPlanWrongChainRevertsForResourceKinds() external {
        DeclaredState memory state = driftedState();
        state.chainId = 1;
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, 1, block.chainid));
        this.externalPlan(state);
    }

    function testPlanKindCheckRefusalRevertsWithResourceLabel() external {
        DeclaredState memory state = driftedState();
        state.resources[0] =
            ownerKind.resource("vault", OwnerDeclaration({target: address(ownable), owner: address(0)}));
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "vault", "zero owner"));
        this.externalPlan(state);
    }
}
