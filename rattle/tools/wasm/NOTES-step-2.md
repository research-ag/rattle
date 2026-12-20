# Notes on step 2: memory and aggregates

What the session that implemented `SPEC-step-2.md` found. The parts follow section 11 of the spec; they are
filled in task by task.

## T1. Programs and dumps

All 19 programs of section 9.1 compile. Their native and interpreter tests pass (38 of 38), so every status in
the spec's table is right, the ten hand-computed ones included.

| Program | Native | Interpreter | MIR forms that step 1 refuses |
|---|---|---|---|
| `storage` | 7 | 7 | `WithStorage`, `Store`, `Load`, `AddressOf`, `NonNull` |
| `struct_value` | 7 | 7 | `Construct`, `Extract`, an aggregate parameter and result |
| `struct_ref` | 13 | 13 | `WithStorage`, `Construct`, aggregate `Store`, `Field` |
| `enum_match` | 44 | 44 | `Construct` with variants, `Extract`, `VariantOf`, aggregate results |
| `array` | 20 | 20 | `WithStorage`, `Construct` of an array, `Element`, `AddressOf` |
| `statics` | 45 | 45 | `StaticPointer`, `Element`, `Construct` of `Ordering`, `VariantOf`, the intrinsics `AtomicLoad` and `Fetch(Add(Wrapping))` (in `core`) |
| `tuple` | 92 | 92 | `Construct`, `Extract` |
| `slice_index` | 201 | 201 | `ConstValue`, `StaticPointer`, `Further`, `Extract` of a slice's fields |
| `for_range` | 45 | 45 | none |
| `recursion_frames` | 21 | 21 | `WithStorage`, `Store`, `Load`, `AddressOf` |
| `deep_frames` | 200 | 200 | `WithStorage`, `Intrinsic(Repeat)`, `Element` |
| `nested` | 24 | 24 | nested `WithStorage`, `Construct` with aggregate fields, `Field, Field` and `Field, Element`, aggregate `Load` |
| `array_of_structs` | 66 | 66 | `Element`, `Field` |
| `array_value` | 43 | 43 | `Intrinsic(Repeat)`, an aggregate parameter, result and `Load` |
| `repeat` | 29 | 29 | `Intrinsic(Repeat)`, `Element` |
| `enum_in_memory` | 41 | 41 | `VariantAt`, `Construct` of a variant stored through a pointer |
| `option_ref` | 32 | 32 | `Option<NonNull>`, `VariantOf`, `Extract`, a `Return` inside a loop |
| `static_ref` | 12 | 12 | `StaticPointer`, a `Load` of a `NonNull` |
| `atomics` | 31 | 31 | `StaticPointer`, the intrinsics `AtomicStore`, `Swap`, `CompareExchange` and `AtomicLoad`, a `Result` result (in `core`) |

Changes to the programs:

- Every struct and enum got `#[derive(Drop)]`. The step-1 probes needed it for P2 and P3, and I added it to the
  new programs that move aggregates (`nested`, `array_of_structs`, `enum_in_memory`) without trying them bare.
- `statics` keeps the probe's writable static, `static COUNT: AtomicU64 = AtomicU64::new(0)`.
- `atomics` uses all five operations: `store`, `swap`, `compare_exchange` (in `updates.rt`, not generic) and
  `fetch_or` (a retry loop on `exchange`, not generic either). The status stays 31.
- `refuses_storage.rt` became `storage.rt`, and probe P8 as first written became `refuses_generic_call.rt`.
- `statics`, `static_ref` and `atomics` are built with `const_eval = True`, through a list `CONST_EVAL` in the
  BUILD file.

### What the dumps show against section 8

No difference is more than a detail:

1. `[v; n]` is `Intrinsic(Repeat(Term(k)), [value])`, where `Term(k)` is the array type and the value is a
   `Constant` or a `Copy`. Its result is assigned to an aggregate local and then stored. As section 8.11 expects.
