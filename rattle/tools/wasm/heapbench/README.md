# The heap benchmark: a vector against Rust's `Vec` and Motoko's `List`

A vector of 100,000 numbers, grown one element at a time and emptied again, twice, on the Internet Computer. In Rattle it is a `Vec<u64>` on `heap::Heap`, the library's allocator that reuses memory: that is the row that counts, on the release build. The same `Vec` on `bump` is beside it as a comparison. In Motoko it is a `List<Nat>` of the package `core`, and a `List<Nat64>` with wrapping arithmetic, whose elements and arithmetic match Rattle's. It is the heap counterpart of the benchmark without a heap on `wasm-backend-bench-stacked`.

## Method

Each canister keeps one vector between messages, and has two update methods:

- `grow` adds 0, 1, …, 99,999 at the end, and replies with the size and the instructions of the adds.
- `shrink` removes every element, last first, folds them into a checksum (`sum * 31 + x`, wrapping in 64 bits), and replies with it and the instructions.

[`run.sh`](run.sh) plays install, then `grow`, `shrink`, `grow`, `shrink`, and reads the canister's memory size from PocketIC after each. It checks every size and checksum. Counts are instructions between two reads of the counter inside the message (`ic0.performance_counter` and `Prim.performanceCounter`), so they leave out the message's fixed cost, Candid, and Motoko's collector unless it runs between the two reads. Memory is the canister's Wasm memory, which never shrinks.

What each side does:

- **Rattle, `grow`** ([`vec.rt`](vec.rt)): `Vec::push` through `ic0::State` (a `RefCell`). An element is 8 bytes in the vector's one buffer, and no element is allocated on its own. When the buffer is full its capacity doubles, up to 131,072: 18 reallocations, each of which copies the elements unless the allocator can grow the block where it is.
- **Rattle, `shrink`**: `Vec::pop` for each element, which lowers the length and frees nothing, then one `shrink_to_fit`, which gives the whole buffer back to the allocator. The table shows the two counts as pops + `shrink_to_fit`. With `heap` the freed buffer is used again by the next `grow`; with `bump` it is lost, and so is every buffer that a doubling leaves behind.
- **Motoko, `grow`** ([`list.mo`](list.mo)): `List.add` writes `?element` into a slot of the last data block. When the blocks are full it allocates a new one of null slots (data blocks grow about as the square root of the size) and, now and then, a larger index block. Elements are never copied. A small `Nat` is stored in the slot itself: a `List` does not allocate a cell for each element. It allocates 837,576 bytes for 100,000 elements, 8.4 bytes each.
- **Motoko, `shrink`**: `List.removeLast` reads the slot and writes null. At a block's start it drops the block after the next (one empty block is kept) and may shrink the index block. The dropped blocks are left to the incremental collector, outside the counted window. The removals allocate 30,480 bytes.
- **Motoko with `Nat64`** ([`list64.mo`](list64.mo)): the same `List` code, with `Nat64` elements, a `Nat64` loop counter and wrapping operators (`i +%= 1`, `sum *% 31 +% x`), so that no step of a loop is checked or of any size, and no element is converted. It allocates exactly as much as the `Nat` row, 837,576 bytes per `grow` and 30,480 per `shrink`: a `Nat64` of these values sits in its slot unboxed, as a small `Nat` does, so neither row allocates for each element. A `Nat64` too large for the compact form may be boxed; these values don't reach it.
- Both sides do the same adds and removals at the end of a growable array, with the same values and the same checksum. The differences are where the costs fall: Rattle copies on growth and frees the buffer in one call at the end; Motoko never copies, allocates and drops blocks as it goes, and leaves the freeing to the collector. Motoko's `Nat` is a checked, arbitrary-precision number: `i += 1` is checked, and the checksum converts each element to `Nat64`.

## Versions

