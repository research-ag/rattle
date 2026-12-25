# Proof, step A6: notes

The spec has a second file that reads a module's bytes by the grammar of the binary format, section by section.
`encode` is proved to give bytes that this reader reads back as the sections of its `Module`. Only `encoder/`
changes. No body of a function changes, and no module. The tool needed no change.

The work is on top of step A5 (`NOTES-proof-step-a5.md`), `wasm-backend-proof-a5` at `63c788290`, which has no pull
request yet, like step A4 below it.

## What is claimed

**The reader.** `encoder/specs/Reader.antt`, 419 lines, new:

```antt
read_module : List ℕ → Option Sections
```

It takes the magic number and the version, then each section whose id is next, in the format's order: 1 to 9, then
12, the data count, then 10, the code, and 11, the data. Each is read at most once. After them it takes custom
sections up to the end of the bytes. A section is its id, the length of its contents as a `u32`, and that many
bytes, and the reader of its contents has to take all of them.

| Section | What the reader takes |
|---|---|
| 1, types | A vector of function types: `0x60`, a vector of value types, a vector of value types. A value type is `0x7f` or `0x7e` |
| 2, imports | A vector of imports: two names, `0x00` for a function, the index of its type |
| 3, functions | A vector of type indices |
| 4, tables | A vector of tables: `0x70 0x00`, function references without a maximum, and the size |
| 5, memories | A vector of memories: `0x04`, 64-bit addresses without a maximum, and the size in pages |
| 6, globals | A vector of globals: a value type, a byte for whether it is mutable, `i64.const`, a number, `end` |
| 7, exports | A vector of exports: a name, a byte for the kind, an index |
| 8, start | An index |
| 9, elements | A vector of segments: `0x00`, `i32.const`, a number, `end`, a vector of function indices |
| 12, data count | A number |
| 10, code | A vector of bodies, each with its length: a vector of pairs of a count and a value type, the locals, and then instructions to the end of the body, by step A5's reader. The last one has to be `end`, and is left out |
| 11, data | A vector of segments: `0x01` and bytes with their length, or `0x00`, `i64.const`, a number, `end` and bytes with their length |
| 0, custom | A name with its length, and the rest of the contents |

What it gives is a record, `Sections`, with a field for each row: `types`, `imports`, `functions`, `tables`,
`memories`, `globals`, `exports`, `start`, `elements`, `data_count`, `code`, `segments` and `custom`. A section that
is not there counts as an empty one, and for `start` and `data_count` as `None`.

The reader takes no byte from `specs/Module.antt`. It has its own magic number, version and fixed bytes. Numbers
and instructions it reads with the readers of steps A1 and A5.

**What the sections of a `Module` are.** The same file says what the reader should find, with no bytes in it:

```antt
sections imports functions table exports memory start kind custom size =
    record {
      types = each import_type imports ++ each type_of functions;
      imports = imports_of 0 imports;
      functions = from (length imports) (length functions);
      tables = cond (eqb (length table) 0) [] [ length table + 1 ];
      memories = [ size ];
      globals = [ (I64, (1, memory.stack_top)) ];
      exports = each export_of_function exports ++ [ export_of_memory ];
      start = start;
      elements = cond (eqb (length table) 0) [] [ (pos 1, table) ];
      data_count = data_count_of kind;
      code = each code_of functions;
      segments = segments_of kind memory.data_base memory.«data»;
      custom = each custom_of custom
    }
```

In words: a type for each import and then for each function, not merged; import `i` has the type `i`; function `j`
has the type `length imports + j`; no table, or one with an entry more than `table` has, whose entries from 1 on
are the functions of `table`; one memory of `size` pages; one global, a mutable `i64` that starts at the stack's
top; the exports, each of a function, and then memory 0 under the name `memory`; each local declared on its own;
one data segment, passive or at `data_base`, or none where the data is empty and active; a data count of 1 exactly
for a passive segment. `binary_sections` is `sections` with the size that the module gives or else the size that
`first_pages` calculates, and `None` where that has none. `module_sections` is `binary_sections` of a `Module`'s
fields.

