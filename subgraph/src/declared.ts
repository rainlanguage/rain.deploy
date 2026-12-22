// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd

import { dataSource, ethereum } from "@graphprotocol/graph-ts";
import { Contract } from "../generated/schema";
import { ContractKind } from "./lib/contract";

export {
  handleRoleGranted,
  handleRoleRevoked,
  handleCallScheduled,
  handleCallSalt,
  handleCallExecuted,
  handleCancelled,
} from "./watched";

/** Runs once, at the data source's start block. Whether the address had code then is the reader's check against the chain. */
export function handleStart(block: ethereum.Block): void {
  let address = dataSource.address();
  let contract = new Contract(address);
  contract.kind = ContractKind.WATCHED;
  contract.firstIndexedBlock = block.number;
  contract.indexedFromCreation = false;
  contract.save();
}
