// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateAnsweredByDataSourceTest is Test {
    address internal constant TARGET = address(0x1234);
    address internal constant OTHER_TARGET = address(0x5678);
    string internal constant NAME = "ledger";
    string internal constant OTHER_NAME = "registry";

    function request(string memory subgraph, bool onDataSource) internal pure returns (SubgraphSetQuery memory) {
        return SubgraphSetQuery({
            subgraph: subgraph, collection: "things", filter: "", fields: new string[](0), onDataSource: onDataSource
        });
    }

    function one(address target, string memory subgraph) internal pure returns (DataSource[] memory) {
        DataSource[] memory dataSources = new DataSource[](1);
        dataSources[0] = DataSource({target: target, startBlock: 40, subgraph: subgraph});
        return dataSources;
    }

    function two(address firstTarget, string memory firstName, address secondTarget, string memory secondName)
        internal
        pure
        returns (DataSource[] memory)
    {
        DataSource[] memory dataSources = new DataSource[](2);
        dataSources[0] = DataSource({target: firstTarget, startBlock: 40, subgraph: firstName});
        dataSources[1] = DataSource({target: secondTarget, startBlock: 41, subgraph: secondName});
        return dataSources;
    }

    function testUnnamedRequestFollowingDataSourcesIsAnsweredByAnUnnamedDataSourceOfItsTarget() external pure {
        assertTrue(LibDeclaredState.answeredByDataSource(one(TARGET, ""), TARGET, request("", true)));
    }

    function testUnnamedRequestFollowingDataSourcesIsNotAnsweredWhenItsTargetIsDeclaredOnlyUnderAName() external pure {
        assertFalse(LibDeclaredState.answeredByDataSource(one(TARGET, NAME), TARGET, request("", true)));
    }

    function testUnnamedRequestFollowingDataSourcesIsNotAnsweredByAnUnnamedDataSourceOfAnotherTarget() external pure {
        assertFalse(LibDeclaredState.answeredByDataSource(one(OTHER_TARGET, ""), TARGET, request("", true)));
    }

    function testUnnamedRequestFollowingDataSourcesIsNotAnsweredWithoutDataSources() external pure {
        assertFalse(LibDeclaredState.answeredByDataSource(new DataSource[](0), TARGET, request("", true)));
    }

    function testUnnamedRequestNotFollowingDataSourcesIsNeverAnswered(bool named) external pure {
        assertFalse(LibDeclaredState.answeredByDataSource(one(TARGET, named ? NAME : ""), TARGET, request("", false)));
        assertFalse(LibDeclaredState.answeredByDataSource(two(TARGET, "", TARGET, NAME), TARGET, request("", false)));
    }

    function testNamedRequestIsAnsweredByTheDataSourceOfItsTargetAndNameWhateverOnDataSourceSays(bool onDataSource)
        external
        pure
    {
        assertTrue(LibDeclaredState.answeredByDataSource(one(TARGET, NAME), TARGET, request(NAME, onDataSource)));
    }

    function testNamedRequestIsNotAnsweredByADataSourceOfAnotherName(bool onDataSource) external pure {
        assertFalse(
            LibDeclaredState.answeredByDataSource(one(TARGET, OTHER_NAME), TARGET, request(NAME, onDataSource))
        );
    }

    function testNamedRequestIsNotAnsweredByAnUnnamedDataSourceOfItsTarget(bool onDataSource) external pure {
        assertFalse(LibDeclaredState.answeredByDataSource(one(TARGET, ""), TARGET, request(NAME, onDataSource)));
    }

    function testNamedRequestIsNotAnsweredByADataSourceOfItsNameOnAnotherTarget(bool onDataSource) external pure {
        assertFalse(
            LibDeclaredState.answeredByDataSource(one(OTHER_TARGET, NAME), TARGET, request(NAME, onDataSource))
        );
    }

    function testNamedRequestIsNotAnsweredWhenItsTargetAndItsNameAreDeclaredOnDifferentDataSources(bool onDataSource)
        external
        pure
    {
        assertFalse(
            LibDeclaredState.answeredByDataSource(
                two(TARGET, OTHER_NAME, OTHER_TARGET, NAME), TARGET, request(NAME, onDataSource)
            )
        );
    }

    function testEachRequestOnATargetDeclaredUnderTwoSubgraphsIsAnsweredByItsOwn(bool unnamedFirst) external pure {
        DataSource[] memory dataSources =
            unnamedFirst ? two(TARGET, "", TARGET, NAME) : two(TARGET, NAME, TARGET, "");
        assertTrue(LibDeclaredState.answeredByDataSource(dataSources, TARGET, request("", true)));
        assertTrue(LibDeclaredState.answeredByDataSource(dataSources, TARGET, request(NAME, false)));
        assertFalse(LibDeclaredState.answeredByDataSource(dataSources, TARGET, request(OTHER_NAME, true)));
    }

    function testDataSourceIndexIsThatOfTheTargetAndNameOrTheLengthWhenNoneIsDeclared(bool unnamedFirst)
        external
        pure
    {
        DataSource[] memory dataSources =
            unnamedFirst ? two(TARGET, "", TARGET, NAME) : two(TARGET, NAME, TARGET, "");
        assertEq(LibDeclaredState.dataSourceIndex(dataSources, TARGET, ""), unnamedFirst ? 0 : 1);
        assertEq(LibDeclaredState.dataSourceIndex(dataSources, TARGET, NAME), unnamedFirst ? 1 : 0);
        assertEq(LibDeclaredState.dataSourceIndex(dataSources, TARGET, OTHER_NAME), 2);
        assertEq(LibDeclaredState.dataSourceIndex(dataSources, OTHER_TARGET, NAME), 2);
    }
}
