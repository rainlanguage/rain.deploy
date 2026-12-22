// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use alloy_primitives::{Address, B256};
use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};
use subgraph_snapshot::{
    snapshot, DataSource, Deployment, Error, Extension, Observation, SetKind, PAGE,
};

/// Checksum derived independently of this crate, with `cast to-check-sum-address`.
const ROLE_TARGET: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const ROLE_TARGET_CHECKSUM: &str = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A";
const ROLE: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const ACCOUNT: &str = "0x00000000000000000000000000000000000000aa";
const ACCOUNT_WORD: &str = "0x00000000000000000000000000000000000000000000000000000000000000aa";
const BLOCK: u64 = 100;
const START: u64 = 50;

/// The query text as it appears inside the JSON request body.
fn in_body(text: &str) -> Matcher {
    let escaped = serde_json::to_string(text).unwrap();
    let escaped = &escaped[1..escaped.len() - 1];
    let mut pattern = String::new();
    for c in escaped.chars() {
        if "\\.+*?()|[]{}^$".contains(c) {
            pattern.push('\\');
        }
        pattern.push(c);
    }
    Matcher::Regex(pattern)
}

fn respond(server: &mut Server, text: &str, data: Value) -> Mock {
    server
        .mock("POST", "/")
        .match_body(in_body(text))
        .with_body(json!({ "data": data }).to_string())
        .create()
}

fn meta(server: &mut Server, number: u64) -> Mock {
    respond(
        server,
        "_meta",
        json!({ "_meta": { "block": { "number": number } } }),
    )
}

fn contract(server: &mut Server, id: &str, indexed: Option<bool>) -> Mock {
    let contract = indexed.map(|indexed| json!({ "indexedFromCreation": indexed }));
    respond(
        server,
        &format!("contract(id: \"{id}\", block: {{ number: {BLOCK} }})"),
        json!({ "contract": contract }),
    )
}

fn observation(target: &str, key: &str, kind: SetKind) -> Observation {
    Observation {
        target: target.parse().unwrap(),
        key: key.parse().unwrap(),
        kind,
    }
}

fn checksum(address: &str) -> String {
    address.parse::<Address>().unwrap().to_checksum(None)
}

#[test]
fn refuses_a_subgraph_behind_the_pinned_block() {
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK - 1);
    let error = snapshot(
        &server.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        None,
    )
    .unwrap_err();
    assert!(matches!(
        error,
        Error::Behind {
            deployment: Deployment::Own,
            indexed: 99,
            pinned: BLOCK
        }
    ));
}

#[test]
fn refuses_graph_errors() {
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _contract = contract(&mut server, ROLE_TARGET, Some(true));
    let _grants = server
        .mock("POST", "/")
        .match_body(in_body("roleGrants"))
        .with_body(json!({ "errors": [{ "message": "boom" }] }).to_string())
        .create();
    let error = snapshot(
        &server.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        None,
    )
    .unwrap_err();
    assert!(matches!(error, Error::Graph(_)));
}

