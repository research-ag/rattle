# mir_to_wasm

`mir_to_wasm` reads the MIR files of a Rattle program or canister and writes a WebAssembly module. It is the start of a backend that turns Rattle crates into canisters for the Internet Computer. Its plan is in [`SPEC.md`](SPEC.md) (step 1: scalars and control flow), [`SPEC-step-2.md`](SPEC-step-2.md) (step 2: memory and aggregates), [`SPEC-step-3.md`](SPEC-step-3.md) (step 3: generic code) and [`SPEC-step-4.md`](SPEC-step-4.md) (step 4: the first canister). What each step found is in [`NOTES.md`](NOTES.md), [`NOTES-step-2.md`](NOTES-step-2.md), [`NOTES-step-3.md`](NOTES-step-3.md) and [`NOTES-step-4.md`](NOTES-step-4.md).

The tool is a separate program, written in Rattle in the Rust dialect, and it reuses the compiler's decoder for MIR files. It isn't proved, so run it only on MIR that you trust.

## Use

```text
usage: mir_to_wasm list MIR...
       mir_to_wasm dump CRATE MIR...
       mir_to_wasm compile CRATE OUTPUT MIR...
       mir_to_wasm dump-canister MIR...
       mir_to_wasm canister OUTPUT MIR...
```

`MIR...` are the `.rtm` files of the program or canister and of every crate below it, in any order, and `CRATE` is the program's crate name.

| Subcommand | What it does |
|---|---|
| `list` | For each file: each function's name, whether it is generic, its parameter types and its result type; then its declarations by kind and name, its foreign names, and each function's crossing (`export SYMBOL by NAME`, `import SYMBOL by NAME`). It follows nothing. |
| `dump` | First the line `instances: N of M functions`. Then the MIR of each instance that `CRATE::main` reaches, with its number, its name and its generic arguments, one statement on a line, and nested bodies indented. It adds the class and layout of each type the instance names, the frame slots and the frame's size, and after each call the instance it calls; at the end each reached static with its address and bytes. |
| `compile` | Writes a module to `OUTPUT` that exports `CRATE::main` as `main`, a function that takes nothing and returns an `i32`, and its memory as `memory`. It has no import. |
| `dump-canister` | As `dump`, for a canister: after the first line, the imports and the exports, and a call of an import as `call import I ic0.NAME`. |
| `canister` | Writes a canister's module to `OUTPUT` (see [Canisters](#canisters)). |

On an error the tool prints lines that start with `error: ` and exits with status 1, and `compile` then writes nothing. Any construct that it doesn't support is an error, as in `error: f: unsupported MIR: WithStorage`.

From Bazel, `wasm_module(name, program)` in [`defs.bzl`](defs.bzl) gives the module of a `rattle_binary`, and `canister_module(name, canister)` that of a `rattle_library` that is a canister, each as `NAME.wasm`.

## What is supported

