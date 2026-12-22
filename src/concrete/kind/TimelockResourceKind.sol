// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {ITimelockOperations} from "../../interface/ITimelockOperations.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../interface/IResourceKind.sol";
import {LibEdge} from "../../lib/LibEdge.sol";
import {ITimelockControllerState, LibTimelockController} from "../../lib/LibTimelockController.sol";

/// `executors` must contain `address(0)`: execution is open to anyone.
struct TimelockDeclaration {
    address timelock;
    bytes32 codehash;
    uint256 minDelay;
    address[] proposers;
    address[] executors;
    address[] cancellers;
}

contract TimelockResourceKind is IResourceKind {
    bytes32 internal constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 internal constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 internal constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");

    function resource(string memory label, TimelockDeclaration memory declaration)
        external
        view
        returns (Resource memory)
    {
        return Resource({kind: this, label: label, data: abi.encode(declaration)});
    }

    function name() external pure returns (string memory) {
        return "timelock";
    }

    function declaredTimelock(bytes memory data) external pure returns (address) {
        return decode(data).timelock;
    }

    function declaredSafe(bytes memory) external pure returns (address) {
        return address(0);
    }

    function decode(bytes memory data) internal pure returns (TimelockDeclaration memory) {
        return abi.decode(data, (TimelockDeclaration));
    }

    function members(TimelockDeclaration memory declaration)
        internal
        pure
        returns (bytes32[] memory, address[] memory)
    {
        uint256 length = declaration.proposers.length + declaration.executors.length + declaration.cancellers.length;
        bytes32[] memory roles = new bytes32[](length);
        address[] memory accounts = new address[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < declaration.proposers.length; i++) {
            roles[cursor] = PROPOSER_ROLE;
            accounts[cursor++] = declaration.proposers[i];
        }
        for (uint256 i = 0; i < declaration.executors.length; i++) {
            roles[cursor] = EXECUTOR_ROLE;
            accounts[cursor++] = declaration.executors[i];
        }
        for (uint256 i = 0; i < declaration.cancellers.length; i++) {
            roles[cursor] = CANCELLER_ROLE;
            accounts[cursor++] = declaration.cancellers[i];
        }
        return (roles, accounts);
    }

    function observe(bytes memory data) external pure returns (Observation[] memory) {
        TimelockDeclaration memory declaration = decode(data);
        (bytes32[] memory roles, address[] memory accounts) = members(declaration);
        Observation[] memory observations = new Observation[](roles.length + 1);
        observations[0] = Observation({
            form: ObservationForm.StaticCall,
            target: declaration.timelock,
            data: abi.encodeCall(ITimelockOperations.getMinDelay, ())
        });
        for (uint256 i = 0; i < roles.length; i++) {
            observations[i + 1] = Observation({
                form: ObservationForm.StaticCall,
                target: declaration.timelock,
                data: abi.encodeCall(IAccessControl.hasRole, (roles[i], accounts[i]))
            });
        }
        return observations;
    }

    function check(bytes memory data) external view returns (string memory) {
        TimelockDeclaration memory declaration = decode(data);
        if (declaration.timelock == address(0)) {
            return "zero timelock";
        }
        if (declaration.codehash == bytes32(0)) {
            return "zero codehash";
        }
        bool open = false;
        for (uint256 i = 0; i < declaration.executors.length; i++) {
            if (declaration.executors[i] == address(0)) open = true;
        }
        if (!open) {
            return "executor not open";
        }
        (bytes32[] memory roles, address[] memory accounts) = members(declaration);
        for (uint256 i = 0; i < roles.length; i++) {
            if (accounts[i] == address(0) && roles[i] != EXECUTOR_ROLE) {
                return "zero address outside executors";
            }
            for (uint256 j = 0; j < i; j++) {
                if (roles[i] == roles[j] && accounts[i] == accounts[j]) {
                    return "duplicate member";
                }
            }
        }
        checkLive(declaration);
        return "";
    }

    function checkLive(TimelockDeclaration memory declaration) internal view {
        address timelock = declaration.timelock;
        if (timelock.code.length == 0) revert LibTimelockController.TimelockNotDeployed(timelock);
        bytes32 actualCodehash = timelock.codehash;
        if (actualCodehash != declaration.codehash) {
            revert LibTimelockController.TimelockCodehashMismatch(timelock, declaration.codehash, actualCodehash);
        }
        ITimelockControllerState controller = ITimelockControllerState(timelock);
        IAccessControl acl = IAccessControl(timelock);
        bytes32 adminRole = controller.DEFAULT_ADMIN_ROLE();
        LibTimelockController.assertHasRole(acl, adminRole, timelock);
        LibTimelockController.assertNotHeld(acl, adminRole, address(0));
        LibTimelockController.assertNotHeld(acl, controller.PROPOSER_ROLE(), address(0));
        LibTimelockController.assertNotHeld(acl, controller.CANCELLER_ROLE(), address(0));
        for (uint256 i = 0; i < declaration.proposers.length; i++) {
            // slither-disable-next-line calls-loop
            LibTimelockController.assertNotHeld(acl, adminRole, declaration.proposers[i]);
        }
    }

    /// Every change is a self-call, so every planned call is gated by the timelock itself.
    function plan(address, string memory label, bytes memory data, ObservationResult[] memory results)
        external
        pure
        returns (PlannedCall[] memory)
    {
        TimelockDeclaration memory declaration = decode(data);
        (bytes32[] memory roles, address[] memory accounts) = members(declaration);
        for (uint256 i = 0; i < results.length; i++) {
            if (!results[i].success) {
                revert ObservationReverted(results[i].target, results[i].data, results[i].returnData);
            }
        }
        bool delayDiffers = abi.decode(results[0].returnData, (uint256)) != declaration.minDelay;
        uint256 missing = delayDiffers ? 1 : 0;
        bool[] memory held = new bool[](roles.length);
        for (uint256 i = 0; i < roles.length; i++) {
            held[i] = abi.decode(results[i + 1].returnData, (bool));
            if (!held[i]) missing++;
        }
        PlannedCall[] memory calls = new PlannedCall[](missing);
        uint256 cursor = 0;
        for (uint256 i = 0; i < roles.length; i++) {
            if (held[i]) continue;
            calls[cursor++] = PlannedCall({
                timelock: declaration.timelock,
                target: declaration.timelock,
                data: abi.encodeCall(IAccessControl.grantRole, (roles[i], accounts[i])),
                description: string.concat(
                    "grant ", roleName(roles[i]), " on ", label, " to ", Strings.toHexString(accounts[i])
                ),
                uses: new bytes32[](0),
                creates: LibEdge.one(LibEdge.controls(accounts[i], declaration.timelock, roles[i])),
                destroys: new bytes32[](0)
            });
        }
        if (delayDiffers) {
            calls[cursor] = PlannedCall({
                timelock: declaration.timelock,
                target: declaration.timelock,
                data: abi.encodeCall(ITimelockOperations.updateDelay, (declaration.minDelay)),
                description: string.concat("set minDelay on ", label, " to ", Strings.toString(declaration.minDelay)),
                uses: new bytes32[](0),
                creates: new bytes32[](0),
                destroys: new bytes32[](0)
            });
        }
        return calls;
    }

    function roleName(bytes32 role) internal pure returns (string memory) {
        if (role == PROPOSER_ROLE) return "PROPOSER_ROLE";
        if (role == EXECUTOR_ROLE) return "EXECUTOR_ROLE";
        return "CANCELLER_ROLE";
    }

    function describe(string memory label, bytes memory data) external pure returns (string memory) {
        TimelockDeclaration memory declaration = decode(data);
        return string.concat(
            label,
            " minDelay ",
            Strings.toString(declaration.minDelay),
            ", proposers ",
            list(declaration.proposers, false),
            ", executors ",
            list(declaration.executors, false),
            ", cancellers ",
            list(declaration.cancellers, false)
        );
    }

    function list(address[] memory accounts, bool quoted) internal pure returns (string memory) {
        string memory out = "[";
        for (uint256 i = 0; i < accounts.length; i++) {
            out = string.concat(
                out, i == 0 ? "" : ",", quoted ? "\"" : "", Strings.toChecksumHexString(accounts[i]), quoted ? "\"" : ""
            );
        }
        return string.concat(out, "]");
    }

    function emitJson(bytes memory data) external pure returns (string memory) {
        TimelockDeclaration memory declaration = decode(data);
        return string.concat(
            "\"timelock\":\"",
            Strings.toChecksumHexString(declaration.timelock),
            "\",\"codehash\":\"",
            Strings.toHexString(uint256(declaration.codehash), 32),
            "\",\"minDelay\":",
            Strings.toString(declaration.minDelay),
            ",\"proposers\":",
            list(declaration.proposers, true),
            ",\"executors\":",
            list(declaration.executors, true),
            ",\"cancellers\":",
            list(declaration.cancellers, true)
        );
    }
}
