# The ICRC-1 ledger's core

`ledger_core` is the part of the ICRC-1 ledger (`../icrc1_ledger.rt`) that keeps the balances and decides
requests. It is proved to keep the ledger's rules: the supply is the sum of the balances, a request moves exactly
the amount and the fee, every other balance stays as it was, and a refused request changes nothing. The canister
around it reads Candid, keeps the state in a static, looks for duplicates and answers, and isn't proved.

The crate is proved (the default), `#![total]`, with `//library/std` as its only dep. It has no `unsafe`, no axiom
and no unproved module. It keeps the balances in `std::collections::BTreeMap<[u8; 62], u64>`, as the probe of
`../NOTES-maps.md` chose.

## What it offers

| Item | What |
|---|---|
| `Book` | The balances and the supply, under the invariant `specs.total balances ≡ supply`. `Book::empty()` is `const`, for the shell's static. |
| `Rules` | The fee and the minting account's key. |
| `classify(rules, from, to, amount, fee)` | What a request is (`Kind`: `Mint`, `Burn`, `Transfer(fee)`), or why it is refused (`Refused`). It reads no balance. |
| `carry_out(book, kind, from, to, amount)` | The only function that changes balances. |
| `balance(book, key)`, `supply(book)` | A key's balance, 0 if it has none; the supply. |

## The contracts

A contract speaks of the supply and of the balance of each key, never of the entries that the map holds:

```antt
-- The balance of a key, 0 if it has none.
abbrev pub balance_of : List ℕ → List (List ℕ × ℕ) → ℕ
balance_of key balances = or_zero (lookup (key_cmp key) balances)

-- Whether two keys are the same, as `==` on `[u8; N]` says.
abbrev pub same : List ℕ → List ℕ → Bool
same a b = list_eq (λ x y. is_eq (nat_cmp x y)) a b
```

`balance(book, key)` ensures `result ≡ balance_of key book.balances`, `supply(book)` ensures `result ≡
book.supply`, and `Book::empty()` ensures a supply of 0 and a balance of 0 for every key. `same` is `==` on `[u8;
N]`, which is `list_eq` of `u8`'s `==`.

Every key other than the ones that a request names keeps its balance:

```antt
-- Every key other than `a` and `b` has the balance that it had.
abbrev pub Others : Book → Book → List ℕ → List ℕ → Type 0
Others old new a b =
    (key : List ℕ) → key ≢ a → key ≢ b → balance_of key new.balances ≡ balance_of key old.balances
```

`classify` ensures `result ≡ specs.classify rules from to amount fee`, and `carry_out` ensures `specs.Carried
book.old book.new kind from to amount result`:

```antt
-- ---- Classifying a request

-- A fee that the request names, if any, is the one expected.
abbrev pub fee_fits : Option ℕ → ℕ → Bool
fee_fits None _ = true
fee_fits (Some fee) expected = eqb fee expected

-- From the minter and to it: refused. A fee named that isn't the expected one: BadFee, with the expected one,
-- which is 0 for a mint or a burn. A burn below the rules' fee: BadBurn. Then from the minter, a mint; to it, a
-- burn; otherwise a transfer with the rules' fee.
abbrev pub classify : Rules → List ℕ → List ℕ → ℕ → Option ℕ → Result Kind Refused
classify rules from to amount fee =
    let minting = same from rules.minter in
    let burning = same to rules.minter in
    let expected = cond (minting || burning) 0 rules.fee in
    cond (minting && burning) (Err MinterToItself)
      (cond (not (fee_fits fee expected)) (Err (BadFee expected))
        (cond (burning && ltb amount rules.fee) (Err (BadBurn rules.fee))
          (cond minting (Ok Mint) (cond burning (Ok Burn) (Ok (Transfer rules.fee))))))

-- ---- Carrying a request out

-- A mint: if the supply can take the amount, it and the balance of `to` grow by it.
abbrev pub Minted : Book → Book → List ℕ → ℕ → Result ⊤ Refused → Type 0
Minted old new to amount result =
    cond (ltb (old.supply + amount) (2 ^ 64))
      ((result ≡ Ok tt) × (new.supply ≡ old.supply + amount)
        × (balance_of to new.balances ≡ balance_of to old.balances + amount) × Others old new to to)
      ((result ≡ Err SupplyOverflow) × (new ≡ old))

-- A burn: if `from` has the amount, it and the supply shrink by it.
abbrev pub Burned : Book → Book → List ℕ → ℕ → Result ⊤ Refused → Type 0
Burned old new from amount result =
    cond (leb amount (balance_of from old.balances))
      ((result ≡ Ok tt) × (new.supply ≡ old.supply - amount)
        × (balance_of from new.balances ≡ balance_of from old.balances - amount) × Others old new from from)
      ((result ≡ Err (InsufficientFunds (balance_of from old.balances))) × (new ≡ old))

-- A transfer with fee `fee`: if the amount and the fee fit in 64 bits and `from` has both, the supply shrinks by
-- the fee; `from` loses both and `to` gains the amount, or a transfer to oneself loses the fee.
abbrev pub Moved : Book → Book → List ℕ → List ℕ → ℕ → ℕ → Result ⊤ Refused → Type 0
Moved old new from to amount fee result =
    cond (ltb (amount + fee) (2 ^ 64) && leb (amount + fee) (balance_of from old.balances))
      ((result ≡ Ok tt) × (new.supply ≡ old.supply - fee)
        × (from ≢ to
           → (balance_of from new.balances ≡ balance_of from old.balances - (amount + fee))
             × (balance_of to new.balances ≡ balance_of to old.balances + amount))
        × (from ≡ to → balance_of from new.balances ≡ balance_of from old.balances - fee)
        × Others old new from to)
      ((result ≡ Err (InsufficientFunds (balance_of from old.balances))) × (new ≡ old))

abbrev pub Carried : Book → Book → Kind → List ℕ → List ℕ → ℕ → Result ⊤ Refused → Type 0
Carried old new Mint _ to amount result = Minted old new to amount result
Carried old new Burn from _ amount result = Burned old new from amount result
Carried old new (Transfer fee) from to amount result = Moved old new from to amount fee result
```

