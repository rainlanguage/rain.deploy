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
const RECORDED: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const RECORDED_CHECKSUM: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const NEVER_RECORDED: &str = "0x19e7e376e7c213b7e7e7e46cc70a5dd086daff2a";
const ROLE: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";

/// The usage line as `main.rs` declares it.
fn usage() -> &'static str {
    let source = include_str!("../src/main.rs");
    let declared = &source[source.find("const USAGE: &str = \"").unwrap()..];
    declared.split('"').nth(1).unwrap()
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

fn run(args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_subgraph-snapshot"))
        .args(args)
        .output()
        .unwrap()
}

fn printed(output: &Output) -> Value {
    assert!(output.status.success());
    serde_json::from_slice(&output.stdout).unwrap()
}

#[test]
fn three_arguments_snapshot_the_own_deployment_alone() {
    let mut own = Server::new();
    let _meta = meta(&mut own);
    let observations = file("three-arguments-observations.json", "[]");
    let output = run(&[&own.url(), &BLOCK.to_string(), &observations]);
    assert_eq!(
        printed(&output),
        json!({ "block": BLOCK, "indexed": [], "sets": {}, "dataSources": {} })
    );
}

#[test]
fn five_arguments_read_the_emitted_sources_file_against_the_extension() {
    let mut own = Server::new();
    let mut extended = Server::new();
    let _own_meta = meta(&mut own);
    let _extended_meta = meta(&mut extended);
    let _recorded = respond(
        &mut extended,
        &format!("contract\\(id: \\\\\"{RECORDED}\\\\\""),
        json!({ "contract": { "firstIndexedBlock": "21000000", "indexedFromCreation": true } }),
    );
    let _never_recorded = respond(
        &mut extended,
        &format!("contract\\(id: \\\\\"{NEVER_RECORDED}\\\\\""),
        json!({ "contract": null }),
    );
    let _grants = respond(&mut extended, "roleGrants", json!({ "roleGrants": [] }));
    let observations = file(
        "five-arguments-observations.json",
        &json!([{ "target": RECORDED_CHECKSUM, "key": ROLE, "kind": "role-set" }]).to_string(),
    );
    let output = run(&[
        &own.url(),
        &BLOCK.to_string(),
        &observations,
        &extended.url(),
        SOURCES,
    ]);
    assert_eq!(
        printed(&output),
        json!({
            "block": BLOCK,
            "indexed": [RECORDED_CHECKSUM],
            "sets": {},
            "dataSources": {
                RECORDED_CHECKSUM: { "startBlock": 21000000, "indexedFromCreation": true }
            },
        })
    );
}

#[test]
fn four_arguments_are_refused_with_the_usage() {
    let own = Server::new();
    let observations = file("four-arguments-observations.json", "[]");
    let output = run(&[
        &own.url(),
        &BLOCK.to_string(),
        &observations,
        &own.url(),
    ]);
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert_eq!(
        String::from_utf8(output.stderr).unwrap(),
        format!("{}\n", usage())
    );
}
