# Step 3 notes: generic functions

Work in progress. The final sections follow `SPEC-step-3.md` section 11.

## 2. Deviations

### T1

- `slice_len` exits with 201: the body of the old `refuses_generic_call`, measured natively and under the interpreter.
- `closure` takes `F: Fn(u32) -> u32 + Drop`. Without the `Drop` bound the program does not compile, since the closure is dropped at the end of `apply`.
- `gen_shapes`, `gen_struct`, `trait_super` and `swap_large` derive `Drop` on their structs (and `gen_shapes` also `Clone, Copy`), which the spec's sketches leave out; generic code needs the bound to drop or copy them.
- All 18 new programs pass natively and under the interpreter (36 tests). Their step-2 dumps are kept outside the repository, as the spec says.

### T2

- `dump::concrete_name` prints the arguments of a generic type in `<` and `>`, as section 8.2 asks for a witness only: `core::option::Option<U32>`, `generated_5515cc7a453fbe40<U8, U64>`. Otherwise two instances of a function over `Pair<u8>` and `Pair<u64>` would have the same name. So ten old dumps differ from step 2's beyond the new first line, only in such names. No module changed.
- A call whose `callee` fails is printed as `call <FunctionRef as Debug>, error: <reason>,(<operands>)`.
- `MAX_INSTANCES` is the tool's own constant, 50000; `limits::MAX_INSTANCES` is 2^22 and is not used.
- Check: `gen_fn` 3, `gen_size` 7, `ptr_ops` 3 and `mem_swap` 5 instances, with the names of section 9.3. The 43 modules of the baseline at `6d76a468` (41 programs, `overflow`, `gcd.baseline`) are byte-identical. `bazel test //tools/wasm/...`: 181 tests pass.

## 9. Time

- T1: about an hour, most of it in the probes done before the hand-off.
- T2: about an hour.