Two points on how the clauses are written:
- A refused request is `new ≡ old`, the whole `Book`, which says more than "every balance stays as it was".
- In `Moved`, the case of a transfer to oneself is the clause `from ≡ to → …`, and the case of two keys is
  `from ≢ to → …`. `Others` covers the rest. So the contract says what every key's balance becomes.

## How it is proved

With the default tactic alone, `classify`, `balance`, `supply`, `same` and `empty` prove outright, and so does
every refused branch of `carry_out`. On `carry_out` it leaves five safety goals and the contract's success
branch:
- `funds + amount < 2 ^ 64` for a mint;
- `amount ≤ supply` for a burn;
- `received + amount < 2 ^ 64` and `fee ≤ supply` for a transfer;
- the invariant at the end.

A sixth goal, in a first draft, showed a real problem. The transfer read the receiver's balance through
`balance(&Book, …)` between its two `insert`s, which needs the invariant where it doesn't hold, because the supply
has yet to follow. The body now reads the map through `held(&BTreeMap, …)`.

The lemmas by hand, in `proofs/`. A length is in lines, with the helper that a lemma goes by.

| Lemma | Says | Lines |
|---|---|---|
| `Sums.lookup-le-total` | What a look-up finds, with any query, is at most the total. | 16 |
| `Sums.total-altered` | After `altered` puts a value, the total plus the old value (0 if none) is the old total plus the new value. This is the step from `specs.btree.Alters` to "the sum changed by the amount". | 18 |
| `Sums.lookup-altered` | After `altered`, a key that compares `Equal` to itself finds the value put. It needs no order. | 20 |
| `Balances.key-itself`, `key-same` | A key compares `Equal` to itself; two keys that compare `Equal` are the same list. From the library's `list_cmp_itself` and `same_if_list_cmp`, with two lines of `grind` on `nat_cmp`. | 14 |
| `Balances.balance-le-total` | No balance is more than the total. | 7 |
| `Balances.total-put`, `balance-put-same` | `total-altered` and `lookup-altered` for the key order and `balance_of`. | 10 |
| `Balances.balance-put-other` | After a put at one key, every other key has the balance that it had. It goes by the library's `std.specs.Lemmas.Ordered.lookup-inserted` and the total order `text_total`, and needs the entries to ascend, which `insert`'s `IsValid` gives. | 13 |
| `Balances.put-total`, `put-same`, `put-other` | The three above from what `insert` ensures (`Alters`). | 8 |
| `Carry.minted`, `burned`, `moved` | `Minted`, `Burned` and `Moved` from plain facts: the invariant, the numbers that the body checked, and the `Alters` of each `insert`. `moved` has the case of a transfer to oneself. | 13, 15, 30 |
| `CarryOut.carry_out-returns` | The one goal answered by hand: splits on the kind, rewrites the old and the new `Book` with the generated equations, and applies `minted`, `burned` or `moved`. | 25 |

`balance-le-total`, `balance-put-same` and `total-put` are in `default_tactic`, which then closes all five safety
goals. In all, `proofs/` is 272 lines; `src/lib.rt` is 174 and `specs/Lib.antt` 107.

### The proofs bite

Each of these wrong bodies is refused by the build:

