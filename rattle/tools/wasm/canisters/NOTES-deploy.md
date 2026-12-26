# Deployment checks of the ICRC-1 ledger

Two checks of `icrc1_ledger` at c712dae20 before a test deploy:
- D1: DFINITY's ICRC-1 acceptance suite.
- D2: the Candid interface as a `candid:service` metadata section added with `ic-wasm`.

Nothing in the ledger, the core, Candid or the tool changed for them. The module checked is the ledger's release
module:
- built with `bazel build //tools/wasm/canisters:icrc1_ledger_wasm`, which runs the MIR optimizer and the tool;
- then `wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory` (Binaryen 133);
- 137,084 bytes, SHA-256 `51da7e3ce7399f3a33e8d529843566bfa3eb1ac8f0f217eba35c97bbc83c236d`.

These are the same bytes that the 143 ledger lines of `cases.txt` ran on, and the same as
`deploy/icrc1_ledger.wasm` on the branch `wasm-backend-icrc1-artifacts`. Everything ran on PocketIC 15.0.0.

## What was downloaded

Each was downloaded into its own directory outside the repository; none is committed. The test suite's crates and
ic-wasm came from crates.io, the standard from GitHub.

| What | Version | Source | SHA-256 of the `.crate`, or the commit |
|---|---|---|---|
| `icrc1-test-suite` | 0.2.0 | crates.io | `2e544e494fc0560be38838cf0bd1505ade364fc712d57e93559cee06629dea13` |
| `icrc1-test-env` | 0.2.0 | crates.io | `434895e78ad887188e8f9c4beda993a3a18aacea7892ddd9797b7266ec7b60c5` |
| `icrc1-test-runner` | 0.2.0 | crates.io, read only | `80f6d8ef73dcbd04d21f9f959f08dabfa5ee4a7a259f194ad3180cde7a49d42e` |
| `icrc1-test-env-state-machine` | 0.1.12 | crates.io, read only | `3efd668a1c49c275efe5fff82cb37d9d06a689bcbb4b8481aa09801165af0389` |
| `icrc1-test-env-replica` | 0.2.0 | crates.io, read only | `866ae011f49bd2c05c9fb415321c6b5ac64012ff001b368356ee44c804cf5470` |
| `ic-wasm` | 1.0.0 | crates.io, `cargo install --locked` | `ea2a7e65b1f78033e7ceecd0745ace416f65d7d51259ae6a44ae4763a6a9b437` |
| The standard, `dfinity/ICRC-1` | `main` | GitHub, `git clone --depth 1` | commit `5d670e54d9a58fbf472bf0a25f33743d60cfd0e6`; `standards/ICRC-1/ICRC-1.did` has SHA-256 `bcefc2af41745128fb295a895cc63aa0f1931918472afca4007d5adce65734f4` |

`candid_parser` 0.4.4 was already a dependency of the runner. `didc` isn't on crates.io; `icrc1_suite/` has a
small checker on `candid_parser` in its place.

## D1: the ICRC-1 acceptance suite

### The route

The suite (`icrc1-test-suite`) talks to a ledger through the `LedgerEnv` trait of `icrc1-test-env`: fork a new
caller, the caller's principal, the time, a query, an update. Its two environments don't fit PocketIC 15:
- `icrc1-test-env-replica`, with the runner `icrc1-test-runner`, drives a replica over HTTP with an `ic-agent` from
  2022. Its command line is `icrc1-test-runner -u URL -c CANISTER -s KEY.pem`, where the key's identity holds funds.
- `icrc1-test-env-state-machine` drives DFINITY's older state-machine test binary, not PocketIC.

So `icrc1_suite/` implements the trait over the `pocket-ic` crate (15.0.0), after the state-machine environment's
own code. It is glue only: it builds outside Bazel, like the runner. A forked caller is an opaque principal made
from a counter, as in the suite's environment.
- It installs the module with this argument: fee 10, the minting account `principal "keeka-e6nzx-g43to-nzxg4-3ti"` (ten
  bytes `0xcd`), and an initial balance of 10^12 for `principal "khkik-qvlvo-v2xk5-lvov2-xky"` (ten bytes `0xab`), which
  is the suite's caller.
