# Upgrades that keep state, step 8: a check across `wasm-opt`

The plan of [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md) ended with step 7. This step came after it,
from a question: does an upgrade with `keep` still work when the module went through `wasm-opt`, or does
`wasm-opt` change the layout of the memory?

It works, and `wasm-opt` does not change the layout. The step adds the check that says so, and changes nothing
else: no line of the tool, of the library or of a canister, and no case.

## Why `wasm-opt` cannot change the layout

A kept module ([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md)) finds its state by three things, and
`wasm-opt` leaves each as it is.

- **The places of the areas** are numbers that the tool and the library write into the code: the module area from
  1,114,112, the kept area from 2,097,152, the heap from 4,194,304. `wasm-opt` rewrites code. It cannot change
  which addresses the code reads and writes.
- **A kept static** is found by its name, through the record in the kept area, and its type by a fingerprint
  that the tool computed. Neither is a number of a function or of anything else that `wasm-opt` counts anew.
- **The module's data** is one passive segment, which the start function copies. `wasm-opt` may cut it into
  several: where the module area ends with zeros, as in `till`, it fills those itself and leaves them out of the
  segment. Each segment stays passive, so the system still writes nothing into the memory that it keeps.
  `canisters/check.sh` checks that for every kept module in each build.

What `wasm-opt` does change: the code of the functions and their numbers, and it removes an import that nothing
calls.

## What was tested before

Every case, and so every upgrade, runs in all four builds, and two of them are after `wasm-opt`. In each of
those runs the two modules of an upgrade are of one build. An upgrade from a module without `wasm-opt` to one
after it was not run, and that is what a canister meets whose first module was installed as the tool wrote it.

## The check

`canisters/check.sh` has a function `crossed`, and calls it for the default path and for the plain path.

- A folder has every module twice: `NAME__raw.wasm` without `wasm-opt` and `NAME__opt.wasm` after it.
- The cases of `cases.txt` are played on it with other module names, which an `awk` program writes. An `install`
  is of one kind. An `upgrade` is to the kind that the canister does not run, and so the next one is back.
  A `status` case asks for the kind that is installed: the hash that the system gives then says which of the two
  files the upgrade took.
- It does that twice, with the installs of `raw` modules and with those of `opt` modules. The two runs together
  have each upgrade of the case file in both directions.
- It fails if `wasm-opt` left a module's bytes as they were, since that module's upgrades would cross nothing,
  and if no upgrade with `keep` that is taken is to the other kind.

It prints a line for each run, four in all, and before a failing one the runner's line of each case that failed:

```
ok crossed (default path, first without wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (default path, first after wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (plain path, first without wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (plain path, first after wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
```

In a run 102 upgrades are taken, 84 of them with `keep`, between 77 pairs of a module and a kind. The other 18
are with `replace` or without a word. Among them are those of `vault` that read a save: a save that a module
without `wasm-opt` wrote is read by a module after it, and the other way round. The 107 upgrades that are refused
ask for the other kind too, and are refused with the same texts.

The four runs take 52 seconds here.

## The check fails where it should

The rule is that a new check fails before the change that it tests. This check tests no change: on the modules
of the tree as it was, `3cf41481e`, it passes at once, and that was the answer to the question. So the faults are
planted in what the check reads.

**A `wasm-opt` that changes what a kept module leaves.** A script named `wasm-opt`, first on the `PATH`, runs the
real one and then changes one constant in its output: the head of the record, `ratlkept` as a number, becomes the
next number in the two places where a kept module has it. A module after this `wasm-opt` writes and expects
another head; 44 of the 66 modules have the constant. The whole of `canisters/check.sh` then gives 5,221 ok and
805 failed, on PocketIC 15.0.0:

| Lines that fail | Where | What they say |
|---:|---|---|
| 8 | the release build and the plain path after `wasm-opt`, 4 each | `query ke record`, twice, and the same of `kd` and of `kn`: the cases that read the record's first bytes through `kept_peek` get `73` for `72` |
| 1 | `same replies (release, plain)` | the same four lines |
| 792 | the four crossed runs: 196, 200, 196 and 200 cases | first `upgrade kc counter_kept__opt - keep`, not taken: `kept: the memory has no record and is not new` |
| 4 | the four lines of `crossed` | `958 cases passed` and `954 cases passed` |

