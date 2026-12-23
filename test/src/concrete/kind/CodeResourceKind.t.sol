// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Declared, ObservationResult, PlannedCall, Resource} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {CodeDeclaration, CodeResourceKind} from "../../../../src/concrete/kind/CodeResourceKind.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";

contract CodeResourceKindTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant FUNDED = address(0xF00D);
    bytes32 internal constant STATE_HASH = keccak256("state");

    address internal constant TEXT_TARGET = 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed;
    bytes32 internal constant LEADING_ZERO_HASH = 0x000000000000000000000000000000000000000000000000000000000000c0de;

    bytes internal constant REPLACEMENT_CODE = hex"60006000fd";

    CodeResourceKind internal kind;
    address internal target;
    bytes32 internal expected;

    function setUp() public {
        kind = new CodeResourceKind();
        target = address(new MockImplementation());
        expected = keccak256(type(MockImplementation).runtimeCode);
    }

    function data(address targetAddress, bytes32 codehash) internal pure returns (bytes memory) {
        return abi.encode(CodeDeclaration({target: targetAddress, codehash: codehash}));
    }

    function assumeUndeployed(address account) internal view {
        vm.assume(account != address(0));
        vm.assume(account.code.length == 0);
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("vault-code", CodeDeclaration({target: target, codehash: expected}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault-code");
        assertEq(resource.data, data(target, expected));
    }

    function testNameIsCode() external view {
        assertEq(kind.name(), "code");
    }

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory declared = kind.declares(anyData);
        assertEq(declared.safe, address(0));
        assertEq(declared.timelock, address(0));
    }

    function testObserveIsEmpty(address targetAddress, bytes32 codehash) external view {
        assertEq(kind.observe(data(targetAddress, codehash)).length, 0);
    }

    function testPlanIsEmpty(
        address rootSafe,
        bytes32 stateHash,
        string memory label,
        address targetAddress,
        bytes32 codehash
    ) external view {
        assertEq(
            kind.plan(
                rootSafe, stateHash, label, data(targetAddress, codehash), new bytes[](0), new ObservationResult[](0)
            )
            .length,
            0
        );
    }

    function testPlanOfObservedDeployedCodeIsEmpty() external view {
        bytes memory declaration = data(target, expected);
        PlannedCall[] memory calls = kind.plan(
            ROOT_SAFE,
            STATE_HASH,
            "vault-code",
            declaration,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration))
        );
        assertEq(calls.length, 0);
    }

    function testCheckRefusesZeroTarget(bytes32 codehash) external view {
        assertEq(kind.check(data(address(0), codehash)), "zero target");
    }

    function testCheckRefusesZeroCodehash() external view {
        assertEq(kind.check(data(target, bytes32(0))), "zero codehash");
    }

    function testCheckRefusesZeroTargetBeforeZeroCodehash() external view {
        assertEq(kind.check(data(address(0), bytes32(0))), "zero target");
    }

    function testCheckRefusesZeroCodehashBeforeReadingTargetCode(address undeployed) external view {
        assumeUndeployed(undeployed);
        assertEq(kind.check(data(undeployed, bytes32(0))), "zero codehash");
    }

    function testCheckRevertsCodeNotDeployedForTargetWithoutCode(address undeployed, bytes32 codehash) external {
        assumeUndeployed(undeployed);
        vm.assume(codehash != bytes32(0));
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, undeployed));
        kind.check(data(undeployed, codehash));
    }

    function testCheckRevertsCodeNotDeployedForFundedAccountDeclaredAtEmptyCodeHash() external {
        vm.deal(FUNDED, 1 ether);
        assertEq(FUNDED.codehash, keccak256(""));
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, FUNDED));
        kind.check(data(FUNDED, keccak256("")));
    }

    function testCheckRevertsCodeNotDeployedAfterCodeIsRemoved() external {
        vm.etch(target, "");
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodeNotDeployed.selector, target));
        kind.check(data(target, expected));
    }

    function testCheckRevertsCodehashMismatchWithDeclaredThenLiveHash(bytes32 declared) external {
        vm.assume(declared != bytes32(0));
        vm.assume(declared != expected);
        vm.expectRevert(abi.encodeWithSelector(CodeResourceKind.CodehashMismatch.selector, target, declared, expected));
        kind.check(data(target, declared));
    }

    function testCheckRevertsCodehashMismatchAfterCodeIsReplaced() external {
        assertEq(kind.check(data(target, expected)), "");
        vm.etch(target, REPLACEMENT_CODE);
        vm.expectRevert(
            abi.encodeWithSelector(
                CodeResourceKind.CodehashMismatch.selector, target, expected, keccak256(REPLACEMENT_CODE)
            )
        );
        kind.check(data(target, expected));
    }

    function testCheckAcceptsDeployedCodeAtDeclaredHash() external view {
        assertEq(kind.check(data(target, expected)), "");
    }

    function testDescribeIsCodeHashOfLabelWithPaddedHash() external view {
        assertEq(
            kind.describe("vault-code", data(TEXT_TARGET, LEADING_ZERO_HASH)),
            "code hash of vault-code is 0x000000000000000000000000000000000000000000000000000000000000c0de"
        );
    }

    function testEmitJsonIsChecksummedTargetThenPaddedCodehash() external view {
        assertEq(
            kind.emitJson(data(TEXT_TARGET, LEADING_ZERO_HASH)),
            "\"target\":\"0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\",\"codehash\":\"0x000000000000000000000000000000000000000000000000000000000000c0de\""
        );
    }
}