#[test]
fn writes_every_set_kind_at_the_pinned_block() {
    let timelock = "0x00000000000000000000000000000000000000b1";
    let source = "0x00000000000000000000000000000000000000c1";
    let clone = "0x00000000000000000000000000000000000000c2";
    let registry = "0x00000000000000000000000000000000000000d1";
    let authority = "0x00000000000000000000000000000000000000d2";
    let authority_key = "0x00000000000000000000000000000000000000000000000000000000000000d2";
    let clones_key = "0x2222222222222222222222222222222222222222222222222222222222222222";
    let timelock_key = "0x3333333333333333333333333333333333333333333333333333333333333333";
    let operation = "0x4444444444444444444444444444444444444444444444444444444444444444";
    let salt = "0x5555555555555555555555555555555555555555555555555555555555555555";
    let name = "0x6666666666666666666666666666666666666666666666666666666666666666";

    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK + 5);
    let _role_contract = contract(&mut server, ROLE_TARGET, Some(true));
    let _timelock_contract = contract(&mut server, timelock, None);
    let _registry_contract = contract(&mut server, registry, Some(true));
    let _grants = respond(
        &mut server,
        &format!("roleGrants(where: {{ contract: \"{ROLE_TARGET}\", role: \"{ROLE}\" }}, block: {{ number: {BLOCK} }}"),
        json!({ "roleGrants": [{ "id": "0x01", "account": ACCOUNT }] }),
    );
    let _operations = respond(
        &mut server,
        &format!("timelockOperations(where: {{ contract: \"{timelock}\" }}, block: {{ number: {BLOCK} }}"),
        json!({ "timelockOperations": [{ "id": "0x02", "operationId": operation, "salt": salt }] }),
    );
    let _factories = respond(
        &mut server,
        &format!("contracts(where: {{ kind: CLONE_FACTORY }}, block: {{ number: {BLOCK} }}"),
        json!({ "contracts": [
            { "id": "0x03", "indexedFromCreation": true },
            { "id": "0x04", "indexedFromCreation": true }
        ] }),
    );
    let _clones = respond(
        &mut server,
        &format!("clones(where: {{ source: \"{source}\" }}, block: {{ number: {BLOCK} }}"),
        json!({ "clones": [{ "id": "0x05", "clone": { "id": clone } }] }),
    );
    let _bindings = respond(
        &mut server,
        &format!("configBindings(where: {{ registry: \"{registry}\", authority: \"{authority}\" }}, block: {{ number: {BLOCK} }}"),
        json!({ "configBindings": [{ "id": "0x06", "name": name }] }),
    );

    let out = snapshot(
        &server.url(),
        BLOCK,
        &[
            observation(ROLE_TARGET, ROLE, SetKind::Role),
            observation(timelock, timelock_key, SetKind::Timelock),
            observation(source, clones_key, SetKind::Clone),
            observation(registry, authority_key, SetKind::Binding),
        ],
        None,
    )
    .unwrap();

    let mut indexed = vec![
        ROLE_TARGET_CHECKSUM.to_string(),
        checksum(source),
        checksum(registry),
    ];
    indexed.sort();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": indexed,
            "sets": {
                ROLE_TARGET_CHECKSUM: { ROLE: [ACCOUNT_WORD] },
                checksum(timelock): { timelock_key: [operation, salt] },
                checksum(source): {
                    clones_key: ["0x00000000000000000000000000000000000000000000000000000000000000c2"]
                },
                checksum(registry): { authority_key: [name] },
            },
            "dataSources": {}
        })
    );
}

#[test]
fn clone_sets_are_unindexed_while_any_factory_is_not_from_creation() {
    let source = "0x00000000000000000000000000000000000000c1";
    let clones_key = "0x2222222222222222222222222222222222222222222222222222222222222222";
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _factories = respond(
        &mut server,
        "contracts(where: { kind: CLONE_FACTORY }",
        json!({ "contracts": [
            { "id": "0x03", "indexedFromCreation": true },
            { "id": "0x04", "indexedFromCreation": false }
        ] }),
    );
    let _clones = respond(&mut server, "clones(where:", json!({ "clones": [] }));
    let out = snapshot(
        &server.url(),
        BLOCK,
        &[observation(source, clones_key, SetKind::Clone)],
        None,
    )
    .unwrap();
    assert_eq!(
        out,
        json!({ "block": BLOCK, "indexed": [], "sets": {}, "dataSources": {} })
    );
}

