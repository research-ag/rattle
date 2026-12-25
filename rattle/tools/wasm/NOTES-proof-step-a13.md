# Proof, step A13: notes

The table of the locals. The ten theorems of step A12 are about an assignment to a MIR local. Each took two
facts about the table of the locals as hypotheses: the target has a WebAssembly local, and no two MIR locals
have the same one. Both hold of the table that `lower` builds, and step A12 could only say so by reading the
code, because `lower` had no contract.

This step proves them. The type `Lowering` gets an invariant: in its table, no two MIR locals have the same
WebAssembly local, each MIR local whose class has a WebAssembly type has one, and each of those locals is below
the frame pointer's. `lower` is proved to build such a table, and each method to keep it. `Lowering::statement`
gives the invariant on as a clause, and the ten theorems take the two facts from that clause.

One hypothesis comes in their place. It is about the MIR local and not about the table: the class of the target
has a WebAssembly type. "What it is not" says why it is there and what would remove it.

No line of a body changes: the modules of the tests and the canisters are the same bytes as before.

The work is on the branch `wasm-backend-proof-a13`, which began at `6f0934514`, `wasm-backend` with step A12.
While the step was checked, `wasm-backend` moved to `2331adfb4`, with step 6 of the upgrades. That was merged in
at `dd70079e4`, with no conflict, and the checks below are of the merge.

## What is claimed

### The words, in `specs/Lowered.antt`

```
Distinct : List (Option ℕ) → Type 0
Distinct table =
    (a b index : ℕ) → get_elem? table a ≡ Some (Some index) → get_elem? table b ≡ Some (Some index) → a ≡ b

Covers : List (Result Class String) → List (Option ℕ) → Type 0
Covers types table =
    (local : ℕ) (class : Class) (type : ValType)
      → get_elem? types local ≡ Some (Ok class)
      → val class ≡ Some type
      → (index : ℕ) × (get_elem? table local ≡ Some (Some index))

Below : List (Option ℕ) → ℕ → Type 0
Below table bound = (local index : ℕ) → get_elem? table local ≡ Some (Some index) → index < bound

Tabled : List (Result Class String) → List (Option ℕ) → ℕ → Type 0
Tabled types table bound = Distinct table × Covers types table × Below table bound
```

`types` is `Lowering::types`: for each MIR local its class, or the error of its type. `table` is
`Lowering::locals`: the WebAssembly local of each MIR local that has one. `val class` is the WebAssembly type of
a value of the class: `i32` for a boolean and for an integer type of at most 32 bits, `i64` for a longer one
and for a pointer, and none for `Unit`, for `Never` and for a class that lives in memory.

In words: no two MIR locals have the same WebAssembly local (`Distinct`); a MIR local whose class has a
WebAssembly type has a WebAssembly local (`Covers`); and each WebAssembly local of the table is below `bound`
(`Below`).

`Distinct` is the word of step A12. It was in `specs/Computes.antt` and is here now, with the table's other
words. `specs/Computes.antt` gives it on, so `lemmas/Assigns.antt` is unchanged.

### The invariant of the type

```rust
struct Lowering<'c, 't, 'a> {
    …
    types: Vec<Result<Class, String>>,
    locals: Vec<Option<u32>>,
    …
    fp: u32,
    …
    /// What holds of the table of the locals; `specs/Lowered.antt` has the words.
    ghost tabled: { specs.Tabled types locals fp },
}
```

A ghost field of a struct is how Rattle states a type's invariant. The compiler's reference
(`compiler/proving/statements/README.md`, "Invariants") says: "A ghost field is a claim about the real fields of
its struct or variant, and every value that proved code uses meets it", and "It is a goal where a value is
built, and after a field has been written or lent mutably." For `Lowering` that is:

- **Where a `Lowering` is made.** That is one place, in `lower`, after the loop that builds the table. The goal
  there is `Tabled classes locals_of next`: the bound is the frame pointer's local, which is the first local
  after those of the table.
- **In each method.** 59 methods take `&mut self`. A call like `self.code.op(…)` lends the field `code`, and
  after it the invariant is a goal again. So is it where a method passes the whole `self` on to another method.
- **Also where a method gives an error.** The invariant is not under `result ≡ Ok tt`.

### The clause of `statement`

```rust
fn statement(&mut self, statement: Statement<'_>) -> Result<(), String>
    ensures { result ≡ Ok tt → specs.Assigned self.old self.new statement }
    ensures table { specs.Tabled self.old.types self.old.locals self.old.fp }
```

