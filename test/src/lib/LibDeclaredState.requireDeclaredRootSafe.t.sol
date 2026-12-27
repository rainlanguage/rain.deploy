// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Declared, PlannedCall, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {SafePolicyDeclaration, SafePolicyResourceKind} from "../../../src/concrete/kind/SafePolicyResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {MockPlannedCallsResourceKind} from "../../concrete/MockPlannedCallsResourceKind.sol";

/// Every state carries a fuzzed chain id: the rule holds for a state of any chain.
contract LibDeclaredStateRequireDeclaredRootSafeTest is Test {
    uint256 internal constant MAX_OTHER_RESOURCES = 8;

    MockPlannedCallsResourceKind internal mockKind;
    SafePolicyResourceKind internal safePolicyKind;
    TimelockResourceKind internal timelockKind;

    function setUp() public {
        mockKind = new MockPlannedCallsResourceKind();
        safePolicyKind = new SafePolicyResourceKind();
        timelockKind = new TimelockResourceKind();
    }

    function externalRequireDeclaredRootSafe(DeclaredState memory state) external pure {
        LibDeclaredState.requireDeclaredRootSafe(state);
    }

    function stateOf(uint256 chainId, address rootSafe, Resource[] memory declared)
        internal
        pure
        returns (DeclaredState memory)
    {
        return DeclaredState({
            chainId: chainId, rootSafe: rootSafe, resources: declared, dataSources: new DataSource[](0)
        });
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

    function safePolicyResource(SafePolicyDeclaration memory policy, address safe)
        internal
        view
        returns (Resource memory)
    {
        policy.safe = payable(safe);
        return safePolicyKind.resource("safe policy", policy);
    }

    function timelockResource(TimelockDeclaration memory policy, address timelock)
        internal
        view
        returns (Resource memory)
    {
        policy.timelock = timelock;
        return timelockKind.resource("timelock", policy);
    }

    function assertRootSafeNotDeclared(uint256 chainId, address rootSafe, Resource[] memory declared) internal {
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.RootSafeNotDeclared.selector, rootSafe));
        this.externalRequireDeclaredRootSafe(stateOf(chainId, rootSafe, declared));
    }

    function assertZeroRootSafe(uint256 chainId, Resource[] memory declared) internal {
        vm.expectRevert(abi.encodeWithSelector(LibDeclaredState.ZeroRootSafe.selector));
        this.externalRequireDeclaredRootSafe(stateOf(chainId, address(0), declared));
    }

    function testZeroRootSafeRevertsZeroRootSafeThoughResourcesDeclareZero(
        uint256 chainId,
        SafePolicyDeclaration memory policy
    ) external {
        Resource memory zeroPolicy = safePolicyResource(policy, address(0));
        Resource memory zeroMock = mockKind.declaringSafe("zero safe", address(0));
        assertEq(safePolicyKind.declares(zeroPolicy.data).safe, address(0));
        assertEq(mockKind.declares(zeroMock.data).safe, address(0));

        assertZeroRootSafe(chainId, resources(zeroPolicy));
        assertZeroRootSafe(chainId, resources(zeroMock));
        assertZeroRootSafe(chainId, resources(zeroPolicy, zeroMock));
        assertZeroRootSafe(chainId, new Resource[](0));
    }

    function testNoResourcesRevertsRootSafeNotDeclared(uint256 chainId, address rootSafe) external {
        vm.assume(rootSafe != address(0));
        assertRootSafeNotDeclared(chainId, rootSafe, new Resource[](0));
    }

    function testResourcesDeclaringAnotherSafeRevertRootSafeNotDeclared(
        uint256 chainId,
        address rootSafe,
        address anotherSafe,
        SafePolicyDeclaration memory policy
    ) external {
        vm.assume(rootSafe != address(0) && rootSafe != anotherSafe);
        Resource memory anotherPolicy = safePolicyResource(policy, anotherSafe);
        Resource memory anotherMock = mockKind.declaringSafe("another safe", anotherSafe);
        Resource memory undeclaring = mockKind.resource("undeclaring", "", new PlannedCall[](0));

        assertRootSafeNotDeclared(chainId, rootSafe, resources(anotherPolicy));
        assertRootSafeNotDeclared(chainId, rootSafe, resources(anotherMock));
        assertRootSafeNotDeclared(chainId, rootSafe, resources(undeclaring));
        assertRootSafeNotDeclared(chainId, rootSafe, resources(anotherPolicy, anotherMock));
    }

    /// The same list is refused once the policy names another Safe, so the policy is what satisfies it.
    function testSafePolicyDeclaringTheRootSafeSatisfiesAtAnyPosition(
        uint256 chainId,
        address rootSafe,
        address anotherSafe,
        SafePolicyDeclaration memory policy,
        uint8 others,
        uint8 position
    ) external {
        vm.assume(rootSafe != address(0) && rootSafe != anotherSafe);
        uint256 count = bound(others, 0, MAX_OTHER_RESOURCES);
        uint256 at = bound(position, 0, count);
        Resource[] memory declared = new Resource[](count + 1);
        for (uint256 i = 0; i <= count; i++) {
            declared[i] = mockKind.declaringSafe("another safe", anotherSafe);
        }

        declared[at] = safePolicyResource(policy, rootSafe);
        Declared memory declares = safePolicyKind.declares(declared[at].data);
        assertEq(declares.safe, rootSafe);
        assertEq(declares.timelock, address(0));
        this.externalRequireDeclaredRootSafe(stateOf(chainId, rootSafe, declared));

        declared[at] = safePolicyResource(policy, anotherSafe);
        assertRootSafeNotDeclared(chainId, rootSafe, declared);
    }

    function testResourceDeclaringATimelockAtTheRootSafeRevertsRootSafeNotDeclared(
        uint256 chainId,
        address rootSafe,
        TimelockDeclaration memory policy
    ) external {
        vm.assume(rootSafe != address(0));
        Resource memory timelock = timelockResource(policy, rootSafe);
        Resource memory mockTimelock = mockKind.declaring("mock timelock", rootSafe);
        Declared memory declares = timelockKind.declares(timelock.data);
        assertEq(declares.timelock, rootSafe);
        assertEq(declares.safe, address(0));
        declares = mockKind.declares(mockTimelock.data);
        assertEq(declares.timelock, rootSafe);
        assertEq(declares.safe, address(0));

        assertRootSafeNotDeclared(chainId, rootSafe, resources(timelock));
        assertRootSafeNotDeclared(chainId, rootSafe, resources(mockTimelock));
        assertRootSafeNotDeclared(chainId, rootSafe, resources(timelock, mockTimelock));
    }
}