#[test]
fn pages_past_a_full_page_by_id() {
    let id = |i: usize| format!("0x{i:08x}");
    let account = |i: usize| format!("0x{i:040x}");
    let first: Vec<Value> = (0..PAGE)
        .map(|i| json!({ "id": id(i), "account": account(i) }))
        .collect();
    let last_id = id(PAGE - 1);

    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _contract = contract(&mut server, ROLE_TARGET, Some(true));
    let first_page = respond(
        &mut server,
        &format!("role: \"{ROLE}\" }}, block:"),
        json!({ "roleGrants": first }),
    )
    .expect(1);
    let second_page = respond(
        &mut server,
        &format!("role: \"{ROLE}\", id_gt: \"{last_id}\" }}, block:"),
        json!({ "roleGrants": [{ "id": id(PAGE), "account": account(PAGE) }] }),
    )
    .expect(1);

    let out = snapshot(
        &server.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        None,
    )
    .unwrap();
    first_page.assert();
    second_page.assert();

    let expected: Vec<String> = (0..=PAGE)
        .map(|i| B256::left_padding_from(&(i as u64).to_be_bytes()).to_string())
        .collect();
    assert_eq!(out["sets"][ROLE_TARGET_CHECKSUM][ROLE], json!(expected));
}

const BEFORE_START_HEX: &str = "0x31";
const NO_CODE: &str = "0x";
const RPC_KEY: &str = "rpc-key";

fn recorded(server: &mut Server, id: &str, contract: Value) -> Mock {
    respond(
        server,
        &format!("contract(id: \"{id}\", block: {{ number: {BLOCK} }}) {{ firstIndexedBlock }}"),
        json!({ "contract": contract }),
    )
}

fn rpc_url(rpc: &Server) -> String {
    format!("{}/v2/{RPC_KEY}", rpc.url())
}

fn code_request(rpc: &mut Server) -> Mock {
    rpc.mock("POST", format!("/v2/{RPC_KEY}").as_str())
}

fn code(rpc: &mut Server, target: &str, block: &str, code: &str) -> Mock {
    code_request(rpc)
        .match_body(Matcher::PartialJson(json!({
            "method": "eth_getCode",
            "params": [target, block],
        })))
        .with_body(json!({ "jsonrpc": "2.0", "id": 1, "result": code }).to_string())
        .create()
}

fn extension(server: &Server, rpc_url: &str, target: &str) -> Extension {
    Extension {
        url: server.url(),
        rpc_url: rpc_url.to_string(),
        data_sources: vec![DataSource {
            target: target.parse().unwrap(),
            start_block: START,
        }],
    }
}

/// One role set on a declared target whose extension answers `contract` and holds no grants.
fn declared_role_set(contract: Value, rpc_url: &str) -> Result<Value, Error> {
    let mut own = Server::new();
    let mut extended = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _extended_meta = meta(&mut extended, BLOCK);
    let _recorded = recorded(&mut extended, ROLE_TARGET, contract);
    let _grants = respond(&mut extended, "roleGrants", json!({ "roleGrants": [] }));
    snapshot(
        &own.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        Some(&extension(&extended, rpc_url, ROLE_TARGET)),
    )
}

/// A role set on a declared target recorded from `START`, against an endpoint that fails.
fn failed_code_request(rpc_url: &str) -> Error {
    declared_role_set(json!({ "firstIndexedBlock": START.to_string() }), rpc_url).unwrap_err()
}

fn assert_rpc_error_hides(error: &Error, rpc_url: &str, host: &str) {
    assert!(matches!(error, Error::Rpc(_)), "{error:?}");
    for text in [error.to_string(), format!("{error:?}")] {
        for hidden in [rpc_url, host, RPC_KEY] {
            assert!(!text.contains(hidden), "{text}");
        }
    }
}

