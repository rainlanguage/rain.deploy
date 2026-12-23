// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};
use subgraph_snapshot::{snapshot, DataSource, Deployment, Error, Observation, Others};

const BLOCK: u64 = 21000001;
const FIRST: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const FIRST_CHECKSUM: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const SECOND: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const SECOND_CHECKSUM: &str = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A";
const KEY_A: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const KEY_B: &str = "0x2222222222222222222222222222222222222222222222222222222222222222";
const WORD_A: &str = "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const WORD_B: &str = "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const THINGS: &str = "things";
const CONTRACT: &str = r"contract\(id:";
const META: &str = "_meta";

fn answer(server: &mut Server, text: &str, data: Value) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Regex(text.to_string()))
        .with_body(json!({ "data": data }).to_string())
        .expect(1)
        .create()
}

fn never(server: &mut Server, text: &str) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Regex(text.to_string()))
        .expect(0)
        .create()
}

fn meta(server: &mut Server, block: u64) -> Mock {
    answer(
        server,
        META,
        json!({ "_meta": { "block": { "number": block } } }),
    )
}

fn things(word: &str) -> Value {
    json!({ "things": [{ "id": "a", "value": word }] })
}

fn from_creation(server: &mut Server, target: &str, indexed: bool) -> Mock {
    answer(
        server,
        &format!("{CONTRACT}.*{target}"),
        json!({ "contract": { "indexedFromCreation": indexed } }),
    )
}

fn request(target: &str, key: &str, subgraph: &str, declared: bool, filter: &str) -> Observation {
    Observation {
        target: target.parse().unwrap(),
        key: key.parse().unwrap(),
        subgraph: subgraph.to_string(),
        declared,
        collection: THINGS.to_string(),
        filter: filter.to_string(),
        fields: vec!["value".to_string()],
    }
}

fn others(urls: &[(&str, String)]) -> Others {
    Others {
        urls: urls
            .iter()
            .map(|(name, url)| (name.to_string(), url.clone()))
            .collect(),
        rpc_url: String::new(),
        data_sources: Vec::new(),
    }
}

fn assert_all(mocks: &[Mock]) {
    for mock in mocks {
        mock.assert();
    }
}

/// One request over the first argument's deployment, the empty-named one and `ledger`, in that order: only
/// `answering` holds the set, and only the first argument's is asked whether it indexes the target.
fn assert_read_from(subgraph: &str, declared: bool, answering: usize) {
    let mut servers = [Server::new(), Server::new(), Server::new()];
    let mut mocks = Vec::new();
    for (index, server) in servers.iter_mut().enumerate() {
        mocks.push(meta(server, BLOCK));
        mocks.push(if index == answering {
            answer(server, THINGS, things(WORD_A))
        } else {
            never(server, THINGS)
        });
        mocks.push(if index == 0 && answering == 0 {
            from_creation(server, FIRST, true)
        } else {
            never(server, CONTRACT)
        });
    }
    let given = others(&[("", servers[1].url()), ("ledger", servers[2].url())]);

    let out = snapshot(
        &servers[0].url(),
        BLOCK,
        &[request(FIRST, KEY_A, subgraph, declared, "kind: 1")],
        Some(&given),
    )
    .unwrap();

    assert_eq!(out["sets"], json!({ FIRST_CHECKSUM: { KEY_A: [WORD_A] } }));
    assert_all(&mocks);
}

#[test]
fn a_named_request_is_read_from_the_url_given_under_its_name() {
    assert_read_from("ledger", true, 2);
}

#[test]
fn a_named_request_that_is_not_declared_is_read_from_the_url_given_under_its_name() {
    assert_read_from("ledger", false, 2);
}

#[test]
fn an_unnamed_declared_request_is_read_from_the_url_given_under_the_empty_name() {
    assert_read_from("", true, 1);
}

#[test]
fn an_unnamed_request_that_is_not_declared_is_read_from_the_first_argument_s_url() {
    assert_read_from("", false, 0);
}

/// The refusal of one request whose subgraph has no URL among `given`, no deployment being asked for the set.
fn assert_unknown(subgraph: &str, given: &[&str]) {
    let mut own = Server::new();
    let mut named = Server::new();
    let mut mocks = vec![
        meta(&mut own, BLOCK),
        never(&mut own, THINGS),
        never(&mut own, CONTRACT),
        never(&mut named, THINGS),
        never(&mut named, CONTRACT),
    ];
    if !given.is_empty() {
        mocks.push(meta(&mut named, BLOCK));
    }
    let urls: Vec<(&str, String)> = given.iter().map(|name| (*name, named.url())).collect();

    let error = snapshot(
        &own.url(),
        BLOCK,
        &[request(FIRST, KEY_A, subgraph, true, "kind: 1")],
        Some(&others(&urls)),
    )
    .unwrap_err();

    assert!(
        matches!(&error, Error::UnknownSubgraph(name) if name == subgraph),
        "{error:?}"
    );
    assert_all(&mocks);
}

