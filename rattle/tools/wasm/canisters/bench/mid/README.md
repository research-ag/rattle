# Measurement: a backend that starts from Mid, against `mir_to_wasm`

Measured on 26 December 2026. This is a measurement. Nothing here is designed, ported or proposed.

Another project, `rattle-foundation/rattle`, has a draft backend (its pull request 558) that writes WebAssembly from Mid, the compiler's IR below MIR, after the compiler's own optimizing passes. Our tool, `mir_to_wasm`, writes it from MIR. The question was whether their route makes a canister run fewer instructions. Both were given the benchmark's kernels, the same source files, and every module was installed as a canister on PocketIC 15.0.0 and counted by the Internet Computer's performance counter.

## Result

Instructions between the two reads of `performance_counter(0)` around each kernel, on PocketIC 15.0.0. One counter for every number on this page. Every checksum and every digest is right in every column. The last two columns divide by *ours*.

| Kernel | Ours | Theirs as written | Theirs after `wasm-opt` | Theirs, options on, after `wasm-opt` | Theirs after `wasm-opt` / ours | Options on / ours |
|---|---|---|---|---|---|---|
| `empty` | 200 | 208 | 200 | 200 | 1.00 | 1.00 |
| `mix` | 21,000,218 | 20,000,224 | 18,000,213 | 13,500,236 | 0.86 | 0.64 |
| `gcd` | 10,783,819 | 12,181,964 | 10,772,223 | 10,772,223 | 1.00 | 1.00 |
| `primes` | 8,614,359 | 9,779,464 | 8,908,838 | 8,908,838 | 1.03 | 1.03 |
| `collatz` | 18,587,248 | 23,121,202 | 20,542,195 | 20,542,195 | 1.11 | 1.11 |
| `fib` | 2,400,975 | 3,758,196 | 2,990,232 | 2,990,232 | 1.25 | 1.25 |
| `xorshift` | 27,000,218 | 27,000,224 | 25,000,213 | 18,250,246 | 0.93 | 0.68 |
| `sort_none` | 200 | 208 | 200 | 200 | 1.00 | 1.00 |
| `sort_insertion` | 23,448,114 | 15,384,200 | 11,605,843 | 11,605,843 | 0.49 | 0.49 |
| `sort_insertion_indexed` | 21,183,495 | 12,867,938 | 8,837,956 | 8,837,956 | 0.42 | 0.42 |
| `sort_unstable` | 885,442 | 619,774 | 517,327 | 455,791 | 0.58 | 0.51 |
| `sort_unstable_rising` | 58,484 | 36,257 | 32,229 | 35,223 | 0.55 | 0.60 |

SHA-256 (`sha256.rt`), the second of the two runs that each query makes of one message:

| SHA-256 | Ours | Theirs as written | Theirs after `wasm-opt` | Theirs, options on, after `wasm-opt` | Theirs after `wasm-opt` / ours | Options on / ours |
|---|---|---|---|---|---|---|
| unrolled, empty | 6,352 | 6,277 | 5,966 | 5,963 | 0.94 | 0.94 |
| unrolled, abc | 6,421 | 6,351 | 6,031 | 6,022 | 0.94 | 0.94 |
| unrolled, 0..31 | 7,088 | 6,399 | 6,044 | 6,041 | 0.85 | 0.85 |
| unrolled, 100..154 | 7,617 | 6,479 | 6,100 | 6,097 | 0.80 | 0.80 |
| loops, empty | 12,254 | 11,944 | 10,348 | 9,542 | 0.84 | 0.78 |
| loops, abc | 12,323 | 12,018 | 10,413 | 9,601 | 0.85 | 0.78 |
| loops, 0..31 | 12,990 | 12,068 | 10,426 | 9,623 | 0.80 | 0.74 |
| loops, 100..154 | 13,519 | 12,148 | 10,482 | 9,679 | 0.78 | 0.72 |

The columns:

- **Ours**: the build that counts. The compiler's MIR optimizer, `mir_to_wasm canister`, then `wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`.
- **Theirs as written**: what their `build_wasm` wrote, with only the names of its imports and exports changed (below).
- **Theirs after `wasm-opt`**: that through the same `wasm-opt`. For four of their six modules `wasm-opt` needed one flag more (below).
- **Theirs, options on**: their backend turns three of the optimizer's options off, `unrolls`, `vectorizes` and `doubles`. This column has them on.

What the numbers say, and no more than that:

