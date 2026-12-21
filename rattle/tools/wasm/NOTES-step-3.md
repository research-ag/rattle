# Step 3 notes: generic functions

Work in progress. The final sections follow `SPEC-step-3.md` section 11.

## 2. Deviations

### T1

- `slice_len` exits with 201: the body of the old `refuses_generic_call`, measured natively and under the interpreter.
- `closure` takes `F: Fn(u32) -> u32 + Drop`. Without the `Drop` bound the program does not compile, since the closure is dropped at the end of `apply`.
- `gen_shapes`, `gen_struct`, `trait_super` and `swap_large` derive `Drop` on their structs (and `gen_shapes` also `Clone, Copy`), which the spec's sketches leave out; generic code needs the bound to drop or copy them.
- All 18 new programs pass natively and under the interpreter (36 tests). Their step-2 dumps are kept outside the repository, as the spec says.

## 9. Time

- T1: about an hour, most of it in the probes done before the hand-off.
