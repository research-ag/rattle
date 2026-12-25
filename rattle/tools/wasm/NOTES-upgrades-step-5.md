# Upgrades that keep state, step 5: the types of what is kept

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade
([`NOTES-upgrades-step-2.md`](NOTES-upgrades-step-2.md), [`NOTES-upgrades-step-3.md`](NOTES-upgrades-step-3.md),
[`NOTES-upgrades-step-4.md`](NOTES-upgrades-step-4.md)). In step 4 the canister says which of its statics are
kept, and nothing looked at their types: a module took a memory's static if it had the name, the size and the
alignment, and `Persist` was the author's word. This step adds two checks of the types.

- **At an upgrade, the fingerprint.** The record has a hash of the type of each kept static, and of every type
  that the type names, also behind a `Box` or a `Vec`. A module that has a static with another type than the
  memory's is refused, with the static's name.
- **At the build, the pointers.** The tool refuses a kept static of the canister whose type holds a pointer that
  is not a `Box`'s or a `Vec`'s: a reference, a borrowed slice or text, a raw pointer, a function pointer.

```
kept: static shapes::HEAD, 16 bytes, aligned to 8, slot 13 at 1114216: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
kept: type of shapes::HEAD, fingerprint 41e1647305156651
kept:   t0 = persist::Kept<t1>, 16 bytes, aligned to 8: (t1 at 0)
kept:   t1 = ic0::State<t2>, 16 bytes, aligned to 8: (t6 at 0)
kept:   t2 = core::option::Option<t3>, 8 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t3 at 0)
kept:   t3 = alloc::boxed::Box<t4, t5, impl>, 8 bytes, aligned to 8: (NonNull at 0, t5 at 8)
kept:   t4 = shapes::Item, 16 bytes, aligned to 8: (U64 at 0, t2 at 8)
kept:   t5 = alloc::alloc::Global, 0 bytes, aligned to 1: ()
kept:   t6 = core::cell::ref_cell::RefCell<t2>, 16 bytes, aligned to 8: (t7 at 0, t8 at 8)
kept:   t7 = core::cell::UnsafeCell<U32>, 4 bytes, aligned to 4: (U32 at 0)
kept:   t8 = core::cell::UnsafeCell<t2>, 8 bytes, aligned to 8: (t2 at 0)
```

These are the lines of `dump-canister --kept` for `static HEAD: Kept<State<Option<Box<Item>>>>`. The fingerprint is
the hash of the nine lines after it. Without `--kept` the tool writes the bytes that it wrote before.

## Where the step stands

The steps are listed in [`NOTES-upgrades-step-1.md`](NOTES-upgrades-step-1.md). Steps 0 to 4 are in
`wasm-backend`. This step is built on `wasm-backend` at 7464c7f2f, which has step 4 and the steps A4 to A9 of the
backend's proof, on a branch of its own, `wasm-backend-upgrades-step-5`.

Step 6 is the ledger as a kept module. It will show which types of the library a real state needs among the
owners that the pointer check knows.

**Where the step differs from the plan** of the design report and of step 4's notes:

- **The record's format has the number 3, and a memory of steps 3 and 4 is refused.** A canister that runs a kept
  module of step 3 or 4 cannot be upgraded to a module of this step with its state: it stays on its module, or
  is reinstalled with the new one, which drops the state. An upgrade with `replace` is no way: the guard of a
  kept module refuses a memory that is not a kept module's. An entry has one more word, and an entry's name
  follows it at once, so an entry of eight words has no room for a ninth where it is, and nothing converts a
  record. The kept modules of this folder's tests are the only ones that I know of. A record that takes a
  memory of step 4 is another design, which I did not build: the entry stays eight words, the fingerprint goes
  into the word that `begin` and `find` use as their mark, the mark becomes a bit of the flags, and a memory of
  step 4 gets its fingerprints at its first upgrade, which is then not checked for the types.
- **The fingerprint is of what the tool lays out, and not of the source's definitions.** The MIR has no names of
  fields and no source text, so the hash is of the type's name, its generic arguments, its size, its alignment,
  its tag, and each field's type and offset. Two fields of one type that change places are not seen.
