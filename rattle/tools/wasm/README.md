# mir_to_wasm

`mir_to_wasm` reads the MIR files of a Rattle program or canister and writes a WebAssembly module. It is the start of a backend that turns Rattle crates into canisters for the Internet Computer. Its plan is in [`SPEC.md`](SPEC.md) (step 1: scalars and control flow), [`SPEC-step-2.md`](SPEC-step-2.md) (step 2: memory and aggregates), [`SPEC-step-3.md`](SPEC-step-3.md) (step 3: generic code), [`SPEC-step-4.md`](SPEC-step-4.md) (step 4: the first canister) and [`SPEC-step-5.md`](SPEC-step-5.md) (step 5: the compiler's optimizer in front of the tool). What each step found is in [`NOTES.md`](NOTES.md), [`NOTES-step-2.md`](NOTES-step-2.md), [`NOTES-step-3.md`](NOTES-step-3.md), [`NOTES-step-4.md`](NOTES-step-4.md) and [`NOTES-step-5.md`](NOTES-step-5.md).

The tool is a separate program, written in Rattle in the Rust dialect, and it reuses the compiler's decoder for MIR files. It isn't proved, so run it only on MIR that you trust.

## Use

```text
usage: mir_to_wasm list MIR...
       mir_to_wasm dump CRATE MIR...
       mir_to_wasm dump-plain CRATE MIR...
       mir_to_wasm compile CRATE OUTPUT MIR...
       mir_to_wasm compile-plain CRATE OUTPUT MIR...
       mir_to_wasm dump-canister [--kept [--drop NAME | --keep NAME | --restores]...] MIR...
       mir_to_wasm dump-canister-plain [--kept [--drop NAME | --keep NAME | --restores]...] MIR...
       mir_to_wasm canister [--kept [--drop NAME | --keep NAME | --restores]...] OUTPUT MIR...
       mir_to_wasm canister-plain [--kept [--drop NAME | --keep NAME | --restores]...] OUTPUT MIR...
```

`MIR...` are the `.rtm` files of the program or canister and of every crate below it, in any order, and `CRATE` is the program's crate name.

| Subcommand | What it does |
|---|---|
| `list` | For each file: each function's name, whether it is generic, its parameter types and its result type; then its declarations by kind and name, its foreign names, and each function's crossing (`export SYMBOL by NAME`, `import SYMBOL by NAME`). It follows nothing. |
| `dump` | First the line `instances: N of M functions`. Then the MIR of each instance that `CRATE::main` reaches, with its number, its name and its generic arguments, one statement on a line, and nested bodies indented. It adds the class and layout of each type the instance names, the frame slots and the frame's size, and after each call the instance it calls; at the end each reached static with its address and bytes. |
| `compile` | Writes a module to `OUTPUT` that exports `CRATE::main` as `main`, a function that takes nothing and returns an `i32`, and its memory as `memory`. It has no import. |
| `dump-canister` | As `dump`, for a canister: after the first line, the imports and the exports, and a call of an import as `call import I ic0.NAME`. |
| `canister` | Writes a canister's module to `OUTPUT` (see [Canisters](#canisters)). |
| `--kept`, right after `canister` or `dump-canister` | The canister's module is a kept module, which keeps the canister's state across an upgrade (see [Kept modules](#kept-modules)). The dump is that module's: the statics that aren't kept at their places in it, the guard among the exports, the kept runtime's functions among the instances, and at the end lines that start with `kept: `, one for each kept static with its name, size, alignment, slot and first bytes. |
| `--drop NAME`, after `--kept`, any number of times | The kept module drops the static of that name from a memory that has it. The name is as the dump prints it, such as `keeper::EXTRA`. |
| `--keep NAME`, after `--kept`, any number of times, in any order with `--drop` | The kept module keeps the canister's static or thread local of that name, whose source has no mark. The name is as the dump prints it, such as `counter::COUNT`, or `till::STATE::SLOT` for the thread local `STATE` of `access::thread_local!`. |
| `--restores`, after `--kept`, in any order with the names | The kept module may come to a new memory by an upgrade: its guard then calls the canister's own `canister_post_upgrade` there too, which restores the state from stable memory or traps (see [Stable memory](#stable-memory)). A canister without that function is an error. |
| `dump-plain`, `compile-plain`, `dump-canister-plain`, `canister-plain` | The same on the plain path (see [Two paths](#two-paths)), with the arguments of their default twins. |

On an error the tool prints lines that start with `error: ` and exits with status 1, and `compile` then writes nothing. Any construct that it doesn't support is an error, as in `error: f: unsupported MIR: WithStorage`.

From Bazel, `wasm_module(name, program)` in [`defs.bzl`](defs.bzl) gives the module of a `rattle_binary`, and `canister_module(name, canister)` that of a `rattle_library` that is a canister, each as `NAME.wasm`, on the default path. With `optimized = False` they run `compile-plain` and `canister-plain`; such a module is named `NAME_plain_wasm` here. `canister_module` with `kept = True` runs its command with `--kept`, with `--drop` for each name in `drops`, with `--keep` for each name in `keeps`, and with `--restores` if `restores = True`; the kept runtime's MIR files then follow the page runtime's.

## Two paths

- The **default path**, `compile` and `canister`, first runs the compiler's MIR optimizer of `-O3` once over all the crates as one, from the entry points or `main`, on one thread, and then lowers the result as the plain path does. It runs nothing else of the compiler: no pruning, no folding of statics, no plain atomics, no hints. A static that a method writes stays in memory. The entry points and the imports are checked first, on the MIR as given, so a canister is refused with the same lines on both paths. The copies that a descriptor may lead to are dropped.
- The **plain path**, `compile-plain` and `canister-plain`, lowers the MIR as the front end wrote it, without the optimizer. It is the reference, and it stays tested.
- The **release build** of a canister is `mir_to_wasm canister` and then `wasm-opt -O3 --optimize-instructions` (see [Canisters](#canisters)). Every instruction count of record is taken on it.

The two paths agree for code without faults: the optimizer may assume that an index is in range and that a strict operator doesn't overflow. No theorem covers either path. The generic sort of 64 bytes takes about a tenth of the instructions on the release build (`NOTES-step-5.md`).

## What is supported

- **Functions**: Generic or not, but not coroutines. Every instance that `main` reaches becomes a Wasm function (see below).
- **Types**: `()`, `bool`, integers of up to 64 bits (`usize` and `isize` are 64 bits), raw pointers and references, and structs, tuples, enums and arrays, aligned to at most 16 bytes. Their layouts come from the compiler's layout crate, `//compiler/backend/abi/layout`. A `bool` or an integer of up to 32 bits is an `i32`, and a wider one or a pointer an `i64`. Narrow integers are kept zero- or sign-extended. A type with no variants, such as `!`, has no value.
- **Statements**: Assignments, `Store`, `WithStorage`, direct calls, method calls through a witness known at compile time, `Cond`, `Switch`, `Block`, `Loop`, `Exit`, `Return`, `Abort` and `Unreachable`, and `Bulk` that fills or compares bytes, or copies them with or without overlap (`memory.copy`, which handles overlap). An abort is Wasm's `unreachable`, so it traps.
- **Values**: Copies of locals, constants (pointer constants too), `Neg`, `Not`, the arithmetic, bitwise, shift and comparison operators in strict or wrapping mode, `RotateLeft` and `RotateRight` on all integers (as `rotl` and `rotr`, which take the amount modulo the width, as the specification of `rotate_right` does; a value of 8 or 16 bits is repeated across the `i32` first), saturating `Add`, `Sub` and `Mul` on all integers, `LeadingZeros`, `TrailingZeros` and `CountOnes` (`clz`, `ctz`, `popcnt`, on a narrow value masked to its width), `SwapBytes`, `ReverseBits`, `Abs` in wrapping mode on signed integers, `ThreeWay`, `Min` and `Max` in strict mode, casts from `bool` to integers and between integers, `Construct`, `Extract`, `VariantOf`, `VariantAt`, `Load`, `AddressOf`, `ConstValue`, `SizeOf`, `AlignOf`, `StaticPointer`, `ThreadLocalPointer` and `FunctionPointer` (see [Memory and calls](#memory-and-calls)). A `MaybeUninit<T>` has the class of `T`. Places may have the projections `Field`, `Element`, `Further` and `Unaligned`.
- **Intrinsics**: `Repeat` (one `memory.fill` when the value is a constant integer or `bool` whose bytes are all the same, such as a zero; otherwise a loop of element stores), `Addr` and `WithAddr`, a `Transmute` from an aggregate to a value, `Wide` into a pair (`OverflowingMul` on all integers, `OverflowingAdd` and `OverflowingSub` with a carry on `u64`, and `WideningMul` with two addends on unsigned integers; the high half of a 64-bit product is built from four 32-bit products, in two more `i64` locals), the atomics `AtomicLoad`, `AtomicStore`, `Swap`, `CompareExchange` and `Fetch` with a wrapping add, as plain loads and stores, the system call `report` of a panic (see [Canisters](#canisters)), and the pages of the heap: `MapPages` and `UnmapPages` are calls of the page runtime, and `RemapPages` gives null (see [The page runtime](#the-page-runtime)).
- **Statics**: Read-only and writable, with constants that are scalars, aggregates, repeats, pointers to other statics and pointer constants. Thread locals are statics of zeros.

Everything else is refused, including `dyn` (tables and method calls through them), indirect calls (a call through a function pointer), floats, 128-bit integers, SIMD, types aligned to more than 16 bytes, system calls other than `report`, pointer comparisons, `Offset` and `Distance`, `Abs` in strict and saturating mode, `Div` in saturating mode, `BitNand`, `BitDeposit`, `BitExtract`, `CarrylessMul`, the intrinsics `FunnelShl`, `FunnelShr` and `Select`, `Wide` but in the forms above, `Transmute` from a value to an aggregate, a pointer to an import, and `Div` in wrapping mode on `i32` and `i64`. A form is lowered only once a test program produces it. Faults that MIR leaves undefined, such as a division by zero or an index out of range, get no check.

## Instances

Generic code is compiled once for each list of generic arguments it is used with, as in the bootstrap backend. An instance is a function and its arguments, closed types, numbers or witnesses (the fact that a type implements a trait), as handles of the layout crate. The walk starts at `main`, number 0, and numbers each new instance in the order of its first call, reading bodies in statement order. One function, `program::resolve`, turns a call into an instance, or into an import in a canister, under the caller's arguments; the walk, the lowering and the dump all use it. A method call through a known witness becomes a direct call to the impl's function. An instance is lowered like a plain function, with every type question answered under its arguments, so `swap with [U8]` and `swap with [U64]` are two Wasm functions with different frames. Instances are not merged. A program with more than 50,000 instances is refused, so a program whose instances never end fails with `error: more than 50000 instances`.

An instance is named `f with [A, B]` in errors and in `dump`, with a generic type shown as `Option<U32>` and a witness by its impl's name.

## Memory and calls

The module has one memory with 64-bit addresses and no maximum, and one global, the stack pointer.

| Addresses | Hold |
|---|---|
| 0 to 65535 | nothing, so a null or small pointer names no object |
| 65536 to 1114111 | the stack, 1 MiB, which grows down from 1114112 |
| from 1114112 | the reached statics, in the order the program first names them, as one data segment, and then the reached thread locals, as zeros |
| beyond the first size of the memory | the heap: pages of the page runtime, the only code that runs `memory.grow` |

A function pointer is an index into the module's one table of functions, as an `i64`. The walk reaches a function through a pointer as it does through a call, and gives it the next place in the table in the order it first sees the pointer; entries start at 1, so that no function pointer is 0, which `Option<fn()>` reads as `None`. Entry 0 is null. A module whose code makes no function pointer has no table. The dump lists the table after the thread locals: `table entry 1 = fn 43 os::thread_local::destroy with [...]`. Nothing calls through the table yet: indirect calls are refused.

Each function with aggregates or `WithStorage` takes one frame of fixed size on entry, at least 16 bytes, so that zero-sized storage too has a real address. It checks the stack first and traps with `unreachable` if the frame would go below 65536. A struct, tuple, enum or array always lives in a frame slot or behind a pointer. An aggregate argument is passed as the address of the caller's value, and the callee copies it into its own slot. An aggregate result is written through an address that the caller passes as a hidden first parameter.

## The heap

A crate that allocates names its allocator, and depends on `alloc` and on the allocator's crate:

```rust
use heap::Heap;

#[global_allocator]
static HEAP: Heap = Heap;
```

with `deps = ["//library/alloc", "//library/heap"]`. `Box`, `Vec` and the rest of `alloc` then work in programs and canisters. Without the line, `global::allocate` has no definition and the tool refuses the crate. Two allocators of the library work:

- **`heap`**, the one to use. It gives freed blocks back and uses them again, so a canister that makes and drops vectors stays at the same memory size from one message to the next ([`canisters/journal_heap.rt`](canisters/journal_heap.rt); `measure.sh` checks it). The pages it unmaps go back to the page runtime (below), which gives them out again. `journal_heap` is at 6.3 MB after its first `fill` of 100,000 bytes, 27.3 MB before the page runtime, and stays there. On PocketIC 15.0.0, release build, filling an empty log with 100,000 bytes takes 4,889,619 instructions with `heap` the first time, against 4,843,250 with `bump`, 1 % more, and 4,701,751 after a `clear`, when the vector keeps its block. On PocketIC 16.1.0, which charges for each page a message touches first as the Internet Computer does, the first fill took 7.9 million against 6.1 million with `bump`, since `heap` touches more new pages (`NOTES-step-6.md` parts 12 to 14). It registers a function for the thread's end, which a canister never reaches: that function is the module's one table entry.
- **`bump`**, `use bump::PerThread;` and `static HEAP: PerThread = PerThread;` with `//library/bump`. It is smaller and its first allocation is cheaper, but it never gives anything back (below).

### The page runtime

Wasm can only grow its memory, so `MapPages` and `UnmapPages` are calls of a small runtime inside the module, the crate [`runtime/pages.rt`](runtime/pages.rt), `wasm_runtime` (step 7, [`BRIEF-step-7.md`](BRIEF-step-7.md)). The rules of `defs.bzl` and the check scripts pass its MIR files after the crate's own; a module that never maps pages reaches none of it and is the bytes it was. `map_pages(size)` rounds `size` up to 4,096 and takes the first free range that fits; a size that is a multiple of 2 MiB gets a start aligned to 2 MiB, which `heap` asks for when it maps a segment. When no range fits it grows the memory by whole 64 KiB units, from the end of the last free range if that range reaches the top. It gives null when the memory can't grow or `size` is above 2^47. `unmap_pages(start, size)` puts the range back into the pool, merged with free ranges next to it; it ignores a size of 0, a start that isn't a multiple of 4,096, and a range that is already free in part. The pool holds 64 free ranges in address order; when it is full, the smallest range is dropped and its pages are lost. A range given back is cleared when it is taken again, about 1.0 instruction per byte on PocketIC 15.0.0 (1,049,033 for 1 MiB, release build); fresh pages are zeros already. `RemapPages` gives null, which the library takes as "map and copy".

The tool sends `MapPages` to `map_pages` and `UnmapPages` to `unmap_pages` everywhere but in the runtime's own instances, which keep `memory.grow`: those that the runtime's two functions reach through calls and function pointers. `dump` lists them as `page runtime: fn 20 wasm_runtime::map_pages`. On the default path they are roots for the compiler's optimizer and are never inlined, since a copy outside the runtime would call the runtime again. A crate that maps pages without the runtime's MIR files is refused with `error: f: maps pages without the page runtime among the MIR files`. What remains: the memory never shrinks, a range that doesn't fit into a full pool is lost, and a reused range is cleared at the cost above.

`bump` cuts blocks from chunks of 64 KiB and gives a block above 16 KiB pages of its own. **What `bump` doesn't do**: it gives nothing back. A freed block is lost, it never calls `UnmapPages`, and the memory never shrinks, so a canister that makes and drops vectors grows with each (`NOTES-step-6.md` part 7). A vector that is cleared keeps its block and is used again. A request that the memory can't meet is an error for `try_reserve` and a trap (`unreachable`) for `reserve`, `push` and `with_capacity`.

The module still has one global and no memory maximum. `bump` grows the memory only when its chunk is used up. Its chunk pointer is a thread local, which an update that commits keeps, so a message's first allocation may come from a chunk that an earlier message started, with no `memory.grow`. What `NOTES-step-6.md` part 13 measured is `buffer`'s `boxes` 1, one box in a query, whose changes are dropped, so that it starts from the memory as install left it, on the release build. On PocketIC 16.1.0 it costs 322,869 instructions: 4 × 80,000 is the charge for the four 64 KiB pages that the message touches first, as the Internet Computer charges it, and 2,869 is the rest, the code and the growth. `memory.grow` itself costs 300 on the Internet Computer, by the planning session's reading of its source, not measured here. On PocketIC 15.0.0, which the checks use and which charges 16 for a page touched first, the same message costs 2,933.

## Canisters

A canister is a library crate. Its methods are its `extern "C"` exports whose symbol starts with `canister_`:

```rust
#[unsafe(export_name = "canister_query_greet")]
pub extern "C" fn greet() {
    ic0::reply(b"hello");
}
```

`canister_init` is exported as it is, `canister_update_NAME` as `canister_update NAME`, and `canister_query_NAME` as `canister_query NAME`; another `canister_` symbol is an error. A method takes no parameters and returns nothing. The walk starts from the methods, sorted by export name, which get the numbers 0, 1, … The module exports them and `memory`, and nothing else. An `extern "C"` export with another symbol is an ordinary function.

A canister calls the system API through `extern "C"` imports whose link name is the row's symbol in this table. A call becomes a Wasm `call` of the import `ic0.NAME`, where `NAME` is the symbol without `ic0_`; the import's body is never read. The import's Wasm signature has to be the row's.

| Symbol | Parameters | Result |
|---|---|---|
| `ic0_trap` | `i64 i64` | none |
| `ic0_msg_arg_data_size` | none | `i64` |
| `ic0_msg_arg_data_copy` | `i64 i64 i64` | none |
| `ic0_msg_reply_data_append` | `i64 i64` | none |
| `ic0_msg_reply` | none | none |
| `ic0_msg_reject` | `i64 i64` | none |
| `ic0_debug_print` | `i64 i64` | none |
| `ic0_performance_counter` | `i32` | `i64` |
| `ic0_msg_caller_size` | none | `i64` |
| `ic0_msg_caller_copy` | `i64 i64 i64` | none |
| `ic0_time` | none | `i64` |
| `ic0_stable64_size` | none | `i64` |
| `ic0_stable64_grow` | `i64` | `i64` |
| `ic0_stable64_write` | `i64 i64 i64` | none |
| `ic0_stable64_read` | `i64 i64 i64` | none |

In the tool's module `ic0.trap` is always import 0. The other imports follow in the order of the table, each only if something calls it; K is their number, and instance `j` is Wasm function `K + j`. The library [`canisters/ic0.rt`](canisters/ic0.rt) declares the imports and has safe helpers: `argument_size`, `argument`, `argument_part`, `reply`, `reject`, `print`, `trap`, `performance_counter`, `caller`, which copies the sender's principal, `time`, and for [stable memory](#stable-memory) `stable_size`, `stable_grow`, `stable_write` and `stable_read`.

**State.** A canister with a heap keeps a value from one message to the next in an `ic0::State<T>`, a `RefCell` that a static can hold: `static LOG: State<Vec<u8>> = State::new(Vec::new());`, read and changed by `LOG.with(|log| ...)`. A trap undoes what its message did to it, and a query's changes are dropped. Two canisters of one module have two heaps. See [`canisters/journal.rt`](canisters/journal.rt) and [`canisters/buffer.rt`](canisters/buffer.rt), whose heap lives for one message, both with `bump`, and their twins with `heap`, [`canisters/journal_heap.rt`](canisters/journal_heap.rt) and [`canisters/buffer_heap.rt`](canisters/buffer_heap.rt).

To make a module to install, run the tool and then Binaryen's `wasm-opt`, with the two features the modules use:

```sh
mir_to_wasm canister hello.wasm MIR...
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory hello.wasm -o hello-opt.wasm
```

This is the release build. `--optimize-instructions` runs that pass once more after `-O3`, at the same level: `-O3`'s last pass can leave a negated comparison, such as `i64.eq` and `i32.eqz` for `i64.ne`, that only it folds (`NOTES-step-5.md` part 14). It has to be on the same command line as `-O3`. `wasm-opt` may remove an import that nothing calls, `ic0.trap` too. An instruction count is taken on the module after `wasm-opt`.

**A panic** calls the system call `report` with its text, then aborts. In a canister `report` calls `ic0.trap` with the text, so the caller's reject message has `panicked: ` and the text, and the message's changes are undone. In a program's module `report` drops the text and gives 0, and the abort after it traps with `unreachable`.

### Kept modules

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade. The Internet Computer hands the memory of the installed module to the new one when the upgrade asks for it (`wasm_memory_persistence = opt variant { keep }` among the flags of `install_code`) and the new module has the empty custom section `icp:private enhanced-orthogonal-persistence`. Nothing is written out before the upgrade and read back after it: the statics and the heap are where they were. A canister's source is the same for both kinds of module, and only a kept module has the section. [`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md), [`NOTES-upgrades-step-3.md`](NOTES-upgrades-step-3.md), [`NOTES-upgrades-step-4.md`](NOTES-upgrades-step-4.md) and [`NOTES-upgrades-step-5.md`](NOTES-upgrades-step-5.md) have the design and its limits.

| Addresses | What is there | In an upgrade that keeps the memory |
|---|---|---|
| 1,048,576 to 1,114,111 | The stack | Starts empty: the stack pointer is a global, and globals are new |
| 1,114,112 to 2,097,151, the module area | The tool's own data: a slot for each kept static's address, what the start function needs to find each, and the texts of its traps; then the statics that aren't kept, such as string literals, tables and the canister's statics without the mark, in the order in which the code reaches them; then the thread locals that aren't kept | Written again by each module: a new module's constants are its own, and a static that isn't kept has its first value again |
| 2,097,152 to 4,194,303, the kept area | A record: a head of 32 bytes, and for each kept static an entry of 72 bytes, its name and its bytes | Kept |
| From 4,194,304 | The heap's pages | Kept, with the memory's size |

The canister says what is kept: a static or a thread local of the canister whose type is `persist::Kept<T>`, of the crate [`canisters/persist.rt`](canisters/persist.rt), or one that the module's command names after `--keep`. Every other static of the canister has its first value after an upgrade, as after an install, and every other thread local is zeros. Of the library's crates and the page runtime the module keeps, without a mark, each static that the compiler calls writable and each thread local but one: they are the heap's state, which the kept heap can't be read without. The one is `os::thread_local::REGISTERED`, the library's list of the thread locals that were used, which no module keeps and no word can name: a thread local joins it at its first use, with a node that is in the thread local's own bytes, and a thread local that is not kept is zeros again after an upgrade and joins again.

```rust
use persist::Kept;

static COUNT: Kept<AtomicU64> = Kept::new(AtomicU64::new(0)); // kept
static CALLS: AtomicU64 = AtomicU64::new(500); // 500 after every upgrade
```

A thread local of `access::thread_local!` is kept by the word alone. The macro declares the thread local `NAME::SLOT` of the library's type `ThreadLocal<T>`, so the mark can't be its whole type, and a crate that is proved can't name `persist`, which is not. Such a state needs no change of its source:

```rust
thread_local! {
    static STATE: Option<Box<Till>> = None; // kept by `--keep till::STATE::SLOT`
    static CALLS: u64 = 0; // 0 after every upgrade
}
```

The word says for the type what `Persist` says with the mark, and the tool checks the type in both cases. A name after `--keep` that the module has no static or thread local of is an error, and a later version whose command leaves the word out is refused at the upgrade, as one that takes the mark off is: the memory has a kept static that the module neither has nor drops.

`Kept<T>` gives its value by `Deref`, and asks for `T: Persist`. `Persist` is a marker trait for the types whose values point to nothing but what they own on the heap: an upgrade keeps the heap and the kept statics, and the constants, the other statics and the functions are the new module's. `persist` implements it for the types of `core` that are so, for `ic0::State`, `Box` and `Vec`, and not for a reference, a raw pointer or a function pointer; a canister says it of a type of its own with `unsafe impl Persist`. The compiler can't check that word, so the tool checks the type: it refuses a kept static or thread local of the canister whose type holds a pointer that is not an owner's, in the static itself or in what its owners point to, and names where the pointer is. The owners that the tool knows are four types of the library: `Box`, `Vec`, the boxed slice `BoxSlice`, and `BTreeMap` of `std`. A reference, a borrowed slice or text, a raw pointer and a function pointer are pointers that it refuses. So is a pointer of its own in any other type, as in an `Rc`. A type of the library that has its memory in one of the four is let through: a `String` is a `Vec<u8>` inside, a `BTreeSet` a map, and a `VecDeque` has the block of a boxed slice. `persist` implements `Persist` for `Box` and `Vec` alone, as before: a canister says `unsafe impl Persist` of its own type that has a map or a boxed slice in a static with the mark. In a kept thread local of `access::thread_local!` the tool checks the value's type, and not the pointers of the library's `ThreadLocal` around it, which nothing follows after an upgrade. The mark is known by its name and has to be the static's whole type: the tool refuses a static or a thread local with `persist::Kept` inside another type. It looks for the mark in the fields of the type and in the elements of its arrays, and not behind a pointer: a `Vec<Kept<u8>>` is not refused, and its inner mark keeps nothing. Without `--kept` a `Kept<T>` is a `T` and nothing more.

A kept static has no fixed address: the record has its name and its address, and the code reads the address from the static's slot. A kept module's memory starts with 64 pages in every version, and its data is one passive segment, so the system writes nothing into a kept memory. The module's start function does. It copies the module area, checks the record's head, or writes one into a new memory, which is 64 pages of zeros, and then calls the kept runtime ([`runtime/kept.rt`](runtime/kept.rt)), which is part of every kept module, for each kept static:

| A kept static of the new module | What happens |
|---|---|
| The memory has one of its name, size, alignment and type | It keeps its address and its bytes. What it starts with in the new module doesn't count |
| The same, and its type holds no cell (`UnsafeCell`, and so `Cell`, `RefCell`, the atomics, `ic0::State`; an array of no elements holds none): a struct of numbers, say | The same, if it starts with the same bytes as in the module that made it. If not, the upgrade is refused: the tool can't tell whether the program writes such a static, and if it doesn't, the memory's value is not the new module's |
| The memory has one of its name with another size or alignment | The upgrade is refused |
| The memory has one of its name, size and alignment with another type | The upgrade is refused |
| The memory has none of its name | It gets the first room of the kept area that holds it, and its first bytes. The upgrade is refused if no room holds it; no static is moved to make room |

A static's type is known by its fingerprint, which the record has for each kept static: a hash of the lines that `dump-canister --kept` prints after the static, one for its type and for each type which that names, in a field, as an array's element, or as a generic argument. A line has the type's name, its size, its alignment, its tag, and each variant's fields with their types and offsets. What a `Box` or a `Vec` points to has no field in it, and is described through the generic argument, so the type of what a kept static owns on the heap is part of the static's fingerprint. A module is refused, then, if a kept static's type, or a type that it reaches, has another field, another variant, another name or path, or the same fields at other offsets than in the module that made the memory. The library's kept statics have fingerprints like the canister's, so a library whose heap keeps its state in other types is refused too. The fingerprint does not see two fields of one type that change places, since the MIR has no names of fields, or a value that the new code reads in another sense. A kept type that names more than 1,024 types is refused: one that holds itself with a larger generic argument behind a `Box` or a `Vec`, as a `Nest<T>` with a field of the type `Option<Box<Nest<Vec<T>>>>` does, names no end of them, and the compiler takes it.

Nothing converts a kept value, and no word takes a memory whose fingerprint differs. A canister gives a kept value another type in two versions: one that has the static with the type that it had and a new static of the new type, and moves the value in its `canister_post_upgrade`; and a later one without the old static, in a module that drops it. The hook runs at every upgrade that keeps the memory, also at one that finds no old value, since the version was installed new or the old static was dropped before. So the new static says whether it has the value that counts, and each write to it says so too. Versions nine and ten of [`shapes`](canisters/shapes/nine/shapes.rt) do so. A fingerprint has the types of the library that the static's type names, `ic0::State` and `Box` among them, so a library that lays one of those out in another way refuses every memory from before it, and such a memory can't be converted this way.

And for each static of the memory that the new module doesn't keep, which is also a static whose mark the new module took off:

| A static of the memory | What happens |
|---|---|
| Its name follows `--drop` in the module's command | Its entry leaves the record, and its room is free |
| It is a static of the library or of the page runtime | It stays as it is. A version that reaches no function of the heap leaves the heap's statics for a later one that does |
| Any other | The upgrade is refused with its name: state would be lost without a word |

A refusal is a trap of the start function, with a text that starts with `kept: ` and names the static. It leaves the canister with the module and the memory that it had. The record's format has the number 3, since an entry has the fingerprint; a memory of a module of steps 3 and 4, whose number is 2, or of step 2, whose number is 1, is refused, whatever its statics are.

The module's export `canister_post_upgrade` is a guard that the tool adds. It traps when the start function found a new memory, since an upgrade that did not keep the memory would lose the state without a word; otherwise it calls the canister's own `canister_post_upgrade`, if it has one. With `--restores` in the module's command it does not trap, and calls that function in a new memory too: the canister then restores its state from [stable memory](#stable-memory), or traps itself. The first install and a reinstall run `canister_init`, as for any module. An upgrade to a kept module without a word, from a module that has the section, is refused by the system, and a module without the section takes the place of a kept one only with `replace`, which drops the state.

The guard can't tell whose memory it is. A kept module takes the memory of any kept module that has no kept static that it lacks, another canister's too, and each static that the memory has not starts with its first value. A canister that can't go on without its state says so in its own `canister_post_upgrade`: a trap there makes the system refuse the upgrade, and the canister before stays as it was. [`till`](canisters/till/one/till.rt) has such a hook, which also refuses every upgrade of a till whose module was built without the word for its state.

A static's name is what the record goes by: `CRATE::NAME`, with the modules between them, as `dump-canister --kept` prints it. The versions of a canister have to be one crate, and a static that gets another name is another static. A static of the library can't be dropped, and can't be named after `--keep`. The tool refuses a kept static whose first value holds the address of another static, and a static that isn't kept whose first value holds the address of a kept one.

What a kept module does not check, and its author has to: an address that a kept value holds as a number, or a `Box` or a `Vec` that unsafe code made of something that is not on the heap, points to what the old module had there; a kept `BTreeMap` is read in the order of its keys that the new module's `Ord` gives, and the fingerprint has the key's type and not its order; two fields of one type that changed places, and a value whose meaning changed, are read as the new module reads them; a library whose allocator lays out the heap in another way with statics of the same types takes a new number of the format, which is the tool's to give; and a dropped static that owned memory of the heap leaves that memory allocated, as does a static that isn't kept, unless the old module's `canister_pre_upgrade` frees it. The kept area has 2,097,120 bytes after the head for the kept statics, their entries and their names. The module area has 983,040 bytes for the statics and the thread locals that aren't kept and the tool's own data, which is 192 bytes, 64 more and its name for each kept static, and 16 more and its name for each name to drop. A static that ends beyond its room is an error, and so are names that make the tool's own data longer than the module area.

A kept module is larger and can be slower than the same canister without `--kept`. After `wasm-opt`, `hello` is 1,619 bytes larger and `journal_heap`, which keeps the heap's fifteen statics and thread locals and none of its own, 4,977. The code loads a kept static's address from its slot where another module has a constant, so `wasm-opt` can't make the address of a static's field a constant: with the mark on its log, `journal_heap`'s `fill` of 100,000 bytes takes 14 percent more instructions on the release build, and 138 instructions more in all without `wasm-opt`. Without the mark the log's address is a constant, and `fill` takes what it takes in the module without `--kept`, but for 336 instructions in the first call on the release build. The counts are of PocketIC 15.0.0.

### Stable memory

Stable memory is a canister's second memory. The system hands it to the next module at every upgrade, whatever the two modules are. So it is the way of a state to a module that can't take the memory: a module without `--kept`, whose memory is new after every upgrade, and a kept module that lays the state out in another way than the memory has it. [`NOTES-upgrades-step-7.md`](NOTES-upgrades-step-7.md) has the design and its limits.

The last four rows of the table of the system API are its calls, and [`canisters/ic0.rt`](canisters/ic0.rt) has a helper on each:

| Helper | What it does |
|---|---|
| `stable_size()` | The size of the stable memory, in pages of 65,536 bytes. A canister starts with none |
| `stable_grow(pages)` | Asks for that many more pages, which are zeros. `false` if the system gives no more, and the stable memory is then as it was. It never gets smaller |
| `stable_write(offset, bytes)` | Writes the bytes from that offset on. The system traps if they would end after the stable memory's end |
| `stable_read(offset, buffer)` | Fills the buffer with the bytes from that offset on. The system traps if the stable memory has fewer |

**A save.** The module that goes writes the state in its `canister_pre_upgrade`, and the module that comes reads it in its `canister_post_upgrade`. A trap in either makes the system refuse the upgrade, and the canister stays as it was. The crate [`canisters/stable.rt`](canisters/stable.rt) has a `Writer` and a `Reader` for it. Each has a buffer of 4,096 bytes in its own bytes, calls the system once for that many, and needs no allocator.

```rust
#[unsafe(export_name = "canister_pre_upgrade")]
pub extern "C" fn pre_upgrade() {
    STATE.with(|state| {
        let mut writer = stable::Writer::new(1); // the canister's own number for this format
        writer.number(state.amounts.len() as u64);
        for (key, amount) in state.amounts.iter() {
            writer.number(*key);
            writer.number(*amount);
        }
        let _ = writer.finish();
    });
}

#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    let mut reader = match stable::Reader::open() {
        Some(reader) => reader,
        None => ic0::trap(b"stable memory has no save"),
    };
    if reader.format() != 1 {
        ic0::trap(b"the save has a format that this module does not read");
    }
    let keys = reader.number();
    if keys > reader.left() / 16 {
        ic0::trap(b"the save has fewer amounts than it says");
    }
    let mut amounts = BTreeMap::new();
    let mut i = 0;
    while i < keys {
        let key = reader.number();
        let _ = amounts.insert(key, reader.number());
        i += 1;
    }
    reader.finish();
    STATE.with(|state| state.amounts = amounts);
}
```

A save is a head of 24 bytes at the start of stable memory and the canister's bytes after it. A number is 8 bytes, low byte first.

| At | What |
|---|---|
| 0 | The eight bytes `ratlsave` |
| 8 | The canister's own number for the format of its bytes |
| 16 | The count of the bytes |
| 24 | The bytes |

What the bytes are is the canister's. Neither the tool nor the crate knows the canister's types: the canister writes each field and reads it back in the same order. A version that writes other bytes gives them another number, and reads the numbers before it for as long as a canister may come from a module that wrote them. The tool checks none of this.

| Call | What it does |
|---|---|
| `Writer::new(format)` | Starts a save. A save that stable memory has is none from here on |
| `writer.bytes(..)`, `writer.number(..)` | Adds bytes, or a number. Stable memory grows as it is needed, and the writer traps if the system gives no more |
| `writer.finish()` | Writes what is buffered and then the head, and gives the count of the bytes. Without it there is no save |
| `Reader::open()` | The save, or `None` if stable memory does not start with one. Traps if the head's count is more than the stable memory has |
| `reader.format()`, `reader.left()` | The format's number, and how many bytes were not read yet |
| `reader.bytes(..)`, `reader.number()` | The next bytes, or the next number. Traps if the save has fewer |
| `reader.finish()` | Traps if bytes are left. Then writes zeros over the save's first eight bytes: a save is read once |
| `stable::saved()`, `stable::discard()` | Whether stable memory starts with a save that was not read, and making such a save none |

**From a kept module, and to one.** A kept module needs no save, and an upgrade of it costs the same for a large state as for a small one. But nothing converts a kept memory. A kept module refuses a memory whose record has another format number than its own, which the tool gives when the areas, the record or the heap's layout change. And it refuses a memory with a kept static of another type: a canister gets around that for a type of its own with the two versions that move a value from an old static to a new one, and can't for a type of the library that the state's type names. The state then goes through stable memory, in two upgrades:

1. With `keep`, to a module that fits the memory as it is and has a `canister_pre_upgrade` that saves.
2. With `replace`, to the module with the new layout. The system runs the first module's `canister_pre_upgrade`, gives the second module a new memory, and that module's `canister_post_upgrade` loads the save.

The second module can be a kept module only if its command has `--restores`. A kept module's guard refuses a new memory, since an upgrade that did not keep the memory would lose the state without a word. With `--restores` it calls the canister's `canister_post_upgrade` there too, and that function is then the one that refuses: it runs after every upgrade to the module, in a memory that was kept and in a new one, and tells them apart by the state.

```rust
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    if STATE.with(|state| state.is_none()) {
        load(); // traps if stable memory has no save
    } else {
        stable::discard();
    }
}
```

The same word lets a module without `--kept` be followed by a kept one, by an upgrade without a word or with `replace`. A kept module that has its state makes a save that it finds none, as above, whether the save is its own or another version's: the save that a `canister_pre_upgrade` wrote before an upgrade that kept the memory is an old state from the next message on, and a later upgrade to a new memory would load it, if it skips `canister_pre_upgrade` or the module that goes has none.

[`vault`](canisters/vault/one/vault.rt) has a state of a map of amounts, in six versions, one crate in a folder each:

| Version | Its module | Before an upgrade | After one |
|---|---|---|---|
| one | Without `--kept` | Saves, format 1 | Loads format 1 |
| two | Without `--kept`, with a stamp beside each amount | Saves, format 2 | Loads format 1 or 2 |
| three | Kept | Nothing | Asks for the state, and makes a save none |
| four | Kept | Saves, format 1 | Asks for the state, and makes the save none |
| five | Kept, with `--restores`, the state as in two | Nothing | Loads format 1 or 2 if the memory has no state |
| six | Kept | Traps | Asks for the state, and makes a save none |

Three to four with `keep` and four to five with `replace` are the two upgrades. Five is refused in the memory of three or four, whose state has another type, and in a new memory after three, which wrote no save. No way leads back from five to four.

What the author has to see to, and nothing checks:

- **`canister_pre_upgrade` runs in the module that goes.** A fault in it can't be mended by the module that comes. If it traps, the system refuses every upgrade that runs it. An upgrade can skip it (`skip_pre_upgrade` among the flags of `install_code`): a kept module loses nothing by that, as version six shows, and a module without `--kept` is then left with no save to load.
- **A save is the state when it was written.** Only `canister_pre_upgrade` writes it at the right time. `Reader::finish` and `discard` are there so that an old one is not taken for the state.
- **One writer or one reader at a time.** The crate has one save, at the start of stable memory, and a `Writer` or a `Reader` knows of no other one: two that are open at once write over each other's bytes, or make each other's save none.
- **An upgrade has the system's limit of instructions,** and a save and a load take some for each entry of the state. For `vault` with amounts of 16 bytes each, as whole messages that save or load and do nothing else of size:

  | Amounts | Save, release build | Load, release build | Save, no `wasm-opt` | Load, no `wasm-opt` |
  |---|---|---|---|---|
  | 0 | 37,000 | 41,555 | 39,559 | 45,614 |
  | 1,000 | 654,381 | 1,523,228 | 1,143,051 | 3,003,023 |
  | 10,000 | 6,254,516 | 15,606,361 | 11,142,673 | 30,467,148 |
  | 100,000 | 62,215,440 | 158,518,703 | 111,076,856 | 308,353,272 |
  | 1,000,000 | 624,809,214 | 1,689,731,865 | 1,115,536,471 | 3,245,489,052 |

  That is 625 instructions for an amount to save and about 1,600 to load, on the release build and PocketIC 15.0.0. The first row is the least that a save and a load cost in version one of `vault`. After the upgrade with a million amounts PocketIC refused the next upgrade of that canister at once, as rate limited for the instructions of the one before, and took it a few messages later.
- **The pages of a save stay the canister's** after the save was read: stable memory does not get smaller.

## Candid

[`canisters/candid`](canisters/candid/src/lib.rt) decodes a message's argument and encodes a reply in Candid. It needs a heap, and it is proved: no input makes it trap or loop, it writes a value only if that has a Candid form, and a message it wrote, if it is at most 16 MiB long and within the decoder's budget (below; a list of 2,000 `null`s isn't), is read back as the same values ([`canisters/candid/NOTES.md`](canisters/candid/NOTES.md)). It knows `null`, `bool`, `nat`, `int`, `nat8` to `nat64`, `int8` to `int64`, `text`, `principal`, `reserved`, `empty`, `opt`, `vec` (and so `blob`), `record` and `variant`. A `nat` or an `int` has to fit in 64 bits. Values of `float32`, `float64`, `func`, `service` and of types of later versions of Candid are checked and skipped where the method expects none: as an extra argument, a record's extra field, or in an `opt` that becomes `null`. A method can't expect them, but a service is read as its principal where a `principal` is expected.

Types and values are tables, not trees, since a recursive enum can't derive `Drop`. A method builds its types in a `Types` (`types.opt(Type::Text)`, `types.record(&[field(b"name", Type::Text), ...])`), decodes with `Decoder::new(bytes)?.arguments(&types, &[...], &mut values)?`, which gives a node of a `Values` for each argument, reads them with `as_nat`, `as_bytes`, `field`, `item`, `as_opt` and `as_variant`, builds its reply in the same `Values`, and encodes it with `candid::encode`. A `vec nat8` in a reply is built with `blob`: `encode` refuses a list there. It also refuses, with `BadType`, a type with a record or a variant that has one id twice: two `position(0, ...)`, or two names of one hash. Decoding follows Candid's rules for subtypes: a record's extra fields are skipped and its missing `opt`, `null` and `reserved` fields filled in, a `nat` is taken where an `int` is expected, a value that isn't `null`, `reserved` or an `opt` is read at an `opt T` as a `T`, and becomes `null` only if it doesn't fit (Candid's rule puts the condition on the message's type, so `true` at `opt opt bool` is `opt opt true`), and extra arguments are skipped. A `blob` takes a `vec nat8`, and also an empty `vec` of any type, as Candid's subtyping has it: an empty `vec T` is a value of every `vec`, so of a blob too (with `vec empty`, how `vec {}` is typed when nothing says otherwise). A `vec T` with items is a blob only if `T` is `nat8`. An empty list is read at any `vec` type without its element types compared, so an empty `vec int` passes as an empty `vec text`: Candid's subtyping asks `int <: text` there and would refuse it, so this is more lenient than the specification, and not intended. A canister can build an option that never ends, `type T = opt T`, with `Type::At`; a value that isn't optional read at it fails with `candid: types nest too deep`, at the depth limit, and doesn't become `null`, as Candid's tests ask.

The input is untrusted. The decoder reads every byte through `get`, checks each size against what is left before it uses it, and refuses types nested more than 64 deep and messages with more than four values per byte plus 1,024, which is what stops a `vec null` that claims a billion items. A bad message gives an `Error`, which a canister turns into a reject whose text says what was wrong; it never traps.

[`canisters/candid_demo.rt`](canisters/candid_demo.rt) serves Candid calls with it: `greet : (text) -> (text)`, `add : (nat, nat) -> (nat)`, `sum : (vec int) -> (int)`, `reverse : (blob) -> (blob)`, `profile`, which takes a record and replies with a variant, `mirror`, which decodes a record of every type above and encodes it again, `endless : (Endless) -> (bool)` with `type Endless = opt Endless`, `who : (opt principal) -> (opt principal)`, which gives its argument back, and `bump : (nat64) -> (nat64)` and `count : () -> (nat64)` on a counter. Its cases in [`canisters/cases.txt`](canisters/cases.txt) are written in Candid's text form and checked with the Rust `candid` crate, both ways: the runner encodes each argument and compares each reply once decoded. Hexadecimal cases send malformed messages: trailing bytes, a text that isn't UTF-8 or is cut short, an index outside the type table, malformed `func` and `service` types, a recursive type nested 70 deep and a `vec null` of a million items. Each is rejected with its error.

## An ICRC-1 ledger

[`canisters/icrc1_ledger.rt`](canisters/icrc1_ledger.rt) is a ledger of the ICRC-1 standard, with the Candid interface its comment gives: `icrc1_name`, `icrc1_symbol`, `icrc1_decimals`, `icrc1_fee`, `icrc1_metadata`, `icrc1_total_supply`, `icrc1_minting_account`, `icrc1_balance_of`, `icrc1_supported_standards` and `icrc1_transfer`. Its install argument names the token, the fee, the minting account and the initial balances. A transfer from the minting account mints and one to it burns, both without a fee, and a burn has to be at least the fee; any other transfer pays the fee, which is burned. A transfer with `created_at_time` is `TooOld` more than a day and a minute back, `CreatedInFuture` more than a minute ahead, and a `Duplicate` of an earlier one with the same fields within that window. Amounts are `u64`s, so a larger `nat` is rejected.

The balances, the supply and the rules of a transfer are the proved crate [`canisters/ledger_core`](canisters/ledger_core/NOTES.md): it keeps the balances in `std`'s `BTreeMap`, makes the accounts' keys, decides a whole transfer (the memo, the time, the rules, a duplicate, then the balances) and is the only code that changes a balance. Its contracts say how the supply and the balance of every key change, and that the supply is the sum of the balances. The transfers with a `created_at_time` are kept, for finding a duplicate, in a map in the order of their times, and dropped from the front once out of the window. The rest is in three more proved crates. [`canisters/ledger_shell`](canisters/ledger_shell/src/lib.rt) has each method as a total function from the state, the caller and the time, and the bytes of the argument, to an answer: it decodes the argument, hands the fields to the core, and encodes the reply. [`canisters/ledger_canister`](canisters/ledger_canister/src/lib.rt) has one total function for each method, around the shell's, and is handed the canister's state, which the entry file keeps between calls in a static. [`canisters/host`](canisters/host/src/lib.rt) declares the three imports they need, whose contracts are their only axioms; the request that reaches the core is proved to have the caller and the time that the host gave. The shell's contracts say that an install's token is the token of its argument with the initial balances minted in their order, that a rejected transfer changes nothing and a replied one is the core's answer to a request of the caller at the message's time, that the table of types every method uses is the interface's, written out entry by entry in the specs, that the reply of a query for a text or a number is a Candid message of that text or number under that table, that every other reply (the minting account, the metadata, the standards, and a transfer's `Ok` with the index or `Err` with the error of what the core refused) is a Candid message under that table of a value that holds the reply as a tree, that the argument of a transfer, of an install and of `icrc1_balance_of` is read, field by field, off the tree that a receiver of the method's type gets from the argument's bytes by Candid's rules, that a method without arguments replies only to a Candid message, and what each reject means: the decoder's error, a tree that isn't the method's argument, or an account without a key. A receiver that expects the reply's type under that table gets the reply's value back from the reply's bytes, and every reply is written: a transfer never traps, and a query is rejected only for its argument. For the name, the symbol, the decimals and the metadata that rests on an invariant of the state's type: a token's name and symbol are UTF-8 and its decimals fit a `nat8`, which `install` proves of the token that it makes and no code changes. The invariant also says which account mints: the key in the core's rules is the key of the minting account as the token has it, so `icrc1_minting_account` replies with that account. They don't say what a receiver with another table or another expected type gets. The functions of `ledger_canister` have contracts too, of the state that a function is handed and of the state that it leaves: a method is rejected for its argument, or with one text where the state holds no token; only a transfer traps, and only with the text of a caller that is too long; a reply is the shell's for the token that the state holds; and an install that fails, a reject and a trap leave the state as it was. Over a canister's life, each call handed the state that the one before left, every state holds a token with the invariant that is named as the install's argument (`canisters/ledger_canister/proofs/Life.antt`). That the entry file hands each call that state, and that the Internet Computer keeps a canister's memory between messages and undoes a message that traps, is assumed and not proved. The canister file around them reads the argument's bytes and answers the call, and isn't proved. Its module is a kept module (section 11.10 of [BACKEND.md](BACKEND.md)), built with `--kept --keep icrc1_ledger::STATE`: an upgrade with `keep` to a module of the same crate hands it the heap and that static, so the balances, the supply, the count of the transactions and the recent transfers are what they were. It has no `canister_pre_upgrade`. Its `canister_post_upgrade` runs on the incoming module and traps if the state holds no token, which is so for the memory of another kept canister and for a ledger built without the word or without `--kept`; the Internet Computer then refuses the upgrade and keeps the module and the memory from before. The tool's guard refuses an upgrade to the ledger that doesn't keep the memory of a kept module, and the start function of a kept module refuses a memory with a static that the module neither has nor drops, or has with another type. The controllers can still put another canister in the ledger's place: with an upgrade that says `replace` to a module that is no kept module, with an upgrade that says `keep` to a kept module of another canister whose command has `--drop icrc1_ledger::STATE`, or with a reinstall. (Were the static ever without a token, the ledger would refuse every method with "the ledger is not initialized" rather than answer from an empty state; it isn't, as `canister_init` fills it and the hook refuses an upgrade that would leave it empty.) Two lives, one after the other, are one life, so what is proved of a life holds across an upgrade, if the memory is handed on as it was and the module after it is of these crates as they are proved; the kept static's type is compared by names, sizes and fields, which say nothing of the token's invariant. The runner's `upgrade ID MODULE ARGUMENT` upgrades a canister on PocketIC. Its cases send transfers from four principals with the runner's `update@PRINCIPAL`, use `$START` and `$NOW` as a `created_at_time`, and move PocketIC's time a day and two minutes on with `advance 86520`, twice; 20 subaccounts make the table of transfers grow. A second ledger, `L2`, takes the paths that those don't: a transfer to oneself, a transfer and a burn of exactly the balance, amounts of 0, an amount and a fee that don't fit in 64 bits, mints up to and past the largest supply, and a duplicate that is also short of funds. Both are then upgraded with `keep`, `L` to a second version with one more method and back. A ledger with transfers, `LT`, is upgraded to a third version, [`icrc1_ledger_three`](canisters/icrc1_ledger_three.part), which has one more kept static that the ledger never had, a count of the transfers that succeed, and a method that reads it: the state is as it was, the count starts at 0 and each transfer that succeeds moves it, an upgrade of that version onto itself keeps it, and the way back is refused to the ledger and taken by a module of the ledger that drops the count, after which the ledger takes the memory again. A third ledger, `LU`, goes through three upgrades with transfers and a day between them, and the cases after it show what is refused and by what: the ledger's hook, the tool's guard and start function, and the Internet Computer. The last ones show the two upgrades that are not refused and lose the state.

## Tests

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

`bazel test` runs the encoder's tests, the refusal tests of programs (three on each command, and `refuses_dyn` on `compile-plain` only: the default path compiles it), the nine of canisters on each command (`refuses_no_runtime` leaves the page runtime out), fifteen more crates that only `--kept` refuses and nine commands with `--kept` that the tool refuses for their words, for the type of what a word keeps or for the missing kept runtime, and each program of [`tests/programs`](tests/programs) natively, from the baseline generator and under the interpreter. `check.sh` needs `wasm-tools`, `wasmtime` and Binaryen's `wasm-opt` on the `PATH`. It checks each program in four builds: first the release build, `compile` and then `wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory`, as `ok NAME`; then `compile` alone as `ok NAME (no wasm-opt)`, and `compile-plain` before and after `wasm-opt` as `ok NAME (plain)` and `ok NAME (plain, wasm-opt)`. In each it validates the module, runs it with `wasmtime run --invoke main`, compares the result with `expected.txt`, and checks that `overflow` and `heap_abort` trap with `unreachable`. It also checks that `dump-plain` counts the instances of `instances.txt` (they count what the tool instantiates, so they are on the plain path), and that two runs of `compile` and of `compile-plain` on `primes`, `statics` and `closure` give the bytes of the built modules. Last it takes `encoded.wasm`, a module that [`tests/encoded.rt`](tests/encoded.rt) writes with the encoder alone, because no program's MIR gives its parts yet: a start function, a passive data segment, `memory.init` and two custom sections. The module is valid, `main` gives 47, and each part is still there, as written and after `wasm-opt`; and `wasm-tools parse` gives the same bytes for [`tests/encoded.wat`](tests/encoded.wat), the same module as text.

`tests/machine.sh` needs `python3` and `wasmtime` on the `PATH`, and no build. It checks that [`lemmas/Engine.antt`](lemmas/Engine.antt) is what [`tests/machine.py`](tests/machine.py) writes: each instruction of [`specs/Machine.antt`](specs/Machine.antt) with operands and what wasmtime gives for them. The script builds a module that has the instruction as its opcode and loads the operands from memory, and runs it three times: with Cranelift, with Winch (`-C compiler=winch`) and with Pulley (`--target pulley64`). It prints three lines. The build checks the other half, that the machine computes what the file says, so a change to the machine or to the vectors is followed by this script ([`NOTES-proof-step-a9.md`](NOTES-proof-step-a9.md)).

`canisters/check.sh` needs `wasm-tools`, `wasm-opt` and Cargo on the `PATH`, and the PocketIC server (`pocket-ic-x86_64-linux.gz` of the release 15.0.0 of `dfinity/pocketic`, unpacked; the runner's crate takes only a 15 server, and 15.0.0 doesn't charge 80,000 instructions for each Wasm page a message touches first, `NOTES-step-6.md` parts 13 and 14) in `POCKET_IC_BIN`. It builds the canisters of [`canisters`](canisters) and the [runner](canisters/runner), with Cargo's output in `CARGO_TARGET_DIR` (by default `~/.cache/rattle-wasm-runner`). It checks the same four builds, the release build first without a mark, then ` (no wasm-opt)`, ` (plain)` and ` (plain, wasm-opt)`: in each it validates the nineteen canister modules, the fifty-one kept modules and the four hand-written ones and runs the cases of [`cases.txt`](canisters/cases.txt) in PocketIC: install a module, call a method as a query or an update, and compare the reply or the reject code and message. An argument or a reply may be written in Candid's text form, such as `("Ada", 36 : nat8)`: the runner encodes the one with the `candid_parser` crate, and compares the other once decoded, as text with each field's name made its id when the expected value has no type of its own to encode it with, such as a `vec` of variants of different cases. `query@PRINCIPAL` and `update@PRINCIPAL` send a call from that principal, not the anonymous one, and `$START` in Candid text is PocketIC's time when the runner starts, as a `nat64`. `advance SECONDS` moves PocketIC's time on, and `$NOW` is its time just after the last `advance`. The runner has one more kind of case, `memory ID max BYTES`, which passes when PocketIC reports a memory size of at most `BYTES` for the canister, and prints the size; only `measure.sh` uses it. An `upgrade` case may say `keep` or `replace`, what becomes of the canister's Wasm memory, and `status ID module MODULE` passes when the canister runs that module: [`kept.wat`](canisters/kept.wat) and [`kept_b.wat`](canisters/kept_b.wat), written by hand, have the custom section that the Internet Computer asks of a module that keeps its memory across an upgrade, and the cases upgrade between them. The tool's own [kept modules](#kept-modules) are `counter`, `hello` and `journal_heap` built with `--kept`, eleven modules of [`keeper`](canisters/keeper/one/keeper.rt), five of [`rooms`](canisters/rooms/one/rooms.rt), two of [`locals`](canisters/locals/one/locals.rt), ten of [`shapes`](canisters/shapes/one/shapes.rt), two of [`visits`](canisters/visits/one/visits.rt), six of [`till`](canisters/till/one/till.rt) and the last four versions of [`vault`](canisters/vault/one/vault.rt), each one crate in a folder for each version, `counter` once more with `--keep counter::COUNT`, and seven for the [ledger](canisters/icrc1_ledger.rt): `icrc1_ledger` and `icrc1_ledger_two`, the same with one more method, with `--keep icrc1_ledger::STATE`, `icrc1_ledger_wordless` without the word, `icrc1_ledger_drops` and `counter_drops_ledger`, the ledger and `counter` with `--drop icrc1_ledger::STATE`, `icrc1_ledger_three`, the ledger with a count in one more static, which `--keep icrc1_ledger::TRANSFERS` keeps too, and `icrc1_ledger_drops_count`, the ledger with `--drop icrc1_ledger::TRANSFERS`: the cases upgrade between them with `keep`, to versions that add a static, drop one, change one's size, type or first value, take the mark off one, or reach no function of the heap, and they show that a static and a thread local without the mark start anew, that a module with a static of another type is refused, how two versions of `shapes` give a kept value another type, that `visits` has its thread locals of `access::thread_local!` anew and working after an upgrade, and that `till` keeps a state as the ledger has one, with maps and boxed slices on the heap, by the command's word, in a thread local and in a plain static, and refuses a memory without a till in its own hook, and [`kept_peek.wat`](canisters/kept_peek.wat), written by hand, shows the memory that they leave and changes one word of the record at a time. The six versions of `vault` have the cases of [stable memory](#stable-memory): a save before an upgrade and a load after it, between two modules without `--kept` that lay the state out in two ways, a save that is wrong in each of six ways, the two upgrades from a kept module to a kept module with another layout, and what `--restores` changes. The script also plays [`wrong-cases.txt`](canisters/wrong-cases.txt), cases that are wrong, on the build without `wasm-opt`, and compares what the runner prints with [`wrong-expected.txt`](canisters/wrong-expected.txt). It checks that two runs of `canister` give each module's bytes and two of `canister-plain` those of `counter`, how `dump-canister` of `counter` and `buffer` and `dump-canister-plain` of `hello` start, that `dump-canister` of `journal_heap` lists the page runtime's two functions, and that the release build's replies are those of the plain path, but for `cost`'s count and the memory sizes. For each kept module it checks that two runs of `canister --kept` and of `canister-plain --kept`, with the module's names to drop, give the built bytes, that the module has the parts of a kept module in each build (a memory of 64 pages, a start function, one passive data segment with its count, and the empty custom section last), and that the dump lists the kept statics in the order of their names, each at the next slot, and each with its type, whose fingerprint the script computes again from the lines; it compares the lines of the versions of `keeper`, of `rooms` and of `shapes` with each other, checks in the dumps what is kept and what is in the module area, and checks what the tool says of a `--drop` without `--kept` and of one without a name. For stable memory it checks that a module that calls its imports has them last, in the table's order, and that no other module has one; that the dump says of the guard of a module with `--restores` what it calls in a new memory; and that the word may come before the names. The canister [`pool`](canisters/pool.rt) tests the page runtime, called as functions and through the page intrinsics, and [`context`](canisters/context.rt) the caller and the time.

`canisters/vectors.sh` runs the conformance vectors of Candid's own repository through the decoder of `canisters/candid`. They aren't part of this repository: `CANDID_REPOSITORY` names a clone of `dfinity/candid` at commit b1b2447, and without it the script says so and fails. It needs Cargo and Python 3.10 or later on the `PATH` and the PocketIC server in `POCKET_IC_BIN`. The canister [`candid_vectors`](canisters/candid_vectors.rt) reads each message at the types that its vector expects and encodes what it read again, and [`vectors.py`](canisters/vectors.py) compares that with the vector's value. A message read as another value, or read where it has to be refused, fails the check. So do counts other than those of [`vectors-expected.txt`](canisters/vectors-expected.txt): how many agree, how many the decoder refuses that Candid reads, by its error, how many Candid calls costly, where either is allowed, and how many aren't run because they expect a type that the library doesn't have. `vectors.sh --update` writes them.

`canisters/vectors-spec.sh` checks the specification of a message, [`candid/specs/Message.antt`](canisters/candid/specs/Message.antt), against the same vectors. [`vectors_spec.py`](canisters/vectors_spec.py) writes each as an equation, in a package that is there only while the script runs, and the proof checker computes it. It needs Python 3.10 or later and the clone, but no PocketIC server. An equation that doesn't hold fails the check, and so do other counts than the script's own.

`canisters/measure.sh` has the needs of `canisters/check.sh`. It builds the canisters `generic` and `library` four ways (plain, plain after `wasm-opt`, default without `wasm-opt`, release), plays the queries of [`measure-cases.txt`](canisters/measure-cases.txt) and `cost`. The methods of `generic` are `sort`, `sum` and `max`, the generic code of `library` as people write it, and two twins in the style that a proof needs: `sum_loop`, a `for` loop in place of an iterator chain, and `max_plain`, plain arms in place of a match guard. The script checks every result of `generic` against what it computes from the argument, and prints a table of instruction counts. It fails unless the release build's sort of 64 bytes takes at most a fifth of the plain count after `wasm-opt`. Then it builds `buffer` and `journal` the same four ways and prints a second table, what the heap costs: whole messages of `buffer`'s `sorted`, `boxes` and `squares` and of `journal`'s `fill`, through methods whose reply starts with the instruction counter, and `journal`'s memory size after install, after filling and after `churn`, through `memory` cases bounded by ten times what was measured. These rows have no guard. Last it builds `journal_heap` the same four ways, fills 100,000 bytes and clears them three times, runs `churn` 10 three times, and runs `spread` 20 three times, which makes `heap` unmap blocks, and prints a third table, of the counts of `fill` and the memory sizes. It fails unless the memory after the third round of each is the memory after the first: `heap` reuses what was freed; and unless the memory after the first `fill` is at most `MEMORY_HEAP_FILLED`, 8,600,932 bytes. It prints `ok measure`.

## What the prover checks

The encoder (`//tools/wasm/encoder:wasm_encoder`) and the tool's sources as a library (`//tools/wasm:mir_to_wasm_proved`) are proved crates. Building them checks that no function has undefined behaviour and that every call meets its `requires`, those of the compiler's crates included. In the encoder, the two LEB128 writers are also proved to end and to write the bytes that [`encoder/specs`](encoder/specs/Numbers.antt) gives for the number, and the spec's readers read those bytes back ([`NOTES-proof-step-a1.md`](NOTES-proof-step-a1.md)). Every method of `Code` is proved to end and to append the bytes that [`encoder/specs/Instructions.antt`](encoder/specs/Instructions.antt) gives for its instruction ([`NOTES-proof-step-a2.md`](NOTES-proof-step-a2.md)). An instruction is a value of a type in that spec, and the bytes of every `Code` are proved to be those of whole instructions, one after the other: an opcode with what its form puts after it, an index below 2^32 and a number within its type. For that the four methods that take an opcode ask for one of their form, and the tool is proved to pass one at each of its 291 calls ([`NOTES-proof-step-a4.md`](NOTES-proof-step-a4.md)). The spec also reads the bytes back, and its reader is proved to give a list of whole instructions back from its bytes, so two such lists with the same bytes are the same list. With that a clause sees a `Code` as the list of its instructions: `op` appends `[ Plain opcode ]`, and the spec of a module takes the code of each function as that list ([`NOTES-proof-step-a5.md`](NOTES-proof-step-a5.md)). `encode` is proved to end and to give the bytes that [`encoder/specs/Module.antt`](encoder/specs/Module.antt) gives for the `Module` that it is passed, and `None` exactly where that spec has no bytes ([`NOTES-proof-step-a3.md`](NOTES-proof-step-a3.md)). A second spec, [`encoder/specs/Reader.antt`](encoder/specs/Reader.antt), reads a module's bytes by the grammar of the binary format, section by section. It is proved to read the bytes that `encode` gives back as the sections of that `Module`: its types, imports, functions, table, memory, global, exports, start function, elements, code, data and custom sections ([`NOTES-proof-step-a6.md`](NOTES-proof-step-a6.md)). That the specs are WebAssembly's binary format is not proved. In `src/`, the lowering's functions for an operand, a unary operator and a binary operator are proved to append the instructions that [`specs/Lowered.antt`](specs/Lowered.antt) lists for them, and to leave the locals as they were. That is a claim about which instructions are written, not about what they compute, and the lists were written from the code ([`NOTES-proof-step-a7.md`](NOTES-proof-step-a7.md)). For most rows of those lists the instructions are also proved to compute the operator as the compiler's specification of the language has it: [`specs/Machine.antt`](specs/Machine.antt) says what each of the 70 instructions does to a stack and the locals, and [`lemmas/Table.antt`](lemmas/Table.antt) lists the rows that are covered. The saturating arithmetic is among the rows that are open, and the machine is not proved to be WebAssembly's ([`NOTES-proof-step-a8.md`](NOTES-proof-step-a8.md)). The machine is tested against an engine: each of its 70 instructions is run in wasmtime on chosen operands, 10,372 runs in all, and the build checks that the machine computes what wasmtime gave, a value or a trap ([`lemmas/Engine.antt`](lemmas/Engine.antt), [`NOTES-proof-step-a9.md`](NOTES-proof-step-a9.md)). The two claims are also stated as one, for the six functions themselves: from the clause of `operand`, `operand_of`, `unary`, `unary_of`, `binary` or `binary_of`, where the function returns, the code that it appended leaves the value that stands for the language's result, for the covered rows and for operands whose code pushes their values, which constants are proved to do. Those theorems are about a function's clause and not its body, and they are in [`proofs/Steps.antt`](proofs/Steps.antt) ([`NOTES-proof-step-a10.md`](NOTES-proof-step-a10.md)). The shifts and the rotations, whose amount may have another integer type than the value, are proved for every row of their own table on the integer types of at most 64 bits, [`lemmas/Shifted.antt`](lemmas/Shifted.antt), and stated for `binary_of` and `binary` in the same way, from the clause `shifts` ([`NOTES-proof-step-a11.md`](NOTES-proof-step-a11.md)). An assignment to a MIR local whose class has a value is the first statement with a claim. `Lowering::statement` is proved to append what `Lowering::rvalue` appends and then the `local.set`, and from that clause the appended code is proved to keep an invariant, that the WebAssembly locals hold the values of the MIR locals: from locals that hold the values before the statement, it ends with locals that hold the values with the new one, for an operand, a unary and a binary operator and a shift on the covered rows. Such a theorem asks for the values of the operands in the language and for nothing about their code. It takes the class that a type was found to have ([`lemmas/Assigns.antt`](lemmas/Assigns.antt), [`NOTES-proof-step-a12.md`](NOTES-proof-step-a12.md)). In the table of the locals of every `Lowering`, each MIR local whose class has a WebAssembly type has a WebAssembly local, no two MIR locals have the same one, and each is below the frame pointer's. That is the invariant of the type `Lowering`: `lower`, which builds the table, is proved to give it, and each method is proved to keep it. `Lowering::statement` gives it on as a clause, so a theorem on an assignment takes no fact about the table; it takes that the class of the assigned local has a WebAssembly type ([`lemmas/Tables.antt`](lemmas/Tables.antt), [`NOTES-proof-step-a13.md`](NOTES-proof-step-a13.md)). Beyond that and the opcodes, nothing is proved yet about the `Module` that the tool builds for a program, and the tool itself is still an unproved binary over the same sources. `bazel build //tools/wasm/...` and `bazel test //tools/wasm/...` build both, so a change that the prover refuses fails them. While editing `src/`, `bazel run //tools/wasm:mir_to_wasm_proved.dev` names the open goals in under a minute; only a build counts. [`NOTES-proof-step-0.md`](NOTES-proof-step-0.md) has what was checked and what the claim is not.
