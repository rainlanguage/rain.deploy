// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IResourceKind, Resource} from "../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";

contract LibDeclaredStateSiblingsTest is Test {
    IResourceKind internal constant KIND = IResourceKind(address(0x1001));
    IResourceKind internal constant OTHER_KIND = IResourceKind(address(0x1002));

    function resource(IResourceKind kind, bytes memory data) internal pure returns (Resource memory) {
        return Resource({kind: kind, label: "", data: data});
    }

    function mixed() internal pure returns (Resource[] memory) {
        Resource[] memory resources = new Resource[](5);
        resources[0] = resource(KIND, hex"a0");
        resources[1] = resource(OTHER_KIND, hex"b1");
        resources[2] = resource(KIND, hex"a2");
        resources[3] = resource(KIND, hex"a3");
        resources[4] = resource(OTHER_KIND, hex"b4");
        return resources;
    }

    function testSiblingsAreEveryOtherResourceOfTheSameKindInDeclarationOrder() external pure {
        bytes[] memory found = LibDeclaredState.siblings(mixed(), 2);
        assertEq(found.length, 2);
        assertEq(found[0], hex"a0");
        assertEq(found[1], hex"a3");
    }

    function testSiblingsOfTheFirstResourceExcludeOnlyItself() external pure {
        bytes[] memory found = LibDeclaredState.siblings(mixed(), 0);
        assertEq(found.length, 2);
        assertEq(found[0], hex"a2");
        assertEq(found[1], hex"a3");
    }

    function testSiblingsOfTheOtherKindAreOnlyThatKind() external pure {
        bytes[] memory found = LibDeclaredState.siblings(mixed(), 4);
        assertEq(found.length, 1);
        assertEq(found[0], hex"b1");
    }

    function testSiblingsOfALoneResourceAreEmpty() external pure {
        Resource[] memory resources = new Resource[](1);
        resources[0] = resource(KIND, hex"a0");
        assertEq(LibDeclaredState.siblings(resources, 0).length, 0);
    }

    function testSiblingsKeepIdenticalDataOfAnotherResource() external pure {
        Resource[] memory resources = new Resource[](2);
        resources[0] = resource(KIND, hex"a0");
        resources[1] = resource(KIND, hex"a0");
        bytes[] memory found = LibDeclaredState.siblings(resources, 1);
        assertEq(found.length, 1);
        assertEq(found[0], hex"a0");
    }
}
