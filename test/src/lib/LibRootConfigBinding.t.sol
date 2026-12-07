// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibConfigRegistryDeploy} from "../../../src/lib/LibConfigRegistryDeploy.sol";
import {ConfigBinding} from "../../../src/lib/LibConfigRegistryRegister.sol";
import {LibRegistryAuthority} from "../../../src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "../../../src/lib/LibSafeTx.sol";

import {LibRootConfigBinding, RootNameBoundToOther} from "../../../src/lib/LibRootConfigBinding.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {ConfigRegistry} from "../../../src/concrete/ConfigRegistry.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";

/// @title LibRootConfigBindingTest
/// @notice `needsBinding` wants an unbound name bound, passes one the root bound to the binding, and refuses one the
/// root bound to another value or type; `bound` reports the root's binding against the expected one; another
/// authority's binding is not the root's; the authored register transaction makes the root's binding.
contract LibRootConfigBindingTest is Test {
    function setUp() external {
        LibRainDeploy.etchZoltuFactory(vm);
        address registry = LibRainDeploy.deployZoltu(type(ConfigRegistry).creationCode);
        assertEq(registry, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
    }

    function bind(address authority, bytes32 name, string memory valueType, bytes memory value) internal {
        vm.warp(block.timestamp + 1);
        vm.prank(authority);
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS).registerV5(
            authority, name, valueType, value, ""
        );
    }

    function addressBinding(address value) internal pure returns (ConfigBinding memory) {
        return ConfigBinding("", "address", abi.encode(value), "");
    }

    function externalNeedsBinding(bytes32 name, ConfigBinding memory binding) external view returns (bool) {
        return LibRootConfigBinding.needsBinding(name, binding);
    }

    function externalBound(bytes32 name, ConfigBinding memory binding)
        external
        view
        returns (bool, bytes memory, uint256)
    {
        return LibRootConfigBinding.bound(name, binding);
    }

    function bindAsRoot(bytes32 name, string memory valueType, address value) internal {
        bind(LibRegistryAuthority.ROOT_AUTHORITY, name, valueType, abi.encode(value));
    }

    function assertBound(
        bytes32 name,
        address expected,
        bool expectedIsBound,
        bytes memory expectedValue,
        uint256 expectedRegisteredAt
    ) internal view {
        (bool isBound, bytes memory value, uint256 registeredAt) = this.externalBound(name, addressBinding(expected));
        assertEq(isBound, expectedIsBound, "bound to the binding");
        assertEq(value, expectedValue, "bound value");
        assertEq(registeredAt, expectedRegisteredAt, "bound at");
    }

    function testFuzzAnUnboundNameNeedsBinding(bytes32 name, address value) external view {
        assertTrue(this.externalNeedsBinding(name, addressBinding(value)), "needs binding");
        assertBound(name, value, false, "", 0);
    }

    function testFuzzANameBoundToTheBindingNeedsNone(bytes32 name, address value) external {
        bindAsRoot(name, "address", value);
        assertFalse(this.externalNeedsBinding(name, addressBinding(value)), "needs no binding");
        assertBound(name, value, true, abi.encode(value), block.timestamp);
    }

    function testFuzzANameBoundEarlierToTheBindingNeedsNone(bytes32 name, address value, uint32 age) external {
        bindAsRoot(name, "address", value);
        uint256 boundAt = block.timestamp;
        vm.warp(boundAt + age);
        assertFalse(this.externalNeedsBinding(name, addressBinding(value)), "needs no binding");
        assertBound(name, value, true, abi.encode(value), boundAt);
    }

    function testFuzzANameBoundToAnotherValueIsRefused(bytes32 name, address value, address other) external {
        vm.assume(value != other);
        bindAsRoot(name, "address", other);
        vm.expectRevert(abi.encodeWithSelector(RootNameBoundToOther.selector, name, abi.encode(other), block.timestamp));
        this.externalNeedsBinding(name, addressBinding(value));
        assertBound(name, value, false, abi.encode(other), block.timestamp);
    }

    function testFuzzANameBoundToTheValueAsAnotherTypeIsRefused(bytes32 name, address value) external {
        bindAsRoot(name, "uint256", value);
        vm.expectRevert(abi.encodeWithSelector(RootNameBoundToOther.selector, name, abi.encode(value), block.timestamp));
        this.externalNeedsBinding(name, addressBinding(value));
        assertBound(name, value, false, abi.encode(value), block.timestamp);
    }

    function testFuzzANameReboundToTheBindingNeedsNone(bytes32 name, address value, address other) external {
        vm.assume(value != other);
        bindAsRoot(name, "address", other);
        bindAsRoot(name, "address", value);
        assertFalse(this.externalNeedsBinding(name, addressBinding(value)), "needs no binding");
        assertBound(name, value, true, abi.encode(value), block.timestamp);
    }

    function testFuzzAnotherAuthoritysBindingIsNotTheRoots(address authority, bytes32 name, address value) external {
        vm.assume(authority != LibRegistryAuthority.ROOT_AUTHORITY);
        assumeNotForgeAddress(authority);
        bind(authority, name, "address", abi.encode(value));
        assertTrue(this.externalNeedsBinding(name, addressBinding(value)), "needs binding");
        assertBound(name, value, false, "", 0);
    }

    function testFuzzTheRegisterTxMakesTheRootsBinding(bytes32 name, address value) external {
        SafeTx memory registerTx = LibRootConfigBinding.registerTx(name, addressBinding(value));
        assertEq(registerTx.to, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS, "registry");
        assertEq(registerTx.value, 0, "no value");
        assertEq(uint8(registerTx.operation), uint8(Enum.Operation.Call), "call");
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        // slither-disable-next-line low-level-calls
        (bool ok,) = registerTx.to.call(registerTx.data);
        assertTrue(ok, "register");
        assertFalse(this.externalNeedsBinding(name, addressBinding(value)), "needs no binding");
        assertBound(name, value, true, abi.encode(value), block.timestamp);
    }
}