#[test]
fn a_named_request_with_no_url_under_its_name_is_refused_carrying_the_name() {
    assert_unknown("ledger", &[""]);
}

#[test]
fn an_unnamed_declared_request_with_no_url_under_the_empty_name_is_refused_carrying_the_empty_name()
{
    assert_unknown("", &["ledger"]);
}

#[test]
fn a_request_with_no_named_url_given_at_all_is_refused_carrying_its_name() {
    assert_unknown("ledger", &[]);
    assert_unknown("", &[]);
}

#[test]
fn a_named_or_declared_request_without_others_is_refused_carrying_its_name() {
    for subgraph in ["ledger", ""] {
        let mut own = Server::new();
        let mocks = [
            meta(&mut own, BLOCK),
            never(&mut own, THINGS),
            never(&mut own, CONTRACT),
        ];

        let error = snapshot(
            &own.url(),
            BLOCK,
            &[request(FIRST, KEY_A, subgraph, true, "kind: 1")],
            None,
        )
        .unwrap_err();

        assert!(
            matches!(&error, Error::UnknownSubgraph(name) if name == subgraph),
            "{error:?}"
        );
        assert_all(&mocks);
    }
}

#[test]
fn an_unknown_subgraph_refusal_says_whose_url_is_missing() {
    assert!(Error::UnknownSubgraph("ledger".to_string())
        .to_string()
        .contains("subgraph ledger"));
    assert!(Error::UnknownSubgraph(String::new())
        .to_string()
        .contains("the deploy repo's own deployment"));
}

/// The refusal of a run with no request, the first argument's deployment at `BLOCK` and each named one at its block.
fn behind(named: &[(&str, u64)]) -> Error {
    let mut own = Server::new();
    let _own_meta = meta(&mut own, BLOCK);
    let mut servers = Vec::new();
    let mut metas = Vec::new();
    let mut urls = Vec::new();
    for (name, block) in named {
        let mut server = Server::new();
        metas.push(meta(&mut server, *block));
        urls.push((*name, server.url()));
        servers.push(server);
    }
    snapshot(&own.url(), BLOCK, &[], Some(&others(&urls))).unwrap_err()
}

#[test]
fn a_named_subgraph_behind_the_pinned_block_is_refused_naming_it_though_no_request_names_it() {
    let error = behind(&[("", BLOCK), ("ledger", BLOCK - 1)]);
    assert!(
        matches!(
            &error,
            Error::Behind { deployment: Deployment::Named(name), indexed, pinned }
                if name == "ledger" && *indexed == BLOCK - 1 && *pinned == BLOCK
        ),
        "{error:?}"
    );
}

#[test]
fn the_empty_named_deployment_behind_the_pinned_block_is_refused_naming_it_though_no_request_is_declared(
) {
    let error = behind(&[("", BLOCK - 1), ("ledger", BLOCK)]);
    assert!(
        matches!(
            &error,
            Error::Behind { deployment: Deployment::Named(name), indexed, pinned }
                if name.is_empty() && *indexed == BLOCK - 1 && *pinned == BLOCK
        ),
        "{error:?}"
    );
}

#[test]
fn every_named_subgraph_at_or_past_the_pinned_block_is_accepted() {
    let mut own = Server::new();
    let mut repo = Server::new();
    let mut ledger = Server::new();
    let mocks = [
        meta(&mut own, BLOCK),
        meta(&mut repo, BLOCK),
        meta(&mut ledger, BLOCK + 1),
        answer(
            &mut ledger,
            &format!("{THINGS}.*number: {BLOCK} "),
            things(WORD_A),
        ),
    ];
    let given = others(&[("", repo.url()), ("ledger", ledger.url())]);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[request(FIRST, KEY_A, "ledger", true, "kind: 1")],
        Some(&given),
    )
    .unwrap();

    assert_eq!(out["block"], json!(BLOCK));
    assert_eq!(out["sets"], json!({ FIRST_CHECKSUM: { KEY_A: [WORD_A] } }));
    assert_all(&mocks);
}

