// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import {
  afterEach,
  assert,
  clearStore,
  createMockedFunction,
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
  NewBeaconProxy,
  NewClone,
  NewClone1,
  NewRegistryBeaconProxy,
} from "../generated/CloneFactory_0_2_5/CloneFactory";
import { Register } from "../generated/ConfigRegistryV5/ConfigRegistryV5";
import {
  handleCallExecuted,
  handleCallSalt,
  handleCallScheduled,
  handleCancelled,
  handleRoleGranted,
  handleRoleRevoked,
} from "../src/watched";
import {
  handleNewBeaconProxy,
  handleNewClone,
  handleNewCloneSalted,
  handleNewRegistryBeaconProxy,
} from "../src/clonefactory";
import { handleConfigRegistryV5Register } from "../src/configregistry";

const WATCHED = "0x00000000000000000000000000000000000000a1";
const FACTORY = "0x00000000000000000000000000000000000000f1";
const SOURCE = "0x00000000000000000000000000000000000000b1";
const CLONE = "0x00000000000000000000000000000000000000c1";
const REGISTRY = "0x00000000000000000000000000000000000000e1";
const AUTHORITY = "0x00000000000000000000000000000000000000e2";
const ACCOUNT = "0x00000000000000000000000000000000000000d1";
const ROLE =
  "0x1111111111111111111111111111111111111111111111111111111111111111";
const OP =
  "0x2222222222222222222222222222222222222222222222222222222222222222";
const SALT =
  "0x3333333333333333333333333333333333333333333333333333333333333333";
const ZERO =
  "0x0000000000000000000000000000000000000000000000000000000000000000";
const NAME =
  "0x4444444444444444444444444444444444444444444444444444444444444444";
/** `keccak256("address")`, from `cast keccak address`. */
const ADDRESS_HASH =
  "0x421683f821a0574472445355be6d2b769119e8515f8376a1d7878523dfdecf7b";

