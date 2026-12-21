# Spike, step 4: the compiler's own passes in front of the emitter

The spike of `SPIKE-compiler-passes.md` (commit `b00d68afb`, on step 3), lifted onto step 4, with a canister built from the optimized MIR and measured with the benchmark. It is still a spike: the commands are marked SPIKE, and no theorem is stated.

## Branches

- `spike/compiler-passes-step-4`, on `wasm-backend-step-4` (`eac9fbda4`): the lift (part 1) and `canister-o3` (part 2).
- `spike/compiler-passes-bench`, on `wasm-backend-bench-stacked` (`eceacedc3`): the same commits, cherry-picked, and `bench/o3.sh` (part 3). It has the rotate and `memory.fill` lowering and the benchmark.

## Part 1: the lift

`b00d68afb` was cherry-picked with `-x`, so its author and origin stay. The one conflict was in `src/main.rt`: the usage text and the command match, where step 4 had added `dump-canister` and `canister`. Both sets of commands are kept. The author's `SPIKE-compiler-passes.md` and `spike/spike.tsv` are unchanged.

`spike/spike.sh` now knows step 4's `trap` expectation: such a program passes when wasmtime fails with `unreachable`. Its output on step 4 is `spike/spike-step-4.tsv`. That is step 4 without the rotate and fill lowering.

| | `compile` | `compile-o3` |
|---|---|---|
| Programs that give their expected result | 62 of 62 | 62 of 62 |
| Module bytes, all 62 | 111,518 | 45,114 |
| Fuel in wasmtime, the 59 that return | 350,349 | 210,387 |
| Fuel, `deep_frames` | 293,796 | 187,394 |
| Fuel, `compare_bytes` | 6,489 | 1,150 |
| Fuel, `array_value` | 4,100 | 2,203 |

Under `compile-o3`, 41 programs fold to a constant (fuel 2). These are:
- `const_status`, `unit_main`, `arith32`, `arith64`, `narrow`, `compare`, `switch`, `shifts`, `bools`, `division`, `casts`;
- `storage`, `struct_value`, `struct_ref`, `enum_match`, `array`, `statics`, `tuple`, `nested`, `array_of_structs`, `enum_in_memory`, `option_ref`, `static_ref`;
- `fill_bytes`, `zero_sized`, `static_repeat`, `big_length`;
- `gen_fn`, `gen_size`, `gen_shapes`, `gen_struct`, `trait_static`, `trait_super`, `closure`, `drop_glue`, `mem_swap`, `ptr_ops`;
- `slice_iter`, `option_tools`, `insertion_sort`, `iter_tools`.

The three that trap (`aborts`, `panic_swap`, `panic_unwrap`) still trap both ways.

## Part 2: a canister of one method from optimized MIR

The compiler's whole-program passes keep what one `main` reaches. So one method is built at a time, from a wrapper crate whose `main` calls it (`spike/wrappers`):

    mir_to_wasm canister-o3 SYMBOL CRATE OUTPUT MIR...
    mir_to_wasm dump-canister-o3 SYMBOL CRATE MIR...

`canister-o3` (`src/o3.rt`):
1. It reads the import functions and their rows from the units as given, as `canister::plan` does. That code is now `canister::check_imports`, and `plan` calls it, so `canister` gives the same bytes. Each import function's body is one call of its adapter, a function without MIR, and the adapter's id is added with the same row.
2. It runs `optimized_mir` as `compile-o3` does.
3. It walks from `main` alone, with the canister's linking: `ic0.trap` as import 0, the rows reached, and the panic path through `ic0.trap`.
4. It exports SYMBOL's export name as one extra function that calls `main` and drops its status (`lower::module_with_extra`; `module_of` is unchanged).

**Its limit:** the module has one method, and it is right for one call on a freshly installed canister. The optimizer may fold a static that `main` reads, as if no earlier call had written it. Each benchmark query is such a call. `counter`, whose methods share a static, is not.

The wrappers are libraries with a `pub fn main`, not `rattle_binary`s. A binary needs `cc_deps = []`, and it is then linked natively against the `ic0` functions, which only the IC has.

