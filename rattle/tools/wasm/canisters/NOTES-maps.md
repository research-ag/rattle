# Can a canister use the library's proved maps?

A probe, the first step to an ICRC-1 ledger whose core is proved to keep the ledger's rules: the supply is the sum
of the balances, a transfer moves exactly the amount and the fee, a refused transfer changes nothing. It answers
four questions and stops where a wall is. It isn't the core.

The probe's files:

| File | What |
|---|---|
| `maps_btree.rt`, `maps-cases.txt` | Q1: a canister with `std::collections::BTreeMap<[u8; 62], u64>`, and its 17 cases |
| `maps_hash.rt` | Q2: the same with `HashMap`, which the tool refuses; its modules are `manual` targets |
| `maps/book/` | Q4: a proved crate with the balances in a `BTreeMap` and the supply as their sum |

The cases aren't in `check.sh`. To run them, build `maps_btree_wasm` and `maps_btree_plain_wasm`, put the module
as `maps_btree.wasm` in a folder, and run the runner on `maps-cases.txt` and that folder, as `check.sh` does.

Numbers are for PocketIC 15.0.0. A release module is `wasm-opt -O3 --optimize-instructions --enable-memory64
--enable-bulk-memory` of the default path's module.

## Q1. Does a canister that keeps a `BTreeMap<[u8; KEY], u64>` build and run? Yes

`maps_btree` keeps balances by 62-byte keys, the ledger's `KEY`. Its entry points insert, look a key up, add to a
value through `get_mut` with `checked_add`, walk all entries in key order, and fill `n` keys. Its crate depends on
`//library/std` beside `alloc`, `heap` and `ic0`, and has the ledger's `#[global_allocator]` line. Nothing in the
tool or the step line changed.

- Both paths build, with no refusal.
- All 17 cases pass in all four builds: insert, replace, get, add, an add to a missing key, an add that would
  overflow, the walk in key order, 1,000 keys filled and looked up, a key of the wrong size.
- What it reaches outside `std` and `alloc` (plain dump, 597 functions): of `global` only the three allocator
  hooks, `extern-allocate`, `extern-deallocate` and `extern-reallocate`, and of `os` only the heap's own thread
  local (`os::thread_local::register`, `replace`, `content`, `drop_if_any`, `destroy`, all for `heap::Ending`),
  which the ledger reaches too. No system call.
- 237 of the 597 functions are the map's.

| Build | Module bytes |
|---|---|
| Release | 49,928 |
| No wasm-opt | 223,307 |
| Plain | 252,924 |
| Plain, wasm-opt | 58,555 |

## Q2. And a `HashMap` with a hasher that needs no random keys? It needs no other hasher, but the tool refuses it

`HashMap`'s default hasher here is `FoldState`, a fixed fold, not `RandomState`. `HashMap::new()` gives a
`HashMap<K, V, FoldState>`, and `RandomState`, which asks Linux for its keys, is never reached. So no other
`BuildHasher` is needed.

The tool refuses the hash table itself, on both paths, because it probes with SIMD vectors
(`std::collections::hash_table::window`, through `core::simd`). The first error line of each path:

```
default: error: maps_hash::walk: unsupported MIR: Vector
plain:   error: std::collections::hash_table::window::tags: unsupported MIR: a SIMD type (Term(2))
```

On the default path `walk` is listed first because the table's iterator is inlined into it. The first error in the
library is `error: std::collections::hash_map::slots::impl-RawMap-K-V::find#f1d7374b9f78c672: unsupported MIR:
Vector`.

| Path | Errors | Forms |
|---|---|---|
| Default | 7 | `Vector` in `walk`, `find`, `Cursor::new`, `insert`, `grow_by`, `claim`, `vacancy` |
| Plain | 8 | `a SIMD type` (Term 2, 3, 4) in `window::tags`, `Windows::matches`, `window::matching`; `Vector` in `used_of_32`, `having`, `set_lane`; `the intrinsic Select(Usize)` in `Headed::bytes`; `a call to a function that has no signature` in `find_by` |

The Q2 question stops here.

## Q3. Cost: the ledger's accounts in a `BTreeMap` against its own table

A scratch copy of `icrc1_ledger.rt` with `Accounts` over `BTreeMap<[u8; KEY], u64>`, same `balance` and `set`.
It isn't committed: `Accounts` is the only change, 24 lines for 60. All 109 ledger lines of `cases.txt` pass on it
in all four builds, with the same replies.

Instructions are `ic0.performance_counter(0)` at the end of an `icrc1_transfer`, printed to the canister's log by
two scratch copies, one with the ledger's own table and one with the map. Both copies are built from the ledger at
271e0ff8a, release. The ledger is set up with alice and either 4 or 9,999 other accounts in `initial_balances`.
Then come five transfers: alice to bob (a new account), alice to bob again, alice twice to an account in the middle
of the map, and bob back to alice. Repeated runs give the same counts.

