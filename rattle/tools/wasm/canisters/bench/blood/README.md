# Measurement: Blood, compiled to wasm32, on the benchmark's kernels

Measured on 26 December 2026. This is a measurement. Nothing here is designed or proposed.

Blood (`anomalyco/blood`) is a language whose compiler goes through LLVM, by way of Clang, and can write a freestanding wasm32 module. The benchmark's kernels, `bench.rt` and `sha256.rt`, were written again in Blood, built as canisters and counted on PocketIC 15.0.0 by the Internet Computer's performance counter, beside the two Rattle modules of [`../mid`](../mid/README.md).

## Result

Instructions between the two reads of `performance_counter(0)` around each kernel, on PocketIC 15.0.0. One counter for every number on this page. Every checksum and every digest is right in every column. The last two columns divide by *Rattle*.

| Kernel | Rattle | Rattle, from Mid | Blood as written | Blood after `wasm-opt` | Blood, wrapping, as written | Blood, wrapping, after `wasm-opt` | Blood / Rattle | Blood, wrapping / Rattle |
|---|---|---|---|---|---|---|---|---|
| `empty` | 200 | 200 | 200 | 200 | 200 | 200 | 1.00 | 1.00 |
| `mix` | 21,000,218 | 18,000,213 | 13,000,218 | 12,600,218 | 13,000,308 | 12,600,308 | 0.60 | 0.60 |
| `gcd` | 10,783,819 | 10,772,223 | 9,891,509 | 8,571,779 | 9,441,581 | 8,121,851 | 0.79 | 0.75 |
| `primes` | 8,614,359 | 8,908,838 | 11,673,294 | 11,106,216 | 8,288,632 | 8,288,632 | 1.29 | 0.96 |
| `collatz` | 18,587,248 | 20,542,195 | 45,085,314 | 33,797,234 | 18,787,958 | 18,787,958 | 1.82 | 1.01 |
| `fib` | 2,400,975 | 2,990,232 | 3,901,474 | 3,433,615 | 2,343,667 | 2,100,881 | 1.43 | 0.88 |
| `xorshift` | 27,000,218 | 25,000,213 | 16,750,218 | 16,750,218 | 16,750,308 | 16,750,308 | 0.62 | 0.62 |
| `sort_none` | 200 | 200 | 200 | 200 | 200 | 200 | 1.00 | 1.00 |
| `sort_insertion` | 23,448,114 | 11,605,843 | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 | 0.31 | 0.31 |
| `sort_insertion_indexed` | 21,183,495 | 8,837,956 | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 | 0.35 | 0.35 |
| `sort_unstable` | 885,442 | 517,327 | 172,762 | 169,078 | 172,762 | 169,078 | 0.19 | 0.19 |
| `sort_unstable_rising` | 58,484 | 32,229 | 43,225 | 42,217 | 43,225 | 42,217 | 0.72 | 0.72 |

SHA-256, the second of the two runs that each query makes of one message:

| SHA-256, second run | Rattle | Rattle, from Mid | Blood as written | Blood after `wasm-opt` | Blood, wrapping, as written | Blood, wrapping, after `wasm-opt` | Blood / Rattle | Blood, wrapping / Rattle |
|---|---|---|---|---|---|---|---|---|
| unrolled, empty | 6,352 | 5,966 | 5,371 | 5,371 | 5,371 | 5,371 | 0.85 | 0.85 |
| unrolled, abc | 6,421 | 6,031 | 5,478 | 5,478 | 5,478 | 5,478 | 0.85 | 0.85 |
| unrolled, 0..31 | 7,088 | 6,044 | 5,507 | 5,507 | 5,507 | 5,507 | 0.78 | 0.78 |
| unrolled, 100..154 | 7,617 | 6,100 | 5,530 | 5,530 | 5,530 | 5,530 | 0.73 | 0.73 |
| loops, empty | 12,254 | 10,348 | 9,343 | 9,210 | 9,343 | 9,210 | 0.75 | 0.75 |
| loops, abc | 12,323 | 10,413 | 9,450 | 9,317 | 9,450 | 9,317 | 0.76 | 0.76 |
| loops, 0..31 | 12,990 | 10,426 | 9,479 | 9,346 | 9,479 | 9,346 | 0.72 | 0.72 |
| loops, 100..154 | 13,519 | 10,482 | 9,502 | 9,369 | 9,502 | 9,369 | 0.69 | 0.69 |

The columns:

