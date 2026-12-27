// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

use mockito::{Matcher, Mock, Server};
use serde_json::{json, Value};
use subgraph_snapshot::{snapshot, Error, Observation};

const BLOCK: u64 = 100;
const TARGET: &str = "0x82b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9";
const TARGET_CHECKSUM: &str = "0x82b7e6FDfD25EF64b013F98e8F2c1fC1D1872eC9";
const KEY: &str = "0x1111111111111111111111111111111111111111111111111111111111111111";
const WORD: &str = "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const ZERO_WORD: &str = "0x0000000000000000000000000000000000000000000000000000000000000000";

fn respond(server: &mut Server, text: &str, data: Value) -> Mock {
    server
        .mock("POST", "/")
        .match_body(Matcher::Regex(text.to_string()))
        .with_body(json!({ "data": data }).to_string())
        .create()
}

/// The snapshot of one request for the field `value` of `things`, the subgraph holding `entities`.
fn read(entities: Value) -> Result<Value, Error> {
    let mut own = Server::new();
    let _meta = respond(
        &mut own,
        "_meta",
        json!({ "_meta": { "block": { "number": BLOCK } } }),
    );
    let _contract = respond(
        &mut own,
        r"contract\(id:",
        json!({ "contract": { "indexedFromCreation": true } }),
    );
    let _things = respond(&mut own, "things", json!({ "things": entities }));
    snapshot(
        &own.url(),
        BLOCK,
        &[Observation {
            target: TARGET.parse().unwrap(),
            key: KEY.parse().unwrap(),
            subgraph: String::new(),
            declared: false,
            collection: "things".to_string(),
            filter: "kind: 1".to_string(),
            fields: vec!["value".to_string()],
        }],
        None,
    )
}

fn words(value: Value) -> Value {
    read(json!([{ "id": "a", "value": value }])).unwrap()["sets"][TARGET_CHECKSUM][KEY].clone()
}

fn refusal(value: Value) -> String {
    match read(json!([{ "id": "a", "value": value }])) {
        Err(Error::Shape(text)) => text,
        other => panic!("{other:?}"),
    }
}

#[test]
fn a_decimal_string_of_even_length_is_refused_quoting_it() {
    assert!(refusal(json!("1000")).contains("1000"));
}

#[test]
fn a_decimal_string_of_odd_length_is_refused_quoting_it() {
    assert!(refusal(json!("12345")).contains("12345"));
}

#[test]
fn hex_digits_without_the_prefix_are_refused_quoting_them() {
    assert!(refusal(json!("abcdef")).contains("abcdef"));
    let unprefixed_word = &WORD[2..];
    assert!(refusal(json!(unprefixed_word)).contains(unprefixed_word));
}

#[test]
fn an_empty_string_is_refused() {
    refusal(json!(""));
}

#[test]
fn a_json_number_is_refused() {
    refusal(json!(1000));
}

#[test]
fn a_json_bool_is_refused() {
    refusal(json!(true));
    refusal(json!(false));
}

#[test]
fn a_json_null_is_refused() {
    refusal(json!(null));
}

#[test]
fn a_value_over_32_bytes_is_refused_quoting_it() {
    let value = format!("0x{}", "ab".repeat(33));
    assert!(refusal(json!(value)).contains(&value));
}

#[test]
fn a_prefixed_value_with_half_a_byte_is_refused() {
    refusal(json!("0x123"));
}

#[test]
fn a_prefixed_value_that_is_not_hex_is_refused() {
    refusal(json!("0xzz"));
}

#[test]
fn a_32_byte_value_is_written_as_it_is() {
    assert_eq!(words(json!(WORD)), json!([WORD]));
}

#[test]
fn a_20_byte_value_is_left_padded_to_a_word() {
    assert_eq!(
        words(json!(TARGET)),
        json!(["0x00000000000000000000000082b7e6fdfd25ef64b013f98e8f2c1fc1d1872ec9"])
    );
}

#[test]
fn a_one_byte_value_is_left_padded_to_a_word() {
    assert_eq!(
        words(json!("0x01")),
        json!(["0x0000000000000000000000000000000000000000000000000000000000000001"])
    );
}

#[test]
fn an_empty_prefixed_value_is_the_zero_word() {
    assert_eq!(words(json!("0x")), json!([ZERO_WORD]));
}

#[test]
fn a_refused_value_in_a_later_entity_refuses_the_whole_snapshot() {
    let outcome = read(json!([{ "id": "a", "value": WORD }, { "id": "b", "value": "1000" }]));
    assert!(
        matches!(&outcome, Err(Error::Shape(text)) if text.contains("1000")),
        "{outcome:?}"
    );
}
