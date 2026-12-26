# The heap

How a crate gets a heap, the two allocators that work, and the page runtime under them.

A crate that allocates names its allocator, and depends on `alloc` and on the allocator's crate:

```rust
use heap::Heap;

#[global_allocator]
static HEAP: Heap = Heap;
```

with `deps = ["//library/alloc", "//library/heap"]`. `Box`, `Vec` and the rest of `alloc` then work in programs and canisters. Without the line, `global::allocate` has no definition and the tool refuses the crate. Two allocators of the library work:

- **`heap`**, the one to use. It gives freed blocks back and uses them again, so a canister that makes and drops vectors stays at the same memory size from one message to the next ([`canisters/journal_heap.rt`](../canisters/journal_heap.rt); `measure.sh` checks it). The pages it unmaps go back to the page runtime (below), which gives them out again. `journal_heap` is at 6.3 MB after its first `fill` of 100,000 bytes, 27.3 MB before the page runtime, and stays there. On PocketIC 15.0.0, release build, filling an empty log with 100,000 bytes takes 4,889,619 instructions with `heap` the first time, against 4,843,250 with `bump`, 1 % more, and 4,701,751 after a `clear`, when the vector keeps its block. On PocketIC 16.1.0, which charges for each page a message touches first as the Internet Computer does, the first fill took 7.9 million against 6.1 million with `bump`, since `heap` touches more new pages (`NOTES-step-6.md` parts 12 to 14). It registers a function for the thread's end, which a canister never reaches: that function is the module's one table entry.
- **`bump`**, `use bump::PerThread;` and `static HEAP: PerThread = PerThread;` with `//library/bump`. It is smaller and its first allocation is cheaper, but it never gives anything back (below).

## The page runtime

Wasm can only grow its memory, so `MapPages` and `UnmapPages` are calls of a small runtime inside the module, the crate [`runtime/pages.rt`](../runtime/pages.rt), `wasm_runtime` (step 7, [`BRIEF-step-7.md`](../BRIEF-step-7.md)). The rules of `defs.bzl` and the check scripts pass its MIR files after the crate's own; a module that never maps pages reaches none of it and is the bytes it was. `map_pages(size)` rounds `size` up to 4,096 and takes the first free range that fits; a size that is a multiple of 2 MiB gets a start aligned to 2 MiB, which `heap` asks for when it maps a segment. When no range fits it grows the memory by whole 64 KiB units, from the end of the last free range if that range reaches the top. It gives null when the memory can't grow or `size` is above 2^47. `unmap_pages(start, size)` puts the range back into the pool, merged with free ranges next to it; it ignores a size of 0, a start that isn't a multiple of 4,096, and a range that is already free in part. The pool holds 64 free ranges in address order; when it is full, the smallest range is dropped and its pages are lost. A range given back is cleared when it is taken again, about 1.0 instruction per byte on PocketIC 15.0.0 (1,049,033 for 1 MiB, release build); fresh pages are zeros already. `RemapPages` gives null, which the library takes as "map and copy".

The tool sends `MapPages` to `map_pages` and `UnmapPages` to `unmap_pages` everywhere but in the runtime's own instances, which keep `memory.grow`: those that the runtime's two functions reach through calls and function pointers. `dump` lists them as `page runtime: fn 20 wasm_runtime::map_pages`. On the default path they are roots for the compiler's optimizer and are never inlined, since a copy outside the runtime would call the runtime again. A crate that maps pages without the runtime's MIR files is refused with `error: f: maps pages without the page runtime among the MIR files`. What remains: the memory never shrinks, a range that doesn't fit into a full pool is lost, and a reused range is cleared at the cost above.

`bump` cuts blocks from chunks of 64 KiB and gives a block above 16 KiB pages of its own. **What `bump` doesn't do**: it gives nothing back. A freed block is lost, it never calls `UnmapPages`, and the memory never shrinks, so a canister that makes and drops vectors grows with each (`NOTES-step-6.md` part 7). A vector that is cleared keeps its block and is used again. A request that the memory can't meet is an error for `try_reserve` and a trap (`unreachable`) for `reserve`, `push` and `with_capacity`.

The module still has one global and no memory maximum. `bump` grows the memory only when its chunk is used up. Its chunk pointer is a thread local, which an update that commits keeps, so a message's first allocation may come from a chunk that an earlier message started, with no `memory.grow`. What `NOTES-step-6.md` part 13 measured is `buffer`'s `boxes` 1, one box in a query, whose changes are dropped, so that it starts from the memory as install left it, on the release build. On PocketIC 16.1.0 it costs 322,869 instructions: 4 × 80,000 is the charge for the four 64 KiB pages that the message touches first, as the Internet Computer charges it, and 2,869 is the rest, the code and the growth. `memory.grow` itself costs 300 on the Internet Computer, by the planning session's reading of its source, not measured here. On PocketIC 15.0.0, which the checks use and which charges 16 for a page touched first, the same message costs 2,933.
