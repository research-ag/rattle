# Upgrades

A canister's state can survive an upgrade in two ways.

| | Kept module | Stable memory |
|---|---|---|
| What survives | The statics that the canister marks, and the heap, where they are | What the canister writes out before the upgrade |
| What an upgrade costs | The same for a large state as for a small one | Instructions for each entry of the state, to save it and to load it |
| When the state's types change | The memory is refused, unless the canister moves the value over two versions | The new module reads the old format |

A kept module is the way to use where it fits. Stable memory is the way to a module that can't take the memory as it is.

## Kept modules

`mir_to_wasm canister --kept` writes a module that keeps the canister's state across an upgrade. The Internet Computer hands the memory of the installed module to the new one when the upgrade asks for it (`wasm_memory_persistence = opt variant { keep }` among the flags of `install_code`) and the new module has the empty custom section `icp:private enhanced-orthogonal-persistence`. Nothing is written out before the upgrade and read back after it: the statics and the heap are where they were. A canister's source is the same for both kinds of module, and only a kept module has the section. [`NOTES-upgrades-step-2.md`](../NOTES-upgrades-step-2.md), [`NOTES-upgrades-step-3.md`](../NOTES-upgrades-step-3.md), [`NOTES-upgrades-step-4.md`](../NOTES-upgrades-step-4.md) and [`NOTES-upgrades-step-5.md`](../NOTES-upgrades-step-5.md) have the design and its limits.

| Addresses | What is there | In an upgrade that keeps the memory |
|---|---|---|
| 1,048,576 to 1,114,111 | The stack | Starts empty: the stack pointer is a global, and globals are new |
| 1,114,112 to 2,097,151, the module area | The tool's own data: a slot for each kept static's address, what the start function needs to find each, and the texts of its traps; then the statics that aren't kept, such as string literals, tables and the canister's statics without the mark, in the order in which the code reaches them; then the thread locals that aren't kept | Written again by each module: a new module's constants are its own, and a static that isn't kept has its first value again |
| 2,097,152 to 4,194,303, the kept area | A record: a head of 32 bytes, and for each kept static an entry of 72 bytes, its name and its bytes | Kept |
| From 4,194,304 | The heap's pages | Kept, with the memory's size |

The canister says what is kept: a static or a thread local of the canister whose type is `persist::Kept<T>`, of the crate [`canisters/persist.rt`](../canisters/persist.rt), or one that the module's command names after `--keep`. Every other static of the canister has its first value after an upgrade, as after an install, and every other thread local is zeros. Of the library's crates and the page runtime the module keeps, without a mark, each static that the compiler calls writable and each thread local but one: they are the heap's state, which the kept heap can't be read without. The one is `os::thread_local::REGISTERED`, the library's list of the thread locals that were used, which no module keeps and no word can name: a thread local joins it at its first use, with a node that is in the thread local's own bytes, and a thread local that is not kept is zeros again after an upgrade and joins again.

```rust
use persist::Kept;

static COUNT: Kept<AtomicU64> = Kept::new(AtomicU64::new(0)); // kept
static CALLS: AtomicU64 = AtomicU64::new(500); // 500 after every upgrade
```

A thread local of `access::thread_local!` is kept by the word alone. The macro declares the thread local `NAME::SLOT` of the library's type `ThreadLocal<T>`, so the mark can't be its whole type, and a crate that is proved can't name `persist`, which is not. Such a state needs no change of its source:

```rust
thread_local! {
    static STATE: Option<Box<Till>> = None; // kept by `--keep till::STATE::SLOT`
    static CALLS: u64 = 0; // 0 after every upgrade
}
```

The word says for the type what `Persist` says with the mark, and the tool checks the type in both cases. A name after `--keep` that the module has no static or thread local of is an error, and a later version whose command leaves the word out is refused at the upgrade, as one that takes the mark off is: the memory has a kept static that the module neither has nor drops.

`Kept<T>` gives its value by `Deref`, and asks for `T: Persist`. `Persist` is a marker trait for the types whose values point to nothing but what they own on the heap: an upgrade keeps the heap and the kept statics, and the constants, the other statics and the functions are the new module's. `persist` implements it for the types of `core` that are so, for `ic0::State`, `Box` and `Vec`, and not for a reference, a raw pointer or a function pointer; a canister says it of a type of its own with `unsafe impl Persist`.