2. A `match` on `&Cell` is `VariantAt(Place)`, followed by `AddressOf(Place { .., projections: [Field(1, 0)] })`
   and a `Load`. A `match` on a value is `VariantOf(Copy(l))` into the scratch `U32` local.
3. `Store` takes constants as well as locals: `Store(Place { .., ty: Int(U32) }, Constant(Int(U32), 1))`.
4. Projections chain: `[Field(0, 1), Field(0, 1)]` and `[Field(0, 2), Element(Copy(4))]` in `nested`.
5. `Option<&u32>` is `Named(Option, [Type(NonNull)])`. Whether it has a tag is for T7.
6. In `core`, the atomic methods take `Ordering` by value, switch on it with `VariantOf`, and copy it with
   `_6 = Operand(_4)`: an assignment of a `Memory` local from `Operand(Copy)`. `compare_exchange` returns a
   `Result<u32, u32>`, an aggregate result. `intrinsics::retype(self)` is a plain `Operand(_0)`.
7. The atomic intrinsics come with both orderings, `SeqCst` and `AcquireRelease`, chosen by a `Switch`. Both are
   lowered the same.
8. `static_ref` reads `B` with `Load(Place { .., ty: NonNull })` and then reads through it. The static's
   constant is for T8.
9. `Further` appears only for slices (`slice_index`, `refuses_generic_call`).
10. No program produces `SizeOf`, `AlignOf`, `Unaligned`, `Select` or `BlackBox`. By rule R12 they stay refused
    unless a later task finds a program for them.

## T3. Layouts seen

`dump` prints, for each term of a function that names a type, its class and, for an aggregate, its size,
alignment, tag and fields. The layouts the layout crate gives:

```
struct_value  term 0 = struct_value::Point: Memory, size 16, align 8; untagged variant 0; variant 0: tag none; field 0 at 8: U32; field 1 at 0: U64
struct_ref    term 0 = struct_ref::Rec: Memory, size 8, align 4; untagged variant 0; variant 0: tag none; field 0 at 6: U8; field 1 at 0: U32; field 2 at 4: U16
enum_match    term 2 = enum_match::Shape: Memory, size 16, align 8; tag at 0, 4 bytes; variant 0: tag 0; variant 1: tag 1; field 0 at 4: U32; variant 2: tag 2; field 0 at 4: U32; field 1 at 8: U64
enum_match    term 1 = core::option::Option: Memory, size 8, align 4; tag at 0, 4 bytes; variant 0: tag 0; variant 1: tag 1; field 0 at 4: U32
array         term 2 = [U32; 4]: Memory, size 16, align 4; 4 elements of U32, stride 4
tuple         term 1 = generated_5515cc7a453fbe40: Memory, size 8, align 4; untagged variant 0; variant 0: tag none; field 0 at 0: U32; field 1 at 4: U32
slice_index   term 1 = core::slice::RefSlice: Memory, size 16, align 8; untagged variant 0; variant 0: tag none; field 0 at 0: NonNull; field 1 at 8: U64
option_ref    term 1 = core::option::Option: Memory, size 8, align 8; tag at 0, 8 bytes; untagged variant 1; variant 0: tag 0; variant 1: tag none; field 0 at 0: NonNull
statics       term 0 = core::sync::atomic::Ordering: Memory, size 1, align 1; tag at 0, 1 bytes; variant 0: tag 0; variant 1: tag 1; variant 2: tag 2; variant 3: tag 3; variant 4: tag 4
statics       term 2 = core::sync::atomic::plain::Atomic: Memory, size 8, align 8; untagged variant 0; variant 0: tag none; field 0 at 0: core::cell::UnsafeCell
```

- `Point` is as the spec expected: size 16, alignment 8, `y` at 0 and `x` at 8.
- A struct has no tag and says `untagged variant 0`.
- `Option<&u32>` uses the niche of the pointer: the tag is the pointer's 8 bytes, `None` is the number 0, and
  `Some` is the untagged variant. `Option<u32>` has a 4-byte tag.
