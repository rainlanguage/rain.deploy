// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IAccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/IAccessControlEnumerable.sol";
import {AccessControlEnumerable} from "@openzeppelin-contracts-5.7.0/access/extensions/AccessControlEnumerable.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "../../../src/generated/LibConfigRegistryDeploy.sol";
import {PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../src/lib/LibEdge.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {LibTimelockController} from "../../../src/lib/LibTimelockController.sol";
import {CodeDeclaration, CodeResourceKind} from "../../../src/concrete/kind/CodeResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";

contract LibDeclaredStatePlanResourceKindsTest is AllResourceKindsFixture {
    uint256 internal constant TIMELOCK_DELAY = 1 days;

    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, state);
    }

    function testPlanUnrelatedDriftedKindsKeepDeclarationOrder() external view {
        PlannedCall[] memory calls = this.externalPlan(driftedState()).calls;
        assertEq(calls.length, 5);

        assertEq(calls[0].target, address(ownable));
        assertEq(calls[0].data, abi.encodeCall(Ownable.transferOwnership, (DECLARED_OWNER)));
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(ownable), LibEdge.OWNER)));
        assertEq(calls[0].creates, LibEdge.one(LibEdge.controls(DECLARED_OWNER, address(ownable), LibEdge.OWNER)));
        assertEq(calls[0].destroys, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(ownable), LibEdge.OWNER)));

        bytes32[] memory grantUses = LibEdge.two(
            LibEdge.controls(ROOT_SAFE, address(accessControl), bytes32(0)), LibEdge.initialised(address(accessControl))
        );
        assertEq(calls[1].target, address(accessControl));
        assertEq(calls[1].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_A)));
        assertEq(calls[1].uses, grantUses);
        assertEq(calls[1].creates, LibEdge.one(LibEdge.controls(MEMBER_A, address(accessControl), ROLE)));
        assertEq(calls[1].destroys.length, 0);

        assertEq(calls[2].target, address(accessControl));
        assertEq(calls[2].data, abi.encodeCall(IAccessControl.grantRole, (ROLE, MEMBER_B)));
        assertEq(calls[2].uses, grantUses);
        assertEq(calls[2].creates, LibEdge.one(LibEdge.controls(MEMBER_B, address(accessControl), ROLE)));
        assertEq(calls[2].destroys.length, 0);

        assertEq(calls[3].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(
            calls[3].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (AUTHORITY, keccak256(bytes(BINDING_NAME)), "address", abi.encode(DECLARED_OWNER), bytes(""))
            )
        );
        assertEq(
            calls[3].uses,
            LibEdge.two(
                LibEdge.controls(ROOT_SAFE, AUTHORITY, LibEdge.REGISTRY_BIND), LibEdge.initialised(DECLARED_OWNER)
            )
        );
        assertEq(calls[3].creates.length, 0);
        assertEq(calls[3].destroys.length, 0);

        assertEq(calls[4].target, address(beacon));
        assertEq(calls[4].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaredImplementation)));
        assertEq(calls[4].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, address(beacon), LibEdge.OWNER)));
        assertEq(calls[4].creates, LibEdge.one(LibEdge.beaconImplementation(address(beacon), declaredImplementation)));
        assertEq(calls[4].destroys, LibEdge.one(LibEdge.beaconImplementation(address(beacon), beacon.implementation())));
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
                "1. transfer ownership of vault to 0x00000000000000000000000000000000000000d0 (",
                vm.toString(address(ownable)),
                ")\n",
                "2. grant MINTER on token to 0x00000000000000000000000000000000000000a1 (",
                vm.toString(address(accessControl)),
                ")\n",
                "3. grant MINTER on token to 0x00000000000000000000000000000000000000b2 (",
                vm.toString(address(accessControl)),
                ")\n",
                string.concat(
                    "4. bind rain.declared-owner under 0x00000000000000000000000000000000000a11ce as address ",
                    vm.toString(abi.encode(DECLARED_OWNER)),
                    " (",
                    vm.toString(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS),
                    ")\n",
                    "5. upgrade beacon vault-beacon to ",
                    vm.toLowercase(vm.toString(declaredImplementation)),
                    " (",
                    vm.toString(address(beacon)),
                    ")\n"
                )
            )
        );
    }

    function testPlanDriftedKindsChecksEveryObservationIncludingUnboundName() external view {
        PreStateCheck[] memory checks = this.externalPlan(driftedState()).checks;
        assertEq(checks.length, 8);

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

        assertEq(checks[5].target, address(accessControl));
        assertEq(checks[5].data, abi.encodeCall(IAccessControl.getRoleAdmin, (ROLE)));
        assertEq(checks[5].expectedResultHash, keccak256(abi.encode(true, abi.encode(bytes32(0)))));

        bytes32 nameHash = keccak256(bytes(BINDING_NAME));
        assertEq(checks[6].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(checks[6].data, abi.encodeCall(IConfigRegistryV5.getV5, (AUTHORITY, nameHash)));
        assertEq(
            checks[6].expectedResultHash,
            keccak256(
                abi.encode(
                    false, abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, nameHash)
                )
            )
        );

        assertEq(checks[7].target, address(beacon));
        assertEq(checks[7].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
        assertEq(checks[7].expectedResultHash, keccak256(abi.encode(true, abi.encode(beacon.implementation()))));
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

    function testPlanCodeResourceAloneHasNoCallsAndNoChecks() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = codeResource("vault-code");
        DeclaredStatePlan memory planned =
            this.externalPlan(DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources}));
        assertEq(planned.calls.length, 0);
        assertEq(planned.checks.length, 0);
    }

    function testPlanCodeResourceAddsNoCallsAndNoChecksToOtherKinds() external view {
        DeclaredState memory withCode = driftedState();
        assertEq(address(withCode.resources[4].kind), address(codeKind));
        Resource[] memory others = new Resource[](4);
        for (uint256 i = 0; i < 4; i++) {
            others[i] = withCode.resources[i];
        }
        DeclaredStatePlan memory planned = this.externalPlan(withCode);
        DeclaredStatePlan memory plannedOthers =
            this.externalPlan(DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: others}));
        assertEq(abi.encode(planned.calls), abi.encode(plannedOthers.calls));
        assertEq(abi.encode(planned.checks), abi.encode(plannedOthers.checks));
    }

    function testPlanReplacedCodeRevertsCodehashMismatch() external {
        DeclaredState memory state = driftedState();
        bytes memory replacement = hex"60006000fd";
        this.externalPlan(state);
        vm.etch(codeTarget, replacement);
        vm.expectRevert(
            abi.encodeWithSelector(
                CodeResourceKind.CodehashMismatch.selector,
                codeTarget,
                keccak256(type(MockImplementation).runtimeCode),
                keccak256(replacement)
            )
        );
        this.externalPlan(state);
    }

    function testPlanUndeployedCodeTargetRevertsCodeNotDeployed() external {
        address undeployed = makeAddr("undeployed");
        DeclaredState memory state = driftedState();
        state.resources[4] = codeKind.resource(
            "vault-code",
            CodeDeclaration({target: undeployed, codehash: keccak256(type(MockImplementation).runtimeCode)})
        );
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, undeployed));
        this.externalPlan(state);
    }

    function testPlanImplementationWithCodeRemovedRevertsImplementationNotDeployed() external {
        DeclaredState memory state = driftedState();
        this.externalPlan(state);
        vm.etch(declaredImplementation, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.ImplementationNotDeployed.selector,
                address(beacon),
                declaredImplementation
            )
        );
        this.externalPlan(state);
    }

    function testPlanWrongBeaconCodehashRevertsBeaconCodehashMismatch() external {
        DeclaredState memory state = driftedState();
        this.externalPlan(state);
        bytes32 wrong = keccak256(type(MockImplementation).runtimeCode);
        state.resources[3] = beaconKind.resource(
            "vault-beacon",
            BeaconImplementationDeclaration({
                beacon: address(beacon), beaconCodehash: wrong, implementation: declaredImplementation
            })
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationResourceKind.BeaconCodehashMismatch.selector,
                address(beacon),
                wrong,
                keccak256(address(beacon).code)
            )
        );
        this.externalPlan(state);
    }

    function testPlanWrongTimelockCodehashRevertsTimelockCodehashMismatch() external {
        TimelockResourceKind timelockKind = new TimelockResourceKind();
        address[] memory proposers = new address[](1);
        proposers[0] = ROOT_SAFE;
        address[] memory executors = new address[](1);
        TimelockController timelock = new TimelockController(TIMELOCK_DELAY, proposers, executors, address(0));
        TimelockDeclaration memory declaration = TimelockDeclaration({
            timelock: address(timelock),
            codehash: address(timelock).codehash,
            minDelay: TIMELOCK_DELAY,
            proposers: proposers,
            executors: executors,
            cancellers: proposers
        });
        DeclaredState memory drifted = driftedState();
        uint256 last = drifted.resources.length;
        Resource[] memory resources = new Resource[](last + 1);
        for (uint256 i = 0; i < last; i++) {
            resources[i] = drifted.resources[i];
        }
        resources[last] = timelockKind.resource("governance", declaration);
        DeclaredState memory state = DeclaredState({chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources});
        this.externalPlan(state);

        bytes32 wrong = keccak256(type(MockImplementation).runtimeCode);
        declaration.codehash = wrong;
        state.resources[last] = timelockKind.resource("governance", declaration);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                address(timelock),
                wrong,
                keccak256(address(timelock).code)
            )
        );
        this.externalPlan(state);
    }
}
