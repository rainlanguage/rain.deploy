// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationForm, Resource, SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";

contract LibDeclaredStateSubgraphFilesCarrySubgraphNamesTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant OWN = address(0x1111);
    address internal constant LEDGER = address(0x4444);
    string internal constant NAME = "ledger";
    string internal constant QUOTED = "a \"quoted\" \\ name";

    MockObservationEchoResourceKind internal echoKind;

    function setUp() public {
        echoKind = new MockObservationEchoResourceKind();
    }

    function request(address target, string memory subgraph, bool onDataSource)
        internal
        pure
        returns (Observation memory)
    {
        return Observation({
            form: ObservationForm.SubgraphSet,
            target: target,
            data: abi.encode(
                SubgraphSetQuery({
                    subgraph: subgraph,
                    collection: "things",
                    filter: "",
                    fields: new string[](0),
                    onDataSource: onDataSource
                })
            )
        });
    }

    /// `OWN` unnamed, `LEDGER` under `NAME`, and `OWN` again under `QUOTED`.
    function dataSources() internal pure returns (DataSource[] memory) {
        DataSource[] memory declared = new DataSource[](3);
        declared[0] = DataSource({target: OWN, startBlock: 5, subgraph: ""});
        declared[1] = DataSource({target: LEDGER, startBlock: 9, subgraph: NAME});
        declared[2] = DataSource({target: OWN, startBlock: 12, subgraph: QUOTED});
        return declared;
    }

    function state(Observation[] memory observations) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = echoKind.resource("echo", observations);
        return
            DeclaredState({
                chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: dataSources()
            });
    }

    function assertCarries(string memory json, uint256 index, string memory subgraph, bool declared) internal pure {
        string memory path = string.concat("[", vm.toString(index), "]");
        assertEq(vm.parseJsonString(json, string.concat(path, ".subgraph")), subgraph);
        assertEq(vm.parseJsonBool(json, string.concat(path, ".declared")), declared);
    }

    function testSubgraphObservationsJsonCarriesEachRequestsSubgraphAndWhetherADataSourceAnswersIt() external view {
        Observation[] memory observations = new Observation[](7);
        observations[0] = request(OWN, "", true);
        observations[1] = request(OWN, "", false);
        observations[2] = request(LEDGER, "", true);
        observations[3] = request(LEDGER, NAME, false);
        observations[4] = request(LEDGER, NAME, true);
        observations[5] = request(OWN, NAME, true);
        observations[6] = request(LEDGER, "registry", true);
        string memory json = LibDeclaredState.subgraphObservationsJson(state(observations));
        assertCarries(json, 0, "", true);
        assertCarries(json, 1, "", false);
        assertCarries(json, 2, "", false);
        assertCarries(json, 3, NAME, true);
        assertCarries(json, 4, NAME, true);
        assertCarries(json, 5, NAME, false);
        assertCarries(json, 6, "registry", false);
        assertFalse(vm.keyExistsJson(json, "[7]"));
    }

    function testSubgraphObservationsJsonOfANamedRequestAnsweredByItsDataSourceIsExact() external view {
        Observation[] memory observations = new Observation[](1);
        observations[0] = request(LEDGER, NAME, false);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(state(observations)),
            string.concat(
                "[{\"target\":\"0x0000000000000000000000000000000000004444\",\"key\":\"",
                vm.toString(keccak256(observations[0].data)),
                "\",\"subgraph\":\"ledger\",\"declared\":true,\"collection\":\"things\",\"filter\":\"\",\"fields\":[]}]"
            )
        );
    }

    function testSubgraphObservationsJsonSubgraphNameWithAQuoteRoundTripsAndIsAnsweredByItsDataSource() external view {
        Observation[] memory observations = new Observation[](2);
        observations[0] = request(OWN, QUOTED, false);
        observations[1] = request(LEDGER, QUOTED, false);
        string memory json = LibDeclaredState.subgraphObservationsJson(state(observations));
        assertCarries(json, 0, QUOTED, true);
        assertCarries(json, 1, QUOTED, false);
    }

    function testSubgraphDataSourcesJsonCarriesEachDataSourcesSubgraph() external view {
        string memory json = LibDeclaredState.subgraphDataSourcesJson(state(new Observation[](0)));
        assertEq(vm.parseJsonAddress(json, "[0].target"), OWN);
        assertEq(vm.parseJsonString(json, "[0].subgraph"), "");
        assertEq(vm.parseJsonAddress(json, "[1].target"), LEDGER);
        assertEq(vm.parseJsonString(json, "[1].subgraph"), NAME);
        assertEq(vm.parseJsonAddress(json, "[2].target"), OWN);
        assertEq(vm.parseJsonUint(json, "[2].startBlock"), 12);
        assertEq(vm.parseJsonString(json, "[2].subgraph"), QUOTED);
        assertFalse(vm.keyExistsJson(json, "[3]"));
    }

    function testSubgraphDataSourcesJsonOfOneContractUnnamedAndUnderANameIsExact() external view {
        DeclaredState memory declared = state(new Observation[](0));
        declared.dataSources = new DataSource[](2);
        declared.dataSources[0] = DataSource({target: LEDGER, startBlock: 5, subgraph: ""});
        declared.dataSources[1] = DataSource({target: LEDGER, startBlock: 9, subgraph: NAME});
        assertEq(
            LibDeclaredState.subgraphDataSourcesJson(declared),
            string.concat(
                "[{\"target\":\"0x0000000000000000000000000000000000004444\",\"startBlock\":5,\"subgraph\":\"\"},",
                "{\"target\":\"0x0000000000000000000000000000000000004444\",\"startBlock\":9,\"subgraph\":\"ledger\"}]"
            )
        );
    }

    function testSubgraphDataSourcesJsonSubgraphNameParsesBackToTheDeclaredName(string memory subgraph) external view {
        DeclaredState memory declared = state(new Observation[](0));
        declared.dataSources = new DataSource[](1);
        declared.dataSources[0] = DataSource({target: LEDGER, startBlock: 5, subgraph: subgraph});
        string memory json = LibDeclaredState.subgraphDataSourcesJson(declared);
        assertEq(vm.parseJsonString(json, "[0].subgraph"), subgraph);
    }
}
