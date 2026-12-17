// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {NetworkDependency} from "./LibRainDeploy.sol";
import {LibRainDeployMemory} from "./LibRainDeployMemory.sol";

/// Bytes produced on demand: `load(key)`.
struct LazyBytes {
    function(uint256) internal view returns (bytes memory) load;
    uint256 key;
}

/// A dependency list produced on demand: `load(key)`.
struct LazyDependencies {
    function(uint256) internal view returns (NetworkDependency[] memory) load;
    uint256 key;
}

/// A generated loader was asked for a key it has no entry for.
/// @param key The key.
error LazyKeyOutOfRange(uint256 key);

using LibLazyBytes for LazyBytes global;
using LibLazyBytes for LazyDependencies global;

/// @title LibLazyBytes
/// @notice Loads and inspects `LazyBytes` and `LazyDependencies`. Nothing writes into loaded values in place: an
/// inlined value's `get` returns the same memory every time.
library LibLazyBytes {
    /// @param b The lazy bytes.
    /// @return The bytes. The caller MUST NOT keep them past any `reclaim` of memory allocated before this call.
    function get(LazyBytes memory b) internal view returns (bytes memory) {
        return b.load(b.key);
    }

    /// @param b The lazy bytes.
    /// @return `keccak256` of the bytes, loading and reclaiming them.
    function hash(LazyBytes memory b) internal view returns (bytes32) {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes32 h = keccak256(get(b));
        LibRainDeployMemory.reclaim(pointer);
        return h;
    }

    /// @param b The lazy bytes.
    /// @return The length of the bytes, loading and reclaiming them.
    function length(LazyBytes memory b) internal view returns (uint256) {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        uint256 l = get(b).length;
        LibRainDeployMemory.reclaim(pointer);
        return l;
    }

    /// @param b The lazy bytes.
    /// @return Whether the bytes are at least one word long.
    /// @return The first word of the bytes, or zero when shorter than a word.
    function firstWord(LazyBytes memory b) internal view returns (bool, bytes32) {
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        bytes memory value = get(b);
        bool full = value.length >= 0x20;
        bytes32 word;
        if (full) {
            assembly ("memory-safe") {
                word := mload(add(value, 0x20))
            }
        }
        LibRainDeployMemory.reclaim(pointer);
        return (full, word);
    }

    /// Wraps bytes already in memory. Reclaiming `value`'s memory while the result is in use is caller UB.
    /// @param value The bytes.
    /// @return Lazy bytes whose `get` returns `value` itself.
    function inlined(bytes memory value) internal pure returns (LazyBytes memory) {
        uint256 key;
        assembly ("memory-safe") {
            key := value
        }
        return LazyBytes(loadInlinedBytes, key);
    }

    /// @return Lazy bytes whose `get` returns empty bytes.
    function empty() internal pure returns (LazyBytes memory) {
        return LazyBytes(loadEmpty, 0);
    }

    /// @param d The lazy dependencies.
    /// @return The dependencies. The caller MUST NOT keep them past any `reclaim` of memory allocated before this call.
    function get(LazyDependencies memory d) internal view returns (NetworkDependency[] memory) {
        return d.load(d.key);
    }

    /// Wraps dependencies already in memory. Reclaiming `value`'s memory while the result is in use is caller UB.
    /// @param value The dependencies.
    /// @return Lazy dependencies whose `get` returns `value` itself.
    function inlined(NetworkDependency[] memory value) internal pure returns (LazyDependencies memory) {
        uint256 key;
        assembly ("memory-safe") {
            key := value
        }
        return LazyDependencies(loadInlinedDependencies, key);
    }

    function loadInlinedBytes(uint256 key) private pure returns (bytes memory) {
        bytes memory value;
        assembly ("memory-safe") {
            value := key
        }
        return value;
    }

    function loadEmpty(uint256) private pure returns (bytes memory) {
        return "";
    }

    function loadInlinedDependencies(uint256 key) private pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory value;
        assembly ("memory-safe") {
            value := key
        }
        return value;
    }
}
