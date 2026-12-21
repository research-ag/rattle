# Spike: the compiler's own passes in front of the WebAssembly emitter

21 December 2026. Branch `spike/compiler-passes`, on top of `wasm-backend-step-3` (`18193c43`).

## Question

Can `mir_to_wasm` take the MIR that Rattle's own whole-program passes and MIR optimizer write, instead of
the MIR of `rattle mir`? If so, how much of the tool's own work (instances, refusals) does that remove?

## What was changed (69 lines)

| File | Change |
|---|---|
| `compiler/backend/build/src/lib.rt` | `pub fn optimized_mir`: runs the `Config`'s passes, then `optimize::run`, and returns the units. It is the first half of `run_stages`, with no profile and `Outgrown::none()`. No theorem is stated, and the copies that a descriptor may lead to are dropped. |
| `tools/wasm/src/main.rt` | `compile-o3` and `dump-o3`: the same as `compile` and `dump`, after `optimized_mir` with `Config::o3(Scope::WholeProgram)`, on one thread |
| `tools/wasm/BUILD.bazel` | Depends on `//compiler/backend/build:backend` and `//compiler/pool` |

The optimizer doesn't read `Program::hints` (only `quick` and `fallbacks` do), so the tool's `.mir` inputs
are enough. No `.bodies` files are needed.

## Results

All 57 programs of `expected.txt` give the expected status in `wasmtime` through `compile-o3`. All of
their modules pass `wasm-tools validate`. `aborts` still traps with `unreachable`. Four programs give the
same bytes on two runs.

| | `compile` (today) | `compile-o3` |
|---|---|---|
| Test programs that pass | 57 of 57 | 57 of 57 |
| `insertion_sort`, `iter_tools` (refused today for `SystemCall(report)`) | refused | compile, and print 154 and 87, as the native runs do |
| `std` example (`//tests/main:success`) | 525 instances of 495 functions, **71 refused** | 1 instance of 1 function, **1 refused**: `SystemCall(write)` |
| Instances in `gen_struct`, `trait_super`, `closure`, `cmp` | 10, 16, 7, 26 | 1 each |
| Module bytes, sum over the 57 programs | 73,638 | 37,482 |
| Fuel (instructions run in `wasmtime`), `deep_frames` | 293,796 | 187,394 |
| Fuel, `compare_bytes` | 6,489 | 1,150 |
| Fuel, `array_value` | 4,100 | 2,203 |
| Time for the `std` example's dump | 0.02 s | 0.07 s |

The full table is `spike/spike.tsv`, written by `spike/spike.sh` (run it from `rattle/`).

## What this means

1. **It works, at once, with no change to the emitter.** The optimizer's output is MIR in the same `Unit`s,
   and every form that it wrote is one that the tool already lowers.
2. **It removes most of what blocks real programs.** The panic path that stopped `insertion_sort` and
   `iter_tools` is proved dead and dropped. In the `std` example, 70 of the 71 refusals were in code that
   the optimizer removed or folded. What is left is a real system call, which a canister maps to
   `ic0.debug_print`.
3. **The test corpus stops testing the emitter.** `main` takes no input, so the optimizer folds 39 of the
   57 programs to a constant (fuel 2). Under `compile-o3` they test only the module's frame. Tests that
   should reach the lowering need values the optimizer can't know, such as an argument of an exported
   function or an imported value. That is the canister's shape anyway.
4. **The tool's own instance walk wasn't exercised.** Every program, `std` included, came out as one
   function. Programs that keep shared generic code (a `dyn`, a function pointer, polymorphic recursion,
   or code past the optimizer's budget) still need it, or the backend's tables.

## Not checked

- The theorem. `IsBuiltFrom` would need `optimized_mir` to state what `run_stages` states; the build
  crate's other entry points show how. The tool stays unproved either way.
- Copies for descriptors (`Optimized::copies`), which `dyn` will need.
- Programs that keep generic code, threads (atomics stay), or a large program near the optimizer's
  limits.
- Other configs: `Config::dev` with the specializer's fuel, or `Scope::EachCrate`.
- Instruction counts on the Internet Computer itself. Fuel in `wasmtime` is a stand-in.

## Recommendation

Build on the optimizer's output, and keep the tool's own walk only for what it leaves shared. Before
step 4, rewrite the test programs to take their input at run time (an exported function's arguments),
so that the corpus tests the emitter again under `-O3`.