The compiler can't check that word, so the tool checks the type: it refuses a kept static or thread local of the canister whose type holds a pointer that is not an owner's, in the static itself or in what its owners point to, and names where the pointer is. The owners that the tool knows are four types of the library: `Box`, `Vec`, the boxed slice `BoxSlice`, and `BTreeMap` of `std`. A reference, a borrowed slice or text, a raw pointer and a function pointer are pointers that it refuses. So is a pointer of its own in any other type, as in an `Rc`.

A type of the library that has its memory in one of the four is let through: a `String` is a `Vec<u8>` inside, a `BTreeSet` a map, and a `VecDeque` has the block of a boxed slice. `persist` implements `Persist` for `Box` and `Vec` alone, as before: a canister says `unsafe impl Persist` of its own type that has a map or a boxed slice in a static with the mark. In a kept thread local of `access::thread_local!` the tool checks the value's type, and not the pointers of the library's `ThreadLocal` around it, which nothing follows after an upgrade.

The mark is known by its name and has to be the static's whole type: the tool refuses a static or a thread local with `persist::Kept` inside another type. It looks for the mark in the fields of the type and in the elements of its arrays, and not behind a pointer: a `Vec<Kept<u8>>` is not refused, and its inner mark keeps nothing. Without `--kept` a `Kept<T>` is a `T` and nothing more.

A kept static has no fixed address: the record has its name and its address, and the code reads the address from the static's slot. A kept module's memory starts with 64 pages in every version, and its data is one passive segment, so the system writes nothing into a kept memory. The module's start function does. It copies the module area, checks the record's head, or writes one into a new memory, which is 64 pages of zeros, and then calls the kept runtime ([`runtime/kept.rt`](../runtime/kept.rt)), which is part of every kept module, for each kept static:

| A kept static of the new module | What happens |
|---|---|
| The memory has one of its name, size, alignment and type | It keeps its address and its bytes. What it starts with in the new module doesn't count |
| The same, and its type holds no cell (`UnsafeCell`, and so `Cell`, `RefCell`, the atomics, `ic0::State`; an array of no elements holds none): a struct of numbers, say | The same, if it starts with the same bytes as in the module that made it. If not, the upgrade is refused: the tool can't tell whether the program writes such a static, and if it doesn't, the memory's value is not the new module's |
| The memory has one of its name with another size or alignment | The upgrade is refused |
| The memory has one of its name, size and alignment with another type | The upgrade is refused |
| The memory has none of its name | It gets the first room of the kept area that holds it, and its first bytes. The upgrade is refused if no room holds it; no static is moved to make room |

A static's type is known by its fingerprint, which the record has for each kept static: a hash of the lines that `dump-canister --kept` prints after the static, one for its type and for each type which that names, in a field, as an array's element, or as a generic argument. A line has the type's name, its size, its alignment, its tag, and each variant's fields with their types and offsets. What a `Box` or a `Vec` points to has no field in it, and is described through the generic argument, so the type of what a kept static owns on the heap is part of the static's fingerprint.

A module is refused, then, if a kept static's type, or a type that it reaches, has another field, another variant, another name or path, or the same fields at other offsets than in the module that made the memory. The library's kept statics have fingerprints like the canister's, so a library whose heap keeps its state in other types is refused too.

The fingerprint does not see two fields of one type that change places, since the MIR has no names of fields, or a value that the new code reads in another sense. A kept type that names more than 1,024 types is refused: one that holds itself with a larger generic argument behind a `Box` or a `Vec`, as a `Nest<T>` with a field of the type `Option<Box<Nest<Vec<T>>>>` does, names no end of them, and the compiler takes it.

Nothing converts a kept value, and no word takes a memory whose fingerprint differs. A canister gives a kept value another type in two versions: one that has the static with the type that it had and a new static of the new type, and moves the value in its `canister_post_upgrade`; and a later one without the old static, in a module that drops it. The hook runs at every upgrade that keeps the memory, also at one that finds no old value, since the version was installed new or the old static was dropped before. So the new static says whether it has the value that counts, and each write to it says so too. Versions nine and ten of [`shapes`](../canisters/shapes/nine/shapes.rt) do so. A fingerprint has the types of the library that the static's type names, `ic0::State` and `Box` among them, so a library that lays one of those out in another way refuses every memory from before it, and such a memory can't be converted this way.

