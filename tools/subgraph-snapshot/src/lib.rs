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

#[derive(Clone, Debug, Deserialize)]
pub struct Observation {
    pub target: Address,
    pub key: B256,
    pub kind: SetKind,
}

#[derive(Debug)]
pub enum Error {
    Http(String),
    Graph(Value),
    Shape(String),
    Behind { indexed: u64, pinned: u64 },
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Http(e) => write!(f, "subgraph request failed: {e}"),
            Error::Graph(errors) => write!(f, "subgraph returned errors: {errors}"),
            Error::Shape(e) => write!(f, "unexpected subgraph response: {e}"),
            Error::Behind { indexed, pinned } => {
                write!(
                    f,
                    "subgraph indexed to block {indexed}, behind pinned block {pinned}"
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

/// The file `LibDeclaredState` reads at `DECLARED_STATE_SUBGRAPH`. A target is
/// `indexed` only when every set observed on it is indexed from creation.
pub fn snapshot(url: &str, block: u64, observations: &[Observation]) -> Result<Value, Error> {
    let indexed = indexed_block(url)?;
    if indexed < block {
        return Err(Error::Behind {
            indexed,
            pinned: block,
        });
    }
    let mut verdicts: BTreeMap<Address, bool> = BTreeMap::new();
    let mut sets: BTreeMap<String, BTreeMap<String, Vec<String>>> = BTreeMap::new();
    for observation in observations {
        let from_creation = match observation.kind {
            SetKind::Clone => clone_factories_indexed(url, block)?,
            _ => contract_indexed(url, block, observation.target)?,
        };
        let verdict = verdicts.entry(observation.target).or_insert(true);
        *verdict = *verdict && from_creation;
        let hints = set(url, block, observation)?;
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
    Ok(json!({ "block": block, "indexed": indexed, "sets": sets }))
}
