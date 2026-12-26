# Tests

The test scripts, what each of them checks, and the tools that each needs.

From `rattle/`:

```sh
bazel build //tools/wasm:mir_to_wasm
bazel test //tools/wasm/...
tools/wasm/tests/check.sh
tools/wasm/tests/machine.sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/canisters/check.sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/canisters/measure.sh
CANDID_REPOSITORY=/path/to/candid POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/canisters/vectors.sh
CANDID_REPOSITORY=/path/to/candid tools/wasm/canisters/vectors-spec.sh
```

The scripts run the tool outside Bazel's sandbox, on the MIR of this repository's own crates.

## `bazel test`

`bazel test` runs the encoder's tests, the refusal tests of programs (three on each command, and `refuses_dyn` on `compile-plain` only: the default path compiles it), the nine of canisters on each command (`refuses_no_runtime` leaves the page runtime out), fifteen more crates that only `--kept` refuses and nine commands with `--kept` that the tool refuses for their words, for the type of what a word keeps or for the missing kept runtime, and each program of [`tests/programs`](../tests/programs) natively, from the baseline generator and under the interpreter.

## `tests/check.sh`

`check.sh` needs `wasm-tools`, `wasmtime` and Binaryen's `wasm-opt` on the `PATH`. It checks each program in four builds: first the release build, `compile` and then `wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`, as `ok NAME`; then `compile` alone as `ok NAME (no wasm-opt)`, and `compile-plain` before and after `wasm-opt` as `ok NAME (plain)` and `ok NAME (plain, wasm-opt)`. In each it validates the module, runs it with `wasmtime run --invoke main`, compares the result with `expected.txt`, and checks that `overflow` and `heap_abort` trap with `unreachable`.

It also checks that `dump-plain` counts the instances of `instances.txt` (they count what the tool instantiates, so they are on the plain path), and that two runs of `compile` and of `compile-plain` on `primes`, `statics` and `closure` give the bytes of the built modules.

Last it takes `encoded.wasm`, a module that [`tests/encoded.rt`](../tests/encoded.rt) writes with the encoder alone, because no program's MIR gives its parts yet: a start function, a passive data segment, `memory.init` and two custom sections. The module is valid, `main` gives 47, and each part is still there, as written and after `wasm-opt`; and `wasm-tools parse` gives the same bytes for [`tests/encoded.wat`](../tests/encoded.wat), the same module as text.

## `tests/machine.sh`

`tests/machine.sh` needs `python3` and `wasmtime` on the `PATH`, and no build. It checks that [`lemmas/Engine.antt`](../lemmas/Engine.antt) is what [`tests/machine.py`](../tests/machine.py) writes: each instruction of [`specs/Machine.antt`](../specs/Machine.antt) with operands and what wasmtime gives for them. The script builds a module that has the instruction as its opcode and loads the operands from memory, and runs it three times: with Cranelift, with Winch (`-C compiler=winch`) and with Pulley (`--target pulley64`). It prints three lines. The build checks the other half, that the machine computes what the file says, so a change to the machine or to the vectors is followed by this script ([`NOTES-proof-step-a9.md`](../NOTES-proof-step-a9.md)).

## `canisters/check.sh`

`canisters/check.sh` needs `wasm-tools`, `wasm-opt` and Cargo on the `PATH`, and the PocketIC server (`pocket-ic-x86_64-linux.gz` of the release 15.0.0 of `dfinity/pocketic`, unpacked; the runner's crate takes only a 15 server, and 15.0.0 doesn't charge 80,000 instructions for each Wasm page a message touches first, `NOTES-step-6.md` parts 13 and 14) in `POCKET_IC_BIN`.

It builds the canisters of [`canisters`](../canisters) and the [runner](../canisters/runner), with Cargo's output in `CARGO_TARGET_DIR` (by default `~/.cache/rattle-wasm-runner`).

Its parts run several at once: up to four runs of the tool, of `wasm-opt` or of `wasm-tools`, and up to three plays of the cases, each with a PocketIC server of its own; fewer on a machine with fewer than four processors. The lines come in the same order in any case. With everything built, it takes about three minutes on four processors.