#[test]
fn the_own_deployment_is_checked_against_the_pinned_block_before_any_named_subgraph_is_asked() {
    let mut own = Server::new();
    let mut repo = Server::new();
    let mut ledger = Server::new();
    let mocks = [
        meta(&mut own, BLOCK - 1),
        never(&mut repo, META),
        never(&mut ledger, META),
    ];
    let given = others(&[("", repo.url()), ("ledger", ledger.url())]);

    let error = snapshot(&own.url(), BLOCK, &[], Some(&given)).unwrap_err();

    assert!(
        matches!(
            &error,
            Error::Behind { deployment: Deployment::Own, indexed, pinned }
                if *indexed == BLOCK - 1 && *pinned == BLOCK
        ),
        "{error:?}"
    );
    assert_all(&mocks);
}

#[test]
fn two_named_subgraphs_each_answer_only_their_own_requests() {
    let mut own = Server::new();
    let mut ledger = Server::new();
    let mut registry = Server::new();
    let mocks = [
        meta(&mut own, BLOCK),
        never(&mut own, THINGS),
        never(&mut own, CONTRACT),
        meta(&mut ledger, BLOCK),
        answer(&mut ledger, "kind: 1", things(WORD_A)),
        never(&mut ledger, "kind: 2"),
        never(&mut ledger, CONTRACT),
        meta(&mut registry, BLOCK),
        answer(&mut registry, "kind: 2", things(WORD_B)),
        never(&mut registry, "kind: 1"),
        never(&mut registry, CONTRACT),
    ];
    let given = others(&[("ledger", ledger.url()), ("registry", registry.url())]);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            request(FIRST, KEY_A, "ledger", true, "kind: 1"),
            request(FIRST, KEY_B, "registry", true, "kind: 2"),
        ],
        Some(&given),
    )
    .unwrap();

    assert_eq!(
        out["sets"],
        json!({ FIRST_CHECKSUM: { KEY_A: [WORD_A], KEY_B: [WORD_B] } })
    );
    assert_all(&mocks);
}

#[test]
fn a_named_or_declared_request_leaves_its_target_out_of_indexed_and_no_server_is_asked_whether_it_indexes_it(
) {
    let mut own = Server::new();
    let mut repo = Server::new();
    let mut ledger = Server::new();
    let mocks = [
        meta(&mut own, BLOCK),
        never(&mut own, THINGS),
        never(&mut own, CONTRACT),
        meta(&mut repo, BLOCK),
        answer(&mut repo, "kind: 1", things(WORD_A)),
        never(&mut repo, CONTRACT),
        meta(&mut ledger, BLOCK),
        answer(&mut ledger, "kind: 2", things(WORD_B)),
        never(&mut ledger, CONTRACT),
    ];
    let given = others(&[("", repo.url()), ("ledger", ledger.url())]);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            request(FIRST, KEY_A, "", true, "kind: 1"),
            request(FIRST, KEY_B, "ledger", true, "kind: 2"),
        ],
        Some(&given),
    )
    .unwrap();

    assert_eq!(out["indexed"], json!([]));
    assert_eq!(
        out["sets"],
        json!({ FIRST_CHECKSUM: { KEY_A: [WORD_A], KEY_B: [WORD_B] } })
    );
    assert_all(&mocks);
}

/// `indexed` of a run where `FIRST` has one request read from the first argument's URL, answering `own_indexes`,
/// and one named request, and `SECOND` has a named request alone.
fn indexed_with_named_requests_beside(own_indexes: bool) -> Value {
    let mut own = Server::new();
    let mut ledger = Server::new();
    let mocks = [
        meta(&mut own, BLOCK),
        from_creation(&mut own, FIRST, own_indexes),
        never(&mut own, &format!("{CONTRACT}.*{SECOND}")),
        answer(&mut own, "kind: 1", things(WORD_A)),
        meta(&mut ledger, BLOCK),
        answer(&mut ledger, "kind: 2", things(WORD_B)),
        answer(&mut ledger, "kind: 3", things(WORD_B)),
        never(&mut ledger, CONTRACT),
    ];
    let given = others(&[("ledger", ledger.url())]);

    let out = snapshot(
        &own.url(),
        BLOCK,
        &[
            request(FIRST, KEY_A, "", false, "kind: 1"),
            request(FIRST, KEY_B, "ledger", true, "kind: 2"),
            request(SECOND, KEY_A, "ledger", true, "kind: 3"),
        ],
        Some(&given),
    )
    .unwrap();

    assert_all(&mocks);
    out["indexed"].clone()
}

#[test]
fn a_target_is_indexed_through_its_request_read_from_the_first_argument_s_url_alone() {
    assert_eq!(
        indexed_with_named_requests_beside(true),
        json!([FIRST_CHECKSUM])
    );
}

#[test]
fn a_named_request_does_not_index_a_target_the_first_argument_s_deployment_does_not_index() {
    assert_eq!(indexed_with_named_requests_beside(false), json!([]));
}

