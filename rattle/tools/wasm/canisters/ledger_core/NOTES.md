# The ICRC-1 ledger's core

`ledger_core` is the part of the ICRC-1 ledger (`../icrc1_ledger.rt`) that keeps the balances and decides
transfers. It is proved to keep the ledger's rules: the supply is the sum of the balances, a transfer moves exactly
the amount and the fee, every other balance stays as it was, and a refused transfer changes nothing. Since S1 (see
"A whole transfer") one function, `transfer`, decides a transfer whole, in the order of the shell before it: the
memo, the time, the rules, a duplicate, then the balances; and it gives the index and records the transfer. The
canister around it reads Candid, keeps the state in a static, gives the core the caller and the time, and answers,
and isn't proved.

The crate is proved (the default), `#![total]`, with `//library/std` as its only dep. It has no `unsafe`, no axiom
and no unproved module. It keeps the balances in `std::collections::BTreeMap<[u8; 62], u64>`, as the probe of
`../NOTES-maps.md` chose, and the recent transfers in a `BTreeMap<BoxSlice<u8>, (u64, u64)>`.

## What it offers

Since S1 the public surface is this; the rest of the table below is private, and `Order`, `Kind`, `classify` and
`carry_out` are what `transfer` is built of.

| Public item | What |
|---|---|
| `Ledger` | The book, the number of transactions so far, and the recorded transfers. `Ledger::empty()` is `const`, for the shell's static; `Ledger::open(rules)` has no balances and no transactions. |
| `Request` | A transfer as it was asked for: the caller, `from_subaccount`, `to`'s owner and subaccount, the amount, the fee, the memo and `created_at_time` as they came, and the keys of the two accounts (`from`, `to`). Its fields are private (S2): only `Request::new` makes one, and it makes the two keys from the fields with `key_of`. |
| `Request::new(caller, from_subaccount, to_owner, to_subaccount, amount, fee, memo, created_at_time)` | The request, or `None` if an account has no key (`specs.request_of`). |
| `key_of(owner, subaccount)`, `account_of(key)` | An account's key, or `None`; and the owner and subaccount (32 zeros if there was none) that a key holds (S2). |
| `transfer(ledger, request, now)` | The index of the transfer, or why it is refused (`Refused`). The only function that changes a `Ledger`. |
| `balance_in`, `supply_in`, `fee_in`, `minter_in` | A key's balance, the supply, the fee and the minting account's key. |
| `Rules`, `Refused`, `KEY`, `MAX_OWNER`, `SUBACCOUNT`, `WINDOW`, `DRIFT`, `MAX_MEMO` | The argument of `open`; the refusals; the size of a key, of an owner at most and of a subaccount; the window and the drift in nanoseconds; the longest memo. |

| Item (private since S1) | What |
|---|---|
| `Book` | The balances, the supply and the rules, under the invariant `specs.total balances ≡ supply`. `Book::open(rules)` gives an empty book under these rules; `Book::empty()` is `const`, for the shell's static, with a fee of 0 and an all-zero minting account. No function changes a book's rules. |
| `Rules` | The fee and the minting account's key, the argument of `Book::open`. |
| `Order` | A request that `classify` accepted: its kind (`Kind`: `Mint`, `Burn`, `Transfer(fee)`), its two keys and its amount. Its fields are private and only `classify` makes one. |
| `classify(book, from, to, amount, fee)` | The order of a request, under the book's rules, or why it is refused (`Refused`). It reads no balance. |
| `carry_out(book, order)` | The only function that changes balances. |
| `balance(book, key)`, `supply(book)`, `fee(book)`, `minter(book)` | A key's balance, 0 if it has none; the supply; the rules' fee and minting account. |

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
book.supply`, and `fee` and `minter` ensure `result ≡ book.rules.fee` and `result ≡ book.rules.minter`.
`Book::open(rules)` ensures `result.rules ≡ rules`, a supply of 0 and a balance of 0 for every key; `Book::empty()`
ensures a supply of 0, a balance of 0 for every key and a fee of 0. (Its minter, 62 zeros, isn't stated: the
ledger replaces the empty book with an opened one before it judges any request.) `same` is `==` on `[u8;
N]`, which is `list_eq` of `u8`'s `==`.

Every key other than the ones that a request names keeps its balance:

```antt
-- Every key other than `a` and `b` has the balance that it had.
abbrev pub Others : Book → Book → List ℕ → List ℕ → Type 0
Others old new a b =
    (key : List ℕ) → key ≢ a → key ≢ b → balance_of key new.balances ≡ balance_of key old.balances
```

`classify` ensures `result ≡ specs.ordered (specs.classify book.rules from to amount fee) from to amount`: the
order of the kind that `specs.classify` gives, with these keys and this amount, or its refusal. `carry_out` ensures
`specs.Carried book.old book.new order.kind order.from order.to order.amount result × (book.new.rules ≡
book.old.rules)`:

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

-- An order: what `classify` accepted, with the keys and the amount it was given.
pub record Order : Type 0 where
  pub kind : Kind
  pub from : List ℕ
  pub to : List ℕ
  pub amount : ℕ

-- What `classify` returns: the order of the kind that `specs.classify` gives, with these keys and this amount, or
-- the refusal.
abbrev pub ordered : Result Kind Refused → List ℕ → List ℕ → ℕ → Result Order Refused
ordered (Ok kind) from to amount = Ok (record { kind = kind; from = from; to = to; amount = amount })
ordered (Err why) _ _ _ = Err why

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
- `carry_out` takes nothing but the book and an order, and only `classify` makes an order, under the book's
  rules. So whatever the unproved shell does, a balance changes only as `Carried` says for a kind that
  `specs.classify` gave for these keys, this amount and these rules.
- In `Moved`, the case of a transfer to oneself is the clause `from ≡ to → …`, and the case of two keys is
  `from ≢ to → …`. `Others` covers the rest. So the contract says what every key's balance becomes.

## How it is proved

With the default tactic alone, `classify`, `balance`, `supply`, `fee`, `minter`, `same`, `empty` and `open` prove
outright, and so does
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
| `CarryOut.carry_out-returns` | The one goal answered by hand: splits on the kind, rewrites the order, the old and the new `Book` with the generated equations, and applies `minted`, `burned` or `moved`, paired with `refl` for the rules. | 25 |

`balance-le-total`, `balance-put-same` and `total-put` are in `default_tactic`, which then closes all five safety
goals. In all, `proofs/` is 272 lines; `src/lib.rt` is 224 and `specs/Lib.antt` 121.

The order (G1) and the rules in the book (G2) changed 24 lines of proofs and added none. `Carry.antt` changed 10:
each lemma takes the rules, which its two `Book`s carry unchanged. `CarryOut.antt` changed 14: the facts of the
order's fields replace those of the arguments, `fields_of-order.is` joins each rewrite, and each case is paired
with `refl` for the rules. The default tactic proves `classify`'s new contract, `open`, `fee` and `minter` alone.

### The proofs bite

Each of these wrong bodies is refused by the build:

| Kind | Wrong body | Refused at |
|---|---|---|
| Mint | Credits `from` instead of `to` | `returns`: the answer no longer checks (`to` expected, `from` found). The invariant still holds, so only the pointwise contract catches it. |
| Burn | Doesn't take the amount from the supply | `invariant_of-book`, and `returns` |
| Transfer | Doesn't take the fee from the supply | `invariant_of-book`, and `returns` |
| Transfer | Credits the receiver with `amount + fee` | `invariant_of-book`, and `returns` |
| Order | `classify` builds the order with `from` and `to` swapped | `classify`'s `returns`: the order isn't `specs.ordered` of what `specs.classify` gives |
| Order | The ledger builds `ledger_core::Order { kind: Kind::Mint, … }` itself | The compiler: "`Order` has no visible field `kind`" |
| Transfer | Reads the receiver before the payer's put, so a transfer to oneself credits the old balance | `overflow_add-received`, `invariant_of-book`, and `returns` |

## The shell

This section is the shell as it was before S1. Since S1 it calls only `Ledger::empty`, `Ledger::open`, `transfer`
and the four reads, and `init` mints through `transfer`.

`../icrc1_ledger.rt` holds a `Book` in place of its accounts table, supply, fee and minting account. `init` opens
it with the install argument's rules, `Book::open(Rules { fee, minter })`, then mints each initial balance as a
request from the minting account: `classify(book, minter, key, amount, None)`, then `carry_out`. A transfer keeps its
order of refusals, and passes the order from `classify` to `carry_out`:
1. the memo, `TooOld` and `CreatedInFuture`;
2. `classify`;
3. pruning and the duplicate check;
4. `carry_out`;
5. the index and `recent.add`.

So a duplicate that is also short of funds is still a `Duplicate`. The queries read the fee and the minting account
through `fee` and `minter`. The ledger names no `Kind` and builds no `Order`. One function turns a `Refused` into
the interface's `TransferError`: `MinterToItself` and `SupplyOverflow` are the `GenericError`s 2 and 3 as before.

Since `init` goes through `classify`, an initial balance for the minting account is refused as `MinterToItself`:
the install traps with `init: the minting account can't have an initial balance`. An overflow of the supply keeps
its text, `init: the supply doesn't fit in 64 bits`. No case had an initial balance for the minting account. The
runner has no form for an install that is meant to fail, so this one was run by hand, on the release build: an
install of `L3` with initial balances for alice (1,000) and the minting account (5) is refused with "Canister called
`ic0.trap` with message: 'init: the minting account can't have an initial balance'", and the canister isn't
installed.