The second clause is new. It is about the lowering that the call started from, and it has no condition. A
theorem of `proofs/Steps.antt` starts from a function's clause, as in steps A10 to A12, so this is the form in
which a theorem can take the invariant. I did not look for a way to name the invariant of a type in a theorem
directly.

### The ten theorems

`statement-assigns-int-binary`, as it is now:

```
pub statement-assigns-int-binary {𝓁} : (trivial : Trivial {𝓁}) (call : ThisCall) (self : MutValue Lowering)
    (target : ℕ) (op : BinaryOp) (ty : Ty) (a b : Operand) (result : Result ⊤ String) (expected : Class)
    (type : ValType) (values : LocalValues) (it : IntTy) (m n : ℤ) (value : Value)
    (ensures : statement-ensures trivial call self (Statement.Assign target (Rvalue.Binary op ty a b)) result)
    (returned : result ≡ Ok tt) (has_class : get_elem? self.old.types target ≡ Some (Ok expected))
    (not_memory : is_memory expected ≡ false)
    → val expected ≡ Some type
    → (ensures.value returned expected has_class not_memory).3.0 ≡ Class.Int it
    → takes_amount op ≡ false
    → sized it ≡ true
    → covered op it ≡ true
    → operand_value values a ≡ Some (int (int_ty_of it) m)
    → fits (int_ty_of it) m ≡ true
    → operand_value values b ≡ Some (int (int_ty_of it) n)
    → fits (int_ty_of it) n ≡ true
    → binary_value (binary_op_of op) (int (int_ty_of it) m) (int (int_ty_of it) n) ≡ Some value
    → Updated values target value self.old self.new
```

In step A12 it had `(target index : ℕ)` and, in the place of the line `→ val expected ≡ Some type`, the two
lines

```
    → get_elem? self.old.locals target ≡ Some (Some index)
    → Distinct self.old.locals
```

The other nine change in the same way: `statement-assigns-copy`, `-int-operand`, `-bool-operand`, `-int-unary`,
`-bool-unary`, `-bool-binary`, `-shift`, `-locals-both`, and `statement-example`. Their conclusions are as in
step A12, with one exception. `statement-example` named the WebAssembly local of the MIR local 2 in a
hypothesis. Now it concludes that there is one:

```
    → (index : ℕ) × (get_elem? self.old.locals 2 ≡ Some (Some index))
      × (list : List Instruction) × (locals : Locals) × (self.new.code ≡ self.old.code ++ list)
      × (run list st ≡ Some (record { stack = st.stack; locals = locals }))
      × (locals index ≡ Some (w32 (pos 44)))
      × Holds self.old.locals (update values 2 (int Syntax.u8 (pos 44))) locals
```

### What every one of them takes

1. **The clause's own hypothesis**, as in step A12: `target` has a class, and it is not one that lives in
   memory.
2. **The class of `target` has a WebAssembly type.** This is new, and it is in the place of the two facts about
   the table. For a class `Bool` or `Pointer` it holds by `refl`, and for `Int it` by the two cases of
   `long it`. It does not hold for `Unit` and `Never`, whose locals have no WebAssembly local; no theorem is
   about those.
3. **The class that a type was found to have**, as in steps A10 to A12.
4. **The values of the operands, in the language**, as in step A12. Three theorems also take that a number fits
   its integer type: both operands in `-int-binary` and `-locals-both`, the shifted value in `-shift`.

## How it is proved

**The loop of `lower`.** This is the code, unchanged:

```rust
for (index, class) in classes.iter().enumerate() {
    let is_parameter = index < parameter_count;
    match class {
        Ok(Class::Memory(aggregate)) => {
            locals_of.push(None);
            if is_parameter { …; incoming.push((next, slot, aggregate.size)); next += 1; }
        }
        Ok(class) => match class.val() {
            Some(val) => { locals_of.push(Some(next)); next += 1; … }
            None => locals_of.push(None),
        },
        Err(_) => locals_of.push(None),
    }
}
let (fp, t32, t64) = (next, next + 1, next + 2);
```

Its invariant, in `proofs/Invariants.antt`, is `Building now.classes now.locals_of now.next` with what the
iterator has left:

```
Building types table next rest =
    Distinct table × Below table next × (from_index (length table) types ≡ rest)
      × ((local : ℕ) (class : Class) (type : ValType)
          → local < length table
          → get_elem? types local ≡ Some (Ok class)
          → val class ≡ Some type
          → (index : ℕ) × (get_elem? table local ≡ Some (Some index)))
```

