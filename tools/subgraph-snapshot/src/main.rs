// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

//! `subgraph-snapshot <subgraph-url> <pinned-block> <observations.json>`
//! prints the `DECLARED_STATE_SUBGRAPH` file. `observations.json` is the list
//! `DeclaredStatePlanScript.writeSubgraphObservations` writes: `{"target",
//! "key", "kind"}`, `kind` the name of the resource kind that reads the set.

use std::process::ExitCode;

use subgraph_snapshot::{snapshot, Observation};

fn run(args: &[String]) -> Result<String, Box<dyn std::error::Error>> {
    let [url, block, observations] = args else {
        return Err(
            "usage: subgraph-snapshot <subgraph-url> <pinned-block> <observations.json>".into(),
        );
    };
    let block: u64 = block.parse()?;
    let observations: Vec<Observation> =
        serde_json::from_str(&std::fs::read_to_string(observations)?)?;
    Ok(serde_json::to_string_pretty(&snapshot(
        url,
        block,
        &observations,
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
