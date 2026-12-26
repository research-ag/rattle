# Commands

The tool's commands, the Bazel rules that run it, and its two paths. The tool is not proved, so run it only on MIR that you trust.

## The tool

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
| `canister` | Writes a canister's module to `OUTPUT` (see [Canisters](canisters.md)). |
| `--kept`, right after `canister` or `dump-canister` | The canister's module is a kept module, which keeps the canister's state across an upgrade (see [Kept modules](upgrades.md#kept-modules)). The dump is that module's: the statics that aren't kept at their places in it, the guard among the exports, the kept runtime's functions among the instances, and at the end lines that start with `kept: `, one for each kept static with its name, size, alignment, slot and first bytes. |
| `--drop NAME`, after `--kept`, any number of times | The kept module drops the static of that name from a memory that has it. The name is as the dump prints it, such as `keeper::EXTRA`. |
| `--keep NAME`, after `--kept`, any number of times, in any order with `--drop` | The kept module keeps the canister's static or thread local of that name, whose source has no mark. The name is as the dump prints it, such as `counter::COUNT`, or `till::STATE::SLOT` for the thread local `STATE` of `access::thread_local!`. |
| `--restores`, after `--kept`, in any order with the names | The kept module may come to a new memory by an upgrade: its guard then calls the canister's own `canister_post_upgrade` there too, which restores the state from stable memory or traps (see [Stable memory](upgrades.md#stable-memory)). A canister without that function is an error. |
| `dump-plain`, `compile-plain`, `dump-canister-plain`, `canister-plain` | The same on the plain path (see [Two paths](#two-paths)), with the arguments of their default twins. |

On an error the tool prints lines that start with `error: ` and exits with status 1, and `compile` then writes nothing. Any construct that it doesn't support is an error, as in `error: f: unsupported MIR: WithStorage`.

## From Bazel

From Bazel, `wasm_module(name, program)` in [`defs.bzl`](../defs.bzl) gives the module of a `rattle_binary`, and `canister_module(name, canister)` that of a `rattle_library` that is a canister, each as `NAME.wasm`, on the default path. With `optimized = False` they run `compile-plain` and `canister-plain`; such a module is named `NAME_plain_wasm` here. `canister_module` with `kept = True` runs its command with `--kept`, with `--drop` for each name in `drops`, with `--keep` for each name in `keeps`, and with `--restores` if `restores = True`; the kept runtime's MIR files then follow the page runtime's.

## Two paths

- The **default path**, `compile` and `canister`, first runs the compiler's MIR optimizer of `-O3` once over all the crates as one, from the entry points or `main`, on one thread, and then lowers the result as the plain path does. It runs nothing else of the compiler: no pruning, no folding of statics, no plain atomics, no hints. A static that a method writes stays in memory. The entry points and the imports are checked first, on the MIR as given, so a canister is refused with the same lines on both paths. The copies that a descriptor may lead to are dropped.
- The **plain path**, `compile-plain` and `canister-plain`, lowers the MIR as the front end wrote it, without the optimizer. It is the reference, and it stays tested.
- The **release build** of a canister is `mir_to_wasm canister` and then `wasm-opt -O3 --optimize-instructions` (see [Canisters](canisters.md)). Every instruction count of record is taken on it.

The two paths agree for code without faults: the optimizer may assume that an index is in range and that a strict operator doesn't overflow. No theorem covers either path. The generic sort of 64 bytes takes about a tenth of the instructions on the release build (`NOTES-step-5.md`).
