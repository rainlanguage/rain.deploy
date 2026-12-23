// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::BTreeMap;

use alloy_primitives::{Address, B256};
use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};
use subgraph_snapshot::{snapshot, DataSource, Deployment, Error, Observation, Others, PAGE};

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

fn observation(
    target: &str,
    key: &str,
    collection: &str,
    filter: String,
    fields: &[&str],
    declared: bool,
) -> Observation {
    Observation {
        target: target.parse().unwrap(),
        key: key.parse().unwrap(),
        collection: collection.to_string(),
        filter,
        fields: fields.iter().map(|field| field.to_string()).collect(),
        subgraph: String::new(),
        declared,
    }
}

/// The tool never reads a key, so these requests carry the role or authority word as theirs.
fn on_declared(mut observation: Observation) -> Observation {
    observation.declared = true;
    observation
}

fn role_set(target: &str, role: &str) -> Observation {
    observation(
        target,
        role,
        "roleGrants",
        format!("contract: \"{target}\", role: \"{role}\""),
        &["account"],
        false,
    )
}

fn timelock_set(target: &str, key: &str) -> Observation {
    observation(
        target,
        key,
        "timelockOperations",
        format!("contract: \"{target}\""),
        &["operationId", "salt"],
        false,
    )
}

fn binding_set(registry: &str, authority_word: &str) -> Observation {
    let authority = Address::from_word(authority_word.parse::<B256>().unwrap());
    observation(
        registry,
        authority_word,
        "configBindings",
        format!("registry: \"{registry}\", authority: \"{authority:#x}\""),
        &["name"],
        false,
    )
}

fn checksum(address: &str) -> String {
    address.parse::<Address>().unwrap().to_checksum(None)
}

#[test]
fn refuses_a_subgraph_behind_the_pinned_block() {
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK - 1);
    let error = snapshot(&server.url(), BLOCK, &[role_set(ROLE_TARGET, ROLE)], None).unwrap_err();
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
    let error = snapshot(&server.url(), BLOCK, &[role_set(ROLE_TARGET, ROLE)], None).unwrap_err();
    assert!(matches!(error, Error::Graph(_)));
}

#[test]
fn writes_every_set_kind_at_the_pinned_block() {
    let timelock = "0x00000000000000000000000000000000000000b1";
    let registry = "0x00000000000000000000000000000000000000d1";
    let authority = "0x00000000000000000000000000000000000000d2";
    let authority_key = "0x00000000000000000000000000000000000000000000000000000000000000d2";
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
    let _bindings = respond(
        &mut server,
        &format!("configBindings(where: {{ registry: \"{registry}\", authority: \"{authority}\" }}, block: {{ number: {BLOCK} }}"),
        json!({ "configBindings": [{ "id": "0x06", "name": name }] }),
    );

    let out = snapshot(
        &server.url(),
        BLOCK,
        &[
            role_set(ROLE_TARGET, ROLE),
            timelock_set(timelock, timelock_key),
            binding_set(registry, authority_key),
        ],
        None,
    )
    .unwrap();

    let mut indexed = vec![ROLE_TARGET_CHECKSUM.to_string(), checksum(registry)];
    indexed.sort();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": indexed,
            "sets": {
                ROLE_TARGET_CHECKSUM: { ROLE: [ACCOUNT_WORD] },
                checksum(timelock): { timelock_key: [operation, salt] },
                checksum(registry): { authority_key: [name] },
            },
            "dataSources": {},
            "subgraphs": {}
        })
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

    let out = snapshot(&server.url(), BLOCK, &[role_set(ROLE_TARGET, ROLE)], None).unwrap();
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

fn deploy_repo_declaring(server: &Server, rpc_url: &str, target: &str) -> Others {
    Others {
        urls: BTreeMap::from([(String::new(), server.url())]),
        rpc_url: rpc_url.to_string(),
        data_sources: vec![DataSource {
            target: target.parse().unwrap(),
            start_block: START,
            subgraph: String::new(),
        }],
    }
}

