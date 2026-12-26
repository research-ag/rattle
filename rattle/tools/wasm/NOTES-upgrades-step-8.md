# Upgrades that keep state, step 8: a check across `wasm-opt` and across the two paths

The plan of [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md) ended with step 7. This step came after it,
from a question: does an upgrade with `keep` still work when the module went through `wasm-opt`, or does
`wasm-opt` change the layout of the memory?

It works, and `wasm-opt` does not change the layout. The same holds between the two paths: a module of the
default path takes the memory of a module of the plain path, and the other way round. The step adds the check
that says both, and changes nothing else: no line of the tool, of the library or of a canister, and no case.

The step has two commits of the script. The first, `9163a9644`, has the check across `wasm-opt`. The second,
`e0511e7e8`, adds the crossing between the two paths, which until then was run by hand.

## Why the build cannot change the layout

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

The two paths differ before the tool: the default path runs the compiler's MIR optimizer and the plain path
does not. The code differs, and so does the order in which it reaches the statics. The areas, a static's name
and the description of its type do not: the tool gives each kept static its slot in the order of the names, and
`canisters/check.sh` compares the lines of types in the dumps of `shapes` on both paths.

## What was tested before

Every case, and so every upgrade, runs in all four builds. In each of those runs the two modules of an upgrade
are of one build. An upgrade from a module without `wasm-opt` to one after it was not run, and that is what a
canister meets whose first module was installed as the tool wrote it. Nor was an upgrade from one path to the
other.

## The check

`canisters/check.sh` has a function `crossed`, which takes two folders of modules and the names of their kinds.

- A folder has every module twice, one file of each kind: `NAME__raw.wasm` without `wasm-opt` and
  `NAME__opt.wasm` after it, or `NAME__default.wasm` and `NAME__plain.wasm` for the two paths.
- The cases of `cases.txt` are played on it with other module names, which an `awk` program writes. An `install`
  is of one kind. An `upgrade` is to the kind that the canister does not run, and so the next one is back.
  A `status` case asks for the kind that is installed: the hash that the system gives then says which of the two
  files the upgrade took.
- It does that twice, with the installs of each kind. The two runs together have each upgrade of the case file
  in both directions.
- It counts the upgrades with `keep` that are taken and cross: both modules, the one that goes and the one that
  comes, have other bytes in the other kind. A run without one fails.
- Across `wasm-opt` it fails for each module that has the same bytes in both kinds: `wasm-opt` changes every
  module. Across the paths a module may be the same in both. The four hand-written modules are the same files
  there, and `hello` comes out of `wasm-opt` with the same bytes on both paths.

The script calls it four times, and it prints a line for each run, eight in all. Before a failing line come the
runner's lines of the cases that failed.

```
ok crossed (default path, first without wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (default path, first after wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (plain path, first without wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (plain path, first after wasm-opt): 1154 cases, 84 upgrades with keep to the other kind
ok crossed (without wasm-opt, first the default path): 1154 cases, 68 upgrades with keep to the other kind
ok crossed (without wasm-opt, first the plain path): 1154 cases, 68 upgrades with keep to the other kind
ok crossed (after wasm-opt, first the default path): 1154 cases, 68 upgrades with keep to the other kind
ok crossed (after wasm-opt, first the plain path): 1154 cases, 68 upgrades with keep to the other kind
```

In a run 102 upgrades are taken, 84 of them with `keep`. Across the paths 16 of the 84 are to or from a
hand-written module, which is the same on both, so 68 cross. The other 18 upgrades are with `replace` or without
a word. Among them are those of `vault` that read a save: a save that a module of one kind wrote is read by a
module of the other. The 107 upgrades that are refused ask for the other kind too, and are refused with the same
texts.

A run takes about 13 seconds here, so the eight take under two minutes.

## The check fails where it should

The rule is that a new check fails before the change that it tests. This check tests no change: on the modules
of the tree as it was, `3cf41481e`, it passes at once, and that was the answer to the question. So the faults are
planted in what the check reads.

**A `wasm-opt` that changes what a kept module leaves.** A script named `wasm-opt`, first on the `PATH`, runs the
real one and then changes one constant in its output: the head of the record, `ratlkept` as a number, becomes the
next number in the two places where a kept module has it. A module after this `wasm-opt` writes and expects
another head; 44 of the 66 modules have the constant. The whole of `canisters/check.sh` then gives 5,223 ok and
815 failed, on PocketIC 15.0.0:

| Lines that fail | Where | What they say |
|---:|---|---|
| 8 | the release build and the plain path after `wasm-opt`, 4 each | `query ke record`, twice, and the same of `kd` and of `kn`: the cases that read the record's first bytes through `kept_peek` get `73` for `72` |
| 1 | `same replies (release, plain)` | the same four lines |
| 792 | the four runs across `wasm-opt`: 196, 200, 196 and 200 cases | first `upgrade kc counter_kept__opt - keep`, not taken: `kept: the memory has no record and is not new` |
| 4 | their four lines of `crossed` | `958 cases passed` and `954 cases passed` |
| 8 | the two runs across the paths after `wasm-opt`, 4 each | the four cases of the first row: both kinds are after the faulty `wasm-opt`, and agree |
| 2 | their two lines of `crossed` | `1150 cases passed` |

