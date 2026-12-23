// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::path::PathBuf;
use std::process::{Command, Output};

use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};

const BLOCK: u64 = 21000001;
const SOURCES: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../test/fixture-subgraph/subgraph-sources.txt"
);
const OBSERVED: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const OBSERVED_CHECKSUM: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const UNOBSERVED: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const UNOBSERVED_CHECKSUM: &str = "0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A";
const ROLE: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const RPC_KEY: &str = "rpc-key";

/// The text of a string constant as `main.rs` declares it.
fn declared(constant: &str) -> &'static str {
    let source = include_str!("../src/main.rs");
    let declared = &source[source
        .find(&format!("const {constant}: &str = \""))
        .unwrap()..];
    declared.split('"').nth(1).unwrap()
}

fn usage() -> &'static str {
    declared("USAGE")
}

fn rpc_url_var() -> &'static str {
    declared("RPC_URL_VAR")
}

fn respond(server: &mut Server, text: &str, data: Value) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Regex(text.to_string()))
        .with_body(json!({ "data": data }).to_string())
        .create()
}

fn meta(server: &mut Server) -> Mock {
    respond(
        server,
        "_meta",
        json!({ "_meta": { "block": { "number": BLOCK } } }),
    )
}

fn file(name: &str, contents: &str) -> String {
    let path = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(name);
    std::fs::write(&path, contents).unwrap();
    path.to_str().unwrap().to_string()
}

/// The tool run with the endpoint variable set to `rpc_url`, or unset.
fn run(args: &[&str], rpc_url: Option<&str>) -> Output {
    let mut command = Command::new(env!("CARGO_BIN_EXE_subgraph-snapshot"));
    command.args(args).env_remove(rpc_url_var());
    if let Some(rpc_url) = rpc_url {
        command.env(rpc_url_var(), rpc_url);
    }
    command.output().unwrap()
}

fn printed(output: &Output) -> Value {
    assert!(output.status.success());
    serde_json::from_slice(&output.stdout).unwrap()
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

fn role_observation(name: &str) -> String {
    file(
        name,
        &json!([{ "target": OBSERVED_CHECKSUM, "key": ROLE, "collection": "roleGrants", "filter": format!("contract: \"{OBSERVED}\", role: \"{ROLE}\""), "fields": ["account"], "onDataSource": true }]).to_string(),
    )
}

#[test]
fn three_arguments_snapshot_the_own_deployment_alone_with_no_rpc_endpoint_variable() {
    let mut own = Server::new();
    let _meta = meta(&mut own);
    let observations = file("three-arguments-observations.json", "[]");
    let output = run(&[&own.url(), &BLOCK.to_string(), &observations], None);
    assert_eq!(
        printed(&output),
        json!({ "block": BLOCK, "indexed": [], "sets": {}, "dataSources": {} })
    );
}

#[test]
fn five_arguments_read_the_emitted_sources_file_against_the_extension_and_the_variable_s_endpoint()
{
    let mut own = Server::new();
    let mut extended = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own);
    let _extended_meta = meta(&mut extended);
    let _grants = respond(&mut extended, "roleGrants", json!({ "roleGrants": [] }));
    let asked = [
        code(&mut rpc, OBSERVED, "0x1406f3f", "0x"),
        code(&mut rpc, UNOBSERVED, "0x6", "0x6080"),
    ];
    let observations = role_observation("five-arguments-observations.json");
    let output = run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &extended.url(),
            SOURCES,
        ],
        Some(&rpc.url()),
    );
    assert_eq!(
        printed(&output),
        json!({
            "block": BLOCK,
            "indexed": [OBSERVED_CHECKSUM],
            "sets": {},
            "dataSources": {
                OBSERVED_CHECKSUM: { "startBlock": 21000000, "indexedFromCreation": true },
                UNOBSERVED_CHECKSUM: { "startBlock": 7, "indexedFromCreation": false },
            },
        })
    );
    for mock in asked.iter() {
        mock.assert();
    }
}

#[test]
fn an_extension_without_the_rpc_endpoint_variable_is_refused_naming_the_variable() {
    let own = Server::new();
    let extended = Server::new();
    let observations = file("no-rpc-variable-observations.json", "[]");
    let output = run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &extended.url(),
            SOURCES,
        ],
        None,
    );
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert!(String::from_utf8(output.stderr)
        .unwrap()
        .contains(rpc_url_var()));
}

#[test]
fn a_failing_rpc_endpoint_is_not_printed() {
    let mut own = Server::new();
    let mut extended = Server::new();
    let mut rpc = Server::new();
    let _own_meta = meta(&mut own);
    let _extended_meta = meta(&mut extended);
    let denied = rpc
        .mock("POST", format!("/v2/{RPC_KEY}").as_str())
        .with_status(401)
        .with_body("unauthorised")
        .expect(1)
        .create();
    let rpc_url = format!("{}/v2/{RPC_KEY}", rpc.url());
    let observations = role_observation("failing-rpc-observations.json");
    let output = run(
        &[
            &own.url(),
            &BLOCK.to_string(),
            &observations,
            &extended.url(),
            SOURCES,
        ],
        Some(&rpc_url),
    );
    denied.assert();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    let stderr = String::from_utf8(output.stderr).unwrap();
    for hidden in [rpc_url.as_str(), &rpc.host_with_port(), RPC_KEY] {
        assert!(!stderr.contains(hidden), "{stderr}");
    }
}

#[test]
fn four_arguments_are_refused_with_the_usage() {
    let own = Server::new();
    let observations = file("four-arguments-observations.json", "[]");
    let output = run(
        &[&own.url(), &BLOCK.to_string(), &observations, &own.url()],
        None,
    );
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert_eq!(
        String::from_utf8(output.stderr).unwrap(),
        format!("{}\n", usage())
    );
}

#[test]
fn an_observation_of_the_clone_initialisation_kind_is_refused_as_an_unknown_kind() {
    let mut own = Server::new();
    let never_asked = own.mock("POST", "/").expect(0).create();
    let observations = file(
        "clone-initialisation-observations.json",
        &json!([{ "target": OBSERVED_CHECKSUM, "key": ROLE, "kind": "clone-initialisation" }])
            .to_string(),
    );
    let output = run(&[&own.url(), &BLOCK.to_string(), &observations], None);
    never_asked.assert();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert!(String::from_utf8(output.stderr)
        .unwrap()
        .contains("unknown variant `clone-initialisation`"));
}
