// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {CallOrdering, PlannedCall, Resource, ResourceKind} from "./LibDeclaredState.sol";

struct BeaconImplementationDeclaration {
    address beacon;
    address implementation;
}

library LibBeaconImplementationResource {
    function resource(string memory label, BeaconImplementationDeclaration memory declaration)
        internal
        pure
        returns (Resource memory)
    {
        return Resource({kind: ResourceKind.BeaconImplementation, label: label, data: abi.encode(declaration)});
    }

    function decode(bytes memory data) internal pure returns (BeaconImplementationDeclaration memory) {
        return abi.decode(data, (BeaconImplementationDeclaration));
    }

    function observe(BeaconImplementationDeclaration memory declaration) internal view returns (address) {
        return UpgradeableBeacon(declaration.beacon).implementation();
    }

    function check(bytes memory data) internal pure returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (declaration.beacon == address(0)) {
            return "zero beacon";
        }
        if (declaration.implementation == address(0)) {
            return "zero implementation";
        }
        return "";
    }

    function plan(string memory label, bytes memory data) internal view returns (PlannedCall[] memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        if (observe(declaration) == declaration.implementation) {
            return new PlannedCall[](0);
        }
        PlannedCall[] memory calls = new PlannedCall[](1);
        calls[0] = PlannedCall({
            ordering: CallOrdering.Bind,
            timelocked: false,
            target: declaration.beacon,
            data: abi.encodeCall(UpgradeableBeacon.upgradeTo, (declaration.implementation)),
            description: describe(label, declaration)
        });
        return calls;
    }

    function describe(string memory label, BeaconImplementationDeclaration memory declaration)
        internal
        pure
        returns (string memory)
    {
        return string.concat("upgrade beacon ", label, " to ", Strings.toHexString(declaration.implementation));
    }

    function emitJson(Vm vm, bytes memory data) internal pure returns (string memory) {
        BeaconImplementationDeclaration memory declaration = decode(data);
        return string.concat(
            "\"beacon\":\"",
            vm.toString(declaration.beacon),
            "\",\"implementation\":\"",
            vm.toString(declaration.implementation),
            "\""
        );
    }
}
