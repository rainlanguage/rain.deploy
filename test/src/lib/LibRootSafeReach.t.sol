// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {LibRootSafeReach} from "../../../src/lib/LibRootSafeReach.sol";
import {ITimelockControllerState} from "../../../src/lib/LibTimelockController.sol";
import {MockImplementation} from "../../concrete/MockImplementation.sol";
import {MockScriptedAnswer} from "../../concrete/MockScriptedAnswer.sol";

contract LibRootSafeReachTest is Test {
    uint256 internal constant DELAY = 2 days;

    address internal sRootSafe;
    address internal sStranger;

    function setUp() public {
        sRootSafe = makeAddr("rootSafe");
        sStranger = makeAddr("stranger");
    }

    function externalTimelock(address rootSafe, address target, address holder) external view returns (address) {
        return LibRootSafeReach.timelock(rootSafe, target, holder);
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function proposedOnBy(address proposer) internal returns (TimelockController) {
        return new TimelockController(DELAY, one(proposer), one(address(0)), address(0));
    }

    function expectOutOfReach(address target, address holder) internal {
        vm.expectRevert(abi.encodeWithSelector(LibRootSafeReach.HolderOutOfReach.selector, target, holder));
    }

    function mockHasRole(TimelockController timelock, bytes memory answer) internal {
        vm.mockCall(
            address(timelock), abi.encodeCall(IAccessControl.hasRole, (timelock.PROPOSER_ROLE(), sRootSafe)), answer
        );
    }

    function testRootSafeHolderIsZero(address rootSafe, address target) external view {
        assertEq(this.externalTimelock(rootSafe, target, rootSafe), address(0));
    }

    function testTimelockTheRootSafeProposesOnIsTheTimelock(address target) external {
        TimelockController timelock = proposedOnBy(sRootSafe);
        assertEq(this.externalTimelock(sRootSafe, target, address(timelock)), address(timelock));
    }

    function testTimelockTheRootSafeDoesNotProposeOnIsOutOfReach(address target) external {
        TimelockController timelock = proposedOnBy(sStranger);
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testTimelockTheRootSafeHoldsEveryRoleButProposerOnIsOutOfReach(address target) external {
        TimelockController timelock = new TimelockController(DELAY, one(sStranger), one(sRootSafe), address(this));
        timelock.grantRole(timelock.CANCELLER_ROLE(), sRootSafe);
        timelock.grantRole(timelock.DEFAULT_ADMIN_ROLE(), sRootSafe);
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testTimelockTheRootSafeNoLongerProposesOnIsOutOfReach(address target) external {
        TimelockController timelock = new TimelockController(DELAY, one(sRootSafe), one(address(0)), address(this));
        assertEq(this.externalTimelock(sRootSafe, target, address(timelock)), address(timelock));
        timelock.revokeRole(timelock.PROPOSER_ROLE(), sRootSafe);
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testHolderWithoutCodeIsOutOfReach(address target, address holder) external {
        vm.assume(holder.code.length == 0 && holder != sRootSafe);
        expectOutOfReach(target, holder);
        this.externalTimelock(sRootSafe, target, holder);
    }

    function testContractWithoutTheRoleFunctionsIsOutOfReach(address target) external {
        address holder = address(new MockImplementation());
        expectOutOfReach(target, holder);
        this.externalTimelock(sRootSafe, target, holder);
    }

    function testContractNamingAProposerRoleWithoutHasRoleIsOutOfReach(address target, bytes32 role) external {
        address holder = address(new MockImplementation());
        vm.mockCall(holder, abi.encodeCall(ITimelockControllerState.PROPOSER_ROLE, ()), abi.encode(role));
        expectOutOfReach(target, holder);
        this.externalTimelock(sRootSafe, target, holder);
    }

    function testProposerRoleAnswerOfAnotherLengthIsOutOfReach(address target, bytes memory answer) external {
        vm.assume(answer.length != abi.encode(bytes32(0)).length);
        MockScriptedAnswer holder = new MockScriptedAnswer();
        holder.setAnswer(false, answer);
        vm.mockCall(address(holder), abi.encodeWithSelector(IAccessControl.hasRole.selector), abi.encode(true));
        expectOutOfReach(target, address(holder));
        this.externalTimelock(sRootSafe, target, address(holder));
    }

    function testHasRoleAnswerOfAnotherLengthIsOutOfReach(address target, bytes memory answer) external {
        vm.assume(answer.length != abi.encode(true).length);
        TimelockController timelock = proposedOnBy(sRootSafe);
        mockHasRole(timelock, answer);
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testHasRoleTrueWordFollowedByMoreIsOutOfReach(address target, bytes memory more) external {
        vm.assume(more.length != 0);
        TimelockController timelock = proposedOnBy(sRootSafe);
        mockHasRole(timelock, bytes.concat(abi.encode(true), more));
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testHasRoleNonBooleanWordIsOutOfReach(address target, uint256 word) external {
        vm.assume(keccak256(abi.encode(word)) != keccak256(abi.encode(true)));
        TimelockController timelock = proposedOnBy(sRootSafe);
        mockHasRole(timelock, abi.encode(word));
        expectOutOfReach(target, address(timelock));
        this.externalTimelock(sRootSafe, target, address(timelock));
    }

    function testContractAnsweringOneNonBooleanWordToBothCallsIsOutOfReach(address target, uint256 word) external {
        vm.assume(keccak256(abi.encode(word)) != keccak256(abi.encode(true)));
        MockScriptedAnswer holder = new MockScriptedAnswer();
        holder.setAnswer(false, abi.encode(word));
        expectOutOfReach(target, address(holder));
        this.externalTimelock(sRootSafe, target, address(holder));
    }

    function testContractAnsweringTrueToBothCallsIsTheTimelock(address target) external {
        MockScriptedAnswer holder = new MockScriptedAnswer();
        holder.setAnswer(false, abi.encode(true));
        assertEq(this.externalTimelock(sRootSafe, target, address(holder)), address(holder));
    }
}
