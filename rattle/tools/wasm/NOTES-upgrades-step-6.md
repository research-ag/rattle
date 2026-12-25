# Upgrades that keep state, step 6: a state as the ledger has it

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade
([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md) to [`NOTES-upgrades-step-5.md`](NOTES-upgrades-step-5.md)).
The plan's step 6 is the ICRC-1 ledger as a kept module. The ledger is not in this branch: it is on a branch of its
own, and its files are another session's. So this step is the tool's part, with a canister, `till`, that has its
state where the ledger has its own and in the library's types that the ledger's state has. What the ledger itself
then needs is two lines of its build file and two functions of its unproved file:
[What the ledger needs](#what-the-ledger-needs).

The step does five things.

- **It mends a fault of steps 3 to 5.** A kept module kept the library's list of the thread locals that were
  used. A canister with a thread local of `access::thread_local!` that was not kept failed after an upgrade.
- **`--keep NAME`**, a word of the command: the module keeps the canister's static or thread local of that name,
  whose source has no mark. A thread local of `access::thread_local!` is kept this way, and so is the state of a
  crate that is proved, which can't name the crate of the mark.
- **Two more owners** for the pointer check: the library's boxed slice and the `BTreeMap` of `std`.
- **The check of a kept thread local of `access::thread_local!`** looks at the type of its value.
- **It finds what a canister with a state has to check itself** after an upgrade, and `till` checks it: a kept
  module takes another canister's kept memory, and would then run without a state.

```
kept: thread local till::STATE::SLOT, 72 bytes, aligned to 8, slot 16 at 1114240, by the command's word
kept: type of till::STATE::SLOT, fingerprint 8372bbe0b3aecf2d
kept:   t0 = os::thread_local::ThreadLocal<t1>, 72 bytes, aligned to 8: (t28 at 0)
kept:   t1 = core::option::Option<t2>, 8 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t2 at 0)
kept:   t2 = alloc::boxed::Box<t3, t5, impl>, 8 bytes, aligned to 8: (NonNull at 0, t5 at 8)
kept:   t3 = till::Till, 144 bytes, aligned to 8: (t4 at 0, t7 at 24, t17 at 80, U64 at 136)
...
kept:   t13 = std::collections::btree_map::block::Block<t8, U64>, 8 bytes, aligned to 8: (NonNull at 0)
...
kept:   t19 = alloc::vec::block::Slots<U8>, 16 bytes, aligned to 8: (NonNull at 0, U64 at 8)
```

These are lines of `dump-canister --kept --keep till::STATE::SLOT` for
`thread_local! { static STATE: Option<Box<Till>> = None; }`. Without `--kept` the tool writes the bytes that it
wrote before.

## Where the step stands

The steps are listed in [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md). Steps 0 to 5 are in
`wasm-backend`. This step is built on `wasm-backend` at 54a5fbe7b, which has step 5 and the steps A10 and A11 of
the backend's proof, on a branch of its own, `wasm-backend-upgrades-step-6`.

Step 7 is the other route: the four `ic0.stable64_*` imports, a writer and a reader.

**Where the step differs from the plan:**

- **The ledger is not changed here.** Its crates are on the branch `wasm-backend-icrc1-proved`, and they are
  another session's files. The step has the tool's part, the canister `till`, and a trial of the ledger on a
  branch that is not on GitHub. The trial's changes and its cases are under
  [What the ledger needs](#what-the-ledger-needs), for the session that writes the ledger's change.
- **A word of the command keeps the state, and not the mark.** The ledger's state, on its branch as it is, is
  in a proved crate, which can't use the crate of the mark.
- **A canister's own hook refuses a memory without its state.** The plan had the tool's guard alone.
- **The step mends a fault of steps 3 to 5**, which it found: [The fault of steps 3 to 5](#the-fault-of-steps-3-to-5).
- **The record's format keeps the number 3.** A memory of step 5 is taken.
- **21 kept modules of steps 3 to 5 have other bytes**, on both paths: each one whose canister has the library's
  heap. Rule R18 asks that a step names such an exception: [Same bytes](#same-bytes).

## The fault of steps 3 to 5

**The list.** The library's `os::thread_local` has, for each thread, a list of the thread locals whose
destructors the thread runs when it ends. Its head is the thread local `os::thread_local::REGISTERED`, 8 bytes.
A thread local of `access::thread_local!` is a `ThreadLocal<T>`, named `CRATE::NAME::SLOT`, and has a node of
the list in its own bytes. At its first use it joins the list: it walks from the head past
every node whose stage is higher than its own, and links itself in there. A canister never ends its thread, so
nothing ever runs the list. But every first use walks it.

**What a kept module did with it.** Steps 3 to 5 keep every thread local of the library, the head of the list
among them. They do not keep a thread local of the canister without the mark, and a thread local of
`access::thread_local!` can't have the mark as its whole type. So after an upgrade the head still had the
address of a node in the module area, and the module area was the new module's: zeros where the same thread
local is again, or whatever the new module has at that address.

**What it gave.** `visits` has two such thread locals, `SEEN` and `LAST`, and `visit` uses both. On the tool of
step 5, on the default path and PocketIC 15.0.0:

| After | Every later call of `visit` |
|---|---|
| An upgrade to the same module | is rejected: `Canister exceeded the limit of 40000000000 instructions for single message execution`. The head leads to `SEEN`, which is zeros and joins again: it becomes its own next node, and `LAST` walks from it to it |
| An upgrade to version two, which has 64 bytes more before the thread locals | traps: `heap out of bounds`. The head leads to bytes of another thread local |

No reply had a wrong value. By the code, a walk that ends could also write a link into bytes that are no node.
The canisters of steps 3 to 5 did not show it: `locals` declares its thread locals with `#[thread_local]`, which
have no node, and the library's own, `heap::ENDING` and `heap::HEAP`, are kept with the list.

**The mend.** `os::thread_local::REGISTERED` is the one thread local of the library that a kept module does not
keep (`kept::is_list`). It is in the module area, and the list is empty after every upgrade, as it is after an
install.

- A thread local that is not kept is zeros after an upgrade, and joins the new list at its first use.
- A kept thread local that was used says so in its own bytes, and does not join again. Its node is in no list,
  and has the link that it had: an address of the module before. Nothing follows it, since every walk starts at
  the head. Its destructor is not run, as before: the thread does not end.
- An old memory has an entry of the name `os::thread_local::REGISTERED`. It stays in the record, as an entry of
  the library that the module does not name, by step 3's rule. The 8 bytes are not used again. So the format's
  number stays 3, and a memory of step 5 is taken.

## `--keep NAME`

**Why a word and not the mark.** The mark of step 4 is the static's whole type, `persist::Kept<T>`.
`access::thread_local!` declares `static SLOT: ThreadLocal<T>` in a module of the thread local's name, so the
whole type is the library's. I first let the tool take a `ThreadLocal<Kept<T>>` for a marked thread local. That
worked for `till`. It does not work for the ledger: its state is in the crate `ledger_canister`, which is
proved, and the build refuses the dependency.

```
Error in fail: a proved crate can't depend on @@//tools/wasm/canisters:persist, which isn't proved
```

A crate also can't say `unsafe impl Persist` of a type of another crate: `error: an impl has to be in the crate
of its type or its trait`. So the ledger would need `persist` proved, a wrapper type of its own around its state,
and another body for the two functions that take the state out and put it back, in a crate whose functions have
contracts. The word needs none of that: the source stays as it is.

**What it does.** `--keep NAME` follows `--kept`, any number of times and in any order with `--drop NAME`. The
module keeps the canister's static or thread local of that name. The name is as the dump prints it:
`counter::COUNT`, or `till::STATE::SLOT` for the thread local `STATE` of `access::thread_local!`. From Bazel it is
`keeps = [...]` of `canister_module`.

| The name after `--keep` | The tool |
|---|---|
| A static or a thread local of the canister that the module has | keeps it, and says `, by the command's word` in its line of the dump |
| One that has the mark too | keeps it; the word changes nothing |
| No name of the module | `error: --keep NAME: the module has no static or thread local of this name` |
| A name of the library or of the page runtime | `error: --keep NAME: a static of the library is kept or not by the tool's rule, and not by a word` |
| A name that follows `--drop` too | `error: --keep NAME: the command drops this name too` |
| A word without `::` | `error: --keep NAME: not the name of a static, which is as the dump prints it` |

**What the word stands for.** With the mark, the author says `Persist` of the type, and the tool checks the type
for pointers. With the word, the command says it, and the tool checks the type the same way. The record does not
know how a static came to be kept: a module with the word takes the memory of a module with the mark, and the
other way.

**A version that leaves the word out** has the thread local in the module area. The memory has a kept static of
that name, which the module neither has nor drops, so the upgrade is refused with the name, as for a mark taken
off. `till`, version five, is version one's source without the word.

**`ThreadLocal<Kept<T>>` keeps nothing**, as before this step: the mark inside another type is refused, with the
error of step 4.

## The pointer check

**Two more owners.** `types::OWNERS` has four names now:

| Name | Of | Its pointer points to |
|---|---|---|
| `alloc::boxed::Box` | `Box<T>` | a `T` |
| `alloc::vec::Header` | `Vec<T>` | `T`s |
| `alloc::vec::block::Slots` | `BoxSlice<T>`, the boxed slice | `T`s |
| `std::collections::btree_map::block::Block` | a node's row of a `BTreeMap<K, V>` | pairs of a `K` and a `V` |

A map's other parts need no word: a node is a `Row`, which has the `Block`, and a `Vec` of nodes. The check does
not look at an owner's own fields and goes on in its generic arguments, as in step 5, so a map of borrowed texts
is refused for the reference in its key or value.

The names are of the types that have the pointer, and not of the types that an author writes. So a type of the
library that has its memory in one of the four is let through as well: `String`, a `Vec<u8>` inside;
`BTreeSet<K>`, a `BTreeMap<K, ()>`; `VecDeque<T>`, which has a `Slots<T>`. A type with a pointer of its own under
another name is refused: `Rc`, whose field is a `NonNull`.

**The error names four**, and its end goes by what is kept and not by the mark, since a word keeps too:

```
error: refuses_keep_pointer::LAST::SLOT: unsupported MIR: the type of what is kept holds a pointer that isn't a
`Box`'s, a `Vec`'s, a `BoxSlice`'s or a `BTreeMap`'s, in `core::slice::RefSlice` in `core::option::Option` in
`os::thread_local::ThreadLocal`: an upgrade keeps the heap, and not a constant, a function or a static that isn't
kept
```

**A kept thread local of `access::thread_local!`.** Its type is `os::thread_local::ThreadLocal<T>`, which has
four raw pointers of its own: the node's link, its destructor, its address, and the place of a value that is
lent. The check does not look at them and goes on in `T`. The link and the lent place are not followed after an
upgrade, as said above. The destructor is an index of a function of the module before, and is called only when
the thread ends.

**`persist` did not change.** It implements `Persist` for `Box` and `Vec`. It can't for `BTreeMap`: a crate that
has `std` among its crates gives that to every crate that uses it, and the canisters of steps 3 to 5 have none.
So a canister says `unsafe impl Persist` of its own type that has a map, in a static with the mark: `till::Tally`.
The rule of step 5, that `OWNERS` and the `impl`s of `persist` say the same, becomes: `persist` implements
`Persist` for no type that holds a pointer but an owner of the list.

## A canister checks for its state after an upgrade

**What the tool can't know.** The guard of a kept module refuses a new memory. The start function refuses a
memory that has a kept static that the module neither has nor drops, or has with another type. Neither can tell
whose memory it is. `counter_kept` keeps nothing: the record of its memory has no entry. So any kept module
takes that memory with `keep`, and each of its kept statics starts with its first value. Step 3 has the like as
a case: `counter_kept` takes the memory of `journal_heap_kept`, which has the heap's statics alone, and gives it
back.

**What it gave.** The trial's ledger without a hook took the memory of `counter_kept`. Its state was `None`, and
every method was rejected with `the ledger is not initialized`. `canister_init` does not run at an upgrade, so
such a canister stays without a state until it is reinstalled. Nothing was lost, but an upgrade was taken that
should have been refused.

**The tool can't refuse it.** A module that keeps a static that the memory has not is the usual way to a new
kept static: version two of `till` comes to a memory of version one with `UPGRADES`, which starts at 0. The tool
does not know which static a canister can't go on without.

**So the canister says it**, in its own `canister_post_upgrade`: it traps when its state is not there. The guard
calls the hook after its own check, the trap makes the system refuse the upgrade, and the canister before stays
with its module and its memory. `till` has it in all six versions:

```rust
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    if !open() {
        ic0::trap(b"post_upgrade: the memory has no till; install the till instead");
    }
}
```

**The hook also catches a build that forgets the word.** Version five of `till` is version one in a module
without `--keep`. Installed new, it is a till whose state is not kept. Its hook refuses the upgrade to itself,
which would start from no state, and the upgrade to version one, whose state the memory has not. Such a till
can't be upgraded at all, and loses nothing.

## What the ledger needs

The ledger's crates are on the branch `wasm-backend-icrc1-proved`, and they are another session's files. This
section is the recipe for the ledger's change, for the session that writes it: what I changed in a trial, what
ran, and what differs when the state is in the entry file.

**The trial** is on a branch that is not on GitHub: the ledger's branch at e99a80116, which has step 5, with
this step merged in, which gave no conflict. On top of it the trial changed the build file and the entry file,
and no file of a proved crate, no contract and no proof. The ledger's branch has moved on since, to 7f1eafa0b;
the trial was not run again there.

**1. The build file.** Each `canister_module` of the ledger in `canisters/BUILD.bazel` gets two lines:

```
    kept = True,
    keeps = ["ledger_canister::STATE::SLOT"],
```

The trial has them on new targets beside the ledger's own, so that the cases have a ledger without `--kept` too:

```
[
    canister_module(
        name = name + "_kept" + suffix + "_wasm",
        canister = ":" + name,
        kept = True,
        keeps = ["ledger_canister::STATE::SLOT"],
        optimized = optimized,
    )
    for name in ["icrc1_ledger", "icrc1_ledger_two"]
    for (suffix, optimized) in [("", True), ("_plain", False)]
]

canister_module(
    name = "icrc1_ledger_two_unkept_wasm",
    canister = ":icrc1_ledger_two",
    kept = True,
)
```

`icrc1_ledger_two` is a copy of the entry file with one more method, for an upgrade to another module:

```rust
#[unsafe(export_name = "canister_query_version")]
pub extern "C" fn version() {
    ic0::reply(b"two");
}
```

**2. `canister_pre_upgrade` goes**, with its comment. It is the hook of the module that is replaced, and it traps
today, so no upgrade of an installed ledger gets as far as the new module.

**3. `canister_post_upgrade` refuses a memory without a ledger's state**, where it refuses every memory today.
The reason is under
[A canister checks for its state after an upgrade](#a-canister-checks-for-its-state-after-an-upgrade). The
trial's hook asks the proved part for the token's name with the Candid message of no values, which replies only
if there is a state:

```rust
/// Runs on the incoming module, after the kept module's guard has taken the memory. `canister_init` doesn't run at
/// an upgrade, so a memory that has no ledger's state would give a ledger that answers nothing: the memory of
/// another kept canister is such a one. It asks the proved part for the token's name with the Candid message of no
/// values, which replies only if there is a state, and traps if it doesn't, so that the upgrade is refused.
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    let message = [0x44u8, 0x49, 0x44, 0x4c, 0, 0];
    let mut bytes = Vec::new();
    let mut i = 0;
    while i < 6 {
        if let Some(byte) = message.get(i) {
            bytes.push(*byte);
        }
        i += 1;
    }
    match ledger_canister::icrc1_name(bytes) {
        Answer::Reply(_) => {}
        _ => ic0::trap(b"post_upgrade: the memory has no ledger's state; install the ledger instead"),
    }
}
```

**What the dump says** of the trial's ledger, `dump-canister --kept --keep ledger_canister::STATE::SLOT`:

```
kept: thread local ledger_canister::STATE::SLOT, 72 bytes, aligned to 8, slot 15 at 1114232, by the command's word
kept: type of ledger_canister::STATE::SLOT, fingerprint f3665ab5d719e523
kept:   t0 = os::thread_local::ThreadLocal<t1>, 72 bytes, aligned to 8: (t32 at 0)
kept:   t1 = core::option::Option<t2>, 8 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t2 at 0)
kept:   t2 = alloc::boxed::Box<t3, t5, impl>, 8 bytes, aligned to 8: (NonNull at 0, t5 at 8)
kept:   t3 = ledger_shell::Token, 304 bytes, aligned to 8: (t4 at 0, t4 at 24, U64 at 48, t4 at 56, t7 at 80, t8 at 104)
```

The type has 38 lines, and all four owners are in it: a `Box`, three `Vec`s, two maps with their blocks, and a
boxed slice with its slots. The module keeps 16 statics and thread locals, 15 of the heap and the state.

**4. The cases.** 67 cases ran in each of the four builds, on PocketIC 15.0.0, all as expected. `counter_kept` and
`upgrade_mark` are canisters of this folder. `icrc1_ledger_kept` and `icrc1_ledger_two_kept` are the two ledgers
with both lines, `icrc1_ledger_two_unkept` has `kept = True` alone, and `icrc1_ledger` is the ledger in a module
without `--kept`, with the new hook. `INIT` stands for the argument of the three installs, which is the one of
the ledger's own cases:

```
(record { token_name = "Test Token"; token_symbol = "TT"; decimals = 8 : nat8; transfer_fee = 10 : nat; minting_account = record { owner = principal "z6277-2iq" }; initial_balances = vec { record { record { owner = principal "uuc56-gyb" }; 1000 : nat } } })
```

The principals are those of the ledger's own cases: `uuc56-gyb`, `hqgi5-iic` and `jmf34-nyd` have accounts, and
`z6277-2iq` is the minting account.

```
install L icrc1_ledger_kept INIT
query L icrc1_total_supply () reply (1000 : nat)
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 100 : nat }) reply (variant { Ok = 1 : nat })
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $START }) reply (variant { Ok = 2 : nat })
query L icrc1_balance_of (record { owner = principal "uuc56-gyb" }) reply (879 : nat)
query L icrc1_balance_of (record { owner = principal "hqgi5-iic" }) reply (101 : nat)
query L icrc1_total_supply () reply (980 : nat)
# An upgrade to the same module: the token's values, the balances, the supply, the count of the transactions and
# the recent transfers are what they were.
upgrade L icrc1_ledger_kept - keep
status L module icrc1_ledger_kept
query L icrc1_name () reply ("Test Token")
query L icrc1_symbol () reply ("TT")
query L icrc1_decimals () reply (8 : nat8)
query L icrc1_fee () reply (10 : nat)
query L icrc1_minting_account () reply (opt record { owner = principal "z6277-2iq"; subaccount = null : opt blob })
query L icrc1_balance_of (record { owner = principal "uuc56-gyb" }) reply (879 : nat)
query L icrc1_balance_of (record { owner = principal "hqgi5-iic" }) reply (101 : nat)
query L icrc1_total_supply () reply (980 : nat)
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $START }) reply (variant { Err = variant { Duplicate = record { duplicate_of = 2 : nat } } })
update@hqgi5-iic L icrc1_transfer (record { to = record { owner = principal "uuc56-gyb" }; amount = 50 : nat }) reply (variant { Ok = 3 : nat })
query L icrc1_balance_of (record { owner = principal "hqgi5-iic" }) reply (41 : nat)
query L icrc1_balance_of (record { owner = principal "uuc56-gyb" }) reply (929 : nat)
update@z6277-2iq L icrc1_transfer (record { to = record { owner = principal "jmf34-nyd" }; amount = 500 : nat }) reply (variant { Ok = 4 : nat })
query L icrc1_total_supply () reply (1470 : nat)
# An upgrade to a ledger with one more method.
query L version - reject 5 *
upgrade L icrc1_ledger_two_kept - keep
status L module icrc1_ledger_two_kept
query L version - reply 74776f
query L icrc1_balance_of (record { owner = principal "jmf34-nyd" }) reply (500 : nat)
query L icrc1_balance_of (record { owner = principal "uuc56-gyb" }) reply (929 : nat)
query L icrc1_total_supply () reply (1470 : nat)
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $START }) reply (variant { Err = variant { Duplicate = record { duplicate_of = 2 : nat } } })
update@jmf34-nyd L icrc1_transfer (record { to = record { owner = principal "z6277-2iq" }; amount = 50 : nat; fee = opt (0 : nat) }) reply (variant { Ok = 5 : nat })
query L icrc1_total_supply () reply (1420 : nat)
# A day and two minutes later the recent transfer is out of the window, in the map that the upgrades kept.
advance 86520
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $START }) reply (variant { Err = variant { TooOld } })
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $NOW }) reply (variant { Ok = 6 : nat })
# Back to the first module.
upgrade L icrc1_ledger_kept - keep
query L version - reject 5 *
update@uuc56-gyb L icrc1_transfer (record { to = record { owner = principal "hqgi5-iic" }; amount = 1 : nat; created_at_time = opt $NOW }) reply (variant { Err = variant { Duplicate = record { duplicate_of = 6 : nat } } })
query L icrc1_balance_of (record { owner = principal "uuc56-gyb" }) reply (918 : nat)
query L icrc1_balance_of (record { owner = principal "hqgi5-iic" }) reply (42 : nat)
query L icrc1_balance_of (record { owner = principal "jmf34-nyd" }) reply (450 : nat)
query L icrc1_total_supply () reply (1410 : nat)
# What is refused, and the ledger keeps its module and its state: a module whose command lacks the word, an upgrade
# that replaces the memory, and an upgrade without an option.
upgrade L icrc1_ledger_two_unkept - keep refused kept: the memory has a static that this module neither has nor drops: ledger_canister::STATE::SLOT
upgrade L icrc1_ledger_kept - replace refused kept: an upgrade to this module has to keep the memory of a kept module
upgrade L icrc1_ledger_kept - refused Missing upgrade option
upgrade L counter_kept - keep refused kept: the memory has a static that this module neither has nor drops: ledger_canister::STATE::SLOT
status L module icrc1_ledger_kept
query L icrc1_total_supply () reply (1410 : nat)
update@hqgi5-iic L icrc1_transfer (record { to = record { owner = principal "uuc56-gyb" }; amount = 2 : nat }) reply (variant { Ok = 7 : nat })
query L icrc1_balance_of (record { owner = principal "hqgi5-iic" }) reply (30 : nat)
# A ledger that was never installed: an upgrade of another canister to the kept ledger is refused by the guard.
install lm upgrade_mark -
upgrade lm icrc1_ledger_kept - keep refused *
upgrade lm icrc1_ledger_kept - replace refused kept: an upgrade to this module has to keep the memory of a kept module
status lm module upgrade_mark
# Another kept canister: the guard takes its memory, which has nothing that the ledger neither has nor drops. The
# ledger's own hook refuses it, since the memory has no ledger's state, and the canister keeps its module.
install c counter_kept 0a00000000000000
update c inc - reply 0b00000000000000
upgrade c icrc1_ledger_kept - keep refused post_upgrade: the memory has no ledger's state; install the ledger instead
status c module counter_kept
# A ledger in a kept module whose command lacks the word: its state is not kept, so its hook refuses the upgrade
# to itself, and the ledger runs on.
install n icrc1_ledger_two_unkept INIT
upgrade n icrc1_ledger_two_unkept - keep refused post_upgrade: the memory has no ledger's state; install the ledger instead
upgrade n icrc1_ledger_kept - keep refused post_upgrade: the memory has no ledger's state; install the ledger instead
query n icrc1_total_supply () reply (1000 : nat)
# A ledger in a module without --kept: an upgrade replaces the memory, and the hook refuses it.
install u icrc1_ledger INIT
upgrade u icrc1_ledger - refused post_upgrade: the memory has no ledger's state; install the ledger instead
upgrade u icrc1_ledger_kept - replace refused kept: an upgrade to this module has to keep the memory of a kept module
query u icrc1_total_supply () reply (1000 : nat)
```

| Cases | What they show |
|---|---|
| An install, two transfers, one with a time; then an upgrade to the same module | The name, the symbol, the decimals, the fee, the minting account, both balances and the supply are what they were. The transfer with the time is a duplicate of transaction 2, and the next transfer is transaction 3 |
| An upgrade to the ledger with one more method | Taken. The balances and the supply are kept, the duplicate is still one, and a burn goes on at transaction 5 |
| A day and two minutes later | The transfer with the time is too old: the map of the recent transfers, which the upgrades kept, is cut from its front |
| Back to the first module | Taken, and the state is kept |
| To a ledger in a kept module whose command lacks the word | Refused by the start function, with the name of the state |
| The same module with `replace`, and without an option; `counter_kept` | Refused, each. After the four refusals the ledger runs its module with its state |
| A canister that is no kept module, to the kept ledger | Refused by the guard, with `keep` and with `replace`: `kept: an upgrade to this module has to keep the memory of a kept module` |
| `counter_kept` to the kept ledger | Refused by the ledger's hook |
| A ledger in a kept module without the word, to itself and to the kept ledger | Refused by the hook, both. The ledger runs on with its state |
| A ledger in a module without `--kept`, to itself | Refused by the hook. To the kept ledger with `replace`: refused by the guard |

**Sizes** of the trial's ledger: 182,851 bytes in the release build as a kept module, and 177,493 without
`--kept`. Without `wasm-opt` the kept module is the smaller one, 329,976 bytes against 441,105: the other has the
heap's statics in its data segment, zeros and all, and the kept module's segment is 4,121 bytes.

**What the trial did not do**, and what the ledger's change has to touch beside the two files:

- The ledger branch's own checks were not run with the change. Three of its cases expect today's traps by their
  texts, and `check.sh` has the ledger in its list of the modules without `--kept`. The build file has two more
  modules of the ledger, of `icrc1_ledger.unproved_core`, which would take the same two lines.
- The words on upgrades in the ledger's files: the head of `icrc1_ledger.rt`, the comment of `NOT_READY` in
  `ledger_canister/src/lib.rt`, which says that no upgrade to the module succeeds, the section "Both upgrade
  hooks trap" of `ledger_core/NOTES.md`, and `NOTES-deploy.md`.
- A ledger that runs today's module can't become a kept one with its state. Its `canister_pre_upgrade` traps,
  and the kept module's guard refuses a memory that no kept module made. The first kept ledger is installed
  new or by a reinstall. I did not run that pair.
- The proofs of the ledger's crates were not built in the trial. No file of theirs changed.
- The instruction counts of a transfer in the kept module were not measured. A kept static's address is loaded
  from its slot, as the README says of every kept module.

**With the state in the entry file.** The session that has the ledger's files reports a ledger, not on GitHub
when this was written, whose proved functions take the state as a parameter, and whose stored state is a plain
static of the entry file: `static STATE: ic0::State<Option<ledger_shell::Token>>` in the crate `icrc1_ledger`. I
have not seen it. By this step's rules the recipe changes in these points:

| Point | With the state in `ledger_canister` (the trial) | With the state in the entry file |
|---|---|---|
| The word | `keeps = ["ledger_canister::STATE::SLOT"]` | `keeps = ["icrc1_ledger::STATE"]` |
| The dump's line | `kept: thread local ledger_canister::STATE::SLOT, 72 bytes, ...` | `kept: static icrc1_ledger::STATE, ...`, with the size of the cell and the token |
| The type's lines | `ThreadLocal`, `Option`, `Box`, `Token` | `ic0::State`, the cell, `Option`, `Token`: no thread local and no `Box`. The token's own bytes are then in the kept area, and what it owns on the heap |
| The hook | The call of `icrc1_name` above | One line: a trap if the static holds `None` |
| The two refusals that name the state | `...: ledger_canister::STATE::SLOT` | `...: icrc1_ledger::STATE` |
| The crate's rule | | `const_eval = True`, if the static's first value needs it, as `till` and `counter` have it |
| A second version for the cases | A crate of any name, since the state's name is `ledger_canister`'s | The crate `icrc1_ledger` again: a static's name starts with its crate's. The build takes a crate's name from the target's name up to a dot, as for `icrc1_ledger.unproved_core`; or the version has a folder of its own, as those of `till` |

Version six of `till` is that form with a `Box`: [Tests](#tests). I tried the form without the `Box` by hand,
on a copy of version six that is not in the tree, with `static STATE: State<Option<Till>>`:

```
kept: static till::STATE, 152 bytes, aligned to 8, slot 12 at 1114208, by the command's word
kept: type of till::STATE, fingerprint c07fd025a59b8f50
kept:   t0 = ic0::State<t1>, 152 bytes, aligned to 8: (t27 at 0)
kept:   t1 = core::option::Option<t2>, 144 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t2 at 0)
kept:   t2 = till::Till, 144 bytes, aligned to 8: (t3 at 0, t6 at 24, t16 at 80, U64 at 136)
```

24 cases on the default path, all as expected: the state, with 1,001 amounts and the notes, is kept over an
upgrade and the maps are searched and grown after it; version six and the copy refuse each other's memory, with
`kept: a static of the memory has another size or alignment in this module: till::STATE`; and the copy's hook
refuses the memory of `counter_kept`.

The name has to be settled before the first kept ledger is installed: a static of another name is another
static, and a later module that renames it is refused. So is a later module that puts the state into a `Box` or
takes it out of one, as the copy shows.

## What changed

| File | What |
|---|---|
| [`src/kept.rt`](src/kept.rt) | `LIST`, the name of the library's list, and `is_list`. `LOCAL`, the name of the library's type of a thread local. `Words`, the names after `--drop` and after `--keep`, and `words`, which checks them. `Extra` has both |
| [`src/main.rt`](src/main.rt) | `--keep NAME` among the words after `--kept`, and the usage's line |
| [`src/statics.rt`](src/statics.rt) | `is_kept` takes the names of the word, and does not keep the list. The error for a name after `--keep` that the module has not. The end of the pointer check's error |
| [`src/types.rt`](src/types.rt) | `OWNERS` has four names, and `OWNED` is how the error says them. `holds_pointer` passes over the own fields of the library's type of a thread local |
| [`src/dump.rt`](src/dump.rt) | `, by the command's word` in the line of what the word keeps |
| [`src/canister.rt`](src/canister.rt), [`src/lower.rt`](src/lower.rt) | They pass the words on |
| [`defs.bzl`](defs.bzl) | `keeps`, on `canister_module` and on the rule of a refusal's test |
| `canisters/visits/`, `canisters/till/` | New, in two and in six versions |
| `canisters/refuses_keep_pointer.rt`, `canisters/refuses_kept_map.rt` | New |
| `canisters/cases.txt`, `canisters/check.sh`, the `BUILD.bazel` files | The cases and checks under [Tests](#tests). In `canisters/BUILD.bazel` the five refusals of step 5 for a pointer have the error's new words |
| [`README.md`](README.md) | The section on kept modules, and the tests |

Not changed: the encoder, the page runtime and the kept runtime, `canisters/ic0.rt`, `canisters/persist.rt`, the
runner, `kept_peek.wat`, and the source of every canister of the steps before.

In the seven files of `src/` the step adds 149 lines and takes 56 away. They are in the proved crate
`mir_to_wasm_proved`: the build with its proofs passes, and the step changes no contract, no proof and no file
of the proof. It adds no method to the encoder's `Code` and no call of one.

## Tests

`canisters/check.sh` builds 40 kept modules, nine more than in step 5: `counter_keep`, the two versions of
`visits` and the six of `till`. The section of the kept modules in `cases.txt` has 576 cases, 116 more.

**`visits`** has a kept count of the calls, a static with the mark, and two thread locals of
`access::thread_local!` that are not kept: how many calls this module answered, and the argument of the call
before. Version two has one more static, so the two are at other addresses.

| Case | What it shows |
|---|---|
| Two calls, an upgrade to the same module, two calls | The count goes on at 3, and the two thread locals start anew. On the tool of step 5 both calls are rejected |
| To version two, two calls | The same, at 5. On the tool of step 5 both trap |
| Back to version one, a call | The same, at 7 |

**`counter_keep`** is the crate `counter`, whose source has no mark, in a module whose command has
`--keep counter::COUNT`. The count is kept over an upgrade. `counter_kept`, the same crate without the word, is
then refused on that memory: it neither has the kept static nor drops it.

**`till`** has its state as the ledger has its own: `thread_local! { static STATE: Option<Box<Till>> = None; }`,
taken out of the thread local for a call and put back. `Till` has a text in a `Vec`, a map from four bytes to a
number, a map from a boxed slice to a pair of numbers, and a number. A static with the mark, `TALLY`, has a map
too. `CALLS` is a thread local of `access::thread_local!` that no word keeps.

| Case | What it shows |
|---|---|
| An install, 1,001 amounts, three notes of which two are the same; then to the same module | The owner, both maps and the tally are what they were: `sum` walks 1,001 keys in more than one node. `CALLS` is 0 |
| After it, a note that the till has and a new one | The first gets the number that it had, the new one the next: the kept maps are searched and grown |
| To version five, which is version one without the word | Refused, with `till::STATE::SLOT`: the memory has a static that the module neither has nor drops |
| To version three, whose amounts are `u32` | Refused for the type of `till::STATE::SLOT`. The difference is behind the map's pointer |
| To version two, which keeps one more thread local, `UPGRADES`, and has 64 bytes more in the module area | Taken. `canister_post_upgrade` is the first to use `UPGRADES`, and it is 1; after the next upgrade it is 2. The state is kept, and the bytes of the module area are zeros after each upgrade |
| Two to one | Refused, with `till::UPGRADES::SLOT` |
| To version four, which drops `UPGRADES`, a thread local that was used, and keeps a new one, `MOVES` | Taken, and the state is kept |
| Four to two | Refused, with `till::MOVES::SLOT` |

**Version six of `till`** has the state in a plain static with a cell, and no thread local for it:
`static STATE: State<Option<Box<Till>>> = State::new(None);`, in a module with `--keep till::STATE`. The static has
no mark, and the crate says `Persist` of nothing for it. It is the form for a state in a file that is not proved.

| Case | What it shows |
|---|---|
| An install, 1,001 amounts, three notes; then to the same module | As for version one: the owner, both maps and the tally are kept, and `CALLS` is 0 |
| After it, a note that the till has and a new one | The kept maps are searched and grown |
| Six to one, and one to six | Refused, with `till::STATE` and with `till::STATE::SLOT`: a static of another name is another static |

**`till`'s own hook**, [above](#a-canister-checks-for-its-state-after-an-upgrade):

| Case | What it shows |
|---|---|
| `counter_kept` at 11, to version one and to version six | Refused by the hook, both: `post_upgrade: the memory has no till; install the till instead`. The counter stays, and counts to 12 |
| Version five, installed new, with an amount; to itself and to version one | Refused by the hook, both. It stays version five, with its owner and the amount |
| Every upgrade of the cases above that is taken | The hook ran and found the till. In version two it then counts the upgrade |

**The dumps.** `check.sh` has three new checks, and `ok dump (NAME, the types of the kept statics)` for each of
the 38 kept modules that keep a static.

| Check | What it asks |
|---|---|
| `ok dump (the list of thread locals is kept by no module)` | No kept module has a line `kept: thread local os::thread_local::REGISTERED`. Each version of `visits` and of `till` has the list in the module area, as eight zeros |
| `ok dump (what the command's word keeps)` | `counter_keep` keeps `counter::COUNT` and nothing else, with `, by the command's word` in its line. Versions one to four of `till` keep `till::STATE::SLOT` by the word, and version five has it in the module area. Two keeps `UPGRADES` by the word; four drops that name and keeps `MOVES`. Six keeps the static `till::STATE`, 16 bytes, by the word, and has no `till::STATE::SLOT`. `TALLY` is kept in all six without those words in its line, and `CALLS` in none |
| `ok dump (till, the type of a kept thread local and its versions)` | Seven lines of the state's type in version one, and that it has 34. Versions one, two and four have one fingerprint for the state, three has another, and its block of amounts names `U32`. Six has the struct `till::Till` in the lines of `till::STATE`, under a fingerprint of its own. `TALLY` has one fingerprint in all six. The plain path has the lines of the default path |

**The words.** `ok words (--keep without a name)`: `--keep third.wasm` is refused with `not the name of a static`,
writes no file and leaves the MIR files as they are: a `--keep` takes the word after it for the name.
`ok words (--keep without --kept)`: the tool takes `--keep` for the module's file and the name for a MIR file, as
it does with `--drop`, and says `error: can't read counter::COUNT`.

**The parts of a kept module after `wasm-opt`.** `ok kept parts (NAME, BUILD)` asked for one passive data segment
in each of the four builds. `wasm-opt` cuts the segment of `till` in two, in the release build and in the plain
build after `wasm-opt`: the module area starts and ends with zeros, the slots and the thread locals that are not
kept, and its pass that packs memory puts `memory.fill` for them. The start function then fills, copies the
middle from the first segment and fills again, and the second segment is the one byte that is not zero of the
first value of the heap's `heap::shared::SHARED`. Both are passive, so the system still writes nothing into the
memory when it installs the module. The check now asks for one segment before `wasm-opt`, and after it for one
or more that are all passive. The first run of this step's checks failed ten lines there, the five versions
that `till` then had in two builds, and none after the change. The cases run those modules in all four builds.

**Refusals.** `bazel test` has ten more tests, five crates or commands on both paths:

| Test | The command | The tool's line |
|---|---|---|
| `refuses_keep_missing` | `counter` with `--keep counter::NONE` | `error: --keep counter::NONE: the module has no static or thread local of this name` |
| `refuses_keep_library` | `counter` with `--keep os::thread_local::REGISTERED` | `error: --keep os::thread_local::REGISTERED: a static of the library is kept or not by the tool's rule, and not by a word` |
| `refuses_keep_dropped` | `counter` with `--drop counter::COUNT --keep counter::COUNT` | `error: --keep counter::COUNT: the command drops this name too` |
| `refuses_keep_pointer` | A crate with `thread_local! { static LAST: Option<&'static [u8]> = None; }`, and `--keep refuses_keep_pointer::LAST::SLOT` | The line under [The pointer check](#the-pointer-check) |
| `refuses_kept_map` | A crate with a kept static that has a `BTreeMap<u64, BoxSlice<&'static str>>`, and `--kept` | The line below |

```
error: refuses_kept_map::NAMES: unsupported MIR: the type of what is kept holds a pointer that isn't a `Box`'s, a
`Vec`'s, a `BoxSlice`'s or a `BTreeMap`'s, in `core::slice::RefSlice` in `core::str::RefStr` behind
`alloc::vec::block::Slots` in `alloc::boxed::slice::BoxSlice` behind `std::collections::btree_map::block::Block` in
`std::collections::btree_map::row::Row` in `std::collections::btree_map::node::Node` in
`std::collections::btree_map::raw::RawMap` in `std::collections::btree_map::sorted::Sorted` in
`std::collections::btree_map::BTreeMap` in `core::option::Option` in `refuses_kept_map::Names` in
`core::cell::UnsafeCell` in `core::cell::ref_cell::RefCell` in `ic0::State` in `persist::Kept`: an upgrade keeps
the heap, and not a constant, a function or a static that isn't kept
```

It is one line; it is wrapped here. `refuses_kept_map` is the test that the check goes on behind the two new
owners: a borrowed text behind a boxed slice behind a map's block is found, and the line names both after
`behind`. The five refusals of step 5 for a pointer pass with the error's new words. The owners that the check
lets through, all four, are in `till`, whose modules are built.

## The new checks fail where they should

**On the tool as it was.** The tool's sources of the base, 54a5fbe7b, with this step's canisters, cases and
checks, on the default path and PocketIC 15.0.0:

| What | This step's tool | The tool as it was |
|---|---|---|
| Kept modules that build | 40 of 40 | 33. `counter_keep` and versions one to four and six of `till` are not built: the tool takes `--keep` for the module's file, `error: can't read till::STATE::SLOT`. Version five is refused for the map in `TALLY` |
| Cases of the kept modules | 576 ok | 472 ok, 104 failed. Five are of `visits`: the fault, with the texts under [The fault of steps 3 to 5](#the-fault-of-steps-3-to-5). 99 are of canisters whose module is not there: 8 of `counter_keep` and 91 of `till` |
| Checks of the dumps | 46 ok | 36 ok. The three new checks fail, and the types' check for the seven modules that are not built |
| Lines of the refusals | 26 of 26 | 15 of 26. The five of `--keep` and `refuses_kept_map` fail, and the five of step 5 for a pointer, whose line has other words now |

**`till` as it was before its hook**, on this step's tool, by hand, with the 13 cases of the hook: 4 ok, 9 failed.

| Case | With the hook | Without it |
|---|---|---|
| `counter_kept` to version one | Refused | Taken. The canister is a till without a state, and the counter is gone: `Canister has no update method 'inc'` |
| Version five, which does not keep its state, to itself and then to version one | Refused, both | Taken, both. The state is lost: `owner` traps with `the till is not open` |

The second row is what a command that forgets the word costs without the hook: a static that is not kept has
its first value after an upgrade, as step 4 says, and for a state that is its loss.

**Faults.** 17 faults, each one change of the tool's source, and for each the 40 kept modules on the default
path, the 576 cases, the 46 checks of the dumps and the 26 lines of the refusals. Before the pass and after it,
on the tool as it is: 40 of 40 modules, 576 cases ok, 46 checks ok, 26 of 26 lines. Every fault is caught:

| Fault | Modules built | Cases that fail | Dump checks that fail | Refusals that are right |
|---|---|---|---|---|
| The list of thread locals is kept again, as in steps 3 to 5 | 40 of 40 | 23 | 1 | 26 of 26 |
| No thread local of the library is kept | 40 of 40 | 4 | 4 | 26 of 26 |
| The word keeps nothing | 34 of 40 | 93 | 9 | 25 of 26 |
| One word keeps every static and thread local of the canister | 34 of 40 | 93 | 2 | 26 of 26 |
| `--keep` is read as `--drop` | 40 of 40 | 32 | 3 | 21 of 26 |
| Only the first `--keep` counts | 40 of 40 | 8 | 2 | 26 of 26 |
| A name that the module has not is taken | 40 of 40 | 0 | 0 | 25 of 26 |
| A name of the library is taken | 40 of 40 | 0 | 0 | 25 of 26 |
| A name that the command drops too is taken | 40 of 40 | 0 | 0 | 25 of 26 |
| A word without `::` is taken for a name | 40 of 40 | 0 | 0 | 24 of 26 |
| The dump does not say what the word keeps | 40 of 40 | 0 | 1 | 26 of 26 |
| The dump says it of every kept static | 40 of 40 | 0 | 4 | 26 of 26 |
| A map's block is no owner | 34 of 40 | 91 | 9 | 25 of 26 |
| A boxed slice's slots are no owner | 35 of 40 | 85 | 8 | 25 of 26 |
| The owner is the map's type, and not its block | 40 of 40 | 0 | 0 | 25 of 26 |
| The check looks at the own fields of the library's type of a thread local | 36 of 40 | 65 | 7 | 25 of 26 |
| The check does not go on in the type of a thread local's value | 40 of 40 | 0 | 0 | 25 of 26 |

A first pass ran before `till`'s version six, its hook and `refuses_kept_map` were there, with 39 modules, 540
cases and 25 lines. It caught 16 of the 17. "The owner is the map's type, and not its block" changed nothing
that a check saw: such a tool built every module and refused every crate that this one does, and it names
another place in its line. `refuses_kept_map` is the test for it, and its line has the place.

## What this step does not check

What step 5's notes list still holds. This step adds:

- **The order of a kept map.** A `BTreeMap<K, V>` is kept as its nodes are, in the order that `K`'s `Ord` gave in
  the module that put the keys in. A later module whose `Ord` for `K` orders them in another way gets a map
  that it searches wrongly. The fingerprint is of the layout and not of the code, as step 5 says of every
  kept value.
- **What an owner's pointer points to.** For a `Box` it is one value of the generic argument's type, and the
  lines say that type. For a `Vec`, a boxed slice and a map's block it is the library's arrangement of such
  values: the length and the room beside the pointer, a block's keys and values. The lines have the types and
  the owner's own fields, and not that arrangement. A library that arranges a block in another way under the
  same names and sizes is not seen. Rule R36 asks for a new format number when the allocators lay the heap out
  in another way; I propose the same for these four under [For `BACKEND.md`](#for-backendmd).
- **A kept node's stale words.** A kept thread local of `access::thread_local!` that was used has, after an
  upgrade, a link to where a node was and the index of its destructor in the module before. Nothing reads
  them on the Internet Computer, where a thread does not end. No test reads them either.
- **A thread local that is lent** when the module is replaced. A message that ends has given back what it
  lent, and an upgrade comes between messages, so I know no way to get there. The state is a number in the
  thread local's own bytes, and nothing checks it at an upgrade.
- **With the word, nothing asks `Persist`.** The tool's pointer check is the only check of the type. It lets a
  `String` through, which is a `Vec<u8>` inside, and any type of the canister's that owns its memory through the
  four owners. An address that is kept as a number is not seen, with the word as with the mark.
- **The library's other types.** `till` has a `Box`, a `Vec`, a boxed slice and a map in what it keeps. A
  `String`, a `BTreeSet` and a `VecDeque` are let through by the names of what they are made of, and an `Rc` is
  refused by its field, by the rule and without a test of their own.
- **`persist` and `OWNERS`.** Nothing compares the two. The rule is under
  [The pointer check](#the-pointer-check).
- **The old entry of the list.** A memory of step 5 keeps its entry `os::thread_local::REGISTERED`, 8 bytes and
  the entry. No word drops it: `--drop` refuses a name of the library.
- **A memory of step 5 under a module of this step** is not a check of the tree, which has one tool. I ran it
  by hand: [Same bytes](#same-bytes).
- **The segments after `wasm-opt`.** The check asks that each is passive, and not what the start function does
  with them. The cases run the modules of all four builds.
- **Whose memory it is.** The tool does not check it. `till` does, in its hook, and the canisters of the steps
  before do not: each takes another canister's kept memory if no name of that memory is in its way, as step 3
  says.
- **The ledger.** It is not in this branch. The trial is by hand, on a branch that is not on GitHub, with the
  state where the ledger's branch has it. The ledger with its state in the entry file was not tried; its form
  was, on a copy of `till`, by hand.
- **Not run:** `tests/machine.sh`, since the step changes neither `specs/Machine.antt` nor `tests/machine.py`;
  `vectors.sh` and `vectors-spec.sh`, which are Candid's.

## Same bytes

The step's base, `wasm-backend` at 54a5fbe7b, builds 293 files that are modules or dumps. This step's tree
builds 311.

| Files | Of them |
|---|---|
| 251 that are not the kept modules of a canister with the library's heap | 251 have the bytes that they had |
| 42 of 21 kept modules, on two paths | 42 have other bytes |
| 18 new | `counter_keep`, the two versions of `visits` and the six of `till`, on two paths |

**Rule R18's exception for this step: the kept modules of the canisters that have the library's heap.** They are
`journal_heap_kept`, ten modules of `keeper` (versions one to eight, `keeper_drops` and `keeper_eight_drops`) and
the ten of `shapes`. Each had the library's list among its kept thread locals, and has it in the module area
now: one slot, one descriptor and one name less in the tool's own data, and the start function looks for one
name less. The data segment of `keeper_one` is 2,154 bytes where it was 2,237. The 21 modules are 129 to 142
bytes smaller without `wasm-opt`, and 105 to 119 bytes in the release build:

| Module | Without `wasm-opt`, before and now | Release build, before and now |
|---|---|---|
| `journal_heap_kept` | 88,525 and 88,389 | 42,152 and 42,040 |
| `keeper_one` | 83,046 and 82,909 | 39,282 and 39,168 |
| `shapes_one` | 75,100 and 74,960 | 36,442 and 36,325 |

The ten other kept modules of steps 2 to 5 have their bytes: `counter_kept`, `hello_kept`, `keeper_idle`, the
five of `rooms` and the two of `locals`. None of them names the list.

**The dumps.** The tool's dumps of every program and canister without `--kept`, on both paths, are the same at
the base and at this step's tip: 226 dumps, 440,942 lines.

**A message costs what it cost, less two instructions once.** `fill_count` of `journal_heap` pushes 100,000 bytes
onto its log and replies the instructions of the message. On PocketIC 15.0.0, in one run:

| Build, and call | Without `--kept` | With `--kept`, step 5 | With `--kept`, this step |
|---|---|---|---|
| The release build, first call on a new canister | 4,889,301 | 4,889,637 | 4,889,635 |
| The release build, second call | 4,701,870 | 4,701,870 | 4,701,870 |
| The release build, ten bytes | 2,308 | 2,308 | 2,308 |
| No `wasm-opt`, first call | 8,009,520 | 8,009,672 | 8,009,670 |
| No `wasm-opt`, second call | 7,802,460 | 7,802,460 | 7,802,460 |
| No `wasm-opt`, ten bytes | 3,208 | 3,208 | 3,208 |

The first call is the one in which the heap's thread locals join the list, and the list's address is a constant
of the module now, where it was loaded from a slot. I take the two instructions to be that, and did not compare
the code of the two modules. Not measured: what an upgrade costs, as before, and the messages of `till` and of
the ledger.

**A memory of step 5 under a module of this step.** The record's format is 3 in both, and the rule of step 3
keeps the old entry of the list where it is. No check of the tree can show that, since the tree has one tool. I
ran it by hand, with the modules that the tool of the base writes and those of this step's tool, on the default
path, 48 lines of cases on PocketIC 15.0.0, all as expected:

| Canister | What ran |
|---|---|
| `shapes_one` | Two calls and an upgrade under the base's module; then this step's module, which has the pair, the list, the rows and the grid; a call, and this step's module again. Then back to the base's module, which takes the memory and goes on |
| `keeper_one` | Filled under the base's module; this step's `keeper_one` and then `keeper_two` have the count and the 800 bytes |
| `journal_heap_kept` | The heap of the base's module is allocated from under this step's, over two upgrades |
| `visits_one` | Under the base's module a call after an upgrade is rejected, the fault. An upgrade to this step's module is taken, and the calls answer: the count goes on, and the two thread locals start anew. So a canister that has the fault is mended by an upgrade |

## Checks at the tip

On the step's tree, built on `wasm-backend` at 54a5fbe7b. Every run is on PocketIC 15.0.0.

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...` | passes, and checks the typing, the contracts and the theorem of `mir_to_wasm_proved` |
| `bazel test //tools/wasm/...` | 353 pass: 343 that were there and 10 new. The tool's sources did not change after the run in which the 10 first ran, and the last run took all 353 from Bazel's cache |
| `tests/check.sh` | 397 ok, 0 failed, as before the step |
| `canisters/check.sh` | 4428 ok, 0 failed: 3860 at the base, and 568 more |
| The runner's unit tests | pass, within `canisters/check.sh`. The runner did not change |
| `canisters/measure.sh` | `ok measure`, status 0 |
| `tests/machine.sh`, `canisters/vectors.sh`, `canisters/vectors-spec.sh` | not run |

The 10 new tests are the five new refusals, on two paths each. The 568 more lines of `canisters/check.sh`: 116
more cases in each of four builds, `ok valid` for nine modules in each of four builds, 9 of determinism, 36 of
the kept parts, 9 of the kept statics by name, 9 of the types of the kept statics, the 3 new checks of the dumps
and the 2 of the words.

The base's counts are those of 4763e43ed, built and checked the same way before the step: the build with the
proofs, 343 tests, 397 and 3860 lines, and `ok measure`. 54a5fbe7b differs from it in two documents and was not
built.

The step was written on 4763e43ed and moved onto 54a5fbe7b, which changed no file that a check reads.

## For `BACKEND.md`

What the spec has to say after this step, for the planning session, which writes it.

1. **`--keep NAME`**, a word of `canister`, `canister-plain` and the two dumps of a canister, after `--kept` and
   in any order with `--drop NAME`: the usage is `[--kept [--drop NAME | --keep NAME]...]`. The kept module keeps
   the canister's static or thread local of that name without the mark. Its type gets the fingerprint and the
   pointer check of a marked one, and the record does not say which of the two kept it. The dump's line has
   `, by the command's word` after the slot's address. From Bazel: `keeps = [...]` of `canister_module`, which
   needs `kept = True`.
2. **Four new errors of the words**, each one line and no file written:
   `error: --keep NAME: the module has no static or thread local of this name`;
   `error: --keep NAME: a static of the library is kept or not by the tool's rule, and not by a word`;
   `error: --keep NAME: the command drops this name too`;
   `error: --keep NAME: not the name of a static, which is as the dump prints it`. A `--keep` takes the word
   after it for the name. Without `--kept` before it, it is no word of the command, as `--drop` is none: the
   tool takes it for the module's file and the name for a MIR file, `error: can't read NAME`.
3. **The list of the thread locals** that were used, `os::thread_local::REGISTERED`, is kept by no module. It is
   the one exception to "every writable static and thread local of the library is kept". It is in the module
   area, zeros after each upgrade. A memory that has an entry of that name keeps the entry, by the rule for a
   name of the library that the module does not name. The format's number stays 3.
4. **The fault** that this mends was in steps 3 to 5: a kept module whose canister has a thread local of
   `access::thread_local!` that is not kept failed after an upgrade, once the thread local was used. Step 5's
   notes have it under what nothing checks; that point is closed.
5. **A thread local of `access::thread_local!`** is named `CRATE::NAME::SLOT` and has the library's type
   `os::thread_local::ThreadLocal<T>`. It can't have the mark, which has to be the whole type; `--keep` keeps
   it. The pointer check passes over that type's own fields, four raw pointers, and goes on in `T`.
6. **The owners are four**: `alloc::boxed::Box`, `alloc::vec::Header`, `alloc::vec::block::Slots`, which is
   where a boxed slice has its pointer, and `std::collections::btree_map::block::Block`, where a `BTreeMap`'s
   node has its own. The rule for the list: a type is added only if its pointer points to memory of the heap
   that holds values of its generic arguments' types, in the library's own arrangement. And for `persist`: it
   implements `Persist` for no type that holds a pointer but an owner of the list. It has `Box` and `Vec`, as
   before.
7. **The error of the pointer check has other words.** It was ``a pointer that isn't a `Box`'s or a `Vec`'s,
   {place}: an upgrade keeps the heap, and not a constant, a function or a static without the mark``. It is
   ``a pointer that isn't a `Box`'s, a `Vec`'s, a `BoxSlice`'s or a `BTreeMap`'s, {place}: an upgrade keeps the
   heap, and not a constant, a function or a static that isn't kept``. The five refusals of step 5 for a
   pointer have the new words in their expected lines.
8. **A kept canister with `std`**: `till` is the first. With the word no `Persist` is asked, so a `String` in a
   thread local that the word keeps passes; with the mark it gets in only through a type of the canister's own
   that says `unsafe impl Persist`, as before.
9. **A kept module after `wasm-opt` can have more than one data segment.** The tool writes one passive segment.
   `wasm-opt` cuts it where the module area starts or ends with enough zeros and puts `memory.fill` for them:
   two segments for the six modules of `till`, in the release build and in the plain build after `wasm-opt`.
   Each is passive. The check of the kept parts asks for one segment before `wasm-opt` and for passive ones
   alone after it.
10. **Rule R18's exception**: 42 files, the 21 kept modules of canisters with the library's heap, on two paths.
    [Same bytes](#same-bytes) has the list and the sizes.
11. **Rule R32** holds: every kept module declares 64 pages and has the same areas, and the record did not
    change. **Rule R36**: I propose that it also names the library's arrangement of what a `Vec`, a boxed slice
    and a map's block point to, since no fingerprint has it.
12. **Rules R19 and R33**: the table of the system's functions and the encoder are not touched. The step adds no
    method to `Code` and no call of one. **Rule R3**: the seven changed files of `src/` are in the proved crate,
    and its build with the proofs passes with nothing done for the prover.
13. **New for the table of the canisters**: `visits` in two versions, `till` in six, the module `counter_keep`
    of the crate `counter`, and the crates `refuses_keep_pointer` and `refuses_kept_map`. New tests:
    `refuses_keep_missing`, `refuses_keep_library`, `refuses_keep_dropped`, `refuses_keep_pointer` and
    `refuses_kept_map`, on two paths each.
14. **Numbers that changed**: `journal_heap_kept` keeps fifteen statics and thread locals of the heap, where it
    kept sixteen, and is 4,977 bytes larger than `journal_heap` after `wasm-opt`, where it was 5,089. The sizes
    of the 21 modules are under [Same bytes](#same-bytes).
15. **The counts** at this step's tip are 353 tests, 397 lines of `tests/check.sh` and 4428 of
    `canisters/check.sh`. `cases.txt` has 964 cases, 576 of them in the section of the kept modules, and
    `check.sh` builds 40 kept modules.
16. **A canister's own check after an upgrade.** A kept module takes the memory of any kept module that has no
    kept static that it lacks, another canister's too, and the tool can't refuse that. A canister that can't go
    on without its state traps in its own `canister_post_upgrade` when the state is not there. `till` does, and
    the ledger's trial does. I propose it as a rule for every kept canister that has a state.
17. **What nothing checks** is under [What this step does not check](#what-this-step-does-not-check): the order
    of a kept map under another `Ord`, the library's arrangement behind an owner's pointer, a kept node's stale
    words, and that a memory of step 5 is taken, which I ran by hand.
18. **The ledger** is not changed by this step. [What the ledger needs](#what-the-ledger-needs) is the recipe
    for the session that has its files.