/// One role set on a target declared from `START` whose deploy repo's deployment holds no grants.
fn declared_role_set(rpc_url: &str) -> Result<Value, Error> {
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _grants = respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] }));
    snapshot(
        &own.url(),
        BLOCK,
        &[on_declared(role_set(ROLE_TARGET, ROLE))],
        Some(&deploy_repo_declaring(&deploy_repo, rpc_url, ROLE_TARGET)),
    )
}

/// A role set on a target declared from `START`, against an endpoint that fails.
fn failed_code_request(rpc_url: &str) -> Error {
    declared_role_set(rpc_url).unwrap_err()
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
fn reads_role_and_timelock_sets_of_a_declared_target_from_the_deploy_repo_s_deployment_and_its_other_sets_from_rain_deploy_s_own(
) {
    let authority = "0x00000000000000000000000000000000000000d2";
    let authority_key = "0x00000000000000000000000000000000000000000000000000000000000000d2";
    let timelock_key = "0x3333333333333333333333333333333333333333333333333333333333333333";
    let operation = "0x4444444444444444444444444444444444444444444444444444444444444444";
    let salt = "0x5555555555555555555555555555555555555555555555555555555555555555";
    let name = "0x6666666666666666666666666666666666666666666666666666666666666666";

    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE);
    let asked = [
        respond(
            &mut deploy_repo,
            &format!("roleGrants(where: {{ contract: \"{ROLE_TARGET}\", role: \"{ROLE}\" }}"),
            json!({ "roleGrants": [{ "id": "0x01", "account": ACCOUNT }] }),
        )
        .expect(1),
        respond(
            &mut deploy_repo,
            &format!("timelockOperations(where: {{ contract: \"{ROLE_TARGET}\" }}"),
            json!({ "timelockOperations": [{ "id": "0x02", "operationId": operation, "salt": salt }] }),
        )
        .expect(1),
        contract(&mut own, ROLE_TARGET, Some(true)).expect(1),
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
        respond(
            &mut deploy_repo,
            "configBindings",
            json!({ "configBindings": [] }),
        )
        .expect(0),
    ];

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            on_declared(role_set(ROLE_TARGET, ROLE)),
            on_declared(timelock_set(ROLE_TARGET, timelock_key)),
            binding_set(ROLE_TARGET, authority_key),
        ],
        Some(&deploy_repo_declaring(
            &deploy_repo,
            &rpc_url(&rpc),
            ROLE_TARGET,
        )),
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
            authority_key: [name],
        })
    );
}

#[test]
fn reads_an_undeclared_request_from_the_own_deployment_when_the_deploy_repo_s_deployment_is_given()
{
    let declared = "0x00000000000000000000000000000000000000e1";
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _code = code(&mut rpc, declared, BEFORE_START_HEX, NO_CODE);
    let own_contract = contract(&mut own, ROLE_TARGET, Some(true)).expect(1);
    let own_grants = respond(
        &mut own,
        "roleGrants",
        json!({ "roleGrants": [{ "id": "0x01", "account": ACCOUNT }] }),
    )
    .expect(1);
    let deploy_repo_grants =
        respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] })).expect(0);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[role_set(ROLE_TARGET, ROLE)],
        Some(&deploy_repo_declaring(
            &deploy_repo,
            &rpc_url(&rpc),
            declared,
        )),
    )
    .unwrap();

    own_contract.assert();
    own_grants.assert();
    deploy_repo_grants.assert();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [ROLE_TARGET_CHECKSUM],
            "sets": { ROLE_TARGET_CHECKSUM: { ROLE: [ACCOUNT_WORD] } },
            "dataSources": {
                checksum(declared): { "startBlock": START, "indexedFromCreation": true }
            },
            "subgraphs": {},
        })
    );
}

