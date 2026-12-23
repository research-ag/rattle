# Step 9: notes

What was built for `BRIEF-step-9.md`, task by task, and where the code differs from the brief. The brief is the task,
and `BACKEND.md` the specification; neither is edited.

## T0: the baseline and the seven programs

The branch `wasm-backend-step-9` starts at `wasm-backend` (`764280430`) with the brief (`41d6c412b`). Before any
lowering, every module of `tools/wasm` (200) and the dumps of every test program and canister on both paths (192) were
kept, with the output of `canisters/measure.sh`. T5 compares with them.

The seven programs are in `tests/programs/`. Each case is a function of its operands, which `main` calls with
constants, and `main` gives the number of the first case that fails or the program's number. A script wrote them, with
the expected values computed in big integers; it is not committed, since the programs are what is checked. All seven give
their numbers natively, in the interpreter and as `.baseline` (21 tests).

On the default path the optimizer inlines every case into `main`, so its dump has one function and the operations take
constants. It doesn't fold them: every form is still in the dump. On the plain path each library method is a function of
its own, so each form appears once or twice per type there.

### What step 8's tool printed, and the forms in each dump

Rule R11: the count of each new form, by type, in the dump of each path. The error is the first that `mir_to_wasm
compile` or `compile-plain` printed; each run stops at it.

| Program | Path | Step 8's tool | New forms in the dump |
|---|---|---|---|
| `checked_mul` | default | `checked_mul::main: unsupported MIR: the intrinsic Wide(OverflowingMul, Term(2)) into an aggregate` | Wide(OverflowingMul) 2 operands: U8 10, I8 18, U16 10, I16 18, U32 10, I32 18, U64 10, Usize 10, I64 18 |
| `checked_mul` | plain | `core::num::unsigned::arithmetic::impl-u8::overflowing_mul: unsupported MIR: the intrinsic Wide(OverflowingMul, Term(2)) into an aggregate` | Wide(OverflowingMul) 2 operands: U8 2, I8 2, U16 2, I16 2, U32 2, I32 2, U64 2, Usize 2, I64 2 |
| `carrying` | default | `carrying::main: unsupported MIR: the intrinsic Wide(OverflowingAdd, Term(2)) into an aggregate` | Wide(OverflowingAdd) 3 operands: U64 8; Wide(OverflowingSub) 3 operands: U64 5; Wide(WideningMul) 4 operands: U8 6, U16 6, U32 6, U64 9 |
| `carrying` | plain | `core::num::unsigned::carrying::impl-u64::carrying_add: unsupported MIR: the intrinsic Wide(OverflowingAdd, Term(2)) into an aggregate` | Wide(OverflowingAdd) 3 operands: U64 1; Wide(OverflowingSub) 3 operands: U64 1; Wide(WideningMul) 4 operands: U8 2, U16 2, U32 2, U64 2 |
| `saturating_all` | default | `saturating_all::main: unsupported MIR: Binary Add in Saturating mode on Int(U8)` | Add(Saturating): U8 3, I8 6, U16 3, I16 6, U32 3, I32 6, U64 3, I64 6; Mul(Saturating): U8 4, I8 9, U16 4, I16 9, U32 4, I32 9, U64 4, I64 9; Sub(Saturating): U8 3, I8 6, U16 3, I16 6, U32 3, I32 6, U64 3, I64 6 |
| `saturating_all` | plain | `core::num::unsigned::arithmetic::impl-u8::saturating_add: unsupported MIR: Binary Add in Saturating mode on Int(U8)` | Add(Saturating): U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1; Mul(Saturating): U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1; Sub(Saturating): U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1 |
| `bit_counts` | default | `bit_counts::main: unsupported MIR: Unary LeadingZeros on Int(U8)` | CountOnes: U8 5, I8 5, U16 5, I16 5, U32 5, I32 5, U64 5, I64 5; LeadingZeros: U8 5, I8 5, U16 5, I16 5, U32 5, I32 5, U64 5, I64 5; TrailingZeros: U8 5, I8 5, U16 5, I16 5, U32 5, I32 5, U64 5, I64 5 |
| `bit_counts` | plain | `core::num::bits::impl-u8-2::leading_zeros: unsupported MIR: Unary LeadingZeros on Int(U8)` | CountOnes: U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1; LeadingZeros: U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1; TrailingZeros: U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1 |
| `byte_order` | default | `byte_order::main: unsupported MIR: Unary SwapBytes on Int(U8)` | ReverseBits: U8 2, I8 3, U16 3, I16 4, U32 4, I32 5, U64 4, I64 5; SwapBytes: U8 2, I8 3, U16 7, I16 4, U32 6, I32 7, U64 8, I64 5 |
| `byte_order` | plain | `core::num::bits::impl-u8-2::swap_bytes: unsupported MIR: Unary SwapBytes on Int(U8)` | ReverseBits: U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1; SwapBytes: U8 1, I8 1, U16 1, I16 1, U32 1, I32 1, U64 1, I64 1 |
| `rotates_narrow` | default | `rotates_narrow::main: unsupported MIR: Binary RotateLeft on Int(U8)` | RotateLeft: U8 6, I8 6, U16 6, I16 6; RotateRight: U8 6, I8 6, U16 6, I16 6 |
| `rotates_narrow` | plain | `core::num::bits::impl-u8-2::rotate_left: unsupported MIR: Binary RotateLeft on Int(U8)` | RotateLeft: U8 1, I8 1, U16 1, I16 1; RotateRight: U8 1, I8 1, U16 1, I16 1 |
| `signed_edges` | default | `signed_edges::main: unsupported MIR: Unary Abs(Wrapping) on Int(I8)` | Abs(Wrapping): I8 14, I16 14, I32 14, I64 14 |
| `signed_edges` | plain | `core::num::signed::signs::impl-i8::wrapping_abs: unsupported MIR: Unary Abs(Wrapping) on Int(I8)` | Abs(Wrapping): I8 3, I16 3, I32 3, I64 3 |

### What the dumps showed against the brief's table

- **`wrapping_div`** reaches `Div(Strict)` behind a comparison with -1, not `Div(Wrapping)`. So no program reaches
  `Div(Wrapping)` (section 6.11), and it stays refused (R12).
- **`abs`** is `checked_abs` and a panic, and reaches no `Abs`. Only `Abs(Wrapping)` is reached, by `wrapping_abs`
  and `unsigned_abs`; `Abs(Strict)` stays refused.
- **`to_le_bytes`, `to_be_bytes`** reach no `Transmute` from a value to an aggregate. `from_le_bytes` and
  `from_be_bytes` reach `Transmute` from an array to an integer, which the tool has. Section 6.13 isn't built.
- **`WideningMul`** is reached only with four operands: `carrying_mul` passes a constant 0 as the fourth. The form with
  two operands isn't reached and stays refused.
- **Saturating `Add` on `U64`** was built in step 6 too, for `Vec::try_reserve`, beside `Sub` and `Mul`. The brief names
  only those two; nothing is rewritten.
- `usize` is `Usize` in the dumps, which the tool takes as `U64`.
