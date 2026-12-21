// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

/// `uses`, `creates` and `destroys` are `LibEdge` edges. A call runs after every call creating an edge it uses and
/// before every call destroying one.
struct PlannedCall {
    address timelock;
    address target;
    bytes data;
    string description;
    bytes32[] uses;
    bytes32[] creates;
    bytes32[] destroys;
}

/// `StorageRead` reads the slot `abi.decode(data, (bytes32))` off-chain and is not guarded on chain.
enum ObservationForm {
    StaticCall,
    StorageRead
}

struct Observation {
    ObservationForm form;
    address target;
    bytes data;
}

/// A reverting staticcall is an observed state, not an error. A storage read
/// succeeds with `abi.encode(value)`.
struct ObservationResult {
    ObservationForm form;
    address target;
    bytes data;
    bool success;
    bytes returnData;
}

enum SafetyRuleKind {
    NoDeployKey,
    AuthorityIsSafe,
    MinSafeThreshold,
    MinTimelockDelay,
    TimelockExecutorOpen
}

struct SafetyRule {
    SafetyRuleKind kind;
    bytes data;
}

struct Resource {
    IResourceKind kind;
    string label;
    bytes data;
}

/// Implemented by script-side kind contracts that are never deployed on chain.
interface IResourceKind {
    error ObservationReverted(address target, bytes data, bytes returnData);

    function name() external pure returns (string memory);

    /// Evaluates the declaration and every rule in `rules` that applies to the kind.
    /// `declared` is every resource of the declared state, this one included.
    function check(SafetyRule[] memory rules, Resource[] memory declared, bytes memory data)
        external
        view
        returns (string memory);

    function observe(bytes memory data) external view returns (Observation[] memory);

    /// `results` are the outcomes of `observe(data)`'s observations, in order.
    /// `rootSafe` is the chain's root Safe the bundle runs as.
    function plan(address rootSafe, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        view
        returns (PlannedCall[] memory);

    function describe(string memory label, bytes memory data) external view returns (string memory);

    /// JSON object members without braces, every string value escaped.
    function emitJson(bytes memory data) external pure returns (string memory);
}