fn code(rpc: &mut Server, target: &str, block: &str, code: &str) -> Mock {
    rpc.mock("POST", "/")
        .match_body(Matcher::PartialJson(json!({
            "method": "eth_getCode",
            "params": [target, block],
        })))
        .with_body(json!({ "jsonrpc": "2.0", "id": 1, "result": code }).to_string())
        .expect(1)
        .create()
}

fn source(target: &str, start_block: u64, subgraph: &str) -> DataSource {
    DataSource {
        target: target.parse().unwrap(),
        start_block,
        subgraph: subgraph.to_string(),
    }
}

/// The file of a run with no request over `data_sources`, the chain answering each `(target, block, code)`.
fn written(data_sources: Vec<DataSource>, chain: &[(&str, &str, &str)]) -> Value {
    let mut own = Server::new();
    let mut rpc = Server::new();
    let _meta = meta(&mut own, BLOCK);
    let asked: Vec<Mock> = chain
        .iter()
        .map(|(target, block, deployed)| code(&mut rpc, target, block, deployed))
        .collect();
    let given = Others {
        urls: Default::default(),
        rpc_url: rpc.url(),
        data_sources,
    };

    let out = snapshot(&own.url(), BLOCK, &[], Some(&given)).unwrap();

    assert_all(&asked);
    out
}

#[test]
fn an_unnamed_data_source_is_written_under_data_sources_and_a_named_one_under_its_subgraph_in_the_same_entry_shape(
) {
    let out = written(
        vec![source(FIRST, 10, ""), source(SECOND, 20, "ledger")],
        &[(FIRST, "0x9", "0x"), (SECOND, "0x13", "0x6080")],
    );
    assert_eq!(
        out,
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {
                FIRST_CHECKSUM: { "startBlock": 10, "indexedFromCreation": true },
            },
            "subgraphs": {
                "ledger": {
                    SECOND_CHECKSUM: { "startBlock": 20, "indexedFromCreation": false },
                },
            },
        })
    );
}

#[test]
fn a_named_data_source_with_no_code_before_its_start_block_is_from_creation() {
    let out = written(
        vec![source(SECOND, 20, "ledger")],
        &[(SECOND, "0x13", "0x")],
    );
    assert_eq!(
        out["subgraphs"],
        json!({ "ledger": { SECOND_CHECKSUM: { "startBlock": 20, "indexedFromCreation": true } } })
    );
}

#[test]
fn both_keys_are_written_whichever_kind_of_data_source_is_declared() {
    let unnamed = written(vec![source(FIRST, 10, "")], &[(FIRST, "0x9", "0x")]);
    assert_eq!(unnamed["subgraphs"], json!({}));
    assert_eq!(
        unnamed["dataSources"],
        json!({ FIRST_CHECKSUM: { "startBlock": 10, "indexedFromCreation": true } })
    );

    let named = written(vec![source(FIRST, 10, "ledger")], &[(FIRST, "0x9", "0x")]);
    assert_eq!(named["dataSources"], json!({}));
    assert_eq!(
        named["subgraphs"],
        json!({ "ledger": { FIRST_CHECKSUM: { "startBlock": 10, "indexedFromCreation": true } } })
    );
}

#[test]
fn both_keys_are_written_empty_with_no_data_source() {
    let empty = json!({
        "block": BLOCK,
        "indexed": [],
        "sets": {},
        "dataSources": {},
        "subgraphs": {},
    });
    assert_eq!(written(Vec::new(), &[]), empty);

    let mut own = Server::new();
    let _meta = meta(&mut own, BLOCK);
    assert_eq!(snapshot(&own.url(), BLOCK, &[], None).unwrap(), empty);
}

#[test]
fn one_target_declared_under_several_subgraphs_is_written_under_each_with_its_own_start_block() {
    let out = written(
        vec![
            source(FIRST, 10, ""),
            source(FIRST, 20, "ledger"),
            source(FIRST, 30, "registry"),
            source(SECOND, 40, "ledger"),
        ],
        &[
            (FIRST, "0x9", "0x"),
            (FIRST, "0x13", "0x6080"),
            (FIRST, "0x1d", "0x6080"),
            (SECOND, "0x27", "0x"),
        ],
    );
    assert_eq!(
        out["dataSources"],
        json!({ FIRST_CHECKSUM: { "startBlock": 10, "indexedFromCreation": true } })
    );
    assert_eq!(
        out["subgraphs"],
        json!({
            "ledger": {
                FIRST_CHECKSUM: { "startBlock": 20, "indexedFromCreation": false },
                SECOND_CHECKSUM: { "startBlock": 40, "indexedFromCreation": true },
            },
            "registry": {
                FIRST_CHECKSUM: { "startBlock": 30, "indexedFromCreation": false },
            },
        })
    );
}
