// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import { BigInt, Bytes } from "@graphprotocol/graph-ts";
import {
  CallExecuted,
  CallSalt,
  CallScheduled,
  Cancelled,
  RoleGranted,
  RoleRevoked,
} from "../generated/templates/Watched/Watched";
import { RoleGrant, TimelockOperation } from "../generated/schema";
import { ensureWatchedContract } from "./lib/contract";

// `graph codegen` renders an enum field as a plain `string`, so the schema's `TimelockOperationStatus` values live here.
export namespace TimelockOperationStatus {
  export const PENDING = "PENDING";
  export const EXECUTED = "EXECUTED";
  export const CANCELLED = "CANCELLED";
}

export function roleGrantId(contract: Bytes, role: Bytes, account: Bytes): Bytes {
  return contract.concat(role).concat(account);
}

export function timelockOperationId(contract: Bytes, operationId: Bytes): Bytes {
  return contract.concat(operationId);
}

function setRole(
  contract: Bytes,
  role: Bytes,
  account: Bytes,
  granted: boolean,
  block: BigInt,
): void {
  let id = roleGrantId(contract, role, account);
  let grant = RoleGrant.load(id);
  if (grant === null) {
    if (!granted) {
      return;
    }
    ensureWatchedContract(contract, block);
    grant = new RoleGrant(id);
    grant.contract = contract;
    grant.role = role;
    grant.account = account;
    grant.firstGrantedAtBlock = block;
  }
  grant.granted = granted;
  grant.changedAtBlock = block;
  grant.save();
}

export function handleRoleGranted(event: RoleGranted): void {
  setRole(
    event.address,
    event.params.role,
    event.params.account,
    true,
    event.block.number,
  );
}

export function handleRoleRevoked(event: RoleRevoked): void {
  setRole(
    event.address,
    event.params.role,
    event.params.account,
    false,
    event.block.number,
  );
}

export function handleCallScheduled(event: CallScheduled): void {
  let id = timelockOperationId(event.address, event.params.id);
  let op = TimelockOperation.load(id);
  if (op === null) {
    ensureWatchedContract(event.address, event.block.number);
    op = new TimelockOperation(id);
    op.contract = event.address;
    op.operationId = event.params.id;
    op.salt = Bytes.fromHexString(
      "0x0000000000000000000000000000000000000000000000000000000000000000",
    );
    op.scheduledAtBlock = event.block.number;
  }
  op.status = TimelockOperationStatus.PENDING;
  op.changedAtBlock = event.block.number;
  op.save();
}

export function handleCallSalt(event: CallSalt): void {
  let op = TimelockOperation.load(
    timelockOperationId(event.address, event.params.id),
  );
  if (op === null) {
    return;
  }
  op.salt = event.params.salt;
  op.save();
}

function setStatus(contract: Bytes, operationId: Bytes, status: string, block: BigInt): void {
  let op = TimelockOperation.load(timelockOperationId(contract, operationId));
  if (op === null) {
    return;
  }
  op.status = status;
  op.changedAtBlock = block;
  op.save();
}

export function handleCallExecuted(event: CallExecuted): void {
  setStatus(
    event.address,
    event.params.id,
    TimelockOperationStatus.EXECUTED,
    event.block.number,
  );
}

export function handleCancelled(event: Cancelled): void {
  setStatus(
    event.address,
    event.params.id,
    TimelockOperationStatus.CANCELLED,
    event.block.number,
  );
}