#[test]
fn reads_role_and_timelock_sets_of_a_declared_target_from_the_extension_and_its_other_sets_from_the_own_deployment(
) {
    let authority = "0x00000000000000000000000000000000000000d2";
    let authority_key = "0x00000000000000000000000000000000000000000000000000000000000000d2";
    let clones_key = "0x2222222222222222222222222222222222222222222222222222222222222222";
    let timelock_key = "0x3333333333333333333333333333333333333333333333333333333333333333";
    let operation = "0x4444444444444444444444444444444444444444444444444444444444444444";
    let salt = "0x5555555555555555555555555555555555555555555555555555555555555555";
    let name = "0x6666666666666666666666666666666666666666666666666666666666666666";
    let clone = "0x00000000000000000000000000000000000000c2";

    let mut own = Server::new();
    let mut extended = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _extended_meta = meta(&mut extended, BLOCK);
    let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE);
    let _recorded = recorded(
        &mut extended,
        ROLE_TARGET,
        json!({ "firstIndexedBlock": START.to_string() }),
    );
    let _factories = respond(
        &mut own,
        "contracts(where: { kind: CLONE_FACTORY }",
        json!({ "contracts": [{ "id": "0x03", "indexedFromCreation": true }] }),
    );
    let asked = [
        respond(
            &mut extended,
            &format!("roleGrants(where: {{ contract: \"{ROLE_TARGET}\", role: \"{ROLE}\" }}"),
            json!({ "roleGrants": [{ "id": "0x01", "account": ACCOUNT }] }),
        )
        .expect(1),
        respond(
            &mut extended,
            &format!("timelockOperations(where: {{ contract: \"{ROLE_TARGET}\" }}"),
            json!({ "timelockOperations": [{ "id": "0x02", "operationId": operation, "salt": salt }] }),
        )
        .expect(1),
        contract(&mut own, ROLE_TARGET, Some(true)).expect(1),
        respond(
            &mut own,
            &format!("clones(where: {{ source: \"{ROLE_TARGET}\" }}"),
            json!({ "clones": [{ "id": "0x05", "clone": { "id": clone } }] }),
        )
        .expect(1),
        respond(
            &mut own,
            &format!("configBindings(where: {{ registry: \"{ROLE_TARGET}\", authority: \"{authority}\" }}"),
            json!({ "configBindings": [{ "id": "0x06", "name": name }] }),
        )
        .expect(1),
    ];
    let never_asked = [
        respond(&mut own, "roleGrants", json!({ "roleGrants": [] })).expect(0),
        respond(
            &mut own,
            "timelockOperations",
            json!({ "timelockOperations": [] }),
        )
        .expect(0),
        respond(&mut extended, "clones(where:", json!({ "clones": [] })).expect(0),
        respond(
            &mut extended,
            "configBindings",
            json!({ "configBindings": [] }),
        )
        .expect(0),
    ];

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            observation(ROLE_TARGET, ROLE, SetKind::Role),
            observation(ROLE_TARGET, timelock_key, SetKind::Timelock),
            observation(ROLE_TARGET, clones_key, SetKind::Clone),
            observation(ROLE_TARGET, authority_key, SetKind::Binding),
        ],
        Some(&extension(&extended, &rpc_url(&rpc), ROLE_TARGET)),
    )
    .unwrap();

    for mock in asked.iter().chain(never_asked.iter()) {
        mock.assert();
    }
    assert_eq!(
        out["sets"][ROLE_TARGET_CHECKSUM],
        json!({
            ROLE: [ACCOUNT_WORD],
            timelock_key: [operation, salt],
            clones_key: ["0x00000000000000000000000000000000000000000000000000000000000000c2"],
            authority_key: [name],
        })
    );
}

#[test]
fn reads_an_undeclared_target_from_the_own_deployment_when_an_extension_is_given() {
    let declared = "0x00000000000000000000000000000000000000e1";
    let mut own = Server::new();
    let mut extended = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _extended_meta = meta(&mut extended, BLOCK);
    let _code = code(&mut rpc, declared, BEFORE_START_HEX, NO_CODE);
    let _recorded = recorded(
        &mut extended,
        declared,
        json!({ "firstIndexedBlock": START.to_string() }),
    );
    let own_contract = contract(&mut own, ROLE_TARGET, Some(true)).expect(1);
    let own_grants = respond(
        &mut own,
        "roleGrants",
        json!({ "roleGrants": [{ "id": "0x01", "account": ACCOUNT }] }),
    )
    .expect(1);
    let extended_grants =
        respond(&mut extended, "roleGrants", json!({ "roleGrants": [] })).expect(0);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        Some(&extension(&extended, &rpc_url(&rpc), declared)),
    )
    .unwrap();

    own_contract.assert();
    own_grants.assert();
    extended_grants.assert();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [ROLE_TARGET_CHECKSUM],
            "sets": { ROLE_TARGET_CHECKSUM: { ROLE: [ACCOUNT_WORD] } },
            "dataSources": {
                checksum(declared): { "startBlock": START, "indexedFromCreation": true }
            },
        })
    );
}

