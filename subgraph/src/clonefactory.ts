// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import { Address, ethereum } from "@graphprotocol/graph-ts";
import {
  NewBeaconProxy,
  NewClone,
  NewClone1,
  NewRegistryBeaconProxy,
} from "../generated/CloneFactory_0_2_5/CloneFactory";
import { Clone } from "../generated/schema";
import { ContractKind, getOrCreateContract, watchContract } from "./lib/contract";

function recordClone(
  event: ethereum.Event,
  source: Address,
  clone: Address,
): void {
  let factory = getOrCreateContract(
    event.address,
    ContractKind.CLONE_FACTORY,
    event.block.number,
  );
  let watched = watchContract(clone, event.block.number, true);
  let row = new Clone(clone);
  row.factory = factory.id;
  row.source = source;
  row.clone = watched.id;
  row.blockNumber = event.block.number;
  row.transactionHash = event.transaction.hash;
  row.logIndex = event.logIndex;
  row.save();
}

export function handleNewClone(event: NewClone): void {
  recordClone(event, event.params.implementation, event.params.clone);
}

export function handleNewCloneSalted(event: NewClone1): void {
  recordClone(event, event.params.implementation, event.params.clone);
}

export function handleNewBeaconProxy(event: NewBeaconProxy): void {
  recordClone(event, event.params.beacon, event.params.proxy);
}

export function handleNewRegistryBeaconProxy(event: NewRegistryBeaconProxy): void {
  recordClone(event, event.params.beacon, event.params.proxy);
}
