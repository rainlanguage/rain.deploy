// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {BindingRefusal, ConfigBinding, LibConfigRegistryRegister} from "../../../src/lib/LibConfigRegistryRegister.sol";

contract LibConfigRegistryRegisterBindingRefusalTest is Test {
    function binding(string memory name, string memory valueType, bytes memory value)
        internal
        pure
        returns (ConfigBinding memory)
    {
        return ConfigBinding({name: name, valueType: valueType, value: value, meta: ""});
    }

    function assertRefusal(ConfigBinding memory configBinding, BindingRefusal expected) internal pure {
        assertEq(uint256(LibConfigRegistryRegister.bindingRefusal(configBinding)), uint256(expected));
    }

    function testCanonicalBindingIsNotRefused() external pure {
        assertRefusal(binding("a.b", "address", abi.encode(address(0xD0))), BindingRefusal.None);
        assertRefusal(binding("a.b", "uint256", new bytes(64)), BindingRefusal.None);
    }

    function testNonCanonicalNameIsRefused() external pure {
        assertRefusal(binding("A.b", "address", abi.encode(address(0xD0))), BindingRefusal.NonCanonicalName);
        assertRefusal(binding("ab", "address", abi.encode(address(0xD0))), BindingRefusal.NonCanonicalName);
        assertRefusal(binding("", "address", abi.encode(address(0xD0))), BindingRefusal.NonCanonicalName);
    }

    function testEmptyValueIsRefused() external pure {
        assertRefusal(binding("a.b", "address", ""), BindingRefusal.EmptyValue);
    }

    function testPartialWordValueIsRefused() external pure {
        assertRefusal(binding("a.b", "address", abi.encodePacked(address(0xD0))), BindingRefusal.NonCanonicalValue);
        assertRefusal(binding("a.b", "address", new bytes(1)), BindingRefusal.NonCanonicalValue);
        assertRefusal(binding("a.b", "address", new bytes(33)), BindingRefusal.NonCanonicalValue);
    }

    function testEmptyValueTypeIsRefused() external pure {
        assertRefusal(binding("a.b", "", abi.encode(address(0xD0))), BindingRefusal.EmptyValueType);
    }

    function testNonCanonicalNameRefusedBeforeEmptyValue() external pure {
        assertRefusal(binding("A", "address", ""), BindingRefusal.NonCanonicalName);
    }

    function testNonCanonicalNameRefusedBeforeEveryOtherRefusal() external pure {
        assertRefusal(binding("A", "", new bytes(1)), BindingRefusal.NonCanonicalName);
        assertRefusal(binding("A", "", ""), BindingRefusal.NonCanonicalName);
    }

    function testEmptyValueRefusedBeforeEmptyValueType() external pure {
        assertRefusal(binding("a.b", "", ""), BindingRefusal.EmptyValue);
    }

    function testPartialWordValueRefusedBeforeEmptyValueType() external pure {
        assertRefusal(binding("a.b", "", new bytes(31)), BindingRefusal.NonCanonicalValue);
    }

    function testRefusalIsTheFirstFailingCheck(string memory name, string memory valueType, bytes memory value)
        external
        pure
    {
        BindingRefusal expected;
        if (!LibConfigRegistryRegister.isCanonicalName(name)) {
            expected = BindingRefusal.NonCanonicalName;
        } else if (value.length == 0) {
            expected = BindingRefusal.EmptyValue;
        } else if (value.length % 32 != 0) {
            expected = BindingRefusal.NonCanonicalValue;
        } else if (bytes(valueType).length == 0) {
            expected = BindingRefusal.EmptyValueType;
        } else {
            expected = BindingRefusal.None;
        }
        assertRefusal(binding(name, valueType, value), expected);
    }
}
