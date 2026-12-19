// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// The OpenZeppelin 5.7.0 `TimelockController` operation surface, declared so
/// importers never share a compilation unit with the dependency's pinned
/// `timelock` profile.
interface ITimelockOperations {
    enum OperationState {
        Unset,
        Waiting,
        Ready,
        Done
    }

    event CallScheduled(
        bytes32 indexed id,
        uint256 indexed index,
        address target,
        uint256 value,
        bytes data,
        bytes32 predecessor,
        uint256 delay
    );

    // forge-lint: disable-next-line(mixed-case-function)
    // slither-disable-next-line naming-convention
    function EXECUTOR_ROLE() external view returns (bytes32);

    function hasRole(bytes32 role, address account) external view returns (bool);

    function getMinDelay() external view returns (uint256);

    function getTimestamp(bytes32 id) external view returns (uint256);

    function getOperationState(bytes32 id) external view returns (OperationState);

    function isOperationPending(bytes32 id) external view returns (bool);

    function hashOperationBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt
    ) external pure returns (bytes32);

    function scheduleBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt,
        uint256 delay
    ) external;

    function cancel(bytes32 id) external;

    function executeBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt
    ) external payable;

    function updateDelay(uint256 newDelay) external;
}
