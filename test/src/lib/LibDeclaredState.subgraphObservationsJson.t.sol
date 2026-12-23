// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IResourceKind, Observation, ObservationForm, Resource} from "../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {ConfigBinding} from "../../../src/lib/LibConfigRegistryRegister.sol";
import {LibConfigRegistryDeploy} from "../../../src/generated/LibConfigRegistryDeploy.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../src/concrete/kind/RegistryBindingResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../../src/concrete/kind/RoleSetResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {MockObservationEchoResourceKind} from "../../concrete/MockObservationEchoResourceKind.sol";

contract LibDeclaredStateSubgraphObservationsJsonTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant OWNED = address(0x0A);
    address internal constant OWNER = address(0xD0);
    address internal constant ROLE_TARGET = address(0x1111);
    bytes32 internal constant ROLE = keccak256("MINTER");
    address internal constant AUTHORITY = address(0xA11CE);
    address internal constant TIMELOCK = address(0x3333);
    string internal constant EMITTED = "test/fixture-subgraph/subgraph-sets.txt";

    OwnerResourceKind internal ownerKind;
    RoleSetResourceKind internal roleSetKind;
    RegistryBindingResourceKind internal bindingKind;
    TimelockResourceKind internal timelockKind;
    MockObservationEchoResourceKind internal echoKind;

    function setUp() public {
        ownerKind = new OwnerResourceKind();
        roleSetKind = new RoleSetResourceKind();
        bindingKind = new RegistryBindingResourceKind();
        timelockKind = new TimelockResourceKind();
        echoKind = new MockObservationEchoResourceKind();
    }

    function state(Resource[] memory resources) internal view returns (DeclaredState memory) {
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
        });
    }

    function ownerResource() internal view returns (Resource memory) {
        return ownerKind.resource("vault", OwnerDeclaration({target: OWNED, owner: OWNER}));
    }

    function roleSetResource() internal view returns (Resource memory) {
        address[] memory members = new address[](2);
        members[0] = address(0xA1);
        members[1] = address(0xB2);
        return roleSetKind.resource(
            "token", RoleSetDeclaration({target: ROLE_TARGET, roleName: "MINTER", role: ROLE, members: members})
        );
    }

    function bindingResource() internal view returns (Resource memory) {
        return bindingKind.resource(
            RegistryBindingDeclaration({
                authority: AUTHORITY,
                binding: ConfigBinding({
                    name: "rain.declared-owner", valueType: "address", value: abi.encode(OWNER), meta: ""
                })
            })
        );
    }

    function timelockResource() internal view returns (Resource memory) {
        address[] memory proposers = new address[](1);
        proposers[0] = ROOT_SAFE;
        address[] memory executors = new address[](1);
        executors[0] = address(0);
        return timelockKind.resource(
            "governance",
            TimelockDeclaration({
                timelock: TIMELOCK,
                codehash: keccak256("timelock code"),
                minDelay: 1 days,
                proposers: proposers,
                executors: executors,
                cancellers: proposers
            })
        );
    }

    /// One resource of every kind that reads a subgraph set, after one that reads none.
    function everySetReadingKind() internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](4);
        resources[0] = ownerResource();
        resources[1] = roleSetResource();
        resources[2] = bindingResource();
        resources[3] = timelockResource();
        return state(resources);
    }

    function echoState(Observation[] memory observations) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = echoKind.resource("echo", observations);
        return state(resources);
    }

    function set(address target, bytes32 key) internal pure returns (Observation memory) {
        return Observation({form: ObservationForm.SubgraphSet, target: target, data: abi.encode(key)});
    }

    function entry(address target, bytes32 key, string memory kind) internal pure returns (string memory) {
        return string.concat(
            "{\"target\":\"", vm.toString(target), "\",\"key\":\"", vm.toString(key), "\",\"kind\":\"", kind, "\"}"
        );
    }

    function assertEntry(string memory json, uint256 index, address target, bytes32 key, string memory kind)
        internal
        pure
    {
        string memory path = string.concat("[", vm.toString(index), "]");
        assertEq(vm.parseJsonKeys(json, path).length, 3);
        assertEq(vm.parseJsonAddress(json, string.concat(path, ".target")), target);
        assertEq(vm.parseJsonBytes32(json, string.concat(path, ".key")), key);
        assertEq(vm.parseJsonString(json, string.concat(path, ".kind")), kind);
    }

    function testSubgraphObservationsJsonNoResourcesIsAnEmptyList() external view {
        assertEq(LibDeclaredState.subgraphObservationsJson(state(new Resource[](0))), "[]");
    }

    function testSubgraphObservationsJsonResourcesReadingNoSetAreAnEmptyList() external view {
        Resource[] memory resources = new Resource[](2);
        resources[0] = ownerResource();
        resources[1] = ownerResource();
        assertEq(LibDeclaredState.subgraphObservationsJson(state(resources)), "[]");
    }

    function testSubgraphObservationsJsonListsEachKindsSetUnderItsNameInDeclaredOrder() external view {
        string memory json = LibDeclaredState.subgraphObservationsJson(everySetReadingKind());
        assertEntry(json, 0, ROLE_TARGET, ROLE, "role-set");
        assertEntry(
            json,
            1,
            LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            bytes32(uint256(uint160(AUTHORITY))),
            "registry-binding"
        );
        assertEntry(json, 2, TIMELOCK, keccak256("pending"), "timelock");
        assertFalse(vm.keyExistsJson(json, "[3]"));
    }

    /// `tools/subgraph-snapshot/tests/observations.rs` parses the same file.
    function testSubgraphObservationsJsonOfEverySetReadingKindIsTheFileTheSnapshotToolParses() external view {
        assertEq(LibDeclaredState.subgraphObservationsJson(everySetReadingKind()), vm.readFile(EMITTED));
    }

    function testSubgraphObservationsJsonListsOnlyTheSubgraphSetObservations() external view {
        address first = address(0xF1);
        address second = address(0xF2);
        bytes32 firstKey = bytes32(uint256(1));
        bytes32 secondKey = bytes32(uint256(2));
        Observation[] memory observations = new Observation[](4);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: first, data: hex"01"});
        observations[1] = set(first, firstKey);
        observations[2] = Observation({form: ObservationForm.StorageRead, target: second, data: hex"02"});
        observations[3] = set(second, secondKey);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(echoState(observations)),
            string.concat(
                "[",
                entry(first, firstKey, "mock-observation-echo"),
                ",",
                entry(second, secondKey, "mock-observation-echo"),
                "]"
            )
        );
    }

    function testSubgraphObservationsJsonEntryIsExact(address target, bytes32 key) external view {
        Observation[] memory observations = new Observation[](1);
        observations[0] = set(target, key);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(echoState(observations)),
            string.concat("[", entry(target, key, "mock-observation-echo"), "]")
        );
    }

    function testSubgraphObservationsJsonKindNameWithQuoteRoundTrips() external {
        vm.mockCall(address(echoKind), abi.encodeCall(IResourceKind.name, ()), abi.encode("set \"kind\""));
        Observation[] memory observations = new Observation[](1);
        observations[0] = set(ROLE_TARGET, ROLE);
        string memory json = LibDeclaredState.subgraphObservationsJson(echoState(observations));
        assertEntry(json, 0, ROLE_TARGET, ROLE, "set \"kind\"");
    }
}
