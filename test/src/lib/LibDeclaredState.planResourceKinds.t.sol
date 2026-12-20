// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "../../../src/generated/LibConfigRegistryDeploy.sol";
import {CallOrdering, PlannedCall} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";

contract LibDeclaredStatePlanResourceKindsTest is AllResourceKindsFixture {
    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, state);
    }

    function testPlanDriftedKindsOrdersUpgradeBindGrantTransfer() external view {
        PlannedCall[] memory calls = this.externalPlan(driftedState()).calls;
        assertEq(calls.length, 5);

        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Ready));
        assertEq(calls[0].target, address(beacon));
        assertEq(calls[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation)));

        assertEq(uint256(calls[1].ordering), uint256(CallOrdering.Reference));
        assertEq(calls[1].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(
            calls[1].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (AUTHORITY, keccak256(bytes(BINDING_NAME)), "address", abi.encode(DECLARED_OWNER), bytes(""))
            )
        );

        assertEq(uint256(calls[2].ordering), uint256(CallOrdering.AddAuthority));
        assertEq(calls[2].target, address(accessControl));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_A)));

        assertEq(uint256(calls[3].ordering), uint256(CallOrdering.AddAuthority));
        assertEq(calls[3].target, address(accessControl));
        assertEq(calls[3].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_B)));

        assertEq(uint256(calls[4].ordering), uint256(CallOrdering.RemoveRootAuthority));
        assertEq(calls[4].target, address(ownable));
        assertEq(calls[4].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED_OWNER)));
    }

    function testPlanExecutedConvergesToNoChanges() external {
        PlannedCall[] memory calls = this.externalPlan(driftedState()).calls;
        vm.warp(1000);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(calls[i].target == LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS ? AUTHORITY : ADMIN);
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        PlannedCall[] memory remaining = this.externalPlan(driftedState()).calls;
        assertEq(remaining.length, 0);
        assertEq(LibDeclaredState.describePlan(remaining), "no changes");
    }

    function testDescribePlanDriftedKindsIsNumberedLines() external view {
        assertEq(
            LibDeclaredState.describePlan(this.externalPlan(driftedState()).calls),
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

    function testPlanDriftedKindsChecksEveryObservationIncludingUnboundName() external view {
        PreStateCheck[] memory checks = this.externalPlan(driftedState()).checks;
        assertEq(checks.length, 7);

        assertEq(checks[0].target, address(ownable));
        assertEq(checks[0].data, abi.encodeCall(Ownable.owner, ()));
        assertEq(checks[0].expectedResultHash, keccak256(abi.encode(true, abi.encode(ADMIN))));

        assertEq(checks[1].target, address(accessControl));
        assertEq(
            checks[1].data, abi.encodeCall(IERC165.supportsInterface, (type(IAccessControlEnumerable).interfaceId))
        );
        assertEq(checks[1].expectedResultHash, keccak256(abi.encode(true, abi.encode(false))));

        assertEq(checks[2].target, address(accessControl));
        assertEq(checks[2].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (ROLE)));
        assertEq(checks[2].expectedResultHash, keccak256(abi.encode(false, "")));

        assertEq(checks[3].target, address(accessControl));
        assertEq(checks[3].data, abi.encodeCall(IAccessControl.hasRole, (ROLE, MEMBER_A)));
        assertEq(checks[3].expectedResultHash, keccak256(abi.encode(true, abi.encode(false))));

        assertEq(checks[4].target, address(accessControl));
        assertEq(checks[4].data, abi.encodeCall(IAccessControl.hasRole, (ROLE, MEMBER_B)));
        assertEq(checks[4].expectedResultHash, keccak256(abi.encode(true, abi.encode(false))));

        bytes32 nameHash = keccak256(bytes(BINDING_NAME));
        assertEq(checks[5].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(checks[5].data, abi.encodeCall(IConfigRegistryV5.getV5, (AUTHORITY, nameHash)));
        assertEq(
            checks[5].expectedResultHash,
            keccak256(
                abi.encode(
                    false, abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, nameHash)
                )
            )
        );

        assertEq(checks[6].target, address(beacon));
        assertEq(checks[6].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
        assertEq(checks[6].expectedResultHash, keccak256(abi.encode(true, abi.encode(beacon.implementation()))));
    }

    function testPlanDriftedKindsChecksPassUntilThePlanExecutes() external {
        PreStateChecker checker = new PreStateChecker();
        DeclaredStatePlan memory planned = this.externalPlan(driftedState());
        checker.check(planned.checks);

        vm.warp(1000);
        for (uint256 i = 0; i < planned.calls.length; i++) {
            vm.prank(
                planned.calls[i].target == LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS ? AUTHORITY : ADMIN
            );
            (bool success,) = planned.calls[i].target.call(planned.calls[i].data);
            assertTrue(success);
        }
        vm.expectRevert(
            abi.encodeWithSelector(
                IPreStateChecker.PreStateMismatch.selector,
                0,
                address(ownable),
                abi.encodeCall(Ownable.owner, ()),
                planned.checks[0].expectedResultHash,
                keccak256(abi.encode(true, abi.encode(DECLARED_OWNER)))
            )
        );
        checker.check(planned.checks);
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