- Rattle: the release build, `mir_to_wasm canister` and then `wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`, as in [`../canisters/measure.sh`](../canisters/measure.sh).
- Motoko compiler 2.3.1, `moc --release`, with its default and only persistence mode, enhanced orthogonal persistence, whose collector is the incremental one. Then the same `wasm-opt`. The row without `wasm-opt` is the module as `moc` wrote it.
- `core` 2.7.1 of mops.one, pinned by [`mops.toml`](mops.toml) and [`mops.lock`](mops.lock).
- `wasm-opt` version 133, and PocketIC server 15.0.0, which doesn't charge 80,000 instructions for each Wasm page that a message touches first (`../NOTES-step-6.md` parts 13 and 14).

## Results

Instructions, and memory in bytes. Two runs gave the same numbers. Measured at `bcd8896d5`, on step 6 (`d35a7c5b1`); the numbers on step 8 follow in the next section.

| Canister | Grow 1 | Shrink 1 | Grow 2 | Shrink 2 | Memory: install | after grow 1 | after shrink 1 | after grow 2 | after shrink 2 |
|---|---|---|---|---|---|---|---|---|---|
| Rattle `Vec`, `heap::Heap` | 4,820,964 | 3,200,511 + 499 | 3,972,917 | 3,200,511 + 499 | 1,290,039 | 30,453,559 | 30,453,559 | 30,453,559 | 30,453,559 |
| Rattle `Vec`, `bump` | 4,759,751 | 3,200,511 + 298 | 4,759,783 | 3,200,511 + 298 | 1,197,755 | 3,753,659 | 3,753,659 | 6,309,563 | 6,309,563 |
| Motoko `List<Nat>` | 44,855,512 | 37,971,305 | 44,853,531 | 37,971,028 | 5,482,898 | 6,269,330 | 6,334,866 | 7,186,834 | 7,186,834 |
| Motoko `List<Nat>`, without wasm-opt | 49,872,805 | 45,546,484 | 49,870,490 | 45,546,205 | 5,580,625 | 6,367,057 | 6,432,593 | 7,284,561 | 7,284,561 |
| Motoko `List<Nat64>`, wrapping | 40,955,498 | 36,971,305 | 40,953,517 | 36,971,028 | 5,482,013 | 6,268,445 | 6,333,981 | 7,185,949 | 7,185,949 |
| Motoko `List<Nat64>`, wrapping, without wasm-opt | 46,172,792 | 44,446,484 | 46,170,477 | 44,446,205 | 5,580,771 | 6,367,203 | 6,432,739 | 7,284,707 | 7,284,707 |

- **Rattle on `heap` takes a ninth to a twelfth of Motoko's instructions.** Growing to 100,000 costs 4,820,964 the first time and 3,972,917 the second, about 40 to 48 an element, against 44,855,512 and 44,853,531 for Motoko, about 449. Emptying costs 3,201,010 (32 an element), against 37,971,305 (380).
- **`heap` reuses the memory.** The first `grow` maps a large region, so the canister's memory goes from 1.3 MB to 30.5 MB, and then it stays there for every later round. The second `grow` is 848,047 instructions cheaper than the first, which also set up the region and found every block anew; how the difference splits was not taken apart.
- **`bump` never gives memory back.** Each round adds 2,555,904 bytes, 39 Wasm pages: every buffer of every doubling, the last one of 1 MB and the ones before it of about as much together, and the rounding of each mapping. Its counts are the same in both rounds. It is a little faster than `heap` the first time, and slower the second.
- **Motoko's memory starts larger and grows more slowly.** 5.5 MB after install, 0.79 MB more after the first `grow`, 0.07 MB more after the first `shrink`, and 7.2 MB after the second `grow`, where it stays after the second `shrink`. How much of that the collector could give back for reuse was not measured.
- **The element type explains little of the difference.** With `Nat64` and wrapping arithmetic Motoko's `grow` falls by 3,900,014 instructions, 39 an element, 9 %, from the checked `Nat` counter; its `shrink` by exactly 1,000,000, 10 an element, 3 %, from `natToNat64`. Rattle on `heap` still takes an eighth to a tenth of Motoko's `grow` and a twelfth of its `shrink`. The rest is in `List.add` and `List.removeLast` themselves and in what Motoko does around a write into a mutable array.
- `wasm-opt` saves Motoko 10 % on `grow` and 17 % on `shrink`, with either element type.

