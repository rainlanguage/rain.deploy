// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";

/// `startBroadcast` was given address zero, which means no broadcast is open.
error ZeroBroadcaster();

/// @title LocalForkVm
/// @notice Forks each catalogue alias as the local EVM at its catalogue chain id, or at `sReportedChainId` once set,
/// copying the storage and etching the code set for a fork each time it is selected, and formats addresses as the
/// cheatcodes do.
contract LocalForkVm {
    /// A storage copy made on selecting a fork.
    /// @param from The account copied.
    /// @param to The account given `from`'s storage.
    struct StorageCopy {
        address from;
        address to;
    }

    /// A code etch made on selecting a fork.
    /// @param target The account etched.
    /// @param code The code `target` is given.
    struct CodeEtch {
        address target;
        bytes code;
    }

    /// The cheatcodes this stands in front of.
    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    /// The chain id every fork selected reports once set; 0 for each fork's catalogue chain id.
    uint256 public sReportedChainId;

    /// The account a broadcast started and not yet stopped would broadcast as; 0 outside one.
    address public sBroadcaster;

    /// The storage copies made on selecting each fork id.
    mapping(uint256 => StorageCopy[]) internal sStorageCopies;

    /// The code etches made on selecting each fork id.
    mapping(uint256 => CodeEtch[]) internal sCodeEtches;

    /// Makes every fork selected from now on report `chainId`.
    /// @param chainId The chain id to report.
    function setReportedChainId(uint256 chainId) external {
        sReportedChainId = chainId;
    }

    /// A catalogue alias's fork id, which is its catalogue chain id.
    /// @param network The alias.
    /// @return The fork id.
    function createFork(string calldata network) external pure returns (uint256) {
        string[] memory names = new string[](1);
        names[0] = network;
        return LibRainDeploy.declaredNetworkConfigs(names)[0].chainId;
    }

    /// Makes `to` hold `from`'s storage each time fork `forkId` is selected from now on.
    /// @param forkId The fork id.
    /// @param from The account copied.
    /// @param to The account given `from`'s storage.
    function copyStorageOnSelect(uint256 forkId, address from, address to) external {
        sStorageCopies[forkId].push(StorageCopy({from: from, to: to}));
    }

    /// Makes `target` hold `code` each time fork `forkId` is selected from now on.
    /// @param forkId The fork id.
    /// @param target The account etched.
    /// @param code The code `target` is given.
    function etchOnSelect(uint256 forkId, address target, bytes calldata code) external {
        sCodeEtches[forkId].push(CodeEtch({target: target, code: code}));
    }

    /// Sets the local EVM's chain id to the fork's, or to `sReportedChainId` once set, then makes the fork's storage
    /// copies and code etches.
    /// @param forkId The fork id.
    function selectFork(uint256 forkId) external {
        VM.chainId(sReportedChainId == 0 ? forkId : sReportedChainId);
        StorageCopy[] storage copies = sStorageCopies[forkId];
        for (uint256 i = 0; i < copies.length; i++) {
            VM.copyStorage(copies[i].from, copies[i].to);
        }
        CodeEtch[] storage etches = sCodeEtches[forkId];
        for (uint256 i = 0; i < etches.length; i++) {
            VM.etch(etches[i].target, etches[i].code);
        }
    }

    /// The address of a private key.
    /// @param privateKey The key.
    /// @return Its address.
    function rememberKey(uint256 privateKey) external pure returns (address) {
        return VM.addr(privateKey);
    }

    /// Broadcasts nothing, recording `broadcaster` as `sBroadcaster` until `stopBroadcast`. Zero is refused, as it
    /// means no broadcast is open.
    /// @param broadcaster The account that would broadcast.
    function startBroadcast(address broadcaster) external {
        if (broadcaster == address(0)) revert ZeroBroadcaster();
        sBroadcaster = broadcaster;
    }

    /// Broadcasts nothing, clearing `sBroadcaster`.
    function stopBroadcast() external {
        sBroadcaster = address(0);
    }

    /// The local EVM's chain id.
    /// @return The chain id.
    function getChainId() external view returns (uint256) {
        return VM.getChainId();
    }

    /// Formats an address as the cheatcode does.
    /// @param value The address.
    /// @return It, formatted.
    function toString(address value) external pure returns (string memory) {
        return VM.toString(value);
    }

    /// Formats bytes as the cheatcode does.
    /// @param value The bytes.
    /// @return They, formatted.
    function toString(bytes calldata value) external pure returns (string memory) {
        return VM.toString(value);
    }

    /// Formats a word as the cheatcode does.
    /// @param value The word.
    /// @return It, formatted.
    function toString(bytes32 value) external pure returns (string memory) {
        return VM.toString(value);
    }

    /// Formats a number as the cheatcode does.
    /// @param value The number.
    /// @return It, formatted.
    function toString(uint256 value) external pure returns (string memory) {
        return VM.toString(value);
    }
}