The planning session's four points, checked:
- **Right: the entry points are not roots.** The optimizer keeps what `main` reaches. The dumps show only `main`, with every method inlined into it, and the functions that weren't inlined.
- **Wrong: a `main` returning unit is accepted.** The optimizer takes `pub fn main()` and gives it a `U8` result, status 0, as for `unit_main` in part 1. An entry point would still not do as `main`: it is a `pub extern "C" fn`, and the wrapper calls it.
- **Right: the import function is inlined.** After the optimizer, `main` calls the adapter's id, a function without MIR. The import function is gone. With the adapter in the map, the walk reaches the same rows.
- **Right in principle, and not tested: folding the statics is right only for one call on a fresh canister.** No `counter` method was built.

Proof, against the cases of `canisters/cases.txt`, in PocketIC: `hello`'s `greet` (2 cases), and `echo`'s `echo` (5 cases, the trap `argument too long` included) and `size` (2 cases). All 12 pass. The modules are 203, 603 and 511 bytes. `dump-canister-o3 canister_query_greet hello_greet` prints:

    instances: 1 of 1 functions
    imports: 3
      import 0 ic0.trap
      import 1 ic0.msg_reply_data_append
      import 2 ic0.msg_reply
    exports: 1
      export canister_query greet = fn 1, which calls fn 0 and drops its status
    fn 0 hello_greet::main() -> U8
      let _0: NonNull
      let _1: Unit
      let _2: Unit
      frame size 0
      Block
        _0 = StaticPointer(ItemId { hash: 15430481793458526201 })
        _1 = call import 1 ic0.msg_reply_data_append(_0, const Usize 5)
        _2 = call import 2 ic0.msg_reply()
      Return const U8 0

    static hello::HELLO at 1114112, 5 bytes: 68 65 6c 6c 6f

The change to the tool:
- `src/o3.rt`: 112 lines.
- `src/main.rt`: two commands, and the optimizer's error now carries the `BuildError`.
- `src/canister.rt`: `check_imports` split out.
- `src/lower.rt`: `module_with_extra`.
- `render` and `calls` made public.

Nothing in the compiler changed beyond `optimized_mir` of `b00d68afb`.

## Part 3: the benchmark

`bench/o3.sh` (branch `spike/compiler-passes-bench`) builds each method four ways:
- `canister` on the whole crate;
- that after `wasm-opt -O3`;
- `canister-o3` from its wrapper;
- that after `wasm-opt -O3`, with the flags used everywhere.

It plays them in PocketIC and checks every checksum and digest: all are exact in all four builds. Counts are of the kernel, and warm for SHA-256. `cost` is the counter at the end of its message. The Motoko column is copied from `bench/README.md`: `_wrapping` for the six tasks, and `fromBlob` for SHA-256, after wasm-opt. The number of record is the count after wasm-opt.