- **After `wasm-opt`, theirs takes fewer instructions on the four sorts (0.42 to 0.58 of ours) and on SHA-256 (0.78 to 0.94), and on `mix` and `xorshift` (0.86 and 0.93).** `gcd` is level. Theirs takes more on `primes` (1.03), `collatz` (1.11) and `fib` (1.25).
- **With the three options on, `mix` and `xorshift` fall to 0.64 and 0.68 of ours**, the library sort on random input to 0.51 and the SHA-256 with loops to 0.72 to 0.78. `gcd`, `primes`, `collatz`, `fib` and the two insertion sorts don't change, and the unrolled SHA-256 changes by 3 to 9 instructions. One kernel gets worse: the library sort on rising input, from 32,229 to 35,223. The module of `bench.rt` grows from 6,566 to 10,270 bytes.
- **Their module needs `wasm-opt` less than ours does.** As written, theirs is at 0.39 to 0.86 of our module without `wasm-opt` on every kernel of `bench.rt` but `fib` (1.04). `wasm-opt` then takes 7 to 31 % off theirs and 24 to 53 % off ours.

## More columns

The same counter. *Ours, no `wasm-opt`* is what `mir_to_wasm canister` wrote. *With run-time checks* is their build without `--unchecked`, which is their default for a build without proofs: it checks each index, sum, division and shift as the program runs. Our build has no such checks, so the tables above use `--unchecked` for theirs.

| Kernel | Ours, no `wasm-opt` | Theirs, options on, as written | Theirs with run-time checks, as written | Theirs with run-time checks, after `wasm-opt` |
|---|---|---|---|---|
| `empty` | 200 | 208 | 208 | 200 |
| `mix` | 32,000,225 | 14,250,250 | 20,000,224 | 18,000,213 |
| `gcd` | 14,145,088 | 12,181,964 | 12,721,965 | 11,312,224 |
| `primes` | 11,497,137 | 9,779,464 | 13,260,026 | 12,675,201 |
| `collatz` | 39,614,083 | 23,121,202 | 24,856,134 | 22,811,169 |
| `fib` | 3,601,364 | 3,758,196 | 4,576,686 | 3,976,483 |
| `xorshift` | 44,000,225 | 18,250,263 | 27,000,224 | 25,000,213 |
| `sort_none` | 200 | 208 | 208 | 200 |
| `sort_insertion` | 36,062,179 | 15,384,200 | 15,397,097 | 11,618,740 |
| `sort_insertion_indexed` | 33,042,679 | 12,867,938 | 15,397,109 | 11,618,756 |
| `sort_unstable` | 1,408,486 | 556,303 | 619,774 | 517,327 |
| `sort_unstable_rising` | 90,602 | 36,259 | 36,257 | 32,229 |

| SHA-256 | Ours, no `wasm-opt` | Theirs, options on, as written | Theirs with run-time checks, as written | Theirs with run-time checks, after `wasm-opt` |
|---|---|---|---|---|
| unrolled, empty | 11,388 | 6,217 | 6,282 | 5,969 |
| unrolled, abc | 11,475 | 6,291 | 6,359 | 6,040 |
| unrolled, 0..31 | 12,316 | 6,339 | 7,084 | 6,707 |
| unrolled, 100..154 | 12,983 | 6,419 | 7,659 | 7,236 |
| loops, empty | 20,789 | 10,790 | 12,505 | 10,755 |
| loops, abc | 20,876 | 10,864 | 12,582 | 10,826 |
| loops, 0..31 | 21,717 | 10,914 | 13,307 | 11,493 |
| loops, 100..154 | 22,384 | 10,994 | 13,882 | 12,022 |

In `sha256_loops` the first run of a message takes 16 instructions more than the second, in every module of both sides. The benchmark's README found the same 16 and puts it on the first touch of the page with the static `K`; that was not checked again here.

## Module sizes

In bytes. Theirs as written is the size after the renaming, which is 16 bytes less than what `build_wasm` wrote for `bench.rt` and 24 less for `sha256.rt`: four and six imports lose the four letters `ic0_`.

| Module of `bench.rt` | Bytes | Code section | Data section |
|---|---|---|---|
| Ours | 8,619 | 7,579 | 515 |
| Ours, no `wasm-opt` | 16,118 | 15,014 | 515 |
| Theirs as written | 10,292 | 9,070 | 515 |
| Theirs after `wasm-opt` | 6,566 | 5,388 | 515 |
| Theirs, options on, as written | 12,903 | 11,681 | 515 |
| Theirs, options on, after `wasm-opt` | 10,270 | 9,091 | 515 |
| Theirs with run-time checks, as written | 12,759 | 11,051 | 976 |
| Theirs with run-time checks, after `wasm-opt` | 8,196 | 6,531 | 976 |