#[test]
fn asks_the_chain_endpoint_for_the_code_at_the_block_before_the_declared_start_in_hex() {
    for (start, before) in [(75u64, "0x4a"), (16, "0xf"), (1, "0x0")] {
        let mut own = Server::new();
        let mut deploy_repo = Server::new();
        let mut rpc = Server::new();
        let _own_meta = meta(&mut own, BLOCK);
        let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
        let _grants = respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] }));
        let asked = code(&mut rpc, ROLE_TARGET, before, NO_CODE).expect(1);
        let never_asked = [
            respond(&mut own, "eth_getCode", json!({})).expect(0),
            respond(&mut deploy_repo, "eth_getCode", json!({})).expect(0),
        ];
        let mut declared = deploy_repo_declaring(&deploy_repo, &rpc_url(&rpc), ROLE_TARGET);
        declared.data_sources[0].start_block = start;

        let out = snapshot(
            &own.url(),
            BLOCK,
            &[on_declared(role_set(ROLE_TARGET, ROLE))],
            Some(&declared),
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
fn a_target_declared_from_block_zero_is_from_creation_without_a_chain_request() {
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _grants = respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] }));
    let never_asked = rpc
        .mock("POST", Matcher::Any)
        .with_body(json!({ "jsonrpc": "2.0", "id": 1, "result": "0x60806040" }).to_string())
        .expect(0)
        .create();
    let mut declared = deploy_repo_declaring(&deploy_repo, &rpc_url(&rpc), ROLE_TARGET);
    declared.data_sources[0].start_block = 0;

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[on_declared(role_set(ROLE_TARGET, ROLE))],
        Some(&declared),
    )
    .unwrap();

    never_asked.assert();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {
                ROLE_TARGET_CHECKSUM: { "startBlock": 0, "indexedFromCreation": true }
            },
            "subgraphs": {},
        })
    );
}

#[test]
fn asks_neither_deployment_for_a_first_indexed_block() {
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _grants = respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] }));
    let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE);
    let answer = json!({ "contract": { "firstIndexedBlock": (START + 1).to_string() } });
    let never_asked = [
        respond(&mut own, "firstIndexedBlock", answer.clone()).expect(0),
        respond(&mut deploy_repo, "firstIndexedBlock", answer).expect(0),
    ];

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[on_declared(role_set(ROLE_TARGET, ROLE))],
        Some(&deploy_repo_declaring(
            &deploy_repo,
            &rpc_url(&rpc),
            ROLE_TARGET,
        )),
    )
    .unwrap();

    for mock in never_asked.iter() {
        mock.assert();
    }
    assert_eq!(
        out["dataSources"],
        json!({ ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": true } })
    );
}

#[test]
fn every_declared_source_gets_a_data_sources_entry_holding_its_declared_start_block() {
    let with_code = "0x00000000000000000000000000000000000000e1";
    let unobserved = "0x00000000000000000000000000000000000000e2";
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _grants = respond(&mut deploy_repo, "roleGrants", json!({ "roleGrants": [] }));
    let asked = [
        code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE).expect(1),
        code(&mut rpc, with_code, "0x4a", "0x6080").expect(1),
        code(&mut rpc, unobserved, "0x6", NO_CODE).expect(1),
    ];
    let mut declared = deploy_repo_declaring(&deploy_repo, &rpc_url(&rpc), ROLE_TARGET);
    for (target, start_block) in [(with_code, 75), (unobserved, 7)] {
        declared.data_sources.push(DataSource {
            target: target.parse().unwrap(),
            start_block,
            subgraph: String::new(),
        });
    }

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            on_declared(role_set(ROLE_TARGET, ROLE)),
            on_declared(role_set(with_code, ROLE)),
        ],
        Some(&declared),
    )
    .unwrap();

    for mock in asked.iter() {
        mock.assert();
    }
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {
                ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": true },
                checksum(with_code): { "startBlock": 75, "indexedFromCreation": false },
                checksum(unobserved): { "startBlock": 7, "indexedFromCreation": true },
            },
            "subgraphs": {},
        })
    );
}

#[test]
fn a_declared_target_with_no_code_before_its_declared_start_is_from_creation_and_not_in_indexed() {
    let mut rpc = Server::new();
    let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, NO_CODE);
    let out = declared_role_set(&rpc_url(&rpc)).unwrap();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {
                ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": true }
            },
            "subgraphs": {},
        })
    );
}

