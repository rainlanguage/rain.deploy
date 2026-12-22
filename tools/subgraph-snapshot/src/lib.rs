// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

use alloy_primitives::{Address, B256};
use serde::Deserialize;
use serde_json::{json, Value};

pub const PAGE: usize = 1000;

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
pub enum SetKind {
    #[serde(rename = "role-set")]
    Role,
    #[serde(rename = "timelock")]
    Timelock,
    #[serde(rename = "clone-initialisation")]
    Clone,
    #[serde(rename = "registry-binding")]
    Binding,
}

impl SetKind {
    /// Whether a declared data source carries the set: clone and binding sets come from factories and registries.
    fn on_data_source(self) -> bool {
        matches!(self, SetKind::Role | SetKind::Timelock)
    }
}

#[derive(Clone, Debug, Deserialize)]
pub struct Observation {
    pub target: Address,
    pub key: B256,
    pub kind: SetKind,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DataSource {
    pub target: Address,
    pub start_block: u64,
}

/// The consumer's own deployment, the contracts it was taught, and the chain's RPC endpoint.
#[derive(Clone, Debug)]
pub struct Extension {
    pub url: String,
    pub rpc_url: String,
    pub data_sources: Vec<DataSource>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Deployment {
    Own,
    Extension,
}

impl fmt::Display for Deployment {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Deployment::Own => write!(f, "rain.deploy subgraph"),
            Deployment::Extension => write!(f, "extension subgraph"),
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
        .map_err(|e| Error::Http(e.to_string()))?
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

fn clone_factories_indexed(url: &str, block: u64) -> Result<bool, Error> {
    let factories = all(
        url,
        block,
        "contracts",
        "kind: CLONE_FACTORY",
        "indexedFromCreation",
    )?;
    Ok(!factories.is_empty()
        && factories.iter().all(|factory| {
            factory.get("indexedFromCreation").and_then(Value::as_bool) == Some(true)
        }))
}

fn field(entity: &Value, pointer: &str) -> Result<B256, Error> {
    word(
        entity
            .pointer(pointer)
            .ok_or_else(|| Error::Shape(format!("entity without {pointer}")))?,
    )
}

fn set(url: &str, block: u64, observation: &Observation) -> Result<Vec<B256>, Error> {
    let target = hex(observation.target.as_slice());
    let key = hex(observation.key.as_slice());
    match observation.kind {
        SetKind::Role => all(
            url,
            block,
            "roleGrants",
            &format!("contract: \"{target}\", role: \"{key}\""),
            "account",
        )?
        .iter()
        .map(|grant| field(grant, "/account"))
        .collect(),
        SetKind::Timelock => {
            let mut hints = Vec::new();
            for operation in all(
                url,
                block,
                "timelockOperations",
                &format!("contract: \"{target}\""),
                "operationId salt",
            )? {
                hints.push(field(&operation, "/operationId")?);
                hints.push(field(&operation, "/salt")?);
            }
            Ok(hints)
        }
        SetKind::Clone => all(
            url,
            block,
            "clones",
            &format!("source: \"{target}\""),
            "clone { id }",
        )?
        .iter()
        .map(|clone| field(clone, "/clone/id"))
        .collect(),
        SetKind::Binding => {
            let authority = &key[key.len() - 40..];
            all(
                url,
                block,
                "configBindings",
                &format!("registry: \"{target}\", authority: \"0x{authority}\""),
                "name",
            )?
            .iter()
            .map(|binding| field(binding, "/name"))
            .collect()
        }
    }
}

/// The block a deployment's start handler recorded for a declared data source.
fn recorded_start(url: &str, block: u64, target: Address) -> Result<Option<u64>, Error> {
    let data = query(
        url,
        &format!(
            "{{ contract(id: \"{}\", block: {{ number: {block} }}) {{ firstIndexedBlock }} }}",
            hex(target.as_slice())
        ),
    )?;
    let Some(contract) = data.get("contract").filter(|contract| !contract.is_null()) else {
        return Ok(None);
    };
    contract
        .get("firstIndexedBlock")
        .and_then(Value::as_str)
        .ok_or_else(|| shape("contract without firstIndexedBlock"))?
        .parse()
        .map(Some)
        .map_err(|e: std::num::ParseIntError| Error::Shape(e.to_string()))
}

/// The endpoint's address carries a key, so a failure never quotes it or any text the endpoint returned.
fn rpc_failure(error: ureq::Error) -> Error {
    Error::Rpc(match error {
        ureq::Error::Status(status, _) => format!("status {status}"),
        ureq::Error::Transport(transport) => transport.kind().to_string(),
    })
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
        .map_err(rpc_failure)?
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

fn at_or_past(deployment: Deployment, url: &str, block: u64) -> Result<(), Error> {
    let indexed = indexed_block(url)?;
    if indexed < block {
        return Err(Error::Behind {
            deployment,
            indexed,
            pinned: block,
        });
    }
    Ok(())
}

/// The file `LibDeclaredState` reads at `DECLARED_STATE_SUBGRAPH`. A target is
/// `indexed` only when every set observed on it is indexed from creation. The
/// role and timelock sets of a declared data source are read from the
/// extension, and are from creation when the chain holds no code at the
/// address before the block the extension started from; every other set is read
/// from rain.deploy's own deployment.
pub fn snapshot(
    url: &str,
    block: u64,
    observations: &[Observation],
    extension: Option<&Extension>,
) -> Result<Value, Error> {
    at_or_past(Deployment::Own, url, block)?;
    let mut declared: BTreeMap<Address, bool> = BTreeMap::new();
    let mut data_sources: BTreeMap<String, Value> = BTreeMap::new();
    if let Some(extension) = extension {
        at_or_past(Deployment::Extension, &extension.url, block)?;
        for source in &extension.data_sources {
            let Some(start_block) = recorded_start(&extension.url, block, source.target)? else {
                declared.insert(source.target, false);
                continue;
            };
            let from_creation = !has_code_before(&extension.rpc_url, source.target, start_block)?;
            declared.insert(
                source.target,
                from_creation && start_block == source.start_block,
            );
            data_sources.insert(
                source.target.to_checksum(None),
                json!({
                    "startBlock": start_block,
                    "indexedFromCreation": from_creation,
                }),
            );
        }
    }
    let mut verdicts: BTreeMap<Address, bool> = BTreeMap::new();
    let mut sets: BTreeMap<String, BTreeMap<String, Vec<String>>> = BTreeMap::new();
    for observation in observations {
        let on_extension = extension
            .filter(|_| observation.kind.on_data_source())
            .and_then(|extension| {
                declared
                    .get(&observation.target)
                    .map(|complete| (extension.url.as_str(), *complete))
            });
        let (source, from_creation) = match on_extension {
            Some(routed) => routed,
            None => (
                url,
                match observation.kind {
                    SetKind::Clone => clone_factories_indexed(url, block)?,
                    _ => contract_indexed(url, block, observation.target)?,
                },
            ),
        };
        let verdict = verdicts.entry(observation.target).or_insert(true);
        *verdict = *verdict && from_creation;
        let hints = set(source, block, observation)?;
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
    }))
}
