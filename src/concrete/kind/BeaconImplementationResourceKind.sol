// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";
import {LibRootSafeReach} from "../../lib/LibRootSafeReach.sol";

struct BeaconImplementationDeclaration {
    address beacon;
    bytes32 beaconCodehash;
    address implementation;
}

contract BeaconImplementationResourceKind is IResourceKind {
    error BeaconNotDeployed(address beacon);
    error BeaconCodehashMismatch(address beacon, bytes32 expected, bytes32 actual);
    error ImplementationNotDeployed(address beacon, address implementation);

    function resource(string memory label, BeaconImplementationDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "beacon-implementation";
    }

    function declaredTimelock(bytes memory) external pure returns (address) {
        return address(0);
    }

    function declaredSafe(bytes memory) external pure returns (address) {
        return address(0);
    }

    function decode(bytes memory data) internal pure returns (BeaconImplementationDeclaration memory) {
        return abi.decode(data, (BeaconImplementationDeclaration));
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        address beacon = decode(data).beacon;
        Observation[] memory observations = new Observation[](2);
        observations[0] = Observation({
            form: ObservationForm.StaticCall, target: beacon, data: abi.encodeCall(UpgradeableBeacon.implementation, ())
        });
        observations[1] =
            Observation({form: ObservationForm.StaticCall, target: beacon, data: abi.encodeCall(Ownable.owner, ())});
        return observations;
    }

    function check(bytes memory data) external view returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (declaration.beacon == address(0)) {
            return "zero beacon";
        }
        if (declaration.beaconCodehash == bytes32(0)) {
            return "zero beacon codehash";
        }
        if (declaration.implementation == address(0)) {
            return "zero implementation";
        }
        if (declaration.beacon.code.length == 0) {
            revert BeaconNotDeployed(declaration.beacon);
        }
        bytes32 actualCodehash = declaration.beacon.codehash;
        if (actualCodehash != declaration.beaconCodehash) {
            revert BeaconCodehashMismatch(declaration.beacon, declaration.beaconCodehash, actualCodehash);
        }
        if (declaration.implementation.code.length == 0) {
            revert ImplementationNotDeployed(declaration.beacon, declaration.implementation);
        }
        return "";
    }

    function plan(address rootSafe, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        view
        returns (PlannedCall[] memory)
    {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (!results[0].success) {
            revert ObservationReverted(results[0].target, results[0].data, results[0].returnData);
        }
        if (abi.decode(results[0].returnData, (address)) == declaration.implementation) {
            return new PlannedCall[](0);
        }
        if (!results[1].success) {
            revert ObservationReverted(results[1].target, results[1].data, results[1].returnData);
        }
        address holder = abi.decode(results[1].returnData, (address));
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            timelock: LibRootSafeReach.timelock(rootSafe, declaration.beacon, holder),
            target: declaration.beacon,
            data: abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaration.implementation)),
            description: describeUpgrade(label, declaration),
            uses: LibEdge.one(LibEdge.controls(holder, declaration.beacon, LibEdge.OWNER)),
            creates: LibEdge.one(LibEdge.beaconImplementation(declaration.beacon, declaration.implementation)),
            destroys: LibEdge.one(
                LibEdge.beaconImplementation(declaration.beacon, abi.decode(results[0].returnData, (address)))
            )
        });
        return calls;
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        return describeUpgrade(label, decode(data));
    }

    function describeUpgrade(string memory label, BeaconImplementationDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("upgrade beacon ", label, " to ", Strings.toHexString(declaration.implementation));
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        return string.concat(
            "\"beacon\":\"",
            Strings.toChecksumHexString(declaration.beacon),
            "\",\"beaconCodehash\":\"",
            Strings.toHexString(uint256(declaration.beaconCodehash), 32),
            "\",\"implementation\":\"",
            Strings.toChecksumHexString(declaration.implementation),
            "\""
        );
    }
}
