# Benchmark: Rattle against Rust and Motoko, without a heap

Instruction counts of six small tasks, each written the same way as a Rattle canister ([`bench.rt`](bench.rt), compiled by `mir_to_wasm canister`, which runs the compiler's MIR optimizer first) and as a Motoko actor ([`bench.mo`](bench.mo)). No task uses a heap on either side. This is a measurement, not a step of the backend: the tool did not change for it.

## Method

Each task is one query method of the same shape on both sides:

1. read the instruction counter, `performance_counter(0)`;
2. run the kernel;
3. read the counter again;
4. reply with three 8-byte numbers: the checksum, the difference of the two reads, and the bytes allocated in between.

The difference of the two reads is the number compared. It leaves out the message's entry, Candid and the reply. The task `empty` has no kernel, so it gives the cost of the reads themselves: 200 instructions on both sides.

- **Rattle:** a little-endian reply, with 0 bytes allocated, since there is no allocator. Rattle's plain operators are not checked at run time. In the Rattle dialect an overflow is a proof goal, and in an unproved build, as here (`proved = False`), it is undefined behavior: `+` is `Add(Strict)` in MIR, and the tool lowers it to the same instruction as `Add(Wrapping)`. `mix` uses `wrapping_mul` and `wrapping_add`, as the task says. So Motoko `_wrapping` is the like-for-like column, and the ratio column uses it.
- **Motoko:** a reply of three `nat64` in Candid. The counter is `Prim.performanceCounter`, the primitive that base's `ExperimentalInternetComputer.performanceCounter` wraps. The allocated bytes are `Prim.rts_total_allocation()`, read just before the first counter read and just after the second.
  - The actor imports only `mo:⛔`: no package manager, no base library.
  - Its values are only `Nat32`, `Nat64` and `Bool`, in `var` locals, or as the scalars that a private function takes and returns. Every value that crosses a call is below 2^30.
  - Every task but `empty` has a `_checked` variant with the plain operators, which trap on overflow, and a `_wrapping` variant with `+%`, `-%` and `*%`. In `mix` and `xorshift` the only plain operator is the loop counter's `+=`, so the two variants differ only in `i += 1` against `i +%= 1`.
  - The allocation difference is 0 for every variant, raw and optimised.

The tasks, with the same loops, helper functions and integer widths on both sides:

| Task | Kernel | Checksum |
|---|---|---|
| `empty` | nothing | 0 |
| `mix` | 1,000,000 steps of `s = ((s ^ i) *w 0x9E3779B97F4A7C15) +w (i >> 3)`, in `u64` | 17140587634891161152 |
| `gcd` | the sum of `gcd(i, j)` for `i` and `j` from 1 to 300; `gcd` is a function with a remainder loop | 336784 |
| `primes` | the primes below 20,000 by trial division, all inline | 2262 |
| `collatz` | the Collatz steps of 1 to 10,000, in `u64`, all inline | 849666 |
| `fib` | `fib(24)`, recursive, in `u32` | 46368 |
| `xorshift` | 1,000,000 steps of xorshift64 (13, 7, 17) | 7290476056423008982 |

Every variant replies with exactly its checksum.

The number of record is the count on the module after `wasm-opt -O3 --optimize-instructions`, the flags of step 5's release build, for both languages. For Rattle that is the release build: `mir_to_wasm canister`, the default path, then `wasm-opt`. The count on the module as its compiler wrote it (*raw*) is given beside it for comparison. Rattle's plain path, `mir_to_wasm canister-plain` without the compiler's optimizer, is also measured after `wasm-opt`, as the column *Rattle plain*: it was the number of record before the optimized path became the default. The command lines:

```sh
mir_to_wasm canister rattle.wasm MIR...
mir_to_wasm canister-plain rattle-plain.wasm MIR...
moc --release bench.mo -o motoko.wasm
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory IN -o OUT
```

The Rattle module needs the two feature flags. The Motoko module names its features in its `target_features` section, which `wasm-opt` reads, and gives the same bytes with or without them.

## Versions

- Motoko compiler 2.3.1, the newest release: the archive `motoko-Linux-x86_64-2.3.1.tar.gz` of `caffeinelabs/motoko`, sha256 `0682f4e06f01cfec0b2319fee87557164e00cbb9d0377633f5620da2410105df`. The release has no checksum file of its own.
- Its default and only persistence mode is enhanced orthogonal persistence, with a 64-bit memory. Version 2.3.1 has no flag for the classical 32-bit mode, so only the default is measured.
- `wasm-opt` version 133 (Binaryen `version_133`).
- PocketIC server 15.0.0 (`pocket-ic-x86_64-linux.gz` of the release 15.0.0 of `dfinity/pocketic`, sha256 `972d592975bdd0f046b05b5414ed6f9a044c676ef912b8ac81d359dd4982b038`), with the runner of [`../canisters/runner`](../canisters/runner), whose crate `pocket-ic` is pinned to 15.0.0. Until the user's switch, the counts were taken on 16.1.0, which charges 80,000 instructions for each Wasm page that a message touches first; 15.0.0 charges 16. Every count of the first table and every hash run is the same on both servers: they are read inside the message, around code that touches no new page. Only the whole-message counts and the probes below moved.

## Results

Instructions between the two counter reads, on PocketIC 15.0.0, the same as on 16.1.0. The last column is the ratio of the two numbers of record.

| Task | Rattle | Rattle, raw | Rattle plain | Motoko `_wrapping` | Motoko `_wrapping`, raw | Motoko `_checked` | Motoko `_checked`, raw | Motoko allocated | Rattle / Motoko `_wrapping` |
|---|---|---|---|---|---|---|---|---|---|
| `empty` | 200 | 200 | 200 | 200 | 200 | | | 0 | 1.00 |
| `mix` | 21,000,218 | 32,000,225 | 21,000,218 | 21,000,224 | 21,000,227 | 39,000,224 | 39,000,227 | 0 | 1.00 |
| `gcd` | 10,783,819 | 14,145,088 | 10,783,819 | 13,294,334 | 14,444,757 | 17,260,934 | 18,231,057 | 0 | 0.81 |
| `primes` | 8,614,359 | 11,497,137 | 8,856,237 | 9,523,310 | 10,023,971 | 19,518,851 | 22,212,953 | 0 | 0.90 |
| `collatz` | 18,587,248 | 39,614,083 | 18,587,248 | 18,607,254 | 31,383,047 | 43,952,012 | 56,727,805 | 0 | 1.00 |
| `fib` | 2,400,975 | 3,601,364 | 2,400,975 | 3,526,337 | 3,751,409 | 8,477,921 | 8,477,921 | 0 | 0.68 |
| `xorshift` | 27,000,218 | 44,000,225 | 27,000,218 | 27,000,224 | 27,000,227 | 49,000,224 | 48,000,227 | 0 | 1.00 |

Module sizes, in bytes:

| Module | Raw | After `wasm-opt` |
|---|---|---|
| Rattle | 2,051 | 1,186 |
| Rattle plain | 2,476 | 1,332 |
| Motoko | 263,414 | 162,923 |

What the numbers say:

- After `wasm-opt`, Rattle takes as many instructions as Motoko `_wrapping`, or fewer, on every task: the same on `mix`, `xorshift` and `collatz` (18,587,248 against 18,607,254), fewer on `gcd`, `primes` and `fib`. Neither side checks its arithmetic there. With `-O3` alone, the release build took 5 % more on `collatz`, 19,446,914; the section below says why, and why `--optimize-instructions` fixes it.
- The compiler's optimizer changes one count after `wasm-opt`: `primes` falls from 8,856,237 on the plain path to 8,614,359. The other six are the same on both paths.
- Motoko `_checked` shows what Motoko pays for its run-time checks: 1.3 to 2.4 times its own `_wrapping` count on tasks 2 to 5, and 1.9 and 1.8 times on `mix` and `xorshift`, where only the loop counter is checked. A proved Rattle program gets the same safety from its proofs, without instructions. That is a statement about the language's design, not something this benchmark measured: no benchmark crate is proved.
- Before `wasm-opt`, Rattle's module is the slower one on `mix`, `collatz`, `primes` and `xorshift`, and the faster one on `gcd` and `fib`. The tool's lowering doesn't optimise (rule R17): only the compiler's MIR optimizer runs before it. So `wasm-opt` matters more to Rattle than to Motoko. On `collatz` it cuts Rattle's count by half, and on `mix` and `xorshift` by a third or more. The MIR optimizer made the raw module of `xorshift` slower (44,000,225 against 40,000,235 on the plain path) and those of `mix`, `gcd` and `primes` faster, but `wasm-opt` levels all but `primes`.
- `wasm-opt` changes little in Motoko's counts. On `xorshift_checked` the optimised Motoko module takes 1,000,000 instructions more than the raw one, one more for each step of the loop. `fib_checked` takes the same count before and after.
- On `mix` and `xorshift`, Motoko `_checked` takes about 39 and 49 instructions for each step of the loop, against 21 and 27 for Rattle and for Motoko `_wrapping`. The trace below shows `mix_checked`, from the module before `mix_wrapping` was added; the helper's number may differ in today's module. The inner loops of the two optimised modules are the same instruction for instruction, except the counter's `i += 1`; Rattle's loop is the same on both of its paths. Rattle adds in place. Motoko's checked `+=` on a `Nat64` calls a helper (function 74). The helper's fast path tests that both operands are below 2^62 before it adds, and takes a slower path otherwise. That call is the whole difference of 18 instructions a step. `mix_wrapping`, which counts with `+%=`, takes Rattle's count, 21 instructions a step, so its loop is not shown.

  Rattle, after `wasm-opt`:

  ```wat
  loop
    local.get 0
    i64.const 1000000
    i64.lt_u
    if
      local.get 0
      local.get 1
      i64.xor
      i64.const -7046029254386353131
      i64.mul
      local.get 0
      i64.const 3
      i64.shr_u
      i64.add
      local.set 1
      local.get 0
      i64.const 1
      i64.add
      local.set 0
      br 1
    end
  end
  ```

  Motoko `mix_checked`, after `wasm-opt`:

  ```wat
  loop (result i64)
    local.get 0
    i64.const 1000000
    i64.lt_u
    if (result i64)
      local.get 0
      local.get 3
      i64.xor
      i64.const -7046029254386353131
      i64.mul
      local.get 0
      i64.const 3
      i64.shr_u
      i64.add
      local.set 3
      local.get 0
      i64.const 1
      call 74        ;; the checked Nat64 +
      local.set 0
      br 1
    else
      i64.const 4611686018427387904
    end
  end
  ```
- The two counter reads cost 200 instructions on both sides, so they are under 0.01 % of any kernel.

### Why `collatz` was slower on the release build

The release build has the fix now: since 3af730b70, step 5 runs `wasm-opt -O3 --optimize-instructions`, and `collatz` takes 18,587,248 on it, as on the plain path. What follows is how the gap was found, with `-O3` alone.

The gap is 859,666 instructions: the 849,666 Collatz steps of the checksum plus the 10,000 starting numbers. That is the number of times the inner loop tests `x != 1`, so the release build pays exactly one instruction more for each test. After `wasm-opt` the two functions are the same, but for the head of the inner loop:

```wat
;; release build                  ;; plain path
loop                              loop
  local.get 0                       local.get 0
  i64.const 1                       i64.const 1
  i64.eq                            i64.ne
  i32.eqz        ;; the extra one
  if                                if
    ...                               ...
```

- **The tool lowers the test the same way on both paths**, as `i64.ne`. What differs is the shape of the loop in MIR. The front end writes `Cond (x != 1) { body } else { Exit }`. The compiler's optimizer turns that into a guard, `Cond (x != 1) {} else { Exit }`, with the body after it. Each `Cond` becomes a Wasm `if`, so the release build's raw module has an `if` with an empty first arm.
- **`wasm-opt -O3` then leaves a negation behind.** In version 133, `remove-unused-brs` makes `if (eqz (ne x 1)) {} else {body}`, and the last `optimize-instructions` folds that to `if (eq x 1) {} else {body}`. The last function pass, `vacuum`, then drops the empty arm by negating the condition: `if (eqz (eq x 1)) {body}`. No pass after it folds `eqz (eq …)` back into `ne`.
- **A second run removes it.** The release module after another `wasm-opt -O3` takes 18,587,248 on `collatz`, the plain path's count.
- **No other task has the pattern.** The outer loop of `collatz` gets the same guard, but its test ends up as one `i64.le_u`. No other function of either module, and nothing in the SHA-256 module, has a comparison followed by `i32.eqz`.

Workarounds, each measured on all the tasks, on SHA-256, and on `measure.sh`'s canisters:

| `wasm-opt` | `collatz` | Other changes |
|---|---|---|
| `-O3` alone, the release build before 3af730b70 | 19,446,914 | |
| `-O3 --optimize-instructions`, the release build now | 18,587,248 | none |
| `-O3 --converge` | 18,587,248 | `fib` 2,400,975 → 2,250,927 (also on the plain path); SHA-256 warm 45 less; `measure.sh`'s sort of record 186,778 → 180,730, `cost` 268,417 → 254,305 |
| `-O4` | 19,456,915 | `mix`, `gcd` and `xorshift` worse |

- `--optimize-instructions` has to be on the same command line as `-O3`, so that it runs at that level. Run alone afterwards, it fixes `collatz` but makes `gcd` take 11,663,639.
- Rewriting the loop in Rattle as `loop { if x == 1 { break; } ... }` doesn't help: the optimizer writes the same guard, and `collatz` still takes 19,446,914.
- In the tool, the fix would be to lower a `Cond` whose first arm is empty and whose second only exits as the opposite comparison and a `br_if`, so that `wasm-opt` never sees an empty arm. That hasn't been tried.

Step 5 took the second row: its release build is `-O3 --optimize-instructions`, and the tables above use it. The rows below it were measured against `-O3` alone.

## SHA-256

[`sha256.rt`](sha256.rt) is SHA-256 without a heap, for messages of up to 55 bytes, which fit one padded block. It has two versions:
- **`sha256_unrolled`, the one compared with Motoko.** It is written the way `sha2` writes its own code. The 64 schedule words and the eight working variables are locals, the 64 rounds are straight-line code, the constants are inline, and the digest is stored straight from the locals. [`sha256_gen.py`](sha256_gen.py) writes this function into `sha256.rt`, between two marker lines. Run the script again after changing it.
- **`sha256_loops`, the first version.** It uses loops, reads the round constants from the static `K`, and keeps the state, the schedule and the block as arrays on the stack. It stays in the benchmark to show what writing the code out buys.

[`sha256.mo`](sha256.mo) uses the package `sha2` 0.4.0 of mops.one, pinned by [`mops.toml`](mops.toml) and [`mops.lock`](mops.lock). It uses `Sha256.fromBlob`, which takes any message, and `Hasher.hashBlob32`, which takes 32 bytes and allocates nothing.

Each query hashes its argument twice, and replies with the digest, the counts of the two runs, and the counter at the end of the message. The Motoko query adds the bytes allocated by both runs. [`sha256.sh`](sha256.sh) checks every digest against Python's `hashlib`.

The messages are empty, `abc`, the bytes 0 to 31 and the bytes 100 to 154. Counts are instructions. "Cold" is the first run of a message, "warm" the second. Motoko's two runs give the same count, so its table shows one. "Message" is the counter at the end of the message, before the reply. The cold, warm and message columns are for `sha256_unrolled`.

Rattle's columns are the release build, but for the two *plain* columns: the plain path after `wasm-opt`, which were the numbers of record before the optimized path became the default.

| Message | Rattle cold | Rattle warm | Rattle loops, warm | Rattle plain warm | Rattle plain loops, warm | Motoko `fromBlob` | Motoko `Hasher` | Rattle message | Motoko message | Motoko allocated | Rattle warm / `fromBlob` |
|---|---|---|---|---|---|---|---|---|---|---|---|
| empty, opt | 6,352 | 6,352 | 12,254 | 6,493 | 13,893 | 9,329 |  | 16,749 | 24,331 | 1,632 | 0.68 |
| abc, opt | 6,421 | 6,421 | 12,323 | 6,580 | 13,980 | 12,109 |  | 16,890 | 29,897 | 1,632 | 0.53 |
| 0..31, opt | 7,088 | 7,088 | 12,990 | 7,421 | 14,821 | 14,384 | 6,856 | 18,253 | 34,505 | 1,632 | 0.49 |
| 100..154, opt | 7,617 | 7,617 | 13,519 | 8,088 | 15,488 | 16,721 |  | 19,334 | 39,225 | 1,632 | 0.46 |
| empty, raw | 11,388 | 11,388 | 20,789 | - | - | 11,408 |  | 27,366 | 28,949 | 1,632 | 1.00 |
| abc, raw | 11,475 | 11,475 | 20,876 | - | - | 14,917 |  | 27,543 | 35,973 | 1,632 | 0.77 |
| 0..31, raw | 12,316 | 12,316 | 21,717 | - | - | 17,653 | 9,476 | 29,254 | 41,503 | 1,632 | 0.70 |
| 100..154, raw | 12,983 | 12,983 | 22,384 | - | - | 20,407 |  | 30,611 | 47,057 | 1,632 | 0.64 |

Module sizes in bytes, with both versions: Rattle 39,643 raw and 13,306 optimised, and on the plain path 39,835 and 13,009. Motoko 350,893 and 222,407.

- **Written out the same way, and optimised, Rattle takes 0.46 to 0.68 times the instructions of `fromBlob`.** On 32 bytes it takes 1.03 times those of `Hasher` (7,088 against 6,856). The compiler's optimizer saves 141 to 471 instructions here: the plain path took 6,493 to 8,088.
  - `Hasher` reads its 32 bytes straight from the blob and keeps its state in its own array. It reads the digest out after the counter stops.
  - Rattle builds the padded block, and returns the digest as an array.
- **Without wasm-opt, Rattle takes 0.64 to 1.00 times `fromBlob`.** The compiler's optimizer more than halves the raw count: the plain path's raw module took 24,807 to 27,612, 1.35 to 2.17 times `fromBlob`.
- **Writing the code out halves Rattle's count.** It is 6,352 against 12,254 for `sha256_loops`, optimised, on the empty message (6,493 against 13,893 on the plain path). The sections below show where the loops' instructions go.
- **The unrolled version's cold run is its warm run.** It reads no static, and touches no page that the message hasn't touched already. The two probes of `sha256.rt` show the page charge, on both servers:
  - `statics` reads `K[5]`, then `K[6]`, in each of two queries: 216 and 200 instructions on 15.0.0, the first read paying 16 for the statics' page. On 16.1.0 they were 80,200 and 200.
  - `order` first makes a 64 KiB array on the stack, one `memory.fill` of 65,536 bytes, then reads `K[5]`. On 15.0.0 the array costs 131,336 on the release build and 131,320 on the plain path, about 2 instructions a byte, and `K[5]` costs 216. On 16.1.0 they were 451,272 and 371,272: the release build touched one Wasm page more, and each page cost 80,000.
  - This README first called the charge a PocketIC bug. The planning session found it in the Internet Computer's own source (`NOTES-step-6.md` part 13 on `wasm-backend-step-6`): 5,000 instructions for each 4 KiB page of a 64 KiB region that a message touches first. 16.1.0 charges it, the first access included: a method that touches only the stack pays it once. The 93,925 of `sha256_loops`' cold run on the empty message, on 16.1.0, was that charge for the statics' page.
- **Rattle grows less with the message than `fromBlob` does.** From empty to 55 bytes, Rattle warm grows by 1,265 instructions (1,595 on the plain path) and `fromBlob` by 7,392. Each still hashes one block. Most of the difference is in reading the bytes in.
- **The whole message is cheaper in Rattle: 16,700 to 19,400 against 24,300 to 39,300, optimised, on 15.0.0.** These counts include both runs. Motoko's extra is its runtime and Candid. On 16.1.0 they were 96,700 to 99,400 against 344,000 to 359,000: Rattle's message touched one page before its counter stopped, and Motoko's four.
- `fromBlob` allocates 816 bytes per call. `Hasher` allocates nothing, because the query makes the hasher before the counter starts.

### Where the loop version's instructions go

This analysis is of `sha256_loops`, then called `sha256_short`, on the plain path, before the backend lowered rotates and `memory.fill`: `rotr` was built from shifts, and the warm run on the empty message cost 18,461. These numbers come from a throwaway copy of `sha256.rt`. That copy read the counter between the phases of a warm run, and had two rewritten versions of `compress`. They are counts after wasm-opt, for the empty message. Each counter read costs about 100 instructions, which is in the phase counts. The IC charges about one instruction per Wasm instruction here, so the counts follow the code.

| Phase of the 18,461 | Instructions | What the code does |
|---|---|---|
| Making the block | 1,950 | `[0u8; 64]` is a loop of byte stores into a temporary and then a `memory.copy`. The state literal is 8 stores and a copy. Copying the message makes one call that copies the slice's pointer and length to the stack. Each byte also costs a load whose result is dropped. |
| `w[0..16]` | 2,598 | `[0u32; 64]` is 64 stores and a 256-byte copy, all overwritten later. Then 16 words are put together from 64 byte loads. |
| Schedule, 48 steps | 4,824 | About 100 a step. Each `w[t - k]` costs 7 instructions of address arithmetic and a load. |
| Rounds, 64 | 7,871 | About 123 a round. `a` to `h` are in Wasm locals, but `w[t]` and `K[t]` are loads. |
| Adding into the state | 200 | |
| Output | 1,694 | `[0u8; 32]` is a loop and a copy again. There are four shifted stores per word, and the 32-byte result is copied twice on the way out. |

`sha2` writes everything out: the 64 schedule words and the 64 rounds are straight-line code on locals. It also hashes 64-bit values that hold each 32-bit word twice, so that a rotation is one `i64.rotr`. Two rewrites of `compress` measure how much of the gap each difference makes. Both rewrites stay in Rattle:

| `sha256_short`, warm, optimised | Instructions |
|---|---|
| As in `sha256.rt`: loops, `w` in memory | 18,461 |
| Unrolled: each `w[t]` and each round a `let`, `K` inline | 11,666 |
| Unrolled, with `x >> n` in place of `rotr` (wrong digest, for the count only) | 9,175 |

- **Loops against straight-line code: about 6,800 instructions.** That is the address arithmetic and loads of `w` and `K`, the loop counters, and the zeroing of `w`.
- **The rotation: about 2,500 instructions.** `sha256.rt` wrote its own `rotr` as `(x >> n) | (x << (32 - n))`, which is 7 Wasm instructions where `i32.rotr` takes 3. Rattle's core has `u32::rotate_right`, whose MIR is the operation `RotateRight`, but the backend didn't lower that operation then. wasm-opt doesn't turn the pattern into a rotation: the optimised module has no `rotr` or `rotl`. A round does 6 rotations and a schedule step 4, which comes to 2,304 at 4 instructions each.
- **What remains is copying, about 3,500 instructions.** With both of those taken out, 9,175 is level with `fromBlob` on the empty message (9,329). `Hasher` (6,856) builds no block, reads its 32 bytes straight from the blob, keeps its state in place, and reads the digest out after the counter stops. Rattle pays about 1,900 for making the block and 1,600 for the output. That comes from how the backend lowers values:
  - an array repeat is a loop of element stores into a temporary, then a `memory.copy`, where one `memory.fill` would do;
  - an array that a function returns is copied twice;
  - indexing a slice loads a word that it drops;
  - the slice's length is read by a call that first copies the slice to its own frame.
- This is the optimised module. Without wasm-opt, the same warm run costs 48,297, and this breakdown hasn't been made for it.

### After the rotate and `memory.fill` lowering

The backend now lowers MIR's `RotateLeft` and `RotateRight` on 32- and 64-bit integers to Wasm's `rotl` and `rotr`, and `sha256.rt` calls `rotate_right`. A repeat of a constant whose bytes are all the same, such as `[0u8; 64]` or `[0u32; 64]`, is now one `memory.fill` instead of a loop of element stores. Each change was measured on its own, by building the tool with the other turned off. These are warm counts on the empty message, on the plain path:

| `sha256_short`, warm | Optimised | Raw |
|---|---|---|
| Before both | 18,461 | 48,297 |
| `memory.fill` only | 16,221 | 46,032 |
| `rotate_right` only | 16,157 | 47,721 |
| Both | 13,925 | 45,456 |

- **The rotate saves 2,304 instructions optimised**, the 4 instructions for each of the 576 rotations counted above.
- **`memory.fill` saves 2,240 optimised.**
- **The two savings add up:** together they remove 4,536.
- **`memory.fill` isn't free: it costs about 2 instructions a byte.** A throwaway canister measured a `[0u8; N]` with each lowering, on PocketIC 16.1.0. Each count includes that server's 80,000-instruction page charge, once below 32 KiB.

  | N | Fill | Loop |
  |---|---|---|
  | 16 | 80,242 | 80,614 |
  | 256 | 80,722 | 84,934 |
  | 4,096 | 88,402 | 154,054 |
  | 32,768 | 225,746 | 750,150 |

  - Without the 80,000, a fill costs about 2 instructions a byte and a byte loop about 18.
  - At 32 KiB both pay about 80,000 more, which looks like the page charge again.
  - For a `u64` element the loop's 18 instructions cover 8 bytes, so a fill saves little there. It costs no more, though.
- **Neither change alters a module that has no rotate and no such repeat.** Ten modules of `tests` and `canisters` changed, those that zero an array (see `NOTES-rotate-fill.md`). All of them still pass in wasmtime and PocketIC. The `cost` case of the canister `library` falls on the plain path from 3,008,902 to 3,007,975 raw, and from 2,019,453 to 2,018,586 optimised; in the release build from 269,284 to 268,417.

What still separated `sha256_loops` from `Hasher` was the rest of this section's first table: the loops over `w` in memory, and the copies of the block and the result. `sha256_unrolled` removes the loops.

Run it from `rattle/`, with `mops` on the `PATH` as well as the tools of `run.sh`. It installs `sha2` 0.4.0 into a scratch copy of this directory, so nothing is downloaded into the repository:

```sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/bench/sha256.sh
```

## On step 8

The numbers above were measured at `180f621a5`, on the rotate and `memory.fill` branch at `ca954797f` (step 5). The branch was rebased onto step 8 (`486e8f695`) and both scripts run again there, at `f023e9e03`, with the same tools: Motoko compiler 2.3.1, `sha2` 0.4.0, `wasm-opt` version 133, PocketIC server 15.0.0. Two runs gave the same output.

| | At `180f621a5` (step 5) | At `f023e9e03` (step 8) |
|---|---|---|
| The table of results: every count of every task, both paths, both Motoko rows | as above | the same |
| Module sizes, Rattle and plain, raw and after `wasm-opt` | 2,051 / 1,186; 2,476 / 1,332 | the same |
| SHA-256: every count of every message | as above | the same |
| SHA-256 module sizes | 39,643 / 13,306; 39,835 / 13,009 | the same |
| The probes `statics` and `order`, raw, optimised and plain | 216, 200; 131,336 and 131,320, 216 | the same |
| Motoko's counts, allocations and module sizes | as above | the same |

Every checksum and digest is right. Steps 6 to 8 changed nothing that these kernels reach: they allocate nothing, so neither `heap`, function pointers as table indices, nor step 7's page runtime is in their modules, and step 8's lowering of rotates and of `memory.fill` was already in the base they were measured on.

## Rust, sorting and module sizes

Rust joins as a third language, a sort task joins the kernels, and the size of every module is now a result of its
own. Measured on `wasm-backend-bench-stacked` after the merge of `wasm-backend-select` (the lowering of the intrinsic
`Select`, `../NOTES-select.md`), which also brought step 9. Two runs of each script gave the same output.

### Method

- **Rust** ([`bench.rs`](bench.rs), [`sha256.rs`](sha256.rs)): a line-by-line port of `bench.rt`, `no_std`, no
  allocator, the system API's imports declared by hand, the same methods and replies. `sha256.rs` is `sha256.rt` as
  it is below a small `ic0` module, `sha256_unrolled` included, plus `sha256_crate` on the crate `sha2` 0.10.9 with
  its default features off (no assembly). The workspace is [`rust/`](rust): Rust 1.97.0, pinned by
  `rust-toolchain.toml`, the crates by `Cargo.lock`. Profile `release`: `opt-level = 3`, `lto`, `codegen-units = 1`,
  `panic = "abort"`, no overflow checks, the number of record. Profile `checked`: the same with overflow checks,
  Motoko's plain operators' counterpart. Both for `wasm32-unknown-unknown`, then the same `wasm-opt` as the other two
  languages. *Rust wasm64* is the `release` profile for `wasm64-unknown-unknown`, on `nightly-2026-08-15` (rustc
  1.99.0-nightly) with `-Zbuild-std=core,panic_abort`: a 64-bit memory, as Rattle's.
- **Folding.** Every Rust module was read: each kernel runs between the two counter reads, none was folded to a
  constant. LLVM unrolls `mix` by 5 and `xorshift` by 4, and that is most of their gap (below). No `black_box` was
  needed.
- **The sort tasks**, in all three languages. 1,000 `u64` from xorshift64 (13, 7, 17) from the seed of `xorshift`, or
  0, 1, 2, … for *rising*, written into the array before the first counter read. Only the sort is counted. Each
  method then checks that the array ascends (it traps if not) and replies with `sum = sum *w 31 +w x` over it, which
  `run.sh` computes itself in Python and compares.
  - *Insertion*: the generic sort of `canisters/generic.rt`, `fn sort<T: Ord + Copy>(xs: &mut [T])`, at `u64`, the
    same loops with `swap` and indexing in Rattle and Rust, on an array on the stack. Motoko: the same loops on a
    `[var Nat64]` written for `Nat64` (the number of record), and *Motoko generic*, the same with a compare function,
    at `Nat64.compare`. Motoko has to allocate its array, before the counter.
  - *Library*: each language's own in-place sort. Rattle: `sort_unstable` of `core` (`library/core/src/slice/sort`,
    a quicksort with a sorting network and insertion sort for short parts, after LLVM libc's). Rust:
    `slice::sort_unstable` (ipnsort). Motoko: `VarArray.sortInPlace` of `core` 2.7.1 with `Nat64.compare`
    ([`sort.mo`](sort.mo)). `core` has no unstable sort for `[var T]`: `sortInPlace` is a stable merge sort that
    allocates a buffer of half the size, counted. Rattle's and Rust's library sorts are generic over `Ord`; the
    insertion sorts are generic in all but the Motoko row of record.
  - *No sort*: the same method without the sort, for the counter reads (200 everywhere) and for the sizes below.
- **Sizes** ([`sizes.py`](sizes.py)): each module raw and after `wasm-opt`, the number of record, whole and its code
  and data sections. The bytes that one sort adds: the module with every sort export removed but `sort_none` and that
  sort, through `wasm-opt`, less the module with only `sort_none`. `wasm-opt` removes what only the dropped exports
  reached. A Motoko module keeps its Candid interface, which still names the dropped methods.

### Results

Instructions between the two counter reads. The last two columns divide the numbers of record.

| Task | Rattle | Rattle, raw | Rattle plain | Rust | Rust, raw | Rust checked | Rust wasm64 | Motoko wrapping | Motoko wrapping, raw | Motoko checked | Motoko checked, raw | Motoko allocated | Rattle / Rust | Rattle / Motoko wrapping |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `empty` | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 200 |  |  | 0 | 1.00 | 1.00 |
| `mix` | 21,000,218 | 32,000,225 | 21,000,218 | 12,800,237 | 13,200,237 | 12,800,211 | 12,800,240 | 21,000,224 | 21,000,227 | 39,000,224 | 39,000,227 | 0 | 1.64 | 1.00 |
| `gcd` | 10,783,819 | 14,145,088 | 10,783,819 | 8,121,798 | 9,441,528 | 8,571,771 | 8,121,801 | 13,294,334 | 14,444,757 | 17,260,934 | 18,231,057 | 0 | 1.33 | 0.81 |
| `primes` | 8,614,359 | 11,497,137 | 8,856,237 | 8,288,580 | 8,288,580 | 13,142,287 | 8,288,583 | 9,523,310 | 10,023,971 | 19,518,851 | 22,212,953 | 0 | 1.04 | 0.90 |
| `collatz` | 18,587,248 | 39,614,083 | 18,587,248 | 18,782,889 | 18,787,889 | 32,185,103 | 18,782,892 | 18,607,254 | 31,383,047 | 43,952,012 | 56,727,805 | 0 | 0.99 | 1.00 |
| `fib` | 2,400,975 | 3,601,364 | 2,400,975 | 2,100,881 | 2,343,667 | 2,776,095 | 2,100,881 | 3,526,337 | 3,751,409 | 8,477,921 | 8,477,921 | 0 | 1.14 | 0.68 |
| `xorshift` | 27,000,218 | 44,000,225 | 27,000,218 | 16,750,237 | 16,750,237 | 16,750,211 | 16,750,240 | 27,000,224 | 27,000,227 | 49,000,224 | 48,000,227 | 0 | 1.61 | 1.00 |

| Sort, 1,000 numbers | Rattle | Rattle, raw | Rattle plain | Rust | Rust, raw | Rust checked | Rust wasm64 | Motoko | Motoko, raw | Motoko allocated | Rattle / Rust | Rattle / Motoko |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| no sort | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 0 | 1.00 | 1.00 |
| insertion, random | 23,448,114 | 36,062,179 | 245,985,238 | 7,458,199 | 7,458,199 | 7,458,199 | 8,215,067 | 139,752,097 | 153,353,764 | 6,020,544 | 3.14 | 0.17 |
| insertion without `swap`, random | 21,183,495 | 33,042,679 | 49,214,488 | 7,458,199 | 7,458,199 | 7,458,199 | 8,215,067 | - | - |  | 2.84 | - |
| insertion, Motoko generic | - | - | - | - | - | - | - | 122,692,076 | 138,077,985 | 0 | - | - |
| library, random | 885,442 | 1,408,486 | 7,160,908 | 259,363 | 258,573 | 259,363 | 296,760 | 1,467,221 | 1,871,199 | 4,024 | 3.41 | 0.60 |
| library, rising | 58,484 | 90,602 | 170,903 | 15,685 | 15,686 | 15,685 | 17,184 | 808,621 | 1,031,311 | 4,024 | 3.73 | 0.07 |

- **Rust's `mix` and `xorshift` are loops unrolled by LLVM** (5 and 4 steps per iteration), which saves the loop's
  compare, branch, counter and the locals between steps: 12.8 and 16.75 instructions a step, against Rattle's and
  Motoko's 21 and 27. The operations of a step are the same in all three. Rust is also faster on `gcd` (1.33) and
  `fib` (1.14), which weren't taken apart. `collatz` is level, and `primes` within 4 %.
- **Overflow checks cost Rust nothing in `mix`, `xorshift` and the sorts**, where the plain operators are the loop
  counters and indices, or the arithmetic wraps by name; 1.06 times in `gcd`, 1.32 in `fib`, 1.59 in `primes` and 1.71
  in `collatz`. Motoko's checked operators cost
  1.3 to 2.4 times. Rattle has none: a proved crate pays for overflow freedom at compile time.
- **wasm64 costs Rust 10 % in the insertion sort and 10 to 14 % in the library sort**, and 3 instructions or none
  elsewhere: the sorts are the only kernels that index memory.
- **The largest gap: the insertion sort, 3.14 times.** 251,625 steps of the inner loop (the inversions of the
  input): 93 instructions a step in Rattle, 30 in Rust. Rust's step is one load, one `i64.gt_u`, two stores and a
  pointer decrement: LLVM proved the bounds, keeps the value being inserted in a local, and unrolls the outer loop by
  2. Rattle's step, in the optimised module, loads both elements; turns `xs[j - 1] > xs[j]` into a three-way
  `Ordering` (`lt` gives 0, else a `select` of 2 or 1) and then matches it, with an `unreachable` arm; checks
  `swap`'s bounds again, with the panic's message built inline; and stores a 0 to a stack slot on every step. That is
  the generic code: `>` on `T: Ord` goes through `cmp`. The plain path takes 246 million, 10.5 times the release
  build: the MIR optimizer's inlining is what makes the generic sort affordable at all.
- **Without `swap` the gap is 2.84 times.** *insertion without `swap`* is the same sort exchanging the two elements
  by indexing (`let t = xs[j - 1]; xs[j - 1] = xs[j]; xs[j] = t;`). Rattle's indexing has no run-time check: being in
  bounds is a precondition, which a proved crate proves and an unproved one, like this, assumes. `swap` instead
  checks and panics, as its contract promises. Dropping the check saves 9.7 %: 21,183,495 against 23,448,114, 84
  instructions a step instead of 93. The rest of the gap is the comparison through `Ordering`, matched with an
  `unreachable` arm, and both elements loaded again and their addresses computed again for the exchange. Rust
  compiles both versions to the same count, 7,458,199. On the plain path the variant takes 49 million instead of
  246: there `swap` is a call with its check and the panic path's set-up on every step.
- **The second largest: the library sort, 3.41 times on random input and 3.73 rising.** It isn't the algorithm. A
  probe counted the comparisons through `sort_unstable_by` with a counting closure on the same input: Rattle 10,417
  and Rust 10,305 on random input, 999 and 999 rising. So Rattle takes 85 instructions a comparison and Rust 25, the
  same ratio as the insertion sort, from the same compiled code: comparisons through `Ordering`, bounds checks
  that LLVM removes, and values kept in memory.
- **Motoko's insertion sort is 6 times Rattle's and allocates 6,020,544 bytes**, 24 bytes 250,856 times, against
  251,625 swaps. The generic version, which moves the elements as they are through a compare function, allocates
  nothing and takes 12 % fewer instructions. Why the version written for `Nat64` allocates wasn't traced in its Wasm;
  these values use all 64 bits, so most of them don't fit Motoko's compact form. Motoko's merge sort takes 1.7 times
  Rattle's quicksort on random input and 14 times on rising input.

Module sizes, in bytes. *Rattle / it* divides Rattle's size after `wasm-opt` by the module's.

| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |
|---|---|---|---|---|---|---|---|---|
| Rattle | 8,619 | 7,579 | 515 | 16,118 | 15,014 | 515 | 1.00 | 1.00 |
| Rattle plain | 14,974 | 13,891 | 516 | 27,539 | 25,963 | 516 | 0.58 | 0.55 |
| Rust | 7,181 | 6,399 | 24 | 9,067 | 7,072 | 24 | 1.20 | 1.18 |
| Rust checked | 7,338 | 6,556 | 24 | 9,368 | 7,353 | 24 | 1.17 | 1.16 |
| Rust wasm64 | 7,163 | 6,389 | 24 | 9,050 | 7,053 | 24 | 1.20 | 1.19 |
| Motoko | 162,923 | 139,020 | 20,034 | 263,414 | 206,563 | 20,873 | 0.05 | 0.05 |
| Motoko, sorts | 187,815 | 164,503 | 20,124 | 309,711 | 243,863 | 20,963 | 0.05 | 0.05 |

The bytes that each sort adds:

| Sort | Rattle, bytes | Rattle, code | Rust, bytes | Rust, code | Motoko, bytes | Motoko, code |
|---|---|---|---|---|---|---|
| `sort_insertion` | 2,418 | 2,380 | 535 | 502 | 1,585 | 1,550 |
| `sort_insertion_generic` | - | - | - | - | 1,543 | 1,500 |
| `sort_unstable` | 3,312 | 3,258 | 4,054 | 4,004 | 28,938 | 28,892 |
| `sort_unstable_rising` | 3,283 | 3,222 | 4,093 | 4,036 | 28,735 | 28,681 |
| `sort_insertion_indexed` | 508 | 462 | 543 | 502 | - | - |

- What each module carries besides the kernels: Rattle and Rust no allocator and no runtime, only the system API's
  imports and the reply. Rattle's 515 bytes of data are the panic path's texts and its statics; Rust's 24 the trap
  texts. Motoko carries its runtime and its collector: about 160 KB, of which 20 KB of data, with or without
  a kernel.
- **Rattle's insertion sort is 4.5 times Rust's in bytes, and its library sort 0.82 times.** The insertion sort's
  2,418 bytes are mostly the panic path of `swap`'s bounds check, inlined into the method: about 900 of its 1,050
  lines of text. Rust has no such check, since LLVM proved the bounds. The library sort is the other way round:
  `core`'s quicksort takes fewer bytes than Rust's ipnsort; the two weren't compared function by function. Without
  `swap` the insertion sort is 508 bytes in Rattle and 543 in Rust. Motoko's
  sort adds 29 KB: `VarArray`'s merge sort and what it reaches of `core`.
- **The module of record went from 1,186 to 8,619 bytes** with the sort tasks (8,126 before the row without
  `swap`).

### SHA-256 in Rust

`sha256.sh` with Rust's three versions. *Rust warm* is `sha256_unrolled`, *Rust loops* `sha256_loops`, both the
same source as Rattle's; *Rust `sha2`* the crate.

| Message | Rattle cold | Rattle warm | Rattle loops, warm | Rattle plain warm | Rattle plain loops, warm | Rust warm | Rust loops, warm | Rust `sha2`, warm | Motoko `fromBlob` | Motoko `Hasher` | Rattle message | Motoko message | Motoko allocated | Rattle warm / Rust warm | Rattle warm / `fromBlob` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| empty, opt | 6,352 | 6,352 | 12,254 | 6,493 | 13,893 | 5,250 | 8,854 | 5,608 | 9,329 |  | 16,749 | 24,331 | 1,632 | 1.21 | 0.68 |
| abc, opt | 6,421 | 6,421 | 12,323 | 6,580 | 13,980 | 5,303 | 8,907 | 5,713 | 12,109 |  | 16,890 | 29,897 | 1,632 | 1.21 | 0.53 |
| 0..31, opt | 7,088 | 7,088 | 12,990 | 7,421 | 14,821 | 5,718 | 9,322 | 5,713 | 14,384 | 6,856 | 18,253 | 34,505 | 1,632 | 1.24 | 0.49 |
| 100..154, opt | 7,617 | 7,617 | 13,519 | 8,088 | 15,488 | 6,044 | 9,648 | 5,713 | 16,721 |  | 19,334 | 39,225 | 1,632 | 1.26 | 0.46 |
| empty, raw | 11,388 | 11,388 | 20,789 | - | - | 5,250 | 8,858 | 5,610 | 11,408 |  | 27,366 | 28,949 | 1,632 | 2.17 | 1.00 |
| abc, raw | 11,475 | 11,475 | 20,876 | - | - | 5,305 | 8,913 | 5,715 | 14,917 |  | 27,543 | 35,973 | 1,632 | 2.16 | 0.77 |
| 0..31, raw | 12,316 | 12,316 | 21,717 | - | - | 5,720 | 9,328 | 5,715 | 17,653 | 9,476 | 29,254 | 41,503 | 1,632 | 2.15 | 0.70 |
| 100..154, raw | 12,983 | 12,983 | 22,384 | - | - | 6,046 | 9,654 | 5,715 | 20,407 |  | 30,611 | 47,057 | 1,632 | 2.15 | 0.64 |

| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |
|---|---|---|---|---|---|---|---|---|
| Rattle | 13,306 | 12,669 | 308 | 39,643 | 38,981 | 308 | 1.00 | 1.00 |
| Rattle plain | 13,009 | 12,361 | 308 | 39,835 | 39,081 | 308 | 1.02 | 1.02 |
| Rust | 20,732 | 19,786 | 346 | 21,860 | 20,142 | 346 | 0.64 | 0.64 |
| Motoko | 222,407 | 198,949 | 20,503 | 350,893 | 286,370 | 21,342 | 0.06 | 0.06 |

- Rattle's unrolled hash takes 1.21 to 1.26 times Rust's from the same source, and its loop version 1.38 to 1.40
  times. The crate `sha2` is within 7 % of the unrolled source. Without `wasm-opt`, Rattle's unrolled module takes 2.2
  times Rust's: `wasm-opt` does for Rattle what LLVM already did for Rust.
- The Rust module carries the crate `sha2` beside the two versions, hence its 20 KB.

### Today's count of `generic.rt`'s `sort`

`canisters/measure.sh` on the release build: the `sort` query of `canisters/generic.rt` on its 64 descending bytes
takes 186,778 instructions, 92.6 a swap; on the plain path before `wasm-opt` 2,925,377, the "3.0 million" that it cost
at step 4 before the optimizer. The 92.6 a swap there and the 93 a step of the insertion sort here are the same loop.

### What the merge of step 9 changed

Every count of the tables above that existed before is the same after the merge of `wasm-backend-select`, which
brought step 9, with one exception: the plain path's insertion sort went from 241,952,287 to 245,985,238 (+1.7 %).
The release build's count, the number of record, didn't move. The SHA-256 counts and sizes are all the same.

## Running it

From `rattle/`, with `moc`, `mops`, `wasm-opt`, `wasm-tools`, `rustup` and Cargo on the `PATH`, and the toolchains
of `rust/rust-toolchain.toml` (with the target `wasm32-unknown-unknown`) and `nightly-2026-08-15` (with `rust-src`)
installed. `RUST_NIGHTLY` names another nightly:

```sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/bench/run.sh
```

It builds the canisters of the three languages, and Rattle's on both paths, optimises them, and plays [`cases.txt`](cases.txt) on the raw and on the optimised modules, and on the plain path's optimised module. It checks every checksum, and prints the versions, the sizes and the table above. It exits with 1 if a checksum is wrong or a case fails. A Motoko count with a nonzero allocation is printed with a mark.
