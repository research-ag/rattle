# Proof, step A12: notes

The invariant on the locals. Steps A10 and A11 say what the code of one operator leaves on the stack, *if* the
code of each operand pushes the operand's value. For a constant that is proved. For a MIR local it was a
hypothesis, `Keep`: "the WebAssembly local has the value". Nothing said why it would.

This step states that hypothesis once, as an invariant: the WebAssembly locals hold the values of the MIR
locals. It proves that an assignment to a MIR local keeps it. So a statement `local = a op b` has a theorem that
asks for the values of `a` and `b` in the language, and for nothing about their code.

For that `Lowering::statement` gets its first clause, on what an assignment appends, and `Lowering::rvalue` and
`Lowering::local` one each. No line of a body changes: the modules of the tests and the canisters are the same
bytes as before.

The work is on the branch `wasm-backend-proof-a12`, which began at `0da467936`, `wasm-backend` with step A11.
When the step was finished, `wasm-backend` had moved to `54a5fbe7b`, with step 5 of the upgrades. That was
merged in at `542038502`, with no conflict: it changes five files of `src/`, none of them `src/lower.rt`, and no
file of `specs/`, `lemmas/` or `proofs/`.

## What is claimed

### The words, in `specs/Computes.antt`

`LocalValues` is the language's own type for the values of a function's locals, `Locals` of
`RattleDenotation.Expressions`: for each MIR local its value, if it has one. `update` there gives one local a
value.

```
Holds : List (Option ℕ) → LocalValues → Locals → Type 0
Holds table values state =
    (local : ℕ) (value : Value) (stood : Val)
      → values local ≡ Some value
      → stand value ≡ Some stood
      → (index : ℕ) × (get_elem? table local ≡ Some (Some index)) × (state index ≡ Some stood)
```

`table` is `Lowering::locals`: the WebAssembly local of each MIR local that has one. `state` has the values of
the WebAssembly locals in the machine of step A8. In words: each MIR local whose value has a WebAssembly value
that stands for it (step A8: a boolean, or a number of an integer type of at most 64 bits) has a WebAssembly
local, and that local has that value. Of a value that nothing stands for, such as an aggregate in memory, it
says nothing.

```
Moves Before After code =
    (st : State) → Before st.locals
      → (locals : Locals) × After locals × (run code st ≡ Some (record { stack = st.stack; locals = locals }))

Updated values target result old new =
    (list : List Instruction) × Appends old new list
      × Moves (Holds old.locals values) (Holds old.locals (update values target result)) list
```

`Updated` is what a step for an assignment is, in values. The step appended a list and changed nothing else of
what `Appends` names. From any state whose WebAssembly locals hold `values`, the list does not trap, leaves the
stack as it was, and ends with locals that hold `values` with `result` as the value of the MIR local `target`.

Two more words: `Distinct table`, no two MIR locals have the same WebAssembly local; and `operand_value values a`,
the value that the language reads from the operand `a`: for a local `values local`, for a constant the
language's `constant_value` at the constant's type.

### For the function

`proofs/Steps.antt` has ten new theorems about `Lowering::statement`, each from the function's clause as the
compiler states it. This is the one for a binary operator:

