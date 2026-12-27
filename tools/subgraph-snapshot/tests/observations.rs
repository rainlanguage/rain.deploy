// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::{BTreeMap, BTreeSet};

use alloy_primitives::Address;
use mockito::{Matcher, Server};
use serde_json::json;
use subgraph_snapshot::{snapshot, Observation, Others, PAGE};

/// `LibDeclaredState.subgraphObservationsJson`'s own output, which
/// `LibDeclaredStateSubgraphObservationsJsonTest` holds this file to.
const EMITTED: &str = include_str!("../../../test/fixture-subgraph/subgraph-sets.txt");

const ROLE_TARGET: &str = "0x0000000000000000000000000000000000001111";
const ROLE: &str = "0xf0887ba65ee2024ea881d91b74c2450ef19e1557f03bed3ea9f16b037cbe2dc9";
const ADMIN_ROLE: &str = "0x498a9dae57f391d8efcc7bb3e7440ad6a25b1261044ef1b555c5484cb9f67659";
const REGISTRY: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const AUTHORITY: &str = "0x00000000000000000000000000000000000a11ce";
const TIMELOCK: &str = "0x0000000000000000000000000000000000003333";
const LEDGER: &str = "0x0000000000000000000000000000000000004444";

fn address(text: &str) -> Address {
    text.parse().unwrap()
}

type Stated = (Address, String, bool, String, String, Vec<String>);

fn stated(
    target: &str,
    subgraph: &str,
    declared: bool,
    collection: &str,
    filter: String,
    fields: &[&str],
) -> Stated {
    (
        address(target),
        subgraph.to_string(),
        declared,
        collection.to_string(),
        filter,
        fields.iter().map(|field| field.to_string()).collect(),
    )
}

#[test]
fn parses_each_emitted_request_as_the_query_its_kind_stated() {
    let observations: Vec<Observation> = serde_json::from_str(EMITTED).unwrap();
    let parsed: Vec<Stated> = observations
        .iter()
        .map(|observation| {
            (
                observation.target,
                observation.subgraph.clone(),
                observation.declared,
                observation.collection.clone(),
                observation.filter.clone(),
                observation.fields.clone(),
            )
        })
        .collect();
    assert_eq!(
        parsed,
        vec![
            stated(
                ROLE_TARGET,
                "",
                false,
                "roleGrants",
                format!("contract: \"{ROLE_TARGET}\", role: \"{ROLE}\""),
                &["account"]
            ),
            stated(
                ROLE_TARGET,
                "",
                false,
                "roleGrants",
                format!("contract: \"{ROLE_TARGET}\", role: \"{ADMIN_ROLE}\""),
                &["account"]
            ),
            stated(
                REGISTRY,
                "",
                false,
                "configBindings",
                format!("registry: \"{REGISTRY}\", authority: \"{AUTHORITY}\""),
                &["name"]
            ),
            stated(
                TIMELOCK,
                "",
                false,
                "timelockOperations",
                format!("contract: \"{TIMELOCK}\""),
                &["operationId", "salt"]
            ),
            stated(
                LEDGER,
                "ledger",
                true,
                "ledgerEntries",
                format!("ledger: \"{LEDGER}\""),
                &["entryId", "amount"]
            ),
        ]
    );
}

#[test]
fn every_emitted_request_has_its_own_key() {
    let observations: Vec<Observation> = serde_json::from_str(EMITTED).unwrap();
    let keys: BTreeSet<_> = observations
        .iter()
        .map(|observation| observation.key)
        .collect();
    assert_eq!(keys.len(), observations.len());
}

#[test]
fn asks_the_subgraph_each_emitted_request_names_for_its_collection_filter_and_fields() {
    const BLOCK: u64 = 100;
    let observations: Vec<Observation> = serde_json::from_str(EMITTED).unwrap();
    let mut server = Server::new();
    let mut ledger = Server::new();
    let _ledger_meta = ledger
        .mock("POST", "/")
        .match_body(Matcher::Regex("_meta".to_string()))
        .with_body(json!({ "data": { "_meta": { "block": { "number": BLOCK } } } }).to_string())
        .create();
    let own_asked_for_ledger = server
        .mock("POST", "/")
        .match_body(Matcher::Regex("ledgerEntries".to_string()))
        .expect(0)
        .create();
    let ledger_asked_for_others = ledger
        .mock("POST", "/")
        .match_body(Matcher::Regex(
            "roleGrants|configBindings|timelockOperations|contract\\(id: ".to_string(),
        ))
        .expect(0)
        .create();
    let _meta = server
        .mock("POST", "/")
        .match_body(Matcher::Regex("_meta".to_string()))
        .with_body(json!({ "data": { "_meta": { "block": { "number": BLOCK } } } }).to_string())
        .create();
    let _contracts = server
        .mock("POST", "/")
        .match_body(Matcher::Regex("contract\\(id: ".to_string()))
        .with_body(json!({ "data": { "contract": { "indexedFromCreation": true } } }).to_string())
        .create();
    let asked = [
        (
            "roleGrants",
            format!("contract: \"{ROLE_TARGET}\", role: \"{ROLE}\""),
            "account",
        ),
        (
            "roleGrants",
            format!("contract: \"{ROLE_TARGET}\", role: \"{ADMIN_ROLE}\""),
            "account",
        ),
        (
            "configBindings",
            format!("registry: \"{REGISTRY}\", authority: \"{AUTHORITY}\""),
            "name",
        ),
        (
            "timelockOperations",
            format!("contract: \"{TIMELOCK}\""),
            "operationId salt",
        ),
        (
            "ledgerEntries",
            format!("ledger: \"{LEDGER}\""),
            "entryId amount",
        ),
    ]
    .map(|(collection, filter, fields)| {
        let named = if collection == "ledgerEntries" { &mut ledger } else { &mut server };
        named
            .mock("POST", "/")
            .match_body(Matcher::Json(json!({
                "query": format!("{{ {collection}(where: {{ {filter} }}, block: {{ number: {BLOCK} }}, first: {PAGE}, orderBy: id, orderDirection: asc) {{ id {fields} }} }}")
            })))
            .with_body(json!({ "data": { collection: [] } }).to_string())
            .expect(1)
            .create()
    });

    let others = Others {
        urls: BTreeMap::from([("ledger".to_string(), ledger.url())]),
        rpc_url: String::new(),
        data_sources: Vec::new(),
    };
    snapshot(&server.url(), BLOCK, &observations, Some(&others)).unwrap();

    own_asked_for_ledger.assert();
    ledger_asked_for_others.assert();

    for mock in asked {
        mock.assert();
    }
}
