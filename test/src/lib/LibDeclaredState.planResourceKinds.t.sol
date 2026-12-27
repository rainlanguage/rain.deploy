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
import {
    IResourceKind,
    Observation,
    ObservationForm,
    PlannedCall,
    Resource
} from "../../../src/interface/IResourceKind.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {SubgraphSourceVm} from "../../concrete/SubgraphSourceVm.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../src/lib/LibEdge.sol";
import {LibConfigRegistry} from "../../../src/lib/LibConfigRegistry.sol";
import {LibSafe} from "../../../src/lib/LibSafe.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeProxyFactory} from "safe-global-safe-smart-account-1.4.1-3/contracts/proxies/SafeProxyFactory.sol";
import {SafePolicyDeclaration, SafePolicyResourceKind} from "../../../src/concrete/kind/SafePolicyResourceKind.sol";
import {IPreStateChecker, PreStateCheck} from "../../../src/interface/IPreStateChecker.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {OwnerDeclaration} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {CodeDeclaration, CodeResourceKind} from "../../../src/concrete/kind/CodeResourceKind.sol";
import {AllResourceKindsFixture} from "../../abstract/AllResourceKindsFixture.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

contract LibDeclaredStatePlanResourceKindsTest is AllResourceKindsFixture {
    MockPlannedCallsResourceKind internal mockKind;

    function setUp() public override {
        super.setUp();
        mockKind = new MockPlannedCallsResourceKind();
    }

    function declaredState(Resource[] memory declared) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](declared.length + 1);
        for (uint256 i = 0; i < declared.length; i++) {
            resources[i] = declared[i];
        }
        resources[declared.length] = mockKind.declaringSafe("root safe", ROOT_SAFE);
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
        });
    }

    function declaredDriftedState() internal view returns (DeclaredState memory) {
        return declaredState(driftedState().resources);
    }

    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(subgraphVm, state, LibDeclaredState.expectedStateHash(state));
    }

    function testPlanUnrelatedDriftedKindsKeepDeclarationOrder() external view {
        PlannedCall[] memory calls = this.externalPlan(declaredDriftedState()).calls;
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
        PlannedCall[] memory calls = this.externalPlan(declaredDriftedState()).calls;
        vm.warp(1000);
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(
                calls[i].target == LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS ? AUTHORITY : ROOT_SAFE
            );
            (bool success,) = calls[i].target.call(calls[i].data);
            assertTrue(success);
        }
        PlannedCall[] memory remaining = this.externalPlan(declaredDriftedState()).calls;
        assertEq(remaining.length, 0);
        assertEq(LibDeclaredState.describePlan(remaining), "no changes");
    }

    function testDescribePlanDriftedKindsIsNumberedLines() external view {
        assertEq(
            LibDeclaredState.describePlan(this.externalPlan(declaredDriftedState()).calls),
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
        PreStateCheck[] memory checks = this.externalPlan(declaredDriftedState()).checks;
        assertEq(checks.length, 10);

        assertEq(checks[0].target, address(ownable));
        assertEq(checks[0].data, abi.encodeCall(Ownable.owner, ()));
        assertEq(checks[0].expectedResultHash, keccak256(abi.encode(true, abi.encode(ROOT_SAFE))));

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

        assertEq(checks[6].target, address(accessControl));
        assertEq(checks[6].data, abi.encodeCall(AccessControlEnumerable.getRoleMembers, (bytes32(0))));
        assertEq(checks[6].expectedResultHash, keccak256(abi.encode(false, "")));

        bytes32 nameHash = keccak256(bytes(BINDING_NAME));
        assertEq(checks[7].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(checks[7].data, abi.encodeCall(IConfigRegistryV5.getV5, (AUTHORITY, nameHash)));
        assertEq(
            checks[7].expectedResultHash,
            keccak256(
                abi.encode(
                    false, abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, nameHash)
                )
            )
        );

        assertEq(checks[8].target, address(beacon));
        assertEq(checks[8].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
        assertEq(checks[8].expectedResultHash, keccak256(abi.encode(true, abi.encode(beacon.implementation()))));

        assertEq(checks[9].target, address(beacon));
        assertEq(checks[9].data, abi.encodeCall(Ownable.owner, ()));
        assertEq(checks[9].expectedResultHash, keccak256(abi.encode(true, abi.encode(ROOT_SAFE))));
    }

    function testPlanDriftedKindsChecksPassUntilThePlanExecutes() external {
        PreStateChecker checker = new PreStateChecker();
        DeclaredStatePlan memory planned = this.externalPlan(declaredDriftedState());
        checker.check(planned.checks);

        vm.warp(1000);
        for (uint256 i = 0; i < planned.calls.length; i++) {
            vm.prank(
                planned.calls[i].target == LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS
                    ? AUTHORITY
                    : ROOT_SAFE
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
        DeclaredState memory state = declaredDriftedState();
        state.chainId = 1;
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, 1, block.chainid));
        this.externalPlan(state);
    }

    function testPlanKindCheckRefusalRevertsWithResourceLabel() external {
        DeclaredState memory state = declaredDriftedState();
        state.resources[0] =
            ownerKind.resource("vault", OwnerDeclaration({target: address(ownable), owner: address(0)}));
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "vault", "zero owner"));
        this.externalPlan(state);
    }

    function externalPlanWith(Vm source, DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(source, state, LibDeclaredState.expectedStateHash(state));
    }

    /// The set request the kind states for the fixture's role.
    function holderSetRequest() internal view returns (bytes memory) {
        Observation[] memory observations = roleSetKind.observe(roleSetResource("").data);
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) return observations[i].data;
        }
        revert("no set");
    }

    function expectHolderSetRefused(bytes memory refusal) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector, address(accessControl), holderSetRequest(), refusal
            )
        );
    }

    function testPlanRefusesWhenTheSubgraphIsUnavailable() external {
        Vm unavailable = Vm(address(new SubgraphSourceVm("")));
        DeclaredState memory state = declaredDriftedState();
        expectHolderSetRefused(
            abi.encodeWithSelector(LibDeclaredState.AbsenceNotIndexed.selector, address(accessControl))
        );
        this.externalPlanWith(unavailable, state);
    }

    function testPlanRefusesWhenTheSubgraphLagsThePinnedBlock() external {
        uint256 indexedBlock = vm.parseJsonUint(vm.readFile(SUBGRAPH), ".block");
        DeclaredState memory state = declaredDriftedState();
        vm.roll(indexedBlock + 1);
        expectHolderSetRefused(
            abi.encodeWithSelector(LibDeclaredState.SubgraphBehind.selector, indexedBlock, indexedBlock + 1)
        );
        this.externalPlan(state);
    }

    function testPlanCodeResourceAloneHasNoCallsAndNoChecks() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = codeResource("vault-code");
        DeclaredStatePlan memory planned = this.externalPlan(declaredState(resources));
        assertEq(planned.calls.length, 0);
        assertEq(planned.checks.length, 0);
    }

    function leadingDriftedResources(uint256 count) internal view returns (Resource[] memory) {
        Resource[] memory drifted = driftedState().resources;
        Resource[] memory leading = new Resource[](count);
        for (uint256 i = 0; i < count; i++) {
            leading[i] = drifted[i];
        }
        return leading;
    }

    function testPlanCodeResourceAddsNoCallsAndNoChecksToOtherKinds() external view {
        Resource[] memory withCode = leadingDriftedResources(5);
        assertEq(address(withCode[4].kind), address(codeKind));
        DeclaredStatePlan memory planned = this.externalPlan(declaredState(withCode));
        DeclaredStatePlan memory plannedOthers = this.externalPlan(declaredState(leadingDriftedResources(4)));
        assertEq(abi.encode(planned.calls), abi.encode(plannedOthers.calls));
        assertEq(abi.encode(planned.checks), abi.encode(plannedOthers.checks));
    }

    function testPlanReadResourceAddsNoCallsAndNoChecksToOtherKinds() external view {
        DeclaredState memory withRead = declaredDriftedState();
        assertEq(address(withRead.resources[5].kind), address(readKind));
        DeclaredStatePlan memory planned = this.externalPlan(withRead);
        DeclaredStatePlan memory plannedOthers = this.externalPlan(declaredState(leadingDriftedResources(5)));
        assertEq(planned.calls.length, 5);
        assertEq(abi.encode(planned.calls), abi.encode(plannedOthers.calls));
        assertEq(abi.encode(planned.checks), abi.encode(plannedOthers.checks));
        assertEq(abi.encode(planned.calls), abi.encode(plannedOthers.calls));
        assertEq(abi.encode(planned.checks), abi.encode(plannedOthers.checks));
        assertEq(plannedOthers.expectations.length, 0);
    }

    function testPlanDriftedKindsExpectationIsTheReadOfTheDeclaredImplementation() external view {
        DeclaredStatePlan memory planned = this.externalPlan(declaredDriftedState());
        assertEq(planned.expectations.length, 1);
        assertEq(planned.expectations[0].target, address(beacon));
        assertEq(planned.expectations[0].data, abi.encodeCall(UpgradeableBeacon.implementation, ()));
        assertEq(
            planned.expectations[0].expectedResultHash, keccak256(abi.encode(true, abi.encode(declaredImplementation)))
        );
        assertEq(planned.expectationDescriptions.length, 1);
        assertEq(
            planned.expectationDescriptions[0],
            string.concat("vault-implementation answers ", vm.toString(abi.encode(declaredImplementation)))
        );
    }

    function testPlanReadResourceAloneRevertsExpectationUnmetUntilTheDeclaredUpgradeRuns() external {
        Resource[] memory resources = new Resource[](1);
        resources[0] = readResource("vault-implementation");
        DeclaredState memory state = declaredState(resources);
        address live = beacon.implementation();
        assertNotEq(live, declaredImplementation);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibDeclaredState.ExpectationUnmet.selector,
                "vault-implementation",
                address(beacon),
                abi.encodeCall(UpgradeableBeacon.implementation, ()),
                abi.encode(declaredImplementation),
                true,
                abi.encode(live)
            )
        );
        this.externalPlan(state);

        vm.prank(ROOT_SAFE);
        beacon.upgradeTo(declaredImplementation);
        DeclaredStatePlan memory planned = this.externalPlan(state);
        assertEq(planned.calls.length, 0);
        assertEq(planned.checks.length, 0);
        assertEq(planned.expectations.length, 1);
    }

    function testPlanReplacedCodeRevertsCodehashMismatch() external {
        DeclaredState memory state = declaredDriftedState();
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
        DeclaredState memory state = declaredDriftedState();
        state.resources[4] = codeKind.resource(
            "vault-code",
            CodeDeclaration({target: undeployed, codehash: keccak256(type(MockImplementation).runtimeCode)})
        );
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, undeployed));
        this.externalPlan(state);
    }

    function testPlanImplementationWithCodeRemovedRevertsImplementationNotDeployed() external {
        DeclaredState memory state = declaredDriftedState();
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
        DeclaredState memory state = declaredDriftedState();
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

    function testPlanReplacedRegistryCodeRevertsUnexpectedConfigRegistryCodeHash() external {
        DeclaredState memory state = declaredDriftedState();
        this.externalPlan(state);
        vm.etch(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"60006000fd");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.UnexpectedConfigRegistryCodeHash.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH,
                keccak256(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS.code)
            )
        );
        this.externalPlan(state);
    }

    function testPlanWrongFallbackHandlerCodehashRevertsSafeCodehashMismatch() external {
        address handler = LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER;
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, LibSafe.SAFE_V1_4_1_L2_SINGLETON_RUNTIME_CODE);
        vm.etch(LibSafe.SAFE_V1_4_1_PROXY_FACTORY, LibSafe.SAFE_V1_4_1_PROXY_FACTORY_RUNTIME_CODE);
        vm.etch(handler, LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_RUNTIME_CODE);
        address safe = address(
            SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY)
                .createProxyWithNonce(
                    LibSafe.SAFE_V1_4_1_L2_SINGLETON,
                    abi.encodeCall(
                        Safe.setup, (members(), 1, address(0), "", handler, address(0), 0, payable(address(0)))
                    ),
                    0
                )
        );
        SafePolicyResourceKind safePolicyKind = new SafePolicyResourceKind();
        SafePolicyDeclaration memory declaration = SafePolicyDeclaration({
            safe: payable(safe),
            owners: members(),
            threshold: 1,
            modules: new address[](0),
            guard: address(0),
            fallbackHandler: handler,
            fallbackHandlerCodehash: LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_CODEHASH
        });

        DeclaredState memory drifted = declaredDriftedState();
        Resource[] memory resources = new Resource[](drifted.resources.length + 1);
        for (uint256 i = 0; i < drifted.resources.length; i++) {
            resources[i] = drifted.resources[i];
        }
        resources[drifted.resources.length] = safePolicyKind.resource("root", declaration);
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
        });
        assertEq(abi.encode(this.externalPlan(state).calls), abi.encode(this.externalPlan(drifted).calls));

        bytes32 wrong = keccak256(type(MockImplementation).runtimeCode);
        declaration.fallbackHandlerCodehash = wrong;
        state.resources[drifted.resources.length] = safePolicyKind.resource("root", declaration);
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeCodehashMismatch.selector, handler, wrong, keccak256(handler.code))
        );
        this.externalPlan(state);
    }
}
