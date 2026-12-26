# Upgrades that keep state, step 4: the canister says what is kept

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade
([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md), [`NOTES-upgrades-step-3.md`](NOTES-upgrades-step-3.md)).
In step 3 a kept module kept every static that the compiler calls writable, and every thread local. In this step
the canister says which of its statics are kept: a static whose type is `persist::Kept<T>`. Every other static of
the canister has its first value after an upgrade, as it has after an install, and every other thread local is
zeros. The statics of the library, which hold the heap's state, are kept without a word, as before. Without
`--kept` the tool writes the bytes that it wrote before.

```rust
use persist::Kept;

// Kept: an upgrade that keeps the memory finds the count and the log as they were.
static COUNT: Kept<AtomicU64> = Kept::new(AtomicU64::new(0));
static LOG: Kept<State<Vec<u8>>> = Kept::new(State::new(Vec::new()));

// Not kept: 500 and an empty list in every module, and so after every upgrade.
static CALLS: AtomicU64 = AtomicU64::new(500);
static DRAFT: State<Vec<u8>> = State::new(Vec::new());
```

## Where the step stands

The steps are listed in [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md). Steps 0 to 3 are in
`wasm-backend`. This step is built on `wasm-backend` at 4c6b8b97d, which has step 3 with the changes of its
review, on a branch of its own, `wasm-backend-upgrades-step-4`.

Step 5 checks what this step still leaves to the author: the types of the kept values, and the pointers in them.

**Where the step differs from the plan** of the design report and of step 3's notes:

