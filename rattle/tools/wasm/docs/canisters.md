# Canisters

What a canister's source looks like: its methods, the system API, its state, and what a panic does. [Upgrades](upgrades.md) and [Candid](candid.md) have pages of their own.

## Methods

A canister is a library crate. Its methods are its `extern "C"` exports whose symbol starts with `canister_`:

```rust
#[unsafe(export_name = "canister_query_greet")]
pub extern "C" fn greet() {
    ic0::reply(b"hello");
}
```

`canister_init`, `canister_pre_upgrade` and `canister_post_upgrade` are exported as they are (the last two are the hooks of an [upgrade](upgrades.md)), `canister_update_NAME` as `canister_update NAME`, and `canister_query_NAME` as `canister_query NAME`; another `canister_` symbol is an error. A method takes no parameters and returns nothing. The walk starts from the methods, sorted by export name, which get the numbers 0, 1, … The module exports them and `memory`, and nothing else. An `extern "C"` export with another symbol is an ordinary function.

## The system API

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

In the tool's module `ic0.trap` is always import 0. The other imports follow in the order of the table, each only if something calls it; K is their number, and instance `j` is Wasm function `K + j`. The library [`canisters/ic0.rt`](../canisters/ic0.rt) declares the imports and has safe helpers: `argument_size`, `argument`, `argument_part`, `reply`, `reject`, `print`, `trap`, `performance_counter`, `caller`, which copies the sender's principal, `time`, and for [stable memory](upgrades.md#stable-memory) `stable_size`, `stable_grow`, `stable_write` and `stable_read`.

## State

**State.** A canister with a heap keeps a value from one message to the next in an `ic0::State<T>`, a `RefCell` that a static can hold: `static LOG: State<Vec<u8>> = State::new(Vec::new());`, read and changed by `LOG.with(|log| ...)`. A trap undoes what its message did to it, and a query's changes are dropped. Two canisters of one module have two heaps. See [`canisters/journal.rt`](../canisters/journal.rt) and [`canisters/buffer.rt`](../canisters/buffer.rt), whose heap lives for one message, both with `bump`, and their twins with `heap`, [`canisters/journal_heap.rt`](../canisters/journal_heap.rt) and [`canisters/buffer_heap.rt`](../canisters/buffer_heap.rt).

## The release build

To make a module to install, run the tool and then Binaryen's `wasm-opt`, with the two features the modules use:

```sh
mir_to_wasm canister hello.wasm MIR...
wasm-opt -O3 --optimize-instructions --enable-memory64 --enable-bulk-memory hello.wasm -o hello-opt.wasm
```

This is the release build. `--optimize-instructions` runs that pass once more after `-O3`, at the same level: `-O3`'s last pass can leave a negated comparison, such as `i64.eq` and `i32.eqz` for `i64.ne`, that only it folds (`NOTES-step-5.md` part 14). It has to be on the same command line as `-O3`. `wasm-opt` may remove an import that nothing calls, `ic0.trap` too. An instruction count is taken on the module after `wasm-opt`.

## Panics

**A panic** calls the system call `report` with its text, then aborts. In a canister `report` calls `ic0.trap` with the text, so the caller's reject message has `panicked: ` and the text, and the message's changes are undone. In a program's module `report` drops the text and gives 0, and the abort after it traps with `unreachable`.
