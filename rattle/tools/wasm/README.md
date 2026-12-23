# mir_to_wasm

`mir_to_wasm` reads the MIR files of a Rattle program and writes a WebAssembly module. It is the start of a backend that will turn Rattle programs into canisters for the Internet Computer. Its plan is in [`SPEC.md`](SPEC.md) (step 1: scalars and control flow) [`SPEC-step-2.md`](SPEC-step-2.md) (step 2: memory and aggregates) and [`SPEC-step-3.md`](SPEC-step-3.md) (step 3: generic code). What each step found is in [`NOTES.md`](NOTES.md), [`NOTES-step-2.md`](NOTES-step-2.md) and [`NOTES-step-3.md`](NOTES-step-3.md).

The tool is a separate program, written in Rattle in the Rust dialect, and it reuses the compiler's decoder for MIR files. It isn't proved, so run it only on MIR that you trust.

## Use

```text
usage: mir_to_wasm list MIR...
       mir_to_wasm dump CRATE MIR...
       mir_to_wasm compile CRATE OUTPUT MIR...
```

`MIR...` are the `.rtm` files of the program and of every crate below it, in any order, and `CRATE` is the program's crate name.

| Subcommand | What it does |
|---|---|
| `list` | For each file: each function's name, whether it is generic, its parameter types and its result type; then its declarations by kind and name, and its foreign names. It follows nothing. |
| `dump` | First the line `instances: N of M functions`. Then the MIR of each instance that `CRATE::main` reaches, with its number, its name and its generic arguments, one statement on a line, and nested bodies indented. It adds the class and layout of each type the instance names, the frame slots and the frame's size, and after each call the instance it calls; at the end each reached static with its address and bytes. |
| `compile` | Writes a module to `OUTPUT` that exports `CRATE::main` as `main`, a function that takes nothing and returns an `i32`, and its memory as `memory`. |

On an error the tool prints lines that start with `error: ` and exits with status 1, and `compile` then writes nothing. Any construct that it doesn't support is an error, as in `error: f: unsupported MIR: WithStorage`.

From Bazel, `wasm_module(name, program)` in [`defs.bzl`](defs.bzl) gives the module of a `rattle_binary`, as `NAME.wasm`.

## What is supported

- **Functions**: Generic or not, but not coroutines. Every instance that `main` reaches becomes a Wasm function (see below).
- **Types**: `()`, `bool`, integers of up to 64 bits (`usize` and `isize` are 64 bits), raw pointers and references, and structs, tuples, enums and arrays. Their layouts come from the compiler's layout crate, `//compiler/backend/abi/layout`. A `bool` or an integer of up to 32 bits is an `i32`, and a wider one or a pointer an `i64`. Narrow integers are kept zero- or sign-extended. A type with no variants, such as `!`, has no value.
- **Statements**: Assignments, `Store`, `WithStorage`, direct calls, method calls through a witness known at compile time, `Cond`, `Switch`, `Block`, `Loop`, `Exit`, `Return`, `Abort` and `Unreachable`, and `Bulk` that fills or compares bytes. An abort is Wasm's `unreachable`, so it traps.
- **Values**: Copies of locals, constants, `Neg`, `Not`, the arithmetic, bitwise, shift and comparison operators in strict or wrapping mode, `ThreeWay`, `Min` in strict mode, casts from `bool` to integers and between integers, `Construct`, `Extract`, `VariantOf`, `VariantAt`, `Load`, `AddressOf`, `ConstValue`, `SizeOf` and `StaticPointer`. A `MaybeUninit<T>` has the class of `T`. Places may have the projections `Field`, `Element`, `Further` and `Unaligned`.
- **Intrinsics**: `Repeat`, `Addr` and `WithAddr`, a `Transmute` from an aggregate to a value, and the atomics `AtomicLoad`, `AtomicStore`, `Swap`, `CompareExchange` and `Fetch` with a wrapping add, as plain loads and stores.
- **Statics**: Read-only and writable, with constants that are scalars, aggregates, repeats and pointers to other statics.

Everything else is refused, including `dyn` (tables and method calls through them), function pointers and indirect calls, floats, 128-bit integers, SIMD, thread locals, system calls (and so `core`'s panics with a message), `AlignOf`, pointer constants and comparisons, `Max`, `Offset` and `Distance`, `Bulk` copies, and `Div` in wrapping mode on `i32` and `i64`. A form is lowered only once a test program produces it. Faults that MIR leaves undefined, such as a division by zero or an index out of range, get no check.

## Instances

Generic code is compiled once for each list of generic arguments it is used with, as in the bootstrap backend. An instance is a function and its arguments, closed types, numbers or witnesses (the fact that a type implements a trait), as handles of the layout crate. The walk starts at `main`, number 0, and numbers each new instance in the order of its first call, reading bodies in statement order. One function, `program::callee`, turns a call into an instance, under the caller's arguments; the walk and the lowering both use it. A method call through a known witness becomes a direct call to the impl's function. An instance is lowered like a plain function, with every type question answered under its arguments, so `swap with [U8]` and `swap with [U64]` are two Wasm functions with different frames. Instances are not merged. A program with more than 50,000 instances is refused, so a program whose instances never end fails with `error: more than 50000 instances`.

An instance is named `f with [A, B]` in errors and in `dump`, with a generic type shown as `Option<U32>` and a witness by its impl's name.

## Memory and calls

The module has one memory with 64-bit addresses and no maximum, and one global, the stack pointer.

| Addresses | Hold |
|---|---|
| 0 to 65535 | nothing, so a null or small pointer names no object |
| 65536 to 1114111 | the stack, 1 MiB, which grows down from 1114112 |
| from 1114112 | the reached statics, in the order the program first names them, as one data segment |

Each function with aggregates or `WithStorage` takes one frame of fixed size on entry, at least 16 bytes, so that zero-sized storage too has a real address. It checks the stack first and traps with `unreachable` if the frame would go below 65536. A struct, tuple, enum or array always lives in a frame slot or behind a pointer. An aggregate argument is passed as the address of the caller's value, and the callee copies it into its own slot. An aggregate result is written through an address that the caller passes as a hidden first parameter.

## Tests

From `rattle/`:

```sh
bazel build //tools/wasm:mir_to_wasm
bazel test //tools/wasm/...
tools/wasm/tests/check.sh
```

`bazel test` runs the encoder's tests, the four refusal tests, and each program of [`tests/programs`](tests/programs) natively, from the baseline generator and under the interpreter. `check.sh` needs `wasm-tools` and `wasmtime` on the `PATH`. It validates each program's module, runs it with `wasmtime run --invoke main` and compares the result with `expected.txt`. It checks that `overflow` traps with `unreachable`, that `dump` counts the instances of `instances.txt`, and that two runs of the tool on `primes`, `statics` and `closure` give the same bytes.
