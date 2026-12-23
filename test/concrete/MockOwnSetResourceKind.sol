// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource,
    SubgraphSetQuery
} from "../../src/interface/IResourceKind.sol";

/// @title MockOwnSetResourceKind
/// @notice Reads a set from a subgraph of its own, not rain.deploy's, and plans one call carrying
/// `abi.encode(success, returnData)` of that read.
contract MockOwnSetResourceKind is IResourceKind {
    string public constant SUBGRAPH = "ledger";

    function resource(string memory label, address ledger) external view returns (Resource memory) {
        return Resource({kind: this, label: label, data: abi.encode(ledger)});
    }

    function name() external pure returns (string memory) {
        return "mock-own-set";
    }


    function declares(bytes memory) external pure returns (Declared memory) {
        return Declared({safe: address(0), timelock: address(0)});
    }
    function check(bytes memory) external pure returns (string memory) {
        return "";
    }

    function query(address ledger) public pure returns (SubgraphSetQuery memory) {
        string[] memory fields = new string[](2);
        fields[0] = "entryId";
        fields[1] = "amount";
        return SubgraphSetQuery({
            subgraph: SUBGRAPH,
            collection: "ledgerEntries",
            filter: string.concat("ledger: \"", Strings.toHexString(ledger), "\""),
            fields: fields,
            onDataSource: true
        });
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        address ledger = abi.decode(data, (address));
        Observation[] memory observations = new Observation[](1);
        observations[0] =
            Observation({form: ObservationForm.SubgraphSet, target: ledger, data: abi.encode(query(ledger))});
        return observations;
    }

    function plan(
        address,
        bytes32,
        string memory label,
        bytes memory,
        bytes[] memory,
        ObservationResult[] memory results
    ) external pure returns (PlannedCall[] memory) {
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: address(0),
            target: results[0].target,
            data: abi.encode(results[0].success, results[0].returnData),
            description: label,
            uses: new bytes32[](0),
            creates: new bytes32[](0),
            destroys: new bytes32[](0)
        });
        return calls;
    }

    function describe(string memory label, bytes memory) external pure returns (string memory) {
        return label;
    }

    function emitJson(bytes memory) external pure returns (string memory) {
        return "";
    }
}
