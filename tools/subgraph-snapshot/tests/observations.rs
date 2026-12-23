// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::BTreeSet;

use alloy_primitives::Address;
use mockito::{Matcher, Server};
use serde_json::json;
use subgraph_snapshot::{snapshot, Observation, PAGE};

/// `LibDeclaredState.subgraphObservationsJson`'s own output, which
/// `LibDeclaredStateSubgraphObservationsJsonTest` holds this file to.
const EMITTED: &str = include_str!("../../../test/fixture-subgraph/subgraph-sets.txt");

const ROLE_TARGET: &str = "0x0000000000000000000000000000000000001111";
const ROLE: &str = "0xf0887ba65ee2024ea881d91b74c2450ef19e1557f03bed3ea9f16b037cbe2dc9";
const REGISTRY: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const AUTHORITY: &str = "0x00000000000000000000000000000000000a11ce";
const TIMELOCK: &str = "0x0000000000000000000000000000000000003333";
const LEDGER: &str = "0x0000000000000000000000000000000000004444";

fn address(text: &str) -> Address {
    text.parse().unwrap()
}

type Stated = (Address, String, String, Vec<String>, bool);

fn stated(target: &str, collection: &str, filter: String, fields: &[&str], on: bool) -> Stated {
    (
        address(target),
        collection.to_string(),
        filter,
        fields.iter().map(|field| field.to_string()).collect(),
        on,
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
                observation.collection.clone(),
                observation.filter.clone(),
                observation.fields.clone(),
                observation.on_data_source,
            )
        })
        .collect();
    assert_eq!(
        parsed,
        vec![
            stated(
                ROLE_TARGET,
                "roleGrants",
                format!("contract: \"{ROLE_TARGET}\", role: \"{ROLE}\""),
                &["account"],
                true
            ),
            stated(
                REGISTRY,
                "configBindings",
                format!("registry: \"{REGISTRY}\", authority: \"{AUTHORITY}\""),
                &["name"],
                false
            ),
            stated(
                TIMELOCK,
                "timelockOperations",
                format!("contract: \"{TIMELOCK}\""),
                &["operationId", "salt"],
                true
            ),
            stated(
                LEDGER,
                "ledgerEntries",
                format!("ledger: \"{LEDGER}\""),
                &["entryId", "amount"],
                true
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
fn asks_the_subgraph_for_the_collection_filter_and_fields_of_each_emitted_request() {
    const BLOCK: u64 = 100;
    let observations: Vec<Observation> = serde_json::from_str(EMITTED).unwrap();
    let mut server = Server::new();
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
        server
            .mock("POST", "/")
            .match_body(Matcher::Json(json!({
                "query": format!("{{ {collection}(where: {{ {filter} }}, block: {{ number: {BLOCK} }}, first: {PAGE}, orderBy: id, orderDirection: asc) {{ id {fields} }} }}")
            })))
            .with_body(json!({ "data": { collection: [] } }).to_string())
            .expect(1)
            .create()
    });

    snapshot(&server.url(), BLOCK, &observations, None).unwrap();

    for mock in asked {
        mock.assert();
    }
}
