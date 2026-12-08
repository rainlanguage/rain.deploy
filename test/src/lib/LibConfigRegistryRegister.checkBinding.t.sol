// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IConfigRegistryV5} from "../../../src/interface/IConfigRegistryV5.sol";
import {BindingRefusal, ConfigBinding, LibConfigRegistryRegister} from "../../../src/lib/LibConfigRegistryRegister.sol";

contract LibConfigRegistryRegisterCheckBindingTest is Test {
    function externalCheckBinding(ConfigBinding memory configBinding) external pure {
        LibConfigRegistryRegister.checkBinding(configBinding);
    }

    function binding(string memory name, string memory valueType, bytes memory value)
        internal
        pure
        returns (ConfigBinding memory)
    {
        return ConfigBinding({name: name, valueType: valueType, value: value, meta: ""});
    }

    function nameFrom(bytes memory seed) internal pure returns (string memory) {
        bytes memory alphabet = "ab0.-A";
        bytes memory name = new bytes(seed.length);
        for (uint256 i = 0; i < seed.length; i++) {
            name[i] = alphabet[uint8(seed[i]) % alphabet.length];
        }
        return string(name);
    }

    function testCanonicalBindingDoesNotRevert() external view {
        this.externalCheckBinding(binding("a.b", "address", abi.encode(address(0xD0))));
    }

    function testNonCanonicalNameRevertsNonCanonicalName() external {
        vm.expectRevert(abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalName.selector, "A"));
        this.externalCheckBinding(binding("A", "", ""));
    }

    function testEmptyValueRevertsEmptyValue() external {
        vm.expectRevert(abi.encodeWithSelector(IConfigRegistryV5.EmptyValue.selector, keccak256("a.b")));
        this.externalCheckBinding(binding("a.b", "", ""));
    }

    function testPartialWordValueRevertsNonCanonicalValue() external {
        bytes memory value = abi.encodePacked(address(0xD0));
        vm.expectRevert(abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalValue.selector, value));
        this.externalCheckBinding(binding("a.b", "", value));
    }

    function testEmptyValueTypeRevertsEmptyValueType() external {
        vm.expectRevert(abi.encodeWithSelector(IConfigRegistryV5.EmptyValueType.selector, keccak256("a.b")));
        this.externalCheckBinding(binding("a.b", "", abi.encode(address(0xD0))));
    }

    function expectedError(ConfigBinding memory configBinding, BindingRefusal refusal)
        internal
        pure
        returns (bytes memory)
    {
        if (refusal == BindingRefusal.NonCanonicalName) {
            return abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalName.selector, configBinding.name);
        }
        if (refusal == BindingRefusal.EmptyValue) {
            return abi.encodeWithSelector(IConfigRegistryV5.EmptyValue.selector, keccak256(bytes(configBinding.name)));
        }
        if (refusal == BindingRefusal.NonCanonicalValue) {
            return abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalValue.selector, configBinding.value);
        }
        return abi.encodeWithSelector(IConfigRegistryV5.EmptyValueType.selector, keccak256(bytes(configBinding.name)));
    }

    function testRevertsIffRefused(bytes memory nameSeed, bool emptyValueType, uint8 valueLength) external view {
        ConfigBinding memory configBinding =
            binding(nameFrom(nameSeed), emptyValueType ? "" : "address", new bytes(valueLength));
        BindingRefusal refusal = LibConfigRegistryRegister.bindingRefusal(configBinding);
        try this.externalCheckBinding(configBinding) {
            assertEq(uint256(refusal), uint256(BindingRefusal.None));
        } catch (bytes memory err) {
            assertTrue(refusal != BindingRefusal.None);
            assertEq(err, expectedError(configBinding, refusal));
        }
    }
}