#[test]
fn a_declared_target_that_had_code_before_its_declared_start_is_not_from_creation() {
    for deployed in ["0x00", "0x60806040"] {
        let mut rpc = Server::new();
        let _code = code(&mut rpc, ROLE_TARGET, BEFORE_START_HEX, deployed);
        let out = declared_role_set(&rpc_url(&rpc)).unwrap();
        assert_eq!(
            out,
            json!({
                "block": BLOCK,
                "indexed": [],
                "sets": {},
                "dataSources": {
                    ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": false }
                },
                "subgraphs": {},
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
        let out = declared_role_set(&rpc_url(&rpc)).unwrap();
        answered.assert();
        assert_eq!(
            out,
            json!({
                "block": BLOCK,
                "indexed": [],
                "sets": {},
                "dataSources": {
                    ROLE_TARGET_CHECKSUM: { "startBlock": START, "indexedFromCreation": no_code }
                },
                "subgraphs": {},
            })
        );
    }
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
fn refuses_a_deploy_repo_s_deployment_behind_the_pinned_block() {
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK - 1);
    let error = snapshot(
        &own.url(),
        BLOCK,
        &[on_declared(role_set(ROLE_TARGET, ROLE))],
        Some(&deploy_repo_declaring(
            &deploy_repo,
            &rpc_url(&Server::new()),
            ROLE_TARGET,
        )),
    )
    .unwrap_err();
    assert!(matches!(
        error,
        Error::Behind {
            deployment: Deployment::Named(name),
            indexed: 99,
            pinned: BLOCK
        } if name.is_empty()
    ));
}

#[test]
fn refuses_rain_deploy_s_own_deployment_behind_the_pinned_block_ahead_of_the_deploy_repo_s() {
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let _own_meta = meta(&mut own, BLOCK - 1);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let error = snapshot(
        &own.url(),
        BLOCK,
        &[on_declared(role_set(ROLE_TARGET, ROLE))],
        Some(&deploy_repo_declaring(
            &deploy_repo,
            &rpc_url(&Server::new()),
            ROLE_TARGET,
        )),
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

const LEDGER: &str = "0x00000000000000000000000000000000000000e1";
const LEDGER_KEY: &str = "0x7777777777777777777777777777777777777777777777777777777777777777";
const OTHER_LEDGER_KEY: &str = "0x8888888888888888888888888888888888888888888888888888888888888888";
const DEBIT: &str = "0x00000000000000000000000000000000000000000000000000000000000000d1";
const CREDIT: &str = "0x00000000000000000000000000000000000000000000000000000000000000c1";
const MEMO: &str = "0x00000000000000000000000000000000000000000000000000000000000000f1";
const OTHER_DEBIT: &str = "0x00000000000000000000000000000000000000000000000000000000000000d2";
const OTHER_CREDIT: &str = "0x00000000000000000000000000000000000000000000000000000000000000c2";
const OTHER_MEMO: &str = "0x00000000000000000000000000000000000000000000000000000000000000f2";

fn ledger_entries(server: &mut Server, filter: &str, fields: &str, entries: Value) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Json(json!({
            "query": format!("{{ ledgerEntries(where: {{ {filter} }}, block: {{ number: {BLOCK} }}, first: {PAGE}, orderBy: id, orderDirection: asc) {{ id {fields} }} }}")
        })))
        .with_body(json!({ "data": { "ledgerEntries": entries } }).to_string())
        .expect(1)
        .create()
}

#[test]
fn sends_a_collection_filter_and_fields_it_has_never_seen_and_writes_each_entity_s_fields_in_order_under_the_request_s_key(
) {
    let filter = format!("ledger: \"{LEDGER}\", epoch: 7");
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _contract = contract(&mut server, LEDGER, Some(true));
    let asked = ledger_entries(
        &mut server,
        &filter,
        "debit credit memo",
        json!([
            { "id": "0x01", "memo": MEMO, "credit": CREDIT, "debit": DEBIT },
            { "id": "0x02", "debit": OTHER_DEBIT, "credit": OTHER_CREDIT, "memo": OTHER_MEMO },
        ]),
    );

    let out = snapshot(
        &server.url(),
        BLOCK,
        &[observation(
            LEDGER,
            LEDGER_KEY,
            "ledgerEntries",
            filter,
            &["debit", "credit", "memo"],
            false,
        )],
        None,
    )
    .unwrap();

    asked.assert();
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [checksum(LEDGER)],
            "sets": {
                checksum(LEDGER): {
                    LEDGER_KEY: [DEBIT, CREDIT, MEMO, OTHER_DEBIT, OTHER_CREDIT, OTHER_MEMO],
                },
            },
            "dataSources": {},
            "subgraphs": {}
        })
    );
}