#[test]
fn asks_the_chain_endpoint_for_the_code_at_the_block_before_the_recorded_start_in_hex() {
    for (start, before) in [(75u64, "0x4a"), (16, "0xf"), (1, "0x0")] {
        let mut own = Server::new();
        let mut extended = Server::new();
        let mut rpc = Server::new();
        let _own_meta = meta(&mut own, BLOCK);
        let _extended_meta = meta(&mut extended, BLOCK);
        let _recorded = recorded(
            &mut extended,
            ROLE_TARGET,
            json!({ "firstIndexedBlock": start.to_string() }),
        );
        let _grants = respond(&mut extended, "roleGrants", json!({ "roleGrants": [] }));
        let asked = code(&mut rpc, ROLE_TARGET, before, NO_CODE).expect(1);
        let never_asked = [
            respond(&mut own, "eth_getCode", json!({})).expect(0),
            respond(&mut extended, "eth_getCode", json!({})).expect(0),
        ];

        let out = snapshot(
            &own.url(),
            BLOCK,
            &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
            Some(&extension(&extended, &rpc_url(&rpc), ROLE_TARGET)),
        )
        .unwrap();

        asked.assert();
        for mock in never_asked.iter() {
            mock.assert();
        }
        assert_eq!(
            out["dataSources"],
            json!({ ROLE_TARGET_CHECKSUM: { "startBlock": start, "indexedFromCreation": true } })
        );
    }
}

#[test]
fn a_target_recorded_from_block_zero_is_from_creation_without_a_chain_request() {
    for (declared_start, indexed) in [(0, json!([ROLE_TARGET_CHECKSUM])), (START, json!([]))] {
        let mut own = Server::new();
        let mut extended = Server::new();
        let mut rpc = Server::new();
        let _own_meta = meta(&mut own, BLOCK);
        let _extended_meta = meta(&mut extended, BLOCK);
        let _recorded = recorded(
            &mut extended,
            ROLE_TARGET,
            json!({ "firstIndexedBlock": "0" }),
        );
        let _grants = respond(&mut extended, "roleGrants", json!({ "roleGrants": [] }));
        let never_asked = rpc
            .mock("POST", Matcher::Any)
            .with_body(json!({ "jsonrpc": "2.0", "id": 1, "result": "0x60806040" }).to_string())
            .expect(0)
            .create();
        let mut declared = extension(&extended, &rpc_url(&rpc), ROLE_TARGET);
        declared.data_sources[0].start_block = declared_start;

        let out = snapshot(
            &own.url(),
            BLOCK,
            &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
            Some(&declared),
        )
        .unwrap();

        never_asked.assert();
        assert_eq!(
            out,
            json!({
                "block": BLOCK,
                "indexed": indexed,
                "sets": {},
                "dataSources": {
                    ROLE_TARGET_CHECKSUM: { "startBlock": 0, "indexedFromCreation": true }
                },
            })
        );
    }
}

#[test]
fn indexes_a_declared_target_recorded_from_its_declared_start_with_no_code() {
    let mut rpc = Server::new();
    let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE);
    let out = declared_role_set(
        json!({ "firstIndexedBlock": START.to_string() }),
        &rpc_url(&rpc),
    )
    .unwrap();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [ROLE_TARGET_CHECKSUM],
            "sets": {},
            "dataSources": {
                ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": true }
            },
        })
    );
}

#[test]
fn does_not_index_a_declared_target_recorded_from_another_block() {
    let mut rpc = Server::new();
    let _code = code(&mut rpc, ROLE_TARGET, "0x32", NO_CODE);
    let out = declared_role_set(
        json!({ "firstIndexedBlock": (START + 1).to_string() }),
        &rpc_url(&rpc),
    )
    .unwrap();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {
                ROLE_TARGET_CHECKSUM: { "startBlock": START + 1, "indexedFromCreation": true }
            },
        })
    );
}