**The round trip.** `encoder/lemmas/ReadModule.antt`, 827 lines, new, ends with:

```antt
binary-read : (imports : List Import) (functions : List Function) (table : List ℕ) (exports : List Export)
    (memory : Memory) (start : Option ℕ) (kind : Data) (custom : List Custom) (given : Option ℕ)
    {bytes : List ℕ}
    → EachWhole functions
    → binary imports functions table exports memory start kind custom given ≡ Some bytes
    → read_module bytes ≡ binary_sections imports functions table exports memory start kind custom given
module-read : (it : Module) {bytes : List ℕ}
    → EachWhole it.functions.now → module_binary it ≡ Some bytes → read_module bytes ≡ module_sections it
same-sections : (one other : Module) {bytes : List ℕ}
    → EachWhole one.functions.now → EachWhole other.functions.now
    → module_binary one ≡ Some bytes → module_binary other ≡ Some bytes
    → module_sections one ≡ module_sections other
```

`binary` and `module_binary` are step A3's spec of a module's bytes. `EachWhole functions` says that the
instructions of each function are whole, in step A4's sense. So where the writer's spec has bytes for a module,
the reader reads those bytes as that module's sections, and two modules with the same bytes have the same
sections.

**The clauses.** In `encoder/src/lib.rt`, `encode` has a second clause beside step A3's:

```rattle
ensures { result ≡ specs.module_binary module.now }
ensures read {
    (bytes : List ℕ) → result ≡ Some bytes → specs.read_module bytes ≡ specs.module_sections module.now
}
```

It has no condition on the instructions. That each function's are whole comes from inside: `Function::body` now
says `specs.AllWhole self.now.code` of its `Code`, which is what `Code::bytes` says since step A5, and the code
section's function says `result ≡ Some tt → specs.EachWhole functions.now` once its loop has gone through them.
`module`, `module_with` and `module_with_table` have the same clause with `specs.binary_sections` of their own
arguments.

Every module that the tool writes comes from `encode`. So for every `Module` that the tool passes to it, the
bytes, read by the grammar, hold what `module_sections` says. A later claim about a module that the tool writes can
be said in the format's terms, as "its bytes read as a module whose exports are these", and need not speak of the
crate's `Module`.