| Transfer | Table, 5 | Map, 5 | Table, 10,000 | Map, 10,000 |
|---|---|---|---|---|
| alice to bob, new account | 264,899 | 253,240 | 265,637 | 256,890 |
| alice to bob | 271,093 | 254,799 | 271,768 | 259,518 |
| alice to the middle | 274,222 | 257,760 | 275,189 | 263,457 |
| alice to the middle again | 274,222 | 257,760 | 275,189 | 263,457 |
| bob to alice | 271,093 | 254,799 | 271,768 | 259,518 |

- The map is cheaper than the ledger's table by 8,000 to 16,000 instructions a transfer (3 to 6 percent). Not
  measured, but likely: the table hashes all 62 bytes of a key and compares them byte by byte through `Vec::get`,
  for each look-up and each `set`.
- From 5 to 10,000 accounts, a transfer grows by about 700 to 1,000 instructions with the table, and by 3,600 to
  5,700 with the map.
- Most of a transfer's 255,000 to 275,000 instructions are Candid's decoding and encoding.

| Build | Ledger's table | `BTreeMap` |
|---|---|---|
| Release | 128,967 | 135,109 |

The map adds 6,142 bytes to the release module.

Cycles are no proxy for instructions here. The cycle differences of the same transfers are 1.5 to 2.7 times the
instruction differences, not 0.4 times. So the 0.4 rate that the report on the checked-arithmetic commit used is
wrong. Counted the same way, that commit changes a transfer by −4 to +12 instructions: 23 calls −4, 18 unchanged,
10 +10, 3 +12, +44 over the 54 transfers of `cases.txt` (15,387,648 before).

## Q4. The proof: a `Book` whose supply is the sum of its balances. Proved

`maps/book` is a crate with `proved = True`, the default. It holds:

```rattle
pub struct Book {
    balances: BTreeMap<[u8; KEY], u64>,
    supply: u64,
    ghost sums: { specs.total balances ≡ supply },
}

pub fn credit(book: &mut Book, key: [u8; KEY], amount: u64) -> bool
    ensures { specs.Credited book.old book.new key amount result }
```

`credit` takes the new supply from `checked_add`, reads the balance with `get`, and puts `balance + amount` with
`insert`. `Credited` says: if `old.supply + amount` fits in 64 bits, the result is `true`, the supply grows by the
amount, and `balance_of key new.balances ≡ balance_of key old.balances + amount`; otherwise the result is `false`
and `new ≡ old`.

`bazel build //tools/wasm/canisters/maps/book:book` passes. With `book.balances.insert(key, amount)` in the body
instead, the build is refused on the invariant and on `Credited`.

- **A sum over a map's entries:** the library's specs have none. `specs.btree` sees a map as the list of its
  entries in key order, so `total` is defined in `specs/Lib.antt` in three lines, over any list of `(A × ℕ)`.
  `balance_of` is `or_zero (lookup (list_cmp nat_cmp key) …)`: a `[u8; N]`'s `cmp` is `list_cmp` of `u8`'s, and
  `u8`'s is `nat_cmp`.
- **The goals the build lists:** with the default tactic alone, two: `overflow_add-balance` (`balance + amount <
  2 ^ 64`) and `invariant_of-book` after the `insert`. The tactic closed the rest, including the contract's
  refused branch.
- **What needs a proof by hand:** four lemmas by induction, in `proofs/Sums.antt`, each over any query, plus two
  short ones on comparing a key with itself:
  - `lookup-le-total`: what a look-up finds is at most the total. It gives `balance ≤ supply`, and with
    `checked_add`'s `Some`, the overflow goal.
  - `total-altered`: `total (altered query (Some (key, value)) (Some value) entries) + or_zero (lookup query
    entries) ≡ total entries + value`. This is the step from `specs.btree.Alters` to "the sum changed by the
    amount": `insert`'s result is the look-up, so the new total is the old one, less the old balance, plus the new
    one.
  - `lookup-altered`: after `altered` with a key that compares `Equal` to itself, a look-up finds the value put.
    With `key-itself` (from the library's `list_cmp_itself` and `nat_cmp-itself`), it gives the new balance.

  Each lemma goes by clauses on the list and a helper over the `Ordering` of the first key, 5 to 10 lines; 75 lines
  in all with the imports. With them in `default_tactic`, the tactic answers both goals and the contract, and no
  goal is answered by hand.
- **How far:** all of it, in a few minutes of the time box. `get`'s query (`specs.against Q-Ord.cmp
  K-Borrow.borrowed key`) and `insert`'s (`K-Ord.cmp key`) came out equal to the tactic, so mixing `get` and
  `insert` cost nothing. A simpler proved map isn't needed.

The lemmas don't depend on `credit`. A debit or a transfer puts a smaller value, which `total-altered` covers just
the same, and `lookup-le-total` bounds what can be taken. The duplicate check and the canister around `Book` are
not studied here. Neither is whether the proved crate's module is the same bytes as an unproved one.

## Which map the core should use

`std::collections::BTreeMap`. It builds and runs on both paths and in all four builds, reaches no system call,
and is a little cheaper per transfer than the ledger's own table, for 6 KB of module. Its contracts are enough to
prove the supply invariant and the new balance with four short lemmas. `HashMap` is out until the tool lowers SIMD
or the hash table has a scalar path.
