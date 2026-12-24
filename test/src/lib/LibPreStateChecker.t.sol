// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {PreStateChecker} from "../../../src/concrete/PreStateChecker.sol";
import {LibPreStateChecker} from "../../../src/lib/LibPreStateChecker.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibAccountCode} from "../../lib/LibAccountCode.sol";

contract LibPreStateCheckerTest is Test {
    /// External for `vm.expectRevert`'s call depth.
    function externalDeployedAddress() external view returns (address) {
        return LibPreStateChecker.deployedAddress();
    }

    function expectRefusal(bytes32 actualCodeHash) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibPreStateChecker.UnexpectedPreStateCheckerCodeHash.selector,
                LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS,
                LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH,
                actualCodeHash
            )
        );
    }

    function testReturnsTheAddressTheCheckerDeploysToWhenItHoldsTheCheckerCode() external {
        address deployed = LibRainDeploy.etchAndDeployZoltu(vm, type(PreStateChecker).creationCode);
        assertEq(keccak256(deployed.code), LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH);

        assertEq(this.externalDeployedAddress(), deployed);
    }

    /// An account that does not exist has a code hash of zero.
    function testNeverTouchedAddressIsRefusedWithAZeroCodeHash() external {
        assertEq(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length, 0);
        assertEq(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.balance, 0);

        expectRefusal(bytes32(0));
        this.externalDeployedAddress();
    }

    /// An account that exists without code hashes the empty string.
    function testFundedAddressWithoutCodeIsRefusedWithTheEmptyCodeHash(uint256 balance) external {
        balance = bound(balance, 1, type(uint128).max);
        vm.deal(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS, balance);
        assertEq(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length, 0);

        expectRefusal(keccak256(""));
        this.externalDeployedAddress();
    }

    function testOtherCodeIsRefusedWithTheHashOfThatCode(bytes memory code) external {
        vm.assume(code.length > 0);
        vm.assume(code[0] != 0xEF);
        vm.assume(keccak256(code) != LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_CODEHASH);
        vm.etch(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS, code);

        expectRefusal(keccak256(code));
        this.externalDeployedAddress();
    }

    /// A delegated account hashes its designator, never the delegate's code.
    function testAddressDelegatedToTheCheckerIsRefusedWithTheHashOfTheDesignator() external {
        address deployed = LibRainDeploy.etchAndDeployZoltu(vm, type(PreStateChecker).creationCode);
        bytes memory designator = LibAccountCode.delegationDesignator(makeAddr("elsewhere"));
        vm.etch(makeAddr("elsewhere"), deployed.code);
        vm.etch(LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS, designator);

        expectRefusal(keccak256(designator));
        this.externalDeployedAddress();
    }
}