```
statement-assigns-int-binary :
    (ensures : statement-ensures trivial call self (Statement.Assign target (Rvalue.Binary op ty a b)) result)
    (returned : result ≡ Ok tt)
    (has_class : get_elem? self.old.types target ≡ Some (Ok expected))
    (not_memory : is_memory expected ≡ false)
    → get_elem? self.old.locals target ≡ Some (Some index)
    → Distinct self.old.locals
    → (ensures returned expected has_class not_memory).3.0 ≡ Class.Int it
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

In words: take any call of `Lowering::statement` on the assignment `target = a op b` that returns, where the
operator is no shift and its row is covered (step A8), on an integer type of at most 64 bits. If the language
reads the numbers `m` and `n` from the operands, both fit the type, and the language gives the operator the
result `value`, then the call appended a list which, from WebAssembly locals that hold the values before the
statement, ends with locals that hold them with `value` as the new value of `target`.

| Theorem | The assignment | What it asks of the values |
|---|---|---|
| `statement-assigns-copy` | `target = local` | The local has a value that a WebAssembly value stands for. Nothing is asked of a class |
| `statement-assigns-int-operand` | `target = a`, a local or a constant | `a` has a number of an integer type of at most 64 bits |
| `statement-assigns-bool-operand` | the same | `a` has a boolean |
| `statement-assigns-int-unary` | `target = op a` | `a` has such a number; the row is covered; the language gives a result |
| `statement-assigns-bool-unary` | the same | `a` has a boolean; the language gives a result |
| `statement-assigns-int-binary` | `target = a op b`, no shift | As above |
| `statement-assigns-bool-binary` | the same | Both have booleans; the language gives a result |
| `statement-assigns-shift` | `target = a op b`, a shift or a rotation | `a` has such a number that fits; `b` has a number of an integer type of at most 64 bits, which may be another one; the language gives a result |
| `statement-assigns-locals-both` | `target = first op second`, two locals | The same as for a binary operator, and what the language's account needs; see below |
| `statement-example` | `2 = 0 + 1`, wrapping, in a `U8` | The locals 0 and 1 have 200 and 100 |

`statement-example` ends in plain terms: from any state whose locals hold the values, the list ends with the
stack as it was, with the `i32` 44 in the WebAssembly local of the MIR local 2, and with locals that hold the
values with 44 as the value of the MIR local 2.

### What every one of them takes

1. **The clause's own hypothesis.** `target` has a class, and it is not one that lives in memory. An assignment
   to such a local goes through `assign_memory`, which has no contract.
2. **Two facts about the table of the locals**, which no clause gives: `target` has the WebAssembly local
   `index`, and `Distinct`. Both are true of the table that `lower` builds, by reading it: a MIR local whose
   class has a value gets the next free WebAssembly local, and the counter then grows (`src/lower.rt`, the loop
   over `classes`). `lower` has no contract, so they are read and not proved.
3. **The class that a type was found to have**, as in steps A10 and A11. `rvalue` gives a class, and the theorem
   takes that it is the class of the integer type, or of the booleans. For a binary operator the clause has the
   class of the operands' type inside, as `.3.0`; for a shift also the class of the amount.
4. **The values of the operands, in the language.** This is the hypothesis that replaces the one on the code.

### In the language's own account

`lemmas/Meant.antt` is about the language alone. `run_statement` of `RattleDenotation.Denotation` is what a
statement means: a tree that ends with the values of the locals.

```
binary-assignment-ends :
    evaluate context values (Syntax.binary op of left right) ≡ gives result
    → get_elem? types target ≡ Some ty
    → has_type context result ty ≡ true
    → run_statement context types (Syntax.assign target (Syntax.binary op of left right)) values
      ≡ pure (normally (update values target result))
```

Where the language evaluates the rvalue to `result` with no effect, and `result` has the type of the target, the
statement ends at once, normally, with the locals as `update` gives them. There is one such lemma for each of
the three kinds of rvalue. `locals-binary-evaluates` shows the first hypothesis for an operator on two locals:
the locals have values, the first has the operator's type, and `binary_value` gives a result with all its bits.

`statement-assigns-locals-both` puts the two accounts side by side for `target = first op second`. From one set
of hypotheses it concludes both: the language says that the statement ends normally with locals `update values
target value`, and the code that the call appended goes from WebAssembly locals that hold `values` to locals
that hold `update values target value`. `rvalue_of` there is the compiler's own mapping of an rvalue of MIR to
the language's syntax.

### Two statements

`updated-twice` in `lemmas/Assigns.antt`: two steps that are each `Updated`, the second from the values that
the first left, appended a list that goes from locals that hold the first values to locals that hold the last.
So the invariant goes from one statement to the next. No clause speaks of two statements yet.

## How it is proved

**The clauses.** Three in `src/lower.rt`:

```
fn local(&self, local: u32) -> Result<(Class, Option<u32>), String>
    ensures class { (found : _) → result ≡ Ok found → get_elem? self.now.types local ≡ Some (Ok found.0) }