| Module of `sha256.rt` | Bytes | Code section | Data section |
|---|---|---|---|
| Ours | 13,306 | 12,669 | 308 |
| Ours, no `wasm-opt` | 39,643 | 38,981 | 308 |
| Theirs as written | 17,388 | 16,607 | 309 |
| Theirs after `wasm-opt` | 12,969 | 12,193 | 309 |
| Theirs, options on, as written | 14,878 | 14,098 | 309 |
| Theirs, options on, after `wasm-opt` | 13,878 | 13,102 | 309 |
| Theirs with run-time checks, as written | 21,497 | 20,144 | 812 |
| Theirs with run-time checks, after `wasm-opt` | 15,163 | 13,837 | 812 |

Both sides' modules start with a memory of 18 pages.

## What their backend refused

Nothing. `build_wasm` wrote a module of `bench.rt` and of `sha256.rt` in each of the three builds, with no message but its note that the build checks no proof. PocketIC accepted all twelve modules of theirs at install, so there is no message of the Internet Computer to report.

## What changed in the kernels for their backend

No source file changed. Their backend built `bench.rt`, `sha256.rt` and `canisters/ic0.rt` as they are on our side, byte for byte: the crates are libraries already, the methods are `extern "C"` functions with an `export_name`, and `ic0.rt` declares the host's functions in an `extern "C"` block with a `link_name`, which is the form their backend asks for.

What differs is around the sources:

1. **The build.** Bazel does not build their module. Their program is called once for each canister, with their library from source below it, as their own test script does:

   ```sh
   build_wasm build --unproved --unchecked --target wasm64-unknown-unknown --crate-name bench --output bench.wasm \
       --library-crates core,os,access,global,alloc,heap,bump,free_lists,std \
       core=library/core/src/lib.rt ... std=library/std/src/lib.rt,core,... \
       ic0=canisters/ic0.rt,core bench=bench.rt,ic0,core
   ```

   `--unchecked` leaves out the run-time checks that their build without proofs adds by default. A Bazel target with `proved = False`, which is our build, has none either.
2. **The names, after the build.** [`to-canister.sh`](to-canister.sh) prints the module as text with `wasm-tools`, changes sixteen lines of `bench` (four imports, twelve exports) and parses it again:
   - `(import "env" "ic0_NAME")` becomes `(import "ic0" "NAME")`. Their backend imports only from `env`.
   - `(export "canister_query_NAME")` becomes `(export "canister_query NAME")`. `mir_to_wasm canister` does both renamings itself.

   The text of the module is otherwise the same before and after, which was checked for all six modules. Their three other exports stay: `memory`, and the globals `report` and `report_bytes`. So does their custom section `rattle`.
3. **The library is theirs.** Their build compiles their own copy of `core`, at their commit, where ours compiles the copy of our repository. For what the sort kernels call: `library/core/src/slice/sort.rt` and the folder `sort/` are the same files in both, and `swap` differs only by the word `const`. The rest of `core` was not compared.

## Reasons that were checked

Each of these was read in the text of the two modules after `wasm-opt`. None is a guess. What was not read is in the next section.

- **`empty`, 208 as written.** Their program calls a host function through a small function of the module that converts the arguments. `wasm-opt` inlines it, and the count is 200 as ours.
- **The insertion sorts, 0.42 and 0.49.** Their inner loop loads the two elements once, compares them with one `i64.gt_u`, and stores them back from locals. Ours builds a three-way `Ordering` from the comparison (`lt` gives 0, else a `select` of 2 or 1), matches it with an `unreachable` arm, and for the exchange loads both elements again and computes their addresses again. A step of the inner loop, of which the input makes 251,625, costs 35 instructions in theirs and 84 in ours without `swap`, and 46 and 93 with it.
- **`mix`, 0.86.** The arithmetic of a step is the same. Their loop has its test at the bottom, one `br_if`; ours tests at the top and jumps back: 18 instructions a step against 21. With the options on their loop is unrolled by 4.
- **`collatz`, 1.11.** Their code computes both `3x + 1` and `x / 2` in every step and picks one with `select`. Ours has an `if` and runs one arm.
- **`fib`, 1.25.** Their function takes and gives 64-bit words and converts to and from 32 bits around the arithmetic. It has turned the second recursive call into a loop, so it is entered half as often as ours, 75,025 times against 150,049, and each entry costs about 40 instructions against 16.
- **`primes`, 1.03.** Their code keeps the `u32` values in 64-bit locals, with four `i32.wrap_i64` in the inner loop. Ours has 32-bit locals.
- **No module has a vector instruction**, with the options on or off.