- It runs `icrc1_test_suite::test_suite`: the ICRC-1 tests, and the ICRC-2 tests if the ledger claims ICRC-2, which
  ours doesn't.
- It prints the suite's TAP report.
- It exits with success only if a test ran and none failed ("A run without a test", below).

To repeat, from `rattle/tools/wasm/canisters`, with `POCKET_IC_BIN` set to the 15.0.0 server:

```bash
cargo run --release --manifest-path icrc1_suite/Cargo.toml --bin icrc1_suite -- PATH/TO/icrc1_ledger.wasm
```

### Results

7 of the 8 ICRC-1 tests pass. The ICRC-2 tests aren't run, because the ledger claims only ICRC-1.

| Test | Result |
|---|---|
| `icrc1:transfer` | pass |
| `icrc1:burn` | pass |
| `icrc1:metadata` | pass |
| `icrc1:supported_standards` | pass |
| `icrc1:tx_deduplication` | **fail** |
| `icrc1:memo_bytes_length` | pass |
| `icrc1:future_transfers` | pass |
| `icrc1:bad_fee` | pass |

`icrc1:tx_deduplication` fails at its last step, with the suite's message:

```
failed to execute the transfer with the default subaccount
Caused by:
    the transfer is a duplicate of transaction 11
```

The test sends two transfers that differ only in `to`: `subaccount = null`, then `subaccount = opt` 32 zero bytes,
both with the same `memo` and `created_at_time`. It expects both to succeed. All its earlier steps pass: no
deduplication without `created_at_time`, a `Duplicate` with the right index for a repeat, and new transactions when
only `fee` or `memo` is added.

The cause is a fault in our ledger. The standard (`standards/ICRC-1/README.md`, "Transaction deduplication") says
that the ledger returns `Duplicate` only for "a structurally equal transfer payload (i.e., all the transfer argument
fields and the caller have the same values)". `null` and the default subaccount are different values of the field,
though the same account. Our ledger looks for duplicates by the fields of `fields_of` in `icrc1_ledger.rt`, which
are built from the account keys after the subaccount is made 32 bytes, so it can't tell the two apart.
- `from_subaccount` has the same fault: `null` and the default subaccount give the same key.
- The fault is in the unproved shell, not in `ledger_core`.
- It is a SHOULD of the standard, and it only refuses a transfer that the standard would accept; it never accepts one
  twice.

As asked, it is left as it is.

### A run without a test

The suite picks its tests by the standards that the module names in `icrc1_supported_standards`. If that query
fails, or names neither ICRC-1 nor ICRC-2, the suite picks none, and its `execute_tests` reports the empty list as
passed. Until 2026-12-26 `icrc1_suite` passed that verdict on: such a run printed `1..0` and exited with success,
having called nothing of the module but its install and that query. A review of the ledger's pull request found
it. Now a run without a test exits with 1 and says on the standard error that no test ran.

Tried on three modules that are no ICRC-1 ledger. They were written by hand in the text format and are not in the
tree:

| Module | Before | Now |
|---|---|---|
| It has no method at all | `1..0`, exit 0 | no test ran, exit 1 |
| Its `icrc1_supported_standards` answers an empty list | `1..0`, exit 0 | no test ran, exit 1 |
| It answers one standard, `ICRC-9` | `1..0`, exit 0 | no test ran, exit 1 |

The ledger and version four (`icrc1_ledger_four`) pass 8 of 8 and exit with 0, before and now, with the same report.

Not covered: a module that names ICRC-2 and not ICRC-1 gets the ICRC-2 tests alone. The runner can't tell, because
a test's name is private to the suite's crate; the report's lines show which tests ran.

## D2: the interface as a metadata section

`icrc1_ledger.did` is the interface from the ledger's header comment, self-contained, with the install argument on
the service (`service : (InitArgs) -> { … }`). `candid_parser` loads it as a valid service with 5 type definitions.

