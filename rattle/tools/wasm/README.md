# mir_to_wasm

`mir_to_wasm` reads the MIR files of a Rattle program and writes a WebAssembly module. It is the first step of a backend that will turn Rattle programs into canisters for the Internet Computer, and its plan is in [`SPEC.md`](SPEC.md). In this step it handles only integer and boolean code, with structured control flow and direct calls, and the module uses no linear memory.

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
| `dump` | Prints the MIR of each function that `CRATE::main` reaches, with each function's number, one statement on a line, and nested bodies indented. |
| `compile` | Writes a module to `OUTPUT` that exports `CRATE::main` as `main`, a function that takes nothing and returns an `i32`. |

On an error the tool prints lines that start with `error: ` and exits with status 1, and `compile` then writes nothing. Any construct that it doesn't support is an error, as in `error: f: unsupported MIR: WithStorage`.

From Bazel, `wasm_module(name, program)` in [`defs.bzl`](defs.bzl) gives the module of a `rattle_binary`, as `NAME.wasm`.

## What is supported

- **Functions**: Not generic, and not coroutines. Every function that `main` reaches through direct calls becomes a Wasm function, numbered in the order in which they are reached, with `main` as 0.
- **Types**: `()`, `bool`, and integers of up to 64 bits, with `usize` and `isize` as 64 bits. A `bool` or an integer of up to 32 bits is an `i32`, and a wider one an `i64`. Narrow integers are kept zero- or sign-extended, so a value on the stack is always in that form.
- **Statements**: Assignments, direct calls without generic arguments, `Cond`, `Switch`, `Block`, `Loop`, `Exit`, `Return`, `Abort` and `Unreachable`. An abort is Wasm's `unreachable`, so it traps.
- **Values**: Copies of locals, constants, `Neg`, `Not`, the arithmetic, bitwise, shift and comparison operators in strict or wrapping mode, `ThreeWay`, and casts from `bool` to integers and between integers.

Everything else is refused: memory, references, structs, enums, generic code, closures, floats, 128-bit integers, SIMD, and `Div` in wrapping mode on `i32` and `i64`. Faults that MIR leaves undefined, such as a division by zero, get no check.

## Tests

From `rattle/`:

```sh
bazel build //tools/wasm:mir_to_wasm
bazel test //tools/wasm/...
tools/wasm/tests/check.sh
```

`bazel test` runs the encoder's tests, the two refusal tests, and each program of [`tests/programs`](tests/programs) natively, from the baseline generator and under the interpreter. `check.sh` needs `wasm-tools` and `wasmtime` on the `PATH`. It validates each program's module, runs it with `wasmtime run --invoke main`, compares the result with `expected.txt`, and checks that two runs of the tool give the same bytes.