function log(contract: string, block: i32, params: Array<ethereum.EventParam>): ethereum.Event {
  let event = newMockEvent();
  event.address = Address.fromString(contract);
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

function grant(granted: boolean, block: i32): void {
  let params = [word("role", ROLE), addr("account", ACCOUNT), addr("sender", ACCOUNT)];
  if (granted) {
    handleRoleGranted(changetype<RoleGranted>(log(WATCHED, block, params)));
  } else {
    handleRoleRevoked(changetype<RoleRevoked>(log(WATCHED, block, params)));
  }
}

function schedule(block: i32, index: i32): void {
  handleCallScheduled(
    changetype<CallScheduled>(
      log(WATCHED, block, [
        word("id", OP),
        uint("index", index),
        addr("target", ACCOUNT),
        uint("value", 0),
        bytes("data", "0x"),
        word("predecessor", ZERO),
        uint("delay", 0),
      ]),
    ),
  );
}

const ROLE_ID = WATCHED.concat(ROLE.slice(2)).concat(ACCOUNT.slice(2));
const OP_ID = WATCHED.concat(OP.slice(2));

describe("Role grants", () => {
  afterEach(() => {
    clearStore();
  });

  test("a granted account stays in the set after it is revoked", () => {
    grant(true, 10);
    assert.entityCount("RoleGrant", 1);
    assert.fieldEquals("RoleGrant", ROLE_ID, "granted", "true");
    assert.fieldEquals("RoleGrant", ROLE_ID, "firstGrantedAtBlock", "10");
    grant(false, 20);
    assert.entityCount("RoleGrant", 1);
    assert.fieldEquals("RoleGrant", ROLE_ID, "granted", "false");
    assert.fieldEquals("RoleGrant", ROLE_ID, "firstGrantedAtBlock", "10");
    assert.fieldEquals("RoleGrant", ROLE_ID, "changedAtBlock", "20");
  });

  test("a regrant keeps the first grant block", () => {
    grant(true, 10);
    grant(false, 20);
    grant(true, 30);
    assert.fieldEquals("RoleGrant", ROLE_ID, "granted", "true");
    assert.fieldEquals("RoleGrant", ROLE_ID, "firstGrantedAtBlock", "10");
  });

  test("a revoke of a never-granted account adds nothing", () => {
    grant(false, 10);
    assert.entityCount("RoleGrant", 0);
  });
});

describe("Timelock operations", () => {
  afterEach(() => {
    clearStore();
  });

  test("a batch schedules one operation with a zero salt", () => {
    schedule(10, 0);
    schedule(10, 1);
    assert.entityCount("TimelockOperation", 1);
    assert.fieldEquals("TimelockOperation", OP_ID, "salt", ZERO);
    assert.fieldEquals("TimelockOperation", OP_ID, "status", "PENDING");
  });

  test("CallSalt sets the salt", () => {
    schedule(10, 0);
    handleCallSalt(changetype<CallSalt>(log(WATCHED, 10, [word("id", OP), word("salt", SALT)])));
    assert.fieldEquals("TimelockOperation", OP_ID, "salt", SALT);
  });

  test("an executed operation stays in the set", () => {
    schedule(10, 0);
    handleCallExecuted(
      changetype<CallExecuted>(
        log(WATCHED, 20, [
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
    schedule(10, 0);
    handleCancelled(changetype<Cancelled>(log(WATCHED, 20, [word("id", OP)])));
    assert.fieldEquals("TimelockOperation", OP_ID, "status", "CANCELLED");
    assert.fieldEquals("TimelockOperation", OP_ID, "scheduledAtBlock", "10");
  });
});

describe("Contract rows from watched events", () => {
  afterEach(() => {
    clearStore();
  });

  test("a grant on a contract with no row creates one without a data source", () => {
    grant(true, 10);
    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", WATCHED, "kind", "WATCHED");
    assert.fieldEquals("Contract", WATCHED, "firstIndexedBlock", "10");
    assert.fieldEquals("Contract", WATCHED, "indexedFromCreation", "false");
    assert.dataSourceCount("Watched", 0);
  });

  test("a scheduled call on a contract with no row creates one without a data source", () => {
    schedule(10, 0);
    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", WATCHED, "kind", "WATCHED");
    assert.fieldEquals("Contract", WATCHED, "firstIndexedBlock", "10");
    assert.fieldEquals("Contract", WATCHED, "indexedFromCreation", "false");
    assert.dataSourceCount("Watched", 0);
  });

  test("a later event at a later block leaves the first indexed block unchanged", () => {
    grant(true, 10);
    schedule(20, 0);
    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", WATCHED, "firstIndexedBlock", "10");
    assert.fieldEquals("Contract", WATCHED, "indexedFromCreation", "false");
  });

  test("a grant on a clone watched from creation leaves its row unchanged", () => {
    handleNewClone(
      changetype<NewClone>(
        log(FACTORY, 10, [addr("sender", ACCOUNT), addr("implementation", SOURCE), addr("clone", CLONE)]),
      ),
    );
    handleRoleGranted(
      changetype<RoleGranted>(
        log(CLONE, 20, [word("role", ROLE), addr("account", ACCOUNT), addr("sender", ACCOUNT)]),
      ),
    );
    assert.entityCount("RoleGrant", 1);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.fieldEquals("Contract", CLONE, "firstIndexedBlock", "10");
  });

  test("a revoke of a never-granted account on a contract with no row creates no row", () => {
    grant(false, 10);
    assert.entityCount("RoleGrant", 0);
    assert.entityCount("Contract", 0);
  });
});

describe("Clones", () => {
  afterEach(() => {
    clearStore();
  });

  test("a clone is recorded by source and watched from creation", () => {
    handleNewClone(
      changetype<NewClone>(
        log(FACTORY, 10, [addr("sender", ACCOUNT), addr("implementation", SOURCE), addr("clone", CLONE)]),
      ),
    );
    assert.fieldEquals("Clone", CLONE, "source", SOURCE);
    assert.fieldEquals("Clone", CLONE, "factory", FACTORY);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.fieldEquals("Contract", CLONE, "kind", "WATCHED");
    assert.fieldEquals("Contract", FACTORY, "kind", "CLONE_FACTORY");
    assert.dataSourceCount("Watched", 1);
    assert.dataSourceExists("Watched", CLONE);
  });

  test("a salted clone is recorded by source and watched from creation", () => {
    handleNewCloneSalted(
      changetype<NewClone1>(
        log(FACTORY, 10, [
          addr("sender", ACCOUNT),
          addr("implementation", SOURCE),
          addr("clone", CLONE),
          word("salt", SALT),
          bytes("data", "0x"),
        ]),
      ),
    );
    assert.fieldEquals("Clone", CLONE, "source", SOURCE);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.dataSourceCount("Watched", 1);
  });

  test("a beacon proxy is recorded by its beacon and watched from creation", () => {
    handleNewBeaconProxy(
      changetype<NewBeaconProxy>(
        log(FACTORY, 10, [
          addr("sender", ACCOUNT),
          addr("beacon", SOURCE),
          addr("proxy", CLONE),
          word("salt", SALT),
          bytes("data", "0x"),
        ]),
      ),
    );
    assert.fieldEquals("Clone", CLONE, "source", SOURCE);
    assert.fieldEquals("Clone", CLONE, "factory", FACTORY);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.fieldEquals("Contract", CLONE, "kind", "WATCHED");
    assert.fieldEquals("Contract", FACTORY, "kind", "CLONE_FACTORY");
    assert.dataSourceCount("Watched", 1);
    assert.dataSourceExists("Watched", CLONE);
  });

  test("a registry beacon proxy is recorded by its beacon, not its registry", () => {
    handleNewRegistryBeaconProxy(
      changetype<NewRegistryBeaconProxy>(
        log(FACTORY, 10, [
          addr("sender", ACCOUNT),
          addr("registry", REGISTRY),
          addr("authority", AUTHORITY),
          word("beaconName", NAME),
          addr("beacon", SOURCE),
          addr("proxy", CLONE),
          word("salt", SALT),
          bytes("data", "0x"),
        ]),
      ),
    );
    assert.fieldEquals("Clone", CLONE, "source", SOURCE);
    assert.fieldEquals("Clone", CLONE, "factory", FACTORY);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.fieldEquals("Contract", CLONE, "kind", "WATCHED");
    assert.fieldEquals("Contract", FACTORY, "kind", "CLONE_FACTORY");
    assert.notInStore("Contract", REGISTRY);
    assert.dataSourceCount("Watched", 1);
    assert.dataSourceExists("Watched", CLONE);
  });
});

function registerAddress(value: string, block: i32): void {
  createMockedFunction(
    Address.fromString(REGISTRY),
    "getV5",
    "getV5(address,bytes32):(bytes,uint256,bytes32)",
  )
    .withArgs([
      ethereum.Value.fromAddress(Address.fromString(AUTHORITY)),
      ethereum.Value.fromFixedBytes(Bytes.fromHexString(NAME)),
    ])
    .returns([
      ethereum.Value.fromBytes(Bytes.fromHexString(value)),
      ethereum.Value.fromI32(0),
      ethereum.Value.fromFixedBytes(Bytes.fromHexString(ADDRESS_HASH)),
    ]);
  handleConfigRegistryV5Register(
    changetype<Register>(
      log(REGISTRY, block, [
        addr("sender", AUTHORITY),
        addr("authority", AUTHORITY),
        word("name", NAME),
        new ethereum.EventParam("valueType", ethereum.Value.fromString("address")),
        bytes("value", value),
      ]),
    ),
  );
}

describe("Address bindings", () => {
  afterEach(() => {
    clearStore();
  });

  test("a bound address is watched but not indexed from creation", () => {
    registerAddress(
      "0x000000000000000000000000".concat(WATCHED.slice(2)),
      10,
    );
    assert.fieldEquals("Contract", WATCHED, "indexedFromCreation", "false");
    assert.fieldEquals("Contract", WATCHED, "kind", "WATCHED");
    assert.fieldEquals("Contract", REGISTRY, "indexedFromCreation", "true");
    assert.dataSourceExists("Watched", WATCHED);
  });

  test("binding a clone never clears its indexedFromCreation", () => {
    handleNewClone(
      changetype<NewClone>(
        log(FACTORY, 10, [addr("sender", ACCOUNT), addr("implementation", SOURCE), addr("clone", CLONE)]),
      ),
    );
    registerAddress("0x000000000000000000000000".concat(CLONE.slice(2)), 20);
    assert.fieldEquals("Contract", CLONE, "indexedFromCreation", "true");
    assert.dataSourceExists("Watched", CLONE);
  });
});
