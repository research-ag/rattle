# Upgrades that keep state, step 3: statics by name

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade
([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md)). In step 2 the new module had to have the same writable
statics and thread locals as the old one, at the same places and with the same first values. In this step a kept
static is found by its name. A new module may have a static that the memory does not have, which gets room and its
first value. It may drop one that the memory has, by its name, with `--drop NAME`. A module may change the first
value of a static that the program writes; the memory's value stays. Without `--kept` the tool writes the bytes
that it wrote before.

## Where the step stands

The steps are listed in [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md). Steps 0, 1 and 2 are in
`wasm-backend`. This step is built on `wasm-backend` at 8956df5a4, on a branch of its own,
`wasm-backend-upgrades-step-3`.

Step 4 gives the author a way to say what is kept, `ic0::Kept<T>`. Step 5 checks what this step still leaves to the
author: the types of the kept values, and the pointers in them.

**Where the step differs from the plan** of the design report and of step 2's notes:

- A writable static without a cell was to take the new module's value. It keeps the memory's bytes, and a module
  that starts it with other bytes is refused. The reason is under [The design](#the-design): the heap's own state
  is of that kind.
- The address table is a slot for each kept static in the module area, which the start function fills. The code
  loads a static's address where it had a constant. That costs instructions in the release build, measured under
  [Sizes and cost](#sizes-and-cost).
- "The runtime's statics are never dropped" is a rule by the crate's name, for a fixed list of the library's crates.
- The record has a new format, number 2, and no stamp. A memory of step 2 is refused.

## The design

**What is kept.** The compiler calls a static writable unless its type is plain data (`writable` in the MIR). The
tool keeps every writable static and every thread local, as in step 2. What is new is that it tells two kinds of
writable static apart, by the static's type: whether a value of the type holds a cell, a part whose type hides its
niche, reached through fields, the elements of an array that has any and `MaybeUninit`, and not through a
pointer. The compiler marks
`UnsafeCell` so (`hides_niche` in the MIR's type definitions), and with it `Cell`, `RefCell` and the atomics.

| A static | Where it is | In an upgrade that keeps the memory |
|---|---|---|
| Not writable: a number, a text, a table | The module area | The new module's value |
| Writable, and its type holds a cell: an `AtomicU64`, an `ic0::State<T>` | The kept area, by name | The memory's value. The new module's first value counts only where the static is new |
| Writable, and its type holds no cell: a struct with a raw pointer or a function pointer, an array of more than 2^20 elements, a type with an `impl Owns` of its own | The kept area, by name | The memory's value, and the new module has to start it with the same bytes. If it does not, the upgrade is refused with the static's name |
| A thread local | The kept area, by name | The memory's value. It starts as zeros |

The third row is not what step 2's notes planned for it, which was to take the new module's value. A type with an
`impl Owns` of its own has no cell and the program writes it all the same: `heap::shared::SHARED`,
`heap::slots::WAITING` and `heap::alloc::kept::KEPT` are such statics, and they are the heap's state. The MIR does
not say that a type has its own `Owns`: the trait is a marker, and its implementations are not lowered. So for a
writable static without a cell the tool cannot tell whether the program writes it. It keeps the bytes, which is
right if the program does, and it refuses a module that would start the static with other bytes, because if the
program does not write it, the memory holds a value that is not the new module's. An author who wants another
first value gives the static another name and drops the old one. `static mut` would be of this kind; the compiler
does not support it yet (`error: not supported yet: static mut`).

**The memory.** The areas are step 2's. What is in them is not:

| Addresses | What is there | In an upgrade that keeps the memory |
|---|---|---|
| 1,048,576 to 1,114,111 | The stack | Starts empty |
| 1,114,112 to 2,097,151, the module area | The tool's own data; then the statics that are not kept, in the order in which the code reaches them | Written again by each module |
| 2,097,152 to 4,194,303, the kept area | The record's head, 32 bytes; then a block for each kept static: its entry, its name, its bytes | Kept |
| From 4,194,304 | The heap's pages | Kept, with the memory's size |

**The tool's own data** is first in the module area, so that its addresses depend on nothing but the kept statics'
names and the names to drop:

1. A slot of 8 bytes for each kept static, slot k at 1,114,112 + 8 k. The start function writes the static's
   address into it, and the code reads the address from it: where another module has `i64.const ADDRESS`, a kept
   module has `i64.const SLOT`, `i64.load`.
2. A descriptor of six words for each kept static: the address of its name, the name's length, the static's size,
   its alignment, its flags, and the hash of the bytes that it starts with (FNV-1a, 64 bits). The flags are 1 for a
   static of the library and 2 for one that has to start as it started.
3. The names to drop, each as the address of the name and its length.
4. The names, the texts of the three traps of the start function and the guard, and the word that is 1 while the
   instance runs on a memory that it found new.

The kept statics have their slots in the order of their names, the statics first and then the thread locals. The
order of reach differs between the two paths, and the order of the names does not, so a module of either path lays
out a new memory the same way.

**The record** starts with a head of four words of 8 bytes, low byte first, at 2,097,152:

| Offset | Word |
|---|---|
| 0 | The bytes `ratlkept` |
| 8 | 2, the number of this format: of the record and of the areas. Step 2's was 1 |
| 16 | The address of the first entry, or 0 |
| 24 | The length of the module area that the installed module wrote |

After the head come blocks that do not overlap, one for each kept static that the memory has: an entry of eight
words at a multiple of 8, the static's name, and then the static's bytes at the first multiple of its alignment.
The entries are a list in the order of their addresses.

| Offset | Word of an entry |
|---|---|
| 0 | The address of the next entry, or 0 |
| 8 | A mark: 1 if the module that runs named the static, 0 if not |
| 16 | The static's address |
| 24 | Its size |
| 32 | Its alignment |
| 40 | The flags of the descriptor that the entry was made from |
| 48 | The hash of the bytes that it started with |
| 56 | The length of its name, which follows |

A static never moves while the memory has it: the program may hold its address, in another static or on the heap.

**The kept runtime** is a crate of its own, `wasm_kept` (`runtime/kept.rt`), written in Rattle and built with
`proved = False`, as the page runtime is. Its MIR goes to a kept module's command and to no other. It has four
functions, which the start function calls with addresses and counts:

- `begin(record, limit)` walks the list and traps with `kept: the memory's record is damaged` unless each entry is
  after the block before it and within the area, with a name that fits, an alignment that is a power of two, the
  static's address at the first place after the name, and its bytes within the area. The other three rely on that.
  It sets every mark to 0.
- `find(record, descriptor, slot)` looks for an entry with the descriptor's name. If there is one, it traps if the
  size or the alignment is another, or if the descriptor has to start as it started and the hashes differ;
  otherwise it marks the entry and writes the static's address to the slot. If there is none, it writes 0.
- `sweep(record, drops, count)` goes through the entries that are not marked. One of the library stays. One whose
  name is among the names to drop leaves the list, and its block is free room. Any other is a trap with its name.
- `add(record, limit, descriptor, slot)` takes the first room, in the order of the addresses, that holds an entry,
  the name and the static, writes the entry and zeros for the static's bytes, and writes the address to the slot.
  If no room holds them, it traps with the static's name.

The four are roots of the walk after the canister's entry points, and roots for the optimizer, so they are
instances like any other: `dump-canister --kept` shows them, and the tool checks their signatures. They run before
any kept static has an address, so the lowering refuses a kept static in any instance that they reach; with the
library as it is, they reach none. All their state is in the kept area, so a trap takes back all that they did.

The runtime does not rely on a strict operator trapping when it overflows: on the default path the optimizer may
assume that it does not. Each sum and difference in it is within bounds by a check before it, of `begin` or of
its own.

**The start function**, which the tool writes, runs first in every instance:

1. It copies the module area from the segment. The slots are zeros in it.
2. If the word at 2,097,152 is `ratlkept`, the memory is kept. It traps unless the format's number is 2 and the
   length of the old module area is within the area. It writes zeros over what the old module area had beyond
   this module's, and this module's length into the head. All as in step 2, but for the stamp, which is gone.
3. If not, the memory has to be new: 64 pages, and zeros in the four words of the head. If it is not, it traps. If
   it is, it writes the head of a record without entries, and sets the word of a new memory to 1.
4. `begin`. Then `find` for each kept static. Then `sweep`, before any static gets room, so that the room of the
   dropped ones is free. Then, for each slot that is 0, `add`, and after it the copies of the static's first
   bytes that are not zeros, from the segment to the address in the slot.

So a new memory and a kept one go the same way from step 4 on: in a new memory every static is added.

**The passive segment** is the module area's bytes, and then, for each kept static, each run of its first bytes
that is not zeros, as in step 2 for the whole kept area.

**The library's statics stay.** A static whose name starts with the name of one of the library's crates (`access`,
`alloc`, `arena`, `bump`, `core`, `global`, `heap`, `os`, `std`) or of the page runtime (`wasm_runtime`) is never
dropped, and a module that does not name it is not refused: the entry stays as it is. Whether a module reaches
such a static depends on what the canister calls, and on the path: the plain path of `keeper` reaches
`alloc::alloc::LEDGER` and the default path does not. And the kept heap cannot be read without the heap's own
statics, so a version that stops allocating must not lose them. `--drop` of such a name is an error.

**`--drop NAME`** may follow `--kept`, any number of times; from Bazel it is `drops = [...]` on `canister_module`.
The name is the static's as the dump prints it, with its crate's name first. The tool puts the names in the order
of their bytes, each once. A name that the memory does not have is nothing to do, so the same module can be
installed again. The tool refuses a name that the module itself keeps, a name of the library, and a word without
`::`, which is no static's name: so a `--drop` whose name was forgotten does not take the output's name for it and
the first MIR file for the output.

| An upgrade to a kept module, with `keep` | What happens |
|---|---|
| From a kept module, and each static of the memory is one that the new module has, with its size and alignment, or drops, or is the library's | The state is kept. A static that the memory does not have gets room and its first value |
| The memory has a static that the module neither has nor drops | Refused: `kept: the memory has a static that this module neither has nor drops: NAME` |
| A static has another size or alignment in the module | Refused: `kept: a static of the memory has another size or alignment in this module: NAME` |
| A static without a cell starts with other bytes in the module | Refused: `kept: a static of the memory starts with another value in this module: NAME` |
| No room in the kept area holds a new static | Refused: `kept: the kept area has no room for the static NAME` |
| The record's entries are not a sound list | Refused: `kept: the memory's record is damaged` |
| The record has another format's number, step 2's among them, or a length that cannot be | Refused: `kept: the memory's record has another format than this module's` |
| No record, and the memory is not 64 pages or not zeros where the head goes | Refused: `kept: the memory has no record and is not new` |
| No record, 64 pages and zeros where the head goes | Refused by the guard, with the next text |

With `replace`, or without a word from a module without the section, the guard refuses as in step 2:
`kept: an upgrade to this module has to keep the memory of a kept module`. A refused upgrade leaves the canister
with the module and the memory that it had.

**What the tool refuses when it builds a kept module**, each with the static's name or the word:

| The error | When |
|---|---|
| `unsupported MIR: a kept static that starts with a pointer to a static` | A kept static's first value holds the address of another static. That address is the module's, and the static's bytes outlive the module |
| `unsupported MIR: a pointer to a kept static in a static's first value` | A static that is not kept starts with the address of a kept one, which is not known before the start function has run |
| `unsupported MIR: a static of N bytes ends beyond the room that a kept module has for its kept statics and their entries, 2097120 bytes` | The kept statics do not fit a new memory, as `add` would place them. The same for a thread local |
| `unsupported MIR: a static of N bytes ends beyond the room that this kept module has for the statics that aren't kept, M bytes` | The module area ends before the static does. `M` is the area less the tool's own data |
| `--drop NAME: the module keeps a static of this name` | |
| `--drop NAME: a static of the library stays, and can't be dropped` | |
| `--drop NAME: not the name of a static, which is as the dump prints it` | The word has no `::` |
| `a kept module without the kept runtime among the MIR files` | |

In the six canisters that the tool built with `--kept` before this step, no kept static starts with a pointer to a
static, and no first value points to a kept one, so the first two refuse nothing that was built.

## What changed

**The kept runtime** (`runtime/kept.rt`, crate `wasm_kept`), new: the four functions above, about 250 lines.

**The tool** (`src/`):

- `kept.rt`: the stamp is gone. New are the record's head and the format's number 2, the tool's own data with the
  slots, the descriptors and the names to drop, the hash of a static's first bytes, the list of the library's
  crates, the check of the names to drop, and the start function's calls of the kept runtime.
- `statics.rt`: `lay_out` takes the names to drop in place of `kept`. In a kept module the statics that are not
  kept start after the tool's own data, each kept static has a slot and a buffer of its own for its first bytes,
  and the function refuses the two kinds of pointer in a first value and a set of kept statics that does not fit
  a new memory. Without the names it does what it did.
- `types.rt`: `holds_cell`, whether a value of a type holds a cell.
- `program.rt`: the kept runtime's crate and its four functions, as roots; `Instances.kept_runtime`, the
  instances that the four reach.
- `canister.rt`: a kept module's walk has the four as roots after the entry points, and the optimizer has them as
  roots too.
- `lower.rt`: the address of a kept static or thread local is the word in its slot; the signatures of the four are
  checked; a kept static in an instance that the four reach is refused.
- `dump.rt`: the lines at the end of a kept module's dump are `kept: fn N is the guard, fn M the start function`,
  `kept: fn N is the kept runtime's begin` and three more, `kept: a data segment of N bytes`, a line for each kept
  static in the order of the slots, and `kept: drops NAME` for each name to drop. A static's line is
  `kept: static NAME, N bytes, aligned to A, slot K at ADDRESS`, then `, of the library` and
  `, has to start as HASH` where they hold, and then the first bytes.
- `main.rt`: `--drop NAME` after `--kept`.
- `defs.bzl`: `drops` on `canister_module` and on `canister_refusal_test`; a kept module's command gets the kept
  runtime's MIR files after the page runtime's.

Every kept module that step 2 built has other bytes now. No other module has.

**Canisters** (`canisters/`):

- `hello` is also built with `--kept`, as `hello_kept`: a kept module without a kept static.
- `keeper` has four more versions and one more module. Version five is version three whose `EXTRA` has 4 bytes
  and not 8. Version six is version two with `MARK`, a static whose type holds a raw pointer and no cell, and
  version seven is version six where `MARK` starts with another number. The idle version is version one without
  the methods that allocate, so it reaches no function of the heap. `keeper_drops` is version two built with
  `--drop keeper::EXTRA`. Versions one to four are as they were, but for their comments.
- `rooms`, new, is one crate in three folders. Version one has two statics of 900,004 bytes with a small one
  between them. Version two drops the large ones and adds one of 1,500,004 bytes, which fits a new memory and
  neither room of version one's. Version three drops them and adds `A_B`, of 1,024 bytes, whose name is how
  `A_BIG`'s starts. `rooms_half` is version three built to drop one of the two, and `rooms_strict` to drop none.
- `refuses_kept_points` and `refuses_kept_pointer`, new: the two kinds of pointer in a first value.
- `kept_peek.wat` has `peek`, which replies the word at an address, and `poke`, which writes one; `tail` reads
  bytes and not words.
- `cases.txt`: the section of the kept modules is rewritten. `check.sh` stages the seventeen kept modules.

`README.md` has the part "Kept modules" for this step, the new words of the command, and the new lines of the
checks.

## Tests

**The cases** play in all four builds. The section of the kept modules has 298 cases; step 2's had 111.

- What step 2's cases showed, they still show, with the modules of this step: the same module again; `replace` and
  no word refused by the guard; to and from a module without the section; a canister with a heap, which grows after
  the upgrade; a memory without a record, with one bit set where the head goes, or with one page more.
- Another canister's kept module on a memory: `counter_kept` and `keeper_one` on the memory of `journal_heap_kept`
  are refused with the name of the log, the one static there that is not the library's.
- `keeper`, a module that fits: version two, with other code, longer constants and another order of reach. Version
  three adds `EXTRA`, which gets room and its first value while the counter, the count of upgrades and the log stay.
  Version one to version three goes without version two between them.
- `keeper`, a static less: version two on the memory of version three is refused with `keeper::EXTRA`.
  `keeper_drops`, the same source built with `--drop keeper::EXTRA`, is taken; installed again, it has nothing to
  drop; and version three after it starts `EXTRA` anew.
- `keeper`, another size: version five, where `EXTRA` has 4 bytes, is refused. After `keeper_drops` it gets its
  own `EXTRA`, and then version three is the one that is refused.
- `keeper`, another first value of a static with a cell: version four, where the count of upgrades starts at 100,
  is taken, and the memory's count goes on.
- `keeper`, another first value of a static without a cell: version six adds `MARK`; version seven, where it
  starts with another number, is refused with its name; on a new memory version seven runs, and then version six
  is refused.
- `keeper`, the library's statics: the idle version keeps the canister's three statics and nothing of the
  library, where the others keep twelve statics of the heap, three thread locals and the page runtime's pool. It
  is taken, twice, and version two after it finds the log on the heap and allocates 100,000 bytes more.
- `rooms`, the room: version two's static of 1,500,004 bytes has no room in the memory of version one, where
  its drops leave rooms of 900,080 and 1,196,896 bytes, and is refused; the trap takes the drops back, and version
  one's bytes are there.
  On a new memory version two runs. Version three's `A_B` gets the room of `A_BIG`, the first that fits, where
  `kept_peek` then finds its entry, with the next entry still that of `B_MID`; its 1,000 zeros are zeros, where
  `A_BIG` had 255. `rooms_strict` and `rooms_half` are refused with the first static that they neither have nor
  drop. Once the memory has nothing of version one's left, both are taken.
- A name that starts another: `A_B` is not `A_BIG`.
- A kept module without a kept static, `hello_kept`: its record has no entry. `counter_kept` after it adds the
  first, and then `hello_kept` is refused with `counter::COUNT`.
- The record's head: one bit of the mark, of the format's number or of the length changed by `kept_peek`, the
  format's number 1 of step 2, and a first entry at an address that is no multiple of 8. Each is refused with its
  text, and with the word back the memory is whole.
- The record's entries, in the memory of `rooms_one`: a first entry before the head's end, across the area's end
  and beyond it; an entry that is its own next; a name longer than the area, one that is longer by one byte, and a
  length that wraps around; an alignment of 0, of 3 and of 2^40; another address; a size beyond the area, one into
  the next entry, and one byte beyond the area's end in the last entry; an entry at an odd address. Each is refused
  as damage. Beside them are the nearest sound entries, which are refused as a static that the module does not
  have or has with another size: an alignment of 2, a size of 4 bytes fewer, a last static that ends where the
  area ends, an entry without a name at a multiple of 8.

**New lines of `canisters/check.sh`**, beyond the cases and `ok valid` for the eleven new modules:

- `ok determinism (NAME)` and `ok kept parts (NAME, BUILD)` for seventeen kept modules, where step 2 had six. The
  runs for the determinism have the module's names to drop.
- `ok dump (NAME, kept statics by name)` takes the place of step 2's line on the kept area: the statics are in the
  order of their names, the thread locals after them in the order of theirs, and each has the next slot, from
  slot 0 at 1,114,112.
- `ok dump (keeper, versions)` takes the place of the line on the stamps: versions one and two and `keeper_drops`
  have the same lines; three has them and `EXTRA` with 8 bytes, and five has it with 4; four has the lines of two
  but for the bytes that `UPGRADES` starts with; six and seven have `MARK` with the hash of its first bytes,
  another in each; the idle version has the canister's three statics and nothing of the library; `keeper_drops`
  has the line `kept: drops keeper::EXTRA` and version two has none.
- `ok dump (rooms, versions)`: the names that each module drops are in the order of their bytes, each once, though
  the command of `rooms_two` has them in another order and one of them twice; the three modules of version three
  have the same statics; `A_B` starts with the bytes of its two numbers.
- `ok dump (keeper_one, kept)` and `ok dump (counter_kept, plain)`, as in step 2, with the lines of this step.
- `ok words (--drop without --kept)`: the tool takes the name for a file, and says that it can't read it.
- `ok words (--drop without a name)`: `canister --kept --drop third.wasm MIR...` is refused for the name, the
  tool writes no file, and the MIR files are as they were.

**`bazel test`** has ten tests more: `refuses_kept_points` and `refuses_kept_pointer` on both commands, and the
three commands that are refused for their words, `refuses_kept_drop_own`, `refuses_kept_drop_library` and
`refuses_kept_no_runtime`, on both. The three refused canisters of step 2 have this step's texts.

## The new checks fail where they should

**On the tool as it was**, built from `wasm-backend` at 8956df5a4. Its `--kept` is step 2's, and it has no `--drop`.

- `canister --kept --drop NAME OUTPUT MIR...` takes `--drop` for the output and the name for a MIR file:
  `error: can't read keeper::EXTRA: No such file or directory (os error 2)`. Four of the seventeen kept modules
  have such a command, and are not built. The same for the three commands that this step refuses for their words.
- It builds `refuses_kept_points` and `refuses_kept_pointer`, modules of 1,144 and 4,228 bytes, and `counter`
  without the kept runtime, 5,679 bytes. It refuses the three canisters of step 2 with step 2's texts, which name
  other rooms. So none of the nine refusals is as this step's tests want it.
- With all seventeen built with `--kept` alone, which is all that it can do: 114 of the 298 cases
  fail and 184 pass. A module with another set of statics is refused by its stamp, whatever the case wants.
- Its dumps have no line for a kept static with a slot: the check of the names and slots fails for sixteen of the
  seventeen modules, and passes for `hello_kept`, which has no kept static. Both checks of the versions fail.

**On the tool of this step with one fault put in**, 67 times, each taken out again. Each run builds the tool
and the kept runtime with the fault, then the seventeen kept modules on the default path, and plays the
298 cases of the section on them, without `wasm-opt`; then it runs the checks of the dumps and nine refusals.

| The fault | Cases that fail | The other checks |
|---|---|---|
| **The kept runtime's `begin`** | | |
| It does not compare an entry's address with the end of the block before it | 0, and the run stops after 202 cases | pass |
| It takes an entry at an address that is no multiple of 8 | 1 | pass |
| It does not compare an entry's address with the area's end | 2 | pass |
| It takes an entry that starts within the area and ends beyond it | 1 | pass |
| It does not compare the name's length with the room | 1 | pass |
| It takes an alignment of 0 | 1 | pass |
| It takes an alignment that is no power of two | 1 | pass |
| It does not compare the static's address with the place after the name | 1 | pass |
| It does not compare the static's address with the area's end | 1 | pass |
| It does not compare the static's size with the room | 1 | pass |
| It leaves the marks of the module before | 29 | pass |
| **`find`** | | |
| It compares the names' lengths and not their bytes | 93 | pass |
| It takes an entry whose name starts with the module's name | 15 | pass |
| It does not compare the sizes | 38 | pass |
| It does not compare the alignments | 48 | pass |
| It does not compare the hashes of the first bytes | 6 | pass |
| It compares the hashes for every static | 7 | pass |
| It does not mark the entry | 90 | pass |
| **`sweep`** | | |
| It refuses a static of the library that the module does not name | 10 | pass |
| It drops nothing | 53 | pass |
| It drops every static that the module does not name | 34 | pass |
| It neither drops nor refuses | 39 | pass |
| A dropped entry stays in the list | 37 | pass |
| It compares the lengths of the names to drop and not their bytes | 2 | pass |
| It looks at the first name to drop only | 14 | pass |
| **`add`** | | |
| It does not write zeros for the static's bytes | 7 | pass |
| It takes a room as far as the area's end, whatever entry follows | 132 | pass |
| It takes the room after the last entry only | 5 | pass |
| It does not link the new entry | 111 | pass |
| The new entry has no next entry | 2 | pass |
| It does not write the name | 102 | pass |
| It does not write the hash | 72 | pass |
| It does not write the flags | 10 | pass |
| **The start function and the guard** | | |
| It does not call `begin` | 30, and the run stops after 202 cases | pass |
| It does not call `sweep` | 39 | pass |
| It does not copy an added static's first bytes | 7 | pass |
| It copies each run to the static's first byte | 42 | pass |
| It does not compare the format's number | 14 | pass |
| It does not compare the old length with the area | 1 | pass |
| It does not write zeros behind a shorter module area | 1 | pass |
| It does not write its length into the head | 1 | pass |
| A memory is new without a look at its size | 1 | pass |
| A memory is new without a look at the head's four words | 4 | pass |
| A memory is new without a look at the head's last word | 1 | pass |
| The guard does not look at the word of a new memory | 28 | pass |
| The guard does not call the canister's own function | 9 | pass |
| **What the tool says of a static** | | |
| No static has to start as it started | 6 | `keeper`'s check of the versions fails |
| Every static has to start as it started | 8 | both checks of the versions fail |
| The hash is over no byte | 6 | `keeper`'s check of the versions fails |
| No static is of the library | 10 | pass |
| Every static is of the library | 30 | pass |
| The kept statics are in the order of reach | 32 | 14 of 17 dumps are not by name, both checks of the versions fail |
| The thread locals are in the order of reach | 0 | 9 of 17 dumps are not by name |
| The names to drop are in the order of the command | 0 | `rooms`'s check of the versions fails |
| A name to drop that is given twice is there twice | 0 | `rooms`'s check of the versions fails |
| **What the tool refuses** | | |
| It takes a pointer to a kept static in a first value | 0 | 1 of 9 refusals is not given |
| It takes a kept static that starts with a pointer to a static | 0 | 1 of 9 refusals is not given |
| It takes `--drop` of a static that the module keeps | 0 | 1 of 9 refusals is not given |
| It takes `--drop` of a static of the library | 0 | 1 of 9 refusals is not given |
| It takes any word for a name to drop | 0 | 1 of 9 refusals is not given |
| It does not compare the kept statics with the kept area | 0 | 1 of 9 refusals is not given |
| It does not compare the other statics with the module area | 0 | 1 of 9 refusals is not given |
| **The module** | | |
| It has no custom section | 138 | pass |
| It has no start function | 220 | pass |
| The memory's first size is what the data and the stack need | 279 | pass |
| The code reads the next static's slot | 70 | pass |
| The kept runtime names a kept static of its own | 286 | the tool builds 0 of 17 modules, both checks of the versions fail, 1 of 9 refusals is not given |

Each fault is found.

The first pass, with the cases as they were first written, 262 of them, left five of 66 faults unfound: an entry
at an address that is no multiple of 8, a name's length beyond the room, an alignment of 0, a static's address and
size beyond the area, which were one fault then, and a name that only starts with the module's name. In each, the
check after it caught the cases that there were. The cases above with a length that wraps around, an alignment of
0 at the address 0, an alignment of 2^40, a last static that ends one byte beyond the area, an entry at an odd
address, and the static `A_B` were added for them, and the pass was run again.

Ten faults fail no case. Seven are in what the tool refuses, and each is found by its refusal, which is not
given. Three are found by the checks of the dumps alone: the order of the thread locals, and the order and the
number of the names to drop. The kept runtime goes by names, so the names to drop work in any order, and the
order of the thread locals only changes where they are in a new memory, which no case looks at.

Two faults stop the run: without the comparison with the block before, and without `begin` at all, an entry that
is its own next entry is a list without an end. The start function does not come back, and the runner gives up on
the upgrade after 100 rounds, at case 203 of the 298. `canisters/check.sh` ends with status 1 then.

A kept runtime that names a kept static of its own is refused by the tool:
`error: wasm_kept::begin: unsupported MIR: a kept static in code that the kept runtime runs before the static has
an address`. No canister of the repository reaches that refusal, and no test has it: it takes another kept
runtime.

## What PocketIC 15.0.0 showed

- A trap of the start function in an upgrade takes back all that the start function wrote: after the refusal of
  `rooms_two`, whose start function had dropped two statics before it found no room, version one has them.
- A start function that does not end is not seen by the runner as a refusal: it gives up after 100 rounds.
  Only a fault put into the kept runtime got there.
- `wasm-opt` keeps a kept module's parts with the kept runtime in it, as it kept step 2's.

## What this step does not check

A kept module's author has to see to these. The tool does nothing about them.

- **Pointers into the module area.** A pointer to a constant that the code wrote into a kept static or onto the
  heap is the old module's address, and the new module may have another constant there: a `&'static str` kept in a
  `State`, the pointer to the table of a `dyn` value. Step 2 caught such a pointer in a static's first value by
  the stamp. This step refuses it when the module is built. What the code writes while it runs is step 5's.
- **Function pointers.** As in step 2: an entry of the old module's function table.
- **Types.** An entry has the static's size and alignment and not its type. A type whose fields changed under the
  same size is read as the new type. The same holds for what is on the heap, and for the heap's own blocks.
- **The compiler's layouts.** Two versions of a module agree on a type's layout only if one compiler laid it out.
- **What a dropped static owned.** `--drop` takes the entry out of the record and frees its room in the kept area.
  It runs nothing of the static's type. A dropped `State<Vec<u8>>` leaves the vector's buffer allocated on the
  heap for good.
- **The record's own soundness, beyond its form.** The record has no checksum. `begin` refuses a list that is not
  a list of blocks in the area. A memory whose words were changed into another sound list is taken as it is: a
  list cut short loses the statics behind the cut, and the module starts them anew. Nothing but the canister's
  own code, or a module that is installed with `keep`, writes there.
- **Who wrote the memory.** As in step 2, the start function knows a kept memory by its record alone. With `keep`
  the system hands over the memory of any module that was installed, and one whose memory holds a sound record at
  2,097,152 is taken as kept. The start function has no call that tells what the old module was. Only a
  controller can install a module.

And these are limits of this step, which the tool does enforce:

- **A name is the static.** Another name is another static: the old one has to be dropped, and its value goes
  with it. A static that is declared inside a function has the number of its block in its name, as in
  `second::block-2::N`, so it has another name once a block comes before it. A canister's versions have to be one
  crate.
- **A static cannot change its size, its alignment or, without a cell, its first bytes under one name.** One
  upgrade cannot drop a static and add one of the same name either: `--drop` of a name that the module keeps is an
  error. It takes two upgrades, one to a module that drops it and one to a module that has the new one, and the
  value is not carried over. Version five of `keeper` shows it.
- **No static moves, so the kept area can run out of room that it has.** `rooms` shows it: 2,096,976 bytes are
  free after version two's drops, in rooms of 900,080 and 1,196,896 bytes, and a static of 1,500,004 bytes fits
  neither. There is no way on but smaller statics, or a reinstall.
- **The library's statics are never dropped.** A canister that stops using the heap keeps the heap's statics,
  about 120,000 bytes of the kept area with their entries, and the heap's pages.
- **A static of a crate that is neither the canister's nor the library's** is the canister's own for the tool: a
  module that no longer reaches it is refused unless it drops it.
- **A memory of step 2** has the format's number 1 and is refused. A canister that runs a kept module of step 2
  comes to a module of this step by a reinstall only, without its state. An upgrade with `replace` gives the new
  module a new memory, and its guard refuses every upgrade that did not keep a kept module's memory. The tool has
  no way from the one record to the other.
- A canister of a module without the section cannot become a kept one by an upgrade, and a kept one becomes one
  without the section only with `replace`, as in step 2.

## Sizes and cost

| Module | Without `--kept` | With `--kept`, step 2 | With `--kept`, this step |
|---|---|---|---|
| `hello`, as the tool writes it | 187 | | 4,351 |
| `hello`, after `wasm-opt` | 146 | | 1,700 |
| `counter`, as the tool writes it | 5,072 | 5,679 | 9,373 |
| `counter`, after `wasm-opt` | 3,167 | 3,774 | 5,555 |
| `journal_heap`, as the tool writes it | 199,760 | 81,895 | 88,325 |
| `journal_heap`, after `wasm-opt` | 37,063 | 37,677 | 41,964 |

After `wasm-opt` a kept module without a kept static is 1,554 bytes larger than the same canister without
`--kept`: the kept runtime, the start function and the guard. Each kept static adds its descriptor, its name and
two calls in the start function: `journal_heap`, with seventeen, is 4,901 bytes larger. Step 2's kept modules were
about 600 bytes larger. The segment of `journal_heap_kept` is 1,862 bytes, and that of `hello_kept` 496.

**The slots cost instructions where a static's fields are read in a loop.** `fill_count` of `journal_heap` pushes
100,000 bytes onto a vector in a `State` and replies the instructions of the message
(`ic0.performance_counter`). On PocketIC 15.0.0, first call on a new canister:

| Build | Without `--kept` | With `--kept`, step 2 | With `--kept`, this step |
|---|---|---|---|
| The default path, no `wasm-opt` | 8,009,520 | 8,009,504 | 8,009,658 |
| The release build | 4,889,301 | 4,889,285 | 5,589,631 |

Without `wasm-opt` a kept module of this step takes 138 instructions more for the whole call: the loads of the
slots. In the release build it takes 700,330 more, 7 for each byte, which is 14 percent of this loop. The
optimized code shows why. Where the static's address is a constant, `wasm-opt` makes each field's address a
constant too (`i64.const 1114136`). Where the address comes from a slot, it loads it once before the loop and
adds each field's offset inside the loop (`local.get`, `i64.const 16`, `i64.add`). The tool could give the offset
to the load itself; it does not, and no step plans it yet. A second call, and a call with ten bytes, show the
same: 4,701,870 against 5,401,896, and 2,308 against 2,404.

Not measured: what an upgrade costs. The runner has no word for it. The start function calls `find` once for
each kept static, and `find` walks the list, so its work grows with the square of the number of kept statics:
seventeen in `journal_heap_kept`, nineteen in `keeper_one`.

## Same bytes

The files of the base, `wasm-backend` at 8956df5a4, were built and hashed before the final checks, and compared.

- The base writes 243 files: 240 modules and three text files. They are the 243 of step 2's tip, byte for byte.
- 231 of them have the bytes that they had: every module that is not kept, and the three text files.
- 12 differ: the six kept modules of step 2 on both paths, by design.
- 22 are new: the eleven new kept modules on both paths.
- The 226 dumps, of every program and canister on both paths without `--kept`, are the same, 440,942 lines.

## Checks at the tip

On the step's tree, built on `wasm-backend` at 8956df5a4.

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...` | passes, and checks the typing, the contracts and the theorem of `mir_to_wasm_proved` |
| `bazel test //tools/wasm/...` | 321 pass: 311 that were there and 10 new. In the last run 41 ran and 280 came from Bazel's cache |
| `tests/check.sh` | 397 ok, 0 failed, as before the step |
| `canisters/check.sh` | 3040 ok, 0 failed: 2179 at the base, and 861 more |
| The runner's unit tests | pass, within `canisters/check.sh`. The runner did not change |
| `canisters/measure.sh` | `ok measure`, status 0 |
| `canisters/vectors.sh`, `canisters/vectors-spec.sh` | not run |

The 861 more lines of `canisters/check.sh`: 187 more cases in each of four builds, `ok valid` for eleven modules
in each of four builds, 11 of determinism, 44 of the kept parts, 12 of the dumps and 2 of the words.

Tools: `wasm-tools` 1.264.0, `wasmtime` 51.0.2, `wasm-opt` 133, PocketIC 15.0.0, Cargo 1.97.0.

**The prover takes this step's changes to `src/` as they are.** `bazel build //tools/wasm/...` checks the typing,
the contracts and the theorem of `mir_to_wasm_proved` with the changed and the new sources, and nothing was
changed for it: no `proved = False`, no `unproved`, no axiom. In the Rust dialect an overflow, an index out of
range and a failed `unwrap` abort and leave no goal; the new code has no contract of its own. The kept runtime is
built with `proved = False`, as the page runtime is.

Not tested: a kept module with a `canister_pre_upgrade` (the tool adds nothing to it); an upgrade without a word
from a module with the section to one without it; a newer system than PocketIC 15.0.0. `canisters/vectors.sh` and
`canisters/vectors-spec.sh` were not run: nothing that they use changed.

## After the review

The pull request of this step has the step's commits, a merge of `wasm-backend` at bdbfba8a9 and the commit that
brings `BACKEND.md` up to date. Its review found three things, all three true, and this is what changed for them.
The numbers of the sections above are those of the step before the review.

**The notes said that `replace` leads from a memory of step 2 to a module of this step.** It does not: the guard
refuses it, as the table of upgrades says and as the case `upgrade ke keeper_six - replace refused ...` shows. Only
a reinstall does. The sentence under [What this step does not check](#what-this-step-does-not-check) is corrected.

**The tool aborted on names that take more room than the module area has.** The tool's own data has the name of
each kept static and of each static to drop, and a command can give names of any length. With eight `--drop`
names of 125,001 bytes the own data is 1,000,400 bytes and the module area 983,040, and the tool as it was gave no
`error:` line:

```
panicked at tools/wasm/src/statics.rt:96:9:
attempt to subtract with overflow
```

with status 132, for `counter`, `hello` and `keeper`, version one: each reaches a static that is not kept, and the
error for that static subtracted the own data's end from the area's. A module that reached none would have come
to `kept::parts`, which refuses a segment whose first part is longer than the module area, as an internal error;
I read that in the code and did not reach it. So no module was written with its own data in the kept area. Now
`lay_out` compares the own data with the area before it places a static, and the subtraction cannot go below
zero:

```
error: the names of the kept statics and of the statics to drop, with what the tool writes for each, take 1000400 bytes, beyond the 983040 bytes that a kept module has for them
```

The test is `refuses_kept_names`, on both paths. Both tests failed with the abort before the change.

**An array of no elements counted as a cell.** `holds_cell` walked into the element's type of every array, so a
struct with a field `[UnsafeCell<u64>; 0]` was a static with a cell: its first bytes were not compared, and a
module that started it with other bytes was taken where it had to be refused. Now an array of length 0 has no
part. The test is `Mark` of `keeper`, versions six and seven, which has such a field now. With the field and the
tool as it was, the dumps of six and seven had `keeper::MARK` without `has to start as`, the dump check of
`keeper`'s versions failed, and 6 of the kept section's 298 cases failed: the upgrade from six to seven and the
one from seven to six were taken. With the change the dumps' lines for `MARK` are what they were, with the same
hash.

**Checks after the three changes**, on the pull request's tree, which nobody had built before: at its tip
15c04e31b all of them passed, with the 265 files of the step's own tip byte for byte. With the changes:

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...` | passes, with steps A2 and A3 of the encoder's proof under this step's code and no edit for the prover |
| `bazel test //tools/wasm/...` | 323 pass: the 321 of the step and the two of `refuses_kept_names` |
| `tests/check.sh` | 397 ok, 0 failed |
| `canisters/check.sh` | 3040 ok, 0 failed, the same lines as before |
| `canisters/measure.sh` | `ok measure`, status 0 |
| Same bytes | all 265 files are what they were at 15c04e31b, and so at the step's own tip. That holds for `keeper` six and seven too: the new field takes no byte |
| `canisters/vectors.sh`, `canisters/vectors-spec.sh` | not run |

## For `BACKEND.md`

- **Section 5,** the memory: a kept module's module area starts with the tool's own data, the slots first; the
  statics that are not kept follow it. The kept area holds the record: a head and a block for each kept static.
  The tables are under [The design](#the-design).
- **Section 9,** statics: three kinds, and how the tool tells them. Not writable: the module area. Writable with
  a cell in its type, by `hides_niche` of a type definition, reached by value through fields, the elements of an
  array that has any and `MaybeUninit`: kept by name, and its first value counts only where it is new. Writable
  without a cell: kept by name, and a module that starts it with other bytes is refused. The reason for the third
  kind is that a type with its own `impl Owns` is writable without a cell, the MIR does not say so, and the
  heap's own state is of that kind.
- **Section 11.9,** refusals: the eight errors in the table at the end of [The design](#the-design), and the
  texts of step 2's three refusals of a static beyond its room, which name other rooms now.
- **Section 11.10,** kept modules. What replaces the stamp: the record's entries by name, and for a static
  without a cell the hash of its first bytes in its entry. The head's third word is the address of the first
  entry, and the format's number is 2. The kept runtime and its four functions; the start function's order,
  `begin`, `find`, `sweep`, `add`; the slots; `--drop`; the library's statics; the table of upgrades with the five
  new texts; the dump's lines.
- **Of section 11.10's limits, these fall away:** a static more or fewer is refused; another first value is
  refused when the static has a cell; a writable static of a library that the new code no longer reaches, or
  newly reaches, is refused; a pointer in a first value is caught by the stamp, which is a refusal when the module
  is built now. **These stay:** a static's name is its identity; another size or alignment is refused; a module
  without the section cannot become a kept one. **These are new:** no static moves; the library's statics are
  never dropped; a static without a cell cannot change its first bytes; a memory of step 2 is refused.
- **What the tool does not check,** in 11.10: "whose memory it is" holds with the record in place of the stamp:
  a memory with a sound record at 2,097,152 is taken. New there: what a dropped static owned stays allocated.
- **Section 14,** the encoder: nothing changed.
- **Section 15,** the rules.
  - R32 was followed: the record and the module area's layout changed, and the format's number is 2.
  - R18 holds for every module that is not kept, 231 files of 231. The twelve kept modules of step 2 have other
    bytes. If the rule is to say so: a kept module's bytes change with the format's number.
  - R31 holds: the kept runtime grows no memory. R19 holds: it calls `ic0.trap` and nothing else of the system.
  - R3 holds: the tool's sources stay proved with no exemption; `runtime/kept.rt` is built with
    `proved = False`, as R3 says of `runtime/`.
  - R12 has three refusals of the tool that no test reaches, because the repository's kept runtime does not make
    them: `a kept static in code that the kept runtime runs before the static has an address`,
    `the kept runtime's NAME has another signature` and `the optimizer dropped the kept runtime's NAME`. The first
    was seen once, with a fault put into the runtime. They guard the tool against another kept runtime.
- **Section 16.2,** the modules: `hello_kept`; `keeper_five`, `keeper_six`, `keeper_seven`, `keeper_idle`,
  `keeper_drops`; `rooms_one`, `rooms_two`, `rooms_three`, `rooms_half`, `rooms_strict`. `kept_peek` has `peek`
  and `poke`.
- **Section 16.4,** the lines of `canisters/check.sh` listed under [Tests](#tests).
- **Section 16.5,** the counts: 321, 397 and 3040. After the review: 323, 397 and 3040.
- **Section 18.2,** the later steps: what this step leaves to them is under
  [What this step does not check](#what-this-step-does-not-check). New for the list: the offset of a field
  given to the load, for the cost of the slots; and a way to move statics, if the kept area is to be used up.
