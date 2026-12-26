# Rattle to WebAssembly

`mir_to_wasm` turns Rattle crates into WebAssembly modules. Its target is the [Internet Computer](https://internetcomputer.org): a Rattle library crate becomes a canister.

This repository is a fork of [Rattle](https://github.com/anthropics/rattle), Anthropic's language and compiler. The tool is a separate program behind the compiler, in [`rattle/tools/wasm`](rattle/tools/wasm). The compiler, the library and the prover are not changed: apart from this README, everything that the fork adds is in that folder.

**Status: experimental.** The tool is tested but not proved, and it supports a part of the language (see [Limits](#limits)).

## Why a separate tool

`mir_to_wasm` is not a backend inside the compiler. It is a program of its own that reads the MIR files that the compiler writes.

- **Rattle is experimental and may change fast.** The compiler is not patched, so there is nothing to merge when it moves.
- **There is one seam.** The tool depends on the compiler only through the MIR format and the crates that it links: the MIR reader, the type layouts and the optimizer. A new compiler means rebuilding the tool against it, and adapting it only where that seam changed.
- **Rattle's proofs stay as they are.** Its own backend, to x86, is verified. The tool leaves that work untouched and is tested, and proved part by part, at its own pace.
- **It can be left out.** Someone who wants Rattle without WebAssembly loses nothing.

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

[How it works](rattle/tools/wasm/docs/how-it-works.md) explains each of these.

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

`hello.wasm` installs like any other canister module. [Getting started](rattle/tools/wasm/docs/getting-started.md) has each step in full, and how to add a canister of your own.

## A canister

A canister is a library crate. Its methods are `extern "C"` functions whose exported name starts with `canister_`:

```rust
#[unsafe(export_name = "canister_query_greet")]
pub extern "C" fn greet() {
    ic0::reply(b"hello");
}
```

- The crate [`ic0`](rattle/tools/wasm/canisters/ic0.rt) wraps the system API: the argument, the reply, the caller, the time, traps.
- State lives in statics and on the heap. A canister can keep it across upgrades.
- The [Candid crate](rattle/tools/wasm/docs/candid.md) decodes arguments and encodes replies. It is proved.

[Canisters](rattle/tools/wasm/docs/canisters.md) has the rules, and [`canisters/`](rattle/tools/wasm/canisters) has examples, from [`hello.rt`](rattle/tools/wasm/canisters/hello.rt) up.

## Documentation

| Page | What it covers |
|---|---|
| [How it works](rattle/tools/wasm/docs/how-it-works.md) | The approach: the pipeline, memory, generic code, the heap, canisters |
| [Getting started](rattle/tools/wasm/docs/getting-started.md) | From a fresh machine to an installed canister |
| [Commands](rattle/tools/wasm/docs/commands.md) | The tool's commands, the Bazel rules, the two paths |
| [What is supported](rattle/tools/wasm/docs/lowering.md) | The language forms that compile, instances, memory and calls |
| [Inside the tool](rattle/tools/wasm/docs/internals.md) | The stages of a run and the exact rules: how a value is held, frames and calls, what each form becomes, the module's sections |
| [The heap](rattle/tools/wasm/docs/heap.md) | The allocators and the page runtime |
| [Canisters](rattle/tools/wasm/docs/canisters.md) | Methods, the system API, state, panics |
| [Upgrades](rattle/tools/wasm/docs/upgrades.md) | Kept modules, which keep their memory, and stable memory |
| [Candid](rattle/tools/wasm/docs/candid.md) | The Candid crate and its demo canister |
| [An ICRC-1 ledger](rattle/tools/wasm/docs/ledger.md) | The example ledger: its methods, what is proved of it, its upgrades |
| [Tests](rattle/tools/wasm/docs/testing.md) | The test scripts and the tools they need |
| [What is proved](rattle/tools/wasm/docs/proofs.md) | What the prover checks of the tool, and what it does not |
| [Pull request 9](https://github.com/research-ag/rattle-wasm/pull/9), a draft | The proof of the tool, which is under way on the branch [`wasm-backend`](https://github.com/research-ag/rattle-wasm/tree/wasm-backend) |

The history is on the branch [`wasm-history`](https://github.com/research-ag/rattle-wasm/tree/wasm-history): the plan of each step, what it found, and the study that came first. `BACKEND.md` is there too: the complete specification of the backend, as it was on 2026-12-26. It is not kept up.

## Limits

- The build runs on x86-64 Linux only, as Rattle itself does.
- No floats, no 128-bit integers, no `dyn`, no calls through function pointers, and no calls to other canisters yet. [What is supported](rattle/tools/wasm/docs/lowering.md) has the whole list.
- The tool is not proved to keep a program's meaning. Parts of it are proved: see [What is proved](rattle/tools/wasm/docs/proofs.md). The rest of the proof is under way, on the branch [`wasm-backend`](https://github.com/research-ag/rattle-wasm/tree/wasm-backend), in the draft [pull request 9](https://github.com/research-ag/rattle-wasm/pull/9).

## The rest of the repository

Everything else here is Rattle as Anthropic published it: a research preview that is not maintained upstream and not security audited.

| Folder | Contents |
|---|---|
| [`rattle/`](rattle/README.md) | The language: its compiler, program logic, standard library and examples |
| [`antt/`](antt/README.md) | AnTT, the proof assistant in which contracts and proofs are written |
| [`x86-model/`](x86-model/README.md) | A formal model of x86 processors and Linux processes |

To write Rattle programs, read [the guide](rattle/docs/GUIDE.md). [The threat model](rattle/docs/THREAT_MODEL.md) says what Rattle's proofs trust.

## License

Rattle is copyright 2026 Anthropic PBC. The code is under the [Apache License 2.0](LICENSE), except where a folder's `NOTICE` or license file says otherwise. [`NOTICE`](NOTICE) lists the notices for the work of others.