#[test]
fn does_not_index_a_declared_target_that_had_code_before_its_start() {
    for deployed in ["0x00", "0x60806040"] {
        let mut rpc = Server::new();
        let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, deployed);
        let out = declared_role_set(
            json!({ "firstIndexedBlock": START.to_string() }),
            &rpc_url(&rpc),
        )
        .unwrap();
        assert_eq!(
            out,
            json!({
                "block": BLOCK,
                "indexed": [],
                "sets": {},
                "dataSources": {
                    ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": false }
                },
            })
        );
    }
}

#[test]
fn reads_the_code_of_a_chain_response_with_a_null_error_beside_its_result() {
    for (result, no_code) in [(NO_CODE, true), ("0x6080", false)] {
        let mut rpc = Server::new();
        let answered = code_request(&mut rpc)
            .with_body(
                json!({ "jsonrpc": "2.0", "id": 1, "result": result, "error": null }).to_string(),
            )
            .expect(1)
            .create();
        let out = declared_role_set(
            json!({ "firstIndexedBlock": START.to_string() }),
            &rpc_url(&rpc),
        )
        .unwrap();
        answered.assert();
        let indexed: &[&str] = if no_code {
            &[ROLE_TARGET_CHECKSUM]
        } else {
            &[]
        };
        assert_eq!(
            out,
            json!({
                "block": BLOCK,
                "indexed": indexed,
                "sets": {},
                "dataSources": {
                    ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": no_code }
                },
            })
        );
    }
}

#[test]
fn does_not_index_list_or_ask_the_chain_about_a_declared_target_the_extension_has_no_contract_for()
{
    let mut rpc = Server::new();
    let never_asked = code_request(&mut rpc)
        .with_body(json!({ "jsonrpc": "2.0", "id": 1, "result": NO_CODE }).to_string())
        .expect(0)
        .create();
    let out = declared_role_set(Value::Null, &rpc_url(&rpc)).unwrap();
    never_asked.assert();
    assert_eq!(
        out,
        json!({ "block": BLOCK, "indexed": [], "sets": {}, "dataSources": {} })
    );
}

#[test]
fn refuses_a_chain_error_with_its_code_and_none_of_its_message() {
    let mut rpc = Server::new();
    let answered = code_request(&mut rpc)
        .with_body(
            json!({ "jsonrpc": "2.0", "id": 1, "error": { "code": -32000, "message": "missing trie node" } })
                .to_string(),
        )
        .expect(1)
        .create();
    let error = failed_code_request(&rpc_url(&rpc));
    answered.assert();
    assert_rpc_error_hides(&error, &rpc_url(&rpc), &rpc.host_with_port());
    for text in [error.to_string(), format!("{error:?}")] {
        assert!(text.contains("-32000"), "{text}");
        assert!(!text.contains("missing trie node"), "{text}");
    }
}

#[test]
fn refuses_a_chain_error_that_names_the_endpoint_without_quoting_it() {
    let mut rpc = Server::new();
    let url = rpc_url(&rpc);
    let leak = format!("upstream {url} rejected key {RPC_KEY}");
    let answered = code_request(&mut rpc)
        .with_body(
            json!({ "jsonrpc": "2.0", "id": 1, "error": { "code": -32000, "message": leak, "data": leak } })
                .to_string(),
        )
        .expect(1)
        .create();
    let error = failed_code_request(&url);
    answered.assert();
    assert_rpc_error_hides(&error, &url, &rpc.host_with_port());
}

