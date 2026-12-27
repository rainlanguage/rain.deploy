// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

use alloy_primitives::{Address, B256};
use serde::Deserialize;
use serde_json::{json, Value};

pub const PAGE: usize = 1000;

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Observation {
    pub target: Address,
    pub key: B256,
    pub subgraph: String,
    pub declared: bool,
    pub collection: String,
    pub filter: String,
    pub fields: Vec<String>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DataSource {
    pub target: Address,
    pub start_block: u64,
    pub subgraph: String,
}

/// The subgraphs' URLs by name, the empty name being the deploy repo's own deployment of rain.deploy's code, the
/// chain's RPC endpoint, and the declared data sources.
#[derive(Clone, Debug)]
pub struct Others {
    pub urls: BTreeMap<String, String>,
    pub rpc_url: String,
    pub data_sources: Vec<DataSource>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Deployment {
    Own,
    Named(String),
}

impl fmt::Display for Deployment {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Deployment::Own => write!(f, "rain.deploy subgraph"),
            Deployment::Named(name) if name.is_empty() => write!(f, "deploy repo's own subgraph"),
            Deployment::Named(name) => write!(f, "subgraph {name}"),
        }
    }
}

#[derive(Debug)]
pub enum Error {
    Http(String),
    Graph(Value),
    Shape(String),
    Rpc(String),
    Behind {
        deployment: Deployment,
        indexed: u64,
        pinned: u64,
    },
    UnknownSubgraph(String),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Http(e) => write!(f, "subgraph request failed: {e}"),
            Error::Graph(errors) => write!(f, "subgraph returned errors: {errors}"),
            Error::Shape(e) => write!(f, "unexpected subgraph response: {e}"),
            Error::Rpc(e) => write!(f, "chain request failed: {e}"),
            Error::Behind {
                deployment,
                indexed,
                pinned,
            } => {
                write!(
                    f,
                    "{deployment} indexed to block {indexed}, behind pinned block {pinned}"
                )
            }
            Error::UnknownSubgraph(name) if name.is_empty() => {
                write!(f, "no URL was given for the deploy repo's own deployment")
            }
            Error::UnknownSubgraph(name) => write!(f, "no URL was given for subgraph {name}"),
        }
    }
}

impl std::error::Error for Error {}

fn shape(what: &str) -> Error {
    Error::Shape(what.to_string())
}

fn query(url: &str, query: &str) -> Result<Value, Error> {
    let response: Value = ureq::post(url)
        .send_json(json!({ "query": query }))
        .map_err(|e| Error::Http(failure(e)))?
        .into_json()
        .map_err(|e| Error::Http(e.to_string()))?;
    if let Some(errors) = response.get("errors") {
        return Err(Error::Graph(errors.clone()));
    }
    response
        .get("data")
        .cloned()
        .ok_or_else(|| shape("no data"))
}

fn hex(bytes: &[u8]) -> String {
    format!("0x{}", alloy_primitives::hex::encode(bytes))
}

fn word(value: &Value) -> Result<B256, Error> {
    let text = value
        .as_str()
        .ok_or_else(|| shape("bytes field not a string"))?;
    // graph-node writes only `Bytes` with the prefix, and the decoder would read a decimal `BigInt` as hex.
    if !text.starts_with("0x") {
        return Err(Error::Shape(format!("{text} is not 0x-prefixed bytes")));
    }
    let bytes = alloy_primitives::hex::decode(text).map_err(|e| Error::Shape(e.to_string()))?;
    if bytes.len() > 32 {
        return Err(Error::Shape(format!("{text} is longer than 32 bytes")));
    }
    Ok(B256::left_padding_from(&bytes))
}

/// Every entity of `collection` matching `filter` at `block`, paged by `id_gt`.
fn all(
    url: &str,
    block: u64,
    collection: &str,
    filter: &str,
    fields: &str,
) -> Result<Vec<Value>, Error> {
    let mut entities = Vec::new();
    let mut last: Option<String> = None;
    loop {
        let after = last
            .as_ref()
            .map(|id| format!(", id_gt: \"{id}\""))
            .unwrap_or_default();
        let data = query(
            url,
            &format!(
                "{{ {collection}(where: {{ {filter}{after} }}, block: {{ number: {block} }}, first: {PAGE}, orderBy: id, orderDirection: asc) {{ id {fields} }} }}"
            ),
        )?;
        let page = data
            .get(collection)
            .and_then(Value::as_array)
            .ok_or_else(|| Error::Shape(format!("no {collection}")))?;
        let full = page.len() == PAGE;
        if let Some(entity) = page.last() {
            let id = entity
                .get("id")
                .and_then(Value::as_str)
                .ok_or_else(|| shape("entity without id"))?;
            last = Some(id.to_string());
        }
        entities.extend(page.iter().cloned());
        if !full {
            return Ok(entities);
        }
    }
}

fn indexed_block(url: &str) -> Result<u64, Error> {
    query(url, "{ _meta { block { number } } }")?
        .pointer("/_meta/block/number")
        .and_then(Value::as_u64)
        .ok_or_else(|| shape("no _meta.block.number"))
}

fn contract_indexed(url: &str, block: u64, target: Address) -> Result<bool, Error> {
    let data = query(
        url,
        &format!(
            "{{ contract(id: \"{}\", block: {{ number: {block} }}) {{ indexedFromCreation }} }}",
            hex(target.as_slice())
        ),
    )?;
    Ok(data
        .pointer("/contract/indexedFromCreation")
        .and_then(Value::as_bool)
        .unwrap_or(false))
}

fn field(entity: &Value, pointer: &str) -> Result<B256, Error> {
    word(
        entity
            .pointer(pointer)
            .ok_or_else(|| Error::Shape(format!("entity without {pointer}")))?,
    )
}

