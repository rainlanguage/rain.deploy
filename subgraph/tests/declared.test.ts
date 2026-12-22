// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import {
  afterEach,
  assert,
  clearStore,
  dataSourceMock,
  describe,
  newMockEvent,
  test,
} from "matchstick-as";
import { Address, BigInt, Bytes, ethereum } from "@graphprotocol/graph-ts";
import {
  CallExecuted,
  CallSalt,
  CallScheduled,
  Cancelled,
  RoleGranted,
  RoleRevoked,
} from "../generated/templates/Watched/Watched";
import {
  handleCallExecuted,
  handleCallSalt,
  handleCallScheduled,
  handleCancelled,
  handleRoleGranted,
  handleRoleRevoked,
  handleStart,
} from "../src/declared";

const DECLARED = "0x00000000000000000000000000000000000000a1";
const ACCOUNT = "0x00000000000000000000000000000000000000d1";
const ROLE =
  "0x1111111111111111111111111111111111111111111111111111111111111111";
const OP =
  "0x2222222222222222222222222222222222222222222222222222222222222222";
const SALT =
  "0x3333333333333333333333333333333333333333333333333333333333333333";
const ZERO =
  "0x0000000000000000000000000000000000000000000000000000000000000000";
const ROLE_ID = DECLARED.concat(ROLE.slice(2)).concat(ACCOUNT.slice(2));
const OP_ID = DECLARED.concat(OP.slice(2));

function log(block: i32, params: Array<ethereum.EventParam>): ethereum.Event {
  let event = newMockEvent();
  event.address = Address.fromString(DECLARED);
  event.block.number = BigInt.fromI32(block);
  event.parameters = params;
  return event;
}

function addr(name: string, value: string): ethereum.EventParam {
  return new ethereum.EventParam(name, ethereum.Value.fromAddress(Address.fromString(value)));
}

function word(name: string, value: string): ethereum.EventParam {
  return new ethereum.EventParam(name, ethereum.Value.fromFixedBytes(Bytes.fromHexString(value)));
}

function uint(name: string, value: i32): ethereum.EventParam {
  return new ethereum.EventParam(name, ethereum.Value.fromI32(value));
}

function bytes(name: string, value: string): ethereum.EventParam {
  return new ethereum.EventParam(name, ethereum.Value.fromBytes(Bytes.fromHexString(value)));
}

function roleParams(): Array<ethereum.EventParam> {
  return [word("role", ROLE), addr("account", ACCOUNT), addr("sender", ACCOUNT)];
}

function schedule(block: i32): void {
  handleCallScheduled(
    changetype<CallScheduled>(
      log(block, [
        word("id", OP),
        uint("index", 0),
        addr("target", ACCOUNT),
        uint("value", 0),
        bytes("data", "0x"),
        word("predecessor", ZERO),
        uint("delay", 0),
      ]),
    ),
  );
}

describe("A declared data source's handlers", () => {
  afterEach(() => {
    clearStore();
  });

  test("a grant then a revoke leave the account in the role's set", () => {
    handleRoleGranted(changetype<RoleGranted>(log(10, roleParams())));
    assert.entityCount("RoleGrant", 1);
    assert.fieldEquals("RoleGrant", ROLE_ID, "granted", "true");
    assert.fieldEquals("RoleGrant", ROLE_ID, "firstGrantedAtBlock", "10");
    handleRoleRevoked(changetype<RoleRevoked>(log(20, roleParams())));
    assert.entityCount("RoleGrant", 1);
    assert.fieldEquals("RoleGrant", ROLE_ID, "granted", "false");
    assert.fieldEquals("RoleGrant", ROLE_ID, "changedAtBlock", "20");
  });

  test("a scheduled operation takes its salt and stays in the set once executed", () => {
    schedule(10);
    assert.fieldEquals("TimelockOperation", OP_ID, "status", "PENDING");
    assert.fieldEquals("TimelockOperation", OP_ID, "salt", ZERO);
    handleCallSalt(changetype<CallSalt>(log(10, [word("id", OP), word("salt", SALT)])));
    assert.fieldEquals("TimelockOperation", OP_ID, "salt", SALT);
    handleCallExecuted(
      changetype<CallExecuted>(
        log(20, [
          word("id", OP),
          uint("index", 0),
          addr("target", ACCOUNT),
          uint("value", 0),
          bytes("data", "0x"),
        ]),
      ),
    );
    assert.entityCount("TimelockOperation", 1);
    assert.fieldEquals("TimelockOperation", OP_ID, "status", "EXECUTED");
    assert.fieldEquals("TimelockOperation", OP_ID, "changedAtBlock", "20");
  });

  test("a cancelled operation stays in the set", () => {
    schedule(10);
    handleCancelled(changetype<Cancelled>(log(20, [word("id", OP)])));
    assert.fieldEquals("TimelockOperation", OP_ID, "status", "CANCELLED");
    assert.fieldEquals("TimelockOperation", OP_ID, "scheduledAtBlock", "10");
  });
});

describe("A declared data source's start", () => {
  afterEach(() => {
    clearStore();
    dataSourceMock.resetValues();
  });

  test("records the data source's address as watched from the start block", () => {
    dataSourceMock.setAddress(DECLARED);
    let block = newMockEvent().block;
    block.number = BigInt.fromI32(50);
    handleStart(block);
    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", DECLARED, "kind", "WATCHED");
    assert.fieldEquals("Contract", DECLARED, "firstIndexedBlock", "50");
    assert.fieldEquals("Contract", DECLARED, "indexedFromCreation", "false");
  });
});
