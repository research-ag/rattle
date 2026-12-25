# Upgrades that keep state, step 7: stable memory

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade
([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md) to [`NOTES-upgrades-step-6.md`](NOTES-upgrades-step-6.md)).
Such a module takes a memory only as it is: nothing converts it. This step is the other route, for the state that
has to get to a module with another layout. Stable memory is a canister's second memory, which the system hands to
the next module at every upgrade, whatever the two modules are. The module that goes writes the state there, and
the module that comes reads it.

The step does five things.

- **Four rows** at the end of the table of the system API: `ic0_stable64_size`, `ic0_stable64_grow`,
  `ic0_stable64_write` and `ic0_stable64_read`.
- **Four helpers** on them in [`canisters/ic0.rt`](canisters/ic0.rt).
- **A save**, in the new crate [`canisters/stable.rt`](canisters/stable.rt): a head of 24 bytes and the canister's
  bytes, a `Writer` and a `Reader`.
- **`--restores`**, a word of the command after `--kept`: the module's guard does not refuse a new memory, and
  calls the canister's own `canister_post_upgrade` there too. Without it no kept module can be the end of a way
  through stable memory.
- **The canister [`vault`](canisters/vault/one/vault.rt)**, in six versions, with the cases: a save and a load
  between two modules without `--kept`, and the two upgrades from a kept module to a kept module with another
  layout.

```
install vm vault_three 6f776e
...
upgrade vm vault_five - keep refused kept: a static of the memory has another type in this module: vault::STATE
upgrade vm vault_five - replace refused vault: stable memory has no save
upgrade vm vault_four - keep
upgrade vm vault_five - replace
status vm module vault_five
```

## Where the step stands

The steps are listed in [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md). Steps 0 to 6 are in
`wasm-backend`. This step is built on `wasm-backend` at 2331adfb4, which has step 6 and step A12 of the
backend's proof, on a branch of its own, `wasm-backend-upgrades-step-7`.

It is the last step of the plan.

**Where the step differs from the plan:**

