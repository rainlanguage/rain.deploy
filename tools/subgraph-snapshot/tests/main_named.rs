// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::path::PathBuf;
use std::process::{Command, Output};

use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};

const BLOCK: u64 = 21000001;
const FIRST: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const FIRST_CHECKSUM: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const SECOND: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const SECOND_CHECKSUM: &str = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A";
const THIRD: &str = "0x2222222222222222222222222222222222222222";
const KEY: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const WORD_A: &str = "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const WORD_B: &str = "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const WORD_C: &str = "0xcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc";
const CONTRACT: &str = r"contract\(id:";

/// The name of the endpoint variable as `main.rs` declares it.
fn rpc_url_var() -> &'static str {
    let source = include_str!("../src/main.rs");
    let declared = &source[source.find("const RPC_URL_VAR: &str = \"").unwrap()..];
    declared.split('"').nth(1).unwrap()
}

fn answer_at(server: &mut Server, path: &str, text: &str, data: Value) -> Mock {
    server
        .mock("POST", path)
        .match_body(Matcher::Regex(text.to_string()))
        .with_body(json!({ "data": data }).to_string())
        .expect(1)
        .create()
}

fn answer(server: &mut Server, text: &str, data: Value) -> Mock {
    answer_at(server, "/", text, data)
}

fn never(server: &mut Server, text: &str) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Regex(text.to_string()))
        .expect(0)
        .create()
}

fn meta_at(server: &mut Server, path: &str) -> Mock {
    answer_at(
        server,
        path,
        "_meta",
        json!({ "_meta": { "block": { "number": BLOCK } } }),
    )
}

fn meta(server: &mut Server) -> Mock {
    meta_at(server, "/")
}

fn things(word: &str) -> Value {
    json!({ "things": [{ "id": "a", "value": word }] })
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

fn request(target: &str, subgraph: &str, declared: bool, filter: &str) -> Value {
    json!({
        "target": target,
        "key": KEY,
        "subgraph": subgraph,
        "declared": declared,
        "collection": "things",
        "filter": filter,
        "fields": ["value"],
    })
}

fn file(name: &str, contents: &Value) -> String {
    let path = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(name);
    std::fs::write(&path, contents.to_string()).unwrap();
    path.to_str().unwrap().to_string()
}

fn run(args: &[&str], rpc_url: &str) -> Output {
    Command::new(env!("CARGO_BIN_EXE_subgraph-snapshot"))
        .args(args)
        .env(rpc_url_var(), rpc_url)
        .output()
        .unwrap()
}

fn printed(output: &Output) -> Value {
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    serde_json::from_slice(&output.stdout).unwrap()
}

fn refusal(output: Output) -> String {
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    String::from_utf8(output.stderr).unwrap()
}

fn assert_all(mocks: &[Mock]) {
    for mock in mocks {
        mock.assert();
    }
}

#[test]
fn the_empty_named_url_and_a_named_url_each_reach_the_deployment_their_requests_are_read_from() {
    let mut own = Server::new();
    let mut repo = Server::new();
    let mut ledger = Server::new();
    let mut rpc = Server::new();
    let mocks = [
        meta(&mut own),
        answer(&mut own, "kind: 3", things(WORD_C)),
        answer(
            &mut own,
            &format!("{CONTRACT}.*{THIRD}"),
            json!({ "contract": { "indexedFromCreation": true } }),
        ),
        never(&mut own, "kind: 1"),
        never(&mut own, "kind: 2"),
        meta(&mut repo),
        answer(&mut repo, "kind: 1", things(WORD_A)),
        never(&mut repo, "kind: 2"),
        never(&mut repo, "kind: 3"),
        never(&mut repo, CONTRACT),
        meta(&mut ledger),
        answer(&mut ledger, "kind: 2", things(WORD_B)),
        never(&mut ledger, "kind: 1"),
        never(&mut ledger, "kind: 3"),
        never(&mut ledger, CONTRACT),
        code(&mut rpc, FIRST, "0x9", "0x"),
        code(&mut rpc, SECOND, "0x13", "0x6080"),
    ];
    let observations = file(
        "named-routing-observations.json",
        &json!([
            request(FIRST_CHECKSUM, "", true, "kind: 1"),
            request(SECOND_CHECKSUM, "ledger", true, "kind: 2"),
            request(THIRD, "", false, "kind: 3"),
        ]),
    );
    let sources = file(
        "named-routing-sources.json",
        &json!([
            { "target": FIRST_CHECKSUM, "startBlock": 10, "subgraph": "" },
            { "target": SECOND_CHECKSUM, "startBlock": 20, "subgraph": "ledger" },
        ]),
    );

    let output = run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &sources,
            &format!("={}", repo.url()),
            &format!("ledger={}", ledger.url()),
        ],
        &rpc.url(),
    );

    assert_eq!(
        printed(&output),
        json!({
            "block": BLOCK,
            "indexed": [THIRD],
            "sets": {
                FIRST_CHECKSUM: { KEY: [WORD_A] },
                SECOND_CHECKSUM: { KEY: [WORD_B] },
                THIRD: { KEY: [WORD_C] },
            },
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
    assert_all(&mocks);
}

#[test]
fn a_sources_file_with_no_named_url_snapshots_the_own_deployment() {
    let mut own = Server::new();
    let mut rpc = Server::new();
    let mocks = [meta(&mut own), code(&mut rpc, SECOND, "0x13", "0x")];
    let observations = file("named-four-arguments-observations.json", &json!([]));
    let sources = file(
        "named-four-arguments-sources.json",
        &json!([{ "target": SECOND_CHECKSUM, "startBlock": 20, "subgraph": "ledger" }]),
    );

    let output = run(
        &[&own.url(), &BLOCK.to_string(), &observations, &sources],
        &rpc.url(),
    );

    assert_eq!(
        printed(&output),
        json!({
            "block": BLOCK,
            "indexed": [],
            "sets": {},
            "dataSources": {},
            "subgraphs": {
                "ledger": {
                    SECOND_CHECKSUM: { "startBlock": 20, "indexedFromCreation": true },
                },
            },
        })
    );
    assert_all(&mocks);
}

#[test]
fn a_named_url_is_taken_whole_after_its_first_equals_sign() {
    let mut own = Server::new();
    let mut ledger = Server::new();
    let rpc = Server::new();
    let mocks = [
        meta(&mut own),
        meta_at(&mut ledger, "/key=value"),
        answer_at(&mut ledger, "/key=value", "kind: 2", things(WORD_B)),
    ];
    let observations = file(
        "named-equals-observations.json",
        &json!([request(SECOND_CHECKSUM, "ledger", true, "kind: 2")]),
    );
    let sources = file("named-equals-sources.json", &json!([]));

    let output = run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &sources,
            &format!("ledger={}/key=value", ledger.url()),
        ],
        &rpc.url(),
    );

    assert_eq!(
        printed(&output)["sets"],
        json!({ SECOND_CHECKSUM: { KEY: [WORD_B] } })
    );
    assert_all(&mocks);
}

