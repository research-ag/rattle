# What is supported

The forms of the language that the tool compiles, how generic code becomes functions, and how a module uses its memory. [Inside the tool](internals.md) has the rule for each form.

## The forms

- **Functions**: Generic or not, but not coroutines. Every instance that `main` reaches becomes a Wasm function (see below).
- **Types**: `()`, `bool`, integers of up to 64 bits (`usize` and `isize` are 64 bits), raw pointers and references, and structs, tuples, enums and arrays, aligned to at most 16 bytes. Their layouts come from the compiler's layout crate, `//compiler/backend/abi/layout`. A `bool` or an integer of up to 32 bits is an `i32`, and a wider one or a pointer an `i64`. Narrow integers are kept zero- or sign-extended. A type with no variants, such as `!`, has no value.
- **Statements**: Assignments, `Store`, `WithStorage`, direct calls, method calls through a witness known at compile time, `Cond`, `Switch`, `Block`, `Loop`, `Exit`, `Return`, `Abort` and `Unreachable`, and `Bulk` that fills or compares bytes, or copies them with or without overlap (`memory.copy`, which handles overlap). An abort is Wasm's `unreachable`, so it traps.
- **Values**: Copies of locals, constants (pointer constants too), `Neg`, `Not`, the arithmetic, bitwise, shift and comparison operators in strict or wrapping mode, `RotateLeft` and `RotateRight` on all integers (as `rotl` and `rotr`, which take the amount modulo the width, as the specification of `rotate_right` does; a value of 8 or 16 bits is repeated across the `i32` first), saturating `Add`, `Sub` and `Mul` on all integers, `LeadingZeros`, `TrailingZeros` and `CountOnes` (`clz`, `ctz`, `popcnt`, on a narrow value masked to its width), `SwapBytes`, `ReverseBits`, `Abs` in wrapping mode on signed integers, `ThreeWay`, `Min` and `Max` in strict mode, casts from `bool` to integers and between integers, `Construct`, `Extract`, `VariantOf`, `VariantAt`, `Load`, `AddressOf`, `ConstValue`, `SizeOf`, `AlignOf`, `StaticPointer`, `ThreadLocalPointer` and `FunctionPointer` (see [Memory and calls](#memory-and-calls)). A `MaybeUninit<T>` has the class of `T`. Places may have the projections `Field`, `Element`, `Further` and `Unaligned`.
- **Intrinsics**: `Repeat` (one `memory.fill` when the value is a constant integer or `bool` whose bytes are all the same, such as a zero; otherwise a loop of element stores), `Addr` and `WithAddr`, `Select` of a type that is one Wasm value, a `Transmute` from an aggregate to a value, `Wide` into a pair (`OverflowingMul` on all integers, `OverflowingAdd` and `OverflowingSub` with a carry on `u64`, and `WideningMul` with two addends on unsigned integers; the high half of a 64-bit product is built from four 32-bit products, in two more `i64` locals), the atomics `AtomicLoad`, `AtomicStore`, `Swap`, `CompareExchange` and `Fetch` with a wrapping add, as plain loads and stores, the system call `report` of a panic (see [Canisters](canisters.md)), and the pages of the heap: `MapPages` and `UnmapPages` are calls of the page runtime, and `RemapPages` gives null (see [The page runtime](heap.md#the-page-runtime)).
- **Statics**: Read-only and writable, with constants that are scalars, aggregates, repeats, pointers to other statics and pointer constants. Thread locals are statics of zeros.

Everything else is refused, including `dyn` (tables and method calls through them), indirect calls (a call through a function pointer), floats, 128-bit integers, SIMD, types aligned to more than 16 bytes, system calls other than `report`, pointer comparisons, `Offset` and `Distance`, `Abs` in strict and saturating mode, `Div` in saturating mode, `BitNand`, `BitDeposit`, `BitExtract`, `CarrylessMul`, the intrinsics `FunnelShl` and `FunnelShr`, `Select` of a type that isn't one Wasm value, such as a fat pointer, `Wide` but in the forms above, `Transmute` from a value to an aggregate, a pointer to an import, and `Div` in wrapping mode on `i32` and `i64`. A form is lowered only once a test program produces it. Faults that MIR leaves undefined, such as a division by zero or an index out of range, get no check.

## Instances

Generic code is compiled once for each list of generic arguments it is used with, as in the bootstrap backend. An instance is a function and its arguments, closed types, numbers or witnesses (the fact that a type implements a trait), as handles of the layout crate. The walk starts at `main`, number 0, and numbers each new instance in the order of its first call, reading bodies in statement order. One function, `program::resolve`, turns a call into an instance, or into an import in a canister, under the caller's arguments; the walk, the lowering and the dump all use it. A method call through a known witness becomes a direct call to the impl's function. An instance is lowered like a plain function, with every type question answered under its arguments, so `swap with [U8]` and `swap with [U64]` are two Wasm functions with different frames. Instances are not merged. A program with more than 50,000 instances is refused, so a program whose instances never end fails with `error: more than 50000 instances`.

An instance is named `f with [A, B]` in errors and in `dump`, with a generic type shown as `Option<U32>` and a witness by its impl's name.

## Memory and calls

The module has one memory with 64-bit addresses and no maximum, and one global, the stack pointer.

| Addresses | Hold |
|---|---|
| 0 to 65535 | nothing, so a null or small pointer names no object |
| 65536 to 1114111 | the stack, 1 MiB, which grows down from 1114112 |
| from 1114112 | the reached statics, in the order the program first names them, as one data segment, and then the reached thread locals, as zeros |
| beyond the first size of the memory | the heap: pages of the page runtime, the only code that runs `memory.grow` |

A function pointer is an index into the module's one table of functions, as an `i64`. The walk reaches a function through a pointer as it does through a call, and gives it the next place in the table in the order it first sees the pointer; entries start at 1, so that no function pointer is 0, which `Option<fn()>` reads as `None`. Entry 0 is null. A module whose code makes no function pointer has no table. The dump lists the table after the thread locals: `table entry 1 = fn 43 os::thread_local::destroy with [...]`. Nothing calls through the table yet: indirect calls are refused.

Each function with aggregates or `WithStorage` takes one frame of fixed size on entry, at least 16 bytes, so that zero-sized storage too has a real address. It checks the stack first and traps with `unreachable` if the frame would go below 65536. A struct, tuple, enum or array always lives in a frame slot or behind a pointer. An aggregate argument is passed as the address of the caller's value, and the callee copies it into its own slot. An aggregate result is written through an address that the caller passes as a hidden first parameter.