The entries so far are distinct and below the next free local, and each class so far that has a WebAssembly
type has an entry. The third part says where the loop is: the classes from the table's length on are those
that are left (`from_index` is the library's `drop`). So the class of a turn is the one at the index of the
entry that the turn pushes. The invariant does not use the count of `enumerate`, which may wrap in the
library's spec.

`Below` is there for the proof of `Distinct`: the local that a turn gives is the next free one, and every local
of the table is below that, so it is a new one.

**A turn keeps it.** `lemmas/Tables.antt` has the lemmas. `pushed` says of a list that got one more element
that each element is an old one or the new one at the end. `building-next` is one turn in general: the class
gets an entry `slot`, and the next free local grows or stays. Three lemmas put it in the form of the three ways
of a turn: `building-error` (the error of a type: no local), `building-unvalued` (a class without a
WebAssembly type: no local, and the free local stays, or moves on for a parameter in memory) and
`building-valued` (the next free local, and the one after it is free then).

The written answer `lower-lower-loop-index-preserved` in `proofs/Lib.antt` splits along the `match` of the
body, five ways, and applies one of the three in each.

**What the default tactic found by itself:**

- that `Building` holds before the first turn, of the empty table;
- that after the last turn, when the iterator has nothing left, `Building` gives `Tabled`, which is the goal
  where the `Lowering` is made;
- the invariant after each write and each lend in the methods that have no loop;
- the clause `table` at each return of `statement`.

I had written lemmas for the first two. No proof used them, and I took them out.

**Loops.** A loop keeps only what its invariant says. In nine loops the prover asks that the lowering at the
loop's head is still one with such a table, so their invariants say it: two loops of `switch`, three of
`widening_mul`, two of `compare_bytes`, the one of `reverse_rounds`, and the loop of `lower` that copies the
parameters in memory. Which loops those are, the trial told: without the line it names an open goal
`invariant_of-self`. Other loops need nothing, the one of `Lowering::body` among them and the last loop of
`switch`. I did not work out the rule.

For `reverse_rounds` the tactic no longer proved the turn, which now has two parts. A second written answer
gives them: the first by the tactic as before, the second from the call of `source`.

**The theorems.** `ensures.table` is `Tabled self.old.types self.old.locals self.old.fp`. Its second part,
applied to `target`, `expected`, `type` and the two hypotheses on the class, gives the WebAssembly local of
`target`. Its first part is `Distinct`. Both go to the lemma of step A12, which is unchanged.

## What it is not

- **One hypothesis in the place of two.** A theorem has to know that the target is a local with a value.
  "It is not in memory" does not say that: `Unit` and `Never` are not in memory and have no WebAssembly local.
  Nine of the ten theorems know the class that the rvalue was *found* to have, `Int it` or `Bool`, and the
  body of `statement` gives an error unless that class and the target's class have the same WebAssembly type.
  If the clause said that, the hypothesis would follow in those nine. It cannot say it: the comparison of two
  `Option<ValType>` gives the prover a boolean and no fact about it. I probed that again in this step.
  `statement-assigns-copy` asks nothing of the class that was found, so it would keep the hypothesis.
- **`types` is not said to have the classes of the function's locals.** The invariant relates two fields of a
  `Lowering`. `lower` fills `classes` from the types of the parameters and the variables in two loops with no
  invariant, by `Types::class`, which has no contract. So a "MIR local" in a theorem is an index of
  `Lowering::types`.
- **Not that the table has one entry for each class.** `Building` ties the two lengths in the loop. `Tabled`
  does not say it, and no theorem needs it.
- **Not the converse of `Covers`:** that a MIR local with a WebAssembly local has a class with a WebAssembly
  type. It holds of what the loop builds, and it is not stated.
- **`Below` is used by no theorem.** It is in the invariant because the proof of the loop needs it. It says
  that the frame pointer's local is no local of the table. It does not say where the scratch locals are:
  `t32`, `t64`, `spare`, `extra` and the locals of a wide product are not in the invariant. A planted change
  that makes `t32` and `t64` the same local passes the build.
- **The locals in which the addresses of the parameters in memory arrive.** Such a parameter has no entry in
  the table. Its address arrives in a WebAssembly local, which `lower` counts with `next += 1`. Nothing says
  that this local is not given to a later MIR local as well: a planted change that leaves that `next += 1` out
  passes the build. I did not run the test programs with that change.
- **Not the type of a WebAssembly local.** `lower` also builds the list of the types of the locals,
  `variables`. Nothing is claimed of it.
- **How a ghost field is checked is the compiler's.** That every `Lowering` meets the invariant rests on the
  compiler's rule above. Four planted changes test it here: a method that sets the frame pointer to 0, that
  empties the table, that adds an entry, or that adds a class, is refused.
- **Everything else of step A12's list stays:** no claim about a body, a function or a module; the invariant
  on the values is not shown to hold at the start of a function; the class of a type is taken; the link to
  the language's account goes one way; where a function gives an error, the theorems say nothing.

## What it asks of a later change to `src/lower.rt`

- **A method that writes `types`, `locals` or `fp`** has to keep the invariant, or the build refuses. No method
  does so today.
- **A new loop in a method of `Lowering`** may need the line `tabled now.self.old` for itself in
  `proofs/Invariants.antt`. The trial says so: it names the method and an open goal `invariant_of-self`.
- **A change of the loop of `lower` that builds the table** has to keep `Building`, and the written answer in
  `proofs/Lib.antt` follows the `match` of that loop, arm by arm.

## What changed

| File | What |
|---|---|
| `src/lower.rt` | Three lines: the ghost field with its comment, and the clause `table` of `statement`. No line of a body |
| `specs/Lowered.antt` | 44 lines more: `Distinct`, which was in `specs/Computes.antt`, `Covers`, `Below`, `Tabled`, `Building` |
| `specs/Computes.antt` | `Distinct` is no longer defined here; the file gives on the one of `specs/Lowered.antt` |
| `lemmas/Tables.antt` | New, 144 lines: a turn of the loop keeps `Building` |
| `proofs/Invariants.antt` | 71 lines, 33 before: the invariants of ten loops in five functions, where it had two loops in two |
| `proofs/Lib.antt` | 51 lines more: two written answers, six in all |
| `proofs/Steps.antt` | The ten theorems on an assignment, restated. 35 theorems, as before |
| `specs/Lemmas.antt` | One line: `pub mod Tables` |
| `README.md`, `BUILD.bazel` | A few sentences each |

31 functions of `src/` have an `ensures`, as before. They have 40 clauses, one more.

## How it went

- **The invariant cost less than I expected.** 59 methods take `&mut self`, and each lend of a field makes the
  invariant a goal. The tactic proved all of those goals except in loops, in five functions. The build takes
  as long as before.
- **The two ends of the loop needed no lemma.** See above.
- **A planted change that passed.** I had given the line `tabled now.self.old` to all three loops of `switch`.
  With `⊤` for the last one, the trial and the build pass. That change was no mistake: the loop needs no
  invariant. I took the line out, in the commit `fb5734639`.
- **What I said the step would do, and what it does.** I described it as "this removes two hypotheses from all
  ten theorems". It does remove those two. I did not foresee that one hypothesis on the class of the target
  has to stand in their place.
- **`wasm-backend` moved while the checks ran.** I had checked the step on its first base, `6f0934514`: all
  seven checks passed, with 290 of 290 modules the same bytes. Then I built `2331adfb4` here for a new list of
  modules, 308 of them, merged it, and ran the seven checks and the planted mistakes again. The merge changes
  three lines of `src/lower.rt`, outside the function `lower` and the methods. No proof needed a change.

## The checks

On 4 cores and 15 GiB, from `rattle/`.

| Check | Result on the merge `dd70079e4` |
|---|---|
| Trial of `mir_to_wasm_proved` (`bazel build //tools/wasm:mir_to_wasm_proved.dev`) | Passes. 35 seconds, the first after the merge |
| Build of `mir_to_wasm_proved`, which is the verdict | Passes. 65 seconds |
| `bazel build //tools/wasm/...` | Passes, no error |
| The modules: every `*.wasm` under `bazel-bin/tools/wasm`, by SHA-256, against those of `2331adfb4` built here | 308 of 308 are the same bytes |
| `bazel test //tools/wasm/...` | 353 of 353 pass. 73 ran, the others were cached |
| `tests/check.sh` | 397 `ok`, no `FAILED`, the same lines as on the base |
| `tests/machine.sh` | 3 `ok`: Cranelift, Winch and Pulley, 10,372 vectors each |

The base `2331adfb4`, built here, gives the same numbers: 353 tests, 397 `ok`, 3 `ok`.

Before the merge, on `5e8fb6ae2` against `6f0934514`: all seven pass, 290 of 290 modules the same bytes, 343 of
343 tests, 397 `ok`, 3 `ok`. The commit `fb5734639` after it changes one loop invariant and two comments; of it
I ran the trial and the build, which pass, and the merge on top of it has the full run above.

A trial took 8 to 35 seconds in this step and a build 62 to 73.

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as on the base.

### Planted mistakes

66 cases on the merge, each a change of one file that is taken back afterwards. A case counts as refused when
the trial fails. For a case that passes the trial, the build of `mir_to_wasm_proved` is run as well.

| Kind | Cases | Result |
|---|---|---|
| Nothing changed | 1 | Passes the trial and the build |
| The loop of `lower`: no `next += 1` after a local is given; no local for a class with a value; the local after the free one; the local 0 for every class; a local for a class in memory; a local for the error of a type; no entry for an error; two entries for one class | 8 | Refused, in the written answer of `proofs/Lib.antt` |
| Where the `Lowering` is made: the frame pointer is the local 0; the table is empty | 2 | Refused, goal `invariant_of-lowering` |
| A method that writes: `statement` sets the frame pointer to 0, empties the table, adds an entry, adds a class | 4 | Refused, goals `invariant_of-self` |
| A loop of a method, or the loop of `lower` over the parameters, without the line on the table | 8 | Refused, goals `invariant_of-self`. The ninth loop that has the line is below |
| The invariant of the loop that builds the table: none; the entries below the local after the free one; said of another list | 3 | Refused |
| The words: `Distinct` says nothing; `Covers` gives no entry, the entry of another local, or is about the classes without a type; `Below` with `≤`; `Tabled` without `Distinct`, without `Covers`, or with another bound; `Building` in three ways | 11 | Refused |
| The clause `table` of `statement`: none; of the frame pointer; of another list | 3 | Refused |
| The invariant of the type: none; another bound, twice; of another list | 4 | Refused |
| A theorem: the example finds the local of another MIR local, or the 44 in the local 0; the copy takes the local of another MIR local, or the type of another class | 4 | Refused |
| Each of the ten theorems without the hypothesis on the class of the target | 10 | Refused. This shows that the proof uses it, not that the claim is false without it |
| The statement of a lemma of `lemmas/Tables.antt`, six ways | 6 | Refused |
| **A parameter in memory does not move the free local on** | 1 | **Passes the trial and the build.** A limit, see "What it is not" |
| **`t32` and `t64` are the same local** | 1 | **Passes the trial and the build.** A limit, see "What it is not" |

63 are refused. The two that pass are changes of the body of `lower` that the invariant does not speak of; I
had marked them as expected to pass before the run.

One more by hand, since it changes two files: the loop of `reverse_rounds` without the line on the table, and
its turn left to the default tactic as before this step. The trial refuses it, with two goals
`invariant_of-self`.

The first run, on `5e8fb6ae2`, had two more cases. One gave the last loop of `switch` the invariant `⊤`, and
passed: see "How it went". One put a list of another type in the place of the table, and the type checker
refused it, not the prover, so it tested nothing of this step. Both are off the list.

## For `BACKEND.md`

What the document says at `2331adfb4` that this step makes out of date. The mark for the step would be
"(proof A13)".

| Where | What it says | What is true now |
|---|---|---|
| Section 1, the row "The tool is in the Rust dialect" | 31 functions of `src/` have a contract | Still 31. Add: the type `Lowering` has an invariant on its table of the locals, which `lower` is proved to give and each method to keep (proof A13) |
| Section 2.5, the cost of the proved crates | Since proof A12 a build after an edit took 58 to 78 seconds and a trial 7 to 26 | In this step a build took 62 to 73 seconds and a trial 8 to 35; the range of proof A12 still holds for the build |
| Section 3, the table of parts, `proofs/` | `Lib.antt` has "four written answers"; `Invariants.antt` "has the invariants of two loops"; `Steps.antt` has 35 theorems | Six written answers: the fifth for a turn of the loop of `reverse_rounds`, the sixth for a turn of the loop of `lower` that builds the table (proof A13). `Invariants.antt` has the invariants of ten loops in five functions: `Building` for the loop of `lower` over the classes, and for nine loops that the lowering still has a table as the invariant of its type says (two of `switch`, three of `widening_mul`, two of `compare_bytes`, the one of `reverse_rounds`, one of `lower`). `Steps.antt` still has 35 theorems; the ten of proof A12 are restated |
| The same, `specs/` | `Lowered.antt`: the lists, and since proof A12 `Evaluates`, `Sets`, `Assigns`, `Assigned`. `Computes.antt`: `Holds`, with `Distinct`, `operand_value`, `Moves` and `Updated` | `Lowered.antt` also has the words of the table of the locals (proof A13): `Distinct`, which was in `Computes.antt`, `Covers`, `Below`, `Tabled`, and `Building` for the loop that builds it. `Computes.antt` gives `Distinct` on and no longer defines it |
| The same, `lemmas/` | The files up to `Assigns.antt` and `Meant.antt` | One more (proof A13): `Tables.antt`, a turn of the loop of `lower` keeps `Building` |
| Section 3, "What the prover checks", the bullet on the contracts | "31 functions with 39 clauses" | 31 functions with 40 clauses: `statement` has a second one, `table` (proof A13) |
| The same, the bullet of proof A12 | "Taken and not proved: that the target has a WebAssembly local and that no two MIR locals have the same one, which hold of the table that `lower` builds by reading it (section 6.1), as `lower` has no contract". At its end: "None was put into `lower`, of which no clause speaks" | Both are proved (proof A13). Taken in their place: that the class of the target has a WebAssembly type. A bullet for proof A13: the invariant of `Lowering` (`Tabled`), where it is a goal, the loop of `lower` with `Building`, the clause `table` of `statement`, and the limits of "What it is not". Of 66 planted changes 63 are refused; the two that pass are the limits on the scratch locals and on the locals of the parameters in memory |
| Section 6.1, Locals | "The theorems of proof A12 take two facts about the table that this order gives as hypotheses: … `lower` has no contract that says so." | The two facts are proved (proof A13), as the invariant of the type `Lowering`; `lower` still has no `ensures`. Not proved of this order: that the scratch locals, and the locals in which the addresses of the parameters in memory arrive, are apart from the table's |
| Section 15, R34 | A sequence that `specs/Lowered.antt` describes changes together with its description | Add, or a rule of its own: a method of `Lowering` that writes `types`, `locals` or `fp`, and a change of the loop of `lower` that builds the table, has to keep the invariant of `Lowering`, or the build refuses. A new loop in a method may need the line `tabled now.self.old` in `proofs/Invariants.antt`; the trial names the goal `invariant_of-self` (proof A13) |
| Section 18.1, "No theorem about a module" | "with the table of the locals, the class of a type and the start of a function taken and not proved (proof A12)" | The table of the locals is proved (proof A13). Taken: that the class of the target has a WebAssembly type, the class of a type, and the start of a function |
| Section 18.2, "Proof", the list after "Open:" | "for that invariant, the table of the locals from `lower`, that it holds at the start of a function, …" | The table of the locals is done (proof A13). Open in its place: a fact about the comparison of two classes' types in `statement`; the scratch locals and the locals of the parameters in memory apart from the table; that `types` has the classes of the function's locals. `NOTES-proof-step-a13.md` says what comes next |
| Section 19, the table of steps | Has no row for this step | A row "proof A13": the table of the locals; `Lowering` has an invariant, `statement` a clause `table`, and the ten theorems of proof A12 take no fact about the table. No line of a body and no module changes; this file |

The two sentences that the planning session asked about read right at `2331adfb4`: the one on the operands'
numbers that fit, and the one on `rvalue` and `statement` in section 1.

## What comes next

- **The comparison of the two types in `statement`.** With a fact about it, the clause could say that the
  class that was found and the class of the target have the same WebAssembly type. Then nine theorems would
  not take the hypothesis on the class of the target, and a theorem could say that the value that is set has
  the type of the local. It needs a comparison that the prover knows: a contract for the equality of `ValType`
  in the encoder, if a derived one can carry it, or a `match` in the body, which would be the first change of
  a body in a proof step.
- **The scratch locals and the locals of the parameters in memory.** The invariant can say that they are at
  or above the frame pointer's local, or apart from the table's. A row that sets a scratch local needs that
  before it can have a theorem like those of step A12.
- **That `types` has the classes of the function's locals,** which needs a contract for the class of a type.
- **A clause on `body`**, **the start of a function**, **the converse of the link to the language's account**,
  **casts**, **the open rows** and **a second meaning of WebAssembly**, as the notes of step A12 have them.