## What was not measured, and why

- **What part of the difference comes from starting at Mid.** The two sides differ in more than the IR that the writer starts from. Theirs is their whole compiler at their commit: its front end, its MIR optimizer, the O3 passes and the writer. Ours is the compiler that our fork's release packs, built from the fork's `main` at `3237c1496` (its file `build/COMMIT`), with `mir_to_wasm`. So it is not known whether, for example, the sorts' three-way comparison is gone before Mid, in their MIR optimizer, or in the passes on Mid. Their compiler's usage text lists a step `mir` that writes a crate's MIR; it was not run, and it was not looked up whether that MIR is from before or after their optimizer. Finding the answer needs their MIR optimizer and their O3 passes turned off one at a time, which this task did not do.
- **Their build's budget for inlining.** `build_wasm` always runs O3 over the whole program, and it gives their MIR optimizer a budget that is meant for small modules: `small()` in their `compiler/cli/build_wasm/src/main.rt` sets `inlining_fuel: 0`, with the comment "no function inlined unless it is tiny". That was left as it is, since the task names only the three options. What their module counts with their usual budget was not measured.
- **Why the library sort on rising input gets worse with the options on** (32,229 to 35,223 after `wasm-opt`, while as written it is 36,257 and 36,259). Not looked into.
- **Which of the three options does what.** They were turned on together.
- **`gcd`, the library sorts and SHA-256** were not read instruction by instruction.
- **A second counter.** None was needed: PocketIC took every module. Wasmtime's fuel was not used.
- **Canisters with a heap, Candid, upgrades or stable memory.** The benchmark's kernels allocate nothing. Their module would use their allocator `free_lists` where ours uses `heap`; no kernel reaches either.
- **Rust and Motoko**, which the benchmark's branch also builds, were left out as the task says.
- **A live network.** PocketIC only.
- **Time.** Only instructions were counted.

## Method

### Ours

- **Branch and tool.** `wasm-backend` at `b30cae23d`, the tip that the task names. The branch moved to `e0ee29cd8` while this was measured; nothing was measured again there. Bazel 9.3.1 built `mir_to_wasm` from that commit's sources; the release's prebuilt `mir_to_wasm.tgz` was downloaded and its checksum checked, and not used.
- **Compiler.** `rattle-build.tgz` of the fork's release `wasm-backend-015097f`, checked against its `.sha256`; `build/rattle` has sha256 `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0`.
- **The benchmark, by copying.** `BUILD.bazel`, `bench.rt`, `sha256.rt` and `sha256_gen.py` are copies, byte for byte, of the files in `rattle/tools/wasm/bench` on `wasm-backend-bench-stacked` at `e9792540f`. Nothing was merged. They are in `canisters/bench`, not in `bench`: on today's `wasm-backend` the crate `ic0` is visible only below `canisters`, and in `tools/wasm/bench` the build fails with `target '//tools/wasm/canisters:ic0' is not visible`. The Rust and Motoko files, the old README and the old scripts were not copied; `BUILD.bazel`'s comment still names them.
- **Today's counts are the earlier ones.** Every count and size of *ours* and *ours, no `wasm-opt`* equals the benchmark README's on `wasm-backend-bench-stacked`.

### Theirs

- **Sources.** `https://github.com/rattle-foundation/rattle` at `c56d2aaae7a394b189085d7d120a73f0fbfb7ee4`, the head of its pull request 558 (branch `wasm64-target`), a draft.
- **Their bootstrap does not start from our compiler.** `./bootstrap.sh COMPILER` takes a compiler to start from. Given our release's, it stopped in stage 1 at their first crate, three times the same:

  ```
  Stage 1
    core
  error: unknown lang item
    --> library/core/src/ffi/function.rt:27:1
     |
  27 | #[lang = "win64_fn"]
     | ^^^^^^^^^^^^^^^^^^^^

  found 1 error
  ```