| Task | Rattle, opt | Rattle o3, opt | o3 / today | Rattle, raw | Rattle o3, raw | Motoko, opt | Rattle o3 / Motoko |
|---|---|---|---|---|---|---|---|
| `empty` | 200 | 200 | 1.00 | 210 | 200 | 200 | 1.00 |
| `mix` | 21,000,218 | 21,000,611 | 1.00 | 54,000,235 | 30,000,763 | 21,000,224 | 1.00 |
| `gcd` | 10,783,819 | 10,784,205 | 1.00 | 16,194,918 | 14,145,626 | 13,294,334 | 0.81 |
| `primes` | 8,856,237 | 8,614,745 | 0.97 | 11,550,355 | 11,497,675 | 9,523,310 | 0.90 |
| `collatz` | 18,587,248 | 18,587,641 | 1.00 | 39,614,093 | 39,614,621 | 18,607,254 | 1.00 |
| `fib` | 2,400,975 | 2,325,953 | 0.97 | 3,601,374 | 3,601,370 | 3,526,337 | 0.66 |
| `xorshift` | 27,000,218 | 27,000,611 | 1.00 | 40,000,235 | 44,000,763 | 27,000,224 | 1.00 |
| `sha256`, empty | 6,493 | 6,352 | 0.98 | 24,807 | 11,388 | 9,329 | 0.68 |
| `sha256`, `abc` | 6,580 | 6,421 | 0.98 | 24,960 | 11,475 | 12,109 | 0.53 |
| `sha256`, 0..31 | 7,421 | 7,088 | 0.96 | 26,439 | 12,316 | 14,384 | 0.49 |
| `sha256`, 100..154 | 8,088 | 7,617 | 0.94 | 27,612 | 12,983 | 16,721 | 0.46 |
| `sha256_loops`, empty | 13,893 | 12,254 | 0.88 | 45,424 | 20,789 | 9,329 | 1.31 |
| `sha256_loops`, `abc` | 13,980 | 12,323 | 0.88 | 45,577 | 20,876 | 12,109 | 1.02 |
| `sha256_loops`, 0..31 | 14,821 | 12,990 | 0.88 | 47,056 | 21,717 | 14,384 | 0.90 |
| `sha256_loops`, 100..154 | 15,488 | 13,519 | 0.87 | 48,229 | 22,384 | 16,721 | 0.81 |
| `cost` (`library`) | 2,018,586 | 254,305 | 0.13 | 3,007,975 | 346,238 | - | - |

Module bytes, raw → after wasm-opt:
- Today, the whole crates: `bench` 2,476 → 1,332, `sha256` 39,835 → 13,009 (both versions and two probes), `library` 14,019 → 7,379.
- From optimized MIR, one method each:
  - `empty` 751 → 498;
  - the six tasks 996 to 1,063 → 564 to 596;
  - `sha256` 32,259 → 10,008;
  - `sha256_loops` 7,147 → 3,248;
  - `cost` 4,160 → 2,311.

**No task folded.** Every count from optimized MIR is far above `empty`'s. The kernels sit between two calls of `ic0.performance_counter`, which the optimizer can't move. Nothing was refused.

What the numbers say:
- **Scalar loops gain nothing after wasm-opt.** wasm-opt already does what the MIR optimizer does there. Before wasm-opt the optimized MIR is often much better: `mix` 54.0 → 30.0 million, `sha256` 24,807 → 11,388. `xorshift` is the exception, 40.0 → 44.0 million raw.
- **Data in memory gains some.** The loop version of SHA-256 saves 12-13 % and the written-out one 2-6 %.
- **`cost` gains eightfold.** Its sort still runs: the dump of the optimized `cost` has 12 loops. What goes is the calls and the copies of slices and arrays between frames, which wasm-opt can't see through. The count is of the whole message, so it includes about 80,000 instructions of PocketIC's page charge both times.

## Part 4: the sort, verified

`cost` was not verified: its input is known when the module is built, and nothing checks its reply. `bench/generic.rt` measures the same code on input it gets at run time. It copies `sort` and `largest` from `canisters/library.rt` as they are, and has three queries: `sort`, `sum` and `max`. Each one:
1. copies the argument into a buffer of 64 bytes;
2. reads the counter;
3. runs its kernel;
4. reads the counter again;
5. replies with the difference as 8 bytes, least significant first, and then the result.

`bench/o3-generic.sh` builds the four modules of `o3.sh`, through the wrappers `generic_sort_bytes`, `generic_sum` and `generic_max`. It plays the queries of `bench/generic-cases.txt` and checks every result against what Python computes from the argument: the sorted bytes, the sum, the largest byte. A wrong result fails the run; a copy of the script that expects the bytes in reverse order fails on all 16 sorts.

The inputs:
- the bytes 64 down to 1, the data of `cost`;
- a permutation of 0..63 drawn once with a fixed seed and written down in the cases file;
- the bytes 0..63 in order;
- the first 16 bytes of the permutation.

`sum` and `max` get the permutation, and `max` also gets no bytes. Every result is right in all four builds, and two more runs gave the same counts. Swaps are the inversions of the input, counted by the script.