- **Functions**: Generic or not, but not coroutines. Every instance that `main` reaches becomes a Wasm function (see below).
- **Types**: `()`, `bool`, integers of up to 64 bits (`usize` and `isize` are 64 bits), raw pointers and references, and structs, tuples, enums and arrays. Their layouts come from the compiler's layout crate, `//compiler/backend/abi/layout`. A `bool` or an integer of up to 32 bits is an `i32`, and a wider one or a pointer an `i64`. Narrow integers are kept zero- or sign-extended. A type with no variants, such as `!`, has no value.
- **Statements**: Assignments, `Store`, `WithStorage`, direct calls, method calls through a witness known at compile time, `Cond`, `Switch`, `Block`, `Loop`, `Exit`, `Return`, `Abort` and `Unreachable`, and `Bulk` that fills or compares bytes. An abort is Wasm's `unreachable`, so it traps.
- **Values**: Copies of locals, constants, `Neg`, `Not`, the arithmetic, bitwise, shift and comparison operators in strict or wrapping mode, `RotateLeft` and `RotateRight` on 32- and 64-bit integers (as `rotl` and `rotr`, which take the amount modulo the width, as the specification of `rotate_right` does), `ThreeWay`, `Min` in strict mode, casts from `bool` to integers and between integers, `Construct`, `Extract`, `VariantOf`, `VariantAt`, `Load`, `AddressOf`, `ConstValue`, `SizeOf` and `StaticPointer`. A `MaybeUninit<T>` has the class of `T`. Places may have the projections `Field`, `Element`, `Further` and `Unaligned`.
- **Intrinsics**: `Repeat` (one `memory.fill` when the value is a constant integer or `bool` whose bytes are all the same, such as a zero; otherwise a loop of element stores), `Addr` and `WithAddr`, a `Transmute` from an aggregate to a value, the atomics `AtomicLoad`, `AtomicStore`, `Swap`, `CompareExchange` and `Fetch` with a wrapping add, as plain loads and stores, and the system call `report` of a panic (see [Canisters](#canisters)).
- **Statics**: Read-only and writable, with constants that are scalars, aggregates, repeats and pointers to other statics.

Everything else is refused, including `dyn` (tables and method calls through them), function pointers and indirect calls, floats, 128-bit integers, SIMD, thread locals, system calls other than `report`, `AlignOf`, pointer constants and comparisons, `Max`, `Offset` and `Distance`, `Bulk` copies, and `Div` in wrapping mode on `i32` and `i64`. A form is lowered only once a test program produces it. Faults that MIR leaves undefined, such as a division by zero or an index out of range, get no check.

## Instances

Generic code is compiled once for each list of generic arguments it is used with, as in the bootstrap backend. An instance is a function and its arguments, closed types, numbers or witnesses (the fact that a type implements a trait), as handles of the layout crate. The walk starts at `main`, number 0, and numbers each new instance in the order of its first call, reading bodies in statement order. One function, `program::resolve`, turns a call into an instance, or into an import in a canister, under the caller's arguments; the walk, the lowering and the dump all use it. A method call through a known witness becomes a direct call to the impl's function. An instance is lowered like a plain function, with every type question answered under its arguments, so `swap with [U8]` and `swap with [U64]` are two Wasm functions with different frames. Instances are not merged. A program with more than 50,000 instances is refused, so a program whose instances never end fails with `error: more than 50000 instances`.

An instance is named `f with [A, B]` in errors and in `dump`, with a generic type shown as `Option<U32>` and a witness by its impl's name.

## Memory and calls

The module has one memory with 64-bit addresses and no maximum, and one global, the stack pointer.

| Addresses | Hold |
|---|---|
| 0 to 65535 | nothing, so a null or small pointer names no object |
| 65536 to 1114111 | the stack, 1 MiB, which grows down from 1114112 |
| from 1114112 | the reached statics, in the order the program first names them, as one data segment |

Each function with aggregates or `WithStorage` takes one frame of fixed size on entry, at least 16 bytes, so that zero-sized storage too has a real address. It checks the stack first and traps with `unreachable` if the frame would go below 65536. A struct, tuple, enum or array always lives in a frame slot or behind a pointer. An aggregate argument is passed as the address of the caller's value, and the callee copies it into its own slot. An aggregate result is written through an address that the caller passes as a hidden first parameter.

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

In the tool's module `ic0.trap` is always import 0. The other imports follow in the order of the table, each only if something calls it; K is their number, and instance `j` is Wasm function `K + j`. The library [`canisters/ic0.rt`](canisters/ic0.rt) declares the imports and has safe helpers: `argument_size`, `argument`, `reply`, `reject`, `print`, `trap` and `performance_counter`.

To make a module to install, run the tool and then Binaryen's `wasm-opt`, with the two features the modules use:

```sh
mir_to_wasm canister hello.wasm MIR...
wasm-opt -O3 --enable-memory64 --enable-bulk-memory hello.wasm -o hello-opt.wasm
```

`wasm-opt` may remove an import that nothing calls, `ic0.trap` too. An instruction count is taken on the module after `wasm-opt`.

**A panic** calls the system call `report` with its text, then aborts. In a canister `report` calls `ic0.trap` with the text, so the caller's reject message has `panicked: ` and the text, and the message's changes are undone. In a program's module `report` drops the text and gives 0, and the abort after it traps with `unreachable`.

## Tests

From `rattle/`:

```sh
bazel build //tools/wasm:mir_to_wasm
bazel test //tools/wasm/...
tools/wasm/tests/check.sh
POCKET_IC_BIN=/path/to/pocket-ic tools/wasm/canisters/check.sh
```

`bazel test` runs the encoder's tests, the four refusal tests of programs, the seven of canisters, and each program of [`tests/programs`](tests/programs) natively, from the baseline generator and under the interpreter. `check.sh` needs `wasm-tools`, `wasmtime` and Binaryen's `wasm-opt` on the `PATH`. It validates each program's module, runs it with `wasmtime run --invoke main` and compares the result with `expected.txt`. It checks that `overflow` traps with `unreachable`, that `dump` counts the instances of `instances.txt`, and that two runs of the tool on `primes`, `statics` and `closure` give the same bytes. Then it runs each module again after `wasm-opt -O3 --enable-memory64 --enable-bulk-memory`, with the same expectation, as `ok NAME (wasm-opt)`.

`canisters/check.sh` needs `wasm-tools`, `wasm-opt` and Cargo on the `PATH`, and the PocketIC server (`pocket-ic-x86_64-linux.gz` of the release 16.1.0 of `dfinity/pocketic`, unpacked) in `POCKET_IC_BIN`. It builds the canisters of [`canisters`](canisters) and the [runner](canisters/runner), with Cargo's output in `CARGO_TARGET_DIR` (by default `~/.cache/rattle-wasm-runner`). It validates the four canister modules and the hand-written one, checks that `canister` gives the same bytes twice and how `dump-canister` starts, and runs the cases of [`cases.txt`](canisters/cases.txt) in PocketIC: install a module, call a method as a query or an update, and compare the reply or the reject code and message. Then it validates the five modules after `wasm-opt -O3` and runs the cases on them; those lines end with ` (wasm-opt)`.