- **Rattle**: *ours* of [`../mid/README.md`](../mid/README.md), the same file: `mir_to_wasm canister`, then `wasm-opt`. A wasm64 module. It checks no sum, product or shift as it runs.
- **Rattle, from Mid**: *theirs after `wasm-opt`* of that page, the same file. Also wasm64 and without those checks. It was not built again here.
- **Blood as written**: what `blood build` wrote for wasm32, with only the names of its imports and exports changed (below). This is Blood's default: `+`, `-` and `*` that overflow, a shift past the width and a division by zero stop the program, and so does an index out of range.
- **Blood after `wasm-opt`**: that through `wasm-opt -O3 --optimize-instructions --enable-bulk-memory --enable-simd`.
- **Blood, wrapping**: the same sources with `@overflow(wrap)` on every function of the package. `+`, `-` and `*` then wrap, as they do in the two Rattle columns. An index out of range and a division by zero still stop the program. The attribute is set function by function, so Blood's library keeps its own setting.

What the numbers say, and no more than that:

- **With its default checks Blood takes fewer instructions than Rattle on seven of the twelve kernels and on SHA-256, and more on three: `primes` (1.29), `fib` (1.43) and `collatz` (1.82).** The other two, `empty` and `sort_none`, do nothing between the two reads and take 200 everywhere.
- **Without the overflow checks the three are at 0.96, 0.88 and 1.01**, and no kernel takes more than 1.01 of Rattle's count. The kernels that the checks don't touch stay where they were: `mix` 0.60, `xorshift` 0.62, the two insertion sorts 0.31 and 0.35, SHA-256 0.69 to 0.85.
- **The library sort's 0.19 is not a like-for-like number.** Blood's `sort_unstable` sorts `u64` with a radix sort, which compares nothing; Rattle's is a quicksort. With Blood's comparison sort the count is 462,091, 0.52 of Rattle's (below).
- **`wasm-opt` changes little.** After it, five kernels of the default build and seven of the wrapping one have the count they had before, and so has the unrolled SHA-256. The largest change is `collatz` with checks, 45.1 to 33.8 million.
- **Against the Mid backend**, Blood without overflow checks takes fewer instructions on SHA-256 and on every kernel that does work but one, the library sort on rising input (42,217 against 32,229).

## More columns

The same counter. *Comparison sort* is `bench` with one call changed in two places: the library sort is called as `std.slice.sort_unstable_by(mut xs) { a, b => a.cmp(b) }`. *No vectors* is the default build made with `BLOOD_CPU=-mno-simd128`, and `wasm-opt` without `--enable-simd`.

| Kernel | Blood after `wasm-opt` | Blood, comparison sort, as written | Blood, comparison sort, after `wasm-opt` | Blood, no vectors, as written | Blood, no vectors, after `wasm-opt` |
|---|---|---|---|---|---|
| `empty` | 200 | 200 | 200 | 200 | 200 |
| `mix` | 12,600,218 | 13,000,218 | 12,600,218 | 13,000,218 | 12,600,218 |
| `gcd` | 8,571,779 | 9,891,509 | 8,571,779 | 9,891,509 | 8,571,779 |
| `primes` | 11,106,216 | 11,673,294 | 11,106,216 | 11,673,294 | 11,106,216 |
| `collatz` | 33,797,234 | 45,085,314 | 33,797,234 | 45,085,314 | 33,797,234 |
| `fib` | 3,433,615 | 3,901,474 | 3,433,615 | 3,901,474 | 3,433,615 |
| `xorshift` | 16,750,218 | 16,750,218 | 16,750,218 | 16,750,218 | 16,750,218 |
| `sort_none` | 200 | 200 | 200 | 200 | 200 |
| `sort_insertion` | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 |
| `sort_insertion_indexed` | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 | 7,325,618 |
| `sort_unstable` | 169,078 | 469,301 | 462,091 | 181,345 | 177,287 |
| `sort_unstable_rising` | 42,217 | 36,187 | 37,187 | 43,225 | 42,217 |

| SHA-256, second run | Blood after `wasm-opt` | Blood, no vectors, as written | Blood, no vectors, after `wasm-opt` |
|---|---|---|---|
| unrolled, empty | 5,371 | 5,385 | 5,386 |
| unrolled, abc | 5,478 | 5,492 | 5,493 |
| unrolled, 0..31 | 5,507 | 5,521 | 5,522 |
| unrolled, 100..154 | 5,530 | 5,544 | 5,545 |
| loops, empty | 9,210 | 9,714 | 9,599 |
| loops, abc | 9,317 | 9,821 | 9,706 |
| loops, 0..31 | 9,346 | 9,850 | 9,735 |
| loops, 100..154 | 9,369 | 9,873 | 9,758 |