And for each static of the memory that the new module doesn't keep, which is also a static whose mark the new module took off:

| A static of the memory | What happens |
|---|---|
| Its name follows `--drop` in the module's command | Its entry leaves the record, and its room is free |
| It is a static of the library or of the page runtime | It stays as it is. A version that reaches no function of the heap leaves the heap's statics for a later one that does |
| Any other | The upgrade is refused with its name: state would be lost without a word |

A refusal is a trap of the start function, with a text that starts with `kept: ` and names the static. It leaves the canister with the module and the memory that it had. The record's format has the number 3, since an entry has the fingerprint; a memory of a module of steps 3 and 4, whose number is 2, or of step 2, whose number is 1, is refused, whatever its statics are.

The module's export `canister_post_upgrade` is a guard that the tool adds. It traps when the start function found a new memory, since an upgrade that did not keep the memory would lose the state without a word; otherwise it calls the canister's own `canister_post_upgrade`, if it has one. With `--restores` in the module's command it does not trap, and calls that function in a new memory too: the canister then restores its state from [stable memory](#stable-memory), or traps itself. The first install and a reinstall run `canister_init`, as for any module. An upgrade to a kept module without a word, from a module that has the section, is refused by the system, and a module without the section takes the place of a kept one only with `replace`, which drops the state.

The guard can't tell whose memory it is. A kept module takes the memory of any kept module that has no kept static that it lacks, another canister's too, and each static that the memory has not starts with its first value. A canister that can't go on without its state says so in its own `canister_post_upgrade`: a trap there makes the system refuse the upgrade, and the canister before stays as it was. [`till`](../canisters/till/one/till.rt) has such a hook, which also refuses every upgrade of a till whose module was built without the word for its state.

A static's name is what the record goes by: `CRATE::NAME`, with the modules between them, as `dump-canister --kept` prints it. The versions of a canister have to be one crate, and a static that gets another name is another static. A static of the library can't be dropped, and can't be named after `--keep`. The tool refuses a kept static whose first value holds the address of another static, and a static that isn't kept whose first value holds the address of a kept one.

What a kept module does not check, and its author has to: an address that a kept value holds as a number, or a `Box` or a `Vec` that unsafe code made of something that is not on the heap, points to what the old module had there; a kept `BTreeMap` is read in the order of its keys that the new module's `Ord` gives, and the fingerprint has the key's type and not its order; two fields of one type that changed places, and a value whose meaning changed, are read as the new module reads them; a library whose allocator lays out the heap in another way with statics of the same types takes a new number of the format, which is the tool's to give; and a dropped static that owned memory of the heap leaves that memory allocated, as does a static that isn't kept, unless the old module's `canister_pre_upgrade` frees it. The kept area has 2,097,120 bytes after the head for the kept statics, their entries and their names. The module area has 983,040 bytes for the statics and the thread locals that aren't kept and the tool's own data, which is 192 bytes, 64 more and its name for each kept static, and 16 more and its name for each name to drop. A static that ends beyond its room is an error, and so are names that make the tool's own data longer than the module area.

A kept module is larger and can be slower than the same canister without `--kept`. After `wasm-opt`, `hello` is 1,619 bytes larger and `journal_heap`, which keeps the heap's fifteen statics and thread locals and none of its own, 4,977. The code loads a kept static's address from its slot where another module has a constant, so `wasm-opt` can't make the address of a static's field a constant: with the mark on its log, `journal_heap`'s `fill` of 100,000 bytes takes 14 percent more instructions on the release build, and 138 instructions more in all without `wasm-opt`. Without the mark the log's address is a constant, and `fill` takes what it takes in the module without `--kept`, but for 336 instructions in the first call on the release build. The counts are of PocketIC 15.0.0.

`wasm-opt` changes neither what a kept module leaves in the memory nor what it expects there: the places of the areas are numbers in the code, a kept static is found by its name, and the data segments stay passive. So a module after `wasm-opt` takes the memory of a module without it, of the same version or of another, and the other way round. [`canisters/check.sh`](../canisters/check.sh) plays the cases that way on both paths. That is with the flags of the release build and version 133 of Binaryen; other flags, another version and another tool that rewrites a module are not checked. A module of one path takes the memory of a module of the other in the same way, since both paths give a kept static its name and describe its type alike; the script plays the cases across the paths too, without `wasm-opt` and after it.