All 109 ledger lines of `../cases.txt` pass unchanged in all four builds on PocketIC 15.0.0. A second ledger, `L2`,
adds 33 cases and its install for the paths that had none:
- a transfer to oneself, and one that is short;
- a transfer and a burn of exactly the balance;
- amounts of 0 for a transfer, a mint and a burn;
- an amount that fits but not with the fee, and a burn past the balance;
- a mint past the largest supply and one up to it, then a transfer of a balance that large;
- a duplicate that is also short of funds.

They give the same replies on the ledger before the change (271e0ff8a, release), and all 143 lines still pass
unchanged in all four builds after the order and the rules in the book.

What this leaves open: an order isn't tied to the book it was made from, and the ledger owns its book and could
replace it. The ledger has one book, opened once in `init`.

## Same bytes

`../BUILD.bazel` has `icrc1_ledger.unproved_core`, the same ledger over `ledger_core.unproved`, the crate built
without proofs. Its modules are the same bytes as the ledger's: 367,540 on the default path and 361,529 on the
plain path, before `wasm-opt` (366,264 and 356,392 before the order and the rules in the book).

## Numbers

Release build, PocketIC 15.0.0. A transfer's instructions are `ic0.performance_counter(0)` at the end of
`icrc1_transfer`, printed to the canister's log by a scratch copy of each ledger. The ledger is set up with alice
and either 4 or 9,999 other accounts, as in `../NOTES-maps.md` (Q3). Repeated runs give the same counts.

| Transfer | Table, 5 | Map, 5 | Core, 5 | Order, 5 | Table, 10,000 | Map, 10,000 | Core, 10,000 | Order, 10,000 |
|---|---|---|---|---|---|---|---|---|
| alice to bob, new account | 264,899 | 253,240 | 254,292 | 256,944 | 265,637 | 256,890 | 257,942 | 260,594 |
| alice to bob | 271,093 | 254,799 | 255,862 | 258,514 | 271,768 | 259,518 | 260,581 | 263,233 |
| alice to the middle | 274,222 | 257,760 | 258,823 | 261,475 | 275,189 | 263,457 | 264,520 | 267,172 |
| alice to the middle again | 274,222 | 257,760 | 258,823 | 261,475 | 275,189 | 263,457 | 264,520 | 267,172 |
| bob to alice | 271,093 | 254,799 | 255,862 | 258,514 | 271,768 | 259,518 | 260,581 | 263,233 |

"Table" is the ledger at 271e0ff8a with its own hash table, "Map" the scratch copy of Q3 with the table swapped
for a `BTreeMap`, "Core" this ledger at 9902c1494, and "Order" this ledger with the order and the rules in the
book. The core cost 1,052 to 1,063 instructions more than the scratch map: the calls to `classify` and `carry_out`,
and `same` and `held`. The order adds 2,652 per transfer at both sizes, likely in copying the two 62-byte keys into
it and moving it to `carry_out` (not measured). Measured apart, it is all the order's: the rules in the book add no
instruction. It stays 5,000 to 13,000 below the table.

| Release module | Bytes |
|---|---|
| Table (271e0ff8a) | 128,967 |
| Map (scratch, Q3) | 135,109 |
| Core (9902c1494) | 135,912 |
| With the order | 136,072 |
| With the order and the rules in the book | 137,084 |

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

S3 brings it back, in a box, for about 3,000 instructions instead of 14,000 (below).

## A whole transfer (S1)

`transfer(ledger: &mut Ledger, request: &Request, now: u64) -> Result<u64, Refused>` decides a transfer and carries
it out. Its contract is `specs.Transferred ledger.old ledger.new request now result`, which says, in this order:

1. `screen`: a memo longer than 32 bytes is `MemoTooLong`; then, with a `created_at_time`, `TooOld` if it is
   before `now` by more than `WINDOW + DRIFT`, `CreatedInFuture(now)` if it is after `now` by more than `DRIFT`;
   then the refusals of `classify`, under the book's rules. Any of these leaves the ledger as it was (`new ≡ old`).
2. With a `created_at_time`, a transfer whose identity (below) is recorded with a time still in the window is
   `Duplicate(index)`, with the recorded index, and the ledger is as it was.
3. `NoIndexLeft` if the count is already `2^64 - 1`, and the ledger is as it was. This is new: the count's `+ 1`
   needs the bound, and the shell before it would have trapped there. It can't happen in practice. The shell answers
   it as `GenericError` 4.
4. The book carries the order out (`specs.Carried`, as before), with the rules unchanged. If it refuses
   (`InsufficientFunds`, `SupplyOverflow`), the count and the records are as they were; the book is as `Carried`
   says, which for a refusal is unchanged.
5. Otherwise the result is `Ok(count)`, the count is one higher, and, with a `created_at_time`, the record of the
   identity is `(time, index)`, and every other record that was in the window at `now` is still there.

Pruning: only a transfer that is carried out with a `created_at_time` prunes, and it drops records from the front,
the oldest first, while they are out of the window. The contract promises that every record in the window stays
with its time and index (`specs.Kept`); it says nothing of records out of the window, which may or may not be
dropped. A refused transfer changes nothing at all, so the contract is stronger here than "except pruning".

The identity of a transfer (`specs.identity`) is the bytes of: `created_at_time`, 8 bytes big-endian; the caller;
`from_subaccount`; `to.owner`; `to.subaccount`; the amount; the fee; the memo, each as it came. A field of bytes is
its length in 8 bytes then the bytes, an optional one 0 or 1 and the field, an optional number 0 or 1 and 8 bytes.
The time comes first so that the map's order is the order of the times, and pruning from the front drops the
oldest. A missing subaccount and one of 32 zeros differ here, though the accounts' keys are the same: this is the
fix of D1 (`../NOTES-deploy.md`), where the shell compared the normalized keys and DFINITY's suite failed
`icrc1:tx_deduplication`. Balances keep the normalized keys. That the identity is injective is S2's (`proofs/Identity.antt`).

A duplicate's record has the same identity, so the same time, which passed `TooOld`: it is always in the window,
and pruning never hides one.

The initial balances are mints through `transfer`, without a time, from the minting account's owner and subaccount
as the caller, at `now = 0`, so they take indices 0 to n-1 as before.

Proofs: the tactic proves `screen`, the identity, the lookup and the loop of `prune` (invariant: `Kept` from entry
to now; measure: the number of records) with `append-nil` and `append_assoc` added to the rule set. Two pieces are
by hand: `proofs/Record.antt` (after pruning and an insert, the identity has the new record and every other record
in the window is kept; from `lookup-inserted`, `text_total`, `key-same`) and `transfer-returns` in
`proofs/Lib.antt` (a split on whether there is a record). No axiom, no unproved module.

### The proofs bite (S1)

Each of these, built as the only change, is refused:

| Change | Refused at |
|---|---|
| The duplicate check after the balances changed | `transfer`'s `returns` (and its proof) |
| The count not raised | the hand proof of `transfer-returns` |
| Pruning before the transfer is decided | `transfer`'s `returns`: a refused transfer would change the records |
| The memo checked after the time | `screen`'s `returns`, in the two time branches |

The two time checks swapped is not a bite: one needs `time < now`, the other `time > now`, so at most one holds and
the order can't be seen. The build accepts it, as it should.

### Numbers (S1)

Release, PocketIC 15.0.0, instructions per transfer, the same five transfers as before:

| | 5 accounts | 10,000 accounts |
|---|---|---|
| Before (G2) | 256,944 / 258,514 / 261,475 / 261,475 / 258,514 | 260,594 / 263,233 / 267,172 / 267,172 / 263,233 |
| S1 | 251,105 / 252,675 / 256,422 / 256,422 / 252,675 | 254,755 / 257,394 / 262,119 / 262,119 / 257,394 |

A transfer without a time no longer builds the fields' bytes nor prunes: 5,000 to 5,800 fewer.

A transfer with a `created_at_time`, after few and after 10,000 others with one in the window (each with its own
memo), then the same transfer again, a duplicate:

| | 3 recorded: new / duplicate | 10,000 recorded: new / duplicate |
|---|---|---|
| Before (hash table) | 303,177 / 289,808 | 306,553 / 295,302 |
| S1 (map) | 296,777 / 285,023 | 317,563 / 304,592 |

The map costs about 11,000 more at 10,000 records, where the table stayed flat; it is cheaper with few.