It checks the same four builds, the release build first without a mark, then ` (no wasm-opt)`, ` (plain)` and ` (plain, wasm-opt)`: in each it validates the nineteen canister modules, the fifty-one kept modules and the four hand-written ones and runs the cases of [`cases.txt`](../canisters/cases.txt) in PocketIC: install a module, call a method as a query or an update, and compare the reply or the reject code and message.

An argument or a reply may be written in Candid's text form, such as `("Ada", 36 : nat8)`: the runner encodes the one with the `candid_parser` crate, and compares the other once decoded, as text with each field's name made its id when the expected value has no type of its own to encode it with, such as a `vec` of variants of different cases.

`query@PRINCIPAL` and `update@PRINCIPAL` send a call from that principal, not the anonymous one, and `$START` in Candid text is PocketIC's time when the runner starts, as a `nat64`. `advance SECONDS` moves PocketIC's time on, and `$NOW` is its time just after the last `advance`.

The runner has one more kind of case, `memory ID max BYTES`, which passes when PocketIC reports a memory size of at most `BYTES` for the canister, and prints the size; only `measure.sh` uses it.

An `upgrade` case may say `keep` or `replace`, what becomes of the canister's Wasm memory, and `status ID module MODULE` passes when the canister runs that module: [`kept.wat`](../canisters/kept.wat) and [`kept_b.wat`](../canisters/kept_b.wat), written by hand, have the custom section that the Internet Computer asks of a module that keeps its memory across an upgrade, and the cases upgrade between them.

The tool's own [kept modules](upgrades.md#kept-modules) are `counter`, `hello` and `journal_heap` built with `--kept`, eleven modules of [`keeper`](../canisters/keeper/one/keeper.rt), five of [`rooms`](../canisters/rooms/one/rooms.rt), two of [`locals`](../canisters/locals/one/locals.rt), ten of [`shapes`](../canisters/shapes/one/shapes.rt), two of [`visits`](../canisters/visits/one/visits.rt), six of [`till`](../canisters/till/one/till.rt) and the last four versions of [`vault`](../canisters/vault/one/vault.rt), each one crate in a folder for each version, `counter` once more with `--keep counter::COUNT`, and seven for the [ledger](../canisters/icrc1_ledger.rt): `icrc1_ledger` and `icrc1_ledger_two`, the same with one more method, with `--keep icrc1_ledger::STATE`, `icrc1_ledger_wordless` without the word, `icrc1_ledger_drops` and `counter_drops_ledger`, the ledger and `counter` with `--drop icrc1_ledger::STATE`, `icrc1_ledger_four`, the ledger with a count in one more static, which `--keep icrc1_ledger::TRANSFERS` keeps too, and `icrc1_ledger_drops_count`, the ledger with `--drop icrc1_ledger::TRANSFERS`: the cases upgrade between them with `keep`, to versions that add a static, drop one, change one's size, type or first value, take the mark off one, or reach no function of the heap, and they show that a static and a thread local without the mark start anew, that a module with a static of another type is refused, how two versions of `shapes` give a kept value another type, that `visits` has its thread locals of `access::thread_local!` anew and working after an upgrade, and that `till` keeps a state as the ledger has one, with maps and boxed slices on the heap, by the command's word, in a thread local and in a plain static, and refuses a memory without a till in its own hook, and [`kept_peek.wat`](../canisters/kept_peek.wat), written by hand, shows the memory that they leave and changes one word of the record at a time.