To add the section:

```bash
ic-wasm icrc1_ledger.wasm -o icrc1_ledger.meta.wasm metadata candid:service -f icrc1_ledger.did -v public
```

To list it back:

```bash
ic-wasm icrc1_ledger.meta.wasm metadata
```

```bash
ic-wasm icrc1_ledger.meta.wasm metadata candid:service
```

### 1. Does ic-wasm accept the module?

Yes. Version 1.0.0 reads the module, with its 64-bit memory, without a warning, and `wasm-tools validate` accepts
its output.

### 2. What else does it change?

More than the section. The output is 140,051 bytes against 137,084 (+2,967), SHA-256
`beb9d39604e756ca10e719e6501e593f0224dcef1fd43e85564e1e2cb28cf972`. Section by section:

| Section | Before | After | |
|---|---|---|---|
| type | 148 | 148 | other bytes: the types are in another order |
| import | 176 | 176 | other bytes: the imports name renumbered types |
| function | 112 | 112 | other bytes: the functions are renumbered |
| memory, global | 3, 9 | 3, 9 | same bytes |
| export | 360 | 360 | other bytes: renumbered functions |
| data count | 1 | — | dropped |
| code | 134,323 | 135,776 | +1,453, renumbered and re-encoded |
| data | 1,920 | 1,920 | same bytes |
| custom `icp:public candid:service` | — | 1,514 | added: its name, then the `.did`'s 1,488 bytes |

It goes through the `walrus` library, which reads the whole module and writes it again:
- The type, function and export indices are renumbered. There are still 111 functions, 22 types and the same
  imports.
- Every `if` without an `else` gets an empty `else`: 897 `else`s before, 2,362 after. That is the whole difference
  in the code: every other opcode occurs as often before as after, and 1,465 one-byte `else`s make up the 1,453
  bytes, with some LEB128 lengths changing.
- The data count section is dropped. The module has no `memory.init` or `data.drop`, which are the only
  instructions that need it, so the output is still valid.
- No section is lost but the data count, and the module had no `name` section to lose.

### 3. Does it behave the same?

Yes, as far as the cases and the instruction counts show:
- On PocketIC 15.0.0, the 143 ledger lines of `cases.txt` (the 109 and the 34 of `L2`) all pass against the
  ic-wasm output.
- ic-wasm run the same way on the counting copy of the ledger gives the same instructions for every transfer as
  before it: 256,944, 258,514, 261,475, 261,475 and 258,514 at 5 accounts, and 260,594, 263,233, 267,172, 267,172
  and 263,233 at 10,000. The notes' 258,514 is unchanged.

### 4. Can the section be read back?

Yes, with ic-wasm itself:
- `ic-wasm … metadata` lists `icp:public candid:service`.
- `ic-wasm … metadata candid:service` prints the `.did` as given.

Not through the canister's state: PocketIC 15.0.0's client has no call for a canister's metadata. That would take
its live HTTP mode and an agent's `read_state` of `canister/<id>/metadata/candid:service`, which wasn't tried.

### The standard's interface

`icrc1_suite`'s `didcheck` checks our service against the standard's `ICRC-1.did`, as a subtype, without the
install argument. The answer is yes: our service is a subtype of the standard's. As a control, the same check says
no, naming the method, when the standard's file has an extra method (`icrc2_allowance`). It also says no when
`icrc1_decimals` returns `nat16`.

```bash
cargo run --release --manifest-path icrc1_suite/Cargo.toml --bin didcheck -- icrc1_ledger.did PATH/TO/ICRC-1/standards/ICRC-1/ICRC-1.did
```

It exits with status 0 when the answer is yes and 1 when it is no.

## Upgrades

The ledger's module is a kept module (`../docs/upgrades.md`, "Kept modules"; `ledger_core/NOTES.md`, "Upgrades that
keep the state"): built with `--kept --keep icrc1_ledger::STATE`, which `bazel build
//tools/wasm/canisters:icrc1_ledger_wasm` does. The checks D1 and D2 above were made on an earlier module, which had
no kept memory and whose two upgrade hooks trapped.

