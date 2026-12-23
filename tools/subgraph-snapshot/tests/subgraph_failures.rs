// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::process::Command;

use mockito::{Matcher, Mock, Server, ServerGuard};
use serde_json::{json, Value};
use subgraph_snapshot::{snapshot, Deployment, Error, Observation, Others};

const BLOCK: u64 = 100;
const TARGET: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const KEY: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const LEDGER: &str = "ledger";
const URL_KEY: &str = "subgraph-key";
const SAID: &str = "endpoint-said-this";
const QUERIES: [&str; 3] = ["_meta", r"contract\(id:", "things"];
const META: usize = 0;
const CONTRACT: usize = 1;
const SET: usize = 2;

#[derive(Clone, Copy)]
enum Fault {
    Status500(usize),
    Unreadable(usize),
    Unreachable,
}

struct Scenario {
    _servers: [ServerGuard; 3],
    broken: Option<Mock>,
    _answered: Vec<Mock>,
    urls: [String; 3],
    hidden: Vec<String>,
}

fn deployments() -> [Deployment; 3] {
    [
        Deployment::Own,
        Deployment::Named(String::new()),
        Deployment::Named(LEDGER.to_string()),
    ]
}

fn path() -> String {
    format!("/api/{URL_KEY}/subgraphs/things")
}

fn url(host: &str) -> String {
    format!("http://{host}{}", path())
}

fn answers() -> [Value; 3] {
    [
        json!({ "data": { "_meta": { "block": { "number": BLOCK } } } }),
        json!({ "data": { "contract": { "indexedFromCreation": true } } }),
        json!({ "data": { "things": [] } }),
    ]
}

/// The three deployments, each answering every query at a URL holding a key, but for the `fault` of `failing`.
fn scenario(failing: &Deployment, fault: Fault) -> Scenario {
    let mut servers = [Server::new(), Server::new(), Server::new()];
    let mut urls = [String::new(), String::new(), String::new()];
    let mut hidden = vec![URL_KEY.to_string(), SAID.to_string()];
    let mut broken = None;
    let mut answered = Vec::new();
    for (index, deployment) in deployments().iter().enumerate() {
        let server = &mut servers[index];
        urls[index] = url(&server.host_with_port());
        hidden.push(server.host_with_port());
        if deployment == failing && matches!(fault, Fault::Unreachable) {
            let closed = std::net::TcpListener::bind("127.0.0.1:0")
                .unwrap()
                .local_addr()
                .unwrap()
                .to_string();
            urls[index] = url(&closed);
            hidden.push(closed);
        }
        hidden.push(urls[index].clone());
        for (asked, answer) in answers().iter().enumerate() {
            let mock = server
                .mock("POST", path().as_str())
                .match_body(Matcher::Regex(QUERIES[asked].to_string()));
            let status = match fault {
                Fault::Status500(at) if deployment == failing && at == asked => Some(500),
                Fault::Unreadable(at) if deployment == failing && at == asked => Some(200),
                _ => None,
            };
            match status {
                Some(status) => {
                    broken = Some(mock.with_status(status).with_body(SAID).expect(1).create())
                }
                None => answered.push(mock.with_body(answer.to_string()).create()),
            }
        }
    }
    Scenario {
        _servers: servers,
        broken,
        _answered: answered,
        urls,
        hidden,
    }
}

fn request_read_from(deployment: &Deployment) -> (&str, bool) {
    match deployment {
        Deployment::Own => ("", false),
        Deployment::Named(name) => (name, true),
    }
}

fn failure(failing: &Deployment, fault: Fault) -> (Error, Scenario) {
    let scenario = scenario(failing, fault);
    let (subgraph, declared) = request_read_from(failing);
    let given = Others {
        urls: BTreeMap::from([
            (String::new(), scenario.urls[1].clone()),
            (LEDGER.to_string(), scenario.urls[2].clone()),
        ]),
        rpc_url: String::new(),
        data_sources: Vec::new(),
    };
    let error = snapshot(
        &scenario.urls[0],
        BLOCK,
        &[Observation {
            target: TARGET.parse().unwrap(),
            key: KEY.parse().unwrap(),
            subgraph: subgraph.to_string(),
            declared,
            collection: "things".to_string(),
            filter: "kind: 1".to_string(),
            fields: vec!["value".to_string()],
        }],
        Some(&given),
    )
    .unwrap_err();
    (error, scenario)
}

fn assert_names_only(text: &str, failing: &Deployment) {
    for deployment in deployments() {
        assert_eq!(
            text.contains(&deployment.to_string()),
            &deployment == failing,
            "{text}"
        );
    }
}

fn assert_hides(text: &str, hidden: &[String]) {
    for secret in hidden {
        assert!(!text.contains(secret.as_str()), "{text}");
    }
}

