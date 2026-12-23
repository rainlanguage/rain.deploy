// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

//! `subgraph-snapshot <subgraph-url> <pinned-block> <observations.json>
//! [<extension-url> <sources.json>]` prints the `DECLARED_STATE_SUBGRAPH` file.
//! `observations.json` is the list `DeclaredStatePlanScript.writeSubgraphObservations`
//! writes: `{"target", "key", "collection", "filter", "fields", "onDataSource"}`,
//! the query each resource kind states for its set. `sources.json` is the list
//! `writeSubgraphDataSources` writes:
//! `{"target", "startBlock"}`, read from the deploy repo's own deployment at
//! `extension-url`. With an extension the chain's endpoint is read from
//! `ETH_RPC_URL`: the tool asks it whether each data source had code before
//! its declared start block.

use std::process::ExitCode;

use subgraph_snapshot::{snapshot, DataSource, Extension, Observation};

const RPC_URL_VAR: &str = "ETH_RPC_URL";

const USAGE: &str = "usage: subgraph-snapshot <subgraph-url> <pinned-block> <observations.json> [<extension-url> <sources.json>]";

fn run(args: &[String]) -> Result<String, Box<dyn std::error::Error>> {
    let (url, block, observations, extension) = match args {
        [url, block, observations] => (url, block, observations, None),
        [url, block, observations, extension_url, sources] => {
            let data_sources: Vec<DataSource> =
                serde_json::from_str(&std::fs::read_to_string(sources)?)?;
            (
                url,
                block,
                observations,
                Some(Extension {
                    url: extension_url.clone(),
                    rpc_url: std::env::var(RPC_URL_VAR)
                        .map_err(|_| format!("{RPC_URL_VAR} is required with an extension"))?,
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
        extension.as_ref(),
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
