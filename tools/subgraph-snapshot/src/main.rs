// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

//! `subgraph-snapshot <subgraph-url> <pinned-block> <observations.json>
//! [<sources.json> <name>=<url>...]` prints the `DECLARED_STATE_SUBGRAPH` file.
//! `observations.json` is the list `DeclaredStatePlanScript.writeSubgraphObservations`
//! writes: `{"target", "key", "subgraph", "declared", "collection", "filter",
//! "fields"}`, the query each resource kind states for its set, the name of
//! the subgraph it asks, empty for rain.deploy's subgraph code, and whether a
//! declared data source's deployment answers it. Each `<name>=<url>` gives
//! the URL of a subgraph a request names, and `=<url>` is the deploy repo's
//! own deployment of rain.deploy's subgraph code; an unnamed request that is
//! not `declared` is read from rain.deploy's own at `subgraph-url`.
//! `sources.json` is the list `writeSubgraphDataSources` writes:
//! `{"target", "startBlock", "subgraph"}`. With `sources.json` the chain's endpoint is
//! read from `ETH_RPC_URL`: the tool asks it whether each data source had
//! code before its declared start block.

use std::collections::BTreeMap;
use std::process::ExitCode;

use subgraph_snapshot::{snapshot, DataSource, Observation, Others};

const RPC_URL_VAR: &str = "ETH_RPC_URL";

const USAGE: &str = "usage: subgraph-snapshot <subgraph-url> <pinned-block> <observations.json> [<sources.json> <name>=<url>...]";

fn run(args: &[String]) -> Result<String, Box<dyn std::error::Error>> {
    let (url, block, observations, others) = match args {
        [url, block, observations] => (url, block, observations, None),
        [url, block, observations, sources, named @ ..] => {
            let mut urls = BTreeMap::new();
            for argument in named {
                let (name, named_url) = argument.split_once('=').ok_or(USAGE)?;
                urls.insert(name.to_string(), named_url.to_string());
            }
            let data_sources: Vec<DataSource> =
                serde_json::from_str(&std::fs::read_to_string(sources)?)?;
            (
                url,
                block,
                observations,
                Some(Others {
                    urls,
                    rpc_url: std::env::var(RPC_URL_VAR)
                        .map_err(|_| format!("{RPC_URL_VAR} is required with sources.json"))?,
                    data_sources,
                }),
            )
        }
        _ => return Err(USAGE.into()),
    };
    let block: u64 = block.parse()?;
    let observations: Vec<Observation> =
        serde_json::from_str(&std::fs::read_to_string(observations)?)?;
    Ok(serde_json::to_string_pretty(&snapshot(
        url,
        block,
        &observations,
        others.as_ref(),
    )?)?)
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(out) => {
            println!("{out}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
