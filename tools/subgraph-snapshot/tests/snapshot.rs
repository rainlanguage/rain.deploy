// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use alloy_primitives::{Address, B256};
use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};
use subgraph_snapshot::{snapshot, Deployment, Error, Observation, SetKind, PAGE};

/// Checksum derived independently of this crate, with `cast to-check-sum-address`.
const ROLE_TARGET: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const ROLE_TARGET_CHECKSUM: &str = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A";
const ROLE: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const ACCOUNT: &str = "0x00000000000000000000000000000000000000aa";
const ACCOUNT_WORD: &str = "0x00000000000000000000000000000000000000000000000000000000000000aa";
const BLOCK: u64 = 100;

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