The two runs across the paths without `wasm-opt` pass: no module of theirs went through it. Without the new
check the fault shows in 9 lines, because four cases pin the head's bytes. No fault was found that the new check
alone sees; `What this step does not check` says more.

**One path with another head.** The same change in the plain path's modules, by hand: alone they pass 1,150
cases and fail the four that pin the head. Crossed with the default path's modules, the two runs fail 196 and
200 cases, the first of them `upgrade kc counter_kept__plain - keep` with the text above.

**The crossing taken out.** With `to = from` in the `awk` program every upgrade is to the installed kind. Both
runs then fail with `1154 cases passed; 0 upgrades with keep are to the other kind`, across `wasm-opt` and across
the paths. On the modules of the first fault the run of `opt` modules then passes 1,150 cases: it fails the 4
that pin the head and not 200. So what the fault shows in the crossed runs comes from the crossing.

**One folder for both kinds,** which is a `wasm-opt` that changes nothing, or a path that was staged twice.
Across `wasm-opt` the function prints 66 lines such as `FAILED crossed (handmade, default path): the same bytes
without wasm-opt and after wasm-opt`, and both runs fail on the count. Across the paths, where a module may be
the same, both runs fail on the count alone: `0 upgrades with keep are to the other kind`.

All but the first were run on the function alone, on modules that were staged by hand.

## What this step does not check

- **Other flags, another version, another tool.** The check is with the flags of the release build,
  `-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`, and version 133 of Binaryen. A tool that
  takes custom sections away takes away the one that the system asks of a module that is to get a kept memory.
- **Upgrades that the case file does not have.** The crossing is of the 209 upgrades of `cases.txt`, in the
  order in which they come.
- **Both crossings at once.** No run has an upgrade from the default path without `wasm-opt` to the plain path
  after it, or from the release build to the plain path without it.
- **A fault that only this check sees.** The planted fault is seen by four other cases too. What the check is
  there for is a difference between the two kinds that no case pins: a type that the two lay out differently
  under one fingerprint, or a heap that they lay out differently. Neither can be planted by a change of a
  module's bytes.
- **The hand-written modules** are in the crossing as every module is, and nothing more is checked of them.
  Across the paths they are the same files, so their upgrades cross nothing there.

## What changed

| File | Change |
|---|---|
| `canisters/check.sh` | The functions `kind_words` and `crossed` and four calls, at the end; a sentence of the head comment |
| `README.md` | A paragraph in "Kept modules" on `wasm-opt` and on the two paths; sentences on the check in "Tests" |
| `NOTES-upgrades-step-8.md` | These notes |

## Same bytes

The step changes no file that a build reads. The build leaves 323 files that are modules or dumps, and each has
the sha256 that it had at the last full run of step 7. Rule R18 needs no exception.

## Checks at the tip

In one run, on PocketIC 15.0.0, on the tree of `e0511e7e8` in what a build or a script reads:

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...`, with the proofs | passes |
| `bazel test //tools/wasm/...` | 355 pass, each from the cache: the step changes nothing that a test reads |
| `tests/check.sh` | 397 ok, 0 failed |
| `canisters/check.sh` | 5,238 ok, 0 failed: the 5,230 of step 7 and the eight lines of `crossed` |
| `canisters/measure.sh` | `ok measure` |

The step's first form, with the four runs across `wasm-opt` alone, had 5,234 in the same checks.

**Not run:** `tests/machine.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`, since the step changes
nothing that they read.

## For `BACKEND.md`

The document took in the step's first commit with `f6d4e3f73`. These items say what the whole step gives. The
second is new with the crossing between the paths, and so are the counts and the pairs of the third to the fifth.

1. **12.5, `wasm-opt`.** It changes neither what a kept module leaves in the memory nor what it expects there,
   and a module after it takes the memory of a module without it, and the other way round.
2. **9 and 11.10, the two paths.** "A module of either path lays out a new memory the same way" now has runs
   behind it: a module of either path takes the memory of a module of the other.
3. **11.10, "Not tested".** "The cases run the modules of all four builds" can go on: and across `wasm-opt` on
   each path and across the paths without `wasm-opt` and after it, in both directions. Not both crossings at
   once.
4. **16.4, `canisters/check.sh`.** The crossed cases: a folder with every module in two kinds, every upgrade to
   the other kind, once from each kind of install; four pairs of kinds.
5. **16.5, the counts.** `canisters/check.sh` has 5,238: the eight lines of `crossed` more.
6. **18, limits.** Other flags of `wasm-opt`, another version of Binaryen and another tool that rewrites a module
   are not checked.