fn rvalue(&mut self, rvalue: Rvalue<'_>) -> Result<Class, String>
    ensures { (out : _) → result ≡ Ok out → specs.Evaluates self.old self.new rvalue out }

fn statement(&mut self, statement: Statement<'_>) -> Result<(), String>
    ensures { result ≡ Ok tt → specs.Assigned self.old self.new statement }
```

`local` had a clause already, on the WebAssembly local that the table has; `class` is its second. The clauses of
`rvalue` and of `statement` are their first. With them 31 functions of `src/` have a contract, 29 before.

`Evaluates` in `specs/Lowered.antt` is, for an operand and for a unary and a binary operator, what `operand`,
`unary` and `binary` already say; of the other 25 kinds of rvalue it says nothing. `Assigned` is `Assigns` for
an assignment and nothing for the other statements:

```
Sets old new target rvalue =
    (found : Class) × (index : Option ℕ) × (mid : Lowering) × Evaluates old mid rvalue found
      × Appends mid new (set_code index) × (get_elem? old.locals target ≡ Some index)

Assigns old new target rvalue =
    (expected : Class) → get_elem? old.types target ≡ Some (Ok expected) → is_memory expected ≡ false
      → Sets old new target rvalue
```

`mid` is the lowering after `rvalue` and before the set. `set_code` is `[ local_set index ]` for a local that has
a WebAssembly local and nothing for one that has none.

The default tactic proves the clause of `local`, the clause of `rvalue` on every path, and every path of
`statement` that returns early, among them the one through `assign_memory`, where the hypothesis "not in
memory" does not hold. One goal is left, the end of `statement`, where the clause needs `mid`. Its answer is in
`proofs/Lib.antt`: one arm for each kind of statement, and for an assignment the lowering that `rvalue` left.

**The lemmas**, in `lemmas/Assigns.antt`:

1. *An operand's code, from locals that hold the values.* `held-local-pushes`: for a MIR local whose value has a
   standing value, the invariant has the WebAssembly local and what is in it, so `local.get` pushes it.
   `int-operand-pushes` and `bool-operand-pushes` are for any operand. For a constant they need its type:
   `constant-is-int` shows that the language's `constant_value` is a number of an integer type only at that
   type, by going through the fourteen types of the language. So the theorems do not ask for the constant's
   type, as those of step A10 did.
2. *The set.* `set-holds`: locals that hold the values, after the WebAssembly local of `target` is set to what
   stands for `result`, hold the values with `result` at `target`. For `target` itself the local was just set.
   For any other MIR local, `Distinct` says that its WebAssembly local is another one, so it has what it had.
   `set-moves` puts code that leaves the value in front, and `moves-append` puts two such codes in a row.
3. *The step.* `left-updated` and `computed-updated` join a step that is `Computed` (steps A10 and A11) with the
   step of the set into `Updated`. Eight theorems then go from `Sets` to `Updated`, one for each row of the
   table above, with `Holds` as the `Keep` of step A10.

**The theorems** of `proofs/Steps.antt` apply those to the clause.

**The language's account**, in `lemmas/Meant.antt`: `run_statement` on an assignment is `run_rvalue` and then
`finish_with`. With the rvalue evaluated to `gives result`, the first is `pure result`; `pure-bind` of the
language's own proofs about its trees removes it; `finish_with` writes the value where it has the type.

## What it is not

- **Not about a body, a function or a module.** The theorems are about one call of `statement` on one
  assignment. `Lowering::body`, which lowers the statements one after the other, has no clause, so nothing
  chains them in the tool. `updated-twice` is the lemma that such a clause would use.
- **The invariant is not shown to hold at the start of a function.** That is for the prologue and the
  parameters, which have no contract.
- **The table of the locals.** `Distinct` and "the target has a WebAssembly local" are hypotheses, as said
  above.
- **The scratch locals.** No covered row sets a local, so the invariant needs nothing about `t32`, `t64` and the
  two locals of a wide product. A row that sets one would need that no MIR local has it; `Stable` of step A10 is
  the word for that, and it is still unused.
- **The type of a WebAssembly local.** `statement` compares the WebAssembly type of the rvalue's class with the
  type of the local's class and gives an error where they differ. The clause does not have that: the comparison
  of two `Option<ValType>` gives the prover no fact. So no theorem says that the value set has the type that the
  local was declared with. The machine of step A8 does not check it either.
- **The class of a type**, as in step A10: a hypothesis, since `types::scalar` and `types::class` have no
  contract.
- **A constant's value** is the language's `constant_value` at the constant's type. The language's `read` first
  resolves the type in its context and then checks the value against the type. `operand_value` leaves both
  out.
- **The link to the language's account is in one direction and for part of the cases.** It shows that under the
  theorem's hypotheses, and with the values of the right types, the language's statement ends with the values
  that the theorem ends with. It does not show the converse: that whenever the language's statement ends
  normally, the hypotheses hold. That needs the facts that a value of an integer type is a number that fits it,
  and that the class of a type is the one of that type. It is shown for an operator on two locals; for a
  constant operand and for a unary operator only the general lemmas are there. `has_type` is taken as a
  hypothesis: it goes by the layout of a type, and nothing here computes one.
- **Only what has a standing value.** A float, a pointer, an integer of 128 bits and an aggregate have none in
  `stand`, so `Holds` says nothing of them and no theorem assigns one. Whether the language's value of a `usize`
  is the one that the theorems speak of is as open as in step A10.
- **A local with no WebAssembly local**, of class `Unit` or `Never` or of a refused type: the clause covers it,
  with `set_code None`, and no theorem here is about it.
- **Every other statement and rvalue.** The clause of `statement` says nothing of a store, a call, a branch, a
  loop or a return, and the clause of `rvalue` nothing of a cast, a load or an intrinsic.
- **Where the function gives an error, nothing is said.**
- **The machine** is that of step A8, tested in step A9 and not proved to be WebAssembly's. This step adds no
  instruction to it; it uses `local.get` and `local.set`.
- **The rows that are open** stay open, as in the notes of step A11.

## What changed

| File | What |
|---|---|
| `src/lower.rt` | Three clauses, on `local`, `rvalue` and `statement`, a line each. The opening brace of `rvalue` and of `statement` moves to a line of its own. No line of a body |
| `specs/Lowered.antt` | 43 lines more: `Evaluates`, `set_code`, `Sets`, `Assigns`, `Assigned` |
| `specs/Computes.antt` | 51 lines more: `Holds`, `Distinct`, `operand_value`, `Moves`, `Updated` |
| `proofs/Lib.antt` | 38 lines more: the answer for the one goal of `statement` that the default tactic leaves |
| `lemmas/Assigns.antt` | New, 546 lines: the lemmas of "How it is proved", and `example-assignment` |
| `lemmas/Meant.antt` | New, 168 lines: the language's account of an assignment, and `example-meant` |
| `proofs/Steps.antt` | 723 lines, 458 before: the ten theorems above. 35 theorems in all |
| `specs/Lemmas.antt` | Two lines: `pub mod Assigns`, `pub mod Meant` |
| `README.md`, `BUILD.bazel` | A few sentences each |

## How it went

- **The clauses cost little.** I expected `statement` and `rvalue` to be the hard part: `statement` has sixteen
  arms and `rvalue` 28, and each `?` is a path of its own. The default tactic proved every path of
  `rvalue` at the first run, and all but one goal of `statement`.
- **A clause that I dropped.** The first form of `Assigns` also said that the class that `rvalue` gave has the
  WebAssembly type of the local's class. The body checks that. The prover knows nothing of the comparison, so
  the clause could not be proved, and I took it out. "The type of a WebAssembly local" above is what is lost.
- **The language's account could be imported.** The crate depends on the compiler's MIR crate, and with it the
  modules `RattleDenotation` and `RattleTrees` are in reach. No build file changed for it.
- **Most lemmas were accepted at the first run.** I did not take that on trust: I changed a statement in each of
  the two new lemma files and in `proofs/Steps.antt`, and the trial refused each. The planted mistakes below
  are the full check.
- **The link to the language's account is what the brief of this step did not ask for.** It was cheap in the
  forward direction. The converse is the larger piece of work, and it is under "What comes next".

## The checks

On 4 cores and 15 GiB, from `rattle/`. The base is `wasm-backend` at `54a5fbe7b`, and the step is the merge
`542038502`. Both were built here, one after the other.

| Check | `54a5fbe7b` | With this step, `542038502` |
|---|---|---|
| `bazel run //tools/wasm:mir_to_wasm_proved.dev` | passes, 24 s | passes, 19 s |
| `bazel build //tools/wasm:mir_to_wasm_proved` after an edit | passes, 58 s | passes, 59 s |
| `bazel build //tools/wasm/...` | passes, exit 0, no error | passes, exit 0, no error |
| The sha256 of each module | 290 modules | 290 of 290 the same as on the base |
| `bazel test //tools/wasm/...` | 343 of 343 pass | 343 of 343 pass; 63 ran, the others from the cache |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED` | 397 `ok`, no `FAILED`, the same lines |
| `tools/wasm/tests/machine.sh` | 3 `ok` | 3 `ok`: Cranelift, Winch and Pulley, 10,372 vectors each |

Before the merge the seven were run twice on the step alone, on `52f635a0d` and on `95c30aecf`, against the
modules of `wasm-backend` at `456e5d7ce`, which the proof steps up to A11 had left as they were: 270 of 270 the
same, 329 of 329 tests, 397 `ok`, 3 `ok`. Step 5 of the upgrades changes 42 of those 270 modules and adds 20.

The commits after `542038502` change this file alone.

**Not run:** `canisters/check.sh`, `canisters/measure.sh`, `canisters/vectors.sh` and `canisters/vectors-spec.sh`.
This machine has no PocketIC. The modules that they would install are the same bytes as before.

### Planted mistakes

79 changes, one at a time, each to one file, and the file restored after its run. `bazel run
//tools/wasm:mir_to_wasm_proved.dev` refuses all 79. A change that is no mistake, the example of
`lemmas/Meant.antt` with its two values the other way, which also sum to 44, passes the trial and the build.

The list was run twice: on `52f635a0d`, before the merge, and on the merge `542038502`. Both runs refuse the
same 79, each with the same number of errors in the same files, and the control passes both (its build took 60
and 72 s).

| What was changed | Changes | Refused in |
|---|---|---|
| The examples: another number in the local, an `i64` there, the sum not wrapped, another value of an operand, the value left on the stack, another target, the difference for the sum, the new code without the old, another result in the language's account | 10 | The file of the example: `lemmas/Assigns.antt` 7, `proofs/Steps.antt` 2, `lemmas/Meant.antt` 1 |
| The words of `specs/Computes.antt`: `Holds` (3), `Distinct`, `operand_value` (2), `Moves`, `Updated` (2) | 9 | `lemmas/Assigns.antt` |
| The descriptions of `specs/Lowered.antt`: `set_code` (2), `Sets` (2), `Assigns`, `Assigned`, `Evaluates` (4) | 10 | `lemmas/Assigns.antt` 6; `proofs/Lib.antt` 2; `src/lower.rt` 1; `proofs/Lib.antt`, `proofs/Steps.antt` and `src/lower.rt` together 1 |
| The machine: `local.set` leaves the value on the stack; it sets the next local | 2 | `lemmas/Engine.antt` and `lemmas/Runs.antt` |
| A clause in `src/lower.rt`: that of `rvalue` with the code as before; `class` of `local` for the next local; that of `statement` also where it gives an error | 3 | `src/lower.rt` each; `proofs/Lib.antt` for two; `proofs/Steps.antt` for one |
| A body in `src/lower.rt`: `local.tee` for the `local.set`; no set; the operands of `binary` the other way | 3 | `proofs/Lib.antt` 2, `src/lower.rt` 1 |
| The answer in `proofs/Lib.antt`: the old lowering for the one after `rvalue` | 1 | `proofs/Lib.antt` |
| The statement of a lemma | 9 | `lemmas/Assigns.antt` 8, `lemmas/Meant.antt` 1 |
| A hypothesis taken out of a lemma | 18 | `lemmas/Assigns.antt` 15, `lemmas/Meant.antt` 3 |
| A hypothesis taken out of a theorem | 14 | `proofs/Steps.antt` |

What the table does and does not show:

- **The trial checks the lemma files first and stops there.** Six changes to a description are refused in
  `lemmas/Assigns.antt`, and that run does not show whether the proof of the clause would refuse them too. For
  `local.tee` the other half was run: with `local.tee` in the body and the description as it is, the answer in
  `proofs/Lib.antt` is refused.
- **A hypothesis that is taken out is refused because the proof names it.** That shows that the proof uses it.
  It does not show that the claim is false without it.
- **Nothing was planted in `lower`,** where the table of the locals is built. No clause speaks of it, so no
  proof would notice a change there. The two facts about the table are hypotheses for that reason.

### After the pull request was opened

The planning session opened pull request 50 for this step and put one commit on the branch, `f864508f0`, which
changes `BACKEND.md` alone. Since then, on this machine:

- **The seven checks on `f864508f0`** give what the table above has for the merge: both builds pass, 290 of 290
  modules are the same bytes as on `54a5fbe7b`, 343 of 343 tests pass, `tests/check.sh` has its 397 `ok` and
  `tests/machine.sh` its three.
- **The count of contracts.** The table below did not have the row on section 1 at first. A script that counts
  the functions of `src/` with an `ensures` gives 29 at `0da467936` and at `54a5fbe7b`, and 31 at `f864508f0`: 26
  in `src/lower.rt` and 5 in `src/types.rt`.

## For `BACKEND.md`

What the document says at `54a5fbe7b` that this step makes out of date. The mark for the step would be
"(proof A12)".

| Where | What it says | What is true now |
|---|---|---|
| Section 1, the row "The tool is in the Rust dialect" | "Of the tool's `src/`, 29 functions have a contract" (proof A7) | 31: `rvalue` and `statement` are new (proof A12). `local` had one and has a second clause |
| Section 3, the table of parts, `proofs/` | `Lib.antt` has the default tactic "and three written answers"; `Steps.antt` with 25 theorems | Four written answers: the fourth is for the end of `Lowering::statement` (proof A12). `Steps.antt` has 35 theorems: ten of proof A12 about `Lowering::statement` on an assignment |
| The same, `specs/` | `Lowered.antt`: what the lowering appends for an operand and for a unary and a binary operator. `Computes.antt`: the words of proof A10 | `Lowered.antt` also has what `rvalue` appends for those three kinds of rvalue (`Evaluates`) and what `statement` appends for an assignment to a local that is not in memory (`Sets`, `Assigns`, `Assigned`). `Computes.antt` also has the invariant on the locals `Holds`, with `Distinct`, `operand_value`, `Moves` and `Updated` (proof A12) |
| The same, `lemmas/` | The files up to `Shifted.antt`, `Engine.antt`, `Steps.antt` | Two more (proof A12): `Assigns.antt`, the invariant on the locals and what an assignment does to it; `Meant.antt`, what the language's own account says of an assignment |
| Section 3, "What the prover checks" | Bullets up to proof A11 | A bullet for proof A12: `Lowering::statement`, `Lowering::rvalue` and `Lowering::local` have a clause each. For an assignment to a local that is not in memory, `statement` appended what `rvalue` appended and then the `local.set`. From that clause, the appended code keeps the invariant that the WebAssembly locals hold the values of the MIR locals: `Updated`. The hypothesis of proof A10 on the code of an operand is gone from these theorems. Taken, not proved: the two facts about the table of the locals, the class of a type, and that the invariant holds when the function starts |
| Section 6.1, Locals | The order of the WebAssembly locals | Still right. It can say that two properties of this order are what proof A12 takes as hypotheses: a MIR local of a class with a value has a WebAssembly local, and no two MIR locals have the same one. `lower` has no contract that says so |
| Section 7.1, the rows `Assign(local, rvalue)` | What the lowering emits | Still right. The first row can take the mark (proof A12): it is the clause of `statement` |
| Section 7.2, the last bullet | A call of `operand` on a MIR local supplied "the value that its WebAssembly local has" (proof A10) | Add: where the WebAssembly locals hold the values of the MIR locals, that is the value of the MIR local (proof A12, `held-local-pushes`). A constant's type no longer has to be given: `constant-is-int` gets it from the value |
| Section 7.4, Rvalues into a value | What `rvalue` emits | Still right. `rvalue` has a clause for an operand, a unary and a binary operator, which is what `operand`, `unary` and `binary` say (proof A12). The other kinds have none |
| Section 15, R34 | A sequence of the lowering that `specs/Lowered.antt` describes changes together with its description | Add: the assignment in `statement` and the first three arms of `rvalue` are such sequences now (proof A12). With `local.tee` for the `local.set`, with no set, or with the operands of `binary` the other way, the build refuses |
| Section 18.1, "No theorem about a module" | Lists what is proved | Add the assignment to a local, as in the bullet for section 3 |
| Section 18.2, "Proof", the list after "Open:" | "the invariant that a WebAssembly local has the value of its MIR local, which statements need" | Stated, and proved to be kept by an assignment to a local (proof A12). Open in its place: the table of the locals from `lower`, the invariant at the start of a function, a clause on `body` that chains statements, the other statements, and the converse of the link to the language's account. `NOTES-proof-step-a12.md` says what comes next |
| Section 19, the table of steps | Has no row for this step | A row "proof A12": the invariant on the locals, and an assignment to a local keeps it; `statement`, `rvalue` and `local` get a clause each. No line of a body and no module changes; this file |

Section 2.5, the cost of the proved crates: a build of `mir_to_wasm_proved` after an edit took 58 to 78 seconds,
where the document has 63 to 79 after an edit of a lemma. A trial took 7 to 26 seconds, where the document has
7 to 14 after an edit of a lemma and 8 to 22 after an edit of `src/`. So the trial's upper number can go up a
little; nothing else there changes.

## What comes next

- **The table of the locals.** A contract on `lower`, or an invariant of `Lowering`, that gives `Distinct` and
  "a local of a class with a value has a WebAssembly local". That removes two hypotheses from every theorem of
  this step. It also needs the scratch locals to be apart from the table, for the rows that use them.
- **A clause on `body`**, so that the invariant goes through a list of statements in the tool. `updated-twice`
  is the step of that induction. `Updated` has one target; a body needs the same with any new values.
- **The start of a function:** the parameters arrive in WebAssembly locals, and the invariant has to hold
  there.
- **The converse of the link to the language's account:** from "the language's statement ends normally" to the
  hypotheses of the theorems. It needs that a value of an integer type is a number that fits the type, which is
  a fact about the language's layouts, and the class of a type.
- **The class of a type**, **casts**, **the open rows** and **a second meaning of WebAssembly**, as the notes of
  steps A10 and A11 have them.
