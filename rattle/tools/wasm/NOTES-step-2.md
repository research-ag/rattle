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