## On step 8

The same benchmark, rebased onto step 8 (`486e8f695`) and run there (the branch's commit `a5e20c997`, whose benchmark is that of `bcd8896d5`), with the same tools: Motoko compiler 2.3.1, `core` 2.7.1, `wasm-opt` version 133, PocketIC server 15.0.0. Two runs gave the same numbers. Every size and checksum is right, and every Motoko count and memory size is the same as on step 6, so only Rattle's rows are shown, step 6 beside step 8.

| Rattle | `heap::Heap`, step 6 | `heap::Heap`, step 8 | `bump`, step 6 | `bump`, step 8 |
|---|---|---|---|---|
| Grow 1 | 4,820,964 | 4,819,596 | 4,759,751 | 4,761,973 |
| Shrink 1 | 3,200,511 + 499 | 3,200,511 + 499 | 3,200,511 + 298 | 3,200,511 + 298 |
| Grow 2 | 3,972,917 | 3,972,995 | 4,759,783 | 4,761,607 |
| Shrink 2 | 3,200,511 + 499 | 3,200,511 + 499 | 3,200,511 + 298 | 3,200,511 + 298 |
| Memory: install | 1,290,039 | 1,291,559 | 1,197,755 | 1,199,068 |
| after grow 1 | 30,453,559 | 8,959,271 | 3,753,659 | 3,427,292 |
| after shrink 1 | 30,453,559 | 8,959,271 | 3,753,659 | 3,427,292 |
| after grow 2 | 30,453,559 | 8,959,271 | 6,309,563 | 5,589,980 |
| after shrink 2 | 30,453,559 | 8,959,271 | 6,309,563 | 5,589,980 |

- **`heap` needs 9.0 MB, not 30.5 MB.** This is step 7's page runtime (`../NOTES-step-7.md`), the change this benchmark had not seen. Before it `MapPages` was `memory.grow`, which gives no alignment, and `UnmapPages` did nothing. So when `heap`'s `map_aligned` found a mapping that wasn't aligned to 2 MiB, it released it, which lost it, and mapped a larger one; and every range it released later was lost too. Now a request for a multiple of 2 MiB comes back aligned, and a range released goes into the pool and is used again. As before, the memory stays where the first `grow` leaves it.
- **`bump` grows by 2,162,688 bytes a round, not 2,555,904**, 33 Wasm pages instead of 39. `bump` never gives memory back, so this comes from how a mapping is rounded: `memory.grow` gave whole 64 KiB pages and the rest of the last one was lost, while the page runtime rounds a mapping to 4,096 and keeps the rest of the 64 KiB unit for the next mapping. That accounts for the direction; the six pages were not counted out one by one.
- **The counts barely move**, by at most 2,222 of 4.8 million (0.05 %). `bump`'s `grow` costs about 2,000 more in both rounds: each of its mappings is now a call of the page runtime, not one `memory.grow`; per mapping that was not taken apart. `heap`'s first `grow` costs 1,368 less, which fits its mapping fewer times; its second `grow` costs 78 more: unexplained. The `shrink` counts are the same.
- **Memory after install** is 1,520 bytes more with `heap` and 1,313 more with `bump`, likely the page runtime's code in the module and its static, the pool; not taken apart.

## Rust, sorting and module sizes

Rust joins as a third language, sorts of 100,000 numbers join the vector, and the size of every module is a result of
its own. Measured on `wasm-backend-bench-heap` after the merge of `wasm-backend-select` (the lowering of the intrinsic
`Select`, `../NOTES-select.md`), which also brought step 9. Two runs gave the same output.

### Method

- **Rust `Vec`** ([`vec.rs`](vec.rs)): a port of `vec.rt` with `std`, for `wasm32-unknown-unknown`, whose `std`
  allocates with dlmalloc. A `thread_local!` `RefCell<Vec<u64>>` stands for `ic0::State`, and the system API's
  imports are declared by hand ([`ic0.rs`](ic0.rs)): no `ic-cdk`, no crate outside the toolchain. Rust 1.97.0, pinned
  by [`rust/rust-toolchain.toml`](rust/rust-toolchain.toml); profile `opt-level = 3`, `lto`, `codegen-units = 1`,
  `panic = "abort"`, no overflow checks; then the same `wasm-opt`.
- **Sorts** ([`sort.rt`](sort.rt), [`sort.rs`](sort.rs), [`sort.mo`](sort.mo)): 100,000 numbers of xorshift64
  (13, 7, 17) from the seed of the benchmark without a heap, or 0, 1, 2, … (*rising*), in a `Vec<u64>` built before
  the first counter read (Rattle's on `heap::Heap`), sorted in place. Rattle: `core`'s `sort_unstable` and `std`'s
  stable `sort`, which takes its buffer from the heap. Rust: `slice::sort_unstable` and `slice::sort`. Motoko:
  `VarArray.sortInPlace` of `core` 2.7.1, a stable merge sort, on a `[var Nat64]`; it is in both pairs of rows, since
  `core` has no unstable sort for it. Each query checks that the result ascends and replies with `sum *w 31 +w x`
  over it, which `run.sh` computes itself and compares.

### Results

| Canister | Grow 1 | Shrink 1 | Grow 2 | Shrink 2 | Memory: install | after grow 1 | after shrink 1 | after grow 2 | after shrink 2 |
|---|---|---|---|---|---|---|---|---|---|
| Rattle `Vec`, `heap::Heap` | 4,819,596 | 3,200,511 + 499 | 3,972,995 | 3,200,511 + 499 | 1,291,559 | 8,959,271 | 8,959,271 | 8,959,271 | 8,959,271 |
| Rattle `Vec`, `bump` | 4,761,973 | 3,200,511 + 298 | 4,761,607 | 3,200,511 + 298 | 1,199,068 | 3,427,292 | 3,427,292 | 5,589,980 | 5,589,980 |
| Rust `Vec`, dlmalloc | 3,859,514 | 1,050,494 + 566 | 2,904,605 | 1,050,494 + 409 | 1,141,372 | 3,369,596 | 3,369,596 | 3,369,596 | 3,369,596 |
| Motoko `List<Nat>` | 44,855,512 | 37,971,305 | 44,853,531 | 37,971,028 | 5,482,898 | 6,269,330 | 6,334,866 | 7,186,834 | 7,186,834 |
| Motoko `List<Nat>`, without wasm-opt | 49,872,805 | 45,546,484 | 49,870,490 | 45,546,205 | 5,580,625 | 6,367,057 | 6,432,593 | 7,284,561 | 7,284,561 |
| Motoko `List<Nat64>`, wrapping | 40,955,498 | 36,971,305 | 40,953,517 | 36,971,028 | 5,482,013 | 6,268,445 | 6,333,981 | 7,185,949 | 7,185,949 |
| Motoko `List<Nat64>`, wrapping, without wasm-opt | 46,172,792 | 44,446,484 | 46,170,477 | 44,446,205 | 5,580,771 | 6,367,203 | 6,432,739 | 7,284,707 | 7,284,707 |

Rattle's shrink is the pops + `shrink_to_fit`. Bytes allocated by Motoko, grow and shrink, two rounds: `Nat` 837,576, 30,480, 837,376, 30,480; `Nat64` 837,576, 30,480, 837,376, 30,480. Rattle's capacity after grow and after shrink: heap 131,072 / 0 / 131,072 / 0, bump 131,072 / 0 / 131,072 / 0, rust 131,072 / 0 / 131,072 / 0.

| Sort, 100,000 numbers | Rattle | Rust | Motoko | Motoko allocated | Rattle / Rust | Rattle / Motoko |
|---|---|---|---|---|---|---|
| no sort | 200 | 200 | 218 | 0 | 1.00 | 0.92 |
| `sort_unstable`, random | 139,099,107 | 43,357,323 | 263,036,010 | 400,024 | 3.21 | 0.53 |
| `sort_unstable`, rising | 5,800,659 | 1,400,195 | 143,632,838 | 400,024 | 4.14 | 0.04 |
| stable `sort`, random | 133,468,371 | 60,239,070 | 263,036,010 | 400,024 | 2.22 | 0.51 |
| stable `sort`, rising | 5,801,123 | 1,901,075 | 143,632,838 | 400,024 | 3.05 | 0.04 |

Module sizes, in bytes. *Rattle / it* divides Rattle's size after `wasm-opt` by the module's: the vector modules by
Rattle's on `heap::Heap`, the sort modules by Rattle's sorts.

| Module | Bytes | Code | Data | Bytes, raw | Code, raw | Data, raw | Rattle / it, bytes | Rattle / it, code |
|---|---|---|---|---|---|---|---|---|
| Rattle `Vec`, `heap::Heap` | 33,609 | 33,125 | 101 | 193,836 | 74,501 | 118,587 | 1.00 | 1.00 |
| Rattle `Vec`, `bump` | 6,654 | 6,278 | 84 | 13,249 | 11,668 | 1,226 | 5.05 | 5.28 |
| Rust `Vec`, dlmalloc | 14,494 | 13,149 | 756 | 20,710 | 14,945 | 762 | 2.32 | 2.52 |
| Motoko `List<Nat>` | 160,648 | 137,315 | 20,312 | 257,959 | 203,832 | 21,151 | 0.21 | 0.24 |
| Motoko `List<Nat64>` | 159,759 | 136,415 | 20,320 | 258,101 | 203,911 | 21,159 | 0.21 | 0.24 |
| Rattle sorts | 37,897 | 36,939 | 497 | 202,302 | 82,487 | 118,955 | 1.00 | 1.00 |
| Rust sorts | 25,907 | 23,910 | 1,319 | 34,247 | 26,713 | 1,322 | 1.46 | 1.54 |
| Motoko sorts | 183,910 | 160,813 | 20,124 | 304,594 | 240,387 | 20,963 | 0.21 | 0.23 |

- **The vector.** Rust's `grow` takes 0.80 times Rattle's on `heap::Heap` in the first round and 0.73 in the
  second; its pops take a third of Rattle's: 10.5 instructions an element against 32. The pop loops weren't taken
  apart. Rust's memory stays at 3.4 MB in both rounds, since dlmalloc reuses the freed buffer and never maps more;
  Rattle's `heap` holds 9.0 MB, and `bump` grows by 2.2 MB a round.
- **The sorts.** `sort_unstable` takes 3.21 times Rust's on random input and 4.14 times on rising input, the stable
  `sort` 2.22 and 3.05 times. That is the ratio of the 1,000-number sorts of the benchmark without a heap (3.41 and
  3.73), where both sorts were shown to make the same comparisons: the gap is the compiled code. Rattle's stable sort
  is 4 % faster than its unstable one on random input, and Rust's 39 % slower than its own. Motoko's merge sort takes
  2.0 times Rattle's stable sort on random input, 25 times on rising input, and allocates a buffer of 400,024 bytes,
  half the array.
- **What each module carries besides the kernels.** Rattle on `heap::Heap`: the allocator and step 7's page runtime,
  33.6 KB after `wasm-opt`; on `bump` 6.7 KB. Rust: `std`'s `Vec`, `RefCell` and dlmalloc, 14.5 KB. Motoko: its runtime
  and collector, about 160 KB, of which 20 KB of data. Rattle's raw modules on `heap::Heap` have 118 KB of data, a
  static that is zero but for 69 bytes, which `wasm-opt` drops since the memory starts zeroed; that is most of the difference between
  the raw 194 KB and the 34 KB after `wasm-opt`. The sort modules add the sorts to the same: Rattle 37.9 KB, Rust
  25.9 KB, Motoko 184 KB.
- **Step 9 changed nothing here:** after the merge, Rattle's and Motoko's vector counts and memory are those of the
  section on step 8 above, to the instruction and the byte.

## Running it

From `rattle/`, with `moc`, `mops`, `wasm-opt`, `wasm-tools`, `rustup` and Cargo on the `PATH`, and the toolchain of
`rust/rust-toolchain.toml` with its target `wasm32-unknown-unknown`:

```sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/heapbench/run.sh
```

It prints the versions and the tables, and exits with 1 if a size, a checksum or a case is wrong.
