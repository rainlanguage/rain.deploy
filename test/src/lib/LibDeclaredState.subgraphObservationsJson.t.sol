// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Observation, ObservationForm, Resource, SubgraphSetQuery} from "../../../src/interface/IResourceKind.sol";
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
import {MockOwnSetResourceKind} from "../../concrete/MockOwnSetResourceKind.sol";

contract LibDeclaredStateSubgraphObservationsJsonTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant OWNED = address(0x0A);
    address internal constant OWNER = address(0xD0);
    address internal constant ROLE_TARGET = address(0x1111);
    bytes32 internal constant ROLE = keccak256("MINTER");
    bytes32 internal constant ADMIN_ROLE = keccak256("MINTER_ADMIN");
    address internal constant AUTHORITY = address(0xA11CE);
    address internal constant TIMELOCK = address(0x3333);
    address internal constant LEDGER = address(0x4444);
    string internal constant EMITTED = "test/fixture-subgraph/subgraph-sets.txt";
    /// The subgraph schema's `RoleGrant` entity.
    string internal constant ROLE_GRANTS = "roleGrants";
    string internal constant ROLE_GRANT_ACCOUNT = "account";
    /// A role's holders, then its declared admin role's.
    uint256 internal constant SETS_A_ROLE_SET_STATES = 2;
    uint256 internal constant SETS_ANY_OTHER_SET_READING_KIND_STATES = 1;

    OwnerResourceKind internal ownerKind;
    RoleSetResourceKind internal roleSetKind;
    RegistryBindingResourceKind internal bindingKind;
    TimelockResourceKind internal timelockKind;
    MockObservationEchoResourceKind internal echoKind;
    MockOwnSetResourceKind internal ownSetKind;

    function setUp() public {
        ownerKind = new OwnerResourceKind();
        roleSetKind = new RoleSetResourceKind();
        bindingKind = new RegistryBindingResourceKind();
        timelockKind = new TimelockResourceKind();
        echoKind = new MockObservationEchoResourceKind();
        ownSetKind = new MockOwnSetResourceKind();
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
            "token",
            RoleSetDeclaration({
                target: ROLE_TARGET, roleName: "MINTER", role: ROLE, adminRole: ADMIN_ROLE, members: members
            })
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

    /// One resource of every framework kind that reads a subgraph set and one of a kind the framework does not ship,
    /// after one that reads none.
    function everySetReadingKind() internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](5);
        resources[0] = ownerResource();
        resources[1] = roleSetResource();
        resources[2] = bindingResource();
        resources[3] = timelockResource();
        resources[4] = ownSetKind.resource("ledger", LEDGER);
        DeclaredState memory declared = state(resources);
        declared.dataSources = new DataSource[](1);
        declared.dataSources[0] = DataSource({target: LEDGER, startBlock: 17, subgraph: ownSetKind.SUBGRAPH()});
        return declared;
    }

    function echoState(Observation[] memory observations) internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = echoKind.resource("echo", observations);
        return state(resources);
    }

    function set(address target, SubgraphSetQuery memory stated) internal pure returns (Observation memory) {
        return Observation({form: ObservationForm.SubgraphSet, target: target, data: abi.encode(stated)});
    }

    function query(string memory collection, string memory filter, string memory field, bool onDataSource)
        internal
        pure
        returns (SubgraphSetQuery memory)
    {
        string[] memory fields = new string[](2);
        fields[0] = field;
        fields[1] = "second";
        return SubgraphSetQuery({
            subgraph: "", collection: collection, filter: filter, fields: fields, onDataSource: onDataSource
        });
    }

    /// Exact for a query holding no character JSON escapes.
    function entry(address target, SubgraphSetQuery memory stated) internal pure returns (string memory) {
        return string.concat(
            "{\"target\":\"",
            vm.toString(target),
            "\",\"key\":\"",
            vm.toString(keccak256(abi.encode(stated))),
            "\",\"subgraph\":\"",
            stated.subgraph,
            "\",\"declared\":false,\"collection\":\"",
            stated.collection,
            "\",\"filter\":\"",
            stated.filter,
            "\",\"fields\":[\"",
            stated.fields[0],
            "\",\"",
            stated.fields[1],
            "\"]}"
        );
    }

    function statedSets(Resource memory resource) internal view returns (Observation[] memory) {
        Observation[] memory observations = resource.kind.observe(resource.data);
        uint256 count = 0;
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) count++;
        }
        Observation[] memory sets = new Observation[](count);
        uint256 next = 0;
        for (uint256 i = 0; i < observations.length; i++) {
            if (observations[i].form == ObservationForm.SubgraphSet) sets[next++] = observations[i];
        }
        return sets;
    }

    function roleHolders(address target, bytes32 role) internal pure returns (Observation memory) {
        string[] memory fields = new string[](1);
        fields[0] = ROLE_GRANT_ACCOUNT;
        return set(
            target,
            SubgraphSetQuery({
                subgraph: "",
                collection: ROLE_GRANTS,
                filter: string.concat(
                    "contract: \"", vm.toLowercase(vm.toString(target)), "\", role: \"", vm.toString(role), "\""
                ),
                fields: fields,
                onDataSource: true
            })
        );
    }

    function assertEntry(string memory json, uint256 index, Observation memory stated, bool declared) internal pure {
        SubgraphSetQuery memory expected = abi.decode(stated.data, (SubgraphSetQuery));
        string memory path = string.concat("[", vm.toString(index), "]");
        assertEq(vm.parseJsonKeys(json, path).length, 7);
        assertEq(vm.parseJsonAddress(json, string.concat(path, ".target")), stated.target);
        assertEq(vm.parseJsonBytes32(json, string.concat(path, ".key")), keccak256(stated.data));
        assertEq(vm.parseJsonString(json, string.concat(path, ".collection")), expected.collection);
        assertEq(vm.parseJsonString(json, string.concat(path, ".filter")), expected.filter);
        assertEq(vm.parseJsonStringArray(json, string.concat(path, ".fields")), expected.fields);
        assertEq(vm.parseJsonString(json, string.concat(path, ".subgraph")), expected.subgraph);
        assertEq(vm.parseJsonBool(json, string.concat(path, ".declared")), declared);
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

    function testSubgraphObservationsJsonListsEachKindsStatedQueryInDeclaredOrder() external view {
        DeclaredState memory declared = everySetReadingKind();
        string memory json = LibDeclaredState.subgraphObservationsJson(declared);
        uint256 listed = 0;
        for (uint256 i = 1; i < declared.resources.length; i++) {
            Observation[] memory sets = statedSets(declared.resources[i]);
            assertEq(
                sets.length,
                address(declared.resources[i].kind) == address(roleSetKind)
                    ? SETS_A_ROLE_SET_STATES
                    : SETS_ANY_OTHER_SET_READING_KIND_STATES
            );
            for (uint256 j = 0; j < sets.length; j++) {
                assertEntry(json, listed++, sets[j], sets[j].target == LEDGER);
            }
        }
        assertFalse(vm.keyExistsJson(json, string.concat("[", vm.toString(listed), "]")));
    }

    function testSubgraphObservationsJsonRoleSetWithoutCodeAtItsTargetListsItsRolesHoldersThenItsDeclaredAdminRoles(
        address target,
        bytes32 role,
        bytes32 adminRole,
        address[] memory members
    ) external view {
        vm.assume(target.code.length == 0);
        Resource[] memory resources = new Resource[](1);
        resources[0] = roleSetKind.resource(
            "token",
            RoleSetDeclaration({target: target, roleName: "MINTER", role: role, adminRole: adminRole, members: members})
        );
        string memory json = LibDeclaredState.subgraphObservationsJson(state(resources));
        assertEntry(json, 0, roleHolders(target, role), false);
        assertEntry(json, 1, roleHolders(target, adminRole), false);
        assertFalse(vm.keyExistsJson(json, string.concat("[", vm.toString(SETS_A_ROLE_SET_STATES), "]")));
    }

    function testSubgraphObservationsJsonWritesATestKindsOwnQueryExactlyAsItStatedIt() external view {
        Resource[] memory resources = new Resource[](1);
        resources[0] = ownSetKind.resource("ledger", LEDGER);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(state(resources)),
            string.concat(
                "[{\"target\":\"0x0000000000000000000000000000000000004444\",\"key\":\"",
                vm.toString(keccak256(abi.encode(ownSetKind.query(LEDGER)))),
                "\",\"subgraph\":\"ledger\",\"declared\":false,\"collection\":\"ledgerEntries\",",
                "\"filter\":\"ledger: \\\"0x0000000000000000000000000000000000004444\\\"\",",
                "\"fields\":[\"entryId\",\"amount\"]}]"
            )
        );
    }

    /// `tools/subgraph-snapshot/tests/observations.rs` parses the same file.
    function testSubgraphObservationsJsonOfEverySetReadingKindIsTheFileTheSnapshotToolParses() external view {
        assertEq(LibDeclaredState.subgraphObservationsJson(everySetReadingKind()), vm.readFile(EMITTED));
    }

    function testSubgraphObservationsJsonListsOnlyTheSubgraphSetObservations() external view {
        address first = address(0xF1);
        address second = address(0xF2);
        SubgraphSetQuery memory firstQuery = query("firsts", "amount_gt: 1", "one", true);
        SubgraphSetQuery memory secondQuery = query("seconds", "amount_gt: 2", "two", false);
        Observation[] memory observations = new Observation[](4);
        observations[0] = Observation({form: ObservationForm.StaticCall, target: first, data: hex"01"});
        observations[1] = set(first, firstQuery);
        observations[2] = Observation({form: ObservationForm.StorageRead, target: second, data: hex"02"});
        observations[3] = set(second, secondQuery);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(echoState(observations)),
            string.concat("[", entry(first, firstQuery), ",", entry(second, secondQuery), "]")
        );
    }

    function testSubgraphObservationsJsonEntryIsExact(address target, bool onDataSource) external view {
        SubgraphSetQuery memory stated = query("things", "amount_gt: 5", "first", onDataSource);
        Observation[] memory observations = new Observation[](1);
        observations[0] = set(target, stated);
        assertEq(
            LibDeclaredState.subgraphObservationsJson(echoState(observations)),
            string.concat("[", entry(target, stated), "]")
        );
    }

    function testSubgraphObservationsJsonQueryTextWithQuotesRoundTrips() external view {
        Observation[] memory observations = new Observation[](1);
        observations[0] = set(ROLE_TARGET, query("a \"collection\"", "name: \"x\\y\"", "a \"field\"", false));
        string memory json = LibDeclaredState.subgraphObservationsJson(echoState(observations));
        assertEntry(json, 0, observations[0], false);
    }

    function testSubgraphObservationsJsonTwoQueriesOnOneTargetHaveDifferentKeys() external view {
        Observation[] memory observations = new Observation[](2);
        observations[0] = set(ROLE_TARGET, query("things", "amount_gt: 5", "first", true));
        observations[1] = set(ROLE_TARGET, query("things", "amount_gt: 6", "first", true));
        string memory json = LibDeclaredState.subgraphObservationsJson(echoState(observations));
        assertNotEq(vm.parseJsonBytes32(json, "[0].key"), vm.parseJsonBytes32(json, "[1].key"));
    }
}