#[test]
fn a_request_naming_a_subgraph_no_argument_gives_a_url_for_is_refused_naming_it() {
    let mut own = Server::new();
    let mut repo = Server::new();
    let rpc = Server::new();
    let mocks = [
        meta(&mut own),
        never(&mut own, "things"),
        meta(&mut repo),
        never(&mut repo, "things"),
    ];
    let observations = file(
        "named-unknown-observations.json",
        &json!([request(SECOND_CHECKSUM, "ledger", true, "kind: 2")]),
    );
    let sources = file("named-unknown-sources.json", &json!([]));

    let stderr = refusal(run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &sources,
            &format!("={}", repo.url()),
        ],
        &rpc.url(),
    ));

    assert!(stderr.contains("subgraph ledger"), "{stderr}");
    assert_all(&mocks);
}

#[test]
fn a_declared_unnamed_request_with_no_empty_named_argument_is_refused_naming_the_deploy_repo_s_deployment(
) {
    let mut own = Server::new();
    let mut ledger = Server::new();
    let rpc = Server::new();
    let mocks = [
        meta(&mut own),
        never(&mut own, "things"),
        never(&mut own, CONTRACT),
        meta(&mut ledger),
        never(&mut ledger, "things"),
    ];
    let observations = file(
        "named-unknown-empty-observations.json",
        &json!([request(FIRST_CHECKSUM, "", true, "kind: 1")]),
    );
    let sources = file("named-unknown-empty-sources.json", &json!([]));

    let stderr = refusal(run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &sources,
            &format!("ledger={}", ledger.url()),
        ],
        &rpc.url(),
    ));

    assert!(
        stderr.contains("the deploy repo's own deployment"),
        "{stderr}"
    );
    assert_all(&mocks);
}
