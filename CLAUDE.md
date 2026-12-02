<!-- SPDX-License-Identifier: LicenseRef-DCL-1.0 -->
<!-- SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd -->

# CLAUDE.md

Only what an agent working here would get WRONG, never what it would merely take
a moment to find. Everything discoverable — the layout, what each contract does,
the verification design, the commands CI runs — is deliberately absent and stays
absent (rainlanguage/rainix#298). This is the repo's ONE agent file: no
`.claude/rules/`, no `@path` import. Content that fails the bar is deleted, not
relocated.

- **Broadcasting is key custody and real money.** Nothing automatic ever
  broadcasts or signs: `Manual sol artifacts`, `Manual credit hypercore` and
  `Manual big blocks` are `workflow_dispatch` only, and no merge, tag or
  schedule may be given a path to any of them.
- **A `sol-v*` tag is the sole release trigger.** `[external.package].version`
  in `foundry.toml` is the newest release cut into `src/generated/<tag>/`. Only
  the release PR that cuts that tag moves it, together with the cut, and
  `testVersionIsTheNewestFrozenRelease` holds the two equal; an ordinary PR does
  not bump it.
- **`src/generated/<tag>/` is an append-only record.** `cutRelease()` writes a
  tag directory once. A cut tag can never be un-cut and consumers pin what it
  holds, so a frozen record is never edited, renamed or deleted. A release
  freezes every contract the release before it froze unless
  `Build.retiredContracts()` lists it; dropping one from `generatedContracts()`
  alone fails `testNoReleaseDropsAContract`.
- **Every release is required on every supported network, retired ones too.**
  Never narrow a released suite's `networks` to the roster it was cut for: a
  network added later gets every release by dispatching each released key in
  `Manual sol artifacts`, which is idempotent. Red chain verification on a new
  network means those dispatches are owed, not that the declaration is wrong.
- **`src/generated/extended/` is append-only too.** `run()` appends to it, and
  `ExtendedNetworksRewritten` means a declaration would drop, change or reorder
  a recorded network. Never delete or edit the file to get past it: fix the
  declaration. CI does not notice a record deleted or edited together with its
  declaration, nor one never committed.
- **The deploy/verify abstracts live in `src/`, a SCOPED exception.** This
  repo's PRODUCT is the deploy process, so its machinery is published rather
  than scaffolding. Do not carry the exception into a consumer repo: there
  `src/` is the product, deploy verification is scaffolding around it, and
  `test/src/**` mirrors `src/**` as usual.
- **`slither.config.json` filters those abstracts by exact filename, never by
  the `src/abstract/` prefix.** Keep it that way when adding an abstract: a
  prefix filter would silently exempt a deployable file added there later.
- **A `vm.createFork` or `vm.createSelectFork` failure is not a missing
  deployment.** It is an unreachable or rate-limited endpoint. A typed refusal
  raised after a network forked, other than `NetworkChainIdMismatch` (which
  describes the endpoint bound to the alias), describes the deployment
  (`NotDeployedOnNetwork`, `CodeHashMismatchOnNetwork`, `MissingDependency`,
  `DependencyChanged`, ...). The deploy and the chain matrix create every fork
  before selecting any, so a `createFork` failure takes the whole run before any
  network is checked rather than stopping partway down the list. Forks load
  state lazily, so a backend or fetch error raised while reading forked state is
  also the endpoint, and it can stop the run partway down the list.
- **Foundry REFUSES a cheatcode write to the project root's own
  `foundry.toml`.** "access to `foundry.toml` is not allowed", from a guard on
  the path — no `fs_permissions` grant and no spelling of the path gets past it,
  and `writeFile`, `writeLine` and `copyFile` are all refused. Reads are
  allowed. That is why `BuildScript.run()` stages the spliced config under
  `.staged-config/` and rainix installs it, and why regenerating by hand is
  `forge script ./script/Build.sol` FOLLOWED BY
  `nix run github:rainlanguage/rainix#rainix-static -- install-staged-config`.