- **An upgrade to a later module of the ledger** needs the option that keeps the memory (`dfx canister install
  --mode upgrade --wasm-memory-persistence keep`). The later module finds the heap and the state as they were: the
  balances, the supply, the count of the transactions and the recent transfers. It has to be built with the same
  word, from a crate named `icrc1_ledger`, and with the state's type as it is: the name and the type are for good
  once a ledger is installed.
- **What is refused,** and the canister keeps its module and its memory: an upgrade without the option ("Missing
  upgrade option") or with `replace` to a kept module ("kept: an upgrade to this module has to keep the memory of
  a kept module"); an upgrade with `keep` to a module that is no kept module ("Invalid upgrade option"); an upgrade
  to a kept module that neither has a static of this name nor drops it ("kept: the memory has a static that this
  module neither has nor drops: icrc1_ledger::STATE"), or has it with another type; and an upgrade of another
  canister to the ledger, by the tool's guard or start function, or by the ledger's `canister_post_upgrade`, which
  traps with "post_upgrade: the memory has no ledger's state; install the ledger instead".
- **What is not refused:** an upgrade with `replace` to a module that is no kept module, which starts from a new
  memory; an upgrade with `keep` to a kept module of another canister whose command has `--drop
  icrc1_ledger::STATE`, which is handed the memory and leaves the state out; and a reinstall. All three lose the
  ledger's state. The ledger has no `canister_pre_upgrade` that could refuse the two upgrades, as it would refuse
  the upgrades that keep the state too. A module of the ledger built with that `--drop` is refused by its own
  `canister_post_upgrade`, and the tool refuses a command that has `--drop` and `--keep` for one name.
- **A ledger that was installed from an earlier module,** without kept memory, can't become a kept ledger with
  its state: its own `canister_pre_upgrade` refuses every upgrade, and its memory has no record that a kept module
  could take. The first kept ledger is installed new.

The spelling of the option in `dfx` was not run or checked here. The cases run on PocketIC through the runner,
whose `upgrade ID MODULE ARGUMENT keep` sets `wasm_memory_persistence` in the call of `install_code`.

### The interface section on the kept module

D2's measurements are of the earlier module, and ic-wasm writes the whole module again (part 2 of D2), so they
say nothing of the kept module. ic-wasm was not run on the kept module here: whether its output still upgrades
with `keep` is not checked.

The section can be added without writing the module again, as one more custom section:
- It is the byte 0, the section's length as LEB128, the length of the name and the name
  `icp:public candid:service`, then the bytes of `icrc1_ledger.did`. That is 1,517 bytes for the `.did`'s 1,488:
  the release module of 181,453 bytes becomes one of 182,970. The release module's SHA-256 is
  `53b24f2b0f6b1041f8a9dfb6ad00fb14b793d81b145459f3dde930e0a58541dc`.
- The release module's last section is the empty `icp:private enhanced-orthogonal-persistence`, 46 bytes, which
  the Internet Computer asks of a module that keeps its memory. With the new section before it, the empty one
  stays last, as the tool writes it: the first 181,407 bytes and the last 46 are the release module's, and the
  SHA-256 is `f16f5cecded84dd39425c8833549fa27d801e7a15d3549d23d18a9820390e788`. With the new section after it,
  the first 181,453 bytes are the release module's.
- `wasm-tools validate` accepts both, and `wasm-tools objdump` lists the two sections in either order.

Both were tried, each with the section on the ledger and on version two (`icrc1_ledger_two`, 183,020 bytes with
it), on the release build and PocketIC 15.0.0:
- the ledger's 272 cases of `cases.txt` pass, the upgrades with `keep` from one to the other among them, as they
  do without the section;
- DFINITY's suite passes 8 of 8, by D1's route.

Not checked with the section: reading it back, with ic-wasm or through a canister's state (part 4 of D2); the
instructions of a transfer, though the code's bytes are the same; a deploy with `dfx`.