- **Vector instructions matter little here.** Without them eleven of the twelve kernels have the same count after `wasm-opt`. The library sort on random input takes 5 % more, the SHA-256 with loops 4 % more and the unrolled one 15 instructions more.
- In Blood's modules the two runs of a message take the same count in both SHA-256 methods. In both Rattle modules the first run of `sha256_loops` takes 16 more than the second.

## For context: Rust

Not measured here. These are the Rust columns of the benchmark's README on `wasm-backend-bench-stacked` at `e9792540f`, which another session measured with the same PocketIC version from the Rust sources of the same kernels: *Rust* is its release build for wasm32 after `wasm-opt`, *Rust checked* that with overflow checks.

| Kernel | Rust | Blood, wrapping, after `wasm-opt` | Rust checked | Blood after `wasm-opt` |
|---|---|---|---|---|
| `mix` | 12,800,237 | 12,600,308 | 12,800,211 | 12,600,218 |
| `gcd` | 8,121,798 | 8,121,851 | 8,571,771 | 8,571,779 |
| `primes` | 8,288,580 | 8,288,632 | 13,142,287 | 11,106,216 |
| `collatz` | 18,782,889 | 18,787,958 | 32,185,103 | 33,797,234 |
| `fib` | 2,100,881 | 2,100,881 | 2,776,095 | 3,433,615 |
| `xorshift` | 16,750,237 | 16,750,308 | 16,750,211 | 16,750,218 |
| `sort_insertion` | 7,458,199 | 7,325,618 | 7,458,199 | 7,325,618 |
| `sort_insertion_indexed` | 7,458,199 | 7,325,618 | 7,458,199 | 7,325,618 |
| `sort_unstable` | 259,363 | 169,078 | 259,363 | 169,078 |
| `sort_unstable_rising` | 15,685 | 42,217 | 15,685 | 42,217 |

That README's unrolled SHA-256 in Rust takes 5,250, 5,303, 5,718 and 6,044 for the four messages, and its loop version 8,854, 8,907, 9,322 and 9,648.

Blood without overflow checks is within 0.03 % of Rust on `gcd`, `primes`, `collatz`, `fib` and `xorshift`, which is what two front ends of one optimizer would give. Why they are that close was not looked into further.

## Module sizes

In bytes. As written is the size after the renaming. `blood build` wrote 39,029 bytes for `bench` and 14,768 for `sha256`: some numbers in its code section take more bytes than they need, and `wasm-tools` writes them short when it parses the text again.

| Module of `bench` | Bytes | Code section | Data section |
|---|---|---|---|
| Rattle | 8,619 | 7,579 | 515 |
| Rattle, from Mid | 6,566 | 5,388 | 515 |
| Blood as written | 37,747 | 36,982 | 37 |
| Blood after `wasm-opt` | 35,857 | 35,173 | 33 |
| Blood, wrapping, as written | 39,178 | 38,430 | 37 |
| Blood, wrapping, after `wasm-opt` | 37,183 | 36,507 | 33 |
| Blood, comparison sort, as written | 15,384 | 14,710 | 37 |
| Blood, comparison sort, after `wasm-opt` | 14,852 | 14,200 | 33 |
| Blood, no vectors, as written | 32,870 | 32,105 | 37 |
| Blood, no vectors, after `wasm-opt` | 30,855 | 30,171 | 33 |

| Module of `sha256` | Bytes | Code section | Data section |
|---|---|---|---|
| Rattle | 13,306 | 12,669 | 308 |
| Rattle, from Mid | 12,969 | 12,193 | 309 |
| Blood as written | 14,355 | 13,634 | 330 |
| Blood after `wasm-opt` | 14,328 | 13,609 | 330 |
| Blood, wrapping, as written | 14,297 | 13,577 | 330 |
| Blood, wrapping, after `wasm-opt` | 14,280 | 13,562 | 330 |
| Blood, no vectors, as written | 13,711 | 12,990 | 330 |
| Blood, no vectors, after `wasm-opt` | 13,567 | 12,848 | 330 |