Release module: 157,840 bytes (137,084 before). All of the growth is code: the code section goes from 134,323 to
155,000 bytes and 111 to 124 functions, while the data section stays at about 2 KB. By attribution, not measured
function by function: a second instance of std's `BTreeMap` (boxed-slice keys, `(u64, u64)` values: `get`,
`insert`, `pop_first`, `first_key_value`, its drop) and the identity's `Vec` code, less the hash table it replaced.

On the tip of S1: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1567 ok
(1547 and the 5 new lines in four builds), DFINITY's suite 8/8 on the release module. The 143 ledger lines that
were there pass unchanged in all four builds. Of the 5 new ones, 4 fail on the module before S1, as D1 did; the
first, a plain transfer with a time, passes on both.

## Keys, requests and records (S2)

The keys move into the core, and a `Request` can only be made with keys that belong to its fields.

- `key_of(owner: &[u8], subaccount: &Option<Vec<u8>>) -> Option<[u8; 62]>` ensures
  `result ≡ specs.key_of owner subaccount`: the owner's size, its bytes, zeros up to 29 bytes, then the subaccount
  or 32 zeros (`specs.packed`); none if the owner is longer than 29 bytes or the subaccount isn't 32.
- `account_of(key) -> (Vec<u8>, Vec<u8>)` ensures it is `specs.account_of key`: the owner's bytes, as many as the
  first byte says (at most 29), and the last 32 bytes.
- `Request::new(..) -> Option<Request>` ensures `result ≡ specs.request_of ..`: none if either account has no key,
  else the request with exactly these fields and `from ≡ key_of caller from_subaccount`,
  `to ≡ key_of to_owner to_subaccount`. The fields are private, so `transfer` sees only such requests. The shell
  rejects a `None` with its old text, "icrc1_transfer: a subaccount has to be 32 bytes".

What the keys are, proved in `proofs/Keys.antt` (no contract was weakened; these are about the specs that the
contracts give):

| Lemma | Says |
|---|---|
| `key-none` | `key_of o s ≡ None` → the owner is longer than 29 bytes, or the subaccount (32 zeros if missing) isn't 32 |
| `key-made` | the owner at most 29 and the subaccount 32 → `key_of o s ≡ Some (packed o (or_zeros s))` |
| `key-injective` | `key_of o1 s1 ≡ Some k` and `key_of o2 s2 ≡ Some k` → `o1 ≡ o2` and `or_zeros s1 ≡ or_zeros s2` |
| `key-same-account` | the converse: the same owner and `or_zeros` give the same key |
| `account-of-key` | `key_of o s ≡ Some k` → `account_of k ≡ (o, or_zeros s)` |

`proofs/Identity.antt` proves `identity-injective`: two requests whose numbers and lengths are below 2^64
(`specs.Fits`, which every `Request` meets) with the same identity at the same or another time have the same
time, caller, `from_subaccount`, `to_owner`, `to_subaccount`, amount, fee and memo. It peels the encoding from the
left: a number by `of_big_endian (big_endian 8 n) ≡ n` (by `omega`), a field by its length, an option by its tag.
The spec of the identity is now written nested from the right, which is the same list.

The records gain the other direction (asked for by review): `specs.Recorded` says that for every key other than
the new identity, a record found after the transfer was there before with the same time and index (`CameAt`), as
well as that records in the window stay. `prune` ensures `specs.Pruned` (both directions), and its loop keeps it
as its invariant. That a popped record can't hide another needs the keys to ascend, which `BTreeMap` states only in
what some methods ensure, so the loop calls `len()` before each `pop_first` (one load). `Ledger::empty` now also
ensures that every balance is 0.

