# How it works

`mir_to_wasm` is a compiler backend in the shape of a separate tool. This page explains the approach. The exact rules are in [`BACKEND.md`](../BACKEND.md).

## The pipeline

```text
Rattle source ── compiler ──────► MIR, one file per crate
MIR files     ── mir_to_wasm ───► module.wasm
module.wasm   ── wasm-opt -O3 ──► the release build
```

The Rattle compiler turns every crate into MIR before it does anything that is specific to x86. MIR is typed, it still has generic functions, and it is what Rattle's contracts and proofs are about. The compiler writes it to one file per crate.

The tool takes over from there. So the front end, the borrow checker and the prover work on a canister as they work on any Rattle crate.

Inside the tool:

1. **Read** the MIR of the crate and of every crate below it.
2. **Check** the methods and the imports, for a canister.
3. **Optimize**: run the compiler's own MIR optimizer once, over all the crates as one.
4. **Walk** from `main`, or from the canister's methods, and collect every function that they reach.
5. **Lay out** the statics.
6. **Lower** each function to a WebAssembly function.
7. **Encode** the module, with the tool's own encoder.

`wasm-opt` then runs over the module, outside the tool.

## Why it starts from MIR

- **The shapes match.** MIR has blocks, loops, exits, conditionals and switches, and typed locals. WebAssembly has the same, so the tool does not have to rebuild control flow from jumps.
- **The compiler stays as it is.** A rebuild of the tool takes seconds, one of the compiler most of an hour.
- **Nothing is written twice.** The tool is a Rattle program that links the compiler's crates: it reads MIR with the compiler's reader, and it asks the compiler's layout crate where each field of a type is.

## From Rattle to WebAssembly

| In Rattle | In the module |
|---|---|
| `bool`, and integers of up to 32 bits | An `i32` |
| Wider integers, `usize`, pointers and references | An `i64` |
| Structs, tuples, enums and arrays | Bytes in memory, laid out as the compiler lays them out |
| A function, for one list of generic arguments | One function |
| Blocks, loops, `if` and `match` | Blocks, loops and branches |
| A static | Bytes at a fixed address |
| A panic or an abort | A trap |
| Atomics and thread locals | Plain memory, since a module has one thread |

Pointers are 64 bits wide because MIR fixes them at 8 bytes, and the Internet Computer runs 64-bit memories.

## Memory

A module has one memory and one global, the stack pointer.

| Addresses | What is there |
|---|---|
| The first 64 KiB | Nothing, so that a null pointer names no object |
| The next 1 MiB | The stack, which grows down |
| After the stack | The statics |
| Beyond | The heap |

A function that has structs or arrays takes one frame of fixed size on the stack when it is called. Such a value is passed by its address. A stack that runs out traps.

[What is supported](lowering.md#memory-and-calls) has the details. A kept module lays its memory out in another way ([Upgrades](upgrades.md#kept-modules)).

## Generic code

Generic code is compiled once for each list of generic arguments that the program uses it with, so `swap` of bytes and `swap` of 64-bit numbers are two functions. A call of a trait method whose implementation is known becomes a direct call. The module needs no tables at run time for this.

`dyn` and calls through function pointers are not supported yet.

## The heap

`Box`, `Vec` and the rest of `alloc` work with the library's own allocator, unchanged. That allocator asks the system for pages and gives them back. WebAssembly can only grow its memory, so a small runtime inside the module hands the pages out, takes them back and hands them out again.

[The heap](heap.md) has more.

## Canisters

- **Methods** are the crate's `extern "C"` exports with a name such as `canister_query_greet`.
- **The system API** is a set of `extern "C"` imports. The crate `ic0` wraps them in safe functions.
- **State** is in statics and on the heap. The Internet Computer keeps a canister's memory from one message to the next, and undoes what a message did if it traps.
- **Upgrades** can keep the state in two ways. A kept module keeps its whole memory, so nothing is written out and read back. Or the canister saves its state to stable memory before the upgrade and loads it after.

[Canisters](canisters.md) and [Upgrades](upgrades.md) have more.

## Two paths, and the release build

- The **default path** runs the compiler's MIR optimizer before lowering.
- The **plain path** lowers the MIR as the front end wrote it. It is the reference, and it stays tested.
- The **release build** is the default path and then `wasm-opt -O3`. Every instruction count is taken on it.

The two optimizers do different work: the compiler's sees types and generic code, and `wasm-opt` sees the instructions.

## What it refuses

A form of MIR is supported only once a test program produces it. Everything else is an error such as `error: f: unsupported MIR: WithStorage`, and the tool then writes no module.

## How it is checked

- **Programs** are compiled in four builds and run in wasmtime, and each result is compared with the expected one.
- **Canisters** are installed in PocketIC, a local Internet Computer, where a script plays calls and upgrades and compares each reply.
- **Proofs** cover parts of the tool: the encoder writes the bytes that a specification of the format gives, and for most operators the lowered instructions are proved to compute what the language says, by a model of the instructions that is tested against wasmtime.

The tool as a whole is not proved to keep a program's meaning. [Tests](testing.md) and [What is proved](proofs.md) say what is covered.