| Kind | Wrong body | Refused at |
|---|---|---|
| Mint | Credits `from` instead of `to` | `returns`: the answer no longer checks (`to` expected, `from` found). The invariant still holds, so only the pointwise contract catches it. |
| Burn | Doesn't take the amount from the supply | `invariant_of-book`, and `returns` |
| Transfer | Doesn't take the fee from the supply | `invariant_of-book`, and `returns` |
| Transfer | Credits the receiver with `amount + fee` | `invariant_of-book`, and `returns` |
| Transfer | Reads the receiver before the payer's put, so a transfer to oneself credits the old balance | `overflow_add-received`, `invariant_of-book`, and `returns` |

## The shell

`../icrc1_ledger.rt` holds a `Book` and the `Rules` in place of its accounts table, supply, fee and minting account.
A transfer keeps its order of refusals:
1. the memo, `TooOld` and `CreatedInFuture`;
2. `classify`;
3. pruning and the duplicate check;
4. `carry_out`;
5. the index and `recent.add`.

So a duplicate that is also short of funds is still a `Duplicate`. `init` mints each initial balance through
`carry_out`, with today's text if the supply overflows. One function turns a `Refused` into the interface's
`TransferError`: `MinterToItself` and `SupplyOverflow` are the `GenericError`s 2 and 3 as before.

All 109 ledger lines of `../cases.txt` pass unchanged in all four builds on PocketIC 15.0.0. A second ledger, `L2`,
adds 33 cases and its install for the paths that had none:
- a transfer to oneself, and one that is short;
- a transfer and a burn of exactly the balance;
- amounts of 0 for a transfer, a mint and a burn;
- an amount that fits but not with the fee, and a burn past the balance;
- a mint past the largest supply and one up to it, then a transfer of a balance that large;
- a duplicate that is also short of funds.

They give the same replies on the ledger before the change (271e0ff8a, release).

## Same bytes

`../BUILD.bazel` has `icrc1_ledger.unproved_core`, the same ledger over `ledger_core.unproved`, the crate built
without proofs. Its modules are the same bytes as the ledger's: 366,264 on the default path and 356,392 on the
plain path, before `wasm-opt`.

## Numbers

Release build, PocketIC 15.0.0. A transfer's instructions are `ic0.performance_counter(0)` at the end of
`icrc1_transfer`, printed to the canister's log by a scratch copy of each ledger. The ledger is set up with alice
and either 4 or 9,999 other accounts, as in `../NOTES-maps.md` (Q3). Repeated runs give the same counts.

| Transfer | Table, 5 | Map, 5 | Core, 5 | Table, 10,000 | Map, 10,000 | Core, 10,000 |
|---|---|---|---|---|---|---|
| alice to bob, new account | 264,899 | 253,240 | 254,292 | 265,637 | 256,890 | 257,942 |
| alice to bob | 271,093 | 254,799 | 255,862 | 271,768 | 259,518 | 260,581 |
| alice to the middle | 274,222 | 257,760 | 258,823 | 275,189 | 263,457 | 264,520 |
| alice to the middle again | 274,222 | 257,760 | 258,823 | 275,189 | 263,457 | 264,520 |
| bob to alice | 271,093 | 254,799 | 255,862 | 271,768 | 259,518 | 260,581 |

"Table" is the ledger at 271e0ff8a with its own hash table, "Map" the scratch copy of Q3 with the table swapped
for a `BTreeMap`, and "Core" this ledger. The core costs 1,052 to 1,063 instructions more than the scratch map: the
calls to `classify` and `carry_out`, and `same` and `held`. It stays 9,000 to 15,000 below the table.

| Release module | Bytes |
|---|---|
| Table (271e0ff8a) | 128,967 |
| Map (scratch, Q3) | 135,109 |
| Core | 135,912 |

On the tip of this task: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh`
1547 ok (1411 before, plus the 34 lines of `L2` in four builds).

## A thread local, tried and dropped

The ledger keeps its state in `ic0::State`. Keeping it in an `access::thread_local!` instead was tried, as the
proved-canister probe's q3a did. The cell held `Option<Ledger>`, and each entry point took the ledger out with
`replace(None)`, ran on `&mut Ledger` and put it back. An empty cell trapped with a text.
- All 1,547 lines of `../check.sh` passed with it.
- On PocketIC 15.0.0 it cost 13,906 to 13,913 more instructions per transfer, the same at 5 and 10,000 accounts.
- It made the release module 4,343 bytes larger (140,255 against 135,912).

It was dropped because the shell is unproved, so the thread local buys nothing there, and `State` is cheaper. It
becomes relevant again when the shell is to be proved: `State` holds a `RefCell` in an `unsafe impl Sync`, which a
proved crate can't use.
