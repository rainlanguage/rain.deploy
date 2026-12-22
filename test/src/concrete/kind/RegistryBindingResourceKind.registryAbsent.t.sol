// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibConfigRegistryDeploy} from "../../../../src/generated/LibConfigRegistryDeploy.sol";
import {LibConfigRegistry} from "../../../../src/lib/LibConfigRegistry.sol";
import {ConfigBinding} from "../../../../src/lib/LibConfigRegistryRegister.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../../src/concrete/kind/RegistryBindingResourceKind.sol";

/// The registry was never deployed on this chain.
contract RegistryBindingResourceKindRegistryAbsentTest is Test {
    address internal constant AUTHORITY = address(0xA11CE);
    string internal constant NAME = "rain.declared-owner";
    address internal constant DECLARED_VALUE = address(0xD0);

    RegistryBindingResourceKind internal kind;

    function setUp() public {
        kind = new RegistryBindingResourceKind();
        assertEq(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS.code.length, 0);
    }

    function data(address authority, string memory name, string memory valueType, bytes memory value)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(
            RegistryBindingDeclaration({
                authority: authority,
                binding: ConfigBinding({name: name, valueType: valueType, value: value, meta: ""})
            })
        );
    }

    function expectUnexpectedRegistryCode(bytes32 actual) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.UnexpectedConfigRegistryCodeHash.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH,
                actual
            )
        );
    }

    function testCheckReturnsEveryDeclarationRefusalWithRegistryAbsent() external view {
        assertEq(kind.check(data(address(0), NAME, "address", abi.encode(DECLARED_VALUE))), "zero authority");
        assertEq(
            kind.check(data(AUTHORITY, "Rain.Owner", "address", abi.encode(DECLARED_VALUE))), "non-canonical name"
        );
        assertEq(kind.check(data(AUTHORITY, NAME, "address", "")), "empty value");
        assertEq(
            kind.check(data(AUTHORITY, NAME, "address", abi.encodePacked(DECLARED_VALUE))), "non-canonical value"
        );
        assertEq(kind.check(data(AUTHORITY, NAME, "", abi.encode(DECLARED_VALUE))), "empty value type");
    }

    function testCheckAcceptableBindingWithRegistryAbsentRaisesUnexpectedConfigRegistryCodeHash() external {
        expectUnexpectedRegistryCode(bytes32(0));
        kind.check(data(AUTHORITY, NAME, "address", abi.encode(DECLARED_VALUE)));
    }

    function testCheckAcceptableBindingWithFundedRegistryAddressRaisesUnexpectedConfigRegistryCodeHash() external {
        vm.deal(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS, 1);
        expectUnexpectedRegistryCode(keccak256(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS.code));
        kind.check(data(AUTHORITY, NAME, "address", abi.encode(DECLARED_VALUE)));
    }
}
