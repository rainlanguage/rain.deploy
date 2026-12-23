// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import { Address, BigInt, Bytes } from "@graphprotocol/graph-ts";
import { Contract } from "../../generated/schema";
import { Watched } from "../../generated/templates";

// `graph codegen` renders an enum field as a plain `string`, so the schema's `ContractKind` values live here.
export namespace ContractKind {
  export const CONFIG_REGISTRY_V5 = "CONFIG_REGISTRY_V5";
  export const MIGRATION_REGISTRY_V5 = "MIGRATION_REGISTRY_V5";
  export const CLONE_FACTORY = "CLONE_FACTORY";
  export const WATCHED = "WATCHED";
}

/** Manifest data sources start at their contract's deploy block, so their whole history is indexed. */
export function getOrCreateContract(
  address: Bytes,
  kind: string,
  block: BigInt,
): Contract {
  let existing = Contract.load(address);
  if (existing !== null) {
    if (existing.kind != kind && existing.kind == ContractKind.WATCHED) {
      existing.kind = kind;
      existing.indexedFromCreation = true;
      existing.save();
    }
    return existing;
  }
  let contract = new Contract(address);
  contract.kind = kind;
  contract.firstIndexedBlock = block;
  contract.indexedFromCreation = true;
  contract.save();
  return contract;
}

/** Starts the `Watched` template on `address` once; a later call never changes `indexedFromCreation`. */
export function watchContract(
  address: Bytes,
  block: BigInt,
  fromCreation: boolean,
): Contract {
  let existing = Contract.load(address);
  if (existing !== null) {
    return existing;
  }
  Watched.create(changetype<Address>(address));
  let contract = new Contract(address);
  contract.kind = ContractKind.WATCHED;
  contract.firstIndexedBlock = block;
  contract.indexedFromCreation = fromCreation;
  contract.save();
  return contract;
}

/** `indexedFromCreation` is false: the mapping cannot know a manifest data source's history is whole. */
export function ensureWatchedContract(address: Bytes, block: BigInt): void {
  if (Contract.load(address) !== null) {
    return;
  }
  let contract = new Contract(address);
  contract.kind = ContractKind.WATCHED;
  contract.firstIndexedBlock = block;
  contract.indexedFromCreation = false;
  contract.save();
}
