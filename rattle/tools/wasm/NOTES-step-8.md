# Notes on step 8: the rotate-fill branch on the line of steps

What the session that built [`BRIEF-step-8.md`](BRIEF-step-8.md) found. The base is `a29f2a5fa`: step 7's tip `94f883a86` with the brief added. Counts are on PocketIC 15.0.0, release build unless a table names the four builds: plain (`canister-plain`), plain after `wasm-opt`, default (`canister`) without `wasm-opt`, and release.

## 1. Result

| Commit | What |
|---|---|
| `480320cf0` | T1, merge commit: `wasm-backend-lowering-rotate-fill` at `ca954797f` |
| this one | T3: these notes |

There is no T2. The user decided in this session not to merge `wasm-backend-icrc1` into the line of steps: "I don't want to merge wasm-backend-icrc1 into anything. I want to keep it open and rebase it or merge new steps into it. After step 8 is done it should live on top of step 8." So the Candid crate, `candid_demo`, `icrc1_ledger`, the three new rows of the system API, `caller` and `time` in `ic0.rt`, and the runner's Candid text, sender, `advance`, `$START` and `$NOW` stay on that branch. Before this step, on the user's word, the branch was rebased onto step 7 and force-pushed: it is now `3baaaac54`, three commits on `94f883a86`, and all four checks passed on it. It is to be rebased onto step 8 once step 8 is done.

| Check | Step 7 | Now | What was added |
|---|---|---|---|
| `bazel test //tools/wasm/...` | 275 | **281** | `rotates` and `repeat_fill`, each natively, from the baseline and in the interpreter |
| `tests/check.sh`, `ok` lines | 352 | **360** | the two programs in four builds |
| `canisters/check.sh`, `ok` lines | 708 | **708** | nothing: no canister came in |
| `canisters/measure.sh` | `ok measure` | `ok measure` | |

All exit 0. Only files under `rattle/tools/wasm/` differ from the base. `rotates` gives 88 and `repeat_fill` 66 in all four builds.

**T0.** Kept in the session's scratch directory, not committed: 194 modules, 186 dumps (all four dump commands of the programs of `PROGRAMS` and of the canisters of `CANISTERS`), and the output of `measure.sh` at the base, `ok measure`.

**Before the merge, on step 7's tool** (its `src/` and `encoder/` in a scratch build, restored after): `rotates` is refused on both paths.

```
compile:       error: rotates::main: unsupported MIR: Binary RotateRight on Int(U32)
compile-plain: error: core::num::bits::impl-u32-2::rotate_right: unsupported MIR: Binary RotateRight on Int(U32)
               error: core::num::bits::impl-u32-2::rotate_left: unsupported MIR: Binary RotateLeft on Int(U32)
               error: core::num::bits::impl-u64-2::rotate_right: unsupported MIR: Binary RotateRight on Int(U64)
               ... (and the other rotates of 32 and 64 bits)
```

`repeat_fill` needs no new form and compiles there. Its plain module holds **0** `memory.fill` on step 7's tool and **7** after T1 (`wasm-tools print`).

## 2. The merge

Three files conflicted, each with two additions side by side; no conflict meant deciding how something is lowered.