- **The word `--restores`, and with it a change of the guard.** The plan had the rows, the helpers, a writer and
  a reader, and 40 lines of the tool. But the guard of a kept module refuses every new memory. The way through
  stable memory would then end in a module without `--kept`, with no way back to a kept one but a reinstall,
  which loses the state. [`--restores`](#--restores) has what the word does and what it leaves to the canister.
- **A save is read once, and a kept canister that has its state makes a save none.** The plan had a magic
  number, a format's number and the state. While writing the cases I found that a save which nothing read is
  taken for the state by a later upgrade: [An old save](#an-old-save).
- **The writer and the reader are in a crate of their own**, `stable`, and not in `ic0.rt`, which stays the
  system's calls and what is next to them.
- **The tool has 73 lines more and 30 fewer**, in five files of `src/`, where the plan had 40. The library has
  272: 226 in `stable.rt` and 46 in `ic0.rt`. The plan had 250.
- **No module of the steps before has other bytes.** Rule R18 holds without an exception:
  [Same bytes](#same-bytes).
- **The record's format keeps the number 3.** The areas and the record are as they were.

## The four rows

| Symbol | Parameters | Result | What it does |
|---|---|---|---|
| `ic0_stable64_size` | none | `i64` | The size of the stable memory, in pages of 65,536 bytes |
| `ic0_stable64_grow` | `i64`, the pages to add | `i64` | Adds pages of zeros. Gives the size before, or -1 if the system gives no more |
| `ic0_stable64_write` | `i64 i64 i64`: the offset in stable memory, the address of the bytes, their count | none | Writes. Traps if the bytes would end after the stable memory's end |
| `ic0_stable64_read` | `i64 i64 i64`: the address to fill, the offset in stable memory, the count | none | Reads. Traps if the stable memory has fewer |

They are rows 11 to 14, after `ic0_time`. A module imports a row only if something calls it, in the table's
order, so a module that calls none of the four has the import section that it had.

The helpers in `ic0.rt`: `stable_size()`, `stable_grow(pages)`, which gives `false` for the system's -1,
`stable_write(offset, bytes)` and `stable_read(offset, buffer)`. The last two don't call the system for no
bytes. `STABLE_PAGE` is 65,536.

What PocketIC 15.0.0 showed, in the cases of `vault`:

- A canister starts with no stable memory: `stable_size()` is 0 after an install.
- A read that ends one byte after the stable memory's end traps with `stable memory out of bounds`, and the read
  of the last eight bytes passes.
- `stable_grow` for 2^40 pages gives `false`, and the size is as it was.
- The four are called in updates, in queries (`size` and `read`), in `canister_pre_upgrade` and in
  `canister_post_upgrade`. No case calls one in `canister_init`.

## A save

A save is a head of 24 bytes at the start of stable memory and the canister's bytes after it. A number is 8
bytes, low byte first.

| At | What |
|---|---|
| 0 | The eight bytes `ratlsave` |
| 8 | The canister's own number for the format of its bytes |
| 16 | The count of the bytes |
| 24 | The bytes |

What the bytes are is the canister's. The tool and the crate know nothing of the canister's types, so nothing
is derived: the canister writes each field and reads it back in the same order. A version that writes other
bytes gives them another number, and reads the numbers before it for as long as a canister may come from a
module that wrote them.

| Call | What it does |
|---|---|
| `Writer::new(format)` | Starts a save. A save that stable memory has is none from here on |
| `writer.bytes(..)`, `writer.number(..)` | Adds bytes, or a number. Stable memory grows as it is needed; the writer traps with `stable: the system gives no more stable memory` if it can't |
| `writer.finish()` | Writes what is buffered and then the head. Gives the count of the bytes. Without it there is no save |
| `Reader::open()` | The save, or `None` if stable memory has no pages or other first bytes. Traps with `stable: the save's count is more than the stable memory has` |
| `reader.format()`, `reader.left()` | The format's number, and how many bytes were not read yet |
| `reader.bytes(..)`, `reader.number()` | The next bytes, or the next number. Traps with `stable: the save ends before what is read from it` |
| `reader.finish()` | Traps with `stable: the save has bytes that were not read`. Then writes zeros over the save's first eight bytes |
| `saved()` | Whether stable memory starts with a save that was not read |
| `discard()` | Makes such a save none: zeros over its first eight bytes |

The writer and the reader each have a buffer of 4,096 bytes in their own bytes, and call the system once for
that many. They need no allocator, so a canister without a heap can save.

A trap undoes what its message did to stable memory too. So a `canister_pre_upgrade` that traps half way
leaves the stable memory as it was, and so does a `canister_post_upgrade` that traps on a save: the save is
still there for another module to read. That the head is written last and that `Writer::new` makes an old save
none are for a writer that is dropped without `finish` in a message that goes on: stable memory then has no
save, and not an old head before new bytes.

The crate takes the stable memory from its start. A canister that has other things in stable memory can't use
it as it is.

### An old save

A save is the state at the time when it was written. If it stays in stable memory after the state has moved
on, a later upgrade can take it for the state:

1. A kept module has a `canister_pre_upgrade` that saves. It runs before every upgrade of that module, also
   before one that keeps the memory.
2. After an upgrade with `keep` the canister has its state in the memory, and the save beside it. Messages
   change the state.
3. An upgrade with `replace` that skips `canister_pre_upgrade` comes to a new memory, finds the save and loads
   it. The canister runs on with the state of step 1, and nothing says so.

So a save is read once, and a kept canister that has its state after an upgrade calls `stable::discard()`.
Version four of `vault` does, and the upgrade of step 3 is refused, since stable memory has no save. One of
the faults of the fault pass takes that call out of version four: the upgrade of step 3 then passes
([The new checks fail where they should](#the-new-checks-fail-where-they-should)).

The save need not be the version's own. Version four saves before an upgrade with `keep` to version three or
to version six, which write no save, and the save is then beside their state. So all four kept versions of
`vault` make a save none. Versions three and six do since the review, which found that they did not
([After the review](#after-the-review)).

A version that knows nothing of saves does not do that: a module that was built before the canister had a
save. An upgrade with `keep` from a version that saves to such a module leaves the save where it is, and the
three steps above then go as they are written. The author sees to it that every version that is installed
after the first that saves knows of the save. No version of `vault` is such a module now, and no case has one.

The same holds for a save that an ordinary message wrote. `vault` has a method `save` for the cases; a
canister that is not a test has no reason for one.

## `--restores`

The export `canister_post_upgrade` of a kept module is a guard that the tool adds. Until this step it was the
same in every kept module: it traps if the start function found a new memory, with
`kept: an upgrade to this module has to keep the memory of a kept module`, and otherwise calls the canister's
own `canister_post_upgrade`, if there is one. An upgrade that did not keep the memory would lose the state
without a word, and the guard is what refuses it.

With `--restores` among the words after `--kept`, the guard has no test: it calls the canister's own
`canister_post_upgrade` after every upgrade, in a kept memory and in a new one. The two guards as the tool
writes them, from `vault_three` and `vault_five`:

```
;; vault_three, without the word
(func (;105;) (type 105)
  i64.const 1115624
  i64.load align=1
  i64.const 0
  i64.ne
  if
    i64.const 1115548
    i64.const 71
    call 0
    unreachable
  end
  call 8
)
;; vault_five, with --restores
(func (;122;) (type 122)
  call 11
)
```

A new memory is a memory in which every static has its first value. So the canister's function tells the two
apart by its state:

```rust
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    if STATE.with(|state| state.is_none()) {
        load();
    } else {
        stable::discard();
    }
}
```

`load` traps if stable memory has no save, and the system then refuses the upgrade. So the word moves the
refusal from the tool's guard to the canister's function: a canister whose function restores nothing and does
not trap runs on in a new memory without its state. The tool can't check that. It checks one thing: a canister
without a `canister_post_upgrade` can't have the word.

```
error: --restores: the canister has no canister_post_upgrade, which is what restores its state in a new memory
```

The dump says it in the line of the guard:

```
  export canister_post_upgrade = fn 112, the guard of a kept module, which calls fn 1 vault::post_upgrade, on a new memory too
```

The word changes nothing else. The start function, the record and the areas are the same, a module without the
word has the bytes that it had, and the word may come before the names of `--drop` and `--keep` or after them.
From Bazel it is `restores = True` of `canister_module`, which needs `kept = True`.

What an upgrade to a kept module does, with the word and without it:

| The module that goes | The upgrade | A kept module without the word | A kept module with `--restores` |
|---|---|---|---|
| A kept module | `keep` | The start function checks the memory, and the guard calls the canister's function | The same |
| A kept module | `replace` | The guard refuses it | The canister's function runs in a new memory: it loads a save or traps |
| A kept module | No word | The system refuses it: `Missing upgrade option: Enhanced orthogonal persistence requires the wasm_memory_persistence upgrade option` | The same |
| A module without `--kept` | No word, or `replace` | The guard refuses it | The canister's function runs in a new memory: it loads a save or traps |
| A module without `--kept` | `keep` | The start function refuses the memory, which has no record: `kept: the memory has no record and is not new` | The same |

The last row has one more case. The system hands the memory of the module without `--kept` to the kept module.
The start function takes a memory for new if it has 64 pages and zeros where the record's head goes, and a
module without `--kept` can have such a memory. The start function then writes the module area and a new
record, and gives every kept static room that is filled with zeros and then with its first bytes, as in a
memory that is new: what the old module left elsewhere is not read. Without the word the guard refuses the
upgrade after that. With the word the canister's function runs, as in a new memory. I saw the guard's refusal
for the ledger in step 6, and the start function's for `vault` here. No case of this step has such a memory
with the word.

The row of a kept module without a word I ran by hand for `vault_three` to `vault_five`, for `vault_three` to
itself and for `vault_five` to itself; the cases of the steps before have it for other modules.

## From a kept module to another layout

A kept module refuses a memory whose record has another format number than its own, and a memory with a kept
static of another type. For a type of the canister's own, step 5 has a way that stays in the memory: two
versions, of which the first has the old static and a new one and moves the value
([`NOTES-upgrades-step-5.md`](NOTES-upgrades-step-5.md)). That way does not help where the type that changed
is the library's, as a map's node or `ic0::State`, since the old version can't be built with the new library;
and it does not help for another format number. Then the state goes through stable memory, in two upgrades:

1. With `keep`, to a module that fits the memory as it is and has a `canister_pre_upgrade` that saves. It is
   built with the library that the installed module was built with, and with a tool whose kept modules have
   the same layout, which is the areas, the record's format and the runtime's crates, and that has the rows of
   stable memory. The tool that built the installed module need not be one: a tool of before this step refuses
   the imports. This step's tool builds every module of step 6 with the bytes that it had, so it is such a tool
   for a memory of step 6. For a memory of the record's formats 1 and 2, of steps 2 to 4, there is no such
   tool: the tools that fit those memories have no rows of stable memory, and a tool that has the rows refuses
   them, as step 5 decided. The kept modules of this folder's tests are the only ones of those formats that
   are known.
2. With `replace`, to the module with the new layout, whose command has `--restores`. The system runs the
   first module's `canister_pre_upgrade`, gives the second module a new memory, and that module's
   `canister_post_upgrade` loads the save.

`vault` does it with a state whose type differs between the versions:

| Version | Its module | Its state | Before an upgrade | After one |
|---|---|---|---|---|
| one | Without `--kept` | An amount for each key | Saves, format 1 | Loads format 1 |
| two | Without `--kept` | An amount and a stamp for each key | Saves, format 2 | Loads format 1 or 2 |
| three | Kept | As one | Nothing | Asks for the state, and makes a save none |
| four | Kept | As one | Saves, format 1 | Asks for the state, and makes the save none |
| five | Kept, with `--restores` | As two | Nothing | Loads format 1 or 2 if the memory has no state; makes a save none if it has |
| six | Kept | As one | Traps | Asks for the state, and makes a save none |

The kept modules keep the state by the command's word, `--keep vault::STATE`: it is a plain static of the type
`ic0::State<Option<Vault>>`, as the ledger's state is now.

Three to four with `keep` and four to five with `replace` are the two upgrades. Before them, five is refused
twice: in the memory of three, since the state has another type, and in a new memory, since three wrote no
save. After them, five is a kept module like any other: an upgrade with `keep` keeps the state. No way leads
back from five to four: four is refused in five's memory for the type, and in a new memory by its guard.

A version that is built to be left this way has the `canister_pre_upgrade` from the start, as version four
has it. A canister whose installed module has none needs the first upgrade, and for that a module of the same
layout: the same sources and library, a tool as in the first of the two upgrades, and one function more.

## What the author has to see to

Nothing of this is checked by the tool.

- **The module that comes reads what the module that goes wrote.** The format's number is the canister's word
  for it. `vault` reads each count before it reads that many entries, and compares it with the bytes that are
  left, so that a wrong count is a trap with a text and not a long loop.
- **`canister_pre_upgrade` runs in the module that goes.** A fault in it can't be mended by the module that
  comes. If it traps, the system refuses every upgrade that runs it. An upgrade can skip it, with
  `skip_pre_upgrade` among the flags of `install_code`. A kept module loses nothing by that, as version six
  shows. A module without `--kept` is then left with no save to load, and its `canister_post_upgrade` refuses
  the upgrade: the state stays where it is, in a module that can't be upgraded with it.
- **An old save**, as above.
- **One writer or one reader at a time.** The crate has one save, and a `Writer` or a `Reader` knows of no
  other one. Two writers that are open at once write over each other's bytes, and a reader that finishes makes
  the save none that is there then, also one that a writer finished after the reader opened its own.
- **An upgrade has the system's limit of instructions.** A save and a load take some for each entry:
  [What a save and a load cost](#what-a-save-and-a-load-cost).
- **The pages of a save stay the canister's** after the save was read. Stable memory does not get smaller.
- **With `--restores` the canister's function is what refuses a new memory.**

## What a save and a load cost

Whole messages of `vault`'s method `cost`, which saves, or loads, and replies the instruction counter. The
state has that many amounts. An amount is 16 bytes in format 1, which version one writes, and 24 in format 2,
which versions two and five write. PocketIC 15.0.0.

The release build:

| Amounts | Save, format 1 | Load, format 1 | Save, format 2 | Load, format 2 |
|---|---|---|---|---|
| 0 | 37,000 | 41,555 | 28,511 | 41,575 |
| 1,000 | 654,381 | 1,523,228 | 944,348 | 2,332,434 |
| 10,000 | 6,254,516 | 15,606,361 | 9,228,247 | 23,763,458 |
| 100,000 | 62,215,440 | 158,518,703 | 92,035,387 | 240,269,590 |
| 1,000,000 | 624,809,214 | 1,689,731,865 | 922,999,809 | 2,511,287,591 |

The default path without `wasm-opt`:

| Amounts | Save, format 1 | Load, format 1 | Save, format 2 | Load, format 2 |
|---|---|---|---|---|
| 0 | 39,559 | 45,614 | 31,415 | 45,632 |
| 1,000 | 1,143,051 | 3,003,023 | 1,663,693 | 4,162,408 |
| 10,000 | 11,142,673 | 30,467,148 | 16,420,837 | 42,438,170 |
| 100,000 | 111,076,856 | 308,353,272 | 163,938,697 | 428,625,395 |
| 1,000,000 | 1,115,536,471 | 3,245,489,052 | 1,644,232,170 | 4,454,464,889 |

On the release build that is 625 instructions for an amount of format 1 to save and about 1,600 to load, and
923 and about 2,400 for format 2. I did not measure which part of a load is the map's `insert`.

The numbers of format 2 are of version two, but for the rows of a million amounts, which are of version five,
since the upgrade to version two was refused there, as said below. Version five's other counts differ from
version two's by less than 0.1 percent.

**The rows of no amounts** are the least that a save and a load cost in that version. A save of version one
has about 8,500 instructions more there than a save of version two, on both builds, though the two write the
same 27 bytes after a head that differs in the format's number. By hand, on new canisters:

| The save | Version one, release | Version two, release | Version one, no `wasm-opt` | Version two, no `wasm-opt` |
|---|---|---|---|---|
| The first, which grows stable memory by a page | 37,000 | 28,489 | 39,559 | 31,058 |
| A second right after it, which finds a save | 37,286 | 28,775 | 40,224 | 31,723 |
| One after a load, which finds a page and no save | 37,022 | 28,511 | 39,916 | 31,415 |

So the first page of stable memory is not it: the save that grows stable memory is the cheapest of the three.
What differs is in the dump of the two modules. Version one has `Writer::new` as a function, which its `save`
and its method `spoil` call, and versions two, four and five have it inline in the one function that calls it.
A `Writer` is 4,120 bytes, and the function gives it back by value. I take the 8,500 instructions to be the
copies of those bytes, and did not measure them by themselves. So a canister with one place that starts a
writer has the lower count, and the 625 instructions for an amount are not touched by it.

An upgrade with `keep` does none of this work: the start function's work is the same for a million amounts
as for none.

Each row's canister was also upgraded, from version one to itself, to version two and to version five, and had
its amounts after each. With a million amounts the save is 16 megabytes in 245 pages of stable memory, and 367
pages in format 2. PocketIC refused the upgrade to version two that came right after the upgrade to version
one, as `rate limited because it executed too many instructions in the previous install_code messages`; two
messages later it took the upgrade to version five. So a large state can't be upgraded twice in a row. No
upgrade came near the system's limit of instructions for one upgrade, and I did not look for the size that
does.

Module sizes, release build: version three, which is kept and writes no save, is 50,677 bytes; it was 50,623
before it made a save none. Version four, with the writer and `canister_pre_upgrade`, is 54,178. Version
five, with the writer, the reader and the three methods for the cases, is 60,391. Version one, without
`--kept` and with all of it, is 54,872.

All counts of this section are of the modules that the step has now: I ran both builds again after the last
change of version one, and every count was the one of the run before. The change after the review is in
versions three and six, which this section does not measure.

## What changed

| File | What |
|---|---|
| [`src/canister.rt`](src/canister.rt) | The four rows at the end of `table`. It gives `kept::words` the export names |
| [`src/kept.rt`](src/kept.rt) | `Words` and `Extra` have `restores`. `words` refuses the word of a canister without the function. The guard has its test only without the word |
| [`src/main.rt`](src/main.rt) | `--restores` among the words after `--kept`, and the usage's lines |
| [`src/dump.rt`](src/dump.rt) | `, on a new memory too` in the line of the guard |
| [`src/types.rt`](src/types.rt) | A comment on `OWNERS` said that the crate `persist` says `Persist` of `BoxSlice`. It does not: a comment's two lines |
| [`defs.bzl`](defs.bzl) | `restores`, on `canister_module` and on the rule of a refusal's test |
| [`canisters/ic0.rt`](canisters/ic0.rt) | The four imports, `STABLE_PAGE` and the four helpers |
| [`canisters/stable.rt`](canisters/stable.rt) | New: the save |
| `canisters/vault/` | New, in six versions |
| `canisters/cases.txt`, `canisters/check.sh`, `canisters/BUILD.bazel` | The cases and checks under [Tests](#tests) |
| [`README.md`](README.md) | The word, the rows, the section on stable memory, and the tests |

Not changed: the encoder, the page runtime and the kept runtime, `canisters/persist.rt`, the runner, and the
source of every canister of the steps before.

The five files of `src/` are in the proved crate `mir_to_wasm_proved`: the build with its proofs passes, and
the step changes no contract, no proof and no file of the proof. It adds no method to the encoder's `Code`
and no call of one that the guard did not have. `stable` and `vault` are crates with `proved = False`, as
`ic0` and the other canisters of this folder are.

## Tests

`canisters/check.sh` builds 18 canister modules, two more, and 44 kept modules, four more: the six versions of
`vault`. `cases.txt` has 186 lines more, all in a section of their own before `context`: 167 before the
review and 19 with it.

| Canister of the cases | What its cases show |
|---|---|
| `va` | Version one: an upgrade to itself keeps the owner and the amounts, and stable memory has no save after it. The save's head and first bytes, read by `peek`. The system's trap for a read after the end. `load` in a message. `stable_grow`, given and not given. The system's time. An upgrade that skips `canister_pre_upgrade` is refused. To version two, which reads format 1, and to itself, format 2. Back to version one: refused for the format. To version five with `keep`: refused by the start function |
| `vb` | Six saves that are wrong, each with its trap, and the state as it was. A writer that is not finished leaves no save. An upgrade that finds a wrong save is refused, and one that finds a right one takes it. To version five with `replace` |
| `vc` | An owner of 70 bytes and 5,000 amounts: a save of two pages and many buffers, to version one, to version two and, without a word, to the kept version five, and there an upgrade with `keep`. `cost` for the save and the load. Version five to a new memory: refused, since it wrote no save |
| `vm` | The two upgrades from version three to version five, what is refused before them, and that no way leads back |
| `vs` | An old save: version four makes its save none after an upgrade that kept the memory, and the upgrade with `replace` that skips `canister_pre_upgrade` is refused |
| `vt` | Version five does the same with a save that it finds beside its state |
| `vo` | Version three does the same with the save that version four wrote before the upgrade to it: the upgrade to version five with `replace` is refused, and the two upgrades then get the last amount there. New with the review |
| `vp` | Version six does the same; the upgrade to version five skips `canister_pre_upgrade`. New with the review |
| `vx` | Version six, whose `canister_pre_upgrade` traps: refused, and with `skip_pre_upgrade` and `keep` the state is kept |
| `vh` | The memory of `hello_kept`, which has no vault: version three's function refuses it, and version five's finds no state and no save |

Three checks of the script are new:

| Check | What it asks |
|---|---|
| `imports (stable memory, default)` and `(…, plain)` | `vault_one` has the four imports after its other ones, in the table's order. Its method `clock` calls `ic0_time`, the row before the four, so that the order is checked to the table's end. `vault_three`, which looks whether there is a save and makes one none, has `stable64_size`, `stable64_write` and `stable64_read`, and not the row between them. No other canister's module has one |
| `dump (vault, the guard and --restores)` | The dump of `vault_five` has `, on a new memory too` in the line of the guard, and the dump of `vault_three` has not |
| `words (vault_five, --restores before the names)` | `--kept --restores --keep vault::STATE` gives the bytes of the built module, on both paths, and the command without the word gives other bytes |

The six versions are also in the checks that the script has for every module: valid in four builds, two runs
with the same bytes, the parts of a kept module, and the kept statics in the dump.

`bazel test` has two tests more, `refuses_restores_no_hook_test` and `refuses_restores_no_hook_plain`: the
crate `counter`, which has no `canister_post_upgrade`, with `--kept --restores`, on both paths.

## The new checks fail where they should

The two runs of this section are of the step's tree before the review, when `cases.txt` had 1,135 lines and
the imports' check asked two rows of `vault_three`. They were not run again:
[After the review](#after-the-review) has what the new cases gave before the change that they test.

**The tool as it was.** The sources of `src/` as they are in step 6, with everything else of this step:

- 112 of the 124 modules build, the 62 of `canisters/check.sh` on both paths. The twelve of `vault` don't. Each
  calls an import that the table has not: `error: ic0::ic0_stable64_size: the import ic0_stable64_size is not
  in the table of the system API`. For `vault_five` the tool takes the word `--restores` for the output's name.
- No module of the steps before has other bytes than with the tool as it is.
- Of the 1,135 lines of `cases.txt`, 970 pass and 165 fail: the new section's 167 but for the install of
  `hello_kept` and its status.
- None of the four lines of the three new checks is `ok`.
- The two new tests fail.

**Faults.** Each is one change of the tool, of the library or of a canister. A run builds every canister's
module on both paths, plays all cases on the default path, runs the three new checks, and runs the tests of
the canisters' package.

Before the faults and after them: 124 modules built, 1,135 lines of cases pass, the four lines of the new
checks are `ok`, and the 68 tests of the package pass. "Other bytes" counts the modules, of the 124, that are
not the bytes of that run.

| Fault | Other bytes | Cases that fail | What else fails |
|---|---|---|---|
| The table has no row for the size | The twelve of `vault` are not built | 165 | The imports' check and the words' |
| The row of `grow` has no result | The eight that write a save are not built: `the import ic0_stable64_grow has another signature than the table's` | 143 | The same |
| The rows of the read and the write change places | 8 | 0 | The imports' check, on both paths |
| The four rows come before the caller's and the time's | 2, `vault_one` | 0 | The imports' check, on both paths |
| The guard refuses a new memory with the word too | 2, `vault_five` | 20 | The words' check |
| No guard refuses a new memory | 86: every kept module but `vault_five`, on both paths | 29, of which 28 are of the steps before | The words' check |
| The word is taken of a canister without the function | 0 | 0 | The two new tests |
| The words after `--restores` are not read as the command's | 0 | 0 | The words' check |
| The word is read and forgotten | 2, `vault_five` | 20 | The dump's check, the words' check and the two new tests |
| The dump does not say `, on a new memory too` | 0 | 0 | The dump's check |
| `stable_grow` always says yes | 8 | 1: `grow` of 2^40 pages replies 1 | |
| The pages that a save needs are rounded down | 8 | 77: the first save traps with `stable memory out of bounds` | |
| A save that was read stays a save | 6 | 10 | |
| A writer that starts leaves the save that was there | 8 | 3 | |
| The head's count is not checked | 6 | 1: another trap's text | |
| Bytes that were not read are let through | 6 | 5 | |
| Every buffer is written at the same place | 8 | 61 | |
| Version four of `vault` leaves its save after an upgrade that kept the memory | 2, `vault_four` | 6 | |

All eighteen are caught. In the last one the upgrade with `replace` that skips `canister_pre_upgrade` is taken,
and `sum` then replies one key, the amount 10 and one change, where the canister had two keys, 30 and two
changes: the state of [An old save](#an-old-save).

Three are caught by one check alone, and the cases pass with them: the order of two rows, the rows' place in
the table, and the words after `--restores`. The order of the imports is nothing that a canister can see, so
only the check of the module's text has it.

**A fault that the first pass did not catch.** With the four rows before the caller's and the time's, the first
pass had every module with the bytes of before and every check `ok`: no module called both a row of stable
memory and a row after `ic0_performance_counter`. So "a new row goes to the end of the table" was checked by
nothing. Version one of `vault` now has the method `clock`, which calls `ic0_time`, the last row before the
four, and the imports' check asks for `time` before them. The table above is the pass after that change.

## What this step does not check

- **A reinstall.** It takes the stable memory away, the system's documents say. The runner has no word for a
  reinstall, and it is not mine to change.
- **The limit of instructions of an upgrade.** The largest upgrade that ran had a million amounts.
- **Stable memory of more than 367 pages,** and what `stable_grow` refuses but for one case of 2^40 pages.
- **The four calls in `canister_init`,** and in a reply's or a timer's function, which the backend has none of.
- **A memory of a module without `--kept` that looks new, with the word.** It is described under
  [`--restores`](#--restores) from the start function's code. No case has one.
- **A module that knows nothing of saves, after one that saves.** [An old save](#an-old-save) says what
  happens. No case has one.
- **Two writers, or a writer and a reader, that are open at once.** Nothing stops a canister from it, and no
  case has it.
- **The ledger.** It has no save and no `--restores`. Its change for upgrades is another session's, with the
  recipe of step 6's notes; a `canister_pre_upgrade` that saves would be the same kind of change.
- **A proof.** The build with the proofs passes. No contract says what the guard does or what a row is.
- **`tests/machine.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`** were not run. The step
  changes nothing that they read.
- **A real subnet.** PocketIC 15.0.0 decides, as in every step.

## Same bytes

Rule R18: a step does not change a module that exists.

`bazel build //tools/wasm/...` leaves 323 files that are modules or dumps. 311 of them were there before the
step, and each has the sha256 that it had, also after the merge and the change of
[After the review](#after-the-review). The twelve new ones are the six versions of `vault` on both paths. So
the step needs no exception.

The hashes of before are of step 6 merged with `wasm-backend` at 6f0934514. The step's base, 2331adfb4, has
that tree but for `BACKEND.md`, which no module is built from.

The modules without a call of stable memory have the import section that they had, since a row is imported
only if something calls it. The kept modules without the word have the guard that they had.

## Checks at the tip

On the step's tree with the merge and the change of [After the review](#after-the-review), PocketIC 15.0.0,
in one run:

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...`, with the proofs | Passes |
| `bazel test //tools/wasm/...` | 355 tests pass; 353 before the step |
| `tests/check.sh` | 397 `ok`, 0 `FAILED`; as before the step |
| `canisters/check.sh` | 5,230 `ok`, 0 `FAILED`; 4,428 before the step, and 5,154 before the review |
| `canisters/measure.sh` | `ok measure` |

The 5,230 lines of `canisters/check.sh`:

| Lines | What |
|---|---|
| 4,616 | The 1,154 lines of `cases.txt` in four builds. `cases.txt` had 968 before the step, and 1,135 before the review |
| 264 | 66 modules are valid, in four builds: 18 canister modules, 44 kept modules and 4 written by hand |
| 177 | The parts of the kept modules |
| 101 | The dumps |
| 63 | Two runs of the tool give the same bytes |
| 5 | The command's words, of which one is new |
| 2 | The imports of stable memory, on both paths: new |
| 1 | The release build's replies are the plain path's |
| 1 | The wrong cases fail |

The fault pass and the run of the tool as it was are under
[The new checks fail where they should](#the-new-checks-fail-where-they-should), and what did not run is under
[What this step does not check](#what-this-step-does-not-check).

## After the review

The review of the pull request had three findings. Two were on `BACKEND.md`, and the planning session mended
them there. One of those two has its sentence in these notes too, and the third is on `vault`.

- **Which tool builds the module that saves.** The notes said: the tool and the library that the installed
  module was built with. A tool of before this step can't build it, since it has no rows of stable memory.
  [From a kept module to another layout](#from-a-kept-module-to-another-layout) now says which tool can.
- **Versions three and six of `vault` left a save where it was.** Their `canister_post_upgrade` asked for the
  state and did nothing about a save. Version four saves before every upgrade, also before one with `keep` to
  three or to six. So after such an upgrade the save was beside the state, and an upgrade to version five with
  `replace` loaded it: three has no `canister_pre_upgrade`, and six's is skipped. It is the hazard of
  [An old save](#an-old-save), in the canister that is there to show how to avoid it. Both functions now call
  `stable::discard()`.

The review's summary had two more points, both marked minor and neither on a line of the diff. Both are right
and are limits, which the text now names.

- **No way for a memory of before the record's format 3.** The first of the two upgrades needs a tool that
  fits the installed memory and has the rows of stable memory. For a memory of steps 2 to 4 there is none:
  [From a kept module to another layout](#from-a-kept-module-to-another-layout) says so now.
- **One save, and nothing that binds a writer or a reader to it.** Two that are open at once get in each
  other's way. The crate's head comment, the `README.md` and
  [What the author has to see to](#what-the-author-has-to-see-to) say that a canister has one at a time. The
  crate does not enforce it.

**The new cases fail before the change.** The 19 new lines, of the canisters `vo` and `vp`, on the modules as
they were: 11 fail. After the upgrade with `keep`, `stable` replies that there is a save. The upgrade to
version five is taken where the case has it refused, and `sum` then replies one key, the amount 10 and one
change, where the canister had the amount 20 and two changes. On the modules as they are, all 186 lines of
the section pass.

**What changed:** the two functions and the head comments of `vault/three/vault.rt` and `vault/six/vault.rt`;
19 lines of `cases.txt`; the imports' check, which asks three rows of `vault_three`; a paragraph of the head
comment of `stable.rt`; and these notes and the `README.md`. Of the 323 files that are modules or dumps, the four of versions three and six have other bytes,
and they are new in this step. Version three is 50,677 bytes in the release build where it was 50,623, and
version six 50,762 where it was 50,708.

**The branch has `wasm-backend` at 31caf6efd merged in,** which has step A13 of the backend's proof. Of
`src/` the merge changes three lines of `src/lower.rt`. On the merge, before the change above, in one run on
PocketIC 15.0.0: the build with the proofs passes, `bazel test` has its 355, `tests/check.sh` its 397,
`canisters/check.sh` 5,154 `ok` and 0 `FAILED`, `canisters/measure.sh` is ok, and each of the 323 files has
the bytes that it had before the merge.

**Not run again:** the pass with one fault at a time, and the run of the tool as it was. Their tables are of
the tree before the review.

## For `BACKEND.md`

The planning session changes the document from these.

1. **Section 11.4, the table of the system API:** four rows at its end, as under
   [The four rows](#the-four-rows). Rule R19 is met: `vault` calls each, and cases pass that reach each.
2. **The command:** `--restores` after `--kept`, in any order with `--drop NAME` and `--keep NAME`. One error is
   new: `error: --restores: the canister has no canister_post_upgrade, which is what restores its state in a
   new memory`.
3. **The guard:** it refuses a new memory unless the command has `--restores`. With the word it calls the
   canister's own `canister_post_upgrade` after every upgrade. The table under [`--restores`](#--restores) has
   the cases of an upgrade to a kept module.
4. **A rule, if the document wants one, of the kind of R37:** a canister whose kept module has `--restores`
   restores its state in its `canister_post_upgrade` when the memory has none, or traps.
5. **A second, of the same kind:** a save is read once, and a kept canister that has its state after an upgrade
   makes a save none, its own or another version's. [An old save](#an-old-save) has the reason. All four kept
   versions of `vault` do.
6. **The dump:** `, on a new memory too` at the end of the guard's line of a module with the word.
7. **`defs.bzl`:** `restores` on `canister_module` and on `canister_refusal_test`, which needs `kept = True`.
8. **The library of the canisters' folder:** the crate `stable` and the four helpers of `ic0.rt`. Neither is
   proved.
9. **The save's format:** `ratlsave`, the canister's number, the count, the bytes. It has no number of its own
   yet: a change of the head would take other first bytes.
10. **Rule R18:** no exception in this step. **Rule R32:** the areas, the record and the number 3 are as they
    were.
11. **The way from a kept module to another layout:** two upgrades, as under
    [From a kept module to another layout](#from-a-kept-module-to-another-layout). It is what a new format
    number of the record, or a library that lays out the heap in another way, asks of a canister that is
    installed.
12. **Counts:** under [Checks at the tip](#checks-at-the-tip).
13. **Limits:** the list under [What this step does not check](#what-this-step-does-not-check), and the
    costs.
14. **`src/types.rt`:** the comment on `OWNERS` is mended, which the pull request of step 6 named as known.