- **Blood's module of `bench` is 4.2 times Rattle's, and 21 KB of it is what `sort_unstable` brings for `u64`**: with the comparison sort the module is 14,852 bytes, 1.7 times Rattle's.
- Blood's modules start with a memory of 17 pages, Rattle's with 18.
- Besides the methods, Blood's module exports `memory`, `__wasm_call_ctors` (an empty function), `blood_alloc`, `blood_free` and `__blood_last_trap_ptr`. It has no custom section.

## What was written again, and what changed on the way

Blood is another language, so the kernels are not the same files. [`bench/bench.blood`](bench/bench.blood) and [`sha256/sha256.blood`](sha256/sha256.blood) follow `bench.rt` and `sha256.rt` function for function, with the same types, the same loops and the same constants. [`sha256/unrolled.blood`](sha256/unrolled.blood) is not written by hand: [`sha256_gen.py`](sha256_gen.py) makes it from the generated function in `sha256.rt`, statement for statement.

What differs from the Rattle sources:

1. **Spelling.** `x as u8` is `x.to_u8()`, `!x` is `~x`, a binding needs no `mut`, a statement is one line without `;`, and there is no `usize`: lengths and indexes are `u64`.
2. **Slices.** A Rattle function that takes `&mut [T]` takes `mut xs: [T]` in Blood. The generic insertion sort asks for `T: std.Ord + std.Copy` and exchanges with `std.slice.swap`, as Rattle's does with `xs.swap`.
3. **The system API.** Rattle's `canisters/ic0.rt` is not used. Each package declares the functions it calls in an `extern service Ic0`, four for `bench` and six for `sha256`, and a method names it with `needs { Ic0 }`. A slice argument crosses as a pointer and a length, which is what `msg_reply_data_append` and `trap` take.
4. **The argument.** The SHA-256 methods read it with a function `argument` in `sha256.blood` that does what `ic0::argument` does.
5. **The static `K`** of `sha256.rt` is a `const` in Blood.
6. **Left out:** the two probe methods of `sha256.rt`, `statics` and `order`. They test Rattle's statics and are not kernels.
7. **The names, after the build.** As for the Mid backend, [`../mid/to-canister.sh`](../mid/to-canister.sh) changes `(import "env" "ic0_NAME")` to `(import "ic0" "NAME")` and `(export "canister_query_NAME")` to `(export "canister_query NAME")`. The linker takes Blood's imports from `env`, and Blood refuses an export name with a space: `invalid @export symbol name ... must be an ASCII C identifier`.

Arithmetic keeps the operators of the Rattle source: where that says `wrapping_add` or `wrapping_mul` (`mix`, the checksum of the sorts, SHA-256), so does the Blood source, and where it has a plain `+`, so does Blood, which checks it by default.

## Reasons that were checked

Each was read in the text of Blood's modules after `wasm-opt`, or in Blood's library. None is a guess.

- **The two insertion sorts have one count because they are one function.** In Blood's module the exports `canister_query sort_insertion` and `canister_query sort_insertion_indexed` name the same function, in the default and in the wrapping build. Its inner loop loads the two elements, compares them with one `i64.gt_u`, and stores both back from locals: no three-way comparison, no check of an index. The count is 29 instructions for each of the 251,625 steps, with the outer loop counted in. Rattle's takes 93 and 84 a step and the Mid backend's 46 and 35 (see [`../mid/README.md`](../mid/README.md)).
- **`collatz` with checks, 1.82.** The checked `3 * n` is computed as a product of 128 bits: three multiplications on halves of 32 bits, both words stored to memory, and the upper word loaded again and tested. The `+ 1` is tested too. With `@overflow(wrap)` the count is 18,787,958.
- **`primes` with checks, 1.29.** The checked `d * d` of two `u32` is computed as a 64-bit product whose upper half is tested in every step of the inner loop.
- **`fib` with checks, 1.43.** As in the Mid backend's module, one of the two recursive calls has become a loop. Each sum's overflow is tested and gathered in a flag.
- **`mix` and `xorshift`, 0.60 and 0.62.** Both loops are unrolled by 4: one test and one jump for four steps.
- **The library sort.** `std.slice.sort_unstable` of Blood 0.0.23, by its source as `blood show` prints it and by its own description: a slice of `u64`, `i64` or `f64` that is already ordered is done after one pass of comparisons, and one that is not is sorted by radix, without comparisons. So `sort_unstable` on the random input is no comparison sort. `sort_unstable_by` is described there as a pattern-defeating quicksort; with it the random input takes 462,091. The pass over the ordered input was not read; it takes 42 instructions a number.
- **Vector instructions.** The default module of `bench` has 650 lines with a vector instruction and that of `sha256` 144; PocketIC accepted both. Of the twelve methods of `bench`, only `sort_none` and `sort_unstable_rising` have any in their own body, 17 lines each: the loop that fills the array with rising numbers, two to a vector, which is before the first read of the counter. The other 616 lines are in the function that the two library-sort methods call and in three below it.