- `src/lower.rt`: step 6's `is_positive_constant` (the guard of a `Bulk` of size 0) and the branch's `uniform_byte` (whether a constant's bytes are all the same), at the same place. Both kept. The lowering of `Repeat` and of the shifts merged without a conflict.
- `tests/BUILD.bazel`: `rotates` and `repeat_fill` after step 7's programs, in `PROGRAMS` and in `WASM`, inside the merge commit, since the merge would not build its own programs' tests otherwise.
- `README.md`: the lines of what is supported, from step 7, with the branch's clauses on `RotateLeft`/`RotateRight` and on `Repeat` as one `memory.fill` added.

No commit after the merge was needed.

## 3. R18: the modules that changed

Every dump is the same bytes as at T0; only the four dumps of the two new programs are new. These modules changed. In each, `memory.fill` rose (`wasm-tools print`, before → after) and the MIR holds that many or more `Repeat`s of a constant (the dump of the same path; for `generic`, which has no dump among the kept files, `dump-canister` and `dump-canister-plain` were run by hand: 12 each).

| Module | Default path | Plain path |
|---|---|---|
| `array_value` | 0 → 1 | 0 → 1 |
| `transmute` | 0 → 1 | 0 → 1 |
| `swap_large` | 0 → 2 | 0 → 2 |
| `insertion_sort` | unchanged | 0 → 5 |
| `iter_tools` | unchanged | 0 → 5 |
| `panic_swap` | 0 → 6 | 0 → 5 |
| `panic_unwrap` | 0 → 6 | 0 → 5 |
| `copy_bulk` | 0 → 4 | 0 → 4 |
| `copy_overlap` | 0 → 3 | 0 → 1 |
| `fill_empty` | 3 → 4 | 1 → 2 |
| `heap_align` | 1 → 7 | 1 → 6 |
| `heap_program` | 7 → 9 | 1 → 3 |
| canister `echo` | 0 → 2 | 0 → 3 |
| canister `counter` | 0 → 7 | 0 → 7 |
| canister `library` | 0 → 10 | 0 → 10 |
| canister `generic` | 0 → 12 | 0 → 12 |
| canister `chain` | unchanged | 0 → 1 |
| canister `buffer` | 1 → 9 | 1 → 9 |
| canister `journal` | 1 → 10 | 1 → 10 |
| canister `buffer_heap` | 5 → 15 | 1 → 11 |
| canister `journal_heap` | 2 → 13 | 1 → 12 |
| canister `pool` | 1 → 3 | 1 → 4 |

That is step 5's list (`array_value`, `transmute`, `swap_large`, `insertion_sort`, `iter_tools`, `panic_swap`, `panic_unwrap`, `echo`, `counter`, `library`, `generic`) and the modules of steps 6 and 7 that hold such a `Repeat`: 42 modules in all. No other module changed. A `memory.fill` that was there before comes from `Bulk` fills and the page runtime's clearing.

## 4. Measurements (section 6)

The count of record, `generic` `sort` of 64 descending bytes, release build: **186,778** before and after.

Every row of `measure.sh` that changed, release build (all four builds are in the script's output):

| Row | Before | After |
|---|---|---|
| `library` `cost` (whole message) | 189,300 | 188,433 |
| `buffer` `sorted`, 64 descending bytes | 188,011 | 187,146 |
| `buffer` `boxes`, n = 1 | 3,871 | 3,739 |
| `buffer` `boxes`, n = 1,001 | 112,903 | 112,771 |
| `buffer` `squares`, n = 1,000 | 66,792 | 66,660 |
| `buffer` `squares`, n = 100,000 | 6,164,359 | 6,164,227 |
| `journal` `fill` 100,000 | 4,843,250 | 4,843,369 |
| `journal` memory after install, bytes | 1,200,862 | 1,200,630 |
| `journal` memory after `fill` 100,000 | 1,594,078 | 1,593,846 |
| `journal` memory after `churn` 10 | 2,249,438 | 2,249,206 |
| `journal_heap` `fill` 100,000, round 1 | 4,889,619 | 4,889,740 |
| `journal_heap` `fill` 100,000, rounds 2 and 3 | 4,701,751 | 4,701,870 |
| `journal_heap` memory after install | 1,295,044 | 1,294,758 |
| `journal_heap` memory after `fill`, rounds 1 to 3 | 6,341,316 | 6,341,030 |
| `journal_heap` memory after `churn` 10, rounds 1 to 3 | 8,438,468 | 8,438,182 |
| `journal_heap` memory after `spread` 20, rounds 1 to 3 | 18,399,940 | 18,399,654 |

`library` `cost` is 867 lower, as on step 5 (269,284 → 268,417). The rows of `generic` other than `cost` are unchanged. The memory sizes are a few hundred bytes smaller, all by the same amount within a canister: the module is smaller. `journal`'s and `journal_heap`'s `fill` cost about 120 more instructions per message, in the release build and on the other paths alike; this step did not find out where.

The rows of section 6 about `candid_demo` and `icrc1_ledger` (module sizes, memory, `icrc1_transfer` and `icrc1_balance_of`) are not measured: those canisters are not on this branch (section 1).

## 5. Where this step differs from the brief

- **No T2.** By the user's decision (section 1). With it go: the refusal of `icrc1_ledger` on step 7's tool, the eleven-row system API table, the runner's new crate `candid_parser`, and the rows of section 8 of the brief that name Candid, the ledger, the runner's case file or eleven rows. Of that section, what applies is: 7.5, 7.9 (a `Repeat` of a constant of uniform bytes is one `memory.fill`), 7.6, 8 (rotates of 8 and 16 bits stay refused), 16.1 (the two programs), 16.5, 17, 18.3 for the rotate-fill branch only, and 19.
- **The lists of `tests/BUILD.bazel`** were fitted inside the merge commit, not after it: they were the conflict.

## 6. Open

- `wasm-backend-icrc1` is to be rebased onto this step, which then rewrites it again; pushing it needs a force-push.
- `wasm-backend-candid` (`1c55548e2`) is superseded by the rebased Candid commit on `wasm-backend-icrc1` and stays as it is.
- The ~120 extra instructions of `journal`'s `fill` are not explained.
