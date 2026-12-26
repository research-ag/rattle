# What is proved

What the prover checks of the tool today, and where the claims end. The tool as a whole is not proved to keep a program's meaning.

The encoder (`//tools/wasm/encoder:wasm_encoder`) and the tool's sources as a library (`//tools/wasm:mir_to_wasm_proved`) are proved crates. Building them checks that no function has undefined behaviour and that every call meets its `requires`, those of the compiler's crates included.

## The encoder

In the encoder, the two LEB128 writers are also proved to end and to write the bytes that [`encoder/specs`](../encoder/specs/Numbers.antt) gives for the number, and the spec's readers read those bytes back ([`NOTES-proof-step-a1.md`](../NOTES-proof-step-a1.md)).

Every method of `Code` is proved to end and to append the bytes that [`encoder/specs/Instructions.antt`](../encoder/specs/Instructions.antt) gives for its instruction ([`NOTES-proof-step-a2.md`](../NOTES-proof-step-a2.md)).

An instruction is a value of a type in that spec, and the bytes of every `Code` are proved to be those of whole instructions, one after the other: an opcode with what its form puts after it, an index below 2^32 and a number within its type. For that the four methods that take an opcode ask for one of their form, and the tool is proved to pass one at each of its 291 calls ([`NOTES-proof-step-a4.md`](../NOTES-proof-step-a4.md)).

The spec also reads the bytes back, and its reader is proved to give a list of whole instructions back from its bytes, so two such lists with the same bytes are the same list. With that a clause sees a `Code` as the list of its instructions: `op` appends `[ Plain opcode ]`, and the spec of a module takes the code of each function as that list ([`NOTES-proof-step-a5.md`](../NOTES-proof-step-a5.md)).

`encode` is proved to end and to give the bytes that [`encoder/specs/Module.antt`](../encoder/specs/Module.antt) gives for the `Module` that it is passed, and `None` exactly where that spec has no bytes ([`NOTES-proof-step-a3.md`](../NOTES-proof-step-a3.md)).

A second spec, [`encoder/specs/Reader.antt`](../encoder/specs/Reader.antt), reads a module's bytes by the grammar of the binary format, section by section. It is proved to read the bytes that `encode` gives back as the sections of that `Module`: its types, imports, functions, table, memory, global, exports, start function, elements, code, data and custom sections ([`NOTES-proof-step-a6.md`](../NOTES-proof-step-a6.md)).

That the specs are WebAssembly's binary format is not proved.

## The lowering

In `src/`, the lowering's functions for an operand, a unary operator and a binary operator are proved to append the instructions that [`specs/Lowered.antt`](../specs/Lowered.antt) lists for them, and to leave the locals as they were. That is a claim about which instructions are written, not about what they compute, and the lists were written from the code ([`NOTES-proof-step-a7.md`](../NOTES-proof-step-a7.md)).

For most rows of those lists the instructions are also proved to compute the operator as the compiler's specification of the language has it: [`specs/Machine.antt`](../specs/Machine.antt) says what each of the 70 instructions does to a stack and the locals, and [`lemmas/Table.antt`](../lemmas/Table.antt) lists the rows that are covered. The saturating arithmetic is among the rows that are open, and the machine is not proved to be WebAssembly's ([`NOTES-proof-step-a8.md`](../NOTES-proof-step-a8.md)).

The machine is tested against an engine: each of its 70 instructions is run in wasmtime on chosen operands, 10,372 runs in all, and the build checks that the machine computes what wasmtime gave, a value or a trap ([`lemmas/Engine.antt`](../lemmas/Engine.antt), [`NOTES-proof-step-a9.md`](../NOTES-proof-step-a9.md)).

The two claims are also stated as one, for the six functions themselves: from the clause of `operand`, `operand_of`, `unary`, `unary_of`, `binary` or `binary_of`, where the function returns, the code that it appended leaves the value that stands for the language's result, for the covered rows and for operands whose code pushes their values, which constants are proved to do. Those theorems are about a function's clause and not its body, and they are in [`proofs/Steps.antt`](../proofs/Steps.antt) ([`NOTES-proof-step-a10.md`](../NOTES-proof-step-a10.md)).

The shifts and the rotations, whose amount may have another integer type than the value, are proved for every row of their own table on the integer types of at most 64 bits, [`lemmas/Shifted.antt`](../lemmas/Shifted.antt), and stated for `binary_of` and `binary` in the same way, from the clause `shifts` ([`NOTES-proof-step-a11.md`](../NOTES-proof-step-a11.md)).

An assignment to a MIR local whose class has a value is the first statement with a claim. `Lowering::statement` is proved to append what `Lowering::rvalue` appends and then the `local.set`, and from that clause the appended code is proved to keep an invariant, that the WebAssembly locals hold the values of the MIR locals: from locals that hold the values before the statement, it ends with locals that hold the values with the new one, for an operand, a unary and a binary operator and a shift on the covered rows. Such a theorem asks for the values of the operands in the language and for nothing about their code. It takes the class that a type was found to have ([`lemmas/Assigns.antt`](../lemmas/Assigns.antt), [`NOTES-proof-step-a12.md`](../NOTES-proof-step-a12.md)).

In the table of the locals of every `Lowering`, each MIR local whose class has a WebAssembly type has a WebAssembly local, no two MIR locals have the same one, and each is below the frame pointer's. That is the invariant of the type `Lowering`: `lower`, which builds the table, is proved to give it, and each method is proved to keep it. `Lowering::statement` gives it on as a clause, so a theorem on an assignment takes no fact about the table; it takes that the class of the assigned local has a WebAssembly type ([`lemmas/Tables.antt`](../lemmas/Tables.antt), [`NOTES-proof-step-a13.md`](../NOTES-proof-step-a13.md)).

## What is not proved

Beyond that and the opcodes, nothing is proved yet about the `Module` that the tool builds for a program, and the tool itself is still an unproved binary over the same sources.

## Working with the proofs

`bazel build //tools/wasm/...` and `bazel test //tools/wasm/...` build both, so a change that the prover refuses fails them. While editing `src/`, `bazel run //tools/wasm:mir_to_wasm_proved.dev` names the open goals in under a minute; only a build counts. [`NOTES-proof-step-0.md`](../NOTES-proof-step-0.md) has what was checked and what the claim is not.
