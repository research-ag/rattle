# Notes: rotates and `memory.fill`

A change on top of step 4, outside its spec, for performance. The benchmark in `bench/` measured it.

## What it lowers

- `RotateLeft` and `RotateRight` on 32- and 64-bit integers become `rotl` and `rotr`. Wasm takes the amount modulo the width, as the specification of `rotate_right` (`library/core/specs/Numbers/Bits.antt`) does. The amount is widened or wrapped as for a shift. Rotates of 8 and 16 bits stay refused, since Wasm has no rotate of that width.
- A `Repeat` of a constant integer or `bool` whose bytes are all the same is one `memory.fill` over the whole array, such as `[0u8; 64]`, `[0u32; 64]` or `[-1i32; 3]`. Every other `Repeat` stays a loop of element stores, for example `[7u32; 5]`, a repeat of an aggregate, or a value that isn't constant.
- Each form has a test program that passes three ways (native, interpreter, wasmtime, raw and after wasm-opt): `rotates` and `repeat_fill`.

## Against the rules of `SPEC-step-4.md`

- **R21:** no canister of step 4 needs these forms. They come in for speed alone.
- **R18:** the modules of 10 existing programs change bytes, because each makes a zeroed array:
  - five programs of step 3: `array_value`, `transmute`, `swap_large`, `insertion_sort` and `iter_tools`;
  - two of step 4: `panic_swap` and `panic_unwrap`;
  - the canisters `echo`, `counter` and `library`.

  All other modules keep their bytes. All of them pass:
  - `bazel test //tools/wasm/...`: 204 tests;
  - `tests/check.sh`: 138 `ok`;
  - `canisters/check.sh`: 112 `ok`, all 50 cases on PocketIC.

## What it costs and saves

- `memory.fill` costs about 2 instructions a byte on PocketIC, where the loop costs about 18 a byte for `u8`. For a `u64` element the loop writes 8 bytes a step, so a fill saves little there, but it costs no more.
- The `cost` case of `library`: 3,008,902 → 3,007,975 raw, and 2,019,453 → 2,018,586 after wasm-opt.
- SHA-256 of the benchmark, written with loops, a warm run on the empty message, optimised: 18,461 before, 16,221 with only `memory.fill`, 16,157 with only the rotate, and 13,925 with both.