#[test]
fn refuses_an_entity_missing_a_field_the_request_names() {
    let filter = format!("ledger: \"{LEDGER}\"");
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _contract = contract(&mut server, LEDGER, Some(true));
    let asked = ledger_entries(
        &mut server,
        &filter,
        "debit credit",
        json!([
            { "id": "0x01", "debit": DEBIT, "credit": CREDIT },
            { "id": "0x02", "debit": OTHER_DEBIT },
        ]),
    );

    let error = snapshot(
        &server.url(),
        BLOCK,
        &[observation(
            LEDGER,
            LEDGER_KEY,
            "ledgerEntries",
            filter,
            &["debit", "credit"],
            false,
        )],
        None,
    )
    .unwrap_err();

    asked.assert();
    assert!(
        matches!(&error, Error::Shape(what) if what.contains("credit")),
        "{error}"
    );
}

#[test]
fn two_requests_on_one_target_with_different_queries_are_written_under_their_own_keys() {
    let first = format!("ledger: \"{LEDGER}\", epoch: 1");
    let second = format!("ledger: \"{LEDGER}\", epoch: 2");
    let mut server = Server::new();
    let _meta = meta(&mut server, BLOCK);
    let _contract = contract(&mut server, LEDGER, Some(true));
    let asked_first = ledger_entries(
        &mut server,
        &first,
        "debit",
        json!([{ "id": "0x01", "debit": DEBIT }]),
    );
    let asked_second = ledger_entries(
        &mut server,
        &second,
        "debit",
        json!([{ "id": "0x01", "debit": OTHER_DEBIT }]),
    );

    let out = snapshot(
        &server.url(),
        BLOCK,
        &[
            observation(
                LEDGER,
                LEDGER_KEY,
                "ledgerEntries",
                first,
                &["debit"],
                false,
            ),
            observation(
                LEDGER,
                OTHER_LEDGER_KEY,
                "ledgerEntries",
                second,
                &["debit"],
                false,
            ),
        ],
        None,
    )
    .unwrap();

    asked_first.assert();
    asked_second.assert();
    assert_eq!(
        out["sets"],
        json!({
            checksum(LEDGER): { LEDGER_KEY: [DEBIT], OTHER_LEDGER_KEY: [OTHER_DEBIT] },
        })
    );
}

#[test]
fn reads_a_declared_unnamed_request_from_the_deploy_repo_s_deployment_and_an_undeclared_one_from_rain_deploy_s_own(
) {
    let filter = format!("ledger: \"{LEDGER}\"");
    let mut own = Server::new();
    let mut deploy_repo = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let _deploy_repo_meta = meta(&mut deploy_repo, BLOCK);
    let _code = code(&mut rpc, LEDGER, BEFORE_START_HEX, NO_CODE);
    let _contract = contract(&mut own, LEDGER, Some(true));
    let asked_deploy_repo = ledger_entries(
        &mut deploy_repo,
        &filter,
        "debit",
        json!([{ "id": "0x01", "debit": DEBIT }]),
    );
    let asked_own = ledger_entries(
        &mut own,
        &filter,
        "debit",
        json!([{ "id": "0x01", "debit": OTHER_DEBIT }]),
    );

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            observation(
                LEDGER,
                LEDGER_KEY,
                "ledgerEntries",
                filter.clone(),
                &["debit"],
                true,
            ),
            observation(
                LEDGER,
                OTHER_LEDGER_KEY,
                "ledgerEntries",
                filter,
                &["debit"],
                false,
            ),
        ],
        Some(&deploy_repo_declaring(&deploy_repo, &rpc_url(&rpc), LEDGER)),
    )
    .unwrap();

    asked_deploy_repo.assert();
    asked_own.assert();
    assert_eq!(
        out["sets"],
        json!({
            checksum(LEDGER): { LEDGER_KEY: [DEBIT], OTHER_LEDGER_KEY: [OTHER_DEBIT] },
        })
    );
}