## Stable memory

Stable memory is a canister's second memory. The system hands it to the next module at every upgrade, whatever the two modules are. So it is the way of a state to a module that can't take the memory: a module without `--kept`, whose memory is new after every upgrade, and a kept module that lays the state out in another way than the memory has it. [`NOTES-upgrades-step-7.md`](../NOTES-upgrades-step-7.md) has the design and its limits.

The last four rows of the table of the system API are its calls, and [`canisters/ic0.rt`](../canisters/ic0.rt) has a helper on each:

| Helper | What it does |
|---|---|
| `stable_size()` | The size of the stable memory, in pages of 65,536 bytes. A canister starts with none |
| `stable_grow(pages)` | Asks for that many more pages, which are zeros. `false` if the system gives no more, and the stable memory is then as it was. It never gets smaller |
| `stable_write(offset, bytes)` | Writes the bytes from that offset on. The system traps if they would end after the stable memory's end |
| `stable_read(offset, buffer)` | Fills the buffer with the bytes from that offset on. The system traps if the stable memory has fewer |

**A save.** The module that goes writes the state in its `canister_pre_upgrade`, and the module that comes reads it in its `canister_post_upgrade`. A trap in either makes the system refuse the upgrade, and the canister stays as it was. The crate [`canisters/stable.rt`](../canisters/stable.rt) has a `Writer` and a `Reader` for it. Each has a buffer of 4,096 bytes in its own bytes, calls the system once for that many, and needs no allocator.

```rust
#[unsafe(export_name = "canister_pre_upgrade")]
pub extern "C" fn pre_upgrade() {
    STATE.with(|state| {
        let mut writer = stable::Writer::new(1); // the canister's own number for this format
        writer.number(state.amounts.len() as u64);
        for (key, amount) in state.amounts.iter() {
            writer.number(*key);
            writer.number(*amount);
        }
        let _ = writer.finish();
    });
}

#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    let mut reader = match stable::Reader::open() {
        Some(reader) => reader,
        None => ic0::trap(b"stable memory has no save"),
    };
    if reader.format() != 1 {
        ic0::trap(b"the save has a format that this module does not read");
    }
    let keys = reader.number();
    if keys > reader.left() / 16 {
        ic0::trap(b"the save has fewer amounts than it says");
    }
    let mut amounts = BTreeMap::new();
    let mut i = 0;
    while i < keys {
        let key = reader.number();
        let _ = amounts.insert(key, reader.number());
        i += 1;
    }
    reader.finish();
    STATE.with(|state| state.amounts = amounts);
}
```

A save is a head of 24 bytes at the start of stable memory and the canister's bytes after it. A number is 8 bytes, low byte first.

| At | What |
|---|---|
| 0 | The eight bytes `ratlsave` |
| 8 | The canister's own number for the format of its bytes |
| 16 | The count of the bytes |
| 24 | The bytes |

What the bytes are is the canister's. Neither the tool nor the crate knows the canister's types: the canister writes each field and reads it back in the same order. A version that writes other bytes gives them another number, and reads the numbers before it for as long as a canister may come from a module that wrote them. The tool checks none of this.

| Call | What it does |
|---|---|
| `Writer::new(format)` | Starts a save. A save that stable memory has is none from here on |
| `writer.bytes(..)`, `writer.number(..)` | Adds bytes, or a number. Stable memory grows as it is needed, and the writer traps if the system gives no more |
| `writer.finish()` | Writes what is buffered and then the head, and gives the count of the bytes. Without it there is no save |
| `Reader::open()` | The save, or `None` if stable memory does not start with one. Traps if the head's count is more than the stable memory has |
| `reader.format()`, `reader.left()` | The format's number, and how many bytes were not read yet |
| `reader.bytes(..)`, `reader.number()` | The next bytes, or the next number. Traps if the save has fewer |
| `reader.finish()` | Traps if bytes are left. Then writes zeros over the save's first eight bytes: a save is read once |
| `stable::saved()`, `stable::discard()` | Whether stable memory starts with a save that was not read, and making such a save none |

