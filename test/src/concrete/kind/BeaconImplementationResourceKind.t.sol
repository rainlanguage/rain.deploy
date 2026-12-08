// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../../src/interface/IResourceKind.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {MockImplementation} from "../../../concrete/MockImplementation.sol";

contract BeaconImplementationResourceKindTest is Test {
    address internal constant BEACON_OWNER = address(0xB0);

    BeaconImplementationResourceKind internal kind;
    UpgradeableBeacon internal beacon;
    address internal current;
    address internal declared;

    function setUp() public {
        kind = new BeaconImplementationResourceKind();
        current = address(new MockImplementation());
        declared = address(new MockImplementation());
        beacon = new UpgradeableBeacon(current, BEACON_OWNER);
    }

    function data(address beaconAddress, address implementation) internal pure returns (bytes memory) {
        return abi.encode(BeaconImplementationDeclaration({beacon: beaconAddress, implementation: implementation}));
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource(
            "vault-beacon", BeaconImplementationDeclaration({beacon: address(beacon), implementation: declared})
        );
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "vault-beacon");
        assertEq(resource.data, data(address(beacon), declared));
    }

    function testNameIsBeaconImplementation() external view {
        assertEq(kind.name(), "beacon-implementation");
    }

    function testObserveReadsCurrentImplementation() external view {
        assertEq(kind.observe(data(address(beacon), declared)), abi.encode(current));
    }

    function testPlanMatchedImplementationPlansNoCalls() external view {
        assertEq(kind.plan("vault-beacon", data(address(beacon), current)).length, 0);
    }

    function testPlanDriftedImplementationPlansOneUpgrade() external view {
        PlannedCall[] memory calls = kind.plan("vault-beacon", data(address(beacon), declared));
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Upgrade));
        assertFalse(calls[0].timelocked);
        assertEq(calls[0].target, address(beacon));
        assertEq(calls[0].data, abi.encodeCall(UpgradeableBeacon.upgradeTo, (declared)));
        assertEq(
            calls[0].description,
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
    }

    function testPlannedUpgradeConvergesToNoCalls() external {
        PlannedCall[] memory calls = kind.plan("vault-beacon", data(address(beacon), declared));
        vm.prank(BEACON_OWNER);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(beacon.implementation(), declared);
        assertEq(kind.plan("vault-beacon", data(address(beacon), declared)).length, 0);
    }

    function testDescribeIsUpgradeDescription() external view {
        assertEq(
            kind.describe("vault-beacon", data(address(beacon), declared)),
            string.concat("upgrade beacon vault-beacon to ", vm.toLowercase(vm.toString(declared)))
        );
    }

    function testCheckRefusesZeroBeacon() external view {
        assertEq(kind.check(data(address(0), declared)), "zero beacon");
    }

    function testCheckRefusesZeroImplementation() external view {
        assertEq(kind.check(data(address(beacon), address(0))), "zero implementation");
    }

    function testCheckRefusesZeroBeaconBeforeZeroImplementation() external view {
        assertEq(kind.check(data(address(0), address(0))), "zero beacon");
    }

    function testCheckAcceptsNonZeroBeaconAndImplementation() external view {
        assertEq(kind.check(data(address(beacon), declared)), "");
    }
}
