// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LazyBytes, LazyDependencies, LazyKeyOutOfRange, LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {DeployDependency, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployMemory} from "../../../src/lib/LibRainDeployMemory.sol";
import {LibAddressRegistryReleased} from "../../../src/generated/LibAddressRegistryReleased.sol";
import {
    CREATION_CODE as ADDRESS_REGISTRY_0_1_18_CREATION_CODE
} from "../../../src/generated/0_1_18/AddressRegistry.sol";

contract LibLazyBytesTest is Test {
    /// Builds fresh bytes from `key` on every load, so each load allocates.
    function repeated(uint256 key) internal pure returns (bytes memory) {
        // forge-lint: disable-next-line(unsafe-typecast)
        return abi.encodePacked(key, key, uint8(key));
    }

    function testGetReturnsTheInlinedBytesThemselves(bytes memory value) external view {
        LazyBytes memory lazy = LibLazyBytes.inlined(value);
        bytes memory got = lazy.get();
        uint256 valueAt;
        uint256 gotAt;
        assembly ("memory-safe") {
            valueAt := value
            gotAt := got
        }
        assertEq(gotAt, valueAt);
        assertEq(lazy.get(), value);
    }

    function testGetLoadsTheKey(uint256 key) external view {
        assertEq(LazyBytes(repeated, key).get(), repeated(key));
    }

    function testEmptyIsEmpty() external view {
        assertEq(LibLazyBytes.empty().get(), "");
        assertEq(LibLazyBytes.empty().length(), 0);
        assertEq(LibLazyBytes.empty().hash(), keccak256(""));
        (bool full, bytes32 word) = LibLazyBytes.empty().firstWord();
        assertFalse(full);
        assertEq(word, bytes32(0));
    }

    function testHashIsTheKeccakOfTheBytes(bytes memory value) external view {
        assertEq(LibLazyBytes.inlined(value).hash(), keccak256(value));
    }

    function testLengthIsTheLengthOfTheBytes(bytes memory value) external view {
        assertEq(LibLazyBytes.inlined(value).length(), value.length);
    }

    function testFirstWordOfAtLeastAWord(bytes memory value) external view {
        vm.assume(value.length >= 0x20);
        (bool full, bytes32 word) = LibLazyBytes.inlined(value).firstWord();
        assertTrue(full);
        // forge-lint: disable-next-line(unsafe-typecast)
        assertEq(word, bytes32(value));
    }

    function testFirstWordOfLessThanAWordIsZero(bytes memory value) external view {
        vm.assume(value.length < 0x20);
        (bool full, bytes32 word) = LibLazyBytes.inlined(value).firstWord();
        assertFalse(full);
        assertEq(word, bytes32(0));
    }

    function testHashRestoresTheFreeMemoryPointer(uint256 key) external view {
        LazyBytes memory lazy = LazyBytes(repeated, key);
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        assertEq(lazy.hash(), keccak256(repeated(key)));
        LibRainDeployMemory.reclaim(pointer);
        lazy.hash();
        assertEq(LibRainDeployMemory.freeMemoryPointer(), pointer);
    }

    function testLengthRestoresTheFreeMemoryPointer(uint256 key) external view {
        LazyBytes memory lazy = LazyBytes(repeated, key);
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        assertEq(lazy.length(), 0x41);
        assertEq(LibRainDeployMemory.freeMemoryPointer(), pointer);
    }

    function testFirstWordRestoresTheFreeMemoryPointer(uint256 key) external view {
        LazyBytes memory lazy = LazyBytes(repeated, key);
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        (bool full, bytes32 word) = lazy.firstWord();
        assertEq(LibRainDeployMemory.freeMemoryPointer(), pointer);
        assertTrue(full);
        assertEq(word, bytes32(key));
    }

    function testGetReturnsTheInlinedDependenciesThemselves(address deployedAddress, bytes32 codeHash) external view {
        NetworkDependency[] memory value = new NetworkDependency[](1);
        value[0] = NetworkDependency({
            networks: new string[](1),
            dependency: DeployDependency({deployedAddress: deployedAddress, codeHash: codeHash})
        });
        value[0].networks[0] = "a";
        LazyDependencies memory lazy = LibLazyBytes.inlined(value);
        NetworkDependency[] memory got = lazy.get();
        uint256 valueAt;
        uint256 gotAt;
        assembly ("memory-safe") {
            valueAt := value
            gotAt := got
        }
        assertEq(gotAt, valueAt);
        assertEq(abi.encode(got), abi.encode(value));
    }

    function externalCreationCode(uint256 i) external pure returns (bytes memory) {
        return LibAddressRegistryReleased.creationCode(i);
    }

    function externalDescribedByMeta(uint256 i) external pure returns (bytes memory) {
        return LibAddressRegistryReleased.describedByMeta(i);
    }

    function testGeneratedLoaderRefusesAKeyPastItsEntries(uint256 i) external {
        i = bound(i, 9, type(uint256).max);
        vm.expectRevert(abi.encodeWithSelector(LazyKeyOutOfRange.selector, i));
        this.externalCreationCode(i);
    }

    function testGeneratedLoaderLoadsItsLastEntry() external view {
        assertEq(this.externalCreationCode(8), ADDRESS_REGISTRY_0_1_18_CREATION_CODE);
    }

    function testGeneratedLoaderWithNoEntriesRefusesEveryKey(uint256 i) external {
        vm.expectRevert(abi.encodeWithSelector(LazyKeyOutOfRange.selector, i));
        this.externalDescribedByMeta(i);
    }
}
