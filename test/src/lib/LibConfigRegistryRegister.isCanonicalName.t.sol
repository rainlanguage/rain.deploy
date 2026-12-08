// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibConfigRegistryRegister} from "../../../src/lib/LibConfigRegistryRegister.sol";

contract LibConfigRegistryRegisterIsCanonicalNameTest is Test {
    function externalCheckName(string memory name) external pure {
        LibConfigRegistryRegister.checkName(name);
    }

    /// Mixed alphabet so the fuzzer reaches canonical names as well as refused ones.
    function nameFrom(bytes memory seed) internal pure returns (string memory) {
        bytes memory alphabet = "ab0.-A_";
        bytes memory name = new bytes(seed.length);
        for (uint256 i = 0; i < seed.length; i++) {
            name[i] = alphabet[uint8(seed[i]) % alphabet.length];
        }
        return string(name);
    }

    function assertAgreesWithCheckName(string memory name) internal view {
        bool canonical = LibConfigRegistryRegister.isCanonicalName(name);
        try this.externalCheckName(name) {
            assertTrue(canonical);
        } catch (bytes memory err) {
            assertFalse(canonical);
            assertEq(err, abi.encodeWithSelector(LibConfigRegistryRegister.NonCanonicalName.selector, name));
        }
    }

    function testCanonicalNamesAreCanonical() external pure {
        assertTrue(LibConfigRegistryRegister.isCanonicalName("a.b"));
        assertTrue(LibConfigRegistryRegister.isCanonicalName("st0x.token-owner-safe"));
        assertTrue(LibConfigRegistryRegister.isCanonicalName("z9.0-a"));
    }

    function testNonCanonicalNamesAreNotCanonical() external pure {
        assertFalse(LibConfigRegistryRegister.isCanonicalName(""));
        assertFalse(LibConfigRegistryRegister.isCanonicalName("a"));
        assertFalse(LibConfigRegistryRegister.isCanonicalName("A.b"));
        assertFalse(LibConfigRegistryRegister.isCanonicalName("a..b"));
        assertFalse(LibConfigRegistryRegister.isCanonicalName("a.b-"));
        assertFalse(LibConfigRegistryRegister.isCanonicalName("1a.b"));
    }

    function testIsCanonicalNameIffCheckNameAccepts(string memory name) external view {
        assertAgreesWithCheckName(name);
    }

    function testIsCanonicalNameIffCheckNameAcceptsNearAlphabet(bytes memory seed) external view {
        assertAgreesWithCheckName(nameFrom(seed));
    }
}