- The mark is `persist::Kept`, in a crate of its own, [`canisters/persist.rt`](canisters/persist.rt), and not
  `ic0::Kept`. The reason is measured, under [The design](#the-design): with the mark in `ic0`, two modules that
  exist came out with other bytes.
- A static whose type has the mark inside another type is refused. The plan did not say what happens to it.
- A `Kept` static whose value is plain data is kept like any other, and has to start with the same bytes in every
  module. I first wrote a refusal for it and took it out again: no crate reaches it, as the compiler calls every
  `Kept` static writable.
- The record's format keeps its number, 2. Neither the areas nor the record changed, and a memory of a module of
  step 3 is taken.
- `Persist` is implemented for the types of `core` and for `Box` and `Vec`. It is not implemented for `String` and
  the maps of the library's `std`, which no canister of this folder has among its crates.

## The design

**What is kept.** A kept module now asks two questions of each static and thread local that the code reaches:
whose it is, by the crate in its name, and, if it is the canister's, whether its type is the mark.

| A static or a thread local | In a kept module | In an upgrade that keeps the memory |
|---|---|---|
| The canister's, and its type is `persist::Kept<T>` | The kept area, by its name | The memory's value, by the rules of step 3: if the type holds no cell, the new module has to start it with the same bytes |
| The canister's, of any other type | The module area | A static has the new module's first value. A thread local is zeros |
| The canister's, with `persist::Kept` inside another type | The tool refuses the crate | |
| The library's or the page runtime's, and the compiler calls it writable, or it is a thread local | The kept area, by its name, as in step 3 | The memory's value, as in step 3 |
| The library's or the page runtime's, and not writable | The module area, as in step 3 | The new module's value |

The library's crates are the ten of step 3: `access`, `alloc`, `arena`, `bump`, `core`, `global`, `heap`, `os`,
`std` and `wasm_runtime`. Every other crate is the canister's, `ic0` and `persist` among them. The rule for the
library stays because the heap that an upgrade keeps cannot be read without the allocator's statics, and a
canister's author cannot put a mark on a static of the library.

The first row is all that an author has to know of step 3's rules. A `Kept` static whose type holds a cell, such
as an atomic or an `ic0::State`, keeps the memory's value, and the value that it starts with counts only in a
memory that does not have the static. One whose type holds no cell, such as a struct of numbers and a raw pointer,
keeps its bytes too, and a module that starts it with other bytes is refused with its name.

**How the tool knows the mark.** By the name `persist::Kept` of a type's declaration among the MIR files, as it
knows a system function by the name `ic0_...` of its import. The tool resolves the type of each static and thread
local of the canister. If that type is an instance of the mark, the static is kept. If it is not, the tool walks
the type as step 3 walks it for a cell, through fields, the elements of an array that has any and `MaybeUninit`,
and not through a pointer, and refuses the crate if a part is an instance of the mark:

```
error: refuses_kept_inside::INNER: unsupported MIR: `persist::Kept` inside another type keeps nothing: it has to be the static's whole type
```

Without that refusal a `State<Kept<AtomicU64>>` would be built, would say `Kept`, and would start anew after every
upgrade. A `Kept` behind a pointer, as in a `Vec<Kept<u8>>`, is not found and not refused: it is a value on the
heap, and whether an upgrade finds it depends on the static that owns the `Vec`. A type of another crate with the
same last name is not the mark: `locals` has a `Kept` of its own, and its static of that type is not kept.

Without `--kept` the tool does not look for the mark. A `Kept<T>` is then a `T` and nothing more.

**What the compiler calls a `Kept` static.** Writable, every one. Its rule for a read-only static asks for plain
data whose fields the crate can all see, and the one field of `Kept` is private. I measured this by mistake: the
tool had a refusal for a `Kept` static that the compiler does not call writable, and a crate with a
`Kept<[u8; 64]>` was built, with the static in the kept area. So the refusal is gone, and such a static is of
step 3's third kind: its bytes are kept, and it has to start with them in every module.

**The module area** of a kept module now holds, after the tool's own data, every static that is not kept, in the
order in which the code reaches them, and after the last of them every thread local that is not kept, in that
order too. That is the order of a module without `--kept`. The thread locals' zeros are bytes of the data
segment, and the length that the record keeps of the module area covers them. The start function is step 3's: it
copies the segment's first part over the module area at every start, and that is what gives a static its first
value again and a thread local its zeros. Nothing in the kept runtime, the record, the slots or the start function
changed, so the record's format is still number 2.

A thread local's zeros in the segment cost their size in the module's bytes. The tool could fill them instead of
copying them; it does not, and the module area's room, 983,040 bytes less the tool's own data, is the limit for
them and the statics together.

**Taking the mark off a static, and putting it on.** Both go by the rules that step 3 has for a static that a
module does not have. A module whose static is no longer `Kept` does not keep a static of that name, so the
memory's static is one that the module neither has nor drops: the upgrade is refused with the name, and
`--drop NAME` in the module's command lets it go. Step 3 refused `--drop` with the name of a static that the
module keeps; a static that the module has and does not keep can be dropped. A module that puts the mark on a
static gets room for it in the kept area and its first value there. What the static held in the module area of
the module before is not taken over.

**A memory of step 3** has the same record, so a module of this step takes it. It has an entry for every static
that step 3 kept, and the canister's ones without the mark have to be dropped by name, once.
[What PocketIC 15.0.0 showed](#what-pocketic-1500-showed) has the trial with step 3's modules.

**`Persist`.** The memory that an upgrade keeps is the heap and the kept statics. The module's constants, its
other statics and its functions are the new module's. So a value that is kept must hold nothing that points to
those: no `&'static` to a constant or to a static that is not kept, no function pointer, no `dyn` value. What it
points to, it owns, on the heap. `Persist` is the marker trait for types whose values are like that, and `Kept<T>`
asks for `T: Persist`:

```rust
pub unsafe trait Persist {}
pub struct Kept<T: Persist>(T);
```

`persist` implements the trait for `()`, `bool`, `char`, the integers, the atomics, arrays, tuples of two and
three, `Option`, `Result`, `Cell`, `RefCell`, `UnsafeCell`, `MaybeUninit`, `ic0::State`, `Box` and `Vec`, each
where its parts are `Persist`. It does not implement it for a reference, a raw pointer or a function pointer. A
canister says it of a type of its own with `unsafe impl Persist for Mine {}`.

The compiler checks the bound. A trial crate with a reference in a kept value,
`static NAME: Kept<State<&'static [u8]>>`, is not built:

```
error: `persist::Kept` has a bound of `persist::Persist`, which doesn't hold here
error: `Kept<State<&[u8]>>` doesn't implement `Deref`, since `&[u8]` doesn't implement `Persist`
```

A crate whose static starts with `Kept::new(..)` needs `const_eval = True` in its Bazel rule. Without it the
compiler says that the codegen interfaces do not describe `persist::Kept`.

Nothing checks an `unsafe impl`: the MIR does not have the implementations of a marker trait, so the tool cannot
see which types a crate called `Persist`. What the tool does check is step 3's: it refuses a kept static whose
first value holds the address of a static. `refuses_kept_pointer` is a crate that says `Persist` of a struct with
a `&'static [u8]`, and it is refused for that address. A pointer that the code writes into a kept value later is
not found by anything yet. Step 5 is to walk the types of the kept statics for pointers.

`Kept<T>` gives its value by `Deref`, so `COUNT.load(..)` and `LOG.with(..)` read as they did. It has
`#[derive(Drop)]`, which a thread local's type needs.

**Why a crate of its own.** `Persist` names `Box` and `Vec`, so its crate depends on the library's `alloc`. With
`Kept` and `Persist` in `ic0`, and that dependency on `ic0`, every canister had `alloc` and `global` among its MIR
files. Of the 265 files that step 3's tree builds, two then had other bytes: `generic_wasm.wasm` and
`library_wasm.wasm`, both on the default path. The dump of `generic` showed the same functions with their
statements in another shape, 84 lines of 1,665: the MIR optimizer gives another result when those crates are
among its input. Rule R18 does not allow a step to change a module that exists. With `ic0` as it was and the two
types in `persist`, which only the canisters that keep something depend on, every file that is not a kept module
has the bytes of step 3 ([Same bytes](#same-bytes)).

**What is not kept leaks what it owned.** A static that is not `Kept` and owns memory of the heap starts anew
after an upgrade, and the heap, which is kept, still has the memory as allocated. The old module's
`canister_pre_upgrade` is where it can give the memory back. `keeper` shows both: version one has no
`canister_pre_upgrade`, and a draft of 4,096 bytes written after an upgrade is at the address 4,096 after the one
before; version two empties the draft in its `canister_pre_upgrade`, and the draft after an upgrade is where the
one before it was.

## What changed

| File | What |
|---|---|
| [`src/statics.rt`](src/statics.rt) | `marks` finds the mark's type. `is_kept` says whether a kept module keeps a static or a thread local. `lay_out` asks it, where it asked for `writable`, and gives the thread locals that are not kept an address after the last static, in a kept module as in any other, with the room check of the module area |
| [`src/types.rt`](src/types.rt) | The walk of `holds_cell` takes a second question: `holds_one_of` says whether a type holds an instance of one of the given types, and `is_one_of` whether it is one |
| [`src/kept.rt`](src/kept.rt) | `MARK`, the mark's name. Comments |
| [`canisters/persist.rt`](canisters/persist.rt) | New: `Persist` and `Kept` |
| `canisters/keeper/` | The three statics of the state are `Kept`, and `EXTRA` and `MARK` where a version has them. Versions one and two have `CALLS` and `DRAFT`, which are not, and `draft_at`; version two has a `canister_pre_upgrade`. Version eight is new: its `COUNT` is not `Kept`, and its second module drops the memory's |
| `canisters/rooms/` | The statics are `Kept` |
| `canisters/locals/` | New, in two versions: a thread local that is `Kept`, one that is not, a static of a type of its own that is named `Kept`, and a kept static whose cells are the elements of an array |
| `canisters/refuses_kept_*.rt` | The four of step 3 that need a kept static say `Kept`. Three are new: a thread local that is not kept and does not fit the module area, and the mark inside the type of a static and of a thread local |
| `canisters/cases.txt`, `canisters/check.sh`, the `BUILD.bazel` files | The cases and checks under [Tests](#tests) |

Not changed: the encoder, `src/lower.rt`, the kept runtime `runtime/kept.rt`, `defs.bzl`, `canisters/ic0.rt`, the
runner, `kept_peek.wat`, and the sources of `counter`, `hello` and `journal_heap`, which other modules share.

In the three files of `src/` the step adds 179 lines and takes 75 away. The step adds no method to the encoder's
`Code` and no call of one, and nothing of `src/lower.rt` changed.

## Tests

`canisters/check.sh` builds 21 kept modules, four more than in step 3: `keeper_eight`, `keeper_eight_drops`,
`locals_one` and `locals_two`. The section of the kept modules in `cases.txt` has 384 cases, 86 more.

**What the plan asked for**, "a persistent and a non-persistent static through an upgrade; the non-persistent
one has its initial value", is the canister `kt` of the cases:

| Case | What it shows |
|---|---|
| `keeper_one` to `keeper_one`, after `inc`, `fill`, two `call`s and a `draft` of 4,096 bytes | Every static has the address that it had. `COUNT`, `LOG` and `UPGRADES` have their values. `CALLS` is 500 and not 502, and `DRAFT` is empty |
| A new draft and more of the log after that | The heap's statics were kept: the draft is at 6,819,840, after the 4,096 bytes of the old one at 6,815,744, and the log's bytes are as they were |
| To `keeper_two` | `CALLS` is 700, that module's first value |
| `keeper_two` to `keeper_two`, and to `keeper_one` | Version two's `canister_pre_upgrade` empties the draft: each draft after it is at 6,823,936, where the one before was |
| To `keeper_eight` | Refused: the memory has `keeper::COUNT`, and the module does not keep a static of that name |
| To `keeper_eight_drops`, twice, then to `keeper_eight` | `COUNT` is 40 after each upgrade. The module without `--drop` takes the memory once the entry is gone |
| Back to `keeper_one`, twice | `COUNT` is new in the kept area and 0, not the 41 of the module area. Then it is kept |

**The canisters that step 3 built as kept modules from shared sources** have no static with the mark, and their
sources did not change. So their kept modules keep nothing of their own now, and their cases say so:

| Module | Step 3 | This step |
|---|---|---|
| `counter_kept` | The count was kept | The count is 0 after an upgrade. The module has no kept static at all |
| `journal_heap_kept` | The log was kept | The log is empty after an upgrade. The heap's sixteen statics and thread locals are kept, and the log's old bytes stay allocated |
| `journal_heap_kept` to `counter_kept` | Refused, with `journal_heap::LOG` | Taken: the memory has only statics of the library. `journal_heap_kept` takes it back |
| `keeper`'s memory to `counter_kept` or `journal_heap_kept` | | Refused, with `keeper::COUNT` |

**Thread locals, and cells in an array**, the canister `kl`: `locals_one` counts in a kept thread local, in one
that is not kept and in a static that starts as 7. After an upgrade to `locals_two`, which has each of them at
the same address, the three are 3, 0 and 7. The static's type is a `Kept` of the crate's own, so the case also
shows that the mark goes by its whole name. `PAIR` is a `persist::Kept<[AtomicU64; 2]>` that starts as 1 and 2 in
version one and as 5 and 6 in version two. Its cells are the elements of an array, so it is a static with a cell:
the upgrade to version two is taken, and the pair is 1 and 5, what the memory had. This is the other side of what
the review of step 3 found, where an array of no elements was taken for a cell.

**The dumps.** `check.sh` has one new check, `ok dump (what is kept, and what is not)`: `journal_heap_kept` keeps
statics of the library only and has `journal_heap::LOG` in the module area; `keeper_one` keeps `COUNT`, `LOG` and
`UPGRADES`, which have no address in the module area, and has `CALLS` there with the bytes of 500 and
`keeper_two` with those of 700; `keeper_eight` keeps two statics and has `COUNT` in the module area with the
bytes of 40; `locals_one` keeps `PAIR`, without a hash, and one thread local, and has the other thread local
after the last static of the module area, at the same address as `locals_two`. The check
`ok dump (NAME, kept statics by name)` now expects no kept static of `counter_kept`, as of `hello_kept`.

**Refusals.** `bazel test` has six more tests, three crates on both paths:

| Crate | The tool's line |
|---|---|
| `refuses_kept_thread_plain` | `a thread local of 1000000 bytes ends beyond the room that this kept module has for what it doesn't keep, 982848 bytes` |
| `refuses_kept_inside` | `` `persist::Kept` inside another type keeps nothing: it has to be the static's whole type `` |
| `refuses_kept_thread_inside` | The same, for a thread local whose type is an array of `Kept` |

The line for a static that does not fit the module area says "for what it doesn't keep" where it said "for the
statics that aren't kept". `refuses_kept_drop_own` gives a name to drop to `keeper`, version one, which keeps it;
`counter` no longer keeps the static that the test named. `refuses_kept_names`, the test of the review of step 3,
expects 1,000,328 bytes where it expected 1,000,400: `counter` keeps no static, so the tool's own data has one
name fewer.

## The new checks fail where they should

**On the tool as it was.** The tool built from the sources of the step's base, with this step's canisters, cases
and checks:

- It builds 20 of the 21 kept modules. `keeper_eight_drops` is refused: `--drop keeper::COUNT: the module keeps a
  static of this name`.
- 94 of the kept section's 384 cases fail: 43 of `ke`, 27 of `kt`, 9 of `kj`, 6 of `kn`, and 3 each of `kc`, `k3`
  and `kl`. `CALLS` is 502 after the upgrade and not 500, the draft is still there, the count of `counter_kept` is
  kept, and the thread local without the mark has its 3.
- The dump checks of `keeper`'s versions and of what is kept fail. That of `rooms`' versions passes.
- 5 of the 13 refusals are not as the tests expect them: the three new crates are built, and two lines have other
  words or another number.

**With one fault at a time.** The experiment's script puts one mistake at a time into the tool's sources or into
the kept runtime: the 67 of step 3, in the words of this step's code, and 19 new ones. For each it builds the
tool, builds the 21 kept modules with it on the default path, and runs the kept section's 384 cases, the dump
checks and the 13 refusals. Before the pass and after it the tool as it is passed all of them. The pass ran in
two parts, 43 mistakes in each, with a pause for the checks of the base; the tool's sources, the canisters and
the cases were the same in both.

85 of the 86 mistakes are found: 69 by cases, 16 by another check alone. The one that is not found is no mistake
any more, and is explained after the table.

| The fault | Cases that fail | The other checks |
|---|---|---|
| **The kept runtime's `begin`** | | |
| It does not compare an entry's address with the end of the block before it | 0, and the run stops after 282 cases | pass |
| It takes an entry at an address that is no multiple of 8 | 1 | pass |
| It does not compare an entry's address with the area's end | 2 | pass |
| It takes an entry that starts within the area and ends beyond it | 1 | pass |
| It does not compare the name's length with the room | 1 | pass |
| It takes an alignment of 0 | 1 | pass |
| It takes an alignment that is no power of two | 1 | pass |
| It does not compare the static's address with the place after the name | 1 | pass |
| It does not compare the static's address with the area's end | 1 | pass |
| It does not compare the static's size with the room | 1 | pass |
| It leaves the marks of the module before | 34 | pass |
| **`find`** | | |
| It compares the names' lengths and not their bytes | 142 | pass |
| It takes an entry whose name starts with the module's name | 15 | pass |
| It does not compare the sizes | 38 | pass |
| It does not compare the alignments | 48 | pass |
| It does not compare the hashes of the first bytes | 6 | pass |
| It compares the hashes for every static | 11 | pass |
| It does not mark the entry | 131 | pass |
| **`sweep`** | | |
| It refuses a static of the library that the module does not name | 13 | pass |
| It drops nothing | 66 | pass |
| It drops every static that the module does not name | 48 | pass |
| It neither drops nor refuses | 44 | pass |
| A dropped entry stays in the list | 43 | pass |
| It compares the lengths of the names to drop and not their bytes | 2 | pass |
| It looks at the first name to drop only | 14 | pass |
| **`add`** | | |
| It does not write zeros for the static's bytes | 10 | pass |
| It takes a room as far as the area's end, whatever entry follows | 198 | pass |
| It takes the room after the last entry only | 5 | pass |
| It does not link the new entry | 146 | pass |
| The new entry has no next entry | 3 | pass |
| It does not write the name | 144 | pass |
| It does not write the hash | 121 | pass |
| It does not write the flags | 13 | pass |
| **The start function and the guard** | | |
| It does not call `begin` | 35, and the run stops after 282 cases | pass |
| It does not call `sweep` | 44 | pass |
| It does not copy an added static's first bytes | 12 | pass |
| It copies each run to the static's first byte | 40 | pass |
| It does not compare the format's number | 14 | pass |
| It does not compare the old length with the area | 1 | pass |
| It does not write zeros behind a shorter module area | 1 | pass |
| It does not write its length into the head | 1 | pass |
| A memory is new without a look at its size | 1 | pass |
| A memory is new without a look at the head's four words | 4 | pass |
| A memory is new without a look at the head's last word | 1 | pass |
| The guard does not look at the word of a new memory | 28 | pass |
| The guard does not call the canister's own function | 10 | pass |
| **What the tool says of a static** | | |
| No static has to start as it started | 6 | the dump check of `keeper`'s versions fails |
| Every static has to start as it started | 12 | the dump checks of `keeper`'s versions and of `rooms`'s versions and of what is kept fail |
| The hash is over no byte | 6 | the dump check of `keeper`'s versions fails |
| No static is of the library | 13 | pass |
| Every static is of the library | 35 | pass |
| The kept statics are in the order of reach | 32 | 16 of 21 dumps are not by name, the dump checks of `keeper`'s versions and of `rooms`'s versions and of what is kept fail |
| The thread locals are in the order of reach | 0 | 11 of 21 dumps are not by name |
| The names to drop are in the order of the command | 0 | the dump check of `rooms`'s versions fails |
| A name to drop that is given twice is there twice | 0 | the dump check of `rooms`'s versions fails |
| **What the tool refuses** | | |
| It takes a pointer to a kept static in a first value | 0 | 1 of 13 refusals is not given |
| It takes a kept static that starts with a pointer to a static | 0 | 1 of 13 refusals is not given |
| It takes `--drop` of a static that the module keeps | 0 | 1 of 13 refusals is not given |
| It takes `--drop` of a static of the library | 0 | 1 of 13 refusals is not given |
| It takes any word for a name to drop | 0 | 1 of 13 refusals is not given |
| It does not compare the kept statics with the kept area | 0 | 1 of 13 refusals is not given |
| It does not compare the other statics with the module area | 0 | 1 of 13 refusals is not given |
| **What a kept module keeps (this step)** | | |
| Every static of the library is kept, the ones that are not writable too | 24 | the dump checks of `keeper`'s versions and of `rooms`'s versions fail, 1 of 13 refusals is not given |
| No static of the library is kept | 4 | the dump checks of `keeper`'s versions and of what is kept fail |
| Every writable static of the canister is kept, and every thread local, as in step 3 | 94 | the tool builds 20 of 21 modules, the dump checks of `keeper`'s versions and of what is kept fail, 2 of 13 refusals are not given |
| It takes the mark inside another type | 0 | 2 of 13 refusals are not given |
| The mark is `ic0::Kept` | 180 | the tool builds 19 of 21 modules, the dump checks of `keeper`'s versions and of `rooms`'s versions and of what is kept fail, 7 of 13 refusals are not given |
| The mark is any type whose name ends with `::Kept` | 3 | the dump check of what is kept fails |
| The walk for the mark does not look at an array's elements | 0 | 1 of 13 refusals is not given |
| The walk for the mark does not look at a struct's fields | 0 | 1 of 13 refusals is not given |
| The walk for the mark takes any struct for it | 239 | the tool builds 12 of 21 modules, the dump checks of `keeper`'s versions and of what is kept fail, 3 of 13 refusals are not given |
| Any struct is the mark, as a static's whole type | 94 | the tool builds 20 of 21 modules, the dump checks of `keeper`'s versions and of what is kept fail, 3 of 13 refusals are not given |
| A kept static has an address in the module area too | 118 | the tool builds 19 of 21 modules, the dump checks of `rooms`'s versions and of what is kept fail, 1 of 13 refusals is not given |
| A kept thread local has an address in the module area too | 0 | the dump check of what is kept fails |
| It does not compare the thread locals that are not kept with the module area | 0 | 1 of 13 refusals is not given |
| A thread local that is not kept takes no room: the next one, or the end, is at its address | 3 | pass |
| Every thread local is kept | 3 | the dump check of what is kept fails, 1 of 13 refusals is not given |
| No thread local of the canister is kept | 3 | the dump check of what is kept fails, 1 of 13 refusals is not given |
| **The review of step 3, and cells in an array** | | |
| It does not compare the tool's own data with the module area | 0 | 1 of 13 refusals is not given |
| An array of no elements has its element as a part | 6 | the dump check of `keeper`'s versions fails |
| The walk for a cell does not look at an array's elements, at a `Simd`'s or into a `MaybeUninit` | 4 | the dump check of what is kept fails |
| **The module** | | |
| It has no custom section | 199 | pass |
| It has no start function | 282 | pass |
| The memory's first size is what the data and the stack need | 365 | pass |
| The code reads the next static's slot | 100 | pass |
| The kept runtime has a static of its own, which step 3 kept | 0 | pass |

**The kept runtime with a static of its own** was refused in step 3, for every module: the static was writable, so
it was kept, and the runtime runs before a kept static has an address. In this step the static has no mark and
the runtime's crate is not one of the library's, so the static is not kept. It is in the module area, which the
start function writes before it calls the runtime, and all 384 cases pass with it. The tool's refusal of a kept
static in the runtime's code is still there; only a static with the mark would reach it, and the runtime does not
know `persist`.

Two mistakes stop the run, as in step 3: without the comparison with the block before, and without `begin` at
all, an entry that is its own next entry is a list without an end. The start function does not come back, and the
runner gives up on the upgrade, at case 283 of the 384.

## What PocketIC 15.0.0 showed

- **A static that is not kept has its first value after an upgrade**, also where the old module wrote it and the
  new module is the same one, and a thread local that is not kept is zeros. The start function writes the module
  area at every start; nothing else is needed for it.
- **What such a static owned stays allocated.** After an upgrade from `keeper`, version one, a new draft of 4,096
  bytes is at 6,819,840, and the one before it was at 6,815,744. After an upgrade from version two, whose
  `canister_pre_upgrade` empties the draft, the new draft is at the address of the one before, 6,823,936, three
  times in a row.
- **The heap goes on where a module keeps nothing of its own.** `journal_heap_kept` has no kept static of the
  canister, and after an upgrade its log is empty and the allocator's state is the memory's: the cases fill the
  log anew and get the sums of the new bytes.
- **A memory of step 3 is taken.** The kept modules as the step's base builds them, upgraded with `keep` to this
  step's, in a trial that is not among the cases:

| From step 3's module | To | What happened |
|---|---|---|
| `keeper_one`, with a count of 12 and a log of 800 bytes | This step's `keeper_one` | Taken. The count is 12, the log has its 800 bytes, `UPGRADES` is 1 and `CALLS` is 500 |
| `counter_kept`, with a count | This step's `counter_kept` | Refused: `kept: the memory has a static that this module neither has nor drops: counter::COUNT` |
| The same | `counter`, built by this step's tool with `--kept --drop counter::COUNT` | Taken. The count is 0. `counter_kept` takes the memory after it |
| `journal_heap_kept`, with a log of 20 bytes | This step's `journal_heap_kept` | Refused, with `journal_heap::LOG` |
| The same | `journal_heap`, built with `--kept --drop journal_heap::LOG` | Taken. The log is empty, and ten new bytes have the sum 45. `journal_heap_kept` takes the memory after it |

So a canister of step 3 comes to this step with its state where its statics get the mark, and has to say
`--drop` once for each of its statics that the new module no longer keeps.

## What this step does not check

- **What a canister calls `Persist`.** An `unsafe impl Persist` is the author's word, and the tool cannot see it.
  The tool refuses a kept static's first value that holds an address. It does not find an address that the code
  writes into a kept value later, a function pointer there, or a `dyn` value. That is step 5.
- **A type that changed.** A kept static whose type has another layout under the same name, size and alignment is
  read as the new type, as in step 3. The fingerprint of step 5 is for that.
- **What a static that is not kept owned.** It stays allocated on the kept heap unless the old module's
  `canister_pre_upgrade` frees it. The tool says nothing of it.
- **A `Kept` behind a pointer**, such as an element of a `Vec`, is not refused, and means nothing.
- **The library's `std`.** No canister of this folder has it among its crates, and `Persist` is not implemented
  for its `String` and maps.
- **The cost of a slot** is step 3's and stays: a kept static's address is loaded from its slot. It is accepted
  for now; [Sizes and cost](#sizes-and-cost) has what this step measured of it.
- **A newer system than PocketIC 15.0.0**, and what an upgrade costs: the runner has no word for the instructions
  of an upgrade, as in step 3.
- `canisters/vectors.sh` and `canisters/vectors-spec.sh` were not run: they need a clone of Candid's repository,
  and this step changes nothing that they read.

## Sizes and cost

| Module | Without `--kept` | With `--kept`, step 3 | With `--kept`, this step |
|---|---|---|---|
| `hello`, as the tool writes it | 187 | 4,351 | 4,351 |
| `hello`, after `wasm-opt` | 146 | 1,700 | 1,700 |
| `counter`, as the tool writes it | 5,072 | 9,373 | 9,234 |
| `counter`, after `wasm-opt` | 3,167 | 5,555 | 4,706 |
| `journal_heap`, as the tool writes it | 199,760 | 88,325 | 88,180 |
| `journal_heap`, after `wasm-opt` | 37,063 | 41,964 | 41,887 |
| `keeper`, the idle version, as the tool writes it | | 9,163 | 9,193 |
| `keeper`, the idle version, after `wasm-opt` | | 5,408 | 5,408 |

`counter` and `journal_heap` are smaller than in step 3 because each keeps one static fewer: its own. The idle
version of `keeper` has the same three kept statics as in step 3, now with the mark: 30 bytes more as the tool
writes it, and the same size after `wasm-opt`. On the default path the mark costs nothing at all in `rooms`: its
five modules have the bytes of step 3, as the MIR optimizer takes `Kept`'s `deref` away. `keeper`, version one, is
82,677 and 38,992 bytes where it was 81,492 and 38,211: it has two more statics and five more methods.

**The cost of a slot goes with the mark.** `fill_count` of `journal_heap` pushes 100,000 bytes onto its log and
replies the instructions of the message. In this step the log has no mark, so it is in the module area and its
address is a constant again. On PocketIC 15.0.0, in one run:

| Build, and call | Without `--kept` | With `--kept`, step 3 | With `--kept`, this step | The log with the mark, a trial |
|---|---|---|---|---|
| The release build, first call on a new canister | 4,889,301 | 5,589,631 | 4,889,637 | 5,589,631 |
| The release build, second call | 4,701,870 | 5,401,896 | 4,701,870 | 5,401,896 |
| The release build, ten bytes | 2,308 | 2,404 | 2,308 | 2,404 |
| No `wasm-opt`, first call | 8,009,520 | 8,009,658 | 8,009,672 | 8,009,658 |
| No `wasm-opt`, second call | 7,802,460 | 7,802,478 | 7,802,460 | 7,802,478 |
| No `wasm-opt`, ten bytes | 3,208 | 3,226 | 3,208 | 3,226 |

The first call of this step's module takes 336 instructions more than the module without `--kept` on the release
build, and 152 more without `wasm-opt`: the heap's own statics are kept, and the first call is the one that
sets the heap up. After that the counts are those of the module without `--kept`.

The last column is a trial that the tree does not keep: `journal_heap` with `persist::Kept` on its log, built with
`--kept`. It has the counts of step 3's module to the instruction, and as many bytes: 88,325 as the tool writes
it and 41,964 after `wasm-opt`. So the slot's cost, 7 instructions for each byte of this loop on the release
build, is what a static pays for being kept, and the mark adds nothing to it. The cost is accepted for now. To
take it away the load has to carry the field's offset, which the encoder does not write today.

Not measured: what an upgrade costs, as in step 3. The start function copies the module area at every start, and
that area now holds the canister's statics without the mark and the thread locals without it, so its length grows
with them. The data segment of `journal_heap_kept` is 1,821 bytes where it was 1,862, and that of `keeper`, version
one, 2,023.

## Same bytes

The step's base, `wasm-backend` at 4c6b8b97d, builds 265 files that are modules or dumps. This step's tree builds
273.

| Files | Of them |
|---|---|
| 231 that are not kept modules | 231 have the bytes that they had |
| 34 of step 3's 17 kept modules, on two paths | 7 have the bytes that they had: `hello_kept` on both paths, and the five modules of `rooms` on the default path. 27 have other bytes |
| 8 new | `keeper_eight`, `keeper_eight_drops`, `locals_one` and `locals_two`, on two paths |

**Rule R18's exception for this step: the kept modules.** `counter_kept` and `journal_heap_kept` keep less. The
modules of `keeper` have the mark on their statics, and versions one and two have more statics and methods. The
modules of `rooms` have the mark and nothing else new, and differ on the plain path only, where `Kept`'s `deref`
is a function that is called.

**The dumps.** The tool's dumps of every program and canister without `--kept`, on both paths, are the same at
the base and at this step's tip: 226 dumps, 440,942 lines.

## Checks at the tip

On the step's tree, built on `wasm-backend` at 4c6b8b97d.

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...` | passes, and checks the typing, the contracts and the theorem of `mir_to_wasm_proved` |
| `bazel test //tools/wasm/...` | 329 pass: 323 that were there and 6 new. In the last run 43 ran and 286 came from Bazel's cache |
| `tests/check.sh` | 397 ok, 0 failed, as before the step |
| `canisters/check.sh` | 3425 ok, 0 failed: 3040 at the base, and 385 more |
| The runner's unit tests | pass, within `canisters/check.sh`. The runner did not change |
| `canisters/measure.sh` | `ok measure`, status 0 |
| `canisters/vectors.sh`, `canisters/vectors-spec.sh` | not run |

The 6 new tests are the three new crates that the tool refuses, on two paths each. The 385 more lines of
`canisters/check.sh`: 86 more cases in each of four builds, `ok valid` for four modules in each of four builds, 4
of determinism, 16 of the kept parts and 5 of the dumps.

The base was built and checked the same way before the step was moved onto it: 323, 397 and 3040.

Tools: `wasm-tools` 1.264.0, `wasmtime` 51.0.2, `wasm-opt` 133, PocketIC 15.0.0, Cargo 1.97.0.

**The prover takes this step's changes to `src/` as they are.** `bazel build //tools/wasm/...` checks the typing,
the contracts and the theorem of `mir_to_wasm_proved` with the changed sources, and nothing was changed for it:
no `proved = False`, no `unproved`, no axiom. The new code has no contract of its own. `persist` is built with
`proved = False`, as every canister's crate is.

Not tested: an upgrade without a word from a module with the section to one without it; a newer system than
PocketIC 15.0.0; the cost of an upgrade. `canisters/vectors.sh` and `canisters/vectors-spec.sh` were not run:
nothing that they use changed.

## For `BACKEND.md`

1. **What a kept module keeps** is no longer "every writable static and every thread local". It keeps the
   canister's statics and thread locals whose type is `persist::Kept<T>`, and of the library's and the page
   runtime's crates the writable statics and the thread locals, as before. Every other static of the canister is
   in the module area and has its first value after every start, and every other thread local is zeros there. The
   table under [The design](#the-design) has the rows.
2. **The mark is known by its name**, `persist::Kept`, as an import is known by `ic0_...`. The name is
   `kept::MARK` in `src/kept.rt`. The type is in the crate [`canisters/persist.rt`](canisters/persist.rt), with
   the marker trait `Persist`. `canisters/ic0.rt` is not changed.
3. **The list of the library's crates** of step 3, whose statics are never dropped, is now also the list of the
   crates whose statics are kept without a mark. A crate that is added to the library and has state that the heap
   needs has to be added there.
4. **The module area of a kept module** holds the tool's own data, then the statics that are not kept, then the
   thread locals that are not kept, each group in the order in which the code reaches them. The thread locals'
   zeros are in the data segment.
5. **Rule R32 is not touched.** The areas, the record and the start function are step 3's, and the format's
   number stays 2. A memory of a module of step 3 is taken by a module of this step; the canister's statics that
   step 3 kept and that have no mark are dropped by name.
6. **Rule R18, this step's exception**: the kept modules. Of the 34 files of step 3's 17 kept modules, 27 have
   other bytes; the seven that do not are `hello_kept` on both paths and the five modules of `rooms` on the
   default path. No other file changed.
7. **Refusals of `canister --kept`**, new: a thread local that is not kept and does not fit the module area; the
   mark inside the type of a static; the mark inside the type of a thread local. Changed in its words: a static
   that does not fit the module area ends "beyond the room that this kept module has for what it doesn't keep".
8. **`--drop NAME`** is still refused for a static that the module keeps. It is taken for a static that the
   module has and does not keep, which is how a mark is taken off.
9. **What nothing checks**: an `unsafe impl Persist` of the canister's own. The tool cannot see it in the MIR.
   The tool's check is step 3's, on first values. Step 5 is to walk the types of the kept statics.
10. **A kept module with `canister_pre_upgrade`** is tested now: `keeper`, version two, frees there what a static
    that is not kept owns.
11. **Rule R19, rule R33**: the table of the system's functions and the encoder are not touched. The step adds no
    method to `Code` and no call of one.
12. **The counts** at this step's tip are 329 tests, 397 lines of `tests/check.sh` and 3425 of
    `canisters/check.sh`. New for the table of the canisters: the crate `persist`; `keeper_eight` and
    `keeper_eight_drops`; `locals_one` and `locals_two`; and the crates `refuses_kept_thread_plain`,
    `refuses_kept_inside` and `refuses_kept_thread_inside`. `refuses_kept_names` expects 1,000,328 bytes.
13. **The sizes and the counts of `fill_count`** of the kept modules of `counter` and `journal_heap` are other
    numbers now, since neither keeps a static of its own: [Sizes and cost](#sizes-and-cost). The cost of a slot is
    what a static with the mark pays, and a static without it pays nothing.
14. **A static of the kept runtime's own** is no longer kept, so the tool no longer refuses every module for it.
    The refusal of a kept static in the runtime's code is still in `src/lower.rt`, and nothing reaches it.
15. **A crate with a `Kept` static** needs `const_eval = True` in its Bazel rule: the static's first value is a
    call of `Kept::new`, which the compiler evaluates.