- **What it started from instead.** The compiler of their own published package `0.1.0-preview.3`: `rattle-x86_64-linux.tar.xz` from `https://github.com/rattle-foundation/rattle/releases/download/v0.1.0-preview.3/`, sha256 `4da9a5f0d677e3e6c56fc35fc55dec74e419c25be3ac5f7b04e38fb0ba0eff5c`, which is the line of that release's `SHA256SUMS`. Only the file `rattle` in it was used: sha256 `33525ba65db786494e1b135bd06d6937dfe7d22267247e68f6c09980a6676cc5`, and `rattle --version` says `rattle 0.1.0-preview.3 (commit 5e4eded2ac5599c3f13a62d70219694c4853e85e, target x86_64-linux)`.
- **How long it took.** 26 minutes 3 seconds (1,563 s) from that compiler, on 4 processors with 15 GiB of memory, with AnTT already built. Cargo had built AnTT in 8 minutes 59 seconds during the first attempt, while two other builds ran on the machine. By the times of the files: stage 1 was done after 24 s, stage 2 after 972 s (of which about 11 minutes are Cargo building the image that the compiler is linked with, at a load between 1 and 2), stage 3 after 1,205 s, stage 4 after 1,420 s and stage 5 after 1,563 s. A trial build of `build_wasm` and three trial modules ran beside it for about three minutes, while Cargo built the image. `build/` is 3.0 GB.
- **The compiler it made.** Stages 4 and 5 were equal. `build/rattle` has sha256 `2f8f07e9f16e71df640c234c24a7ac44c3bd26c0b03b46368d309534a63fee48` and says `rattle unknown version (commit c56d2aaae7a394b189085d7d120a73f0fbfb7ee4, target x86_64-linux)`.
- **`build_wasm`.** Built with that compiler by the functions `compile` and `link` of their `bootstrap/steps.sh`, as their `tests/wasm/run.sh` does: 192 crates, in under 10 seconds. A module takes about 37 seconds, since their library is compiled from source each time.
- **The options on.** One line of their `compiler/backend/wasm/src/compile.rt` gives the optimizer its options: the usual ones, with `unrolls`, `vectorizes` and `doubles` set to false. For this variant the three settings were taken out of that line, so that all options are the usual ones, in which the three are on. `build_wasm` was built again from that, and the file put back. Nothing else of theirs was changed, and no file of theirs is in this repository.
- **`wasm-opt`.** With our flags it takes their two `--unchecked` modules of `bench.rt` and refuses their other four, the checked `bench` and all three of `sha256.rt`: `Fatal: error validating input`, after lines such as `[wasm-validator error in function 9] unexpected false: Tuples are not allowed unless multivalue is enabled`. Those modules have functions that give more than one result. For them `--enable-multivalue` was added to our flags.
- **Repeated.** A second run of `theirs.sh` gave the same bytes for all eighteen files, and a second run of `play.sh` the same replies. The modules that a `build_wasm` compiled by the preview compiler wrote are the same bytes as those of the `build_wasm` compiled by the bootstrapped compiler (`bench` and `sha256` unchecked, `bench` checked).

### Tools

Bazel 9.3.1 through Bazelisk 1.27.0; `wasm-opt` version 133; `wasm-tools` 1.264.0; PocketIC server 15.0.0 (`pocket-ic-x86_64-linux.gz`, sha256 `972d592975bdd0f046b05b5414ed6f9a044c676ef912b8ac81d359dd4982b038`) with the runner of `canisters/runner`, built by Cargo 1.100.1; for their bootstrap, Rust `nightly-2026-08-15` with the target `x86_64-unknown-linux-musl`, which their `antt` folder pins.

## Running it

From `rattle/`, with our compiler at `build/rattle`, the tools above on the `PATH`, and a clone of their repository at their commit with its `rattle/build/rattle` made by its bootstrap:

```sh
tools/wasm/canisters/bench/mid/ours.sh OUT
tools/wasm/canisters/bench/mid/theirs.sh THEIR_CLONE THEIR_CLONE/rattle/build/rattle OUT
cargo build --release --manifest-path tools/wasm/canisters/runner/Cargo.toml
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/canisters/bench/mid/play.sh OUT/modules
```

[`ours.sh`](ours.sh) and [`theirs.sh`](theirs.sh) write the modules to `OUT/modules`. [`play.sh`](play.sh) installs each as a canister, calls every kernel as a query and prints the tables with [`tables.py`](tables.py), which checks each checksum against the value that the benchmark's `run.sh` expects and each digest against Python's `hashlib`. It exits with 1 if a case fails or a checksum is wrong.
