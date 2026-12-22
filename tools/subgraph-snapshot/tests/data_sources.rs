// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use alloy_primitives::Address;
use subgraph_snapshot::DataSource;

/// `LibDeclaredState.subgraphDataSourcesJson`'s own output, which
/// `LibDeclaredStateSubgraphDataSourcesJsonTest` holds this file to.
const EMITTED: &str = include_str!("../../../test/fixture-subgraph/subgraph-sources.txt");

fn address(text: &str) -> Address {
    text.parse().unwrap()
}

#[test]
fn parses_each_emitted_data_source_with_its_start_block() {
    let data_sources: Vec<DataSource> = serde_json::from_str(EMITTED).unwrap();
    let parsed: Vec<(Address, u64)> = data_sources
        .iter()
        .map(|source| (source.target, source.start_block))
        .collect();
    assert_eq!(
        parsed,
        vec![
            (
                address("0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9"),
                21000000
            ),
            (address("0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A"), 7),
        ]
    );
}