fn set(url: &str, block: u64, observation: &Observation) -> Result<Vec<B256>, Error> {
    let mut words = Vec::new();
    for entity in all(
        url,
        block,
        &observation.collection,
        &observation.filter,
        &observation.fields.join(" "),
    )? {
        for name in &observation.fields {
            words.push(field(&entity, &format!("/{name}"))?);
        }
    }
    Ok(words)
}

/// A URL can carry a key, so a failure never quotes it or any text the endpoint returned.
fn failure(error: ureq::Error) -> String {
    match error {
        ureq::Error::Status(status, _) => format!("status {status}"),
        ureq::Error::Transport(transport) => transport.kind().to_string(),
    }
}

/// Whether `target` has code at the end of `block`.
fn has_code_at(rpc_url: &str, target: Address, block: u64) -> Result<bool, Error> {
    let response: Value = ureq::post(rpc_url)
        .send_json(json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "eth_getCode",
            "params": [hex(target.as_slice()), format!("0x{block:x}")],
        }))
        .map_err(|e| Error::Rpc(failure(e)))?
        .into_json()
        .map_err(|_| Error::Rpc("unreadable response".to_string()))?;
    if let Some(error) = response.get("error").filter(|error| !error.is_null()) {
        return Err(Error::Rpc(
            match error.get("code").and_then(Value::as_i64) {
                Some(code) => format!("error code {code}"),
                None => "error without a code".to_string(),
            },
        ));
    }
    let code = response
        .get("result")
        .and_then(Value::as_str)
        .ok_or_else(|| Error::Rpc("no result".to_string()))?;
    Ok(code != "0x")
}

/// Whether `target` had code before `block`. Nothing precedes block 0.
fn has_code_before(rpc_url: &str, target: Address, block: u64) -> Result<bool, Error> {
    match block.checked_sub(1) {
        Some(previous) => has_code_at(rpc_url, target, previous),
        None => Ok(false),
    }
}

fn naming(deployment: &Deployment, error: Error) -> Error {
    match error {
        Error::Http(text) => Error::Http(format!("{deployment}: {text}")),
        other => other,
    }
}

fn at_or_past(deployment: Deployment, url: &str, block: u64) -> Result<(), Error> {
    let indexed = indexed_block(url).map_err(|e| naming(&deployment, e))?;
    if indexed < block {
        return Err(Error::Behind {
            deployment,
            indexed,
            pinned: block,
        });
    }
    Ok(())
}

/// The file `LibDeclaredState` reads at `DECLARED_STATE_SUBGRAPH`. A set
/// whose request names a subgraph is read from the URL given under that
/// name, and an unnamed `declared` one from the URL given under the empty
/// name, the deploy repo's own deployment of rain.deploy's code; neither
/// adds to `indexed`. Any other set is read from rain.deploy's own
/// deployment, and its target is `indexed` only when that deployment indexes
/// it from creation. A declared data source is from creation when the chain
/// holds no code at the address before the declared start block; an unnamed
/// one is written under `dataSources` by target, a named one under
/// `subgraphs` by name then target.
pub fn snapshot(
    url: &str,
    block: u64,
    observations: &[Observation],
    others: Option<&Others>,
) -> Result<Value, Error> {
    at_or_past(Deployment::Own, url, block)?;
    let mut data_sources: BTreeMap<String, Value> = BTreeMap::new();
    let mut subgraphs: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();
    if let Some(others) = others {
        for (name, named_url) in &others.urls {
            at_or_past(Deployment::Named(name.clone()), named_url, block)?;
        }
        for source in &others.data_sources {
            let from_creation =
                !has_code_before(&others.rpc_url, source.target, source.start_block)?;
            let entry = json!({
                "startBlock": source.start_block,
                "indexedFromCreation": from_creation,
            });
            if source.subgraph.is_empty() {
                data_sources.insert(source.target.to_checksum(None), entry);
            } else {
                subgraphs
                    .entry(source.subgraph.clone())
                    .or_default()
                    .insert(source.target.to_checksum(None), entry);
            }
        }
    }
    let mut verdicts: BTreeMap<Address, bool> = BTreeMap::new();
    let mut sets: BTreeMap<String, BTreeMap<String, Vec<String>>> = BTreeMap::new();
    for observation in observations {
        let (deployment, source) = if observation.subgraph.is_empty() && !observation.declared {
            let from_creation = contract_indexed(url, block, observation.target)
                .map_err(|e| naming(&Deployment::Own, e))?;
            let verdict = verdicts.entry(observation.target).or_insert(true);
            *verdict = *verdict && from_creation;
            (Deployment::Own, url)
        } else {
            (
                Deployment::Named(observation.subgraph.clone()),
                others
                    .and_then(|others| others.urls.get(&observation.subgraph))
                    .map(String::as_str)
                    .ok_or_else(|| Error::UnknownSubgraph(observation.subgraph.clone()))?,
            )
        };
        let hints = set(source, block, observation).map_err(|e| naming(&deployment, e))?;
        if hints.is_empty() {
            continue;
        }
        sets.entry(observation.target.to_checksum(None))
            .or_default()
            .insert(
                observation.key.to_string(),
                hints.iter().map(B256::to_string).collect(),
            );
    }
    let indexed: BTreeSet<String> = verdicts
        .into_iter()
        .filter(|(_, verdict)| *verdict)
        .map(|(target, _)| target.to_checksum(None))
        .collect();
    Ok(json!({
        "block": block,
        "indexed": indexed,
        "sets": sets,
        "dataSources": data_sources,
        "subgraphs": subgraphs,
    }))
}