fn assert_http_failure_names_the_deployment_and_hides_every_url(
    failing: &Deployment,
    fault: Fault,
) {
    let (error, scenario) = failure(failing, fault);
    if let Some(broken) = &scenario.broken {
        broken.assert();
    }
    let Error::Http(text) = &error else {
        panic!("{error:?}")
    };
    assert_names_only(text, failing);
    if matches!(fault, Fault::Status500(_)) {
        assert!(text.contains("500"), "{text}");
    }
    for rendered in [error.to_string(), format!("{error:?}")] {
        assert_hides(&rendered, &scenario.hidden);
    }
}

#[test]
fn a_status_500_from_the_first_argument_s_deployment_names_it_and_quotes_no_url() {
    for asked in [META, CONTRACT, SET] {
        assert_http_failure_names_the_deployment_and_hides_every_url(
            &Deployment::Own,
            Fault::Status500(asked),
        );
    }
}

#[test]
fn a_status_500_from_the_empty_named_deployment_names_it_and_quotes_no_url() {
    for asked in [META, SET] {
        assert_http_failure_names_the_deployment_and_hides_every_url(
            &Deployment::Named(String::new()),
            Fault::Status500(asked),
        );
    }
}

#[test]
fn a_status_500_from_a_named_subgraph_names_it_and_quotes_no_url() {
    for asked in [META, SET] {
        assert_http_failure_names_the_deployment_and_hides_every_url(
            &Deployment::Named(LEDGER.to_string()),
            Fault::Status500(asked),
        );
    }
}

#[test]
fn an_unreachable_deployment_is_named_and_no_url_is_quoted() {
    for failing in deployments() {
        assert_http_failure_names_the_deployment_and_hides_every_url(&failing, Fault::Unreachable);
    }
}

#[test]
fn an_answer_that_is_not_json_names_its_deployment_and_quotes_neither_a_url_nor_the_answer() {
    for failing in deployments() {
        for asked in [META, SET] {
            assert_http_failure_names_the_deployment_and_hides_every_url(
                &failing,
                Fault::Unreadable(asked),
            );
        }
    }
}

/// The name of the endpoint variable as `main.rs` declares it.
fn rpc_url_var() -> &'static str {
    let source = include_str!("../src/main.rs");
    let declared = &source[source.find("const RPC_URL_VAR: &str = \"").unwrap()..];
    declared.split('"').nth(1).unwrap()
}

fn file(name: &str, contents: &Value) -> String {
    let path = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(name);
    std::fs::write(&path, contents.to_string()).unwrap();
    path.to_str().unwrap().to_string()
}

/// What the tool prints to stderr when run over `scenario` with one request read from `failing`.
fn stderr_of(name: &str, failing: &Deployment, scenario: &Scenario) -> String {
    let (subgraph, declared) = request_read_from(failing);
    let observations = file(
        &format!("failures-{name}-observations.json"),
        &json!([{
            "target": TARGET,
            "key": KEY,
            "subgraph": subgraph,
            "declared": declared,
            "collection": "things",
            "filter": "kind: 1",
            "fields": ["value"],
        }]),
    );
    let sources = file(&format!("failures-{name}-sources.json"), &json!([]));
    let output = Command::new(env!("CARGO_BIN_EXE_subgraph-snapshot"))
        .args([
            &scenario.urls[0],
            &BLOCK.to_string(),
            &observations,
            &sources,
            &format!("={}", scenario.urls[1]),
            &format!("{LEDGER}={}", scenario.urls[2]),
        ])
        .env(rpc_url_var(), "http://127.0.0.1:1")
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    String::from_utf8(output.stderr).unwrap()
}

fn assert_stderr_names_the_deployment_and_holds_no_url(name: &str, fault: Fault) {
    for (index, failing) in deployments().iter().enumerate() {
        let scenario = scenario(failing, fault);
        let stderr = stderr_of(&format!("{name}-{index}"), failing, &scenario);
        if let Some(broken) = &scenario.broken {
            broken.assert();
        }
        assert_names_only(&stderr, failing);
        assert_hides(&stderr, &scenario.hidden);
        assert!(!stderr.contains("http"), "{stderr}");
    }
}

#[test]
fn the_tool_s_stderr_names_a_deployment_answering_status_500_and_holds_no_url() {
    assert_stderr_names_the_deployment_and_holds_no_url("status-meta", Fault::Status500(META));
    assert_stderr_names_the_deployment_and_holds_no_url("status-set", Fault::Status500(SET));
}

#[test]
fn the_tool_s_stderr_names_an_unreachable_deployment_and_holds_no_url() {
    assert_stderr_names_the_deployment_and_holds_no_url("unreachable", Fault::Unreachable);
}
