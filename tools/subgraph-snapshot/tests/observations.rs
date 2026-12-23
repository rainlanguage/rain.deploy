// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use alloy_primitives::{keccak256, Address, B256};
use subgraph_snapshot::{Observation, SetKind};

/// `LibDeclaredState.subgraphObservationsJson`'s own output, which
/// `LibDeclaredStateSubgraphObservationsJsonTest` holds this file to.
const EMITTED: &str = include_str!("../../../test/fixture-subgraph/subgraph-sets.txt");

const ROLE_TARGET: &str = "0x0000000000000000000000000000000000001111";
const REGISTRY: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const AUTHORITY: &str = "0x00000000000000000000000000000000000A11cE";
const TIMELOCK: &str = "0x0000000000000000000000000000000000003333";

fn address(text: &str) -> Address {
    text.parse().unwrap()
}

#[test]
fn parses_each_emitted_set_as_the_kind_that_reads_it() {
    let observations: Vec<Observation> = serde_json::from_str(EMITTED).unwrap();
    let parsed: Vec<(Address, B256, SetKind)> = observations
        .iter()
        .map(|observation| (observation.target, observation.key, observation.kind))
        .collect();
    assert_eq!(
        parsed,
        vec![
            (address(ROLE_TARGET), keccak256("MINTER"), SetKind::Role),
            (
                address(REGISTRY),
                B256::left_padding_from(address(AUTHORITY).as_slice()),
                SetKind::Binding
            ),
            (address(TIMELOCK), keccak256("pending"), SetKind::Timelock),
        ]
    );
}