Lemma lines: `Keys.antt` 114, `Identity.antt` 73, and `Record.antt` from 33 to 86 for the other direction
(`none-below`, `came-pop`, `pruned-step`, and `recorded`'s second half); `prune-loop-recent-preserved` in `Lib.antt`,
5.

The shell now makes every key through the core: `account_key` reads the owner and the subaccount and calls
`ledger_core::key_of`; `account_value` (the minting account's reply) takes them back with `account_of`; its own
`key_of` and `key_with` are gone, and `KEY` is the core's.

### The proofs bite (S2)

| Change | Refused at |
|---|---|
| `key_of` refuses an owner of exactly 29 bytes (`>=` for `>`) | `key_of`'s `returns` |
| `account_of` takes the subaccount from byte 29 | `account_of`'s `returns` |
| `Request::new` makes `to`'s key from the caller | `Request::new`'s `returns` |
| The identity's fields without their length | `identity-injective` (and `field`) |
| `prune` without the `len()` | the loop's proof: it has no `len` fact |

### Numbers (S2)

| | 5 accounts | 10,000 accounts |
|---|---|---|
| S1 | 251,105 / 252,675 / 256,422 / 256,422 / 252,675 | 254,755 / 257,394 / 262,119 / 262,119 / 257,394 |
| S2 | 253,874 / 255,444 / 258,499 / 258,499 / 255,444 | 257,524 / 260,163 / 264,196 / 264,196 / 260,163 |

| created_at_time | 3 recorded: new / duplicate | 10,000 recorded: new / duplicate |
|---|---|---|
| S1 | 296,777 / 285,023 | 317,563 / 304,592 |
| S2 | 299,546 / 287,794 | 320,332 / 307,363 |

About 2,000 to 2,800 more per transfer: the two keys are built in a `Vec` and copied into the array, where the
shell wrote the array in place. Release module: 158,303 bytes (157,840 at S1).

On the tip of S2: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1567 ok,
DFINITY's suite 8/8. The 148 ledger lines pass unchanged in all four builds.

## The state and the host, proved (S3)

The canister's state and the host's two answers move into proved crates. What stays unproved is the Candid:
`../icrc1_ledger.rt` reads a call's argument, calls one function of `ledger_canister`, and writes the reply.

**`../host`** declares the three imports that the proved part calls, privately, each `safe` and `#[total]`, in a
crate marked `#![total]` with no raw pointer. Their declarations are their contracts, and these are the only axioms:

| Import | Declared as | Contract (an axiom) |
|---|---|---|
| `ic0.msg_caller_size` | `safe fn caller_size() -> usize` | total; any size |
| `ic0.msg_caller_copy` | `safe fn caller_copy(target: &mut [u8; 29], offset: usize, size: usize)` | total at any arguments; writes some 29 bytes to `target`, nothing else |
| `ic0.time` | `safe fn time_now() -> u64` | total; any time |

The host traps when `size` passes the caller's end or the target's, so "total at any arguments" says more than it
does; `host` calls `caller_copy` only with `size` at most 29 and at most the caller's size. The crate offers one
thing, a `Message`: the caller's bytes and the time, in private fields, made only by `message()` from the imports'
answers, and taken apart only by `parts`, which ensures it gives the two fields. `message()` is `None` if the
caller is longer than 29 bytes, and ensures that a caller it gives is at most 29.

**`../ledger_canister`** is marked `#![total]` and depends on `access`, `os`, `std`, `host` and the core. Its state,
`Token` (name, symbol, decimals, the minting account as it came, and the core's `Ledger`), is in an
`access::thread_local!` as `Option<Box<Token>>`, declared `#[uses(std::alloc::Global)]` because dropping it frees
memory. Each function takes the box out with `replace(None)`, works on it, and puts it back; before `init` it takes a
blank token (no name, fee 0, `Ledger::empty`). Its functions, one per method: `open` and `mint_initial` (install),
`name`, `symbol`, `decimals`, `fee`, `supply`, `minter`, `balance`, and `transfer`. Every one is proved total, with
the core's and `host`'s, by the default tactic.

`transfer` takes the transfer's fields as they came and gets a `Message` from `host`; it hands both to
`transfer_at`, whose contract is the stage's claim:

```text
transfer_at(ledger, message, from_subaccount, to_owner, to_subaccount, amount, fee, memo, created_at_time)
  ensures specs.Handled ledger.old ledger.new
            (request_of message.caller from_subaccount to_owner to_subaccount amount fee memo created_at_time)
            message.time result
```

`Handled` is none with the ledger unchanged if `request_of` is none (an account without a key), and otherwise the
core's `Transferred` for that request at `message.time`. So the request reaching the core has `from` the key of the
message's caller and `from_subaccount`, every other field as handed in, and `now` the message's time. That the
message's caller and time are the host's answers rests on the body of `message()`, nine lines, which is the only code that makes
a `Message`, and on the imports' contracts; nothing models the host further (what the probe's notes call "a model of
the message" would put the answers in ghost state, and add axioms).

That is one of two places where the claim rests on reading short bodies rather than on a contract. The other is
the thread local: what is proved of `transfer` and of the queries, which take the state out and put it back, is that
they are total, nothing more. No contract says that `balance` gives the core's balance of the key, that `supply`
gives the core's supply, or that `transfer` runs `transfer_at` on the state it took and puts that state back. A
`transfer` that ran on a fresh ledger and put the old one back, or a `balance` that answered 0, would be accepted.
A contract can't name the thread local's value today: `access`'s `replace` ensures nothing about the value it gives
(the macro can't write a contract for the crate that uses it), so a proof sees any `Option<Box<Token>>` come out,
and a function's contract has no way to speak of what is stored between calls. Closing this needs a thread local
whose value has a ghost model that contracts can name, before and after a call, and `replace` ensuring that it
swaps it; that is a change to `library/access` (or a proved cell of the canister's own over it), outside this
work. Each of the ten bodies is three to six lines: take, one call to the core, put.

The shell's `init`, queries and `icrc1_transfer` call these functions; it no longer has `ic0::State`, reads no caller
or time, and builds no `Request`. It still uses `ic0` for the argument, the reply, rejects and traps. A caller longer
than 29 bytes traps with "caller too long", as before.

### The proofs bite (S3)

| Change | Refused at |
|---|---|
| `transfer_at` hands the core the time 0 | `transfer_at`'s `returns` |
| `transfer_at` swaps `from_subaccount` and `to_subaccount` | `transfer_at`'s `returns` |
| `transfer` unwraps the caller instead of answering `NoCaller` | `unwrap-caller-allowed`, from `#![total]` |

The first version took the caller and the time as two arguments of `transfer_at`, read from `host` by `transfer`,
which has no contract: a `transfer` that passed 0 for the time would have been accepted (not built; `transfer` says
nothing a proof could hold it to). That is why the two travel in a `Message` that only `host` makes.

### Numbers (S3)

| | 5 accounts | 10,000 accounts |
|---|---|---|
| S2 | 253,874 / 255,444 / 258,499 / 258,499 / 255,444 | 257,524 / 260,163 / 264,196 / 264,196 / 260,163 |
| S3 | 256,830 / 258,393 / 260,671 / 260,671 / 258,393 | 260,476 / 263,108 / 266,364 / 266,364 / 263,108 |

| created_at_time | 3 recorded: new / duplicate | 10,000 recorded: new / duplicate |
|---|---|---|
| S2 | 299,546 / 287,794 | 320,332 / 307,363 |
| S3 | 302,144 / 290,341 | 322,938 / 309,918 |

About 2,200 to 3,000 more per transfer. A `Token` held in the thread local by value cost about 14,600 more (268,503
at 5 accounts): moving it in and out copies the whole state, and one extra take and put measured 12,704. In a box,
the two moves are of a pointer. The release module is 163,482 bytes (157,424 at S2 with the CodeRabbit fixes; 159,374
with the state unboxed). The modules over the crates built without proofs (`icrc1_ledger.unproved_core`, now over
`ledger_canister.unproved` and `host.unproved` too) are the same bytes on both paths.


On the tip of S3: `bazel test //tools/wasm/...` 302 pass (it builds, and so proves, `host` and `ledger_canister`),
`tests/check.sh` 388 ok, `canisters/check.sh` 1591 ok, DFINITY's suite 8/8. The 148 ledger lines pass unchanged in
all four builds.

## No balance of 0 is stored

`carry_out` stored every balance it computed, so an emptied account kept an entry, and with a fee of 0 a caller
without funds could add entries for nothing. It now sets each balance through `set`, which inserts a value other than
0 and removes the entry for 0: a credit of 0 to an account without an entry adds none, and that covers mints,
burns, transfers, a transfer to oneself and the initial balances.

It is a proved fact, not a habit: `Book` has a second invariant beside `sums`, `positive: specs.NoZero balances`, that
every stored balance is at least 1. `set` ensures `specs.Puts old new key value`: the total changes by the new
balance less the old, the key has the new balance, every other key keeps its own, and `NoZero old → NoZero new`.
No contract of `carry_out` changed: `balance_of` reads a missing key as 0, so `Minted`, `Burned` and `Moved` say what
they said, and `carry_out`'s proof takes `set`'s `Puts` where it took `insert`'s `Alters`.

Lemma lines: 56 in `Sums.antt` (`total-removed`, `nonzero-put`, `nonzero-removed` and their steps), 58 for
`set`'s proof in `Set.antt` (what a `remove` leaves: the total, the key's 0, the others), and `Carry.antt` and
`CarryOut.antt` changed in place (34 and 14 lines of the diff, fewer than before). Bite: with `insert` back in the
burn arm, the build refuses `invariant_of-book` for `carry_out`.

| | 5 accounts | 10,000 accounts | 3 recorded: new / duplicate | 10,000 recorded |
|---|---|---|---|---|
| before | 257,567 / 259,137 / 262,098 / 262,098 / 259,137 | 261,217 / 263,856 / 267,795 / 267,795 / 263,856 | 303,800 / 290,431 | 307,176 / 295,925 |
| after | 257,583 / 259,153 / 262,114 / 262,114 / 259,153 | 261,233 / 263,872 / 267,811 / 267,811 / 263,872 | 303,816 / 290,431 | 307,192 / 295,925 |

16 more per transfer: the test of the value against 0. None of these transfers empties an account, so no `remove` is
timed. The release module is 141,533 bytes (137,161 before): `BTreeMap::remove`'s code.

## The three fixes on this branch

The three CodeRabbit fixes of pull request 13 (an empty `vec empty` is a blob; refuse every method after an
upgrade; no balance of 0 is stored) are carried over from `wasm-backend-icrc1-proved`. The second takes another
shape here, since the state is `ledger_canister`'s thread local.

**Before the fix, with the thread local empty** (after an upgrade, which replaces the memory and doesn't run
`canister_init`): `take()` gave a blank token, and `put` stored it, so the first call installed it for good. Every
query then answered from it: name and symbol empty, decimals 0, fee 0, supply 0, the minting account all zeros, every
balance 0, the metadata from those. A transfer was judged under a fee of 0 and an all-zero minting account: of an
amount of 0, it succeeded and took a fresh index; of more, it failed as `InsufficientFunds` with balance 0.

**Now:** `take()` gives `NotReady` for an empty thread local, and stores nothing. Every function of `ledger_canister`
but `open` answers `NotReady` then and changes nothing: the queries give `Result<_, NotReady>`, `balance` gives
`Result<Option<u64>, NotReady>`, `mint_initial` gives `InitError::NotReady` and `transfer` gives
`Transfer::NotReady`. `ready()` says whether the state is there. The shell rejects with "the ledger is not
initialized: an upgrade clears its state, reinstall it" for each, after decoding the argument for `icrc1_balance_of`
and `icrc1_transfer`, and before for the queries without arguments, which ask `ready()` first, so that
`icrc1_supported_standards`, which reads no state, refuses too. The cases upgrade `L2` with its own module and see a
query, a balance and a transfer refused.

A first version also asked `ready()` before decoding a transfer: that is a second take and put of the state, and it
cost 2,460 more per transfer, for nothing that the answer of `transfer` doesn't already say. It is gone.

| | 5 accounts | 10,000 accounts |
|---|---|---|
| S3 | 256,830 / 258,393 / 260,671 / 260,671 / 258,393 | 260,476 / 263,108 / 266,364 / 266,364 / 263,108 |
| with the fixes | 257,419 / 258,982 / 261,260 / 261,260 / 258,982 | 261,065 / 263,697 / 266,953 / 266,953 / 263,697 |

| created_at_time | 3 recorded: new / duplicate | 10,000 recorded: new / duplicate |
|---|---|---|
| S3 | 302,144 / 290,341 | 322,938 / 309,918 |
| with the fixes | 302,733 / 290,914 | 323,527 / 310,491 |

589 more per transfer: the test against 0 in `set` and the `Result` that each answer now carries. The release
module is 166,865 bytes (163,482 at S3), most of it `BTreeMap::remove`. The modules over the crates built without
proofs are the same bytes on both paths; DFINITY's suite passes 8/8; the 156 ledger lines pass in all four builds.


On this tip: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1631 ok.

## Candid, proved total (S4a)

The Candid crate moves from `../candid.rt` to `../candid/`, a proved crate marked `#![total]`, with `//library/alloc`
as its only dep and a twin `candid.unproved` without proofs; `:candid` in `../BUILD.bazel` is an alias of it, and
`icrc1_ledger.unproved_core` now takes `candid.unproved`. Total means that no input, of any length or content, makes
a function trap, panic, overflow, index out of bounds or loop for ever: each loop has a measure, each recursive
function a size, and every `+`, `-`, `<<`, `as` and index is a goal that is proved. The claim is only that; what the
decoder gives and what the encoder writes is S4b. The crate has no axiom, no `unsafe` and no unproved part.

**What it took.** 38 loops, in 80 functions, each with an invariant (most say that the counter stays at most its bound) and a
measure; sizes for the five recursive functions, which all count the depth down from `MAX_DEPTH`: `skip` and
`put_value` 65 − depth, and `decode`, `decode_opt` and `attempt`, which call one another in that order at one depth
and `attempt` calls `decode` one level deeper, 3 × (65 − depth) + 2, + 1 and + 0. Four contracts on private
functions: `byte` ensures that a byte it gives moved `at` by one within the input, and kept the input
(`skip_number`'s measure is the bytes left); `fixed_size` ensures at most 8; `put_little_endian` requires a size of
at most 8; `decode_opt` and `attempt` require a depth of at most 64, which `decode` has checked before it calls
them. The default tactic proves every goal: there is no proof by hand.

**What changed in the code**, each giving the same answer for every input:

- Sums of an index and an offset that nothing bounds (`first + k` of a record's or variant's fields in `find`,
  `item` and seven callers of `field_at`, which now takes the two apart; `i + k` in `is_utf8`) use `checked_add`. A
  sum past `usize::MAX` gave an index out of every vector, so `None` or `NoSuchValue` as before.
- Bit casts between `u64` and `i64` use `cast_signed` and `cast_unsigned`, which `as` stood for; an `as` is a goal
  that the value fits. `!(n as u64)` of a negative `n` is `(!n) as u64`, the same number. `as u8` of a wider value
  takes `& 0xff` first.
- `writable` and `code` are one function, `type_code`: `code` cast a table's index to `i64`, which needn't fit, and
  every caller ran `writable` just before it. An index above `i64::MAX` is refused with `NoSuchValue`; no table has
  that many entries.
- The two closures of `map_err(|_| Error::BadType)` are two methods, `wire_shape` and `wire_field`.
- `add_fields`' insertion sort starts at `first`, not `first + 1`: the first pass moves nothing, and `len + 1`
  can't be shown to fit. `arguments` reads `self.arguments.len()` once before its second loop. The sign extension
  of `int8` to `int32` tests `bits > 0` before `bits - 1`; `fixed_size` gives at least 1 there, which its contract
  doesn't say.

### The proofs bite (S4a)

| Change | Refused at |
|---|---|
| `find` indexes `first + k` again | `impl-Types-find`: `first + k` may overflow |
| `skip` without its depth check | `impl-Decoder-skip`: its size doesn't go down |
| `put_unsigned` shifts by 0 instead of 7 | `put_unsigned`: the measure doesn't go down |
| `signed` gives `value as i64` | `impl-Decoder-signed`: the cast needn't fit |
| `wire_shape` unwraps instead of answering `BadType` | `impl-Decoder-wire_shape`: `#![total]` |

### Numbers (S4a)

| | 5 accounts | 10,000 accounts |
|---|---|---|
| with the fixes | 257,419 / 258,982 / 261,260 / 261,260 / 258,982 | 261,065 / 263,697 / 266,953 / 266,953 / 263,697 |
| S4a | 252,750 / 254,313 / 256,591 / 256,591 / 254,313 | 256,396 / 259,028 / 262,284 / 262,284 / 259,028 |

| created_at_time | 3 recorded: new / duplicate | 10,000 recorded: new / duplicate |
|---|---|---|
| with the fixes | 302,733 / 290,914 | 323,527 / 310,491 |
| S4a | 297,698 / 285,946 | 318,492 / 305,523 |

4,669 fewer per transfer, and 4,968 to 5,035 fewer with `created_at_time`, which decodes one more field. Not taken
apart; the code that changed in the path of a transfer is the two closures, now methods, and `field_at`, called for
each of the argument's fields. The release module is 167,065 bytes (166,865 before).
The modules over the crates built without proofs (`icrc1_ledger.unproved_core`, now over `candid.unproved` too) are
the same bytes on both paths.

On the tip of S4a: `bazel test //tools/wasm/...` 302 pass (it builds, and so proves, `candid`), `tests/check.sh` 388
ok, `canisters/check.sh` 1631 ok, DFINITY's suite 8/8. The 156 ledger lines pass unchanged in all four builds.

## Candid: the numbers read back (S4b1)

The first step of S4b, decode(encode(v)) = v: every reader of a number inverts its writer. `specs/Lib.antt` says what
the bytes are, and the contracts say that the writers append exactly them and that the readers, at a position where
they are, give the number back and move past them:

| Bytes (`specs/Lib.antt`) | Writer ensures | Reader ensures, if `drop at input` starts with them |
|---|---|---|
| `uleb n`: unsigned LEB128 | `put_unsigned`: `out.new ≡ out.old ++ uleb value` | `unsigned`: `Ok v` for every `v < 2 ^ 64`; `size`: `Ok n` for a count `n ≤ length input` |
| `sleb z`: signed LEB128, by the sign | `put_signed`: `out.new ≡ out.old ++ sleb value` | `signed`: `Ok z` for every `z` in `i64` (`fits64`) |
| `le size n`: `size` bytes, least significant first | `put_little_endian`: `out.new ≡ out.old ++ le size value` | `little_endian`: `Ok v` for every `v < 2 ^ (8 size)`, `0 < size ≤ 8` |
| `uleb (length bs) ++ bs` | `put_bytes` | `size`, then `take` and `part`; `counted-bytes` joins them |

Each reader also ensures `at` moves on by the length of the bytes, and the input stays. `byte()` now says which byte it
gives (`ensures reads`), `take()` and `part()` what they give.

What it took: 924 lines of AnTT, 59 lemmas in `proofs/Leb.antt` and `proofs/Sleb.antt` and 18 answers to goals in
`proofs/Lib.antt`, and new invariants for the loops of `put_unsigned`, `put_signed`, `put_little_endian`,
`put_bytes`, `unsigned`, `signed` and `little_endian`. The readers' invariants hold the number still to read
(`v / 2 ^ shift`, `floor_div z (2 ^ shift)`) and what the bits read so far come to (`value + v / 2 ^ shift * 2 ^ shift ≡
v`, `value ≡ modulo z (2 ^ shift)`, `value ≡ v / 2 ^ (8 i)`). Signed LEB128 is the long one: the first byte of `sleb z` is
`modulo z 128` for both signs, one byte takes `modulo` and `floor_div` from `s` bits to `s + 7`
(`mod-split`: `m % 2 ^ (s + 7) ≡ m % 2 ^ s + m / 2 ^ s % 128 * 2 ^ s`), the last byte sets the bits above it to ones
when the number is negative, and at shift 63 only the sign is left.

No code changed: only contracts, a `0 < size` hypothesis in `little_endian`'s (`take(0)` past the end refuses, and every
fixed size is 1 to 8 bytes), and a count's bound `n ≤ length input` in `size`'s. No axiom.

The proofs bite. Each of these is refused:

| Change | Refused in |
|---|---|
| `uleb` stops below 127, not 128 | `put_unsigned` |
| `sleb_pos` stops below 65, not 64 | `put_signed` |
| `le` takes the second byte first | `put_little_endian` |
| `unsigned` refuses a top bit of 1 at shift 63 (`low > 0`) | `unsigned`, on the bit |
| `signed` extends the sign only below shift 63, not 64 | `signed`, at shift 56 to 63 |
| `signed` puts the sign at bit 62 | `signed` |
| `little_endian` shifts by 7 | `little_endian` |
| `put_bytes` skips the first byte | `put_bytes` |

(the two code bites on `unsigned` and `signed` with their goals' names carried over, so that the proof, not a name,
refuses them)

The ledger's modules over the crates built without proofs are the same bytes on both paths, as before.

On the tip of S4b1: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1631 ok,
DFINITY's suite 8/8.

## Candid: tables, values and the Account read back (S4b2)

The second step of S4b: a whole message is read back. `specs/Lib.antt` says what a message's bytes are, from the
table of types and the values as trees over node indices:

- `enc fuel types ty values node`: the bytes of the value at `node`, and its cost (the values the decoder makes for
  it), by the shape of `ty`, for four kinds so far (null, bool and the numbers came at S4b3a, below): a principal, a
  blob (`vec nat8`), an option and a record. For
  every other kind `enc` is `None`, and every contract below, which holds under `enc … ≡ Some` or `args_from … ≡ Some`,
  says nothing of it: null, bool, nat, int, the fixed-width numbers, text, a vector other than a blob, a variant,
  reserved and empty;
- `header_bytes types args`: `DIDL`, the table's entries (`entries_from`, with each record's or variant's fields by
  `fields_from`) and the arguments' codes (`codes_from`);
- `args_from types args values nodes`: the arguments' bytes, each by `enc 65`.

The writers ensure they write exactly these: `put_value` writes `enc`'s bytes, and `encode` gives
`Ok (header_bytes ++ args_from)`. The readers ensure, at a position where these bytes are, that they read them back:

| Reader | Ensures, if the bytes are there |
|---|---|
| `decode` | on a wire type equal to the wanted one, a node whose value `enc` writes as the same bytes, at the same cost, within the budget; the values only grow |
| `type_ref`, `fields`, `header` | on a `Readable` table: the table and the argument types as they were written |
| `Decoder::new` | a decoder past the header, holding them; a budget of 4 values a byte plus 1024, for inputs up to 16 MiB |
| `arguments` | when the wire's types are the expected ones: nodes written as the same argument bytes, and no byte left |

`Readable` says what the decoder's checks need of a table: each record's and variant's fields follow those of the
entries before it, and their ids rise and have 32 bits. The builders keep a table `Readable`: `opt`, `vec` and `blob`
always, `record` and `variant` when the ids they are given are distinct, since `add_fields` now ensures that it
appends the fields sorted (the insertion sort is proved: every field up to `k` but the moving one rises, and the
moving one is below those after it; `proofs/Sort.antt` has what a swap does). `hash` ensures it computes `hash_of`,
and `field` that it makes the field so named; `proofs/Ledger.antt` computes the hashes of the names of each of the
ledger's records and variants (Account, TransferArg, TransferError and its GenericError, the result, InitArgs, the
metadata value, the standard) and shows them distinct, whatever the fields' types. The ledger's table is made only by
these builders, from those fields and from positions 0 and 1.

`round_trip` in `candid/round_trip/` joins the contracts: on a `Readable` table, values written by `encode` and read
back by `Decoder::new` and `arguments` are written as the same bytes, at the same cost (for messages up to 16 MiB within
the budget). For an Account, the values read back are written as the same owner's principal and the same subaccount,
if any; that the getters the shell reads them with (`Values::field`, `principal`, `blob`, the option) give them back
is left for S4b3. It is a crate of
its own: in `candid` it gave `encode`, `Decoder::new` and `arguments` a second caller, and the ledger's module, which
calls them once, came out 194 bytes smaller from other inlining. No canister depends on it.

**What is not covered.** The kinds that `enc` leaves out, above: of the ledger's types only Account is covered, not
TransferArg (its `nat` amount, `opt nat` fee and `opt nat64` time), the result and TransferError, InitArgs, the metadata
value or the standards. The budget, `cost ≤ length * 4 + 1024`, is a hypothesis of `round_trip`, not shown from the
message. And `round_trip` gives values written as the same bytes; that they are the same values needs the getters.

**What it took.** 4,909 lines of AnTT and contracts: 66 lemmas in `proofs/Header.antt`, `Sort.antt`, `Build.antt`
and `Ledger.antt`, more in `Tables.antt`, 93 answers to goals in `proofs/Lib.antt`, and 46 new contracts. No axiom. The
shell is not proved, so that it builds its table from these calls is read from `interface`, not checked.

**What changed in the code:** nothing in `candid` but contracts; `round_trip` is new code in its own crate. Hypotheses
in the contracts, each a fact of every use: the table is `Readable`, the ids a record is given are distinct, the
message is at most 16 MiB and its cost within the budget, and `decode` is called on equal wire and wanted types.

The proofs bite. Each of these is refused:

| Change | Refused in |
|---|---|
| `add_fields` sorts down (`<` for `>`) | `add_fields` |
| `add_fields` never moves a field to `first` | `add_fields` |
| `hash` multiplies by 224 | `hash` |
| `id_at` gives 1 past the end | `id_at` |
| `Decoder::new` leaves out the 1024 spare values | `Decoder::new` |
| `header` checks for `DIDM` | `header` |
| `arguments` decodes at depth 1 | `arguments` |

The ledger's modules over the crates built without proofs are the same bytes on both paths; the module is 425,882
bytes, as at S4b1.

On the tip of S4b2: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1631 ok,
DFINITY's suite 8/8.

## Candid: null, bool and the numbers read back (S4b3a)

The first part of S4b3. `enc` now also gives the bytes of null, a bool and every integer type, by `prim_bytes`:

| Type | Bytes | If |
|---|---|---|
| `null` | none | |
| `bool` | 0 or 1 | |
| `nat` | `uleb n` | `n < 2^64`, as every `Nat` the table holds |
| `int` | `sleb z` | `z` fits 64 bits |
| `nat8` to `nat64` | `le size n` | `n` fits `size` bytes |
| `int8` to `int64` | the low `size` bytes of `z`'s two's complement | `z` fits `size` bytes, signed |

A value out of range has no bytes, as `put_value` refuses it. Each costs the decoder one value.

- `put_value` writes these bytes, in each case of its match.
- `primitive_value` has a second contract, `prim`: where these bytes are and the wire's type is the wanted one, it reads them back as a node holding the same value, past exactly those bytes. For `int8` to `int32` that proves the sign extension: the bits above the sign are filled when it is set (`proofs/Fixed.antt`, by size, since `omega` takes powers as literals).
- `decode` gives, for these types as for the others, a node that `enc` writes as the same bytes at the same cost, so `round_trip` covers every value made of them, principals, blobs, options and records.

New contracts on unchanged code: `Values::null`, `boolean`, `nat` and `int` say what node they add; `fixed_size` gives `size_of` the type; `largest` is `2^(8 · size) − 1`; `little_endian` keeps the decoder's other fields.

**Not covered yet:** text, a vector other than a blob, a variant, reserved, empty and the floats. Of the ledger's types that leaves the result and TransferError (variants), the metadata value (a variant, with text) and the standards (a vector of records with text); TransferArg's numbers are now covered, but its memo is a blob and its fields' getters are b3's.

The proofs bite. Each of these is refused:

| Change | Refused in |
|---|---|
| `put_value` writes a bool as 1 for false | `put_value` |
| `put_value` refuses `n = largest(size)` | `put_value` |
| `put_value` writes an extra byte after an `int` | `put_value` |
| `primitive_value` reads 0 as true | `primitive_value` |
| `primitive_value` takes the sign from the wrong bit | `primitive_value` |
| `primitive_value` fills from one bit too high | `primitive_value` |
| `largest` is one less | `largest` |
| `fixed_size` of `nat16` is 4 | `fixed_size` |

The ledger's module is 425,882 bytes, the same bytes as at S4b2, and the same over the unproved crates on both paths. On the tip of S4b3a: `bazel test //tools/wasm/...` 302 pass, `tests/check.sh` 388 ok, `canisters/check.sh` 1631 ok, DFINITY's suite 8/8.

## Candid: variants (S4b3, second part)

`enc` now gives a variant's bytes: the case's index (`uleb`), then its field's value, at a cost of one more than the value's. A case past the variant's count, or one whose field the table lacks, has no bytes.

- `put_value` is proved to write these bytes.
- `decode` reads them back. Where the message's type is the wanted one, it reads the index, finds the case among the wanted fields by its id, reads the value as that field's type, and adds a node `Variant(case, value)` that `enc` writes as the same bytes at the same cost. So `round_trip` covers values with variants in them.
- Finding the case needs the variant's field ids in order, as for a record's fields. `WellFormed` now asks this of variants too; `Readable`, which `Types::record` and `Types::variant` keep, already gave it, so `round_trip`'s hypotheses are unchanged.
- To read the index as a `usize`, `size` has a second contract, `word`: an index below `2^usize_bits` is read whole. The index is below the variant's count, which is a `usize`.
- New contract on unchanged code: `Values::variant` says what node it adds.

**Not covered yet:** text, a vector other than a blob, reserved, empty and the floats; the getters. Of the ledger's types the transfer result and every TransferError but `GenericError` are now covered; text still keeps out `GenericError`'s message, the name, the symbol, the metadata and the standards, and the vectors of metadata and standards are not blobs.

The proofs bite. Each of these is refused:

| Change | Refused in |
|---|---|
| `put_value` writes the case's index plus one | `put_value` |
| `put_value` writes the value as the first case's type | `put_value` |
| `decode` gives every value case 0 | `decode` |
| `decode` refuses the last case | `decode` |
| `decode` looks for the case among all but the last field | `decode` |

The ledger's module is 425,882 bytes, the same bytes as at S4b3a, and the same over the unproved crates on both paths. On the tip: `bazel test //tools/wasm/...` 305 pass, `tests/check.sh` 392 ok, `canisters/check.sh` 1772 ok, DFINITY's suite 8/8.

## Candid: text and UTF-8 (S4b3, third part)

`enc` now gives a text's bytes: its length (`uleb`), then the bytes, at a cost of one, where the bytes are UTF-8. A text whose bytes aren't UTF-8 has none.

- **UTF-8.** `specs.utf8` follows Unicode's table of well-formed byte sequences (Table 3-7): `lead` gives, for a first byte, how many bytes follow and the bounds of the second, and `follows` checks those. `is_utf8` is proved to answer exactly `utf8` (`proofs/Utf8.antt`, and its loops' invariants in `proofs/Invariants.antt`).
- `put_value` is proved to write a text's bytes.
- `primitive_value` has a third contract, `text`: where the length and UTF-8 bytes are, it reads them back as a text node whose bytes are those. `decode` uses it, so `round_trip` covers values with texts in them.
- New contract on unchanged code: `is_utf8`.

**Not covered yet:** a vector other than a blob, reserved, empty and the floats; the getters. Of the ledger's types that leaves the vectors of metadata and of standards; every TransferError, `GenericError` included, is now covered, as are the name and the symbol.

Bites: each of these is refused, but one:

| Change | Refused in |
|---|---|
| `is_utf8` lets `0xED` be followed by `0xA0`–`0xBF` (surrogates) | `is_utf8` |
| `is_utf8` lets `0xC0` and `0xC1` start a character (overlong) | `is_utf8` |
| `is_utf8` lets `0xF4` be followed by `0x90`–`0xBF` (past U+10FFFF) | `is_utf8` |
| `is_utf8` checks one continuation byte too few | `is_utf8` |
| `is_utf8` steps one byte at a time | `is_utf8` |
| `is_utf8` applies the second byte's bounds to the third | `is_utf8` |
| `primitive_value` makes a text a blob | `primitive_value` |
| `put_value` doesn't check that a text is UTF-8 | **accepted** |

The last is a limit of `put_value`'s contract, which is about values that `enc` writes: for a text that isn't UTF-8, `enc` has no bytes and the contract says nothing, so the check that refuses it isn't proved to be there. The same holds for the encoder's other refusals (a principal longer than 29 bytes, a number out of range).

The ledger's module is 425,882 bytes, the same bytes as before, and the same over the unproved crates on both paths. On the tip: `bazel test //tools/wasm/...` 305 pass, `tests/check.sh` 392 ok, `canisters/check.sh` 1772 ok, DFINITY's suite 8/8.
## Candid: lists (S4b3, fourth part)

`enc` now gives a list's bytes, a `vec T` that isn't a blob: its count (`uleb`), then each item's bytes in turn, at a
cost of one and the items' costs (`specs.enc_items`). A list whose item type is `nat8` has none: the decoder reads a
`vec nat8` as a blob, never as a list, so no list of `nat8` reads back as one.

- `put_value` is proved to write a list's bytes. Its loop's invariant: what it has written, then what `enc_items`
  gives for the items from `k` on, is the whole value.
- `decode` is proved to read a list back. Its loop's invariant: the items before `k` are read (`specs.ItemsRead`: each
  item node encodes, in the values so far, to the original item's bytes), and what is left of the input is the other
  items' bytes. Then `Values::list` appends the node, and the items encode alike in the new values.
- The count fits: each item costs one at least, so a list's count is below its cost, and so below the budget, which
  is a `usize`. `decode`'s check of the count against the budget never refuses a list that `enc` encodes.
- New contract on unchanged code: `Values::list`, as `Values::record`'s.
- Every proof that splits on how `enc_value` encodes (`Matches`) has a ninth case, a list.

**Not covered yet:** reserved, empty and the floats; the getters. Of the ledger's types, the vectors of metadata and
of standards are now covered.

Bites: each of these is refused.

| Change | Refused in |
|---|---|
| `put_value` writes half the count | `put_value` |
| `put_value` writes item 0 at every place | `put_value` |
| `put_value` writes each item twice | `put_value` |
| `put_value` writes nothing for a list of two | `put_value` |
| `decode` reads one item too few | `decode` |
| `decode` makes the items a record | `decode` |
| `Values::list` records a count of 0 | `Values::list` |

The code changes only by a contract (`Values::list`'s), so no module changes: the ledger's is 425,472 bytes, the
same bytes over the unproved crates on both paths. On the tip: `bazel test //tools/wasm/...` 305 pass, `tests/check.sh`
392 ok, `canisters/check.sh` 1971 ok, DFINITY's suite 8/8.

## Candid: reserved (S4b3, fifth part)

`enc` now gives a `reserved`'s bytes: none, whatever its value, at a cost of two. Two, because the decoder spends one
in `decode` and one more in `skip`, which it calls to pass over the wire's value; under `decode`'s hypotheses the
wire's type is `reserved` too, so `skip` reads nothing.

- `put_value` is proved to write nothing for a `reserved`.
- `decode` is proved to read it back as a `reserved` node, which encodes to the same: no bytes, a cost of two.
- New contract on unchanged code: `skip`'s `reserved`, for a wire type whose shape is `reserved`: it reads nothing and
  spends one. Its proof needed no lemma.
- Every proof that splits on how `enc_value` encodes (`Matches`) has a tenth case, `reserved`; `prim-back` takes one
  more hypothesis, that the type isn't `reserved`.

**Not covered yet:** empty and the floats; the getters.

Bites: `skip` reading a byte for a `reserved` is refused in `skip`, and `put_value` writing a byte for one is refused
in `put_value`. `decode` calling `skip` twice is refused too, but at a name in the proof that moved, so that bite
says little.

No code changes, so no module changes: the ledger's is 425,472 bytes, the same bytes over the unproved crates on both
paths. On the tip, with each stage's wall time: the proofs pass; `bazel test //tools/wasm/...` 305 pass (2 s, cached);
`tests/check.sh` 392 ok (22 s); `canisters/check.sh` 1971 ok (81 s); DFINITY's suite 8/8 (3 s).

## Candid: empty (S4b3, sixth part)

`empty` has no values, so `enc` has no bytes for it, and that is exact rather than a gap: there is nothing to round
trip. What there is to prove is the other side, that the decoder never makes a value of it.

- New contract `empty` on `decode`: where the wanted type's shape is `empty`, the result is an error.
- New contract `empty` on `primitive_value`, which it rests on: for a wanted `empty`, the result is an error.
- Both are proved with no lemma. In an `opt`, an `empty` still reads as null; that is `decode_opt`, and unchanged.

**Not covered yet:** the floats; the getters.

Bites: `primitive_value` making a null for an `empty` is refused in `primitive_value`; `decode` passing the wire's type
for the wanted one to `primitive_value` fails `decode`'s `empty` goal, among others. Letting a mismatched type through to
`primitive_value`'s `match` is accepted, rightly: its `empty` arm refuses too.

No code changes, so no module changes: the ledger's is 425,472 bytes, the same bytes over the unproved crates on both
paths. On the tip, with each stage's wall time: the proofs pass; `bazel test //tools/wasm/...` 305 pass (cached);
`tests/check.sh` 392 ok (21 s); `canisters/check.sh` 1971 ok (77 s); DFINITY's suite 8/8 (3 s).

## Candid: the floats, refused (S4b3, seventh part)

This library reads and writes no `float32` or `float64`: there is no float value, `type_code` has no code for them,
and the decoder answers `Unsupported`. The user chose to prove that refusal rather than add floats; the ledger has
none. So `enc` has no bytes for a float, and now:

- New contract `float` on `decode`: where the wanted type is a float, the result is an error.
- New contract `float` on `primitive_value`, which it rests on, and on `put_value`: the encoder refuses one too.
- All three are proved with no lemma. That the type table refuses them was already proved: `type_code` gives none.

**Not covered yet:** the getters. Every kind of value is now covered, by a round trip or by a proved refusal.

Bites, each failing its `float` goal: `primitive_value` making a null for a `float32`; `put_value` writing nothing
for a `float64`; `decode` passing the wire's type for the wanted one to `primitive_value`.

No code changes, so no module changes: the ledger's is 425,472 bytes, the same bytes over the unproved crates on both
paths. On the tip, with each stage's wall time: the proofs pass; `bazel test //tools/wasm/...` 305 pass (cached);
`tests/check.sh` 392 ok (24 s); `canisters/check.sh` 1971 ok (78 s); DFINITY's suite 8/8 (4 s).

## Candid: the getters (S4b3, last part)

`round_trip` said that values written and read back are written as the same bytes. It now says that they are the same
values, as far as the getters can tell.

- Each getter has a contract that says what it gives for a node: `as_bool`, `as_nat`, `as_int`, `as_opt`, `count` and
  `as_variant` (`as_bytes`, `item` and `get` had theirs). `field` gives the item in the place of the field so named, and
  `Types::case` the place of the case so named, where the ids rise. The builders `text`, `blob`, `principal` and `none`
  say what they add, as the others did. All are proved with no lemma.
- `Same` says that two nodes of a type give the same through the getters, down to their last parts: numbers, truth
  values and bytes are equal; both options are there or neither; lists and records have the same count, and variants
  the same case, with parts that are `Same`. Of a `reserved` it says nothing, as it has no value to tell.
- `enc-same` (`proofs/Same.antt`): two values of one type written as the same bytes are `Same`. It is proved for bytes
  with anything after them, as a value's bytes have to end where they end: `uleb`, `sleb` and fixed-size numbers are
  each shown to be read in one way only.
- `Decoder::arguments` has a new contract `same`: under the hypotheses of `reads`, each argument read back is `Same` as
  the one written. `round_trip` has it too. It is `arguments`' contract because one crate can't use another's proofs.

**Not covered:** the encoder's converse: that `encode` refuses what `enc` has no bytes for is held by tests (below).
The shell is still not proved, so that it uses the getters rightly is read and tested, not checked.

Bites, one in each of seven functions, all refused: `as_bool` negating, `as_nat` giving 0, `as_opt` giving nothing for
a null, `count` giving the first index, `as_variant` swapping its two numbers, `field` giving the first item, and `blob`
starting at 0. A false step planted in `enc-same`, the two variants' items swapped, is refused too.

No code changes, so no module changes: the ledger's is 425,472 bytes, the same bytes over the unproved crates on both
paths. On the tip, with each stage's wall time: the proofs pass (20 s); `bazel test //tools/wasm/...` 305 pass (2 s,
cached); then at the same time `tests/check.sh` 392 ok (26 s), `canisters/check.sh` 1971 ok (76 s) and DFINITY's suite
8/8 (2 s).

## Candid: `record_named` (S4b3)

`record_named` builds a record from fields given by name, in any order, and the ledger builds its accounts, blocks and
metadata with it. It has a contract now, `fills`: where the names given are the record's fields, each once (`Fills`),
it gives a new record, and the item in each field's place is the node given under that field's name (`Filled`).

Names are compared by their hash, as Candid does, so two names with one hash count as one. A node can't be the greatest
`usize`, the mark of an empty slot; no node is, as memory can't hold that many, but the contract asks it, since a node
is only a number here. The shell's `unwrap_or(usize::MAX)` gives such a number where a build failed, and the record
around it is then refused.

`fills` says nothing of names that don't fit: that a missing or unknown one is refused is in the code, not the contract.

Bites, all refused: storing the entry's place instead of its node, storing it at the entry's place instead of the
field's, taking 0 for the mark of an empty slot, reading the first entry each time, and two slots for each field. The
unchanged code passes the same trial.

No code changes: the ledger's module is the same 425,472 bytes. With each stage's wall time: the proofs pass (6 s,
partly cached); `bazel test //tools/wasm/...` 305 pass (1 s, cached); then at the same time `tests/check.sh` 392 ok
(26 s), `canisters/check.sh` 1971 ok (82 s) and DFINITY's suite 8/8 (3 s).

## Every empty `vec` is a blob (pull request 13, F1)

The decoder read an empty `vec` as a blob only when its element type was `empty`. Candid's coercion of values says
more: vectors coerce pointwise, so an empty `vec T` coerces to every `vec` type, `vec nat8`, a blob, among them. It
is a rule about the value, not subtyping of the types: `vec bool` isn't a subtype of `vec nat8`. Now an expected `vec nat8` takes a
`vec nat8`, or an empty `vec` of any type, as a blob of length 0 (`inner == Type::Nat8 && (have == Type::Nat8 ||
count == 0)`). A `vec T` with items is still a blob only if `T` is `nat8`; in an `opt` it is then null.

For the ledger, this is about the memo: an empty memo sent as `vec bool` is now the empty blob, so the transfer is a
`Duplicate` of the same one sent with `blob ""`, and not of one with no memo. A memo of booleans with items is null,
so the same transfer as no memo.

- Cases: `reverse` of an empty `vec bool`, `vec nat`, `vec int`, `vec record { .. }` and `vec empty` gives a blob of
  length 0; of `vec { true }` it is refused. On the ledger: no memo, `blob ""`, an empty `vec bool` and
  `vec { true; false }`, as above.
- Proofs: one changed. In `decode`'s case of a `vec` (`candid/proofs/Lib.antt`), the branch where the test fails had
  three ways, now two: the test has one disjunct fewer. Nothing else changed; every crate's proofs pass.

## Limits: the recorded transfers have no cap (pull request 13, F7, declined)

CodeRabbit's seventh finding, that the records of recent transfers can grow without bound, is right, and is left as
it is by decision; this is what holds.

- Each transfer with a `created_at_time` that succeeds adds one record: its identity, its time and its index. A
  transfer without one adds none.
- Records out of the window are dropped only by a later transfer with a `created_at_time` that succeeds. It looks for
  a duplicate first, and drops them, the oldest first, only once it is carried out, just before it adds its own record.
  A refused transfer, a duplicate included, drops none, and nothing else does, so a ledger that then sees only refused
  transfers, transfers without a time, or none, keeps them, out of the window or not.
- How many are in the window at once is bounded by nothing but the number of transfers made over it: a record's time
  may be from `WINDOW + DRIFT` before the ledger's time to `DRIFT` after it, 24 hours and 2 minutes. What a record
  costs its caller depends on the transfer: one from a plain transfer costs the fee, so with a fee of 0 it is free and
  a caller can fill the heap with them; one from a mint costs nothing, but only the minting account can mint; one from
  a burn costs the burned amount, which is at least the fee (`classify` expects a fee of 0 for a mint and a burn).
- The usual remedy, as in DFINITY's ledger, is a cap on the number of records, past which a transfer with a
  `created_at_time` gets `TemporarilyUnavailable` until some fall out of the window. It isn't built: the ledger
  never answers `TemporarilyUnavailable`.

## A text never stands for `$ANY` (pull request 13's review)

The runner writes each `$ANY` of an expected reply as the text `"\00$ANY"` before it parses the reply, and `fits`
takes that text for any value. A pattern could spell the same text itself, `"\00$ANY"` or `"\u{0}$ANY"`, and it was
then a wildcard too: `("\00$ANY", $ANY)` fitted `("wrong", 7 : nat)`. Now `matches_pattern` parses the pattern
twice. The first time each `$ANY` is written as another text, `"\00$NOT_ANY"`, so a text equal to the stand-in can only
be one the author wrote, wherever the `$ANY`s stand: the pattern is then refused. The second time each `$ANY` is the
stand-in, and the texts equal to it must be as many as the `$ANY`s; where fewer, a `$ANY` stood where no value can, in
a field's or a variant's name or as a blob's bytes, and the pattern is refused with a message that says so. A first
version only counted, and a `$ANY` in a label's place could balance a written stand-in:
`(record { $ANY = 1 : nat }, "\00$ANY")` fitted `(record { "\00$ANY" = 1 : nat }, 42 : nat)`.

Refusing rather than comparing such a text as the text it is: a stand-in that no text can spell would need a value
outside Candid's text form. The text is a NUL character then `$ANY`, which no case needs; an error says so plainly,
and a case that wants it can write it another way. A pattern without `$ANY` is compared as written, so there the text
is an ordinary one. Tests: CodeRabbit's case, the `\u{0}` spelling, one inside a record, the label and blob corners,
a `$ANY` in a field name's place alone, and the wildcard tests as before.

## The runner: bytes in a pattern, and what follows a word (pull request 13's review)

**A `vec` pattern and a blob.** A reply's `vec nat8` is decoded to a blob, and `fits` had no rule for a `vec` pattern
against one: `(vec { $ANY; $ANY })` did not fit `(blob "ab")`. It now fits byte by byte. `(vec { 97 : nat8; $ANY })`
even stopped the runner: `fits` compared the two as printed, and `candid` prints a `vec` that starts with a `nat8` as a
blob and panics at an element that is something else. A pattern that has parts (`opt`, `vec`, `record`, `variant`) is
now never printed; against a value of another kind it doesn't fit. A pattern without `$ANY` is compared as printed, so
there a `vec` that starts with a `nat8` and has an element that is none is refused with an error. No reply has one.

**What follows a word.** `words` and `reject_text` skipped the byte after a word without looking at it. After a `)`
that need not be a space: `(x)é` panicked, and the `y` of `(x)y` was lost. Now only a space is skipped, and anything
else starts the next word. The line is split there, not refused, because the text of a `reject` may have it:
`query c f - reject 5 (x)é` expects the text `(x)é`. Elsewhere the extra word usually makes a line that is no case,
which fails: `query c f (x)y reply (1 : nat)`.

## The encoder's refusals, held by tests

`put_value`'s contract says that it writes a value's bytes where `enc` gives them; it says nothing where `enc` gives
none, so the checks that refuse such a value aren't proved to be there. Each of the three below was removed in turn:
the proofs passed, and so did every case. The demo's `encode` method now hands the encoder such values, and its 13
cases fail when any of the checks is removed (3, 1, 2 and 3 cases on each of the four builds).

| Check removed | Cases that then fail |
|---|---|
| a text that isn't UTF-8 (a lone `0xFF`, a surrogate, an overlong `0xC0 0xAF`) | 3 |
| a principal of more than 29 bytes | 1 |
| a `nat8` to `nat64` out of range (256 at `nat8`, 2^32 at `nat32`) | 2 |
| an `int8` to `int64` out of range (128 and -129 at `int8`, 2^31 at `int32`) | 3 |

The values at the edge (a valid text, a principal of 29 bytes, 255 at `nat8`, -128 at `int8`) are encoded. No code
of the Candid crate changed.

## Both upgrade hooks trap (pull request 15's review)

The first fix of the upgrade (F2 above) made the ledger's `canister_post_upgrade` trap. That hook runs from the
incoming module, so it refuses every upgrade *to* the ledger, but not an upgrade of a ledger to another module, which
succeeds and loses the state. The hook that runs on the installed ledger is `canister_pre_upgrade`, and the tool now
exports it too (`../../NOTES-post-upgrade.md`).

- The ledger exports both, and both trap. `pre_upgrade` refuses every upgrade of a ledger, to any module;
  `post_upgrade` refuses every upgrade of any canister to the ledger.
- What stays possible for the controllers: an upgrade with `skip_pre_upgrade` to a module whose `post_upgrade`
  doesn't trap, which loses the state; a reinstall, which starts a new ledger; an uninstall.
- `NotReady` is still a path that the canister doesn't take: no upgrade to the ledger's module succeeds, so the
  module never runs without its `canister_init` having run.
- Cases: an upgrade of `L2` to itself and to `upgrade_mark` are refused by `pre_upgrade`, and the ledger answers as
  before; an upgrade of an `upgrade_mark` canister to the ledger is refused by `post_upgrade`, and that canister
  keeps its value.