| Method | Input | Swaps | Today, raw | Today, opt | o3, raw | o3, opt | o3 / today, opt | Today per swap, opt | o3 per swap, opt |
|---|---|---|---|---|---|---|---|---|---|
| `sort` | descending | 2,016 | 2,925,377 | 1,943,026 | 264,154 | 172,920 | 0.09 | 963.8 | 85.8 |
| `sort` | random | 1,116 | 1,650,113 | 1,083,819 | 150,222 | 97,954 | 0.09 | 971.2 | 87.8 |
| `sort` | ascending | 0 | 33,929 | 9,619 | 5,350 | 3,198 | 0.33 | - | - |
| `sort` | random16 | 72 | 111,377 | 71,662 | 10,906 | 7,176 | 0.10 | 995.3 | 99.7 |
| `sum` | random | - | 52,456 | 31,004 | 3,207 | 2,358 | 0.08 | - | - |
| `max` | random | - | 62,867 | 23,963 | 6,634 | 4,654 | 0.19 | - | - |
| `max` | empty | - | 1,574 | 1,125 | 235 | 223 | 0.20 | - | - |

Per swap is the whole count over the swaps, so it includes the comparisons that end each inner loop: 63 of them cost 9,619 today and 3,198 optimized, on the sorted input.

**Against `cost`.** The verified sort of the descending bytes costs 1,943,026 today and 172,920 optimized. `cost` minus PocketIC's page charge of about 80,000 gave about 1.94M and 174k. So `cost` did measure the sort, and its input was not folded away. Without the page charge, the gain is elevenfold (0.09), not eightfold, and it holds on input the module can't know.

**Functions.** `canister` makes one module for the crate's three methods: 55 functions, 18 after wasm-opt. `canister-o3` makes one module for `sort`: 4 functions, 1 after wasm-opt, the export itself with everything inlined.

**The inner loop.** In today's module after wasm-opt, the inner loop is in the export, but per swap it calls two functions:
- a function that compares two bytes and writes the `Ordering` to a frame in memory (`u8`'s `cmp`; 69 instructions);
- twice, a function that copies the 16-byte slice into a new frame to read its length (`len`; 23 instructions).

The swap itself is inlined. Around it, the loop opens two frames of 128 and 16 bytes on the shadow stack, and copies slices between them with five `memory.copy` of 16 bytes. That is about 320 instructions in the text per swap.

The optimized module's loop has no call and no frame. It loads both bytes, compares them in locals, checks one bound, and swaps with two loads and two stores: about 60 instructions in the text, with a panic path that is only taken out of bounds.

Measured per swap, the two are 964 and 86, about 3 and 1.4 times their text. I did not trace that difference. The likely cause, unverified, is that the replica charges more than one instruction for a call or a `memory.copy`.

## What a real canister of several methods still needs

Every entry point has to be a root of the optimizer, beside or instead of `main`, and the methods' statics must not be folded. The pruning pass already takes extra roots (`prune_from(crates, main, roots)` in `compiler/backend/build/src/optimize.rt`, used for the descriptors' copies). But `optimized_mir` gives it only those copies, and `fold_loads` folds the loads of statics as if `main` were the only code that runs.

The compiler's own `tests/ffi/library` keeps its exported functions in its whole-program `o3` build (`joined_test` with `whole_program = True`) by another path:
- `rattle object -O3 --whole-program` merges the crates in `as_one` (`compiler/cli/rattle/src/bodies.rt`), with roots `main` plus every crossing that `driver::add_crossings` finds.
- `Bodies::program(crates, roots)` keeps what those reach.

So the exports survive because they are roots. This was read, not run. A canister built that way would pass its entry points as roots, and would need the statics' loads left alone or folded only for statics that nothing writes.

## Not checked

- A method that shares a static with another, such as `counter`'s.
- `canister-o3` on a canister whose import isn't reached through its import function's body, for example one called through a pointer.
- The theorem: `optimized_mir` states none.
- Time and memory of the optimizer on the 32 KB written-out SHA-256: it ran in seconds and wasn't measured.
- Whether `fold_loads` folded anything in the benchmark: no static is read between its counters, except `sha256_loops`' `K`.