Without the new check the fault shows in 9 lines, because four cases pin the head's bytes. No fault was found
that the new check alone sees; `What this step does not check` says more.

**The crossing taken out.** With `to = from` in the `awk` program every upgrade is to the installed kind. On the
good modules both runs then fail with `1154 cases passed; 0 upgrades with keep are to the other kind`. On the
modules of the fault above the run of `opt` modules then passes 1,150 cases: it fails the 4 that pin the head
and not 200. So what the fault shows in the crossed runs comes from the crossing.

**A `wasm-opt` that changes nothing.** The function on one folder for both kinds prints 66 lines such as
`FAILED crossed (handmade, default path): wasm-opt left the module's bytes as they were, so its upgrades cross
nothing`, and fails.

The second and the third were run on the function alone, on modules that were staged by hand.

## What was run by hand and is not in the script

The same crossing between the two paths, on PocketIC 15.0.0, with the modules of the tree as it was:

| The two kinds | First the one | First the other |
|---|---|---|
| default path without `wasm-opt`, plain path without it | 1,154 ok, 0 failed | 1,154 ok, 0 failed |
| release build, plain path after `wasm-opt` | 1,154 ok, 0 failed | 1,154 ok, 0 failed |

So a module of either path takes the memory of a module of the other, which the documents said from the dumps
(the names' order, and the same lines of types). The script does not run it: the question was about `wasm-opt`.
One more call of `crossed` would.

## What this step does not check

- **Other flags, another version, another tool.** The check is with the flags of the release build,
  `-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`, and version 133 of Binaryen. A tool that
  takes custom sections away takes away the one that the system asks of a module that is to get a kept memory.
- **Upgrades that the case file does not have.** The crossing is of the 209 upgrades of `cases.txt`, in the
  order in which they come.
- **A fault that only this check sees.** The planted fault is seen by four other cases too. What the check is
  there for is a difference between the two kinds that no case pins: a type that the two lay out differently
  under one fingerprint, or a heap that they lay out differently. Neither can be planted by a change of a
  module's bytes, and `wasm-opt` has no way to make one.
- **The hand-written modules after `wasm-opt`** are in the crossing as every module is, and nothing more is
  checked of them.

## What changed

| File | Change |
|---|---|
| `canisters/check.sh` | The function `crossed` and its two calls, at the end; a sentence of the head comment |
| `README.md` | A paragraph in "Kept modules" on `wasm-opt`; two sentences on the check in "Tests" |
| `NOTES-upgrades-step-8.md` | These notes |

## Same bytes

The step changes no file that a build reads. The build leaves 323 files that are modules or dumps, and each has
the sha256 that it had at the last full run of step 7. Rule R18 needs no exception.

## Checks at the tip

In one run, on PocketIC 15.0.0, on the tree of this step before these notes, which no build reads:

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...`, with the proofs | passes |
| `bazel test //tools/wasm/...` | 355 pass, each from the cache: the step changes nothing that a test reads |
| `tests/check.sh` | 397 ok, 0 failed |
| `canisters/check.sh` | 5,234 ok, 0 failed: the 5,230 of step 7 and the four lines of `crossed` |
| `canisters/measure.sh` | `ok measure` |

**Not run:** `tests/machine.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`, since the step changes
nothing that they read.

## For `BACKEND.md`

1. **12.5, `wasm-opt`.** It changes neither what a kept module leaves in the memory nor what it expects there,
   and a module after it takes the memory of a module without it, and the other way round.
2. **11.10, "Not tested".** "The cases run the modules of all four builds" can go on: and across `wasm-opt` on
   each path, in both directions. The crossing between the two paths was run by hand, with the counts above.
3. **16.4, `canisters/check.sh`.** The cases across `wasm-opt`: on each path a folder with every module without
   `wasm-opt` and after it, every upgrade to the other kind, once from each kind of install.
4. **16.5, the counts.** `canisters/check.sh` has 5,234: the four lines of `crossed` more.
5. **18, limits.** Other flags of `wasm-opt`, another version of Binaryen and another tool that rewrites a module
   are not checked.