- The tuple's type is a generated declaration, `generated_...`, not a type of `core`.
- A `Memory` type that is `Never` is told by its declaration having no variants, before any layout is asked for.

## T7. Enums

`enum_match`, `enum_in_memory` and `option_ref` are `ok`. `Option<&u32>` has the niche shape: its tag is the
pointer itself (offset 0, 8 bytes), `None` is the number 0, and `Some` is the untagged variant, so `VariantOf`
reads the pointer and gives 1 unless it is 0. `Option<u32>` and `Shape` have a 4-byte tag at offset 0.

## T8. Statics

`statics`, `static_ref`, `atomics` and `slice_index` are `ok`. `dump` prints the reached statics in address order:

```
static statics::COUNT at 1114112, 8 bytes: 00 00 00 00 00 00 00 00
static statics::LIMIT at 1114120, 4 bytes: 28 00 00 00
static statics::TABLE at 1114124, 4 bytes: 01 02 03 04
static static_ref::B at 1114112, 8 bytes: 08 00 11 00 00 00 00 00
static static_ref::A at 1114120, 4 bytes: 0b 00 00 00
static atomics::CELL at 1114112, 4 bytes: 05 00 00 00
static slice_index::main::string-0 at 1114112, 2 bytes: 61 62
```

- `StaticPointer` and `Constant::Static` name the `id` field of `mir::Static`, as section 8.10 says.
- `B = &A` is a `Constant::Static(A, 0)`: its 8 bytes are `A`'s address, 0x110008.
- `COUNT` comes first because `main` reaches it first: the order is that of first sight, not of declaration.

## T9. `Bulk`, pointer intrinsics, `Transmute`

I tried four probes: `u32::to_le_bytes` and `from_le_bytes`, `str::as_bytes` and `len`, `u64::swap_bytes` and
friends, and `core::alloc::write_zeros`.

| Form | Result |
|---|---|
| `Transmute` of an aggregate to a value | lowered, tested by `transmute`: `core::slice::loading::join_u32` turns `[u8; 4]` into `u32`, and `store_u32` turns `[u8; 2]` into `u16`. A load from the slot's start. |
| `Transmute` of a value, or into an aggregate | refused: no program reaches one |
| `Bulk(_, FillBytes, [to, byte, size])` | lowered, tested by `fill_bytes`, through `core::alloc::write_zeros`, which is public and not generic |
| `Bulk(_, CopyBytes or CopyNonoverlapping, ..)` | refused: every caller in `core` (`ptr::accesses`, `slice::copying`, `slice::slots`) is generic |
| `Offset`, `Distance` | refused: `core` uses neither outside generic code |
| `Addr`, `WithAddr` | refused: the one non-generic user, `slice::loading::load_u64`, is called only by `hash::fold::FoldHasher::mix_bytes`, which also needs `carrying_mul_add`, a 128-bit intrinsic this step refuses. The others (`cell::Cell::swap`, `mem::swapping`, `ptr`) are generic |
| `ExposeProvenance`, `WithExposedProvenance` | refused: not found in non-generic code |

The probes also met `Unary SwapBytes`, `Unary LeadingZeros` and `Binary RotateLeft` on `U64`, which step 1
refuses, and `str::len`, which is generic. `transmute` brought the first test of the `Unaligned` projection:
`store_u32` stores through `Place { .., projections: [Unaligned] }`.

Rule R12 made me take out what I had written for a form that no test reaches: `SizeOf` and `AlignOf`, constants of
pointer types, operators on pointers (section 8.1 allows comparisons), and `Fetch` with `BitAnd`, `BitOr` or
`BitXor` (`core`'s `fetch_or` is a loop on `exchange`, so `atomics` never produces `Fetch(BitOr)`). They are refused
by name.