#[test]
fn refuses_a_chain_error_without_an_integer_code_without_quoting_it() {
    let mut rpc = Server::new();
    let url = rpc_url(&rpc);
    let leak = format!("upstream {url} rejected key {RPC_KEY}");
    for chain_error in [
        json!({ "message": leak }),
        json!({ "code": leak, "message": leak }),
        json!({ "code": 1.5, "message": leak }),
    ] {
        let answered = code_request(&mut rpc)
            .with_body(json!({ "jsonrpc": "2.0", "id": 1, "error": chain_error }).to_string())
            .expect(1)
            .create();
        let error = failed_code_request(&url);
        answered.assert();
        assert_rpc_error_hides(&error, &url, &rpc.host_with_port());
    }
}

#[test]
fn refuses_a_chain_response_without_a_result_without_quoting_the_endpoint() {
    let mut rpc = Server::new();
    let answered = code_request(&mut rpc)
        .with_body(json!({ "jsonrpc": "2.0", "id": 1 }).to_string())
        .expect(1)
        .create();
    let error = failed_code_request(&rpc_url(&rpc));
    answered.assert();
    assert_rpc_error_hides(&error, &rpc_url(&rpc), &rpc.host_with_port());
}

#[test]
fn refuses_a_chain_response_that_is_not_json_without_quoting_the_endpoint() {
    let mut rpc = Server::new();
    let answered = code_request(&mut rpc)
        .with_body("upstream timeout")
        .expect(1)
        .create();
    let error = failed_code_request(&rpc_url(&rpc));
    answered.assert();
    assert_rpc_error_hides(&error, &rpc_url(&rpc), &rpc.host_with_port());
}

#[test]
fn refuses_a_chain_endpoint_error_status_without_quoting_the_endpoint() {
    let mut rpc = Server::new();
    let answered = code_request(&mut rpc)
        .with_status(401)
        .with_body("unauthorised")
        .expect(1)
        .create();
    let error = failed_code_request(&rpc_url(&rpc));
    answered.assert();
    assert_rpc_error_hides(&error, &rpc_url(&rpc), &rpc.host_with_port());
}

#[test]
fn refuses_an_unreachable_chain_endpoint_without_quoting_the_endpoint() {
    let closed = std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap();
    let rpc_url = format!("http://{closed}/v2/{RPC_KEY}");
    let error = failed_code_request(&rpc_url);
    assert_rpc_error_hides(&error, &rpc_url, &closed.to_string());
}

#[test]
fn refuses_an_extension_behind_the_pinned_block() {
    let mut own = Server::new();
    let mut extended = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _extended_meta = meta(&mut extended, BLOCK - 1);
    let error = snapshot(
        &own.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        Some(&extension(&extended, &rpc_url(&Server::new()), ROLE_TARGET)),
    )
    .unwrap_err();
    assert!(matches!(
        error,
        Error::Behind {
            deployment: Deployment::Extension,
            indexed: 99,
            pinned: BLOCK
        }
    ));
}

#[test]
fn refuses_an_own_deployment_behind_the_pinned_block_ahead_of_its_extension() {
    let mut own = Server::new();
    let mut extended = Server::new();
    let _own_meta = meta(&mut own, BLOCK - 1);
    let _extended_meta = meta(&mut extended, BLOCK);
    let error = snapshot(
        &own.url(),
        BLOCK,
        &[observation(ROLE_TARGET, ROLE, SetKind::Role)],
        Some(&extension(&extended, &rpc_url(&Server::new()), ROLE_TARGET)),
    )
    .unwrap_err();
    assert!(matches!(
        error,
        Error::Behind {
            deployment: Deployment::Own,
            indexed: 99,
            pinned: BLOCK
        }
    ));
}

#[test]
fn refuses_a_recorded_contract_without_its_first_indexed_block() {
    let error =
        declared_role_set(json!({ "id": ROLE_TARGET }), &rpc_url(&Server::new())).unwrap_err();
    assert!(matches!(error, Error::Shape(_)));
}

#[test]
fn refuses_a_first_indexed_block_that_is_not_a_number() {
    let error = declared_role_set(
        json!({ "firstIndexedBlock": "fifty" }),
        &rpc_url(&Server::new()),
    )
    .unwrap_err();
    assert!(matches!(error, Error::Shape(_)));
}