- **No crate is pinned.** The plan was that a type which holds a pointer pins every definition of its crate and of
  the crates below it, since a MIR pointer does not name what it points to. This step does not: what a `Box` or a
  `Vec` points to is described through the generic argument, and a canister's kept type cannot hold another
  pointer. The library's own kept statics do hold raw pointers, into the heap, and what is behind those is not
  in any fingerprint. [What this step does not check](#what-this-step-does-not-check) has what that leaves open,
  and [For `BACKEND.md`](#for-backendmd) the rule that I propose for it.
- **There is no word that takes a memory whose fingerprint differs.** A type changes through a new static and a
  conversion in `canister_post_upgrade`: versions nine and ten of `shapes` are the example, and the cases run it.
- **The pointer check goes by a list of two owners**, `Box` and `Vec`, the pointer-holding types that `persist`
  implements `Persist` for. A type of the library that holds a pointer of its own and is neither of the two is
  refused in a kept static of a canister: a boxed slice, a boxed `dyn`, the maps of `std`, `Rc`. One that owns
  its memory through a `Box` or a `Vec` is let through, as `String` is, a `Vec<u8>` inside ([What this step does
  not check](#what-this-step-does-not-check)). The plan named three refusals, a borrowed string, a bare pointer
  and a function pointer; the tests have those, a pointer behind a `Vec`, and a thread local.
- **The library's statics are not checked for pointers**, and have fingerprints like the canister's.

## The design

### The fingerprint

**What it is the hash of.** `types::describe` writes a line for the static's type and for each type that it
names, at the first sight of each, so that line `N` is of the type `tN`. The fingerprint is FNV-1a of 64 bits
(offset basis `cbf29ce484222325`, prime `100000001b3`) of the lines, each with a line feed after it: the hash
that step 3 has for a static's first bytes. `dump-canister --kept` prints the lines and the fingerprint after each
kept static, so the fingerprint of a static can be computed again from the dump, and `canisters/check.sh` does.

| A type | Its line, or how another line names it |
|---|---|
| A struct or an enum | `tN = NAME<ARGUMENTS>, SIZE bytes, aligned to ALIGN`, then `, tag of SIZE bytes at OFFSET` if it has a tag, then `: ` and its variants with ` \| ` between them. A variant is `(TYPE at OFFSET, ...)`, its fields in the order of their declaration; with a tag it has the tag's number before it, or `other` for the variant that every other number stands for |
| An array | `tN = [TYPE; COUNT], SIZE bytes, aligned to ALIGN` |
| The compiler's `MaybeUninit` | `tN = MaybeUninit<TYPE>, SIZE bytes, aligned to ALIGN` |
| A tuple | A struct to the compiler, with a name that goes by the number of the fields: `generated_5515cc7a453fbe40<U16, U16>` |
| A number, a `bool`, a pointer | No line: its name in the MIR, `U64`, `I64`, `Bool`, `RawPointer`, `NonNull` |
| A number among the generic arguments | No line: the number, as the 3 of `shapes::Grid<3>` |
| A witness among the generic arguments | No line: `impl`. It is code, and no part of a value |

**What a type names**: the types of its fields, an array's element, what a `MaybeUninit` holds, and its generic
arguments. A pointer has no type of what it points to, in the MIR, and the generic argument of a `Box` or a `Vec`
is that type: `HEAD`'s lines above have `shapes::Item`, which no field of the static names, because `Box<t4, ..>`
does. `Item` names the `Option` of the `Box` again, as `t2`: a type that names itself has one line.

**A type that names no end of types** is refused. `struct Nest<T> { value: T, next: Option<Box<Nest<Vec<T>>>> }`
is one: a `Nest<u8>` names `Nest<Vec<u8>>`, which names `Nest<Vec<Vec<u8>>>`, and so on, each a type that the
lines do not have yet. The compiler takes it, since it lays a `Nest<u8>` out without the type behind the `Box`.
`describe` stops at `types::MOST_TYPES`, 1,024 lines, with an error that names the static; the largest type of
`shapes` has ten. `holds_pointer` has the same bound on the structs, enums, arrays and `MaybeUninit`s that it
looks at. The review of the pull request found this: [After the review](#after-the-review).

**What changes a fingerprint, and what does not.** `shapes` has a version for each row that is refused:

| Change | Seen? | The lines |
|---|---|---|
| A field of another type, at the same size and alignment of the whole: two `u32` for a `u64` | Yes (version two) | `(U32 at 8, U32 at 12, U64 at 0)` and `(U64 at 0, U64 at 8)` |
| One more field in a type that is on the heap, behind a `Box` | Yes (three) | `shapes::Item, 16 bytes ...` and `24 bytes` |
| Another field in the element of a `Vec` | Yes (four) | `shapes::Row, 8 bytes, aligned to 4: (U32 at 0, U32 at 4)` and `aligned to 8: (U64 at 0)` |
| One more variant | Yes (five) | `0 () \| 1 (U32 at 4)` and `0 () \| 1 (U32 at 4) \| 2 ()` |
| Another name of a type, and the same fields | Yes (six) | `shapes::Pair` and `shapes::Couple` |
| A signed number for an unsigned one | Yes (seven) | `(U64 at 0)` and `(I64 at 0)` |
| The same fields at other offsets, by `#[repr(C)]` | Yes (eight) | `(U32 at 8, U32 at 12, U64 at 0)` and `(U32 at 0, U32 at 4, U64 at 8)` |
| Another name of a field, or of a variant | No | The MIR has neither name |
| Two fields of one type that change places | No | The lines are the same |
| A method, a constant, the code | No | |
| The first value | No, and for a static without a cell the hash of step 3 sees it | |

A renamed type is refused though its values are laid out as they were: the tool can't tell it from another type
with the same layout, and the name is the only thing that tells `Meters` from `Feet`.

**Whose types.** Every kept static and thread local has a fingerprint, the library's and the page runtime's too.
So a library whose allocator keeps its state in other types is refused by a memory of the library before it.
The fingerprints of the library's statics go by the library's types alone, and are the same in the ten versions
of `shapes`.

**The lines of a canister's static name types of the library.** `HEAD`'s have `ic0::State`, `RefCell`,
`UnsafeCell`, `Option`, `Box` and `Global`. So a change of one of those in the library, or of how the compiler
lays one out, changes the fingerprint of every static that has such a part, and no module built after the change
takes a memory from before it. That is what the fingerprint is for, since the value would be read wrongly. It also
means that such a memory cannot be converted by the way of versions nine and ten, which needs the old type in the
new module: its state has to be written out by the old module and read by the new one, which is route B of the
design report and step 7.

**Where it is.** The ninth word of an entry of the record, and the seventh of a descriptor in the module's own
data. The kept runtime's `find` compares the two, after the size and the alignment and before the first bytes:

| The memory has a static of the name, and | The start function |
|---|---|
| another size or alignment | traps: `kept: a static of the memory has another size or alignment in this module: NAME` |
| the same, and another fingerprint | traps: `kept: a static of the memory has another type in this module: NAME` |
| the same, the module's static has no cell, and it starts with other bytes | traps: `kept: a static of the memory starts with another value in this module: NAME` |
| none of these | gives the static the address that the memory has for it |

`add`, which makes the entry of a static that the memory does not have, writes the fingerprint.

### The record's format, number 3

An entry is nine words, 72 bytes: `NEXT`, `SEEN`, `ADDRESS`, `SIZE`, `ALIGN`, `FLAGS`, `START`, `LENGTH` and
`TYPE`, the name after them, and the static's bytes at its alignment. A descriptor is seven words, 56 bytes. With
the slot, a kept static takes 64 bytes and its name of the module area, 8 more than in step 4, and 72 bytes and
its name of the kept area before its own bytes.

Rule R32 asks for a new number when the record changes, and this is one. A module of this step refuses a memory
whose record has the number 2 or 1, and a module of steps 3 and 4 refuses a memory of this step, each with
`kept: the memory's record has another format than this module's` and whatever its statics are.

A kept static has less room than in step 4 for the same name: the kept area has 2,097,120 bytes after the
head, and a static's block is its entry, its name and its bytes, which start at the static's alignment after the
name. The entry is at a multiple of 8 and is 8 bytes longer. So after an entry at the same address a static
aligned to 8 bytes or less starts 8 bytes later, and the largest that fits is 8 bytes smaller. One aligned to 16
bytes, the largest alignment that the tool has, starts where it did or 16 bytes later, by the length of its
name. A thread local is placed the same way, and each kept static before one moves it by its own entry's 8
bytes more. `refuses_kept_edge` has a static of 2,097,026 bytes, aligned to 1, with a name of 23 bytes: one
byte more than fits.

### The pointer check

**What it refuses.** `types::holds_pointer` walks the type of each kept static and thread local of the canister:
through fields, the elements of an array that has any, and `MaybeUninit`. A `RawPointer` or a `NonNull` there is
refused, and the error names where it is. In the MIR a reference, a borrowed slice or text and a function pointer
are such pointers, or structs of the library that hold one.

**What it lets through.** The library's types `alloc::boxed::Box` and `alloc::vec::Header`, which is where a
`Vec` has its pointer. The check does not look at their own fields. It goes on in their generic arguments, since
what they point to is of those types: a `Vec<&'static str>` is refused for the reference that each element is.

```
error: refuses_kept_behind::LINES: unsupported MIR: the type of what is kept holds a pointer that isn't a `Box`'s
or a `Vec`'s, in `core::slice::RefSlice` in `core::str::RefStr` behind `alloc::vec::Header` in `alloc::vec::Vec`
in `refuses_kept_behind::Lines` in `core::cell::UnsafeCell` in `core::cell::ref_cell::RefCell` in `ic0::State` in
`persist::Kept`: an upgrade keeps the heap, and not a constant, a function or a static without the mark
```

The line is one line in the tool's output. The place reads from the pointer outwards, with `in` through a field
and `behind` through what an owner points to.

**Why these two.** They are the pointer-holding types that [`canisters/persist.rt`](canisters/persist.rt)
implements `Persist` for, and the list `types::OWNERS` and those two `impl`s have to say the same. The check does
not go by the trait: the MIR that the tool reads does not say which types a trait is implemented for. So it does
not need the author's word either. A canister that says `unsafe impl Persist` of a type with a reference in it is
refused all the same.

**Why not the library's statics.** The allocator's state is raw pointers into the heap: `heap::slots::WAITING` is
4,096 of them. The heap is kept, so they point to what is kept.

**What the check cannot see** is under [What this step does not check](#what-this-step-does-not-check): an
address in a number, and a `Box` or a `Vec` that unsafe code made of something that is not on the heap.

### How a kept value gets another type

Nothing converts a kept value, and no word takes a memory whose fingerprint differs. A canister changes the type
of a kept value in two versions, by the rules of step 3:

1. A version that has the static with the type that it had, and a new static of the new type, under a new name.
   Its `canister_post_upgrade` moves the value, once. The tool's guard calls it after the start function, and only
   in an upgrade that kept the memory.
2. A version without the old static, in a module that drops it by name.

`shapes`, versions nine and ten, do this with `PAIR` and `WIDE`. Version ten on a memory of version one is taken
too, and then the old value is lost: that is what `--drop` says.

**The hook runs at every upgrade that keeps the memory**, also at one that finds no old value: when the first
version was installed new, and when the old static was dropped before and is new again. So the new static says
whether it has the value that counts, and a write to it says so too: `WIDE.moved` is set by the move and by
`add`, in both versions. As the step was first pushed, only the move set it, and an upgrade to version nine
copied a new, empty `PAIR` over what `add` had written: [After the review](#after-the-review).

## What changed

| File | What |
|---|---|
| [`src/types.rt`](src/types.rt) | `names`, the names of the types that the units declare. `describe`, the lines of a type. `holds_pointer`, and `OWNERS`. `MOST_TYPES`, the bound of both |
| [`src/statics.rt`](src/statics.rt) | `lay_out` describes each kept static and thread local, keeps the lines in its `Item`, and collects an error for each of the canister's that holds a pointer. The room of a kept static goes by the entry's new length |
| [`src/kept.rt`](src/kept.rt) | The format's number is 3. `ENTRY` is 72 and a descriptor 56 bytes. `fingerprint`. The descriptor's seventh word |
| [`src/dump.rt`](src/dump.rt) | The lines `kept: type of NAME, fingerprint ...` and `kept:   tN = ...` after each kept static |
| [`src/owned.rt`](src/owned.rt) | `arguments_of`, a type's generic arguments, behind the check that the table owns the type |
| [`runtime/kept.rt`](runtime/kept.rt) | An entry's ninth word and a descriptor's seventh. `find` compares them and traps with the new text. `add` writes the word |
| `canisters/shapes/` | New, in ten versions |
| `canisters/keeper/six`, `seven` | `MARK`, the static without a cell, is a struct of a number and an array of no cells, and `mark` replies the number. It was a struct with a raw pointer, which this step refuses |
| `canisters/refuses_kept_*.rt` | Seven new crates |
| `canisters/cases.txt`, `canisters/check.sh`, the `BUILD.bazel` files | The cases and checks under [Tests](#tests) |
| [`README.md`](README.md) | The section on kept modules, and the tests |

Not changed: the encoder, `src/lower.rt`, `defs.bzl`, `canisters/ic0.rt`, `canisters/persist.rt`, the runner,
`kept_peek.wat`, and the sources of every canister but `keeper`, versions six and seven.

In the five files of `src/` the step adds 292 lines and takes 21 away, and in the kept runtime 13 and 5; the
bound after the review adds 34 lines to `src/types.rt` and takes one away. The step adds no method to the
encoder's `Code` and no call of one.

## Tests

`canisters/check.sh` builds 31 kept modules, ten more than in step 4: the ten versions of `shapes`. The section
of the kept modules in `cases.txt` has 460 cases, 76 more: 55 as the step was first pushed, and 21 after the
review.

**`shapes`** has six kept statics, each of a type of its own: `PAIR`, a struct; `HEAD`, a list on the heap whose
items each own the next one in a `Box`; `ROWS`, a `Vec` of structs; `MODE`, an enum; `SCALE`, a struct without a
cell; and `GRID`, with a number among its generic arguments, a `MaybeUninit`, an array and a tuple. Each of the
versions two to eight differs from version one in one type, and leaves every static's size and alignment as
they are, so that the fingerprint alone tells them apart: the table under [The fingerprint](#the-fingerprint).

| Case | What it shows |
|---|---|
| `shapes_one` to `shapes_one`, after two calls of `add` | Taken. The pair, the list, the rows, the mode and the grid have their values: the list's items are where the memory has them |
| To each of two, three, four, five, six, seven and eight | Refused, with `PAIR`, `HEAD`, `ROWS`, `MODE`, `PAIR`, `SCALE` and `PAIR`. Version seven's `SCALE` also starts with another number, and the type is what the refusal names |
| After the seven refusals | The canister runs `shapes_one`, with what it had, and `add` goes on |
| To nine | Taken: `PAIR` has version one's type there. `all` gives the pair's numbers from `WIDE`, where `canister_post_upgrade` moved them |
| Nine to nine | `WIDE` has what it had, and not the pair's numbers again |
| To ten, whose module drops `PAIR` | Taken, and `WIDE` and the others are kept |
| Ten to one | Refused: the memory has `shapes::WIDE`, which version one neither has nor drops |
| Ten to nine | Taken. `PAIR` is new, and `WIDE` keeps its numbers |
| One to ten, on a new canister | Taken. The pair's numbers are lost, and the list, the rows and the mode are kept |
| That canister, after an `add` in version ten, to nine | Taken. `WIDE` has what `add` wrote: the `PAIR` of version nine is new, and is not moved over it |
| Nine installed new, an `add`, to nine; another `add`, to nine again | `WIDE` has what the calls wrote, both times |
| Ten installed new, an `add`, to nine | The same |
| A memory that version two made, to version one | Refused with `PAIR`. Version two takes it |

**The record's ninth word**, on the canister `kd` of `rooms`: `kept_peek` flips one bit of the fingerprint in the
entry of `rooms::A_BIG`, and `rooms_one` is refused for the type of `A_BIG`. With the entry's size changed too, it
is refused for the size. With both back it is taken. The cases of step 3 that walk the record's entries have the
addresses of entries of nine words.

**The format**, on `ke`: the head's second word is 3. With one bit of it changed it is 2, the number of steps 3
and 4, and the module is refused; so it is with 1, and with 3 back it is taken.

**The dumps.** `check.sh` has these new checks:

| Check | What it asks |
|---|---|
| `ok dump (NAME, the types of the kept statics)`, for each of the 29 kept modules that keep a static | Each kept static and thread local has its type after it, and each fingerprint is the hash of the lines after it. The script computes the hash itself, in the shell |
| `ok dump (shapes, versions)` | Each of two to eight has another fingerprint than one for the static whose type it changes, and the same for the five others. Two, six and eight differ from each other in `PAIR`. Nine has `PAIR` with one's fingerprint. Nine and ten have the same `WIDE`, and ten drops `PAIR`. The library's statics have the same lines in two to ten as in one. The lines of `HEAD`, `GRID` and `SCALE` are as they are written in the script, with `SCALE`'s fingerprint, and one line each of the types that the versions change |
| `ok dump (shapes_one, the plain path's types)` | `dump-canister-plain --kept` has the six types of `shapes` with the lines and the fingerprints of `dump-canister --kept`: a module of either path takes the memory of a module of the other |

**Refusals.** `bazel test` has fourteen more tests, seven crates on both paths. Five end with `: an upgrade keeps
the heap, and not a constant, a function or a static without the mark` after the place:

| Crate | The kept static | The place in the tool's line |
|---|---|---|
| `refuses_kept_borrowed` | A struct of an `Option<&'static str>`, in a `State` | ``in `core::slice::RefSlice` in `core::str::RefStr` in `core::option::Option` in `refuses_kept_borrowed::Title` in `core::cell::UnsafeCell` in `core::cell::ref_cell::RefCell` in `ic0::State` in `persist::Kept` `` |
| `refuses_kept_raw` | A struct of a number and of two `MaybeUninit<*const u8>` in an array, without a cell | ``in `core::mem::maybe_uninit::MaybeUninit` in `refuses_kept_raw::Mark` in `persist::Kept` `` |
| `refuses_kept_function` | A struct of an `Option<fn() -> u64>`, in a `State` | ``in `core::option::Option` in `refuses_kept_function::Hook` in `core::cell::UnsafeCell` in `core::cell::ref_cell::RefCell` in `ic0::State` in `persist::Kept` `` |
| `refuses_kept_thread_pointer` | A thread local: a struct of an `UnsafeCell<*const u8>` | ``in `core::cell::UnsafeCell` in `refuses_kept_thread_pointer::Last` in `persist::Kept` `` |
| `refuses_kept_behind` | A struct of a `Vec<&'static str>`, in a `State` | ``in `core::slice::RefSlice` in `core::str::RefStr` behind `alloc::vec::Header` in `alloc::vec::Vec` in `refuses_kept_behind::Lines` in ... `` |
| `refuses_kept_edge` | 2,097,026 bytes | `a static of 2097026 bytes ends beyond the room that a kept module has for its kept statics and their entries, 2097120 bytes` |
| `refuses_kept_nested` | A `Nest<u8>` in a `State`, with `struct Nest<T> { value: T, next: Option<Box<Nest<Vec<T>>>> }` | ``the type of what is kept names more than 1024 types; one that holds itself with a larger generic argument behind a `Box` or a `Vec` names no end of them`` |

Each of the first five says `unsafe impl Persist` of its type, which the compiler takes. The `Box` and the `Vec`
that the check lets through are in `shapes` and `keeper`, whose modules are built.

## The new checks fail where they should

The numbers of this section are of the step as it was first pushed, with 439 cases and 19 refusals. What the
checks of the review's changes gave before those changes is under [After the review](#after-the-review).

**On the tool as it was.** The tool's sources and the kept runtime of the step's base, with this step's
canisters, cases and checks, on the default path:

- It builds the 31 kept modules.
- 51 of the kept section's 439 cases fail: 17 of `kd`, 16 of `ks`, 11 of `ke`, 5 of `kr`, and one each of `kn` and
  `kv`. The record's number is 2, the entries are where entries of eight words are, and no flip of a ninth word
  is seen. Of `shapes`, versions two to six and eight are taken, one after the other, version seven is refused
  for its first value and not for its type, and version one is taken on version two's memory. After those
  upgrades the canister runs version eight, and `all` gives 8,589,934,599 for the pair where it has 14: the two
  numbers of 4 bytes, 7 and 2, read as the sum.
- 31 of the 34 dump checks of the versions fail: the 29 of the types, that of `shapes`' versions, and that of the
  plain path's types. The three of `keeper`'s versions, of `rooms`' versions and of what is kept pass.
- 6 of the 19 refusals are not as the tests expect them: the five crates with a pointer are built, and so is
  `refuses_kept_edge`, whose static fits with an entry of 64 bytes.

**With one fault at a time.** The experiment's script puts one mistake at a time into the tool's sources or into
the kept runtime: the 86 of steps 3 and 4, in the words of this step's code, and 32 new ones. For each it builds
the tool, builds the 31 kept modules with it on the default path, and runs the kept section's 439 cases, the 34
dump checks of the versions and of the types, and the 19 refusals. Before the pass and after it the tool as it is
passed all of them. The pass ran on the step's tree before it was moved from d8a4e5b81 onto `wasm-backend`'s
tip: the move changed no file that the pass reads, and no byte of a built module. It ran in two parts: the limit of two hours for a command stopped it after 88
mistakes, and the other 30 ran after that.

**The pass found 116 of the 118, and one case that I had made weaker.** The two that it did not find:

- **`begin` takes an entry that starts within the kept area and ends beyond it.** Step 4's cases found this one.
  Its case puts the first entry 56 bytes before the area's end, where an entry of 64 bytes does not fit. For this
  step's entries of 72 bytes I had moved it to 64 bytes before the end. There the runtime without the check reads
  an entry of zeros and refuses it for its alignment, with the text that the case expects. At 56 bytes it reads
  the entry's eighth word beyond the memory, which ends where the kept area ends in `rooms`, and traps with
  `heap out of bounds`. The case has the 56 bytes again. The eleven mistakes of `begin` ran again with it, with
  the tool as it is before and after them: all eleven are found, and their rows below are of that second run.
- **The kept runtime with a static of its own**, which is no mistake since step 4: the static has no mark and the
  runtime's crate is not one of the library's, so it is in the module area, which the start function writes
  before it calls the runtime. All 439 cases pass with it, as all 384 did in step 4.

So 117 are found: 85 by the cases, and 32 by a refusal or a dump check alone.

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
| It leaves the marks of the module before | 35 | pass |
| **`find`** | | |
| It compares the names' lengths and not their bytes | 161 | pass |
| It takes an entry whose name starts with the module's name | 15 | pass |
| It does not compare the sizes | 44 | pass |
| It does not compare the alignments | 54 | pass |
| It does not compare the hashes of the first bytes | 6 | pass |
| It compares the hashes for every static | 11 | pass |
| It does not mark the entry | 142 | pass |
| **`sweep`** | | |
| It refuses a static of the library that the module does not name | 13 | pass |
| It drops nothing | 70 | pass |
| It drops every static that the module does not name | 50 | pass |
| It neither drops nor refuses | 45 | pass |
| A dropped entry stays in the list | 43 | pass |
| It compares the lengths of the names to drop and not their bytes | 2 | pass |
| It looks at the first name to drop only | 14 | pass |
| **`add`** | | |
| It does not write zeros for the static's bytes | 7 | pass |
| It takes a room as far as the area's end, whatever entry follows | 243 | pass |
| It takes the room after the last entry only | 5 | pass |
| It does not link the new entry | 188 | pass |
| The new entry has no next entry | 3 | pass |
| It does not write the name | 165 | pass |
| It does not write the hash | 140 | pass |
| It does not write the flags | 13 | pass |
| **The start function and the guard** | | |
| It does not call `begin` | 35, and the run stops after 282 cases | pass |
| It does not call `sweep` | 45 | pass |
| It does not copy an added static's first bytes | 25 | pass |
| It copies each run to the static's first byte | 62 | pass |
| It does not compare the format's number | 14 | pass |
| It does not compare the old length with the area | 1 | pass |
| It does not write zeros behind a shorter module area | 1 | pass |
| It does not write its length into the head | 1 | pass |
| A memory is new without a look at its size | 1 | pass |
| A memory is new without a look at the head's four words | 4 | pass |
| A memory is new without a look at the head's last word | 1 | pass |
| The guard does not look at the word of a new memory | 28 | pass |
| The guard does not call the canister's own function | 15 | pass |
| **What the tool says of a static** | | |
| No static has to start as it started | 6 | the dump check of `keeper`'s versions fails |
| Every static has to start as it started | 12 | these dump checks fail: that of `keeper`'s versions, that of `rooms`' versions, that of what is kept |
| The hash is over no byte | 23 | these dump checks fail: 29 of the types, that of `keeper`'s versions, that of `shapes`' versions |
| No static is of the library | 13 | pass |
| Every static is of the library | 36 | pass |
| The kept statics are in the order of reach | 34 | 26 of 31 dumps are not by name, these dump checks fail: that of `keeper`'s versions, that of `rooms`' versions, that of what is kept |
| The thread locals are in the order of reach | 0 | 21 of 31 dumps are not by name |
| The names to drop are in the order of the command | 0 | the dump check of `rooms`' versions fails |
| A name to drop that is given twice is there twice | 0 | the dump check of `rooms`' versions fails |
| **What the tool refuses** | | |
| It takes a pointer to a kept static in a first value | 0 | 1 of 19 refusals is not given |
| It takes a kept static that starts with a pointer to a static | 0 | 1 of 19 refusals is not given |
| It takes `--drop` of a static that the module keeps | 0 | 1 of 19 refusals is not given |
| It takes `--drop` of a static of the library | 0 | 1 of 19 refusals is not given |
| It takes any word for a name to drop | 0 | 1 of 19 refusals is not given |
| It does not compare the kept statics with the kept area | 0 | 2 of 19 refusals are not given |
| It does not compare the other statics with the module area | 0 | 1 of 19 refusals is not given |
| **What a kept module keeps (step 4)** | | |
| Every static of the library is kept, the ones that are not writable too | 26 | 1 of 19 refusals is not given, these dump checks fail: that of `keeper`'s versions, that of `rooms`' versions |
| No static of the library is kept | 4 | these dump checks fail: 1 of the types, that of `keeper`'s versions, that of what is kept, that of `shapes`' versions |
| Every writable static of the canister is kept, and every thread local, as in step 3 | 95 | the tool builds 30 of 31 modules, 2 of 19 refusals are not given, these dump checks fail: 1 of the types, that of `keeper`'s versions, that of what is kept |
| It takes the mark inside another type | 0 | 2 of 19 refusals are not given |
| The mark is `ic0::Kept` | 211 | the tool builds 29 of 31 modules, 13 of 19 refusals are not given, these dump checks fail: 8 of the types, that of `keeper`'s versions, that of `rooms`' versions, that of what is kept, that of `shapes`' versions, that of the plain path's types |
| The mark is any type whose name ends with `::Kept` | 3 | the dump check of what is kept fails |
| The walk for the mark does not look at an array's elements | 0 | 1 of 19 refusals is not given |
| The walk for the mark does not look at a struct's fields | 0 | 1 of 19 refusals is not given |
| The walk for the mark takes any struct for it | 239 | the tool builds 22 of 31 modules, 3 of 19 refusals are not given, these dump checks fail: 8 of the types, that of `keeper`'s versions, that of what is kept, that of the plain path's types |
| Any struct is the mark, as a static's whole type | 95 | the tool builds 30 of 31 modules, 3 of 19 refusals are not given, these dump checks fail: 1 of the types, that of `keeper`'s versions, that of what is kept, that of the plain path's types |
| A kept static has an address in the module area too | 124 | the tool builds 29 of 31 modules, 2 of 19 refusals are not given, these dump checks fail: 2 of the types, that of `rooms`' versions, that of what is kept |
| A kept thread local has an address in the module area too | 0 | the dump check of what is kept fails |
| It does not compare the thread locals that are not kept with the module area | 0 | 1 of 19 refusals is not given |
| A thread local that is not kept takes no room: the next one, or the end, is at its address | 3 | pass |
| Every thread local is kept | 3 | 1 of 19 refusals is not given, the dump check of what is kept fails |
| No thread local of the canister is kept | 3 | 2 of 19 refusals are not given, the dump check of what is kept fails |
| **The review of step 3, and cells in an array** | | |
| It does not compare the tool's own data with the module area | 0 | 1 of 19 refusals is not given |
| An array of no elements has its element as a part | 6 | the dump check of `keeper`'s versions fails |
| The walk for a cell does not look at an array's elements, at a `Simd`'s or into a `MaybeUninit` | 4 | the dump check of what is kept fails |
| **The module** | | |
| It has no custom section | 220 | pass |
| It has no start function | 322 | pass |
| The memory's first size is what the data and the stack need | 420 | pass |
| The code reads the next static's slot | 129 | pass |
| The kept runtime has a static of its own, which step 3 kept | 0 | pass |
| **The fingerprint in the kept runtime (this step)** | | |
| `find` does not compare the fingerprints | 58 | pass |
| `find` compares the fingerprints after the hashes of the first bytes | 1 | pass |
| `find` compares the fingerprints before the sizes | 3 | pass |
| `add` does not write the fingerprint | 169 | pass |
| An entry is eight words long | 183 | pass |
| **The record as the tool writes it (this step)** | | |
| The format's number is 2 | 13 | pass |
| A descriptor's fingerprint is 0 | 17 | pass |
| A descriptor is six words long | 113 | pass |
| The tool counts eight words for an entry | 0 | 1 of 19 refusals is not given |
| The fingerprint is the hash of the first line | 17 | these dump checks fail: 29 of the types, that of `shapes`' versions |
| The fingerprint is the hash of the lines without the line feeds | 0 | these dump checks fail: 29 of the types, that of `shapes`' versions |
| **The lines of a type (this step)** | | |
| A line does not have the generic arguments, and does not describe them | 11 | the dump check of `shapes`' versions fails |
| A line has the fields' offsets without their types, and does not describe them | 1 | the dump check of `shapes`' versions fails |
| A line has the fields' types without their offsets | 10 | the dump check of `shapes`' versions fails |
| A line has `a type` for the type's name | 3 | the dump check of `shapes`' versions fails |
| A line has neither the size nor the alignment | 0 | the dump check of `shapes`' versions fails |
| A line does not have the variants' numbers | 0 | the dump check of `shapes`' versions fails |
| A line has the first variant only | 3 | the dump check of `shapes`' versions fails |
| **The pointers in a kept type (this step)** | | |
| No pointer is found | 0 | 5 of 19 refusals are not given |
| The library's statics are checked too | 251 | the tool builds 10 of 31 modules, these dump checks fail: 21 of the types, that of `keeper`'s versions, that of what is kept, that of `shapes`' versions, that of the plain path's types |
| The errors of the pointers are not given | 0 | 5 of 19 refusals are not given |
| The thread locals are not checked | 0 | 1 of 19 refusals is not given |
| The statics are not checked | 0 | 4 of 19 refusals are not given |
| The walk does not go on in an owner's generic arguments | 0 | 1 of 19 refusals is not given |
| No type is an owner | 231 | the tool builds 10 of 31 modules, 1 of 19 refusals is not given, these dump checks fail: 21 of the types, that of `keeper`'s versions, that of what is kept, that of `shapes`' versions, that of the plain path's types |
| Every struct and enum is an owner | 0 | 5 of 19 refusals are not given |
| `alloc::vec::Vec` is the owner, and not its `Header` | 0 | 1 of 19 refusals is not given |
| A `NonNull` is no pointer | 0 | 3 of 19 refusals are not given |
| A `RawPointer` is no pointer | 0 | 2 of 19 refusals are not given |
| The walk does not look at an array's elements | 0 | 1 of 19 refusals is not given |
| The walk does not look into a `MaybeUninit` | 0 | 1 of 19 refusals is not given |
| The walk does not look at the fields of a type's first variant | 0 | 5 of 19 refusals are not given |

Two mistakes stop the run, as in steps 3 and 4: without the comparison with the block before, and without
`begin` at all, an entry that is its own next entry is a list without an end. The start function does not come
back, and the runner gives up on the upgrade, at case 283 of the 439.

Of this step's 32, sixteen are found by no case: one by the refusal of the static that is one byte too long,
three by the dump checks alone, and twelve by the refusals of the pointers. A line without the sizes, or without the
variants' numbers, changes no case: no version of `shapes` differs from another in those alone.

## What PocketIC 15.0.0 showed

- **A module with a static of another type is refused, and the canister runs on.** Seven upgrades in a row are
  refused, each with the name of the one static whose type differs, and after them the canister has the module
  and every value that it had.
- **The type of what a static points to counts.** `shapes_three` and `shapes_four` have each static's own bytes
  laid out as version one has them: a `Box` in an `Option`, and a `Vec`. What differs is the type of the items on
  the heap, and they are refused.
- **A kept value gets another type in two versions**, with `canister_post_upgrade` and `--drop`, as the cases of
  versions nine and ten run it.
- **A memory of step 4 is refused, and so is a memory of this step by a module of step 4.** In a trial that is
  not among the cases, with the kept modules as the step's base builds them:

| From | To | What happened |
|---|---|---|
| Step 4's `keeper_one`, with a count of 11 and a log of 800 bytes | This step's `keeper_one` | Refused: `kept: the memory's record has another format than this module's`. The canister runs step 4's module, and the count and the log are as they were |
| This step's `keeper_one`, with a count | Step 4's `keeper_one` | Refused, with the same text |
| Step 4's `hello_kept`, which keeps no static | This step's `hello_kept` | Refused, with the same text: the number alone decides |
| Step 4's `rooms_one` | This step's `rooms_one` | Refused, with the same text |

- **A memory goes between the tool's two paths.** In a second trial `shapes_one` of the default path, after two
  calls of `add`, is upgraded to `shapes_one` of the plain path, back, and then to the release build, the default
  path's module after `wasm-opt`: each takes the memory, and `all` and `grid` give what they gave. The plain
  path's `shapes_two` is refused on that memory with `shapes::PAIR`, and its `shapes_nine` is taken. The cases run
  each of the four builds by itself, so this is the one place where a memory changes its path.

## What this step does not check

- **Two fields of one type that change places**, a field or a variant that got another name, and a value that the
  new code reads in another sense: seconds for milliseconds. The lines are the same.
- **An address in a number.** A kept `u64` that holds the address of a constant or of a function is a number to
  the tool.
- **A `Box` or a `Vec` that unsafe code made** of a pointer to something that is not on the heap. The check goes
  by the type.
- **What is behind the library's own pointers.** The allocator's statics have fingerprints, and the blocks that
  their raw pointers point to do not: a library that lays out the heap in another way with statics of the same
  types is not refused. The plan's pin of the crate's definitions would see a changed type of a block's header,
  and no change of the code either. I propose a rule for it under [For `BACKEND.md`](#for-backendmd).
- **A hash that agrees by chance.** The fingerprint is 64 bits of FNV-1a, which is no hash against an adversary.
  The author of a canister is the one who builds its modules.
- **The owners beyond `Box` and `Vec`.** A boxed slice, a boxed `dyn`, `Rc` and the maps of the library's `std`
  are refused in a canister's kept static, by the rule and without a test of their own. `String` is a `Vec<u8>`
  inside, so the check lets it through, and `persist` does not implement `Persist` for it: it gets into a kept
  static only in a type of the canister's own that says `unsafe impl Persist`. No kept canister of this folder
  has `std` among its crates; `sorts`, which is not kept, has it.
- **A `dyn` value**, and a coroutine, in a kept static: no crate here has one.
- **A SIMD type**: `describe` has an arm that refuses it, and no test reaches the arm, since the tool refuses
  such a type before.
- **The bound in `holds_pointer`**: no test reaches it. `statics.rt` calls `holds_pointer` after `describe` gave
  no error, and each struct, enum, array and `MaybeUninit` that it looks at is one that `describe` gave a line.
  `refuses_kept_nested` reaches the bound in `describe`.
- **A kept type of more than 1,024 types that has an end** is refused like one without an end. No crate here has
  one.
- **A thread local of `access::thread_local!` in a kept module's canister.** Found while step 6 was built, and
  not mended here: the library keeps a list of the thread locals that were used,
  `os::thread_local::REGISTERED`, whose nodes are in the thread locals themselves. A kept module keeps the list,
  as a thread local of the library, and does not keep a thread local of the canister without the mark, which
  `access::thread_local!` cannot have on its whole type. After an upgrade the list leads into the module area,
  where the node is zeros again or where another static is. A canister `visits`, with two such thread locals
  that were used before the upgrade, on this step's tool, default path, PocketIC 15.0.0: after an upgrade to
  the same module every call is rejected with `Canister exceeded the limit of 40000000000 instructions for
  single message execution`; after an upgrade to a version with one more static every call traps with `heap out
  of bounds`. No reply had a wrong value; the code could also write through such a pointer. No canister of this
  folder's kept modules has such a thread local: `locals` declares its own with `#[thread_local]`. Step 6 takes
  the list out of what a kept module keeps.
- **An array of no elements of a pointer's type** holds no pointer, by the rule that step 3 has for a cell, and is
  let through. `keeper`, versions six and seven, have an array of no cells; no crate has one of no pointers.
- **A newer system than PocketIC 15.0.0**, and what an upgrade costs: the runner has no word for the instructions
  of an upgrade, as before. The start function compares one more word for each kept static.
- `canisters/vectors.sh` and `canisters/vectors-spec.sh` were not run: they need a clone of Candid's repository,
  and this step changes nothing that they read.

## Sizes and cost

| Module | Without `--kept` | With `--kept`, step 4 | With `--kept`, this step |
|---|---|---|---|
| `hello`, as the tool writes it | 187 | 4,351 | 4,568 |
| `hello`, after `wasm-opt` | 146 | 1,700 | 1,765 |
| `counter`, as the tool writes it | 5,072 | 9,234 | 9,451 |
| `counter`, after `wasm-opt` | 3,167 | 4,706 | 4,771 |
| `journal_heap`, as the tool writes it | 199,760 | 88,180 | 88,525 |
| `journal_heap`, after `wasm-opt` | 37,063 | 41,887 | 42,152 |
| `keeper`, the idle version, as the tool writes it | | 9,193 | 9,434 |
| `keeper`, the idle version, after `wasm-opt` | | 5,408 | 5,570 |
| `keeper`, version one, as the tool writes it | | 82,677 | 83,046 |
| `keeper`, version one, after `wasm-opt` | | 38,992 | 39,282 |
| `rooms`, version one, as the tool writes it | | 9,330 | 9,571 |
| `rooms`, version one, after `wasm-opt` | | 5,610 | 5,772 |
| `shapes`, version one, as the tool writes it | | | 75,100 |
| `shapes`, version one, after `wasm-opt` | | | 36,442 |

Every kept module is larger than in step 4. `hello`, which keeps no static, is 217 bytes larger as the tool
writes it and 65 after `wasm-opt`: the kept runtime's `find` has one more comparison and a text of 62 bytes for
its trap, and `add` writes one more word. Each kept static adds 8 bytes to the data segment, its descriptor's
seventh word: the segment of `journal_heap_kept`, with sixteen kept statics, is 2,011 bytes where it was 1,821,
and that of `keeper`, version one, with nineteen, 2,237 where it was 2,023.

**A message costs what it cost.** `fill_count` of `journal_heap` pushes 100,000 bytes onto its log and replies
the instructions of the message. On PocketIC 15.0.0, in one run:

| Build, and call | Without `--kept` | With `--kept`, step 4 | With `--kept`, this step | The log with the mark, a trial |
|---|---|---|---|---|
| The release build, first call on a new canister | 4,889,301 | 4,889,637 | 4,889,637 | 5,589,631 |
| The release build, second call | 4,701,870 | 4,701,870 | 4,701,870 | 5,401,896 |
| The release build, ten bytes | 2,308 | 2,308 | 2,308 | 2,404 |
| No `wasm-opt`, first call | 8,009,520 | 8,009,672 | 8,009,672 | 8,009,658 |
| No `wasm-opt`, second call | 7,802,460 | 7,802,460 | 7,802,460 | 7,802,478 |
| No `wasm-opt`, ten bytes | 3,208 | 3,208 | 3,208 | 3,226 |

The counts of this step's module are step 4's to the instruction: the fingerprint is compared in the start
function, and no message's code changed. The last column is step 4's trial again, with this step's tool:
`journal_heap` with `persist::Kept` on its log, which the tree does not keep. Its counts are those of step 4's
trial to the instruction, and it is 88,678 bytes as the tool writes it and 42,238 after `wasm-opt`, where step
4's was 88,325 and 41,964. So the cost of a slot is what it was, and it is accepted for now, as in step 4.

Not measured: what an upgrade costs, as before. The start function compares one more word for each kept static
that the memory has.

## After the review

The review of the step's pull request had three findings. Each was so, and each is mended here. The new checks
were run first on what was pushed, 298acf572, with the default path's modules on PocketIC 15.0.0.

**1. Version nine of `shapes` copied an empty pair over `WIDE`.** `WIDE.moved` was set by the move alone. On a
canister where version nine was installed new, or where version ten had written `WIDE`, the next upgrade to
version nine found `moved` unset and moved a `PAIR` that was new. Now `add` sets it, in both versions. Of the 25
lines of the three new paths, with their installs, five failed on the modules as they were:

| Path | `all` gave for `WIDE` | It has |
|---|---|---|
| Nine installed new, `add` of 5, to nine | 0 | 6 |
| Then `add` of 2 | 3 | 9 |
| Then to nine again | 3 | 9 |
| Ten installed new, `add` of 5, to nine | 0 | 6 |
| One, `add` of 5, to ten, `add` of 3, to nine | 0 | 4 |

On the modules as they are now the 25 pass. The cases that the step had did not take these paths: their one
upgrade from ten to nine came after version nine had moved the pair.

**2. "With `replace`"** in these notes, where the way is a reinstall. An upgrade with `replace` to a kept
module is refused by its guard, with `kept: an upgrade to this module has to keep the memory of a kept module`.

**3. A type that names no end of types.** The compiler takes `Nest<T>` with a field of the type
`Option<Box<Nest<Vec<T>>>>` as the type of a static, and the tool builds a module of the crate without `--kept`.
With `--kept` the tool as it was pushed ended after 0.46 seconds with the status 133, a trap in the function
`_overflow` of its binary, and no line of text, on both paths: the calls of `described` do not end for such a
type, and the trap is the end of the stack. `holds_pointer`, whose list of work would have grown without an
end, was not reached, since `describe` runs before it. Now both have the bound `MOST_TYPES`, and
`refuses_kept_nested` is refused in 0.04 seconds on the plain path and 0.8 on the default one, which is the
optimizer's time.

The bound is far from the stack's end: the tool reaches it with a stack of 512 KB, where the system's limit
here is 8,192 KB. With 256 KB it traps as before, and builds `shapes_one` with its bytes all the same, so the
walk is what needs the stack.

Not run again after these changes: the pass with one fault at a time. Its numbers are of the step as it was
first pushed. A `describe` without its bound is the tool as it was pushed, which trapped. A `holds_pointer`
without its bound is found by no test.

## Same bytes

The step's base, `wasm-backend` at 7464c7f2f, builds 273 files that are modules or dumps, with the bytes that
step 4's tip had. This step's tree builds 293.

| Files | Of them |
|---|---|
| 231 that are not kept modules | 231 have the bytes that they had |
| 42 of step 4's 21 kept modules, on two paths | 42 have other bytes |
| 20 new | The ten versions of `shapes`, on two paths |

**Rule R18's exception for this step: the kept modules, all of them.** Each has the record's new number, the
longer entries and descriptors, and the kept runtime's new check.

**The dumps.** The tool's dumps of every program and canister without `--kept`, on both paths, are the same at
the base and at this step's tip: 226 dumps, 440,942 lines.

**After the review**, against the step as it was first pushed: 289 of the 293 files have the bytes that they
had, and the four modules of `shapes`, versions nine and ten, have other bytes, for the line in `add`. The bound
in `src/types.rt` changes no byte of a module that the tool built before, and no line of the 226 dumps.

## Checks at the tip

On the step's tree with the changes after the review, built on `wasm-backend` at 7464c7f2f and on the commit
with the spec's text of the step, 298acf572.

| Check | Result |
|---|---|
| `bazel build //tools/wasm/...` | passes, and checks the typing, the contracts and the theorem of `mir_to_wasm_proved` |
| `bazel test //tools/wasm/...` | 343 pass: 329 that were there and 14 new. In the last run 60 ran and 283 came from Bazel's cache |
| `tests/check.sh` | 397 ok, 0 failed, as before the step |
| `canisters/check.sh` | 3860 ok, 0 failed: 3425 at the base, and 435 more |
| The runner's unit tests | pass, within `canisters/check.sh`. The runner did not change |
| `canisters/measure.sh` | `ok measure`, status 0 |
| `canisters/vectors.sh`, `canisters/vectors-spec.sh` | not run |

The 14 new tests are the seven new crates that the tool refuses, on two paths each. The 435 more lines of
`canisters/check.sh`: 76 more cases in each of four builds, `ok valid` for ten modules in each of four builds, 10
of determinism, 40 of the kept parts, 10 of the kept statics by name, and 31 of the dumps. As the step was first
pushed the counts were 341 tests and 3776 lines: the review's changes add the two tests of
`refuses_kept_nested` and 21 cases in each of four builds.

The base was built and checked the same way just before: the build with the proofs passes, 329 tests, 397 and
3425 lines, and `ok measure`.

The step was written on d8a4e5b81, the tip of step 4's branch as it was merged, and moved onto 7464c7f2f at the
end. The move changed no byte of the 293 files. The trials, the sizes, the counts of `fill_count`, the run of the
tool as it was and the pass with the faults are from before the move and from before the review; the run of the
tool as it was gave the same counts after the move.

Tools: `wasm-tools` 1.264.0, `wasmtime` 51.0.2, `wasm-opt` 133, PocketIC 15.0.0, Cargo 1.97.0.

**The prover takes this step's changes to `src/` as they are.** `bazel build //tools/wasm/...` checks the typing,
the contracts and the theorem of `mir_to_wasm_proved` with the changed sources, among them `src/types.rt`, which
has contracts since the proof's steps A4 to A7. Nothing was changed for it: no `proved = False`, no `unproved`,
no axiom. The new code has no contract of its own, and calls the table's `arguments_of` behind the check that the table
owns the type, in `src/owned.rt`, as the crate's other callers of the table do.

Not tested: an upgrade without a word from a module with the section to one without it; a newer system than
PocketIC 15.0.0; the cost of an upgrade. `canisters/vectors.sh` and `canisters/vectors-spec.sh` were not run:
nothing that they use changed.

## For `BACKEND.md`

1. **The record's format has the number 3** (rule R32). An entry is nine words, 72 bytes, and a descriptor seven,
   56 bytes: each has the fingerprint of the static's type as its last word. The areas are step 3's. A memory of
   steps 3 and 4 is refused by a module of this step, and a memory of this step by a module of those.
2. **What a kept module asks of a static that the memory has** is its name, its size and alignment, the
   fingerprint of its type, and, if it has no cell, its first bytes, in this order. The new trap is
   `kept: a static of the memory has another type in this module: NAME`.
3. **The fingerprint** is FNV-1a of 64 bits of the lines of `types::describe`, which `dump-canister --kept`
   prints after each kept static. Every kept static and thread local has one, the library's too.
4. **Proposed for rule R32: a change of how the tool describes a type takes a new number of the format.** Such a
   change gives every static another fingerprint, so every memory from before it is refused with the name of a
   static, where the format's text says what happened.
5. **Proposed, a new rule: a change of how the library's allocators lay out the heap takes a new number of the
   format.** The fingerprints have the types of the allocator's statics. They do not have what is behind the
   allocator's raw pointers, the blocks and their headers. The library is outside `rattle/tools/wasm/`, so it
   changes only with the compiler.
6. **The pointer check**: `canister --kept` refuses a kept static or thread local of the canister whose type
   holds a `RawPointer` or a `NonNull` outside the library's `alloc::boxed::Box` and `alloc::vec::Header`. The
   list is `types::OWNERS`. It has to agree with the `impl`s of `Persist` in `canisters/persist.rt`, and a type
   is added to both only if its pointer points to memory of the heap that holds values of its generic arguments'
   types. The library's own statics are not checked.
7. **What nothing checks**, in place of step 4's item 9: an address in a number; a `Box` or a `Vec` that unsafe
   code made of something that is not on the heap; two fields of one type that change places; a value read in
   another sense; and what is behind the library's own pointers, item 5.
8. **How a kept value gets another type**: in two versions, with `canister_post_upgrade` and `--drop`. Nothing
   converts a value and no word overrides a fingerprint. `shapes`, versions nine and ten. The hook runs at every
   upgrade that keeps the memory, also at one that finds no old value, so the new static says whether it has
   the value that counts, and each write to it says so.
9. **A change of the library or of the compiler that changes a type which a kept static names** refuses every
   memory from before it, and the two versions of item 8 cannot convert it. That is a case for route B, step 7.
10. **Rule R18, this step's exception**: the kept modules, all of them. The 42 files of step 4's 21 kept modules
    have other bytes. No other file changed.
11. **Refusals of `canister --kept`**, new: the pointer, with its place; and a kept type that names more than
    1,024 types, `the type of what is kept names more than 1024 types; one that holds itself with a larger
    generic argument behind a `Box` or a `Vec` names no end of them`. Changed in what it takes: for the same
    name a kept static or thread local that is aligned to 8 bytes or less starts 8 bytes later than in step 4,
    and the largest that fits is 8 bytes smaller; one aligned to 16 bytes starts where it did or 16 bytes later,
    by the length of its name.
12. **`keeper`, versions six and seven**: `MARK`, the static without a cell, is a struct of a number and of an
    array of no cells, and no longer a struct with a raw pointer, which this step refuses. `mark` replies the
    number.
13. **Rules R19 and R33**: the table of the system's functions and the encoder are not touched. The step adds no
    method to `Code` and no call of one.
14. **The counts** at this step's tip are 343 tests, 397 lines of `tests/check.sh` and 3860 of
    `canisters/check.sh`. New for the table of the canisters: `shapes` in ten versions, `shapes_one` to
    `shapes_ten`; and the crates `refuses_kept_borrowed`, `refuses_kept_raw`, `refuses_kept_function`,
    `refuses_kept_thread_pointer`, `refuses_kept_behind`, `refuses_kept_edge` and `refuses_kept_nested`.
15. **Numbers that changed**: the tool's own data is 64 bytes and its name for each kept static, where it was 56.
    The two rooms that the drops of `rooms` leave are 900,088 and 1,196,880 bytes, where they were 900,080 and
    1,196,896. The sizes of the kept modules are under [Sizes and cost](#sizes-and-cost); the counts of
    `fill_count` are step 4's.
16. **For step 6**: the ledger's state says which owners the list needs beyond `Box` and `Vec`.
17. **What nothing checks, one more**: a kept module whose canister has a thread local of
    `access::thread_local!` fails after an upgrade, once the thread local was used. It is under
    [What this step does not check](#what-this-step-does-not-check), and step 6 mends it.