**What this checks of `specs/Module.antt`.** Step A3's notes say of that spec that it was written from the code,
section by section, so that a mistake that is in both is not found. With this step such a mistake is found if the
reader, which was written from the format's grammar and not from the code, does not share it. Twelve were tried,
each put into the code and into the writer's spec alike. Without the reader the prover accepts ten of them, and
refuses two for a reason that is not the mistake. With the reader all twelve are refused ("Mistakes in the code
and its spec alike"). Among what is checked this way: the id of each section and its place in the order, since the
reader tells a section that is not there from the next one by the id; every length and count; each fixed byte; and
the two numbers that are calculated, the type index of a function and the size of the table.

## What it is not

- **A check against WebAssembly.** The reader has the same author as the writer and the same reading of the format
  behind it. A mistake that is in both is not found. One was tried: `0x6f`, a table of external references, for
  `0x70` in the code, in the writer's spec, in the reader and in the lemma that pairs them. The proved crate builds
  ("A mistake in all of them"). That the reader is the format's grammar is not proved. It is a reading of the
  file, and the table above is what to hold against the specification's chapter on the binary format of modules.
  That the bytes are WebAssembly still rests on the golden tests and on `wasm-tools`.
- **A reader of WebAssembly.** It reads the part of the format that this crate writes. It gives `None` for a module
  with a float, a table or memory with a maximum, a memory with 32-bit addresses, an import of anything but a
  function, a global that does not start with an `i64.const`, a passive element segment, or a custom section
  before the end, all of which the format has.
- **The reader's other direction.** Nothing is proved about bytes that are not `encode`'s. The reader may take
  more than the grammar has, and two such changes pass ("Two changes that pass"). Nor is it proved that writing
  what was read gives the bytes back, which is false as in step A5: a number may come in a longer form.
- **Validation.** The reader checks no index and no type. A function whose type index points nowhere is read. Nor
  does it check that blocks are closed: a body is instructions with a last `end`.
- **The `Module` back.** The reader gives sections, not the crate's `Module`, and `same-sections` is about
  sections. Different `Module`s have the same bytes: one that gives its size and one for which the same size is
  calculated, or two that give their size and have no data, whose `data_base` differs.
- **Anything where `encode` gives `None`.** The clause speaks of the bytes that there are. Step A3 says when there
  are none.
- **Anything about the `Module` that the tool builds, the lowering, or the module after `wasm-opt`.** As in the
  notes of the steps before.

## What changed in the code

A proof step must not change what the tool emits. This one changes no body of a function:

- `encoder/src/lib.rt`: 22 lines added, none removed. All are clauses: `whole` on `Function::body` and on the code
  section's function, and `read` on `encode`, `module`, `module_with` and `module_with_table`.
- `encoder/proofs/Invariants.antt`: the invariant of the code section's loop has a second part, that the functions
  gone through so far are whole if the rest are.
- The tool's `src/`: nothing. Its calls of `encode` and `module_with_table` get one more fact and owe nothing new.

## The files

| File | Lines | What |
|---|---|---|
| `encoder/specs/Reader.antt` | 419, new | 67 definitions: 45 for the readers, 6 for the module with the record `Sections`, 16 for what the sections of a `Module` are |
| `encoder/lemmas/ReadModule.antt` | 827, new | 91 lemmas and 3 definitions: readers in general, a section in general, each section's writer with its reader, what follows a section that is not there, and the module |
| `encoder/specs/Lemmas.antt` | 1 added | The new module of lemmas |
| `encoder/specs/Lib.antt` | 4 added | The reader's file, and six of its names for clauses |
| `encoder/src/lib.rt` | 22 added | The clauses |
| `encoder/proofs/Invariants.antt` | 4 added, 2 removed | The loop's invariant |
| `encoder/proofs/Lib.antt` | 16 added, 6 removed | One answer, for the `read` clause of `encode`; two long lines wrapped |
| `encoder/BUILD.bazel`, `README.md` | | A sentence each |

## How it went

- **A reader is a function from bytes to a value and the bytes that follow**, and the lemmas are about
  `Reads reader bytes value`: the reader takes `value` from the front of `bytes`, whatever follows. `Reads` is shut,
  so that the prover does not look into it while it pairs readers; a lemma that needs the inside says
  `unfolding Reads`, and then has to be told the readers that it could find before.
- **`++` binds to the left.** `a ++ b ++ c` is `(a ++ b) ++ c`. The writer's spec has chains of five, a reader
  takes the first part off the front, and 14 lemmas turn a chain with `append_assoc`. Finding this cost the most
  builds.
- **A section that is not there.** The reader takes a section if its id is next. For each section that a module
  can be without, a lemma says that what follows starts with another id or is the end: the function section
  follows an empty import section, the data count or the code follows a missing start section, and so on. These
  ten lemmas are where the order of the sections is checked.
- **The module.** The bytes are thirteen parts joined, each of which may have none. The proof takes them apart
  from the front, applies the lemma of each section to its part and what follows, and rewrites the reader once
  with the 28 equations.
- **The size.** The first version of the lemma took the number of pages as a hypothesis, and a clause could not
  use it. The second gives `binary_sections`, which has the size from `first_pages` as `binary` has.
- **Wholeness without a hypothesis.** `Function::body` and the code section's function say it, and the loop's
  invariant carries it. The default tactic proves their new goals and the `read` clause of the three functions
  that call `encode`. The one answer that is written is for `encode`.
- **The unifier does not look into an abbreviation** to match `section ?id …` against `type_section …`. Six
  lemmas take the id and the contents as written arguments for that.
- **The trial does not check the two new files** until a proof imports them, as step A5's notes say. They were
  built, not tried: 21 builds of the encoder, 25 to 58 seconds each, three trials, 7 to 10 seconds, and one trial
  of the tool, 85 seconds. Two mistakes were put in first to see that a build does read the files; both were
  refused.

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base that was built alone is `wasm-backend-proof-a3` at `d5ce378ab`, as
for steps A4 and A5, whose 240 modules were the same.

| Check | `d5ce378ab` | With this step |
|---|---|---|
| `bazel run //tools/wasm/encoder:wasm_encoder.dev` | | passes its trial, 7 to 10 s |
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | | passes its trial, 85 s |
| `bazel build //tools/wasm/encoder/...` after an edit | | passes, 43 to 52 s, with the tests and their harness's verdict |
| `bazel build //tools/wasm/...` | passes, 138 s | passes, 117 to 166 s; it checks `mir_to_wasm_proved` and builds every module |
| The sha256 of each module (47 of canisters, 193 of tests) | 240 | 240 of 240 the same |
| `bazel test //tools/wasm/...` | 311 of 311 pass | 311 of 311 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Together with the upgrades' step 3

The upgrades' step 3, `wasm-backend-upgrades-step-3` at `15c04e31b`, is pull request 33 and holds `wasm-backend` at
`bdbfba8a9`. Git merges it with this step without a conflict. The merge was made here in a scratch state that is
kept nowhere. The column of the upgrades' step alone is from the build that was made for step A5's notes:

| Check | The upgrades' step 3 alone | Merged with this step |
|---|---|---|
| `bazel build //tools/wasm/...`, with `mir_to_wasm_proved` and the encoder | passes | passes, 200 s, with no edit |
| The sha256 of each module | 262 | 262 of 262 the same |
| `bazel test //tools/wasm/...` | not run | 321 of 321 pass |
| `tools/wasm/tests/check.sh` | not run | 397 `ok`, no `FAILED` |

The planted mistakes were not run on the merged state.

### Planted mistakes

Each was put in alone, `bazel build` was run on `//tools/wasm/encoder:wasm_encoder` or on
`//tools/wasm:mir_to_wasm_proved`, and the file was put back. All 60 are refused: the 58 in the encoder in 12 to 33 s
each, the 2 in the tool in 77 and 105 s.

| Where | Mistake, one build each |
|---|---|
| The reader, 16 | The function section expected with the id 5; the data count read after the code; the version 2; a function type at `0x61`; the two value types swapped; an import of a table; a table with a maximum; a memory with 32-bit addresses; a global that starts with an `i32.const`; a constant expression without its `end`; a passive element segment; a passive data segment at the flag 2; a body that ends with `return`; a length only below 2^16; custom sections with the id 13; a section without its length |
| What the sections are said to be, 17 | A page more; the functions' types from 0; every import with the type 0; an import's two names swapped; the functions' types before the imports'; a function type with the results first; the global not mutable; the memory exported as a function; the memory exported as `memori`; a table without the entry 0; the elements from entry 0; two locals in each declaration; no data count; an active segment said to be passive; a function without its instructions; no start function; a custom section with its name as contents |
| The writer's spec, 16 | A section without its length; the version 2; the data count after the code; a function type at `0x61`; `i64` as `0x7d`; an import of a table; a table of external references; a memory with 32-bit addresses; memory 1 exported; the memory exported as `memori`; one export fewer counted; the data count with the id 13; two locals in each declaration; a body without its `end`; a body without its length; a custom section without the length of its name |
| The clauses and the code, 7 | The code section's function says that all are whole even where it gave up; the same without the clause; `Function::body` without its clause; `encode` said to read as a module without imports; `encode` writes the data count after the code; `encode` writes no start section; `module_with` said to read as a module with a table |
| The lemmas, 2 | `same-sections` proved with the first module's wholeness for the second; a body read back without the wholeness of its instructions |
| Again from step A4, in the tool, 2 | `Lowering::begin` without its `requires`; `op` with `i32.const` |

The first 49 are all refused in `lemmas/ReadModule.antt`, which the build reads before the proofs. For the 16 in
the writer's spec that says little by itself: step A3's proofs refuse a spec that the code does not follow, and the
build did not get to them. The next section has the mistakes that step A3 accepts.

Of the other 11, 4 are refused with an open goal and nothing else, 5 because a written answer no longer fits, and
the 2 in the lemmas because their own proofs no longer do. A goal that is not proved does not by itself show that
the claim is false; here each claim is false.

### Mistakes in the code and its spec alike

Twelve mistakes were each put into `src/lib.rt` and into `specs/Module.antt` in the same way, so that the code
still writes what its spec says.

| Mistake, in the code and in the writer's spec | Step A5, `63c788290` | This step |
|---|---|---|
| A memory with 32-bit addresses, `0x00` for `0x04` | accepted | refused |
| The memory exported as a function, the kind 0 | accepted | refused |
| A function type at `0x61` | accepted | refused |
| The start section with the id 13 | accepted | refused |
| The data count section with the id 13 | accepted | refused |
| The data count after the code | refused, by a written answer | refused |
| A passive data segment with the flag 2 | accepted | refused |
| An import of a table, `0x01` | accepted | refused |
| The version 2 | accepted | refused |
| The global not mutable | accepted | refused |
| The elements from entry 0 of the table | refused, by an open goal | refused |
| A table of external references, `0x6f` | accepted | refused |

Step A5's state accepts ten of the twelve, in 16 to 18 s each: the code follows its spec, and nothing else is
asked there. It refuses two, and neither because the code and the spec differ. With the data count after the code,
the written answer for `encode` names the sections in their order and no longer fits. With the elements from entry
0, the default tactic no longer proves the goal of the element section's function. Neither proof was mended to see
it pass.

With this step all twelve are refused in 13 to 23 s, in `lemmas/ReadModule.antt`. The proofs there write some of
the writer's bytes again, to tell the prover which part a reader takes, so the first error can be at such a copy
and not at the reader. For the last row the copies were changed with the spec: the build is then refused because
the reader expects `0x70` where the bytes have `0x6f`. For the other eleven that was not done. By reading, the
statement of `binary-read` is false in each of the twelve, since the reader does not take the changed bytes, so no
proof of it would pass.

### A mistake in all of them

`0x6f` for `0x70` in the code, in the writer's spec, in the reader and in the lemma, four files:

| Check | Result |
|---|---|
| `bazel build //tools/wasm/encoder:wasm_encoder` | passes, 26 s |
| `bazel build //tools/wasm/...` | passes: the build runs no validator. 22 of the 240 modules change, 19 of canisters and 3 of tests, and have a table of external references |
| `bazel test //tools/wasm/...` | 310 of 311 pass. The encoder's test `table_of_functions`, which has the bytes of a table written out, fails |
| `tools/wasm/tests/check.sh` | 391 `ok` and 9 `FAILED`: `wasm-tools validate` and the script's `wasm-opt` refuse `fn_pointer` and `heap_program` |

So the prover does not find it and the build does not, and the tests find it in two places. `wasm-tools validate`
also refuses two of the changed canisters when it is run on them by hand. No check that ran here does that for a
canister; whether the four scripts that need PocketIC do was not looked into.

### Two changes that pass

Two more were tried because they were expected to pass. They mark where the claim ends:

- The reader also takes `0x7d`, which is `f32` in the format, for `i64`. `bazel build //tools/wasm/encoder/...`
  passes. No lemma speaks of bytes that the writer does not write.
- The reader drops the last instruction of a body whatever it is, and does not ask for `end`. The build passes.
  The writer always ends a body with `end`, so the round trip cannot tell.

## For `BACKEND.md`

What the document says at `bdbfba8a9` that this step makes out of date, beyond what the notes of steps A4 and A5
list, which the document has not taken in yet. The mark for the step would be "(proof A6)".

| Where | What it says | What is true with this step |
|---|---|---|
| Section 0, the status | The steps of the proof and their marks | Step A6 adds a reader for the module to the spec, with its round trip, and a clause on `encode` that its bytes read back as the sections of its `Module`. No module changes. A mark for it is missing |
| Section 2.5, the cost of the proved crates | The seconds of the encoder's build and trial | The build of the encoder after an edit is 43 to 52 seconds here, was 16 to 36; the trial 7 to 10, was 2 to 7. The tool's trial was 85 seconds here, and 96 with step A5 |
| Section 3, the table of parts, the row `encoder/` | The files of `specs/` and `lemmas/` | `specs/` also has `Reader.antt`: a reader of a module's bytes by the format's grammar, the record `Sections`, and what the sections of a `Module` are. `lemmas/` also has `ReadModule.antt`: each section's writer with its reader, and the module |
| Section 3, "What the prover checks", the point on `encode` (proof A3) | "`encode` gives `specs.module_binary` of its `Module`" and where it gives `None` | And: where it gives bytes, `specs.read_module` reads them as `specs.module_sections` of the `Module`: its types, imports, functions, table, memory, global, exports, start function, elements, data count, code, data and custom sections. `module`, `module_with` and `module_with_table` have the like. `Function::body` says that its instructions are whole, and the code section's function says so of all functions |
| The same, "Not proved of the module's spec: that it is WebAssembly's binary format. It was written from the code, section by section, so a mistake that is in both is not found" | | Such a mistake is now found unless the reader shares it: twelve that were tried are refused. The reader was written from the grammar, by the same author, and is not proved to be the format's either. A mistake that is in the code, the writer's spec and the reader is not found by the prover: `0x6f` for a table's `0x70` passes it, and is found by one golden test and by `check.sh` |
| The same, "It does not say that a module is valid either" | | Still so. The reader checks no index and no type |
| Section 14, the point on the encoder | The contracts, the invariant and the model | And a reader of the module in the spec, with the clause on `encode` |
| Section 18.1, the row "No theorem about a module" | The list of what is proved | Add: and that those bytes, read by a reader of the format in the spec, give the sections of that `Module` (proof A6) |
| Section 18.2, "Proof" | "Open beside it is a reader for the module with its round trip, the first check of `specs/Module.antt` that would not be a reading of the file" | Done with this step, for the bytes that `encode` gives. Open: the reader's other direction; that blocks are closed; a reader of more of the format than this crate writes, if a claim needs it. Then the instruction sequences of the operators |
| Section 19, the table of steps | Has no row for this step | A row "proof A6": a reader for the module in the spec, by the format's grammar; `encode` and the three functions that call it are proved to give bytes that it reads back as the sections of the `Module`; two modules with the same bytes have the same sections; no module changes; this file |

Not out of date: section 16. This step adds no test, and the counts are those of the document, 311 tests and 397 `ok`
lines. R33 of section 15 is as step A5's notes have it.

Seen in these checks, and not this step's doing: the build runs no validator, and of the checks that ran here only
`tests/check.sh` validates a module, and only those of the test programs. Canisters with a table that
`wasm-tools validate` refuses passed the build and the 24 tests of `canisters/`. `canisters/check.sh` was not run,
so whether it would refuse them is not known here.

## What comes next

- **The instruction sequences of the operators.** A function of the lowering can say
  `self.new.code ≡ self.old.code ++ [ … ]`. These are the first contracts on what the tool writes, in `src/`, where
  the upgrades are also written, so the step is easier once pull request 33 is in.
- **The module that the tool builds, in the format's terms.** With this step a contract in `src/` can say what the
  bytes of the module read as: which functions are exported under which names, which function starts. None does
  yet.
- **Nesting.** That the blocks of a function's code are closed where `Function::body` adds the final `end`.
- **The reader's other direction**, for the instructions and for the module: that what is read is whole, and a
  reader that takes exactly the grammar. With it the reader could be compared with another decoder on bytes that
  this crate did not write. Nothing needs it yet.
