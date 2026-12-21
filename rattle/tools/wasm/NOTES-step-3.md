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

### T3

- `refuses_generic_call` and its program left `REFUSED` in this task, not in T8: T3 removes its refusal, so its test could no longer pass. Its body lives on as `slice_len`.
- The entry check (`check_entry` in `lower.rt`) runs before the test for a coroutine's entry, so an instance without a layout is refused for that first.
- Check: `gen_fn` 46, `gen_shapes` 36, `gen_struct` 50 and `gen_recursion` 42 in `wasmtime`; none of their reached instances has a `Method` call. The 43 baseline modules are byte-identical. `bazel test //tools/wasm/...`: 180 tests pass; `check.sh`: 49 `ok` lines, nothing else.

### T4

- Check: `trait_static` 38, `trait_super` 140, `closure` 16 and `drop_glue` 7 in `wasmtime`. `slice_iter` (9), `slice_len` (201) and `option_tools` (31, part B) need no form of sections 8.5 to 8.8 and pass now too, so they joined the `WASM` list in this task. The 43 baseline modules are byte-identical. `bazel test //tools/wasm/...`: 180 tests pass; `check.sh`: 56 `ok` lines, nothing else.
- Refused after T4, for T5: `gen_size` and `mem_swap` (`SizeOf`), `ptr_ops` (`Addr`), `swap_large` (`SizeOf`), `cmp` (`Addr`, `SizeOf`, `Min`, and a `Bulk` into a local of `Int(I8)`). Part B: `insertion_sort` and `iter_tools` also reach `core::panicking::report` (`SystemCall(report)`).

### T5

- Brought in, each with the programs that reach it (rule R12):
  - `SizeOf`: `gen_size`, `ptr_ops`, `mem_swap`, `swap_large`, `cmp`.
  - `Intrinsic(Addr)` and `Intrinsic(WithAddr)`: `ptr_ops`, `mem_swap`, `swap_large`, `cmp`.
  - `Min` in `Strict` mode: `cmp` (`core::cmp::impl-usize::min`).
  - `MaybeUninit` types (class of the inner type; layout of the handle for `Memory`): `mem_swap`, `swap_large`. No `MaybeUninit` constant, and no projection into one, is reached; both stay refused.
- **`Bulk CompareBytes` is a form of section 8.9 (T7) that a part A program needs.** `cmp`'s `[u8; 4] == [u8; 4]` reaches `core::slice::comparing::compare_starts`, so T5's check could not pass without it. It is a loop over the bytes, each pair giving `(a > b) - (a < b)` as an `I8`, up to the first that differs. `cmp` only compares equal arrays, so a new program `compare_bytes` (status 63) compares unequal ones with `<`, `>`, `<=` and `!=`, including a byte above 127. It passes natively, under the interpreter and in `wasmtime`.
- Still refused, as no program reaches them: `AlignOf`, pointer constants, comparisons of pointers, `Max`, `Offset`, `Distance`.
- Check: `gen_size` 25, `ptr_ops` 5, `mem_swap` 56, `swap_large` 66, `cmp` 13, `slice_iter` 9 and `slice_len` 201 in `wasmtime`, so all 15 programs of part A pass. The 43 baseline modules are byte-identical. `bazel test //tools/wasm/...`: 183 tests pass; `check.sh`: 62 `ok` lines, nothing else.

### T6

- `option_tools` (31) passes in `wasmtime`; it needed nothing beyond T4.
- **Dropped: `insertion_sort` and `iter_tools`.** Each has exactly one refused instance: `core::panicking::report: unsupported MIR: the intrinsic SystemCall(report)`. A `SystemCall` is out of scope (section 3). They reach it only on a path that a run never takes:
  - `insertion_sort` (39 instances, 29 functions): `MutSlice::swap with [U8]` and `with [U64]`, the bounds check of `xs.swap`, call `core::panicking::abort`, which calls `abort_at`, which calls `report`.
  - `iter_tools` (46 instances, 43 functions): `impl-Add-for-u32::add`, the overflow check of `+`, calls the same chain.
  Both keep their native and interpreter tests; neither is in the `WASM` list. Every other instance of both programs lowers without an error, so a `report` that traps would be enough to compile them (section 8 of these notes).
- Time: a few minutes; no form of sections 8.5 to 8.9 was missing.

### T8

- `refuses_dyn` is probe G4 (native status 19). `compile` reports two lines: `error: refuses_dyn::main: unsupported MIR: TablePointer` and `error: refuses_dyn::get: unsupported MIR: a method call through a table`. The test checks the second, as section 9.2 says.
- **`refuses_endless`: the walk reaches 50,000 instances.** The compiler accepts the program (native status 3). The layout crate does not stop the walk: every `Wrap<Wrap<..>>` has a handle, so `callee` succeeds at every depth. From some depth on, the instances have no layout (`TooDeep`), which the entry check and the signatures would report, 49,871 lines in all. Section 8.13 asks for the single line `error: more than 50000 instances`, so the walk now records only that line and `lower::program` stops after the walk when it is set (`Instances::too_many`). `compile` ends in under a second (two seconds before, with the other lines). `dump` still prints the 50,000 instances it walked, and the line.
- The refusal tests matched a part of a line (`grep -qF`). T8's check asks for one exact line, so `defs.bzl` now uses `grep -qxF`, and `refuses_float` checks its whole line, with `error: ` in front.
- Check: four refusal tests pass, each with one exact line and no output file. `bazel test //tools/wasm/...`: 185 tests pass. The 43 baseline modules are byte-identical; `check.sh` prints 62 `ok` lines, nothing else.
- T7 was skipped, at the user's word.

## 9. Time

- T1: about an hour, most of it in the probes done before the hand-off.
- T2: about an hour.
- T3: about half an hour.
- T4: a few minutes.
- T5: about an hour.
- T6: a few minutes.
- T7: skipped.
- T8: about half an hour.
