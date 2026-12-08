// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {CommonBase} from "forge-std-1.17.0/src/Base.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {CallOrdering, IResourceKind, PlannedCall, Resource} from "../../interface/IResourceKind.sol";

struct BeaconImplementationDeclaration {
    address beacon;
    address implementation;
}

contract BeaconImplementationResourceKind is IResourceKind, CommonBase {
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

    function decode(bytes memory data) internal pure returns (BeaconImplementationDeclaration memory) {
        return abi.decode(data, (BeaconImplementationDeclaration));
    }

    function observe(bytes memory data) external view returns (bytes memory) {
        return abi.encode(observeImplementation(decode(data)));
    }

    function observeImplementation(BeaconImplementationDeclaration memory declaration) internal view returns (address) {
        return UpgradeableBeacon(declaration.beacon).implementation();
    }

    function check(bytes memory data) external pure returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (declaration.beacon == address(0)) {
            return "zero beacon";
        }
        if (declaration.implementation == address(0)) {
            return "zero implementation";
        }
        return "";
    }

    function plan(string memory label, bytes memory data) external view returns (PlannedCall[] memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (observeImplementation(declaration) == declaration.implementation) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Upgrade,
            timelocked: false,
            target: declaration.beacon,
            data: abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaration.implementation)),
            description: describeUpgrade(label, declaration)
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

    function emitJson(string memory objectKey, bytes memory data) external returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        string memory json = vm.serializeAddress(objectKey, "beacon", declaration.beacon);
        json = vm.serializeAddress(objectKey, "implementation", declaration.implementation);
        return json;
    }
}
