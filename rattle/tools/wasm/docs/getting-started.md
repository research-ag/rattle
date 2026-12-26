# Getting started

From a fresh machine to an installed canister.

## What you need

- x86-64 Linux with AVX2, 16 GiB of memory and about 10 GB of disk
- gcc, and [Bazelisk](https://bazel.build/install/bazelisk) installed as `bazel`
- Binaryen's `wasm-opt`, for the release build. The checks use version 133.

The test scripts need more tools. [Tests](testing.md) lists them.

## 1. Get the sources and the compiler

```sh
git clone --branch wasm-backend https://github.com/research-ag/rattle-wasm
cd rattle-wasm
```

The Rattle compiler builds itself, which takes four to six hours ([Building from source](../../../README.md#building-from-source)). To skip that, take the prebuilt compiler from the [release](https://github.com/research-ag/rattle-wasm/releases/tag/wasm-backend-015097f):

```sh
base=https://github.com/research-ag/rattle-wasm/releases/download/wasm-backend-015097f
curl -LO $base/rattle-build.tgz -LO $base/rattle-build.tgz.sha256
sha256sum -c rattle-build.tgz.sha256
tar xzf rattle-build.tgz -C rattle
```

Bazel then finds the compiler at `rattle/build/rattle`.

The prebuilt compiler fits this branch because the branch changes nothing outside `rattle/tools/wasm` but the repository's README. MIR files are tied to one version of the compiler, so do not use it with a checkout whose `rattle/compiler` or `rattle/library` differ.

## 2. Build an example

From `rattle/`:

```sh
bazel build //tools/wasm/canisters:hello_wasm
```

The module is `bazel-bin/tools/wasm/canisters/hello_wasm.wasm`. The first build takes a while, because Bazel builds the tool and the library from source first.

[`canisters/`](../canisters) has more examples:

| Canister | What it shows |
|---|---|
| [`hello`](../canisters/hello.rt) | One query, with nothing below it |
| [`echo`](../canisters/echo.rt) | Arguments and replies through `ic0` |
| [`counter`](../canisters/counter.rt) | State in a static, `canister_init`, traps |
| [`journal_heap`](../canisters/journal_heap.rt) | A `Vec` that lives as long as the canister |
| [`candid_demo`](../canisters/candid_demo.rt) | Candid arguments and replies |

Each has a target `NAME_wasm`.

## 3. Write your own canister

Put the crate under `rattle/tools/wasm/canisters/`, where the crate `ic0` is visible. A source file `mine.rt`:

```rust
#[unsafe(export_name = "canister_query_greet")]
pub extern "C" fn greet() {
    ic0::reply(b"hello");
}
```

And in `canisters/BUILD.bazel`:

```python
rattle_library(
    name = "mine",
    srcs = ["mine.rt"],
    proved = False,
    root = "mine.rt",
    deps = [":ic0"],
)

canister_module(
    name = "mine_wasm",
    canister = ":mine",
)
```

Then build it:

```sh
bazel build //tools/wasm/canisters:mine_wasm
```

A canister that allocates names its allocator in the source, and depends on `//library/alloc` and `//library/heap`:

```rust
use heap::Heap;

#[global_allocator]
static HEAP: Heap = Heap;
```

[Canisters](canisters.md) says what a method may look like and which system calls there are. If the tool meets a form that it does not support, the build fails with a line that names it.

## 4. Make the release build

```sh
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory \
    bazel-bin/tools/wasm/canisters/mine_wasm.wasm -o mine.wasm
```

This is the module to install. All tests run on it, and all instruction counts are taken on it.

## 5. Install it and call it

The module installs like any other canister module. With `icp`, the command of icp-cli, for a canister that you have created:

```sh
icp canister install CANISTER --mode install --wasm mine.wasm -n ic
```

Arguments and replies are raw bytes unless the canister uses the [Candid crate](candid.md). `mine` replies with the five bytes of `hello`, whatever its argument is.

`candid_demo` uses the crate, so its methods are called with Candid text. Build it and install it on a canister of its own in the same way:

```sh
bazel build //tools/wasm/canisters:candid_demo_wasm
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory \
    bazel-bin/tools/wasm/canisters/candid_demo_wasm.wasm -o candid_demo.wasm
icp canister install DEMO --mode install --wasm candid_demo.wasm -n ic
icp canister call DEMO greet '("Ada")' --query -n ic
```

To try a canister without a network, add cases for it to [`canisters/cases.txt`](../canisters/cases.txt). The check script plays them in PocketIC ([Tests](testing.md)).

## 6. Upgrade without losing state

A canister keeps its memory across an upgrade if it runs a kept module from its first install on. Declare one:

```python
canister_module(
    name = "mine_kept_wasm",
    canister = ":mine",
    kept = True,
)
```

Build it and make its release build as before:

```sh
bazel build //tools/wasm/canisters:mine_kept_wasm
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory \
    bazel-bin/tools/wasm/canisters/mine_kept_wasm.wasm -o mine_kept.wasm
```

Install it on a new canister, not on the one of step 5. Then say `keep` at each upgrade, to this module or to a later version of it:

```sh
icp canister install KEPT --mode install --wasm mine_kept.wasm -n ic
icp canister install KEPT --mode upgrade --wasm-memory-persistence keep --wasm mine_kept.wasm -n ic
```

The canister marks the statics that it keeps; every other static starts anew.

A canister that already runs a module that is not kept can't be upgraded this way: a kept module takes only a memory that a kept module wrote. Its state has to go through stable memory. [Upgrades](upgrades.md) has the rules for both ways.

## Running the tool by hand

Bazel runs the tool for you. To run it yourself, build it and give it the MIR files of the crate and of every crate below it:

```sh
bazel build //tools/wasm:mir_to_wasm //tools/wasm/canisters:hello_mir
bazel-bin/tools/wasm/mir_to_wasm            # prints its commands
```

The tool is not proved, and run like this it is in no sandbox: give it only MIR that you trust, such as that of your own crates. The rule `crate_mir` in [`defs.bzl`](../defs.bzl) gives a crate's MIR files, as `hello_mir` does for `hello`. The release also has the tool as a prebuilt binary, `mir_to_wasm.tgz`. [Commands](commands.md) describes each command.
