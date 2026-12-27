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
/// `SubgraphSet` reads the subgraph set `abi.decode(data, (SubgraphSetQuery))` asks for on `target` as
/// `abi.encode(bytes32[])`;
/// its members are the stated fields of every matching entity at the snapshot's block, as hints the kind confirms on
/// chain, and it is not guarded on chain. It fails when the answering subgraph does not index `target` from creation
/// or lags the pinned block, so a kind asserting absence refuses rather than assume it complete.
/// `Expectation` staticcalls `target` with the `data` of `abi.decode(data, (ExpectedCall))` and states its `answer`.
enum ObservationForm {
    StaticCall,
    StorageRead,
    SubgraphSet,
    Expectation
}

struct Observation {
    ObservationForm form;
    address target;
    bytes data;
}

struct ExpectedCall {
    bytes data;
    bytes answer;
}

/// Every entity of `collection` matching `filter`, the body of its `where` argument, each giving `fields` in order,
/// one word each. `subgraph` names the subgraph asked, by the name the snapshot tool is given its URL under; empty
/// is rain.deploy's subgraph code. `onDataSource`: for rain.deploy's code, the deploy repo's own deployment answers
/// for a `target` its declaration lists without a subgraph name.
struct SubgraphSetQuery {
    string subgraph;
    string collection;
    string filter;
    string[] fields;
    bool onDataSource;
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

struct Resource {
    IResourceKind kind;
    string label;
    bytes data;
}

/// The Safe and the timelock whose policy a resource declares, zero for none.
struct Declared {
    address safe;
    address timelock;
}

/// Implemented by script-side kind contracts that are never deployed on chain.
interface IResourceKind {
    error ObservationReverted(address target, bytes data, bytes returnData);

    function name() external pure returns (string memory);

    /// A plan runs only as a declared root Safe and sits only behind a declared timelock.
    function declares(bytes memory data) external pure returns (Declared memory);

    function check(bytes memory data) external view returns (string memory);

    function observe(bytes memory data) external view returns (Observation[] memory);

    /// `siblings` are the data of every other declared resource of this kind.
    /// `results` are the outcomes of `observe(data)`'s observations, in order.
    /// `rootSafe` is the chain's root Safe the bundle runs as.
    /// `batchSalt` is the salt of every batch the bundle schedules.
    function plan(
        address rootSafe,
        bytes32 batchSalt,
        string memory label,
        bytes memory data,
        bytes[] memory siblings,
        ObservationResult[] memory results
    ) external view returns (PlannedCall[] memory);

    function describe(string memory label, bytes memory data) external view returns (string memory);

    /// JSON object members without braces, every string value escaped.
    function emitJson(bytes memory data) external pure returns (string memory);
}