**From a kept module, and to one.** A kept module needs no save, and an upgrade of it costs the same for a large state as for a small one. But nothing converts a kept memory. A kept module refuses a memory whose record has another format number than its own, which the tool gives when the areas, the record or the heap's layout change. And it refuses a memory with a kept static of another type: a canister gets around that for a type of its own with the two versions that move a value from an old static to a new one, and can't for a type of the library that the state's type names. The state then goes through stable memory, in two upgrades:

1. With `keep`, to a module that fits the memory as it is and has a `canister_pre_upgrade` that saves.
2. With `replace`, to the module with the new layout. The system runs the first module's `canister_pre_upgrade`, gives the second module a new memory, and that module's `canister_post_upgrade` loads the save.

The second module can be a kept module only if its command has `--restores`. A kept module's guard refuses a new memory, since an upgrade that did not keep the memory would lose the state without a word. With `--restores` it calls the canister's `canister_post_upgrade` there too, and that function is then the one that refuses: it runs after every upgrade to the module, in a memory that was kept and in a new one, and tells them apart by the state.

```rust
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    if STATE.with(|state| state.is_none()) {
        load(); // traps if stable memory has no save
    } else {
        stable::discard();
    }
}
```

The same word lets a module without `--kept` be followed by a kept one, by an upgrade without a word or with `replace`. A kept module that has its state makes a save that it finds none, as above, whether the save is its own or another version's: the save that a `canister_pre_upgrade` wrote before an upgrade that kept the memory is an old state from the next message on, and a later upgrade to a new memory would load it, if it skips `canister_pre_upgrade` or the module that goes has none.

[`vault`](../canisters/vault/one/vault.rt) has a state of a map of amounts, in six versions, one crate in a folder each:

| Version | Its module | Before an upgrade | After one |
|---|---|---|---|
| one | Without `--kept` | Saves, format 1 | Loads format 1 |
| two | Without `--kept`, with a stamp beside each amount | Saves, format 2 | Loads format 1 or 2 |
| three | Kept | Nothing | Asks for the state, and makes a save none |
| four | Kept | Saves, format 1 | Asks for the state, and makes the save none |
| five | Kept, with `--restores`, the state as in two | Nothing | Loads format 1 or 2 if the memory has no state |
| six | Kept | Traps | Asks for the state, and makes a save none |

Three to four with `keep` and four to five with `replace` are the two upgrades. Five is refused in the memory of three or four, whose state has another type, and in a new memory after three, which wrote no save. No way leads back from five to four.

What the author has to see to, and nothing checks:

- **`canister_pre_upgrade` runs in the module that goes.** A fault in it can't be mended by the module that comes. If it traps, the system refuses every upgrade that runs it. An upgrade can skip it (`skip_pre_upgrade` among the flags of `install_code`): a kept module loses nothing by that, as version six shows, and a module without `--kept` is then left with no save to load.
- **A save is the state when it was written.** Only `canister_pre_upgrade` writes it at the right time. `Reader::finish` and `discard` are there so that an old one is not taken for the state.
- **One writer or one reader at a time.** The crate has one save, at the start of stable memory, and a `Writer` or a `Reader` knows of no other one: two that are open at once write over each other's bytes, or make each other's save none.
- **An upgrade has the system's limit of instructions,** and a save and a load take some for each entry of the state. For `vault` with amounts of 16 bytes each, as whole messages that save or load and do nothing else of size:

  | Amounts | Save, release build | Load, release build | Save, no `wasm-opt` | Load, no `wasm-opt` |
  |---|---|---|---|---|
  | 0 | 37,000 | 41,555 | 39,559 | 45,614 |
  | 1,000 | 654,381 | 1,523,228 | 1,143,051 | 3,003,023 |
  | 10,000 | 6,254,516 | 15,606,361 | 11,142,673 | 30,467,148 |
  | 100,000 | 62,215,440 | 158,518,703 | 111,076,856 | 308,353,272 |
  | 1,000,000 | 624,809,214 | 1,689,731,865 | 1,115,536,471 | 3,245,489,052 |

  That is 625 instructions for an amount to save and about 1,600 to load, on the release build and PocketIC 15.0.0. The first row is the least that a save and a load cost in version one of `vault`. After the upgrade with a million amounts PocketIC refused the next upgrade of that canister at once, as rate limited for the instructions of the one before, and took it a few messages later.
- **The pages of a save stay the canister's** after the save was read: stable memory does not get smaller.