The six versions of `vault` have the cases of [stable memory](upgrades.md#stable-memory): a save before an upgrade and a load after it, between two modules without `--kept` that lay the state out in two ways, a save that is wrong in each of six ways, the two upgrades from a kept module to a kept module with another layout, and what `--restores` changes.

The script also plays [`wrong-cases.txt`](../canisters/wrong-cases.txt), cases that are wrong, on the build without `wasm-opt`, and compares what the runner prints with [`wrong-expected.txt`](../canisters/wrong-expected.txt).

It checks that two runs of `canister` give each module's bytes and two of `canister-plain` those of `counter`, how `dump-canister` of `counter` and `buffer` and `dump-canister-plain` of `hello` start, that `dump-canister` of `journal_heap` lists the page runtime's two functions, and that the release build's replies are those of the plain path, but for `cost`'s count and the memory sizes.

For each kept module it checks that two runs of `canister --kept` and of `canister-plain --kept`, with the module's names to drop, give the built bytes, that the module has the parts of a kept module in each build (a memory of 64 pages, a start function, one passive data segment with its count, and the empty custom section last), and that the dump lists the kept statics in the order of their names, each at the next slot, and each with its type, whose fingerprint the script computes again from the lines; it compares the lines of the versions of `keeper`, of `rooms` and of `shapes` with each other, checks in the dumps what is kept and what is in the module area, and checks what the tool says of a `--drop` without `--kept` and of one without a name.

For stable memory it checks that a module that calls its imports has them last, in the table's order, and that no other module has one; that the dump says of the guard of a module with `--restores` what it calls in a new memory; and that the word may come before the names.

Last it plays the cases across `wasm-opt`, on each path: a folder has every module twice, without `wasm-opt` and after it, every upgrade is to the kind of module that the canister does not run, and `status` asks for the kind that is installed. It does that once with the installs of modules without `wasm-opt` and once with those after it, and fails if `wasm-opt` left a module's bytes as they were.

Then it plays them across the two paths in the same way, without `wasm-opt` and after it: there a module may have the same bytes in both kinds, as the hand-written ones do, and an upgrade to or from such a module does not count as one that crosses. A run without an upgrade with `keep` that crosses fails.

The canister [`pool`](../canisters/pool.rt) tests the page runtime, called as functions and through the page intrinsics, and [`context`](../canisters/context.rt) the caller and the time.

## `canisters/vectors.sh`

`canisters/vectors.sh` runs the conformance vectors of Candid's own repository through the decoder of `canisters/candid`. They aren't part of this repository: `CANDID_REPOSITORY` names a clone of `dfinity/candid` at commit b1b2447, and without it the script says so and fails. It needs Cargo and Python 3.10 or later on the `PATH` and the PocketIC server in `POCKET_IC_BIN`. The canister [`candid_vectors`](../canisters/candid_vectors.rt) reads each message at the types that its vector expects and encodes what it read again, and [`vectors.py`](../canisters/vectors.py) compares that with the vector's value. A message read as another value, or read where it has to be refused, fails the check. So do counts other than those of [`vectors-expected.txt`](../canisters/vectors-expected.txt): how many agree, how many the decoder refuses that Candid reads, by its error, how many Candid calls costly, where either is allowed, and how many aren't run because they expect a type that the library doesn't have. `vectors.sh --update` writes them.

## `canisters/vectors-spec.sh`

`canisters/vectors-spec.sh` checks the specification of a message, [`candid/specs/Message.antt`](../canisters/candid/specs/Message.antt), against the same vectors. [`vectors_spec.py`](../canisters/vectors_spec.py) writes each as an equation, in a package that is there only while the script runs, and the proof checker computes it. It needs Python 3.10 or later and the clone, but no PocketIC server. An equation that doesn't hold fails the check, and so do other counts than the script's own.

## `canisters/measure.sh`

`canisters/measure.sh` has the needs of `canisters/check.sh`. It builds the canisters `generic` and `library` four ways (plain, plain after `wasm-opt`, default without `wasm-opt`, release), plays the queries of [`measure-cases.txt`](../canisters/measure-cases.txt) and `cost`.

The methods of `generic` are `sort`, `sum` and `max`, the generic code of `library` as people write it, and two twins in the style that a proof needs: `sum_loop`, a `for` loop in place of an iterator chain, and `max_plain`, plain arms in place of a match guard. The script checks every result of `generic` against what it computes from the argument, and prints a table of instruction counts. It fails unless the release build's sort of 64 bytes takes at most a fifth of the plain count after `wasm-opt`.

Then it builds `buffer` and `journal` the same four ways and prints a second table, what the heap costs: whole messages of `buffer`'s `sorted`, `boxes` and `squares` and of `journal`'s `fill`, through methods whose reply starts with the instruction counter, and `journal`'s memory size after install, after filling and after `churn`, through `memory` cases bounded by ten times what was measured. These rows have no guard.

Last it builds `journal_heap` the same four ways, fills 100,000 bytes and clears them three times, runs `churn` 10 three times, and runs `spread` 20 three times, which makes `heap` unmap blocks, and prints a third table, of the counts of `fill` and the memory sizes. It fails unless the memory after the third round of each is the memory after the first: `heap` reuses what was freed; and unless the memory after the first `fill` is at most `MEMORY_HEAP_FILLED`, 8,600,932 bytes. It prints `ok measure`.