## What was not measured, and why

- **Blood for wasm64.** `blood build --target wasm64-unknown-unknown` answers `error: unrecognized target`. So Blood's modules are wasm32 and Rattle's wasm64, and this page does not say what part of a ratio that is. The benchmark's earlier README has Rust for both: its wasm64 column is within 3 instructions of wasm32 on the six arithmetic kernels and 10 to 14 % above it on the sorts.
- **What a Blood trap does in a canister.** No kernel overflows or leaves a slice, so no check fired. That an overflow becomes a trap of the canister with Blood's message was not tried.
- **Blood with a heap.** No kernel allocates. `blood_alloc` and `blood_free` are in the module and were never called.
- **Why the library sort on rising input takes more in Blood (42,217) than in the Mid backend's module (32,229) or in Rust (15,685).** Not looked into.
- **`gcd` and SHA-256** were not read instruction by instruction.
- **Other build settings of Blood.** Only the default build, `@overflow(wrap)` and `BLOOD_CPU=-mno-simd128` were tried.
- **Rust and Motoko** were not built or run here. The Rust numbers above are quoted.
- **The Mid backend** was not built again; its module is the file measured for [`../mid/README.md`](../mid/README.md).
- **A live network.** PocketIC only.
- **Time**, of the canisters or of the compilers. Only instructions were counted. For scale: `build.sh` ran Blood's seven builds in 6 seconds.

## Method

- **Blood.** Version 0.0.23, installed by the project's installer: `blood --version` says `blood 0.0.23 (#304e45c1, store vintage #ce5d0f30)`, and the binary has sha256 `94a976eface5c6d2aa6e47ecc67791e0efbd041c6cc01b56c430428855e3d654`. It calls Clang and `wasm-ld`, here Ubuntu's 18.1.3 of both. Blood describes itself as pre-alpha.
- **The build.** `blood build PACKAGE --emit cdylib --target wasm32-unknown-unknown`, in a folder with the package's files. `package.blood` lets the names `ic0_*` and `canister_*` through and gives the linker `--allow-undefined`, so that the system API's functions stay imports.
- **`wasm-opt`.** `mir_to_wasm`'s flags, without `--enable-memory64` and with `--enable-simd`. Without that flag `wasm-opt` refuses Blood's default modules: `SIMD operations require SIMD [--enable-simd]`.
- **Rattle's modules.** `../mid/ours.sh` built *Rattle* again for this page, and it gave the bytes measured for `../mid`. *Rattle, from Mid* is that measurement's file `theirs.wasm`.
- **Counting.** [`../mid/play.sh`](../mid/play.sh) with [`tables.py`](tables.py), which checks each checksum against the value that the benchmark expects and each digest against Python's `hashlib`: 120 queries of ten modules of `bench` and 64 of eight modules of `sha256`. None failed.
- **Repeated.** A second build gave the same bytes for every module of Blood's.
- **Tools.** `wasm-opt` version 133; `wasm-tools` 1.264.0; PocketIC server 15.0.0 with the runner of `canisters/runner`; the rest as in [`../mid/README.md`](../mid/README.md).

Nothing of Blood's source is in this repository.

## Running it

From `rattle/`, with `blood`, Clang, `wasm-ld`, `wasm-opt` and `wasm-tools` on the `PATH`, after `../mid/ours.sh OUT` (and `../mid/theirs.sh` for the column *Rattle, from Mid*):

```sh
tools/wasm/canisters/bench/blood/build.sh OUT
TABLES=tools/wasm/canisters/bench/blood/tables.py POCKET_IC_BIN=/path/to/pocket-ic \
    tools/wasm/canisters/bench/mid/play.sh OUT/blood/modules
```

[`build.sh`](build.sh) writes the modules to `OUT/blood/modules`; it makes the wrapping, comparison-sort and no-vectors variants from the sources here with `sed`. `play.sh` installs each module as a canister, calls every kernel as a query and prints the tables.
