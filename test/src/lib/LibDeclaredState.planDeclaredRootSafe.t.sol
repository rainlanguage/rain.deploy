// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeProxyFactory} from "safe-global-safe-smart-account-1.4.1-3/contracts/proxies/SafeProxyFactory.sol";
import {Observation, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, DeclaredStatePlan, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {ConfigBinding} from "../../../src/lib/LibConfigRegistryRegister.sol";
import {LibSafe} from "../../../src/lib/LibSafe.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {
    CloneInitialisationDeclaration,
    CloneInitialisationResourceKind
} from "../../../src/concrete/kind/CloneInitialisationResourceKind.sol";
import {CodeDeclaration, CodeResourceKind} from "../../../src/concrete/kind/CodeResourceKind.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../src/concrete/kind/RegistryBindingResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {SafePolicyDeclaration, SafePolicyResourceKind} from "../../../src/concrete/kind/SafePolicyResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {
    TwoStepOwnerDeclaration,
    TwoStepOwnerResourceKind
} from "../../../src/concrete/kind/TwoStepOwnerResourceKind.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

contract LibDeclaredStatePlanDeclaredRootSafeTest is Test {
    address internal constant SAFE_OWNER_A = address(0xA1);
    address internal constant SAFE_OWNER_B = address(0xB1);
    uint256 internal constant SAFE_THRESHOLD = 1;
    uint256 internal constant MAX_OTHER_RESOURCES = 8;
    bytes32 internal constant ROLE = keccak256("ROLE");
    bytes32 internal constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 internal constant CODEHASH = keccak256("codehash");

    MockPlannedCallsResourceKind internal mockKind;
    MockObservationEchoResourceKind internal echoKind;
    OwnerResourceKind internal ownerKind;
    TwoStepOwnerResourceKind internal twoStepOwnerKind;
    BeaconImplementationResourceKind internal beaconKind;
    RoleSetResourceKind internal roleSetKind;
    RegistryBindingResourceKind internal bindingKind;
    CodeResourceKind internal codeKind;
    CloneInitialisationResourceKind internal cloneKind;
    TimelockResourceKind internal timelockKind;
    SafePolicyResourceKind internal safePolicyKind;
    Safe internal safe;
    Safe internal secondSafe;
    uint256 internal saltNonce;

    function setUp() public {
        mockKind = new MockPlannedCallsResourceKind();
        echoKind = new MockObservationEchoResourceKind();
        ownerKind = new OwnerResourceKind();
        twoStepOwnerKind = new TwoStepOwnerResourceKind();
        beaconKind = new BeaconImplementationResourceKind();
        roleSetKind = new RoleSetResourceKind();
        bindingKind = new RegistryBindingResourceKind();
        codeKind = new CodeResourceKind();
        cloneKind = new CloneInitialisationResourceKind();
        timelockKind = new TimelockResourceKind();
        safePolicyKind = new SafePolicyResourceKind();
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, LibSafe.SAFE_V1_4_1_L2_SINGLETON_RUNTIME_CODE);
        vm.etch(LibSafe.SAFE_V1_4_1_PROXY_FACTORY, LibSafe.SAFE_V1_4_1_PROXY_FACTORY_RUNTIME_CODE);
        safe = deploySafe();
        secondSafe = deploySafe();
    }

    function safeOwners() internal pure returns (address[] memory) {
        address[] memory list = new address[](2);
        list[0] = SAFE_OWNER_A;
        list[1] = SAFE_OWNER_B;
        return list;
    }

    function deploySafe() internal returns (Safe) {
        bytes memory setup = abi.encodeCall(
            Safe.setup, (safeOwners(), SAFE_THRESHOLD, address(0), "", address(0), address(0), 0, payable(address(0)))
        );
        return Safe(
            payable(address(
                    SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY)
                        .createProxyWithNonce(LibSafe.SAFE_V1_4_1_L2_SINGLETON, setup, saltNonce++)
                ))
        );
    }

    function safePolicyResource(Safe deployed) internal view returns (Resource memory) {
        return safePolicyKind.resource(
            "safe",
            SafePolicyDeclaration({
                safe: payable(address(deployed)),
                owners: safeOwners(),
                threshold: SAFE_THRESHOLD,
                modules: new address[](0),
                guard: address(0),
                fallbackHandler: address(0),
                fallbackHandlerCodehash: bytes32(0)
            })
        );
    }

    function externalPlan(DeclaredState memory state) external view returns (DeclaredStatePlan memory) {
        return LibDeclaredState.plan(vm, state, LibDeclaredState.expectedStateHash(state));
    }

    function stateOf(address rootSafe, Resource[] memory declared) internal view returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid, rootSafe: rootSafe, resources: declared, dataSources: new DataSource[](0)
        });
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function resources(Resource memory a) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](1);
        list[0] = a;
        return list;
    }

    function resources(Resource memory a, Resource memory b) internal pure returns (Resource[] memory) {
        Resource[] memory list = new Resource[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function callResource(uint160 id) internal view returns (Resource memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: address(id),
            data: abi.encode(id),
            description: vm.toString(uint256(id)),
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        return mockKind.resource("call", "", calls);
    }

    function everyOtherKind(address account) internal view returns (Resource[] memory) {
        Resource[] memory list = new Resource[](10);
        list[0] = ownerKind.resource("owner", OwnerDeclaration({target: account, owner: account}));
        list[1] = twoStepOwnerKind.resource("two-step", TwoStepOwnerDeclaration({target: account, owner: account}));
        list[2] = beaconKind.resource(
            "beacon",
            BeaconImplementationDeclaration({beacon: account, beaconCodehash: CODEHASH, implementation: account})
        );
        list[3] = roleSetKind.resource(
            "roles",
            RoleSetDeclaration({
                target: account, roleName: "ROLE", role: ROLE, adminRole: ADMIN_ROLE, members: one(account)
            })
        );
        list[4] = bindingKind.resource(
            RegistryBindingDeclaration({
                authority: account,
                binding: ConfigBinding({name: "binding", valueType: "address", value: abi.encode(account), meta: ""})
            })
        );
        list[5] = codeKind.resource("code", CodeDeclaration({target: account, codehash: CODEHASH}));
        list[6] = cloneKind.resource(
            "clone",
            CloneInitialisationDeclaration({
                target: account, beacon: account, implementation: account, initializeCall: abi.encode(account)
            })
        );
        list[7] = timelockKind.resource(
            "timelock",
            TimelockDeclaration({
                timelock: account,
                codehash: CODEHASH,
                minDelay: 0,
                proposers: one(account),
                executors: one(account),
                cancellers: one(account)
            })
        );
        list[8] = mockKind.resource("mock", "", new PlannedCall[](0));
        list[9] = echoKind.resource("echo", new Observation[](0));
        return list;
    }

    function assertRefused(address rootSafe, Resource[] memory declared) internal {
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.RootSafeNotDeclared.selector, rootSafe));
        this.externalPlan(stateOf(rootSafe, declared));
    }

    function testNoResourcesRevertsRootSafeNotDeclared(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        assertRefused(rootSafe, new Resource[](0));
    }

    function testEveryOtherKindNamingTheRootSafeRevertsRootSafeNotDeclared(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        assertRefused(rootSafe, everyOtherKind(rootSafe));
    }

    function testDeclarationAlreadyInStateRevertsRootSafeNotDeclared(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        address owner = makeAddr("owner");
        Resource memory inState =
            ownerKind.resource("owned", OwnerDeclaration({target: address(new MockOwnable(owner)), owner: owner}));
        DeclaredStatePlan memory planned =
            this.externalPlan(stateOf(rootSafe, resources(inState, mockKind.declaringSafe("root safe", rootSafe))));
        assertEq(planned.calls.length, 0);

        assertRefused(rootSafe, resources(inState));
    }

    function testSafePolicyDeclaringTheRootSafeAsDeployedPlansNoCalls() external view {
        Resource memory policy = safePolicyResource(safe);
        DeclaredStatePlan memory planned = this.externalPlan(stateOf(address(safe), resources(policy)));
        assertEq(planned.calls.length, 0);
        Observation[] memory observations = safePolicyKind.observe(policy.data);
        assertGt(observations.length, 0);
        assertEq(planned.checks.length, observations.length);
        for (uint256 i = 0; i < observations.length; i++) {
            assertEq(planned.checks[i].target, address(safe));
            assertEq(planned.checks[i].data, observations[i].data);
        }
    }

    function testSafePolicyForAnotherSafeRevertsRootSafeNotDeclared() external {
        Resource memory policy = safePolicyResource(secondSafe);
        assertEq(this.externalPlan(stateOf(address(secondSafe), resources(policy))).calls.length, 0);

        assertRefused(address(safe), resources(policy));
    }

    function testResourceDeclaringAnotherSafeRevertsRootSafeNotDeclared(address rootSafe, address anotherSafe)
        external
    {
        vm.assume(rootSafe != address(0) && rootSafe != anotherSafe);
        Resource memory declaring = mockKind.declaringSafe("another safe", anotherSafe);
        assertRefused(rootSafe, resources(declaring));
        assertRefused(rootSafe, resources(declaring, callResource(1)));
        assertRefused(rootSafe, resources(callResource(1), declaring));
    }

    function testResourceDeclaringATimelockAtTheRootSafeRevertsRootSafeNotDeclared(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        Resource memory declaring = mockKind.declaring("timelock", rootSafe);
        assertEq(mockKind.declares(declaring.data).timelock, rootSafe);
        assertRefused(rootSafe, resources(declaring));
    }

    function testWrongChainRevertsDeclaredStateWrongChainBeforeRootSafeNotDeclared(uint256 chainId, address rootSafe)
        external
    {
        vm.assume(chainId != block.chainid && rootSafe != address(0));
        DeclaredState memory state = stateOf(rootSafe, everyOtherKind(rootSafe));
        state.chainId = chainId;
        vm.expectRevert(
            abi.encodeWithSelector(LibDeclaredState.DeclaredStateWrongChain.selector, chainId, block.chainid)
        );
        this.externalPlan(state);

        assertRefused(rootSafe, state.resources);
    }

    function testZeroRootSafeRevertsZeroRootSafeThoughEveryOtherKindDeclaresZero(address account) external {
        Resource[] memory declared = everyOtherKind(account);
        for (uint256 i = 0; i < declared.length; i++) {
            assertEq(declared[i].kind.declares(declared[i].data).safe, address(0));
        }
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalPlan(stateOf(address(0), declared));
    }

    function testUndeclaredRootSafeIsRefusedBeforeAFailingCheck(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        Resource memory failing = mockKind.resource("failing", "refused", new PlannedCall[](0));
        assertRefused(rootSafe, resources(failing));

        DeclaredState memory state =
            stateOf(rootSafe, resources(failing, mockKind.declaringSafe("root safe", rootSafe)));
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ResourceCheckFailed.selector, "failing", "refused"));
        this.externalPlan(state);
    }

    function testUndeclaredRootSafeIsRefusedBeforeARevertingCheck(address rootSafe) external {
        vm.assume(rootSafe != address(0));
        address undeployed = makeAddr("undeployed");
        Resource memory reverting = codeKind.resource("code", CodeDeclaration({target: undeployed, codehash: CODEHASH}));
        assertRefused(rootSafe, resources(reverting));

        DeclaredState memory state =
            stateOf(rootSafe, resources(reverting, mockKind.declaringSafe("root safe", rootSafe)));
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, undeployed));
        this.externalPlan(state);
    }

    function testDeclaringResourceSatisfiesAtAnyPosition(address rootSafe, uint8 others, uint8 position) external view {
        vm.assume(rootSafe != address(0));
        uint256 count = bound(others, 0, MAX_OTHER_RESOURCES);
        uint256 at = bound(position, 0, count);
        Resource[] memory declared = new Resource[](count + 1);
        uint160 id = 0;
        for (uint256 i = 0; i <= count; i++) {
            declared[i] = i == at ? mockKind.declaringSafe("root safe", rootSafe) : callResource(++id);
        }

        PlannedCall[] memory calls = this.externalPlan(stateOf(rootSafe, declared)).calls;

        assertEq(calls.length, count);
        uint160 expected = 0;
        for (uint256 i = 0; i < count; i++) {
            expected++;
            assertEq(calls[i].target, address(expected));
            assertEq(calls[i].data, abi.encode(expected));
        }
    }
}
