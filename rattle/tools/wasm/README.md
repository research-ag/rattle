# Rattle to WebAssembly

`mir_to_wasm` turns Rattle crates into WebAssembly modules. Its target is the [Internet Computer](https://internetcomputer.org): a Rattle library crate becomes a canister.

It is a separate tool behind the Rattle compiler. The compiler is not changed, and nothing outside this folder is.

**Status: experimental.** The tool is tested but not proved, and it supports a part of the language (see [Limits](#limits)).

## How it works

```text
Rattle source ── compiler ──────► MIR, one file per crate
MIR files     ── mir_to_wasm ───► module.wasm
module.wasm   ── wasm-opt -O3 ──► the module to install
```

- **It starts from MIR**, the compiler's typed intermediate form and the one that Rattle's proofs are about. MIR's control flow is structured, so it maps almost one to one onto WebAssembly.
- **It reuses the compiler.** The tool is written in Rattle and links the compiler's own MIR reader, type layouts and optimizer.
- **It compiles the whole program.** It starts at `main`, or at a canister's methods, and writes one WebAssembly function for each function that it reaches. Generic code is compiled once for each set of type arguments.
- **Memory is simple.** A module has one 64-bit memory. Numbers and pointers are WebAssembly values. Structs, enums and arrays live in memory, on a stack that the module keeps. The library's allocator runs unchanged.
- **It refuses what it does not support**, with an error that names the construct. It never guesses.

[How it works](docs/how-it-works.md) explains each of these.

## Quick start

You need x86-64 Linux with AVX2, gcc, [Bazelisk](https://bazel.build/install/bazelisk) installed as `bazel`, and Binaryen's `wasm-opt`.

```sh
git clone --branch wasm-backend https://github.com/research-ag/rattle-wasm
cd rattle-wasm

# The compiler, prebuilt. Building it yourself takes four to six hours.
curl -LO https://github.com/research-ag/rattle-wasm/releases/download/wasm-backend-015097f/rattle-build.tgz
tar xzf rattle-build.tgz -C rattle

# A canister's module, and then its release build.
cd rattle
bazel build //tools/wasm/canisters:hello_wasm
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory \
    bazel-bin/tools/wasm/canisters/hello_wasm.wasm -o hello.wasm
```

`hello.wasm` installs like any other canister module. [Getting started](docs/getting-started.md) has each step in full, and how to add a canister of your own.

## A canister

A canister is a library crate. Its methods are `extern "C"` functions whose exported name starts with `canister_`:

```rust
#[unsafe(export_name = "canister_query_greet")]
pub extern "C" fn greet() {
    ic0::reply(b"hello");
}
```

- The crate [`ic0`](canisters/ic0.rt) wraps the system API: the argument, the reply, the caller, the time, traps.
- State lives in statics and on the heap. A canister can keep it across upgrades.
- The [Candid crate](docs/candid.md) decodes arguments and encodes replies. It is proved.

[Canisters](docs/canisters.md) has the rules, and [`canisters/`](canisters) has examples, from [`hello.rt`](canisters/hello.rt) up.

## Documentation

| Page | What it covers |
|---|---|
| [How it works](docs/how-it-works.md) | The approach: the pipeline, memory, generic code, the heap, canisters |
| [Getting started](docs/getting-started.md) | From a fresh machine to an installed canister |
| [Commands](docs/commands.md) | The tool's commands, the Bazel rules, the two paths |
| [What is supported](docs/lowering.md) | The language forms that compile, instances, memory and calls |
| [The heap](docs/heap.md) | The allocators and the page runtime |
| [Canisters](docs/canisters.md) | Methods, the system API, state, panics |
| [Upgrades](docs/upgrades.md) | Kept modules, which keep their memory, and stable memory |
| [Candid](docs/candid.md) | The Candid crate and its demo canister |
| [An ICRC-1 ledger](docs/ledger.md) | The example ledger: its methods, what is proved of it, its upgrades |
| [Tests](docs/testing.md) | The test scripts and the tools they need |
| [What is proved](docs/proofs.md) | What the prover checks of the tool, and what it does not |
| [`BACKEND.md`](BACKEND.md) | The complete specification of the backend as it is now |

The files `SPEC*.md`, `BRIEF*.md` and `NOTES*.md` are the history: the plan of each step and what it found. [`FEASIBILITY.md`](FEASIBILITY.md) is the study that came first.

## Limits

- The build runs on x86-64 Linux only, as Rattle itself does.
- No floats, no 128-bit integers, no `dyn`, no calls through function pointers, and no calls to other canisters yet. [What is supported](docs/lowering.md) has the whole list.
- The tool is not proved to keep a program's meaning. Parts of it are proved: see [What is proved](docs/proofs.md).
