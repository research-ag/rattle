# Inside the tool

The stages of a run and the exact rule of each: how a value is held, what a function's frame is, how a call passes its arguments, what each form of MIR becomes, and what the module holds. It is for someone who reads or changes the tool. [How it works](how-it-works.md) explains the approach, and [What is supported](lowering.md) lists the forms.

All paths are under `rattle/tools/wasm/`.

## The stages

```text
read the MIR files
  → check entry points and imports        (canisters only)
  → run the compiler's MIR optimizer      (default path only)
  → walk from the roots and number the instances
  → lay out the statics
  → lower each instance to a Wasm function
  → encode the module
```

| Stage | Code | What it does |
|---|---|---|
| Read | `src/main.rt` | Reads the MIR file of the crate and of each crate below it, with the compiler's reader: a file header, versions, limits, then the encoded pair of a `codegen::Unit` and a `mir_library::Foreign`. All files of one run have to be built with the same limits |
| Check | `src/crossings.rt`, `src/canister.rt` | For a canister: reads the crate's `extern "C"` exports and imports, takes the methods from the exports, and checks each import against the table of the system API ([Canisters](canisters.md)) |
| Optimize | `src/optimize.rt` | Makes one call into the compiler's MIR optimizer ([below](#the-optimizer)) |
| Walk | `src/program.rt` | Numbers every instance that the roots reach ([below](#instances-and-calls)) |
| Lay out | `src/statics.rt` | Gives each reached static and thread local an address and builds the data ([below](#statics-and-thread-locals)) |
| Lower | `src/lower.rt`, `src/frame.rt`, `src/types.rt` | Turns each instance into one Wasm function. Most of this page is about it |
| Encode | `encoder/` | Writes the module's bytes with the tool's own encoder, the crate `wasm_encoder` ([below](#the-module)) |

- A stage that meets what it does not support ends the run with an error, and no file is written.
- The same input gives the same bytes, on both paths.
- `wasm-opt` runs after the tool and outside it: the scripts call it, the tool never does.

### The optimizer

- The tool makes one call into the compiler's optimizer, the one of `-O3`, through public items only. All functions and declarations of all crates are handed over as one crate, with `main` or the canister's methods as the roots.
- Its pool has one thread, so that the same input gives the same bytes.
- None of the compiler's whole-program passes run: no pruning, and no folding or emptying of statics. They assume one `main` and fold a static's loads as if `main` were the only code. A canister has many methods that share statics across messages.
- Every function of the crates is kept, also a method that the canister calls itself.
- The page runtime's two functions are roots too, and are never inlined. In a kept module the kept runtime's four functions are roots as well.
- The lowering that follows is the plain path's, on what the optimizer gives back.
- The optimizer may assume that code has no faults: an unchecked index is in range, and a strict operator does not overflow.
- The two paths give the same replies. They differ in the number of instances and in size, and they can differ in what they refuse: the optimizer can resolve a call through `dyn` that the plain path refuses.

## How a value is held

Every MIR type has a class, which says how a value of it is held.

| MIR type | Class | Wasm type | Size, alignment |
|---|---|---|---|
| `Unit` | `Unit` | none | 0, 1 |
| A declared type without variants, such as `!` | `Never` | none | 0, 1 |
| `Bool` | `Bool` | `i32`, 0 or 1 | 1, 1 |
| `U8`, `I8` | `Int` | `i32` | 1, 1 |
| `U16`, `I16` | `Int` | `i32` | 2, 2 |
| `U32`, `I32` | `Int` | `i32` | 4, 4 |
| `U64`, `I64`, `Usize`, `Isize` | `Int` | `i64` | 8, 8 |
| `RawPointer`, `NonNull` | `Pointer` | `i64`, the address | 8, 8 |
| Struct, tuple, enum, array | `Memory` | none; it lives in memory | from the compiler's layout |
| `MaybeUninit<T>` | The class of `T`; if that is `Memory`, the layout of the `MaybeUninit` itself | | |
| `U128`, `I128`, floats, SIMD | refused | | |

- **Canonical form.** A narrow integer is held in an `i32` in canonical form at all times: zero-extended if unsigned, sign-extended if signed. Every operation that can leave that form normalizes its result, which is what "normalize" means below. This keeps comparisons, divisions and shifts of narrow types right.
- **Layouts come from the compiler.** Sizes, field offsets, field order, padding, tags and niches are those of `//compiler/backend/abi/layout`, which the interpreter and the x86-64 backend use too. A tag has 0, 1, 2, 4 or 8 bytes.
- **Alignment.** An aggregate aligned to more than 16 bytes is refused, as a local and as a parameter. Memory from an allocator can have any alignment.
- **Zero-sized aggregates** are `Memory` of size 0. They have a slot address, and a copy of one emits no code.
- **Wide references** such as slices are aggregates of two words.
- **Function pointers** are of class `Pointer` and hold an index into the module's table of functions.
- **A type is asked for through the instance's environment**, never by looking at a function's terms directly. The same term is `U8` in one instance and a struct in the next.

## Memory

[What is supported](lowering.md#memory-and-calls) has the table of addresses. The constants behind it, which are in `src/lower.rt`, `src/frame.rt`, `src/types.rt` and `src/program.rt`:

| Name | Value | Meaning |
|---|---|---|
| `STACK_LIMIT` | 65,536 | Lowest address of the stack |
| `STACK_TOP` | 1,114,112 | First value of the stack pointer |
| `STATICS_BASE` | 1,114,112 | Address of the first static and of the data segment |
| `MAX_FRAME` | 1,048,576 | Largest frame |
| `FRAME_ALIGN` | 16 | Frame sizes are rounded up to it |
| `MAX_ALIGN` | 16 | Largest alignment of an aggregate |
| `MAX_INSTANCES` | 50,000 | Most instances of a module |

- The module has one memory, memory 0, with 64-bit addresses and no maximum. The Internet Computer allows a canister only this one.
- Its first size is the pages up to the end of the data, and at least up to the stack's top: 17 pages for a module without statics. A Wasm page has 65,536 bytes.
- Only the page runtime grows the memory ([The heap](heap.md#the-page-runtime)). Nothing shrinks it; Wasm has no way to.
- There is one global, `SP`, a mutable `i64`: the stack pointer, global 0.
- A kept module has the same stack and lays out the rest in another way, with a first size of 64 pages ([Upgrades](upgrades.md#kept-modules)).

## Functions

### Locals

The Wasm locals of a function, in this order:

1. The result pointer, an `i64`, only if the result is of class `Memory`. It is local 0.
2. The parameters in order: an `i32` or `i64` by class, an `i64` address for `Memory`, none for `Unit` and `Never`.
3. The MIR variables that have a value, in order. Variables of class `Memory`, `Unit` and `Never` get no Wasm local.
4. `fp` (`i64`), `t32` (`i32`) and `t64` (`i64`): the frame pointer and two scratch locals. Always all three.
5. Three more, `i64`, `i64`, `i32`, only in a function with a guarded fill or copy ([Bulk operations](#bulk-operations)).
6. Two more, `i64`, `i64`, only in a function with a `Wide` on a 64-bit type ([Intrinsics](#intrinsics)).

The locals of 5 and 6 are added where the function first needs them, so the group that is needed first comes first.

A variable of an unsupported type is an error only where it is used. Its layout has to exist all the same: at entry the tool checks that the result, each parameter and each variable has a layout, even in a branch that never runs. The interpreter does the same.

### The frame

A function's frame has one slot for each MIR local of class `Memory`, parameters included, in order, and then one for each `WithStorage`, in the order in which the body names them. Each slot starts at its type's alignment. No slot is shared or reused. The size is rounded up to 16. A function with any slot, even one of size 0, has a frame of at least 16 bytes, so that a zero-sized slot has a real address. A frame above `MAX_FRAME` is refused.

A slot's address is `local.get fp`, followed by `i64.const offset ; i64.add` unless the offset is 0.

The prologue, for a frame of `F` bytes; nothing if `F` is 0:

```text
global.get 0 ; i64.const F+65536 ; i64.lt_u ; if ; unreachable ; end
global.get 0 ; i64.const F ; i64.sub ; local.tee fp ; global.set 0
```

So a function with a frame checks the stack on entry and traps when the frame would pass `STACK_LIMIT`. A function without a frame has no check.

After the prologue each `Memory` parameter of a size above 0 is copied into its slot: the slot's address, `local.get parameter`, `i64.const size`, `memory.copy`.

The epilogue, before each `return`; nothing if `F` is 0:

```text
local.get fp ; i64.const F ; i64.add ; global.set 0
```

Every body ends with an `unreachable` after its last statement.

### The calling convention

| Class | As a parameter | As a result |
|---|---|---|
| `Unit`, `Never` | Not passed | No result |
| `Bool`, integers, pointers | By value, one Wasm value | One Wasm value |
| `Memory` | The `i64` address of the caller's slot. The callee copies it into its own slot on entry, so the caller's value never changes | A hidden first parameter: the `i64` address of the caller's target slot. The callee writes it at `Return`. No Wasm result |

- A Wasm function has at most one result. Multi-value is not used.
- A call pushes the target address if there is one, then the arguments in order, then `call`, then a `local.set` if the target has a value.
- The Wasm function index of instance `j` is `K + j`, where `K` is the number of the module's imports. An import has its own index below `K`.
- There are no wrappers. A program's instance 0 is `main` itself, exported as `main`: it has no parameters and the result `U8`, so the export has type `() -> i32`. A canister's methods are exported as they are, with type `() -> ()`.

## Lowering

An instance is lowered as it is: the tool merges no instances, removes no branches and inlines nothing. Code that can never run for an instance's types is lowered like any other, and a refused form in it refuses the instance.

In the tables `[x]` is the code that pushes operand `x`, and `w` stands for `i32` or `i64` by class.

### Statements

| Statement | Wasm |
|---|---|
| `Assign(local, rvalue)` to a value | The rvalue, then `local.set`. Nothing is set for `Unit` |
| `Assign` to a `Memory` local | The rvalue writes into the slot ([below](#rvalues-into-an-aggregate)) |
| `Store(place, operand)` | The place's address, then `[operand]` and a store; a `memory.copy` for an aggregate |
| `Call` | [The calling convention](#the-calling-convention) |
| `WithStorage(local, _, body)` | The slot's address, `local.set local`, the body. No code at its end |
| `Cond(test, a, b)` | `[test] ; if ; a ; else ; b ; end` |
| `Switch(test, arms, otherwise)` | A chain of `if`s, one per arm. An arm's test is `[test] ; const key ; w.eq` for each key, joined by `i32.or`. `otherwise` is innermost. No `br_table` |
| `Block(body)` | `block ; body ; end` |
| `Loop(body)` | `loop ; body ; br 0 ; end` |
| `Exit(depth)` | `br n`. `depth` counts MIR blocks and loops only; `n` counts every open Wasm frame |
| `Return(value)` | The value, or a copy to the result pointer (none for size 0); the epilogue; `return` |
| `Abort(_)`, `Unreachable` | `unreachable` |
| `Bulk` | [Bulk operations](#bulk-operations) |

Every `block`, `loop` and `if` has the empty block type.

### Operands

- `Copy(local)`: `local.get`. A `Memory` local is never pushed as a value.
- `Constant(ty, bits)`: `i32.const` or `i64.const` of the canonical value. `Unit` emits nothing. A constant of a pointer type is its bits.

### Places, loads and stores

A place is `[pointer]` followed by its projections:

- `Field(variant, i)` adds the field's offset, unless that is 0.
- `Element(i)` and `Further(i)` add `[i] * size`. The multiplication is left out for size 1. The arithmetic wraps and nothing checks a bound. The index is a 64-bit integer.
- `Unaligned` emits nothing.

| Class | Load | Store |
|---|---|---|
| `Bool`, `U8` | `i32.load8_u` | `i32.store8` |
| `I8` | `i32.load8_s` | `i32.store8` |
| `U16` | `i32.load16_u` | `i32.store16` |
| `I16` | `i32.load16_s` | `i32.store16` |
| `U32`, `I32` | `i32.load` | `i32.store` |
| 64-bit integers, pointers | `i64.load` | `i64.store` |
| `Unit`, `Never` | `drop` | `drop` |

The alignment hint and the offset of every load and store are 0.

### Rvalues into a value

| Rvalue | Wasm |
|---|---|
| `Operand` | `[a]` |
| `Unary`, `Binary`, `Cast`, `TruncatingCast` | [Operators](#operators) and [Casts](#casts) |
| `Extract(local, variant, i)` | The slot's address, the offset, a load |
| `VariantOf(local)`, `VariantAt(place)` | The address, then the tag is read and turned into the variant's number (below). The result is a `U32` |
| `Load(place)` | The address, a load |
| `AddressOf(place)` | The address |
| `SizeOf(ty)`, `AlignOf(ty)` | `i64.const` from the layout |
| `ConstValue(term)` | `i64.const` |
| `StaticPointer(id)`, `ThreadLocalPointer(id)` | `i64.const address`. For a kept static or thread local of a kept module: `i64.const slot ; i64.load`, the address that the start function wrote into the static's slot |
| `FunctionPointer(target)` | `i64.const` of the target's index in the table |
| `Intrinsic` | [Intrinsics](#intrinsics) |

Reading a variant: if the type has no tagged variant, the address is dropped and the result is the constant of the untagged variant. Otherwise the tag is loaded into `t64` (`i64.load8_u`, `i64.load16_u`, `i64.load32_u` or `i64.load`). The result starts as the untagged variant, or the first tagged one if there is none, and for each tagged variant a `select` replaces it when the tag equals that variant's number.

### Rvalues into an aggregate

- `Operand(Copy)`: a `memory.copy` from slot to slot. Nothing if source and target are the same or the size is 0.
- `Construct(ty, variant, operands)`: each field is written at its offset, in order, then the tag if the variant has one. No temporary is used.
- `Extract`, `Load`: a `memory.copy` into the slot.
- `Repeat`, an array `[value; count]`:
  - If the value is a constant of class `Bool` or an integer of at most 8 bytes, and all bytes of the element are the same, the whole array is one fill: `[address of the slot] ; i32.const byte ; i64.const count * size ; memory.fill`. Examples are `[0u8; 64]`, `[0u64; 5]`, `[-1i32; 3]` and `[true; 2]`. A count of 0 gives a fill of 0 bytes.
  - Otherwise `t64` counts from the length down to 0 and each round writes one element. Examples are `[0x0102u16; 3]`, whose bytes differ, an array of aggregates, and a value that is not a constant.
  - An element of size 0 writes nothing.
- `Wide(op, pair)`, integer arithmetic with two results: both are computed, and then each is stored into its field of the pair ([Intrinsics](#intrinsics)).
- A copy needs equal sizes on both sides.

### Operators

Operands are `Bool` or integers of the class of the operator's type.

| Operator | Modes and types | Wasm |
|---|---|---|
| `Not` | `Bool`; integers | `i32.eqz`; xor with -1, then normalize |
| `Neg` | integers | `0 - a`, then normalize |
| `LeadingZeros`, `TrailingZeros`, `CountOnes` | integers | `w.clz`, `w.ctz`, `w.popcnt`; for 8 and 16 bits see below. The result has the operand's type, and the count of 0 is the width |
| `SwapBytes`, `ReverseBits` | integers | Below |
| `Abs` | `Wrapping`; signed integers | With `s = a >> (width - 1)`, an arithmetic shift: `(a xor s) - s`, then normalize. The smallest value stays itself |
| `Add`, `Sub`, `Mul` | `Strict`, `Wrapping`; integers | `w.add`, `w.sub`, `w.mul`, then normalize |
| `Div` | `Strict`: integers. `Wrapping`: all but `I32`, `I64` | `w.div_s` or `w.div_u`, then normalize |
| `Rem` | `Strict`, `Wrapping`; integers | `w.rem_s` or `w.rem_u` |
| `BitAnd`, `BitOr`, `BitXor` | `Bool`, integers | `w.and`, `w.or`, `w.xor` |
| `Shl`, `Shr` | `Strict`, `Wrapping`; integers | The amount is converted to the value's Wasm type and masked with 7 or 15 for 8 and 16 bits. `w.shl` then normalize; `w.shr_s` or `w.shr_u` |
| `RotateLeft`, `RotateRight` | integers | The amount is converted as for a shift. On 32 and 64 bits: `w.rotl`, `w.rotr`; Wasm takes the amount modulo the width, as the language does, so nothing is masked. On 8 and 16 bits the value is masked to its width and multiplied by `0x01010101` or `0x00010001`, which repeats its bits across the `i32`; then `i32.rotl` or `i32.rotr`, then normalize |
| `Eq`, `Ne`, `Lt`, `Le`, `Gt`, `Ge` | `Bool`, integers | The signed or unsigned comparison. The result is a `Bool` |
| `ThreeWay` | integers | `(a > b) - (a < b)`. The result is an `I8` |
| `Min`, `Max` | `Strict`; integers | `[b][a][b][a]`, a comparison, `select` |
| `Add` | `Saturating`; `U64` | `-1`, `a+b` kept in `t64`, `t64 <u a`, `select` |
| `Sub` | `Saturating`; `U64` | `0`, `a-b`, `a <u b`, `select` |
| `Mul` | `Saturating`; `U64` | `-1`, `a*b`, `a >u (-1 /u (b + (b == 0)))`, `select` |
| `Add`, `Sub`, `Mul` | `Saturating`; every other integer type | Below |

- **`Strict` mode has no check.** An overflow that the interpreter calls a fault wraps here. The same holds for an index out of range. A correct program has no faults; the two paths, and this backend and the interpreter, agree only for code without them.
- A division by zero traps through Wasm's own trap.
- `Div` in `Wrapping` mode on `I32` and `I64` is refused: the smallest value divided by -1 traps in Wasm. The library's `wrapping_div` does not reach it, because it compares the divisor with -1 itself.
- Operators on pointers are refused. `usize` counts as `U64`.

**Bit counts on 8 and 16 bits.** The masks make them right for signed types, whose canonical form has the sign in the upper bits.

| Width | `TrailingZeros` | `LeadingZeros` | `CountOnes` |
|---|---|---|---|
| 8 | `a or 256`, `i32.ctz` | `a and 255`, `i32.clz`, minus 24 | `a and 255`, `i32.popcnt` |
| 16 | `a or 65536`, `i32.ctz` | `a and 65535`, `i32.clz`, minus 16 | `a and 65535`, `i32.popcnt` |

**`SwapBytes`.** On 8 bits it is the operand. On 16 bits: `(a << 8) or ((a and 65535) >> 8)`, then normalize. On 32 bits: `(rotl(a, 8) and 0x00ff00ff) or (rotr(a, 8) and 0xff00ff00)`. On 64 bits the bytes are swapped in pairs and then the pairs in fours, with the masks `0x00ff00ff00ff00ff` and `0x0000ffff0000ffff`, and the result is rotated by 32.

**`ReverseBits`.** Three rounds swap neighbouring bits, then pairs of bits, then the halves of each byte, with masks of the patterns `0x55`, `0x33` and `0x0f`. Then the bytes are swapped as above. On 8 and 16 bits the 32-bit sequence runs on the `i32`, and its result is shifted right by 24 or 16 and normalized.

**Saturating arithmetic on the other types.** `MAX` and `MIN` are the type's largest and smallest value.

| Types | `Add` | `Sub` | `Mul` |
|---|---|---|---|
| `U8`, `U16` | The exact sum in the `i32`; `MAX` if it is above `MAX` | 0 if `a <u b` | As `Add`, with the product |
| `U32` | All ones if the sum is below `a` | 0 if `a <u b` | The product in an `i64`; all ones if it is above `0xffffffff` |
| `I8`, `I16` | The exact result in the `i32`, bounded from above by `MAX` and then from below by `MIN`, each with a `select` | The same | The same |
| `I32` | The same in an `i64`, on the sign-extended operands, then `i32.wrap_i64` | The same | The same |
| `I64` | With `s = a + b`: it overflows if `((a xor s) and (b xor s)) < 0` | With `d = a - b`: it overflows if `((a xor b) and (a xor d)) < 0` | It overflows if the signed high half of the product differs from the sign of its low half |

On `I64` an overflow gives the bound on the side of the exact result: `(a >> 63) xor MAX` for `Add` and `Sub`, and `((a xor b) >> 63) xor MAX` for `Mul`. The results on narrow types are canonical, so nothing is normalized after them.

### Casts

`Cast` and `TruncatingCast` are the same code, from `Bool` or an integer to an integer:

| From, to | Wasm |
|---|---|
| 32 bits to 32 bits | Normalize to the target |
| 32 bits to 64 bits | `i64.extend_i32_s` for a signed source, else `i64.extend_i32_u` |
| 64 bits to 32 bits | `i32.wrap_i64`, then normalize |
| 64 bits to 64 bits | Nothing |

Casts to `Bool` and casts to or from pointers are refused.

### Intrinsics

| Intrinsic | Wasm |
|---|---|
| `Addr` | The pointer itself, as a `U64` |
| `WithAddr` | The second operand, the address |
| `AtomicLoad`, `AtomicStore` | A plain load or store. The ordering is ignored |
| `Swap` | Load into a scratch local, store, the old value |
| `CompareExchange` | Load the old value, store the new one if the old equals the expected, the old value |
| `Fetch` | Only `Add(Wrapping)` on integers: load, add, store, the old value |
| `Transmute(from, to)` | Only from an aggregate to a value of the same size: a load from its slot |
| `Wide(op, pair)` | Only into an aggregate: two results, stored into the two fields of the pair (below) |
| `Select(type)` | Only at a type that is one Wasm value: `[if_true] [if_false] [condition] ; select` (below) |
| `MapPages(size)` | `[size] ; call` of the page runtime's `map_pages`. In an instance of the page runtime itself: `memory.grow` |
| `UnmapPages(pointer, size)` | `[pointer] [size] ; call` of the page runtime's `unmap_pages`. In an instance of the page runtime itself: both operands are evaluated and dropped |
| `RemapPages(pointer, size, new)` | All operands are evaluated and dropped; the result is 0, null |
| `SystemCall` named `report` | The report of a panic ([Canisters](canisters.md#panics)) |

Atomics take `Bool`, integers and pointers. They are plain accesses because a Wasm instance and a canister have one thread.

**`Wide`: arithmetic with two results.** MIR has no checked mode. The library's `checked_` and `overflowing_` methods are a comparison and a plain operator, or this intrinsic. Its first operand gives the integer type. `pair` is a type of two fields; the fields' classes are checked, and their offsets come from the layout. Both results are computed into scratch locals, and then each is stored.

| Form | Types | The pair | How |
|---|---|---|---|
| `OverflowingMul(a, b)` | All eight integer types | The wrapped product; whether the exact product does not fit | 8 and 16 bits: the exact product in an `i32`. 32 bits: in an `i64`. The flag compares it with the wrapped value. 64 bits: the high half, below; `U64` overflows if it is not 0, `I64` if it differs from the sign of the low half |
| `OverflowingAdd(a, b, carry)`, `OverflowingSub(a, b, borrow)` | `U64`; the third operand is a `Bool` | `a + b + carry` or `a - b - borrow`, wrapped; whether it does not fit | Two additions, and a carry out of either sets the flag: `(a + b <u a) or (sum <u a + b)`. For the difference: `(a <u b) or (a - b <u borrow)` |
| `WideningMul(a, b, c, d)` | `U8`, `U16`, `U32`, `U64` | The low half of `a * b + c + d`; the high half | 8 and 16 bits: in an `i32`. 32 bits: in an `i64`. 64 bits: the high half, below, plus the carry out of each of the two additions to the low half |

Every other `Wide` is refused.

**The high half of a 64-bit product.** Wasm's instructions for it cannot be used: the Internet Computer switches the wide-arithmetic proposal off. So it is built from four products of 32-bit halves. With `a = a1 * 2^32 + a0`, and `b` likewise:

```text
mid  = ((a0 * b0) >> 32) + ((a0 * b1) and 0xffffffff) + ((a1 * b0) and 0xffffffff)
high = a1 * b1 + ((a0 * b1) >> 32) + ((a1 * b0) >> 32) + (mid >> 32)
```

That is the unsigned high half. The signed one is `high - ((a >> 63) and b) - ((b >> 63) and a)`, with arithmetic shifts. The low half is `a * b`. The two cross products and the high half are kept in the two extra `i64` locals, and `mid` in `t64`.

**`Select`: one of two values, without a branch.** The MIR operands are `[condition, if_true, if_false]`. Wasm's `select` gives the value pushed first when the condition is not zero, so `if_true` is pushed, then `if_false`, then the condition, then `select`. Both values are evaluated. It is lowered at the classes `Bool`, `Int` and `Pointer`, and refused at `Memory`, `Unit` and `Never`. The library's sorts reach it, and the optimizer turns some branches into it.

### Bulk operations

Operands are a target, a source or a byte, and a size.

- `FillBytes`, `CopyNonoverlapping`, `CopyBytes`: if the size is a constant above 0, the three operands and then `memory.fill` or `memory.copy`. Otherwise the operands go into the three extra locals and the size into `t64`, and the operation is guarded:

  ```text
  block ; local.get t64 ; i64.eqz ; br_if 0 ; get ; get ; get ; memory.fill or memory.copy ; end
  ```

  The guard is needed because Wasm checks the range of a bulk operation even for a size of 0, while Rattle allows any pointer there.
- `CompareBytes` into an `I8` local: a loop over the bytes with the index in `t64` and `(a > b) - (a < b)`, unsigned, in `t32`. It stops at the first difference. Equal ranges give 0.

## Statics and thread locals

- **Which.** The statics that a reached function names through `StaticPointer`, in the order in which the functions are numbered and the statements stand, and then the statics that their constants point to. A static that nothing reaches is not in the module.
- **Where.** In that order from `STATICS_BASE`, each at its alignment. A zero-sized static gets an address and takes no room.
- **Thread locals.** There is one thread, so a thread local is one writable static of zeros. They follow the last static, in the order in which functions first name them. Only the type of a thread local is read.
- **Data.** One buffer from `STATICS_BASE` to the last end, little-endian, written as one active data segment. Statics are in place when the module is instantiated; no instruction writes them. Nothing protects a read-only static.
- **Constants** that a static can hold: scalars up to 64 bits and pointers; aggregates, with fields, tag and zero padding; repeated elements; and a pointer to another static plus an offset, written as that static's address.
- **Refused:** a static with a function pointer or a table pointer; statics and thread locals of 4 GiB or more in all; a static without a declaration.

A canister's statics are its state between messages. In a kept module the statics are in two areas, and a kept static has no address until the start function gives it one ([Upgrades](upgrades.md#kept-modules)).

## Instances and calls

[What is supported](lowering.md#instances) says what an instance is and how the table of functions works. The rules behind it:

- **The roots** are `main` for a program and the methods for a canister, in the order of their export names. They have no generic arguments and get the numbers 0, 1, 2 and so on. In a kept module the kept runtime's four functions are roots after the methods.
- **The walk** takes the instances in number order. For each it reads the body in statement order, nested bodies in place, and resolves every `Call` and every `FunctionPointer` under the instance's environment. A callee not seen before gets the next number. So the number of an instance is fixed by the program alone, and no hash map's order decides anything.
- **Nothing is cached by function alone.** A class, a layout, a signature, a frame plan, a field offset and a number each belong to an instance.
- **`&T` as a generic argument is a plain pointer**, so `keep::<&u8>` and `keep::<&u64>` are one instance. Instances with equal code are not merged.
- **Page intrinsics.** A `MapPages` reaches the page runtime's `map_pages` and an `UnmapPages` its `unmap_pages`, in statement order like a call; `RemapPages` reaches nothing. The instances that those two functions reach are marked, and only in them does a page intrinsic mean the host. A module that reaches no page intrinsic has nothing of the runtime in it.

One function, `program::resolve`, turns a call's target into a callee. The walk, the lowering and the dump all ask it, and nothing else does.

| Target | Result |
|---|---|
| `Function(id, arguments)` | That function with the values of the arguments |
| `Method(source, trait, index, own)` with a known witness | The compiler's `Types::method` gives the implementing function and its arguments; the call's own arguments are added after them |
| `Method` with a witness from a table | Refused |
| `Indirect`, `IndirectC` | Refused |

- A generic argument has to be known in the caller. One that comes from a table is refused.
- A trait method on a known type is therefore a direct call. No table of methods exists at run time.
- A closure is a type of its own with an implementation of `Fn`, so calling one is a `Method` call like any other.
- Dropping needs no special code. In MIR a drop is an ordinary call: a direct call where the type is known, a `Method` call of the `Drop` trait in generic code.

## The module

The encoder writes these sections, in this order, and no others:

| Id | Section | Contents |
|---|---|---|
| 1 | type | One type per import, then one per function. Equal types are not merged |
| 2 | import | Only with imports. All are functions |
| 3 | function | Function `j` has type `K + j` |
| 4 | table | Only with entries. One `funcref` table, minimum entries + 1, no maximum |
| 5 | memory | One 64-bit memory without maximum |
| 6 | global | One mutable `i64`, first value 1,114,112 |
| 7 | export | The exports, then `memory` |
| 8 | start | Only in a kept module: the index of its start function |
| 9 | element | Only with a table. One active segment at index 1 |
| 12 | data count | Only in a kept module: the number 1 |
| 10 | code | Each local is declared on its own |
| 11 | data | One active segment at 1,114,112, and only with data. In a kept module one passive segment, always |
| 0 | custom | Only in a kept module: `icp:private enhanced-orthogonal-persistence`, after everything else |

- A module that is not kept has no start section, no data-count section and no custom section: no names and no canister metadata.
- Beyond Wasm 1.0 the modules use memory64, bulk memory (`memory.copy`, `memory.fill`) and sign extension. They use no multi-value, no SIMD, no threads and no `call_indirect`. Only a kept module has `memory.init` and `memory.size`, in its start function.
- The encoder gives up, and the tool reports `the module is too large`, when a section, a body, a name or the data is longer than 4 GiB.

## Rules of the code

Comments in the code cite these rules by number.

| Rule | Text |
|---|---|
| R4 | Write defensively: `.get(i)` and handle `None`; checked arithmetic for every offset, size and address; refuse on overflow |
| R5 | Refuse what is not supported. No output file is written when anything is refused |
| R6, R26 | The same input gives the same bytes, on both paths. No hash map's order decides anything; the optimizer's pool has one thread |
| R12 | No lowering without a test. A form comes in only with a program or a case that reaches it; otherwise it stays refused |
| R13 | Never look at a function's terms directly; ask the environment |
| R14 | One function resolves a call, for the walk, the lowering and the dump. It also says whether the callee is an import. One function says which function of the page runtime a page intrinsic reaches |
| R15 | Nothing is cached by function alone; everything belongs to an instance |
| R16 | Count instances in the walk and refuse more than 50,000 |
| R17 | The tool does not optimise: no merging of instances, no removal of branches, no inlining |
| R18 | A change does not alter a module that exists, unless it says so: keep every module and dump before the change and compare the bytes after it |
| R19 | The table of the system API is closed. A function enters it only with a canister that calls it and a case that passes |
| R20 | PocketIC decides. Validation, `wasmtime` or reading a module do not show that a canister works |
| R21 | A form that step 3's specification designed and left refused comes in, with that design, when a program or canister reaches it |
| R24 | All four builds, always. Where two builds give different results, do not change an expectation: find out which is wrong |
| R25 | The count of record is the release build's. Every instruction count and memory size says which build and which PocketIC it is from |
| R28 | The library is used as it is. No allocator is copied or written. The page runtime is not an allocator: it stands below the allocators, where the host's pages are |
| R29 | Each program and canister that allocates names one of the library's allocators |
| R30 | A test program's status does not depend on its host: natively, in the interpreter and in `wasmtime` it is the same |
| R31 | Only the page runtime grows the memory. Outside its instances the tool emits no `memory.grow` |
| R32 | Every kept module declares the same first size of the memory, 64 pages, and has the same areas. A change of the areas or of the record takes a new number of the format, so that a memory of the old format is refused and not misread. A change of how the tool describes a type, in `types::describe`, takes a new number too. It changes the fingerprints of the kept statics whose types it touches, so without a new number an older memory with such a static is refused by that static's name, and one without is taken; with a new number every older memory is refused, and the refusal names the format |
| R36 | A change of how the library's allocators lay out the heap takes a new number of the record's format too. The fingerprints have the types of the allocators' statics and not the blocks and headers behind their pointers, so a kept module would take a heap that another layout wrote. The same holds of how the library arranges what a `Vec`, a boxed slice and a block of a `BTreeMap` point to: no fingerprint has it |
| R37 | A kept canister that cannot go on without its state traps in its own `canister_post_upgrade` when the state is not there |
| R38 | A canister whose kept module has `--restores` restores its state in its own `canister_post_upgrade` when the memory has none, or traps |
| R39 | A save is read once, and a kept canister that has its state after an upgrade makes a save none |

The numbers that are missing are rules of the proof and rules on how a step was worked. They are in `BACKEND.md` on the branch [`wasm-history`](https://github.com/research-ag/rattle-wasm/tree/wasm-history), the complete specification of the backend as it was on 2026-12-26. This page is its short form.
