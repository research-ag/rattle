# The ICRC-1 ledger's core

`ledger_core` is the part of the ICRC-1 ledger (`../icrc1_ledger.rt`) that keeps the balances and decides
transfers. It is proved to keep the ledger's rules: the supply is the sum of the balances, a transfer moves exactly
the amount and the fee, every other balance stays as it was, and a refused transfer changes nothing. Since S1 (see
"A whole transfer") one function, `transfer`, decides a transfer whole, in the order of the shell before it: the
memo, the time, the rules, a duplicate, then the balances; and it gives the index and records the transfer. Around
it, since H1 (see "The shell's shape"), `../ledger_shell` decodes the argument, hands the fields to the core and
encodes the answer, and `../ledger_canister` keeps the state and reads the caller and the time from the host. Both
are proved total. Since H2 (see "The state and the actions") the shell's contracts say what an install makes, what
a transfer does to the state, and which text or number a query's reply carries. Since H3 ("The interface's
table") the table of types that the methods use is written out in the specs. Since H4 ("The readers") the
argument that a method works with is, field by field, what the decoded values hold. Since H5 ("The writers") every
other reply is a message of a value that holds the reply's tree, and a transfer's is the core's answer. Since H6
("The argument's bytes") the argument is read off the tree that a receiver gets from the argument's bytes by
Candid's rules, a method without arguments replies only to a Candid message, and each reject has its meaning.
Since H7 ("What is sent") a receiver gets the token's number or text from the reply of the six queries that send
one, and those six are rejected only for the argument, or for a token that can't be sent. The entry file isn't
proved.

The crate is proved (the default), `#![total]`, with `//library/std` as its only dep. It has no `unsafe`, no axiom
and no unproved module. It keeps the balances in `std::collections::BTreeMap<[u8; 62], u64>`, as a probe of
`std`'s maps chose, and the recent transfers in a `BTreeMap<BoxSlice<u8>, (u64, u64)>`. The probe's notes,
`NOTES-maps.md`, and its canisters are not in this tree.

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
and either 4 or 9,999 other accounts, as in the probe's notes (`NOTES-maps.md`, Q3, not in this tree). Repeated runs
give the same counts.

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
contracts give; the file is `lemmas/Keys.antt` since "Which account mints, in the invariant (after H7)" below):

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

## Candid (S4)

The Candid crate is proved, in steps S4a to S4b3. It and the runner have notes of their own:
[`../candid/NOTES.md`](../candid/NOTES.md) and [`../runner/NOTES.md`](../runner/NOTES.md). This is what concerns the ledger.

- `icrc1_ledger.unproved_core` takes `candid.unproved`, and its modules stay the same bytes as the ledger's on both
  paths: 425,472 bytes on the default path, before `wasm-opt`.
- A file of Candid's proofs, `Ledger.antt`, computes the hashes of the names of each of the ledger's records and
  variants (Account, TransferArg, TransferError and its GenericError, the result, InitArgs, the metadata value, the
  standard) and shows them distinct, whatever the fields' types, as `Types::record` and `Types::variant` ask. The
  ledger's table is made only by these builders, from those fields and from positions 0 and 1. That file is not in
  this tree, and nothing of the ledger's names it: since H3, below, the ledger's own `interface-tabled` says more of
  the table.
- Every type of the ledger's interface is covered by `round_trip` and its getters' contracts, and `record_named` by its
  own. The shell isn't proved, so that it builds its table from these calls and uses the getters rightly is read and
  tested, not checked. Its `unwrap_or(usize::MAX)` gives a number that no node has where a build failed, and the record
  around it is then refused.
- An empty `vec` of any type is a blob, which here is about the memo: an empty memo sent as `vec bool` is the empty
  blob, so the transfer is a `Duplicate` of the same one sent with `blob ""`, and not of one with no memo. A memo of
  booleans with items is null, so the same transfer as no memo.

What proving the crate total (S4a) changed for a transfer, against the ledger with the three fixes above:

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

## Both upgrade hooks trap (pull request 15's review)

This is how it was until "Upgrades that keep the state" at the end of these notes: the ledger's module is a kept
module now, with no `canister_pre_upgrade`, and a `canister_post_upgrade` that traps only where the memory has no
ledger's state.

The first fix of the upgrade (F2 above) made the ledger's `canister_post_upgrade` trap. That hook runs from the
incoming module, so it refuses every upgrade *to* the ledger, but not an upgrade of a ledger to another module, which
succeeds and loses the state. The hook that runs on the installed ledger is `canister_pre_upgrade`, and the tool now
exports it too (`NOTES-post-upgrade.md`, one of the tool's step notes, which are on the branch `wasm-history`).

- The ledger exports both, and both trap. `pre_upgrade` refuses every upgrade of a ledger, to any module;
  `post_upgrade` refuses every upgrade of any canister to the ledger.
- What stays possible for the controllers: an upgrade with `skip_pre_upgrade` to a module whose `post_upgrade`
  doesn't trap, which loses the state; a reinstall, which starts a new ledger; an uninstall.
- `NotReady` is still a path that the canister doesn't take: no upgrade to the ledger's module succeeds, so the
  module never runs without its `canister_init` having run.
- Cases: an upgrade of `L2` to itself and to `upgrade_mark` are refused by `pre_upgrade`, and the ledger answers as
  before; an upgrade of an `upgrade_mark` canister to the ledger is refused by `post_upgrade`, and that canister
  keeps its value.

## The shell's helpers, proved total (H0)

The shell is to be proved in steps named H0, H1 and so on, since S1 to S4 are taken. H0 moves the part of
`../icrc1_ledger.rt` that touches neither the host nor the state into a crate of its own, `../ledger_shell`, word
for word:

| Moved | What |
|---|---|
| `Built`, `interface` | The interface's types in one table of 23 entries, and the handle of each. |
| `first` | The first node of the decoder's answer. |
| `account_parts`, `owned`, `owned_opt` | The owner and the subaccount of an `Account` value as they came, and copies of bytes. |
| `account_value` | An `Account` value for a reply, without a subaccount of zeros. |
| `entry` | One entry of the metadata. |
| `Refusal`, `refusal`, `one_field`, `error_value` | The core's refusal as a case of `TransferError`, and its value. |

That is 235 of the shell's 677 lines. Each function is now `pub`, but `one_field`, and so are `Built`'s fields; no
other character changed. What stays in the shell calls the host or `ledger_canister`: the allocator, the reading of
the argument, `read` and `send`, `set_up`, and the thirteen entry points.

**`../ledger_shell`** is proved (the default), `#![total]`, with `std`, `candid` and the core as its deps. It has no
`unsafe`, no axiom and no unproved module, and no contract yet: what the proof says of these functions is that each
ends and that none panics, with no index out of bounds and no overflow. What they compute is still read and tested.
The default tactic left one function open, `account_value`: its scan of the subaccount is a `while`, which total
code gives a measure, `length sub - i` (`proofs/Invariants.antt`); its invariant is `⊤`. The closures took
nothing: `error_value`'s `case` and the `unwrap_or`s pass as they are.

`ledger_shell.unproved` is the same source without proofs, over `candid.unproved` and `ledger_core.unproved`, and
`icrc1_ledger.unproved_core` takes it. `ledger_shell` is a package of its own, so it is visible to
`//tools/wasm/canisters:__subpackages__`, as the core is.

### Same bytes (H0)

The move changed no byte. The ledger's four modules are the files they were before H0, compared with `cmp`: 427,008
bytes on the default path and 433,777 on the plain path, before `wasm-opt`, for the ledger and for
`icrc1_ledger.unproved_core` alike. The release module is 167,718 bytes, with the sha256 it had. H0 was first made
one merge of Candid's earlier, and changed no byte there either (425,472 and 433,262; 166,839 for the release
module). So H0 moves no number, and no cycle count was taken again.

That a move between crates changes nothing was measured before H0 on `interface` and `Built` alone, in a scratch
crate under two names: the module was the same file each time.

### The proofs bite (H0)

With no contract, the proof can only refuse code that may not end or may panic. One mistake was planted: the scan
of `account_value` steps on only when it finds a byte that isn't zero. The prover refuses it at `loop-i-smaller`,
the measure doesn't go down.

### What the scoping found

Measured in scratch crates one merge of Candid's before the tip that H0 stands on; none of them is in the tree.
The contracts they speak of read the same at the tip, with `Tabled` where the builders said `Readable`.

- **A proved crate can't call `ic0`.** The build refuses a proved crate that depends on one built with
  `proved = False`. So what calls the host can't move as it stands: it has to give back an answer for the shell to
  send.
- **A proved, total crate can hold an entry point.** One with an `extern "C" fn` under `export_name`, and `safe`,
  `#[total]` imports that take `*const u8` and `&mut [u8; 64]`, builds with its proofs, and `canister_module` makes a
  valid module of it with the export and the imports. It was validated, not run.
- **A crate's `lemmas/` reach another crate**, as `Rattle.CRATE.specs.Lemmas.NAME`; its `proofs/` don't.
- **With the table as a closed term, a read by name needs no proof.** Over a table of three entries given as a term,
  the default tactic proves that `values.field(.., b"owner")` is the record's item 0, and `refl` proves a header's
  bytes. The bytes of a `nat` reply over that table took ten lines.
- **The table can't be a closed term yet.** `Types::record` and `Types::variant` ensure how many fields they add,
  not which: after `types.record(&[field(b"balance", Type::Nat)])` no caller can show where `balance` is.
  `position` has no contract (the prover's counter-example to `position(7, Type::Nat).id ≡ 7` is 8), and nothing is
  known of `Values::new()`.
- **`record_named`'s `fills` can't be met for the last node built.** It asks that each node be below the greatest
  `usize`. A builder's contract gives its node as the number of nodes before it, so a caller can show that only
  once another node follows. `one_field`, `account_value`, the standards' record and `GenericError` each pass the
  last node built. No crate but `candid` has called `fills` so far.
- **The decoder's contracts speak of the ledger's own table.** `Decoder::new` and `Decoder::arguments` promise a
  result for a message whose header is `header_bytes` of the whole table that the reader expects. A client's
  message carries its own table, so for those the link from bytes to values stays tested.

On the tip of H0: `bazel build //tools/wasm/canisters/...` passes (it proves `ledger_shell`), `bazel test
//tools/wasm/...` 305 pass, `tests/check.sh` 392 ok, `canisters/check.sh` 1983 ok, DFINITY's suite 8/8 on the
release module. No line of `../cases.txt` changed.

## The shell's shape (H1)

The shell's logic moves out of the unproved file. Each method is now a function of `../ledger_shell`, from the
state, what the host says of the message, and the bytes of the argument, to an `Answer`:

```rust
pub enum Answer { Reply(Vec<u8>), Reject(&'static [u8]), Trap(&'static [u8]) }

pub fn install(argument: Vec<u8>) -> Result<Token, &'static [u8]>
pub fn icrc1_name(token: &Token, argument: Vec<u8>) -> Answer
pub fn icrc1_balance_of(token: &Token, argument: Vec<u8>) -> Answer
pub fn icrc1_transfer(token: &mut Token, message: Message, argument: Vec<u8>) -> Answer
```

and the same for `icrc1_symbol`, `icrc1_decimals`, `icrc1_fee`, `icrc1_total_supply`, `icrc1_minting_account` and
`icrc1_metadata`; `icrc1_supported_standards` takes only the argument. This is the one step that changes the
module's bytes: H0 changed none, and the steps after it are to add contracts and proofs only.

| Where | What it holds now |
|---|---|
| `../ledger_shell` | `Token`, the state's type, which only `install` makes; `Answer`; the interface's table; the ten methods and `install`; `transfer_at` with its contract, and its spec `Handled`, both moved from `../ledger_canister` as they stood. |
| `../ledger_canister` | The thread local, and one function for each method: it takes the state out, calls the shell's function, puts the state back and gives the answer. With no state it rejects with `the ledger is not initialized`. `icrc1_transfer` reads the `Message` from `host` first, and traps with `caller too long` if there is none. `install` stores the token only if the shell made one. |
| `../icrc1_ledger.rt` | The allocator, `collected`, which reads the argument's bytes from the host, `respond`, which answers the call with an `Answer`, and the thirteen exports: ten of one line, `canister_init`, which traps with `install`'s text, and the two upgrade hooks, unchanged. 185 lines with its comment, 443 after H0 and 677 before. |

A method in the shell is three parts, so that each can get its own contract:

- **A reader** decodes the argument with the interface's table and takes the fields out of the values, as they
  came: `read`, `read_one`, `read_none`, `account_parts`, `transfer_arg`, which gives a `TransferArg` of the seven
  fields, and `init_arg`, which gives an `InitArg` with the initial balances in a `Vec`.
- **An action** hands the fields to the core: `transfer_at`, `open` and `mint_initial`, and `token_of`, which
  opens the token and mints each initial balance in order. The queries call the core's reads.
- **A writer** makes the reply's value in a table of values of its own and encodes it: `text_reply`,
  `number_reply`, `account_reply`, `metadata_reply`, `standards_reply` and `transfer_reply`. Each gives the bytes or
  Candid's error.

Both crates are proved (the default) and `#![total]`, with no `unsafe`, no axiom of their own and no unproved
module. `transfer_at` keeps its contract. No other function has one yet: what the proof says of them is that each
ends and that none panics. The default tactic left one function open, `init_arg`, whose loop over the initial
balances is a `while`: its measure is `count - k` and its invariant `⊤`. `token_of`'s loop is a `for` over the
`Vec`, and took nothing. `proofs/` is 29 lines in the shell and 7 in `ledger_canister`.

`ledger_shell` now depends on `host`, for the `Message`, and `ledger_canister` on `ledger_shell` in place of the
core. `icrc1_ledger` names neither Candid nor the core any more. The twins follow: `ledger_canister.unproved` takes
`ledger_shell.unproved`, which takes `candid.unproved`, `host.unproved` and `ledger_core.unproved`.

### What a call can't reach answers otherwise (H1)

No answer changed that a call can get: the cases and the comparison below. These changed, and no call gets to any
of them if the decoder gives values of the types it was asked for, which its contracts don't say yet for a message
with its own table:

| Where | Before | Now |
|---|---|---|
| The decoder gives no node for the argument | the node `usize::MAX`, which no read finds: the two rejects of a subaccount below, and at the install a trap, `init: no token_name` | a reject, or a trap at the install, with `candid: a missing field or argument` |
| `icrc1_transfer`, `amount` can't be read | an amount of 0 | a reject, `icrc1_transfer: a malformed argument` |
| `icrc1_transfer`, `fee`, `memo` or `created_at_time` can't be read | as if left out | the same reject |
| `icrc1_transfer`, `from_subaccount` or `to` can't be read | a reject, `icrc1_transfer: a subaccount has to be 32 bytes` | the same reject as above |
| `icrc1_balance_of`, the account can't be read | a reject, `icrc1_balance_of: a subaccount has to be 32 bytes` | a reject, `icrc1_balance_of: a malformed argument` |
| The install, `decimals` or `transfer_fee` can't be read | 0 | a trap, `init: no decimals` or `init: no transfer_fee` |
| The install, `initial_balances` isn't a list | no balances | a trap, `init: no initial_balances` |
| A case's name isn't in the table | case 0 | Candid's error, `candid: a value of the wrong type`: a reject from a query, a trap from a transfer |
| `record_named` fails | the node `usize::MAX`, which the encoder then refuses | `record_named`'s own error, the same way |
| The reply to a transfer can't be made | a reject, though the transfer was carried out | a trap, which undoes it |

A subaccount that isn't 32 bytes still gives `a subaccount has to be 32 bytes`: that reject comes from the core,
which makes no key, and a call does get there. So a reject now comes before the state changes, always: the reads
and the two keys come first, and after the core has answered the shell replies or traps.

Three orders changed, and again no call sees it:

- A transfer reads the caller and the time, takes the state, and then decodes. Before, it decoded first. So with no
  state, or a caller of more than 29 bytes, that answer now comes before a decoder's error.
- `icrc1_balance_of` takes the state before it decodes, like the other queries did already.
- The install reads all the initial balances, then opens the token and mints them. Before, it read and minted each
  in turn. What a call can get comes from the opening and the mints, in the same order as before. The initial
  balances are all in memory at once for that time.

The install keeps nothing if it fails. Before, `open` stored the token and a failing mint left it there for the
trap to undo; now the token is a local until the last mint is done, and `InitError::NotReady` is gone.

### The tests bite (H1)

No new contract, so the cases are the check of what the functions compute. Five mistakes were planted in the new
code, one at a time, and the ledger's 167 lines of `../cases.txt` played on the ledger built without proofs, after
`wasm-opt`. With no mistake planted that module is the release module, and all 167 pass.

| Planted | Lines that fail |
|---|---|
| `transfer_arg` gives the two subaccounts swapped | 55 |
| `ledger_canister::icrc1_transfer` doesn't put the state back | 144 |
| `token_of` skips the first initial balance | 92 |
| `init_arg` reads `decimals` from `transfer_fee` | 2 |
| `icrc1_transfer` rejects where the core refused | 29 |

And two that total code must refuse: `init_arg`'s loop without `k += 1` (`loop-k-smaller`), and `count + 1` for
its bound (`overflow_add-count`).

The cases have no form for an install that is meant to fail, and take few malformed arguments to the ledger. So
204 more lines were played on the release module before H1 and on the one after it, and every answer compared:
eleven installs that fail (an initial balance for the minting account, a supply past 64 bits, subaccounts of 5 and
31 bytes, a field left out, a field of the wrong type, no bytes), five in odd forms that work, each query with ten
arguments from no bytes to extra arguments, 20 accounts to `icrc1_balance_of`, and 52 transfers: 21 carried out, 16
refused by the core, with every refusal but `NoIndexLeft`, and 15 rejected, among them numbers past 64 bits, memos
that aren't blobs, extra fields and arguments, the anonymous caller and a query. All 204 answers are the same, the
traps' texts too. The lines aren't in the tree.

### Same bytes (H1)

The ledger's modules are 426,951 bytes on the default path (427,008 before) and 440,531 on the plain path
(433,777), before `wasm-opt`; `icrc1_ledger.unproved_core`'s are the same files, compared with `cmp`. The release
module is 169,112 bytes (167,718).

### Numbers (H1)

Release, PocketIC 15.0.0, instructions per transfer: `ic0.performance_counter(0)` once the transfer has answered
and its values are dropped, kept by a scratch copy of each ledger and read by a query. The ledger has alice and 4
or 9,999 other accounts, whose owners are principals of two bytes; the middle one is the second or the 5,000th.
These aren't the accounts of the tables above, so the rows don't compare with those.

| | 5 accounts | 10,000 accounts |
|---|---|---|
| Before H1 | 253,516 / 255,079 / 255,590 / 255,590 / 255,079 | 261,123 / 259,794 / 260,479 / 260,479 / 259,794 |
| H1 | 254,538 / 256,101 / 256,612 / 256,612 / 256,101 | 262,177 / 260,848 / 261,533 / 261,533 / 260,848 |

| created_at_time, 5 accounts | 3 recorded: new / duplicate |
|---|---|
| Before H1 | 295,654 / 283,933 |
| H1 | 296,715 / 284,552 |

1,022 to 1,061 more per transfer, 0.4 percent, and 619 more for a duplicate. Not taken apart; what a transfer does
more is a second table of values for the reply, the seven fields in a struct, and an `Answer` handed up through
two functions.

The tables above this section read the counter at the end of `icrc1_transfer`, before its values were dropped.
Read that way, the ledger before H1 gives 251,627 / 253,190 / 253,701 / 253,701 / 253,190 at 5 accounts: 1,889
fewer than the whole transfer, which is what the drops cost. Since H1 the values are dropped inside the shell's
function, so the count can't leave them out.

On the tip of H1: `bazel build //tools/wasm/canisters/...` passes (it proves `ledger_shell` and `ledger_canister`),
`bazel test //tools/wasm/...` 305 pass, `tests/check.sh` 392 ok, `canisters/check.sh` 1983 ok, DFINITY's suite 8/8
on the release module. No line of `../cases.txt` changed.

### What stays outside (H1)

- `../icrc1_ledger.rt`, 115 lines under its comment: that `collected` gives the argument's bytes, that `respond`
  answers with what it was given, and that each export calls its method's function.
- `../ic0.rt`: the imports, and the five helpers that the file calls.
- The thread local: no contract says that the state put back is the state taken next time. (It is said since
  "The state, handed to the proved functions (after H7)" below.)
- What the shell's functions compute, but for `transfer_at`: no contract yet, so it is read and tested.

## The state and the actions (H2)

The shell's functions get their first contracts: what an install makes, what a transfer does to the state, and
which text or number a query's reply carries. Nothing of the code changes, so the modules are the bytes of H1.
The definitions are in `../ledger_shell/specs/Lib.antt`. The shell's types have no `Model`: a contract sees a
`Token`, a `TransferArg`, an `InitArg` and a `Holding` as the records of their fields.

**An install.** `install` ensures `specs.Made token` of a token that it gives:

```antt
Made token = (arg : InitArg) × Installed arg arg.holdings token
Installed arg done token = (opened : Token) × Opened arg opened × MintedAll opened token done
MintedAll old new [] = new ≡ old
MintedAll old new (first ∷ rest) = (between : Token) × Minted old between first × MintedAll between new rest
Minted old new holding =
    (index : ℕ) × Handled old.core new.core (initial old holding) 0 (Some (Ok index)) × Kept old new
```

`Opened arg opened` says that the token has the argument's name, symbol, decimals and minting account, and that its
ledger has no balances and no transactions, under the argument's fee and the key of its minting account.
`initial old holding` is the core's `request_of` from the minting account as it came, to the holding's account, of
its amount, with no fee, no memo and no time. So each initial balance is a request that the core carried out at
time 0, in the argument's order, and nothing else made the token. `Kept` says that the name, the symbol, the
decimals and the minting account as it came stay. `token_of`, which `install` calls with the fields that were read,
ensures `Installed arg arg.holdings token` for that `arg`, and of a failure `specs.Unmade arg`: the minting account
has no key, or after some of the initial balances the next one has an account without a key or is refused by the
core. `open` and `mint_initial` have the two halves.

**A transfer.** `icrc1_transfer` ensures two clauses:

```rattle
ensures rejected { (text : _) → result ≡ types.Reject text → token.new ≡ token.old }
ensures replied {
    (bytes : _) → result ≡ types.Reply bytes → specs.Answered token.old token.new message.caller message.time
}
```

```antt
Answered old new caller now =
    (arg : TransferArg) × (outcome : Result ℕ Refused)
    × Handled old.core new.core (request caller arg) now (Some outcome) × Kept old new
```

`request caller arg` is the core's `request_of` with the caller and the argument's seven fields, so its `from` is
the key of the caller's own account. Whatever bytes arrive, a reply means that the core answered one request of
the message's caller at the message's time, by its own contract `Transferred`, and a reject means that nothing
changed. No clause speaks of a trap: the token that the function leaves then is not kept.

**A query.** `icrc1_name` and `icrc1_symbol` ensure `specs.TextReply` of the token's name and symbol, and
`icrc1_decimals`, `icrc1_fee` and `icrc1_total_supply` ensure `specs.NumberReply` of the decimals as a `nat8` and
of the core's fee and supply as a `nat`. `icrc1_balance_of` ensures `specs.BalanceReply`: a `NumberReply` of the
core's balance of the key of some account. Every query also ensures that its answer is never a trap.

```antt
NumberReply ty number bytes =
    (types : Types) × (values : Values) × (node : ℕ) × (node_at values node ≡ Some (nat_value number))
    × Message types ty values node bytes
Message types ty values node bytes =
    (header value : List ℕ) × (cost : ℕ) × (header_bytes types [ ty ] ≡ Some header)
    × (args_from types [ ty ] values [ node ] 0 1 ≡ Some (value, cost)) × (bytes ≡ header ++ value)
```

`header_bytes` and `args_from` are Candid's, from the encoder's contract. So the reply is, by Candid's own account
of a message, the message of a value that is this number, under some table of types. It isn't the bytes yet: the
table is the interface's once `interface` has a contract (H3), and that a receiver reads this number from the
bytes is the round trip's to say (H7). `TextReply` is the same with a text node and the bytes that it points at.

### What the contracts don't say (H2)

- **Which argument.** `Made` and `Answered` hold for some argument. That the fields are those of the message is the
  readers' part (H4). Until then a reader that swaps the two subaccounts passes the prover, and the cases catch
  it (55 lines at H1).
- **The other replies.** `icrc1_minting_account`, `icrc1_metadata` and `icrc1_supported_standards` only never
  trap, and a transfer's reply has no statement at all. Their values are records and variants, whose builders'
  contracts wait for Candid (C3 and C6 in "What the scoping found"). A changed address in the standards' reply
  passes the prover. (Since H5 they have their statements: "The writers".)
- **That there is an answer.** No clause says when a call gets a reply and when a reject. A query that always
  rejected would keep its contract.
- **Why an install fails**, beyond `token_of`: `install` says nothing of its error.

### The proofs bite (H2)

The default tactic takes every goal but four, which `../ledger_shell/proofs/Lib.antt` answers by hand: the step
and the end of `token_of`'s loop over the initial balances, with the lemma `minted-snoc` (one more minted, after
those that are), and the two writers `number_reply` and `text_reply`, which name the table of values and the node.
The writers use Candid's lemma `piece-end`: a copy of it at first, and the lemma itself since Candid's merge (see
"After Candid's merge"). The loop's invariant is that some list of initial balances, which with those left is the
argument's, is installed. `proofs/` is 123 lines (29 at H1; 133 with the copy) and `specs/` 137 (15).

Twelve mistakes were planted, one at a time. The prover refuses each, at the goal named:

| Planted | Refused at |
|---|---|
| `icrc1_fee` answers the supply | `icrc1_fee`, `returns-clause-replied` |
| `transfer_at` hands the core time 0 for the message's time | `transfer_at`, `returns` |
| `token_of` skips the first initial balance | `token_of`: the answer to the loop's step no longer fits |
| `icrc1_transfer` rejects where the reply can't be made, after the core answered | `icrc1_transfer`, `returns-clause-rejected` |
| `icrc1_transfer` replies where the request has no key | `icrc1_transfer`, `returns-else-outcome-clause-replied` |
| `mint_initial` hands the core time 1 | `mint_initial`, `returns-clause-minted` and `-refused` |
| `mint_initial` asks from the holder's own account | the same two |
| `open` takes the fee from the decimals | `open`, `returns-clause-some` |
| `icrc1_balance_of` answers the supply | `icrc1_balance_of`, `returns-clause-replied` |
| `icrc1_name` answers the symbol | `icrc1_name`, `returns-clause-replied` |
| `icrc1_decimals` answers as a `nat` | `icrc1_decimals`, `returns-clause-replied` |
| `answer` traps on an error | `answer`, `returns-clause-never_traps` |

The first three are the ones that the plan named for this step. Two more were planted that these contracts are
not to catch, and both pass the prover: the two subaccounts swapped in `transfer_arg`, and another address in
`standards_reply`.

### Same bytes (H2)

The ledger's modules are the files of H1: 426,951 bytes on the default path and 440,531 on the plain path, the same
as `icrc1_ledger.unproved_core`'s, and the release module is the same 169,112 bytes, all compared with `cmp`. So no
number of "Numbers (H1)" moves.

On the tip of H2: `bazel build //tools/wasm/canisters/...` passes, `bazel test //tools/wasm/...` 305 pass,
`tests/check.sh` 392 ok, `canisters/check.sh` 1983 ok, DFINITY's suite 8/8 on the release module. No
line of `../cases.txt` changed.

## After Candid's merge

The ledger branch took `wasm-backend` in, and this branch took the ledger branch. No file of the ledger differs
between the two sides of either merge, and no line of the ledger's cases changed.

The merge brings the contracts of `../candid` that the next steps wait for: the order of the fields that
`Types::record` and `variant` give, the nodes that the builders of `Values` and `record_named` add, and contracts
on `position`, `Values::new` and `Error::text`. Candid's lemmas are now in `../candid/lemmas/`, which the proofs of
another crate can import, so `../ledger_shell/proofs/Lib.antt` takes `piece-end` from there and its copy is gone.

The ledger's modules contain the Candid crate, whose decoder now reads and skips the types it has no value for, so
their bytes change with it:

| | H1 and H2 | After the merge |
|---|---|---|
| Default path, before `wasm-opt` | 426,951 | 439,713 |
| Plain path, before `wasm-opt` | 440,531 | 447,278 |
| Release | 169,112 | 176,664 |

`icrc1_ledger.unproved_core`'s modules are the same files. So are those built from the ledger branch's own
`../ledger_shell` and `../icrc1_ledger.rt`, which are H1's, without H2's contracts. All are compared with `cmp`.

Instructions per transfer, measured as in "Numbers (H1)":

| | 5 accounts | 10,000 accounts |
|---|---|---|
| H1 and H2 | 254,538 / 256,101 / 256,612 / 256,612 / 256,101 | 262,177 / 260,848 / 261,533 / 261,533 / 260,848 |
| After the merge | 255,649 / 257,212 / 257,724 / 257,724 / 257,212 | 263,288 / 261,959 / 262,645 / 262,645 / 261,959 |

| created_at_time, 5 accounts | 3 recorded: new / duplicate |
|---|---|
| H1 and H2 | 296,715 / 284,552 |
| After the merge | 298,662 / 286,528 |

1,111 or 1,112 more for a transfer that names only the receiver and the amount, 0.4 percent. With a
`created_at_time` and a memo it is 1,945 to 1,947 more, 0.7 percent, and 1,976 more for a duplicate. Not taken
apart.

On this tip: `bazel build //tools/wasm/canisters/...` passes, `bazel test //tools/wasm/...` 305 pass,
`tests/check.sh` 397 ok, `canisters/check.sh` 2340 ok, DFINITY's suite 8/8 on the release module. The five more
lines of `tests/check.sh` and the 357 more of `canisters/check.sh` are the backend's, the upgrades' and Candid's.

## The interface's table (H3)

`interface` builds the table of types that every method decodes and encodes with: 23 entries and 41 fields, by 23
calls of Candid's builders. Since H3 the specs write that table out, and `interface` is proved to give it:

```rattle
fn interface() -> Built
    ensures { result ≡ specs.built }
```

`specs.built` is the table, `specs.interface`, and the type of each entry that a method names, such as
`account_type`, which is the entry 2. The table is a closed term. Its entries are a list of 23, each with its number
beside it. Its fields are those of each record and the cases of each variant as `../icrc1_ledger.did` writes them
(`account_fields`, `transfer_arg_fields`, `error_cases` and twelve more), each list in the order of its ids by
Candid's `sorted`, one list after the other. A name is its bytes (`name_owner`), and a field's id is Candid's
`hash_of` of them; the two records without names have their fields `placed` at 0 and 1.

Nothing in the table is a variable, so what a proof needs of it, it computes. `interface-tabled` in
`../ledger_shell/proofs/Interface.antt` is `refl`: the table is one that a message can carry (`Tabled`: each record's
and variant's fields follow those before, their ids rise and fit 32 bits, and no field is left over). The ten lemmas
of Candid's `proofs/Ledger.antt`, a file that is not in this tree, that each record's names hash to different ids,
aren't needed for it.

That the specs' table is the one of `../icrc1_ledger.did` is read, not proved: the file is text. The lists stand
in the file's order, with its lines as their comments.

The six replies of H2 now name their table. `text_reply` and `number_reply` say that the message is under the table
of the `Built` they were given, and each query says it of `specs.interface`:

```rattle
pub fn icrc1_name(token: &Token, argument: Vec<u8>) -> Answer
    ensures replied {
        (bytes : _) → result ≡ types.Reply bytes → specs.TextReply specs.interface token.now.name bytes
    }
```

So of "a message of this text, under some table" (H2) the table is settled, and what a receiver reads is left
(H7).
The rest of "What the contracts don't say (H2)" stands as it is.

### What it needed from Candid (H3)

Since Candid's merge `Types::record` and `variant` say which fields they add, `sorted` of those given, after
the fields there were (C3 in "What the scoping found"), and `position` has a contract (C4). `types-ext`, that two
tables with the same entries and fields are the same, is from Candid's `lemmas/`. Nothing new is asked of Candid.

### The proofs bite (H3)

The tactic doesn't take `interface`'s goal. `interface-returns` in `../ledger_shell/proofs/Lib.antt` answers it in
96 lines, a step for each builder's call. Two lemmas of `proofs/Interface.antt` carry a step: `plain` for `blob`,
`opt` and `vec`, and `fielded` for `record` and `variant`. Between the steps stands that the table so far is the
interface's first `k` entries and first `n` fields (`Upto`); each step's side conditions are closed, so they are
`refl`. With the table named, the tactic takes the six queries' goals itself. `specs/` is 405 lines (137 at H2) and
`proofs/` 292 (123).

Each of these, planted in `interface`, is refused by the prover (`bazel run …:ledger_shell.dev` exits with 1):

| Planted | Refused at |
|---|---|
| `fee : opt nat64`: `field(b"fee", maybe_nat64)` | the fields of `TransferArg` |
| Two names swapped: `to` on the subaccount and `from_subaccount` on the account | the fields of `TransferArg` |
| `position(1, account)` in an initial balance | that record's first field |
| `Blob : text` in `Value` | the cases of `Value` |
| `bad_fee` and `bad_burn` swapped in `Built` | the last step, `result ≡ specs.built` |

The first three are the plan's. A sixth isn't a mistake: `Account`'s two fields given in the other order make the
same table. The answer as written refuses that too, since it names the fields in the code's order; the contract
still holds there, and the answer would have to be written again.

### Same bytes (H3)

H3 is contracts, specs and proofs, and no code. The ledger's modules are the files of "After Candid's merge":
439,713 bytes on the default path and 447,278 on the plain path, the same as `icrc1_ledger.unproved_core`'s, and
the release module is the same 176,664 bytes, all compared with `cmp`.

On the tip of H3: `bazel build //tools/wasm/canisters/...` passes, `bazel test //tools/wasm/...` 305 pass,
`tests/check.sh` 397 ok, `canisters/check.sh` 2340 ok, DFINITY's suite 8/8 on the release module. No
line of `../cases.txt` changed.

## The readers (H4)

A method that takes an argument decodes it into a `Values` and then takes the fields out of it: `account_parts`,
`transfer_arg` and `init_arg`, with five small helpers. Since H4 the specs say what each of them reads, and each is
proved to read exactly that.

The specs read the same `Values`, with Candid's own specs of its getters (`item_of`, `opt_of`, `bytes_of`,
`nat_of`, `count_of`) and nothing of the table but H3's lists of fields:

- `field_of fields name values node` is the item of the record value at `node` that stands at the name's place
  among `fields` in the order of their ids. The place is computed: `place_from (hash_of name) (sorted fields) 0`.
- `account_of values node` is the owner's bytes and the subaccount's, if there is one: `owner` and `subaccount` of
  `account_fields`.
- `transfer_arg_of values node` is the seven fields of a `TransferArg`, each from the field of that name of
  `transfer_arg_fields`, the account of `to` by `account_of`.
- `init_arg_of values node` is the fields of an `InitArgs`, and its initial balances by `holdings_from`: `count`
  of them, the item `k` of the list for each `k`, an account at its place 0 and an amount at 1, in their order.

Each is `None` where a field can't be read, and the readers' contracts are equations with them:

```rattle
fn account_parts<'v>(types: &Types, account_type: Type, values: &'v Values, node: usize) -> Option<(…)>
    ensures {
        types.now ≡ specs.interface → account_type ≡ specs.account_type
          → specs.account_seen (λ it. it.now) result ≡ specs.account_of values.now node
    }

fn transfer_arg(built: &Built, values: &Values, node: usize) -> Option<TransferArg>
    ensures { built.now ≡ specs.built → result ≡ specs.transfer_arg_of values.now node }

fn init_arg(built: &Built, values: &Values, node: usize) -> Result<InitArg, &'static [u8]>
    ensures reads {
        (arg : _) → built.now ≡ specs.built → result ≡ Ok arg → specs.init_arg_of values.now node ≡ Some arg
    }
    ensures refuses {
        (text : _) → built.now ≡ specs.built → result ≡ Err text → specs.init_arg_of values.now node ≡ None
    }
```

So a reader gives an argument exactly when the spec does, and then the same one: no field is taken from another
field's place, none is dropped or defaulted, and a value that the spec reads isn't refused. The hypothesis, that
the table is the interface's, is what `interface` ensures (H3), so every caller has it.

The three methods with an argument carry that on. `Answered`, `Made` and `BalanceReply` (H2, H3) said "some
argument" and "some account". They now say which: there are values and a node at which the spec reads the
argument that the method worked with.

```
Answered old new caller now =
    (values : Values) × (node : ℕ) × (arg : TransferArg) × (outcome : Result ℕ Refused)
    × (transfer_arg_of values node ≡ Some arg)
    × Handled old.core new.core (request caller arg) now (Some outcome) × Kept old new
```

`Made` has `init_arg_of values node ≡ Some arg` in the same way, and `BalanceReply` has
`account_of values node ≡ Some (owner, subaccount)`.

### What the contracts don't say (H4)

- **That the values are the argument's.** The values are those that `read_one` filled from the argument's bytes,
  and the node is the one it gave, but `read_one` has no contract, as Candid's `Decoder::new` and `arguments` have
  none for a caller yet. So "there are values" is all that a method's contract says of them, and a mistake in the
  decoding step passes: `icrc1_transfer` decoding its argument as an `Account` is planted below, and the prover
  takes it. That link is H6's, with what the next section asks of Candid. (Since H6 it is refused: "The
  argument's bytes".)
- **Which text a reject has.** `init_arg`'s `refuses` says that the spec reads nothing, not which of the eight
  texts comes.
- **That the specs' lists are the `.did` file's.** As at H3, that is read, not proved.
- The other replies (H5) and the rest of "What the contracts don't say (H2)" stand as they are.

### For the Candid session: the clause that the shell wants of `Decoder::new` and `arguments` (H4)

The shell decodes in one place, `read`: `Decoder::new(argument)?`, then `decoder.arguments(types, expected,
values)`. The table is `specs.interface`, `expected` is `[]` or one type of the table (`account_type`,
`transfer_arg_type`, `init_type`), and `values` is fresh from `Values::new()`.

**The clause.** In the names of `candid/specs/Message.antt` as it is on `wasm-backend-candid-reads` at 82b8e79af,
for the two calls together, with `bytes` the argument and `ns` the nodes:

```
result ≡ Ok ns  → (trees : Trees) × (received fuel bytes types.now expected.now ≡ Some trees)
                  × HoldsAll values.new ns trees
result ≡ Err e  → (received fuel bytes types.now expected.now ≡ None) ⊎ (limit e ≡ true)
```

for one `fuel` that the contract names, under no hypothesis but `Sound types.now` and what a closed table and a
closed list of expected types compute. The form that the Candid session reports for F7 is this one (`formed` of
`new`, `gives` of `arguments`, joined by `takes-received`); I have not seen its code, which isn't on GitHub.
Against what the readers need:

1. **It fits the readers as they are.** `Holds` puts a record's fields at their places in the expected type, by
   `item_of`; a number of any size at `Value.Nat`; a text's and a principal's bytes at `bytes_of`; an option at
   `Value.Absent` or `Value.Present`; a list's length at `count_of`. Those are the getters' specs that
   `transfer_arg_of`, `init_arg_of` and `account_of` are written with, so a lemma for each record will go from
   `Holds values node tree` to "the spec reads the argument of this tree", with no change to H4's specs.
2. **One clause doesn't fit: a blob.** `Holds values node (Tree.Vec vs)` is one of two: a `Value.Blob` with the
   bytes `byte_items vs`, or a `Value.List`. The readers take a subaccount and a memo with `as_bytes`, which reads
   a `Value.Blob` and nothing of a `Value.List`. With "one of two" the shell can show that what it read was sent,
   and can't show that a subaccount or a memo that was sent is read. Wanted: where the expected type's shape is
   `Shape.Vec «Type».Nat8`, as `Types::blob` makes it, `Ok` gives the first of the two. The decoder's code does
   that (`inner == Type::Nat8 && (have == Type::Nat8 || count == 0)`), and I believe that with a count above 0
   nothing else fits a `nat8`; that is Candid's to state.

   The Candid session's answer suits. A `Tree.Vec` doesn't say which type was expected, so `Holds` of it can't
   say this. Instead `fit` gives a tree of its own, `Tree.Blob p`, where a `vec nat8` is expected; `Holds` of it
   is a `Value.Blob` node with the bytes `p`, and `Holds` of a `Tree.Vec` is a `Value.List` node only. H4's specs
   don't change by that: they name no tree, only `Values` and the getters' specs, and take a blob's bytes by
   `bytes_of`. What it changes is H6's lemma from `Holds` to what the spec reads, which wasn't written then and
   gets shorter (since H6 it is `../ledger_shell/proofs/Held.antt`). Two things for it to keep. "Expected" goes by
   the type's shape: the ledger's blob is the table's
   entry 0 and its `opt blob` the entry 1, not primitives. And `Holds` of `Tree.Blob p` has
   `bytes_of values (node_at values node) ≡ Some p` among its parts, as that of `Tree.Text` has. A second
   predicate beside `HoldsAll`, over the expected type, isn't needed.
3. **The hypotheses have to compute for the ledger's table.** `Sound specs.interface` by `tabled-sound T refl
   (closes-closed T refl)`, as reported, is the right form: H3's `interface-tabled` is `refl` already. Not tried
   at H4, as `closes` wasn't on GitHub; tried since, see "A trial with Candid's F7". For it to work from another
   crate, `closes`, `Closed`, `Sound` and `KnownTypes` have to be `abbrev`, or come with the lemma that a user
   needs, since a plain definition doesn't unfold for its users; and the lemmas have to be in `lemmas/`, which is
   all of `candid/` that another crate can import (see "What it needed from Candid (H4)").
4. **`KnownTypes types expected`** is new to me. For `[]` and for one type of a closed table it should be `refl`
   or one line; if it isn't, that is a second lemma to ask for.
5. **`at ≤ length input`** has to follow from what `Decoder::new` ensures of its result, with no fact about the
   decoder's fields from the caller: the shell never looks inside a `Decoder`.
6. **`values.old`.** A clause that asks for an empty `values.old` is enough for the shell. If `HoldsAll` is of
   `values.new` whatever `values.old` held, it is enough too.
7. **Limits.** `Err e` with `limit e ≡ true` says nothing of the message, so a decoder that always gave `TooMany`
   would keep the contract, as the report says. The shell rejects on every `Err`, so what it can claim then is
   "refused by Candid's rules, or at a limit of the decoder", and no more. That is enough for H6.

**`Sound` for the ledger's table, by computing.** On GitHub (`wasm-backend-candid-decode` at d4d9d5368) `Sound
types` is `WellFormed types`. What holds today in the ledger branch:

- `Tabled specs.interface` is `refl` (`interface-tabled`, H3): `laid` computes over the 23 entries and 41 fields.
- `rising specs.interface first 0 0 count ≡ true` is `refl` for the two records that H4 needs it for,
  `TransferArg` and `InitArgs`; the prover's trial of the whole crate takes a few seconds with them.
- `WellFormed specs.interface` itself I haven't proved. It follows from `Tabled` by Candid's `laid-readable` and
  `readable-wf`; the first is in `candid/proofs/Table.antt`, which the shell can't import.

So for `Sound` as it is on GitHub: yes, once `laid-readable` or a lemma `Tabled T → WellFormed T` is in
`lemmas/`. For `Sound` with `Closed`: the same should hold, as `closes` is a test over the same closed lists. It
was not tried at H4. It is tried since, and holds: see "A trial with Candid's F7".

### What it needed from Candid (H4)

The getters' contracts as they are since Candid's merge are enough: `field`, `item`, `count`, `as_nat`,
`as_bytes` and `as_opt`. Nothing new is asked of them.

One lemma had to be written again. `Values::field` asks that the record's ids rise (`Increasing`), and for a
closed table that comes from Candid's test `rising` by `rising-sound`. That lemma is in `candid/proofs/Table.antt`;
a crate that uses `candid` can import `candid/lemmas/` and not `candid/proofs/` (the import is refused: "module
`Rattle.candid.crate`: not found"). `proofs/Readers.antt` has the part that the readers need, 61 lines, as
`rising-increasing`. Asked of Candid: `rising-sound` and `laid-readable` in `lemmas/`, or a lemma from `Sound T`
to `WellFormed T` there; then those 61 lines go.

The Candid session reports that F7 moves both to `lemmas/Table.antt`. `rising-increasing` is the second part of
`rising-sound`, with the same hypothesis, so it becomes one line when F7 is in the ledger branch; the trial with
F7 below has that line. No other lemma was copied.

### The proofs bite (H4)

The tactic takes the five helpers, `account_parts`, and the three methods' new claims by itself. It leaves 10 of
`transfer_arg`'s goals and 15 of `init_arg`'s, one for each place where they return and one for the loop. Each
answer in `../ledger_shell/proofs/Lib.antt` lists what the calls made so far ensure, each with the place that the
table gives its field (`transfer-places` and `init-places` of `proofs/Readers.antt`, closed, so `refl`), and
`grind` does the spec's steps. `init_arg`'s loop has an invariant, `specs.ReadSoFar`: what is left to read, after
the balances read so far, makes the whole list. Three lemmas carry it: `read-step`, `read-stop` and `read-end`.

`specs/` is 560 lines (405 at H3) and `proofs/` 760 (292): 258 more in the answers and 209 in `Readers.antt`.
The plan put 60 to 150 proof lines on this step.

Each of these, planted, is refused by the prover (`bazel run …:ledger_shell.dev` exits with 1), and the last is
taken:

| Planted | In | Outcome |
|---|---|---|
| `fee` read from the field `amount` | `transfer_arg` | refused |
| The two subaccounts swapped in the `TransferArg` | `transfer_arg` | refused |
| `created_at_time: None` | `transfer_arg` | refused |
| `owner` read from the field `subaccount` | `account_parts` | refused |
| The subaccount dropped: `None` | `account_parts` | refused |
| An `opt nat` that is there read as `null` | `opt_nat` | refused |
| The account from an initial balance's item 1, the amount from 0 | `init_arg` | refused |
| `decimals` read from the field `transfer_fee` | `init_arg` | refused |
| The last initial balance not read: `while k + 1 < count` | `init_arg` | refused |
| `minter_subaccount: None` | `init_arg` | refused |
| The two subaccounts swapped on the way to the core | `icrc1_transfer` | refused |
| `None` for the fee on the way to the core | `icrc1_transfer` | refused |
| `None` for `created_at_time` on the way to the core | `icrc1_transfer` | refused |
| The key made without the subaccount | `icrc1_balance_of` | refused |
| The argument decoded as an `Account` | `icrc1_transfer` | **taken**: the decoding step has no contract |

The first three are the plan's. The second passed the prover at H2, where the argument was "some argument". A
`grind` answer's refusal comes as "prove a part of the goal as a lemma of its own" and not as values that break
the goal; the same answers pass on the code as it is.

### Same bytes (H4)

H4 is contracts, specs and proofs, and no code. The ledger's modules are the files of "After Candid's merge":
439,713 bytes on the default path and 447,278 on the plain path, the same as `icrc1_ledger.unproved_core`'s, and
the release module is the same 176,664 bytes, all compared with `cmp`.

On the tip of H4: `bazel build //tools/wasm/canisters/...` passes, `bazel test //tools/wasm/...` 305 pass,
`tests/check.sh` 397 ok, `canisters/check.sh` 2340 ok, DFINITY's suite 8/8 on the release module. No
line of `../cases.txt` changed.

### A trial with Candid's F7 (after H4)

F7 is Candid's step that gives `Decoder::new` and `arguments` a contract for any message. It is on GitHub as
`wasm-backend-candid-arguments` at 80c6a59d5 and in no branch of the ledger's. For this trial `candid/` as it is
there was put into a copy of H4's tree, and the contracts and proofs below were written in the shell. None of it
is kept: the branch has neither F7 nor the trial's lines, and H6 writes them again when F7 has reached the ledger
branch.

What was run there, and what came of it:

- **The shell as it is at H4** passes the prover's trial and its proof build against F7's `candid/`, with no
  line changed. Candid's own proof build passes there too.
- **`Sound specs.interface` holds by computing**: `tabled-sound interface refl (closes-closed interface refl)`.
  Both `Tabled interface` and `closes interface ≡ true` are `refl`. With `false` for `true` the prover refuses.
- **The lemma written again at H4 imports.** `rising-increasing` is `(rising-sound types first count h).1`, with
  `rising-sound` from `Rattle.candid.specs.Lemmas.Table`. The 61 lines go.
- **`KnownTypes`** for the lists that the shell expects takes two lemmas of five lines, and for each type its
  shape with `refl`:

  ```
  one-known : (T : Types) (ty : «Type») → Known T ty → KnownTypes T (ty ∷ [])
  none-known : (T : Types) → KnownTypes T []
  transfer-known = one-known interface transfer_arg_type (Shape.Record 2 6, refl)
  ```

- **The decoding step gets its contract.** With `CanRead types expected` for `Sound types × KnownTypes types
  expected`:

  ```
  fn read(types: &Types, expected: &[Type], argument: Vec<u8>, values: &mut Values) -> Result<Vec<usize>, Error>
      ensures means {
          (fuel : ℕ) → 65 < fuel → specs.CanRead types.now expected.now
            → Takes result (received fuel argument types.now expected.now) values.new
      }
  ```

  The tactic takes the path where `Decoder::new` fails. The other is nine lines: `means` of `Decoder::new` gives
  the header that the bytes read as and `at ≤ length input`, `formed` gives `WellFormed` of the message's table,
  `gives` of `arguments` the rest, and `takes-received` joins them.
- **So does the reader of one argument**, by the default tactic alone:

  ```
  result ≡ Ok n   → (w : Tree) × (received fuel argument types.now (ty ∷ []) ≡ Some (Trees.More w Trees.End))
                    × Holds values.new n w
  result ≡ Err e  → (received fuel argument types.now (ty ∷ []) ≡ None) ⊎ (limit e ≡ true)
  ```

  With one expected type there is one tree, which the prover sees by computing, so one node. The arm
  `None => Err(Error::Missing)` of `read_one` can't be reached under this contract.
- **Mistakes planted in `read_one`**: another node than the one that came is refused, and so is a decoding as
  `nat` where `ty` is meant. A changed `None` arm passes, as nothing reaches it.

Not tried: `read_none`, where no type is expected; the step from `Holds values node w` to what H4's specs read,
which is H6's and waits for the blob (below); the five checks, as no code changed and nothing is kept.

**For the Candid session.** Of the seven points under "the clause that the shell wants", F7 meets all but the
second:

- 3, the hypotheses compute from another crate: yes, as above.
- 4, `KnownTypes`: five lines in the shell. A lemma in `lemmas/` from a test that computes, as `closes-closed` is
  for `Closed`, would save them; it is not needed.
- 5, `at ≤ length input`: comes with `means` of `Decoder::new`, and the shell names no field of a `Decoder` but
  through that clause.
- 6, `values.old`: `gives` asks nothing of it.
- 7, the limits: as said there.
- 2, the blob, is open, and the answer under that point stands: a tree of its own, `Tree.Blob p`, suits.

One thing more, not asked for: that a message gives as many trees as types are expected,
`received fuel bs T expected ≡ Some ws → size ws ≡ length expected`. It holds (45 lines in the trial, by the
clauses of `fit_args`) and the shell doesn't need it, since for a closed list of one type the prover computes it.
A caller with a list that isn't closed would.

## The writers (H5)

The four replies that had no statement have one: the minting account, the metadata, the standards, and a
transfer's. Each is said the way the readers' side will be said at H6, with the trees of Candid's
`candid/specs/Message.antt`: a reply is a Candid message, under the interface's table, of a value that holds the
reply's tree.

```
Reply types ty tree bytes =
    (values : Values) × (node : ℕ) × Holds values node tree × Message types ty values node bytes
```

`Message` is H2's (the encoder's own account of a message of one value), and `Holds` is Candid's: the node is the
value that a receiver gets as this tree. The trees are in the shell's specs, under "The value of a reply":

- `account_tree owner sub` is the record of `owner`, a principal, and `subaccount`, which is absent when `sub` is all
  zeros (`all_zero`) and the blob of `sub` otherwise. `minter_tree key` is that of the account of the key
  (`ledger_core`'s `account_of`), present.
- `metadata_tree name symbol decimals fee` is the list of four pairs, in this order: `icrc1:name` and
  `icrc1:symbol` with the case `Text` of `Value`, `icrc1:decimals` and `icrc1:fee` with the case `Nat`.
- `standards_tree` is the list of the one record of the name `ICRC-1` and its address.
- `outcome_tree` is the case `Ok` of the result with the index, or the case `Err` with `error_tree refused`: the
  case of `TransferError` for each of the core's ten refusals. Six have a case of their own, with a record of one
  number (`TooOld` with `null`); four are `GenericError` with the codes 1 to 4 and a text each.

A record is written by its fields' names and a variant by its case's name: `record_tree` puts the fields in the
order of their ids, and `case_at` is the name's place in the variant's sorted cases, both computed from the names
and the lists of "The interface's table" (H3). So no place or case number is written by hand in a tree. They
compute to: `Ok` 0, `Err` 1; `Nat` 1, `Text` 3; `GenericError` 0, `TemporarilyUnavailable` 1, `BadBurn` 2,
`Duplicate` 3, `BadFee` 4, `CreatedInFuture` 5, `TooOld` 6, `InsufficientFunds` 7.

The contracts:

| Function | Ensures |
|---|---|
| `icrc1_minting_account` | a reply is `Reply interface maybe_account_type (minter_tree token.core.book.rules.minter)` |
| `icrc1_metadata` | a reply is `Reply interface metadata_type (metadata_tree name symbol decimals fee)` of the token's |
| `icrc1_supported_standards` | a reply is `Reply interface standards_type standards_tree` |
| `icrc1_transfer` | `Answered` has one more part: the reply is `Reply interface result_type (outcome_tree outcome)`, of the same `outcome` that the core gave for the request |
| `account_reply`, `metadata_reply`, `standards_reply`, `transfer_reply` | the same of their arguments, where the table is the interface's (`built.now ≡ specs.built`) |
| `account_value`, `error_value` | where the table is the interface's, the node holds `account_tree owner sub`, `refusal_tree refusal`, and what the values held they still hold (`Wrote`) |
| `entry`, `error_case`, `one_field` | the same for any table in which the case is at the place `k` (`CaseAt`), or the record has the one field (`OneField`) |
| `refusal` | `refusal_tree result ≡ error_tree refused` |

`account_value`'s scan for a byte that isn't zero has its invariant: `zero` is `all_zero` of the bytes passed.

The proofs are `proofs/Writers.antt`, 454 lines of lemmas, and 354 more lines of answers in `proofs/Lib.antt`: 808,
where the plan said 400 to 800. Eleven goals have an answer; `refusal` and the three queries' `replied` clauses go
through on the tactic. The lemmas are of three kinds. One for each builder of `Values` says that the node it adds
holds its tree and that the values grow (`nat-holds`, `text-holds`, `principal-holds`, `blob-holds`, `absent-holds`,
`present-holds`, `variant-holds`, `record-step`, `list-step`, `null-holds`), each a few lines over Candid's
`node-last`, `piece-end`, `record-holds` and `list-holds`. `cased` joins `Types::case`, `ok_or` and `variant`. And
`record_named` needs its `Fills` for a record of one field and of two (`fills-one`, `fills-two`, `fills-swap` for
the entries the other way round), which gives the items in the fields' order (`named-one`, `named-two`).
`holds-grows` carries a node's tree over the steps that follow it.

### It stands on Candid's F7 and its blob (H5)

`Tree`, `Holds` and the lemmas `holds-grows`, `all-grow`, `record-holds` and `list-holds` are Candid's F7
(`wasm-backend-candid-arguments`, `80c6a59d5`), and `Tree.Blob` is the commit after it (`484a26b80`). Neither was
in the ledger branch when H5 was made: it was made on a local branch that carried the two by local merges, kept
off GitHub. Since `59452b3ba` the ledger branch has both. This branch merges that tip, without a conflict, and H5
is the same change on top of it; the two local merges are gone (see "On the ledger branch's new tip (H6)").

A subaccount is a blob, so its tree is `Tree.Blob sub`, which a `Blob` node holds by its bytes (`blob-holds`). H5
was first proved on F7 alone, where a received blob was a `Tree.Vec` of `Tree.Nat` that a `Blob` node could hold:
the change to `Tree.Blob` took two abbreviations and one lemma out of the shell, and changed no contract's text:
only the tree of a subaccount in `account_tree`.

### What the contracts don't say (H5)

- **That there is a reply.** Each contract is of the reply that comes. A writer that fails gives none: a query is
  then a reject and a transfer a trap, and both keep their contracts. `account_reply` made to fail always is planted
  below and passes. That each reply does come is the cases' (`../cases.txt`) and DFINITY's suite's.
- **What a receiver reads.** `Reply` says that the bytes are the encoder's for a value that holds the tree. That a
  decoder gets the tree back from them is Candid's round trip, and H7's to state for the ledger.
- **That the trees are the `.did` file's.** As at H3 and H4, the names and the lists are read against it. `case_at`
  gives 0 for a name that the list doesn't have; the eleven names used are in their lists, and the numbers above
  were computed by the prover.
- **Which account the minting account is.** The reply is of the key in the ledger's rules. That this key is the
  install's is `Made` (H2), and that a key gives back the account it was made of is the core's `account-of-key`;
  the two are not put together here. (They are since "Which account mints, in the invariant (after H7)" below.)
- **That the texts are the right ones.** The four texts of `GenericError`, the keys of the metadata and the
  standard's name and address are in the specs as their bytes. The prover holds the source to them (7 and 13
  below); that they are the texts that ICRC-1 and a reader want is read.
- **Which argument** (H4) stands: the decoding step is H6's (done there).

### What it needed from Candid (H5)

Nothing new to ask. The builders' contracts (C3, merged) and `record_named`'s `fills` and `Types::case`'s `named`
(C6, merged) are enough, with F7's `Holds` and its lemmas. Three things would shorten the shell, none needed:

- `Fills` for a list of entries that is given. The shell's two sections on `record_named`, for records of one and
  of two fields, are 240 lines. A lemma in `candid/lemmas/` from "the entries' ids are the fields' ids, each once"
  to `Fills`, and one from `Filled` to the items in the fields' order, would do it for any count.
- The builders' steps as lemmas (`nat-holds` and the others, 115 lines): "the node that `nat` adds holds
  `Tree.Nat n`, and the values grow" could be a clause of each builder, or a lemma beside `record-holds`.

### The proofs bite (H5)

26 mistakes were planted in `src/lib.rt`, one at a time, each run through the prover's trial and the source put
back (`cmp`). 25 are refused. The plan's four are the first four. All were run on the tree with `Tree.Blob`; the
first 25 also before it, on F7 alone, with the same outcome.

| # | Mistake | Refused at |
|---|---|---|
| 1 | `BadBurn` answered as `BadFee` | `refusal` |
| 2 | a transfer's `Ok` under the case `Err` | `transfer_reply` |
| 3 | the codes 2 and 3 of `GenericError` swapped | `refusal` |
| 4 | a subaccount of zeros sent as present | `account_value`, the loop's invariant at its start |
| 5 | `BadBurn`'s record under the case `BadFee` | `error_value` |
| 6 | the metadata's decimals from the fee | `metadata_reply` |
| 7 | the symbol under the key `icrc1:name` | `metadata_reply` |
| 8 | the metadata's last two entries swapped | `metadata_reply` |
| 9 | the standard's name and address swapped | `standards_reply` |
| 10 | the minting account not wrapped as present | `account_reply` |
| 11 | the minting account's owner and subaccount swapped at the method | `icrc1_minting_account` |
| 12 | the token's name and symbol swapped at the method | `icrc1_metadata` |
| 13 | another text for a memo that is too long | `refusal` |
| 14 | the index of `Ok` always 0 | `transfer_reply` |
| 15 | the reply of another outcome than the core's | `icrc1_transfer` |
| 16 | the owner from the subaccount's bytes | `account_value` |
| 17 | `Duplicate`'s index always 0 | `error_value` |
| 18 | `TooOld` under `TemporarilyUnavailable` | `error_value` |
| 19 | the scan looks for a byte that isn't 1 | `account_value`, the loop's step |
| 20 | the code and the text of `GenericError` swapped | `error_value` |
| 21 | the fee under the case `Int` | `metadata_reply` |
| 22 | an account's two fields swapped | `account_value` |
| 23 | the metadata's fee from the supply | `icrc1_metadata` |
| 24 | the minting account encoded as an `Account`, not an `opt Account` | `account_reply` |
| 25 | `account_reply` fails always | passes: out of scope, see above |
| 26 | a blob of no bytes for the subaccount | `account_value` |

Where the function has an answer, "refused" is that the answer no longer checks, with the two terms that differ
printed (for 10 and 26, a step of the code that the answer names is gone); where it goes through on the tactic, it
is the goal that the tactic leaves.

### Same bytes (H5)

Only contracts, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default
path and 447,278 on the plain path as at H4, before `wasm-opt`, and the same as `icrc1_ledger.unproved_core`'s; the
release module is the same 176,664 bytes; all compared with `cmp`. These are bytes of a tree that carries Candid's
two commits, so their contracts in Candid's `src/lib.rt` change no byte of the ledger either.

`NumberReply` (H2) is `Reply` of `Tree.Nat`, word for word once `Holds` is unfolded, and `TextReply` is `Reply` of
`Tree.Text` but for how it names the bytes. They are left as they are.

On the tip of H5 as it was made, which carried Candid's two commits: `bazel build //tools/wasm/canisters/...`
passes, `bazel test //tools/wasm/...` 305 pass (none re-run: no Bazel test depends on the shell or on Candid's
crate), `tests/check.sh` 397 ok, `canisters/check.sh` 2340 ok, DFINITY's suite 8/8 on the release module. No line
of `../cases.txt` changed.

## The argument's bytes (H6)

Until H6 a method's contract spoke of some `Values` that the decoder left. Nothing tied them to the argument's
bytes, and `icrc1_transfer` decoding its argument as an `Account` passed (H4). Since H6 no contract of an entry
point names a `Values`. Each says what the method does with the tree that a receiver of the method's type gets
from the argument's bytes by Candid's rules: `received` of Candid's `candid/specs/Message.antt` (F7).

Three steps make it.

**The decoding step.** `read`, `read_one` and `read_none` have a contract, `means`. It stands on `Decoder::new`'s
`means` and `formed` and on `arguments`' `gives`, which Candid's `takes-received` puts together:

- `read` (`specs.ReadAs`): the nodes that it gives hold, one by one, the trees that `received fuel argument types
  expected` gives. An error means that `received` gives nothing, or that the error is a limit of the decoder
  (`limit`: `Range`, `TooDeep`, `TooMany`, `Unsupported`).
- `read_one` (`specs.ReadOne`): for one expected type, the node holds the one tree.
- `read_none` (`specs.ReadNone`): for no expected type, `received` gives `Trees.End`. So the bytes are a Candid
  message, and what arguments it has are ones that a receiver of none may skip.

Each is under `specs.CanRead types expected`, which is Candid's `Sound types × KnownTypes types expected`. For the
interface's table the checker computes both, once for each of the four lists that a method expects (none, the
`Account`, the `TransferArg`, the `InitArgs`): `interface-sound` is Candid's `tabled-sound interface refl
(closes-closed interface refl)`, and `reads-none`, `reads-account`, `reads-transfer` and `reads-init` of
`proofs/Readers.antt` are a line each.

**The tree readers.** `account_in`, `transfer_arg_in`, `holding_in`, `holdings_in` and `init_arg_in` read a tree
as H4's `account_of`, `transfer_arg_of`, `holding_of`, `holdings_from` and `init_arg_of` read a `Values` at a
node, step for step: the same places among the fields, computed the same way, with `tree_item`, `tree_bytes`,
`tree_nat`, `opt_bytes_in` and `opt_nat_in` where H4 has Candid's getters. `proofs/Held.antt` proves each pair
equal where the node holds the tree: `Holds values n w → account_of values n ≡ account_in w`, and the same for the
other two. They are equalities, so they carry "reads nothing" as well as "reads this".

**The methods.** Each has `read_one`'s node, H4's contract of its reader, and the lemma of `Held.antt`.
`Received fuel argument ty w` is `received fuel argument interface (ty ∷ []) ≡ Some (Trees.More w Trees.End)`, and
`Accepted fuel argument` is `received fuel argument interface [] ≡ Some Trees.End`, with `interface` the table of
H3, a closed term.

| Method | A reply, or a token | A reject, or no token |
|---|---|---|
| `install` | `Made`: the bytes are received as a tree `w` of the `InitArgs`, `init_arg_in w` is an argument, and the token is that argument's, installed (H2). | `NotMade`: the decoder refused the bytes (`Undecoded`); or they are received as a `w` with `init_arg_in w ≡ None`; or as a `w` whose argument makes no token (`Unmade`, H2). |
| `icrc1_balance_of` | `BalanceReply`: the bytes are received as a `w` of the `Account`, `account_in w` is an owner and a subaccount, they have a key, and the reply is the number of that key's balance (H2). | `BalanceRejected`: `Undecoded`; or received as a `w` with `account_in w ≡ None`, and the text is "a malformed argument"; or the account of `w` has no key, and the text is "a subaccount has to be 32 bytes"; or received, and the text is an error's of Candid (`OfError`), which is the encoder's. |
| `icrc1_transfer` | `Answered`: the bytes are received as a `w` of the `TransferArg`, `transfer_arg_in w` is an argument, the core handled the request of the caller with it at the message's time (H2), and the reply is of the core's outcome (H5). | `TransferRejected` (clause `declined`): `Undecoded`; or received as a `w` with `transfer_arg_in w ≡ None`, and the text is "a malformed argument"; or the argument of `w` gives no request (`request caller arg ≡ None`: an account without a key), and the text is "a subaccount has to be 32 bytes". And the token is as it was (H2's `rejected`). |
| the eight queries without arguments | `accepted`: `Accepted`. The reply's value is as before (H2, H5). | `QueryRejected`: the decoder refused the bytes (`Unaccepted`); or `Accepted`, and the text is an error's of Candid, which is the encoder's. |

`Undecoded fuel argument ty text` is: `text` is the text of an error `e` of Candid's (`error_text e`, which
`Error::text` ensures), and `received fuel argument interface (ty ∷ [])` is `None` or `e` is a limit.
`Unaccepted` is the same for no expected type. So the statement of, say, a transfer's reply is in terms that the
specs write out: Candid's `received`, the interface's table, `transfer_arg_in`, the core's `Handled`, and H5's
`Reply`.

### The fuel (H6)

`received` takes a fuel, which bounds how deep it goes into a value, and every clause here is "for every `fuel`
above 65". The decoder's own bound on the depth is 64, and above 65 is what Candid's `gives` asks. The tree `w` is
under that quantifier: a clause gives a tree for each fuel, and doesn't say that it is the same tree for all. It
is the same, by Candid's `received-more` (what a fuel gives, any more fuel gives). But that lemma is in
`candid/proofs/`, which another crate can't import, so the shell can't use it to name one tree. A reader can take
each clause at one fuel, 66.

### What the contracts don't say (H6)

- **Anything past the decoder's limits.** An error `e` with `limit e ≡ true` says nothing of the bytes (H4's
  point 7). The shell rejects, and the contract then says only that the text is that error's. A `read_one` that
  fails with `TooMany` always is planted below (17) and passes. That the decoder does take what is within its
  limits is the cases' (`../cases.txt`), DFINITY's suite's and Candid's vectors' (`../vectors.sh`).
- **That `received` is Candid.** These contracts are as good as Candid's `received` is the standard's rules for a
  receiver. That is the Candid crate's to say (`../candid/NOTES.md`).
- **That the tree has the method's type.** Nothing here uses that a received tree has the shape of the expected
  type. The tree readers take the bytes of a text, a blob and a principal alike, as `Values::as_bytes` does, and
  the items of a record and of a vector alike. So nothing says that "a malformed argument" never comes for a tree
  that is received; only what it means when it comes.
- **One tree for all fuels** (above).
- **Which text an install's refusal has**, but for the decoder's. `NotMade` gives the reason, and ties the text
  only in `Undecoded`. H4's "Which text a reject has" stands for `init_arg`.
- **That a query's reply can be encoded.** `OfError` in `BalanceRejected` and `QueryRejected` is the encoder's
  error. Nothing here says that it never comes; that is the budget, with H7 (which has it for the replies of one
  number or one text).
- **A transfer's trap** has no contract, as before: the Internet Computer undoes what the message changed.
- **What a receiver reads from a reply** (H5) stands, and is H7's (done there for the same six replies).

### What it needed from Candid (H6)

Nothing new. F7 as it is merged was enough: the two clauses of `Decoder::new`, `arguments`' `gives`,
`takes-received`, `tabled-sound` and `closes-closed`, `Holds` and `tree_at`. And `candid/lemmas/Table.antt`, which
the merge moved out of `candid/proofs/`, has `rising-sound`: the shell's own copy of that group of lemmas (H3, 61
lines of `proofs/Readers.antt`) is gone, and `rising-increasing` is one line on it.

One thing would make the statements tidier, and isn't needed: `received-more` in `candid/lemmas/`, so that a
clause can name one tree for all fuels.

### The proofs bite (H6)

21 mistakes were planted in `src/lib.rt`, one at a time, each run through the prover's trial and the source put
back (`cmp`). 20 are refused. The first is H4's, which passed then. 19 and 20 are the plan's two for this step.

| # | Mistake | Refused at |
|---|---|---|
| 1 | `icrc1_transfer` decodes its argument as an `Account` | `icrc1_transfer` |
| 2 | `icrc1_balance_of` decodes its argument as a `TransferArg` | `icrc1_balance_of` |
| 3 | `install` decodes its argument as a `TransferArg` | `install` |
| 4 | `read_one` gives another node than the decoder's | `read_one` |
| 5 | `read_one` expects two values of the type | `read_one` |
| 6 | `read_none` decodes nothing | `read_none` |
| 7 | a query without arguments replies without decoding | `icrc1_supported_standards` |
| 8 | a malformed transfer rejected with another text | `icrc1_transfer` |
| 9 | `icrc1_transfer` goes on with node 0 after the decoder's error | `icrc1_transfer` |
| 10 | `read` decodes other bytes than the argument's | `read` |
| 11 | the `TransferArg` read at node 0 | `icrc1_transfer` |
| 12 | the `Account` read at node 0 | `icrc1_balance_of` |
| 13 | the `InitArgs` read at node 0 | `install` |
| 14 | an account without a key rejected as "a malformed argument" | `icrc1_balance_of` |
| 15 | the decoder's error rejected with a text of the shell's | `icrc1_transfer` |
| 16 | a malformed transfer answered with a reply of no bytes | `icrc1_transfer` |
| 17 | `read_one` fails always, with `TooMany` | passes: out of scope, see above |
| 18 | a query's decoder error rejected with a text of the shell's | `icrc1_name` |
| 19 | a reject, not a trap, after the state changed | `icrc1_transfer`, H2's clause `rejected` |
| 20 | `icrc1_balance_of` answers the supply | `icrc1_balance_of` |
| 21 | the balance of the owner's account without the subaccount | `icrc1_balance_of` |

For 4, 5, 6, 16 and 19, "refused" is a goal that the tactic leaves. For 1 to 3, 8, 10 to 14 it is an answer that
no longer checks, with the two terms that differ printed. For 7, 9, 15, 18, 20 and 21 the trial stops earlier: an
answer names a step of the code that is gone. That shows that the answer was of the code as it stood, not that
no other answer exists; that each clause is false of the planted code for some argument is by reading (7 and 18:
bytes that are no Candid message; 9 and 15: bytes that the decoder refuses, where the text is no error's; 20: a
supply that isn't the balance; 21: an account with a subaccount that isn't zeros).

One more was planted in the specs while `Held.antt` was written: `transfer_arg_in` taking the fee at the
amount's place. `transfer-arg-held` then no longer checks ("the two types differ only where one has `5` and the
other has `1`").

### Numbers (H6)

The plan gave this step 150 to 350 lines of proof. It took more:

| File | Lines added | Removed |
|---|---|---|
| `proofs/Held.antt` (new) | 277 | 0 |
| `proofs/Readers.antt` | 89 | 63 |
| `proofs/Lib.antt` | 371 | 15 |
| `specs/Lib.antt` | 248 | 25 |
| `src/lib.rt` (contracts and comments) | 105 | 21 |

That is 737 lines of proof added and 78 removed. 277 are the tree readers' lemmas. 223 are the rejects' answers,
which the plan didn't have: 26 answers, 16 of them the eight queries', seven lines each. 42 are the eight queries'
`accepted`. The decoding step itself is small: `read`'s answer is 10 lines, and `read_one` and `read_none` go
through on the tactic. 37 answers are new, and the three of the methods with an argument were written again.

### Same bytes (H6)

Only contracts, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default
path and 447,278 on the plain path as at H4, before `wasm-opt`, and the release module is the same 176,664 bytes;
all compared with `cmp`.

### On the ledger branch's new tip (H6)

H5 and H6 were made on a local branch that carried Candid's F7 and its blob. The ledger branch has both since
`59452b3ba`, with the upgrades' step 2 and the backend proof's steps 0 and A1. This branch is now H4, a merge of
that tip (no conflict), then H5 and H6 as they were made: the ledger's files are the same, byte for byte, as on
the local branch. The checks below are of this tip.

`bazel build //tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 311 pass, 32 of them run anew, as
the tool and its encoder changed with the ledger branch (305 at H5; the six more are the backend proof's and the
upgrades'). `tests/check.sh`: 397 ok. `canisters/check.sh`: 2852 ok, none failed (2340 at H5; the 512 more are the
canisters that the ledger branch's merge brought, and no line of `../cases.txt` changed here). DFINITY's suite:
8/8 on the release module. The 21 planted mistakes were run again on this tip, with the same outcomes.

### A trial with Candid's builders' lemmas (after H6)

"What it needed from Candid (H5)" named two things that would shorten the shell. The Candid session has written
both: `candid/lemmas/Building.antt` on `wasm-backend-candid-builders` at `8d9ec500a`, which is in no branch of the
ledger's. For this trial that commit was merged into a local copy of this branch, and the writers' proofs were
written again on it. None of it is kept here: this branch has neither the lemmas nor the trial's lines.

They fit as they are. The first attempt passed the prover's trial.

- **A builder's node.** `Made`, `MadeBytes` and `MadeItems` are what the builders ensure, word for word, so a
  builder's fact goes to `nat-made`, `text-made`, `blob-made`, `principal-made`, `null-made`, `none-made`,
  `some-made`, `variant-made`, `list-made` and `record-made` as it is, and to `made-grows`, `bytes-grows` and
  `items-grows` for `Grows`. The shell's ten lemmas of `proofs/Writers.antt` go.
- **`record_named`.** `named-built` takes `record_named`'s clause `fills` as it is, once it is given the place and
  the count of the record's fields. For the three records of two fields (the account, the standard, the
  `GenericError`) the two tests, `names` and `in_places`, are `refl` under the interface's table, whatever the
  order of the entries in the source. The shell's sections on a record of one and of two named fields go.
- **A helper that takes the type as an argument.** `one_field` builds a record of one `nat` field for the type and
  the name that it is given, so there the tests don't compute. Its contract's hypothesis, `specs.OneField`, was
  restated as the two tests (`names types first 1 (hash_of name ∷ []) ≡ true`, and `in_places` of one tree giving
  that tree), which its five callers prove by `refl`; `named-built` is then called with the table as it is. That
  changes a spec of the shell, not a lemma of Candid's. `specs/Lib.antt` then names `names` and `in_places`, which
  are in `candid/lemmas/`.

| | Before | In the trial |
|---|---|---|
| `proofs/Writers.antt` | 454 lines | 78 |
| `proofs/Lib.antt` | 1165 lines | 1209 |

So 332 lines of proof fewer. What stays in `Writers.antt` is the shell's own: `zero-step`, `cased` (now three
lines on `variant-made`), the interface's cases, and `one-case`. The calls in `proofs/Lib.antt` grew by 44 lines:
the shell's lemmas gave `Holds` and `Grows` at once, and Candid's are two calls, the second with the node's
`Value` written out.

Checked on the trial's tree: the prover's trial and `bazel build //tools/wasm/canisters/...` pass; the ledger's
module is the same bytes (`cmp`); H5's 26 planted mistakes have the same outcomes, 25 refused and the writer that
fails always passing. Not run there: `bazel test`, the two `check.sh` and DFINITY's suite, as no code changed.

Nothing has to change in Candid's statements. Two things would shorten a caller, neither needed: `made-grows`,
`bytes-grows` and `items-grows` could take the node, the `Value` and the bytes or items as implicit arguments, as
the `Made` that they are given fixes them; and `received-more` in `candid/lemmas/` (above).

## What is sent (H7)

H5 and H6 left two things to this step. What a receiver reads from a reply: `Reply` says that the bytes are the
encoder's for a value that holds the reply's tree, not that a decoder gets the tree back. And that there is a
reply: every contract was of the reply that comes, and a writer that fails always passed.

H7 has both for the six replies that are one number or one text: `icrc1_name`, `icrc1_symbol`, `icrc1_decimals`,
`icrc1_fee`, `icrc1_total_supply` and `icrc1_balance_of`. The other four replies (`icrc1_minting_account`,
`icrc1_metadata`, `icrc1_supported_standards`, `icrc1_transfer`) have neither yet, and that the token that
`install` made can always be sent isn't said yet. Each waits for a lemma that is Candid's to prove ("What it needs
from Candid" below). No code changed. The lemmas came, and the second part of H7, at the end of these notes, has
the four replies and the install.

**What a receiver reads.** Each of the six has a clause `received` (the balance's is a part of `BalanceReply`):

```
ensures received {
    (bytes : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.nat_type (Tree.Nat token.now.core.book.rules.fee)
}
```

`Received fuel bytes ty t` is H6's: `received fuel bytes interface (ty ∷ []) ≡ Some (Trees.More t Trees.End)`,
with Candid's `received`. So a receiver that expects the reply's type under the interface's table gets, from the
reply's bytes, the tree of the token's number or text, and nothing else: a `nat` of the fee, of the supply or of
the balance, a `nat8` of the decimals, a `text` of the name or of the symbol.

`proofs/Sent.antt` proves it in three parts.

- **The header**, by computing. For each of the seven types that a reply has, `Headed ty` is two facts under the
  interface's table: `header_bytes interface (ty ∷ []) ≡ Some (header_of ty)`, and `read_header (header_of ty ++
  rest) ≡ Some ((interface, ty ∷ []), rest)` for every `rest`. The checker computes both: each of `headed-text`,
  `headed-nat`, `headed-nat8`, `headed-account`, `headed-metadata`, `headed-standards` and `headed-result` is
  `(refl, λ rest. refl)`. So the table that a receiver reads off a reply is the interface's, entry for entry.
- **From the value to the message.** `reply-received` is for every type with `Headed` and every tree: `Back fuel
  ty t → Reply interface ty t bytes → Received fuel bytes ty t`. `Back fuel ty t` is the value's round trip, taken
  as a hypothesis: for every `values` and node that holds `t` with `enc 65 interface ty values node ≡ Some (bs,
  c)`, there is a tree `s` with `read_value fuel interface ty bs ≡ Some (s, [])` and `fit fuel interface interface
  ty ty s ≡ Fit.Fits t`. This lemma is done for all seven types; what the four other replies lack is their `Back`.
- **The value's round trip**, for a number and a text. `uleb-back`: `read_uleb (uleb n ++ rest) ≡ Some (n, rest)`,
  by induction on `n / 128` with Candid's `uleb-small` and `uleb-large`. From it `nat-back`, `nat8-back` and
  `text-back` are `Back` for `nat`, `nat8` and `text` with any fuel above 0, and `nat-received`, `nat8-received`
  and `text-received` take H2's `NumberReply` and `TextReply` to `Received`.

**That the reply comes.** Three clauses, and the rejects' statements made tighter with them.

- `number_reply`, clause `written`: under the interface's table there are bytes, `result ≡ Ok bytes`, for every
  number as a `nat`, and as a `nat8` for a number below 256. A program's `u64` is below `2 ^ 64`, which is what
  the encoder asks of a `nat`.
- `text_reply`, clause `written`: the same for a text that is UTF-8 (`specs.IsText`).
- `answer`, clause `ok`: bytes that the encoder gave are replied with.

| Method | A reject, before | Since H7 |
|---|---|---|
| `icrc1_fee`, `icrc1_total_supply` | `QueryRejected`: the decoder's, or the encoder's to a Candid message | `Unaccepted`: the decoder's only |
| `icrc1_balance_of` | `BalanceRejected` with a last case, the encoder's error | that case is gone: the decoder's, a tree that is no `Account`, or an account without a key |
| `icrc1_name`, `icrc1_symbol` | `QueryRejected` | `TextRejected`: the decoder's; or, to a Candid message, the encoder's, and then the token's text isn't UTF-8 (`utf8 name ≡ false`) |
| `icrc1_decimals` | `QueryRejected` | `DecimalsRejected`: the decoder's; or, to a Candid message, the encoder's, and then `256 ≤ decimals` |

So a query for the fee, the supply or a balance that sends a Candid message of the right argument is always
answered with a reply. For the name, the symbol and the decimals the contract names the one cause that is left,
and it is a property of the token, not of the call: `install` read the name and the symbol as `text` and the
decimals as a `nat8`, so they are UTF-8 and below 256, but nothing says so yet (below). (The type says so
since "A token's invariant, and the canister's contracts (after H7)", and the two specs are gone.)

### What the contracts don't say (H7)

- **The four other replies.** `icrc1_minting_account`, `icrc1_metadata`, `icrc1_supported_standards` and
  `icrc1_transfer` keep H5's and H6's contracts: `Reply` of the tree, `QueryRejected` with the encoder's error as
  a cause, and a transfer's trap where the reply can't be made. For them `reply-received` and the headers are
  there, and `Back` and "the encoder takes the value" are not.
- **That the token can be sent.** That the name and the symbol are UTF-8, the decimals below 256 and the minting
  account's owner at most 29 bytes is true of every token that `install` makes, and has no proof. With it the
  second cases of `TextRejected` and `DecimalsRejected` go. The plan is a fact about what `received` gives (T3
  below), `install`'s contract saying it of the new token, and `icrc1_transfer` keeping those fields.
- **A receiver with another table, or another expected type.** `Received` is of a receiver whose table is the
  interface's and who expects the reply's type. A client has its own table, numbered its own way, and may expect a
  supertype (an `opt nat`, a `reserved`). That such a receiver gets the same tree, or the one that Candid's
  subtyping gives, is Candid's to say.
- **That Candid's decoder gives it.** `received` is the specification of a receiver. That `Decoder` gives what
  `received` gives, within its limits, is Candid's F7.
- **One tree for all fuels** (H6) stands in the clauses of H6. H7's own clauses name the tree, so they have no such
  gap.
- H6's other points stand: the decoder's limits, that `received` is Candid, that the tree has the method's type,
  an install's refusal's text, a transfer's trap.

### What it needs from Candid (H7)

Three facts, all pure: about `enc`, `read_value`, `fit`, `received` and `Holds` of `candid/specs/`, for every
table, none about the code. They would go in `candid/lemmas/`. They are written here as the shell would call
them; the hypotheses about the table and the fuel are the Candid session's to choose, and the shell can give
`Sound interface` (H6's `interface-sound`), any fact that the checker computes for a closed table, and `enc 65`
with a `fuel` above 65. The section after this one has what the Candid session found in them: T2 and T3 are false
as they stand here.

**T1. The encoder takes every value of the type.** A typing of a tree at a type, computed by recursion on the
fuel and on the type's shape, so that for a closed type it unfolds to the facts about the leaves:

```
Typed : ℕ → Types → «Type» → Tree → Type 0
-- nat: (k : ℕ) × (t ≡ Tree.Nat k) × (k < 2 ^ 64)        nat8: … × (k < 2 ^ 8), and so for the other numbers
-- text: (p : List ℕ) × (t ≡ Tree.Text p) × (utf8 p ≡ true)
-- principal: (p : List ℕ) × (t ≡ Tree.Principal p) × (length p ≤ 29)
-- opt: Tree.Absent, or Tree.Present of a typed tree
-- vec nat8: a Tree.Blob                                  another vec: a Tree.Vec of typed trees
-- record: a Tree.Record of the fields' typed trees, in the table's order
-- variant: Tree.Variant k of a tree typed at the k-th field's type, with k below the count

enc-typed : (d : ℕ) (T : Types) (ty : «Type») (V : Values) (n : ℕ) (t : Tree)
  → Holds V n t → Typed d T ty t → (x : List ℕ × ℕ) × (enc d T ty V n ≡ Some x)
```

A function to `Bool` in place of `Typed` would do as well. The shell needs it for "that the reply comes" of the
four other replies: each writer has `Holds values node tree` for its tree (H5), and with T1 gets
`args_from … ≡ Some …`, which with the header (`Headed`, done) is what `encode`'s clause `message` asks. Then
`icrc1_minting_account`, `icrc1_metadata` and `icrc1_supported_standards` are rejected for the argument only, and
a transfer's trap "the reply can't be encoded" never comes.

**T2. A value is read back.**

```
enc-read : (d : ℕ) (T : Types) (ty : «Type») (V : Values) (n : ℕ) (bs : List ℕ) (c : ℕ) (t : Tree)
  → enc d T ty V n ≡ Some (bs, c) → Holds V n t → Typed d T ty t
  → (fuel : ℕ) (rest : List ℕ) → d ≤ fuel
  → (s : Tree) × (read_value fuel T ty (bs ++ rest) ≡ Some (s, rest)) × (fit fuel T T ty ty s ≡ Fit.Fits t)
```

`Typed` is there for `reserved` and `null`, where `enc` doesn't look at the value; the interface has no
`reserved`, so a hypothesis that leaves `reserved` out suits the shell as well. The tree `s` is the value as it
was sent, and `t` as a receiver of the same type gets it: for a `vec nat8`, `s` is a `Tree.Vec` and `t` the
`Tree.Blob` that `Holds` has. The shell's `Back fuel ty t` is T2 at the interface, `d = 65` and `rest = []`, so
with T2 the four other replies get their `received` clause by `reply-received` as it is.

A third fact of the same kind isn't needed: that a header is read back, `read_header (hb ++ rest) ≡ Some ((T,
ts), rest)` where `header_bytes T ts ≡ Some hb`. The shell computes it for its table.

**T3. What is received is typed.**

```
received-typed : (fuel : ℕ) (bs : List ℕ) (T : Types) (ty : «Type») (w : Tree)
  → received fuel bs T (ty ∷ []) ≡ Some (Trees.More w Trees.End) → Typed fuel T ty w
```

without the bounds of the fixed-size numbers, or with them under a hypothesis that every item of `bs` is below
256: `read_primitive` takes a `nat8` as the byte that is there, and a list of ℕ has no bound. Rattle gives that
hypothesis for an argument that is a `Vec<u8>`. The shell needs T3 for the token: the tree that `install` reads
has the name and the symbol as texts and the decimals as a `nat8`, so with T3 they are UTF-8 and below 256, which
is what `number_reply` and `text_reply` ask (above), and what T1 asks of the metadata's tree. The scoping report's
clause C1 on `Decoder::arguments` ("every node that it gives can be encoded") would do in its place, with more
work in the shell.

The other way is to prove `Back` and "the encoder takes it" in the shell, reply by reply, by computing under the
interface's table as was done for a number and a text. It needs nothing from Candid for the four replies, and
would be some 600 to 900 lines for the four trees (the metadata's has 17 nodes, the transfer's result eleven
cases). T3 has no such way: it is about every message that a sender may make.

### The Candid session's reading of the three (H7)

The Candid session read T1 to T3 against the specs before starting. Its findings are here as they were relayed,
checked where a line says so. None of its lemmas exists yet.

- **`Typed` has no bound on a `nat` or an `int`.** The specification reads a `nat` of any size (checked:
  `read_primitive` at `nat` is `read_uleb` with no test), so T3 can't give `k < 2 ^ 64`. A second predicate,
  `Small t`, says that every `nat` and `int` of the tree fits 64 bits. T1 needs it and T3 doesn't give it. The
  shell has it for every reply: each number of a reply's tree is a `u64` of the program, for which Rattle gives
  the bound, and no reply's tree has an `int`.
- **T2 needs `WellFormed T`**, the ids of each record and variant rising: where a record has one id twice, its
  second field is read as its first. For the interface it is the first part of `interface-sound`.
- **T1 and T2 as one lemma**, by one induction:

  ```
  enc-sent : (d) (T) (ty) (V) (n) (t) → WellFormed T → Holds V n t → Typed d T ty t → Small t
    → (bs) × (c) × (enc d T ty V n ≡ Some (bs, c))
      × ((fuel) (rest) → d ≤ fuel → (s : Tree) × (read_value fuel T ty (bs ++ rest) ≡ Some (s, rest))
          × (fit fuel T T ty ty s ≡ Fit.Fits t))
  ```

  Tried here with that result as a hypothesis: at `d = 65` and the interface's table it gives `Back fuel ty t` for
  every fuel from 65 on, in ten lines, and its first part gives `args_from interface (ty ∷ []) V (n ∷ []) 0 1 ≡
  Some (bs ++ [], c + 0)`, which is what `encode`'s clause `message` asks. So `reply-received` serves as it is.
  The trial's two lemmas aren't kept.
- **T3 needs the bytes' bound**, each below 256, and gives `Typed` without `Small`; the bound of a `nat` that the
  shell reads is the bound of the `u64` that it reads it into. The shell has the bytes' bound on the whole
  message: for `install` the default tactic proves `(k b : ℕ) → get_elem? argument k ≡ Some b → b < 256` (tried
  with a temporary clause; with `b < 255` it is refused). The Candid session would rather state T3 over `taken`,
  from the arguments on, which is shorter to prove. The shell has the bound there too, in `read`: `Decoder::new`'s
  clause `means` gives what follows the header as `drop d.at argument`.
- At T3's use the tree is a variable, the one that `Received` names. If `Typed` goes by the tree's constructors,
  the shell takes the tree apart by cases to reach the three leaves that it wants (the name, the symbol, the
  decimals); lemmas that turn `Typed` at a record, a text and a `nat8` into the tree's form would shorten that.

### The proofs bite (H7)

Seven mistakes were planted in `src/lib.rt`, one at a time, each run through the prover's trial and the source put
back (`cmp`). All seven are refused.

| # | Mistake | Refused at |
|---|---|---|
| 1 | `number_reply` gives up for a number above 1000 | `number_reply`, clause `written` |
| 2 | `text_reply` refuses a text of no bytes | `text_reply`, clause `written` |
| 3 | `answer` rejects the encoder's bytes where they are more than 64 | `answer`, clause `ok` |
| 4 | the fee is sent as a `nat8` | `icrc1_fee`, H2's clause `replied` |
| 5 | the supply is rejected, to a Candid message, where it is 0 | `icrc1_total_supply`, clause `rejected` |
| 6 | the decimals are sent as a `nat` | `icrc1_decimals`, H2's clause `replied` |
| 7 | a balance is rejected where it is 0 | `icrc1_balance_of`, clause `rejected` |

1, 2, 3, 5 and 7 are goals that the tactic leaves, and none of them was refused before H7: each planted function
still gives only replies that are right. 4 and 6 were refused before, by H2's clause; a clause `received` follows
from H2's and H5's clauses and a lemma, so no mistake in the code is refused by it alone. What it adds is the
statement, and that was tested by planting in the contracts:

| # | A clause made to say too much | Refused at |
|---|---|---|
| c1 | the fee's reply is received as the supply | `icrc1_fee`, clause `received` |
| c2 | the decimals' reply is received by a receiver of a `nat` | `icrc1_decimals`, clause `received` |
| c3 | the name's reply is received as the symbol | `icrc1_name`, clause `received` |
| c4 | the name is rejected for the argument only | `icrc1_name`, clause `rejected` |
| c5 | the decimals are rejected for the argument only | `icrc1_decimals`, clause `rejected` |
| c6 | a `nat8` is written whatever the number | `number_reply`, clause `written` |
| c7 | a text is written whatever its bytes | `text_reply`, clause `written` |

Each is an answer that no longer checks, c1 to c3 with the two terms that differ printed. As at H6 that shows
that the answer was of the clause as it stood; that each planted clause is false is by reading (c1: a fee that
isn't the supply; c2: the message says `nat8`, which is no `nat`; c3: a name that isn't the symbol; c4 and c7: a
name of the one byte 255; c5 and c6: decimals of 300).

Three false steps were planted in `proofs/Sent.antt` while it was written, and each was refused: the header read
back with `[]` for `rest` ("the two types differ only where one has `[]` and the other has `rest`"),
`headed-result` given as `nat`'s header, and `one-value` claiming that the value's bytes are none.

### Numbers (H7)

| File | Lines added | Removed |
|---|---|---|
| `proofs/Sent.antt` (new) | 243 | 0 |
| `proofs/Lib.antt` | 130 | 27 |
| `specs/Lib.antt` | 28 | 9 |
| `src/lib.rt` (contracts and comments) | 57 | 18 |

The scoping report gave "own encoding, with the budget discharged" 100 to 250 lines. This is 373 lines of
proof added and 27 removed, for six of the ten replies and the part that all ten share (the headers,
`reply-received`). Seven answers are new and ten were written again: the rejects' of the six, and the balance's
reply.

### Same bytes (H7)

Only contracts, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default
path and 447,278 on the plain path as at H6 and H4, before `wasm-opt`, and the release module is the same 176,664
bytes; all compared with `cmp`.

### The checks (H7)

`bazel build //tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 311 pass, none run anew: every
result is the cache's, as no test's inputs changed. `tests/check.sh`: 397 ok. `canisters/check.sh`: 2852 ok, none
failed. DFINITY's suite: 8/8 on the release module.

### On the ledger branch's new tip (H7)

The ledger branch moved to `4ab32b4e7`: `wasm-backend` at `bdbfba8a9` merged into it. That brings Candid's
`lemmas/Building.antt` and `lemmas/Fuel.antt` (the builders' lemmas of the trial after H6, `received-more` and
`received-same`) and the steps A2 and A3 of the proof of the backend's encoder. This branch has that tip merged
since: no conflict, and no file of the ledger's changed by it. H7 still uses none of the new lemmas. The checks
below are of the merged tip.

`bazel build //tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 311 pass, 32 of them run anew, as
the backend's tool changed with the merge. `tests/check.sh`: 397 ok. `canisters/check.sh`: 2852 ok, none failed.
The ledger's modules are the same bytes as at H6 (439,713, 447,278 on the plain path, and the release module's
176,664; `cmp`). DFINITY's suite: 8/8 on the release module. The seven planted mistakes and the seven false
clauses were run again on this tip, with the same outcomes: all refused.

### A trial with Candid's `enc-sent` (after H7)

The Candid session proved T1 and T2 as the one lemma of "The Candid session's reading" above: `enc-sent` in
`candid/lemmas/Sent.antt`, with `Typed` and `Small` in `candid/lemmas/Typed.antt`, on
`wasm-backend-candid-replies` at `a67346f3e`. That is in no branch of the ledger's. For this trial it was merged
into a local copy of this branch, and a file of trial lemmas, 161 lines, was written on it. None of it is kept
here.

It fits as it is: nothing has to change in its statement, and `reply-received` stays as it is.

- **From `enc-sent` to the shell's two needs.** At depth 65 and the interface's table, with `interface-sound.0` for
  `WellFormed`, it gives `Back fuel ty t` for every fuel from 65 on in ten lines (`typed-back`), and
  `args_from interface (ty ∷ []) V (n ∷ []) 0 1 ≡ Some (bs ++ [], c + 0)` in three (`typed-written`), from `Typed
  65 interface ty t` and `Small t`.
- **The four trees have their types.** For a tree that the specs write out, `Typed` and `Small` compute to the
  facts about the leaves, and the proof is a nested tuple of them:

  | Reply | `Typed` asks | `Small` asks |
  |---|---|---|
  | the standards | nothing | nothing |
  | the metadata | the name and the symbol are UTF-8 | the decimals and the fee below `2 ^ 64` |
  | the minting account | the owner has at most 29 bytes | nothing |
  | a transfer's result | the ledger's time of a `CreatedInFuture` below `2 ^ 64`: it is a `nat64` | the index, and the number of each refusal, below `2 ^ 64` |

  The subaccount, which is there or not by a test of the specs (`all_zero`), takes one lemma by the test's two
  cases; a refusal takes its ten cases, a line each.
- **What a receiver gets.** With these, `reply-received` gives `Received fuel bytes ty tree` from H5's `Reply` for
  each of the four, under the facts of the table.

Checked on the trial's tree: the prover's trial passes, and `bazel build` of the shell and of the Candid crate.
Three false steps were planted in the trial's lemmas and each is refused: the metadata's tree without the name's
UTF-8, the standards' tree at the metadata's type, and the account's tree without the bound on the owner.

One thing for the merge that brings it: `candid/proofs/Lib.antt` has a conflict between the ledger branch and that
branch, as each adds a `pub mod` line at the same place (`Ledger` here, `Sent` there). Both lines stay.

What is left for the shell once `enc-sent` is on the ledger branch:

- The clauses: `received` on the four methods, and `written` on their writers with the rejects made tighter, as
  H7 has them for a number and a text.
- The owner's bound needs nothing from the token: `account_of key` takes at most 29 bytes of the key
  (`take (min … 29) …`), so the minting account's reply is for every key.
- A refusal's numbers are `u64`s of the program. That Rattle's ranges give their bounds at `transfer_reply` is
  expected and not tried yet.
- The metadata's two texts are UTF-8 only by what `install` read, as the name's and the symbol's replies are. Its
  clauses can name the cause, as `TextRejected` does; the next trial is about what `install` read.

### A trial with Candid's `taken-typed` (after H7)

T3 is proved as well, as `taken-typed` in `candid/lemmas/Received.antt` on `wasm-backend-candid-typed` at
`be147fc57`, which holds the branch of `enc-sent` too:

```
taken-typed : (fuel : ℕ) (sent types : Types) (ts us : List «Type») (bs : List ℕ) (ws : Trees) → Bytes bs
  → taken fuel sent types ts us bs ≡ Some ws → TypedArgs (suc fuel) types us ws
```

`Bytes bs` is that every item of `bs` is below 256, and `TypedArgs` is `Typed` for each tree at the type expected
in its place. With it come lemmas for a tree that is a variable (`record-tree`, `tree-typed` for one field by its
place, `text-tree`, `nat8-tree`) and `bytes-drop` for what follows the header. It was tried the same way: merged
into a local copy of this branch, with a file of trial lemmas, 84 lines, and none of it kept here.

It fits as it is, for what `install` needs:

- **From the tree's type to the three facts.** For a tree `w` with `Typed 67 interface init_type w` that the specs
  read as the install argument `arg` (`init_arg_in w ≡ Some arg`): `utf8 arg.name ≡ true`, `utf8 arg.symbol ≡ true`
  and `ltb arg.decimals (2 ^ 8) ≡ true`. That is `record-tree` once and `tree-typed` three times, for the places 5,
  1 and 0 of the record's six fields, which start at 27 in the table; the other three fields aren't touched. The
  place, the count and the field have to be written out: they aren't inferred. Nine steps of `and-some` take
  `init_arg_in` apart.
- **From the bytes to the tree's type.** From `Bytes argument`, the header's fact as `Decoder::new` gives it
  (`read_header argument ≡ Some ((W, args), drop at argument)`) and H6's `Received fuel argument init_type w`:
  `Typed (suc fuel) interface init_type w`, by `received-taken`, `bytes-drop` and `taken-typed`, in six lines. The
  depth `suc fuel` is no trouble: the clause is taken at the fuel 66.
- That the argument's bytes are bytes is proved by the default tactic at `install`: the probe of "The Candid
  session's reading" above.

Checked on the trial's tree: the prover's trial passes, and `bazel build` of the shell and of the Candid crate.
The trial lemmas of the four replies pass against this tip unchanged. Four false steps were planted and each is
refused: the decimals below `2 ^ 7`, the name at the place before its own, the bound of the whole argument for
the bytes after the header, and the tree's type at the depth `fuel`.

What it leaves for the shell, once it is on the ledger branch: the decoding step has to hand on the tree's type
with the tree, so `read` gets a clause for it; `install` can then say of the token it makes that its name and its
symbol are UTF-8 and its decimals below 256. A query has only the token, not the install: that a token an install
made never meets `TextRejected` or `DecimalsRejected` then follows from these three facts and from `Kept`, which
every transfer has. None of that is written yet. A message of which only `received` is known, without the
header's fact, isn't covered by a lemma; the shell doesn't need that.

## The other four replies, and the token of an install (H7, second part)

H7 left three things, each waiting for a lemma of Candid's: what a receiver reads from the four replies that are
more than one number or one text, that those four are always written, and that the token that `install` makes is
one whose replies Candid can carry. Candid's `enc-sent` and `taken-typed` are on the ledger branch since
`cd25bf79f` (`candid/lemmas/Sent.antt`, `Received.antt`), and this part has all three. No code changed.
The clause `typed` of this part is gone since: Candid says it of the bytes alone ("What is received has its
type, from Candid (after H7)" below).

**What a receiver reads.** `icrc1_minting_account`, `icrc1_metadata` and `icrc1_supported_standards` have a clause
`received`, and `specs.Answered`, which is what `icrc1_transfer` says of a reply, has a ninth part:

```
ensures received {                                    -- icrc1_minting_account
    (bytes : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.maybe_account_type (specs.minter_tree token.now.core.book.rules.minter)
}
ensures received {                                    -- icrc1_metadata
    (bytes : _) (fuel : ℕ) → 65 < fuel → specs.IsText token.now.name → specs.IsText token.now.symbol
      → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.metadata_type
          (specs.metadata_tree token.now.name token.now.symbol token.now.decimals token.now.core.book.rules.fee)
}
ensures received {                                    -- icrc1_supported_standards
    (bytes : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.standards_type specs.standards_tree
}
Answered … = … × Reply interface result_type (outcome_tree outcome) bytes
               × Received fuel bytes result_type (outcome_tree outcome)
```

So a receiver that expects the reply's type under the interface's table gets the tree that H5 named: the minting
account as the core gives it back from its key, the four entries of the metadata, the one standard, and `Ok` with
the index or `Err` with the error of what the core answered.

`proofs/Replies.antt` proves it. H7's `reply-received` asked for `Back fuel ty t`, the value's round trip, and
`typed-back` gives it from Candid's `enc-sent` for every type and tree with two facts: `Typed 65 interface ty t`
(the tree has the type under the interface's table, 65 levels deep) and `Small t` (its numbers are below `2 ^
64`). The rest is those two facts for each of the four trees, which the checker computes down to the leaves:

| Tree | `Typed` asks | `Small` asks | Where the shell has it |
|---|---|---|---|
| the standards | nothing | nothing | both are `refl` and `tt` |
| the metadata | `utf8 name ≡ true`, `utf8 symbol ≡ true` | `decimals < 2 ^ 64`, `fee < 2 ^ 64` | the two premises of the clause; a `u64` field's range, and the range of what `fee_in` gives |
| the minting account | `leb (length owner) 29 ≡ true` | nothing | `owner-short`: the owner that the core's `account_of` gives from a key is `take (min … 29) …`, so it has at most 29 bytes whatever the key is |
| a transfer's result | the time of a `CreatedInFuture` fits its `nat64` | each number of the outcome is below `2 ^ 64` | `specs.Within` for both: `transfer_reply`'s new clause `bounded`, from the argument's range and from `refusal`'s clause `bounded` (`specs.Bounded`); the tactic proves both |

The subaccount needs no fact, as `Typed` asks nothing of a `blob`'s bytes, and the four messages of a
`GenericError` are the shell's own texts, whose UTF-8 the checker computes.

**That the reply comes.** Every step of the four writers has a clause that it gives a result, under the least
that it needs:

| Function | Clause | It gives a result whenever |
|---|---|---|
| `one_field` | `done` | `ty` is a record of the one field `name` (`specs.OneField`) |
| `error_case`, `entry` | `done` | the name is a case's, at some place (`specs.CaseAt`) |
| `account_value`, `error_value` | `done` | the table is the interface's |
| `account_reply` | `written` | the table is the interface's and the owner has at most 29 bytes (`specs.Short`) |
| `metadata_reply` | `written` | the table is the interface's, and the name and the symbol are UTF-8 |
| `standards_reply`, `transfer_reply` | `written` | the table is the interface's |

A step that ends in `?` leaves a goal at its early return, and each is answered by contradiction: the step gave a
result. `proofs/Writers.antt` has what that takes without a word of what the values hold: `straight-ok` and
`back-ok` (`record_named` gives a node whenever its two entries name the type's two fields, in either order) and
`case-found` (`Types::case` with `ok_or` gives the place). At the last return the encoder has to take the value:
`typed-written` is the first half of `enc-sent` at the interface's table, and the header is H7's, by computing.

With them the four entry points say more:

| Method | Before | Now |
|---|---|---|
| `icrc1_minting_account`, `icrc1_supported_standards` | a reject is `QueryRejected`: the decoder's, or the encoder's to a Candid message | `Unaccepted`: the decoder's only |
| `icrc1_metadata` | `QueryRejected` | `MetadataRejected`: the decoder's; or, to a Candid message, the encoder's, and then the name or the symbol isn't UTF-8 |
| `icrc1_transfer` | a trap where the reply can't be made | `never_traps`: the answer is a reply or a reject |

`specs.QueryRejected` has no use left and is gone. The arm of `icrc1_transfer` that traps is still in the code,
as the modules are to stay the same bytes; the contract says that it is never taken, and the tactic proves that
from `transfer_reply`'s `written` by itself.

**The token of an install.** `read` and `read_one` have a clause `typed`:

```
ensures typed {
    (nodes : _) (fuel : ℕ) → result ≡ Ok nodes → specs.ReceivedTyped fuel argument types.now expected.now
}
ReceivedTyped fuel bytes types expected =
    (ws : Trees) → received fuel bytes types expected ≡ Some ws → TypedArgs (suc fuel) types expected ws
```

What a receiver gets from the bytes has the expected types, as Candid's `Typed` says it down each tree. The
answer is three facts: the argument's bytes are bytes (a `Vec<u8>`'s range), `Decoder::new`'s `means` says that
the header leaves `drop d.at argument`, and Candid's `taken-typed` says the rest (`read-typed` in
`proofs/Install.antt`). And `install` says what follows for its token:

```
ensures sendable { (token : _) → result ≡ Ok token → specs.Sendable token }
Sendable token = (utf8 token.name ≡ true) × (utf8 token.symbol ≡ true) × (token.decimals < 256)
```

At the fuel 66 the tree that the argument is received as is `Typed 67 interface init_type`. `init-sendable` takes
that tree apart with Candid's `record-tree` and `tree-typed`: `InitArgs` is the record of six fields at the place
27 of the table, with the name at its place 5, the symbol at 1 and the decimals at 0, so the bytes that
`init_arg_in` reads as the name and the symbol are UTF-8 and the number that it reads as the decimals is below
`2 ^ 8`. `minted-kept` says that the initial balances leave the three as they are.

The lemmas that go with `Sendable` are in the same file. `sendable-kept`: what keeps a token's name, symbol and
decimals (`specs.Kept`, which is what a transfer's reply says, and a reject says more) keeps `Sendable`.
`sendable-name`, `sendable-symbol`, `sendable-decimals` and `sendable-metadata`: for such a token,
`TextRejected`, `DecimalsRejected` and `MetadataRejected` are `Unaccepted`. So of a token that an install made
and transfers have changed since, every query is rejected for its argument only, and the metadata's `received`
has its two premises. (The clause asks for neither since "The metadata without its premises (after H7)"
below. And `Sendable`, `install`'s clause and these lemmas are gone: the three facts are the invariant of the
type `Token`, and `TextRejected`, `DecimalsRejected` and `MetadataRejected` are `Unaccepted`; see
"A token's invariant, and the canister's contracts (after H7)" below.)

### What the contracts don't say (H7, second part)

- **The metadata's `received` has two premises.** That the name and the symbol are UTF-8 is true of a `Sendable`
  token, and a reply of a token that isn't `Sendable` doesn't exist. The second isn't proved as one statement:
  Candid has `enc-sent` (a tree of the type is encoded and read back) and not its converse (bytes that the encoder
  gave are of a tree of the type). With the converse the premises would go. See "For the Candid session" below.
  (They are gone: "The metadata without its premises (after H7)".)
- **One statement over a canister's life.** `Sendable` is said of the token that `install` gives, `Kept` of each
  transfer, and the lemmas put them together one step at a time. That every token that the canister ever holds is
  `Sendable` is an induction over the calls, and nothing has a model of them. `ledger_canister`, which keeps the
  state in a thread local, is proved total, but no contract of it says that the state put is the state taken next
  time; and the entry file `icrc1_ledger.rt`, which calls it, is not proved. (The first half is said now, by
  the type: "A token's invariant, and the canister's contracts (after H7)" below. The second half is said
  since "The state, handed to the proved functions (after H7)" below, where the crate keeps no state; the entry
  file is still not proved.)
- **`typed` is of the code, not of the bytes alone.** `ReceivedTyped` is true of every message, but the answer
  needs that what the header leaves is a part of the bytes, and the shell has that only from `Decoder::new`'s
  contract, where the decoder accepted the header. So the clause is for `result ≡ Ok`. (No longer: Candid's
  `received-typed` is of every message, and the clause is gone.)
- **The minting account's owner as it was installed.** `Sendable` doesn't say that `token.minter_owner` has at
  most 29 bytes, though `Typed` gives it. No reply needs it: `icrc1_minting_account` sends the owner that the core
  gives back from the key, which is short whatever was installed. (The invariant says it now, and which key:
  "Which account mints, in the invariant (after H7)" below.)
- H7's other points stand: a receiver with another table or another expected type, that Candid's decoder gives
  what `received` gives, the fuel, the decoder's limits, an install's refusal's text.

### For the Candid session (H7, second part)

Nothing here blocks the shell. Two lemmas would make two of its statements simpler; both are pure, and neither
was tried.

**The converse of `enc-sent`**, for the metadata's premises:

```
enc-typed : (d : ℕ) (T : Types) (ty : «Type») (V : Values) (n : ℕ) (t : Tree) (bs : List ℕ) (c : ℕ)
  → WellFormed T → Holds V n t → enc d T ty V n ≡ Some (bs, c) → Typed d T ty t
```

The shell would use it at `metadata_type` only, for the two texts: `metadata_reply`'s H5 clause gives `Holds` and
the encoder's bytes, so `Typed` would follow, and with it `utf8 name ≡ true` and `utf8 symbol ≡ true` without
asking for them.

It is proved, as `enc-typed` of `candid/lemmas/Accepted.antt`: with `Typed (suc d)` in the conclusion, with two
conditions on `reserved` where this has `WellFormed`, and with `Small t` as well. The shell uses it as said here.

**What `read_header` leaves**, for `typed` without the code:

```
header-bytes : (bs rest : List ℕ) (h : Types × List «Type») → Bytes bs → read_header bs ≡ Some (h, rest) → Bytes rest
received-typed : (fuel : ℕ) (T : Types) (us : List «Type») (bs : List ℕ) (ws : Trees) → Bytes bs
  → received fuel bs T us ≡ Some ws → TypedArgs (suc fuel) T us ws
```

The second follows from the first with `received-taken` and `taken-typed`, as `read-typed` does it in
`proofs/Install.antt` from the decoder's fact. With it `ReceivedTyped` is a lemma of Candid's, the clauses
`typed` of `read` and `read_one` go, and `install`'s `sendable` follows from `Made`. Both lemmas are proved
and on the ledger branch since `7b71b7124`, and the shell uses the second.

### The proofs bite (H7, second part)

Twenty-one mistakes were planted, one at a time, each run through the prover's trial and the tree put back with
`git checkout`. All twenty-one are refused, and the tree is clean after the last.

Three in the code:

| # | Mistake | Refused at |
|---|---|---|
| C1 | `account_reply` gives up for an owner of 29 bytes | `account_reply`, clause `written`, at the new return |
| C2 | `one_field` gives up for the number 7 | `one_field`, clause `done`, at the new return |
| C3 | the standard's record names a field `uri` | `standards_reply`: H5's answer and both answers of `written` |

C1 and C2 are goals that the tactic leaves, and neither was refused before this part: the planted function still
gives only replies that are right.

Fourteen in the contracts and the specs. Twelve are a clause made to say too much, and F9 and F14 are a clause
made empty, to see what stands on it:

| # | Clause | Refused at |
|---|---|---|
| F1 | the metadata is received, without the two UTF-8 premises | `icrc1_metadata`, `received` |
| F2 | the standards' reply is received by a receiver of an `opt Account` | `icrc1_supported_standards`, `received` |
| F3 | the metadata is rejected for the argument only | `icrc1_metadata`, `rejected`, both returns |
| F4 | the metadata is written whatever the symbol | `metadata_reply`, `written`, and `icrc1_metadata`, `rejected` |
| F5 | an account is written whatever its owner's length | `account_reply`, `written`, and `icrc1_minting_account`, `rejected` |
| F6 | `Sendable` asks for decimals below 255 | `installed-sendable` |
| F7 | what is received is typed two levels deeper than the fuel | `read`, `typed`, and `install`, `sendable` |
| F8 | a refusal's numbers are below `2 ^ 63` | `refusal` and `transfer_reply`, `bounded` (goals), and three answers |
| F9 | `transfer_reply`'s `written` made empty (`… ⊎ ⊤`) | its answer, and `icrc1_transfer`, `never_traps` (a goal) |
| F10 | `read_one`'s tree is typed as two arguments | `read_one`, `typed` (a goal), and `install`, `sendable` |
| F11 | `one_field` gives a node whatever the type | `one_field`, `done` (a goal) |
| F12 | `read`'s trees are typed even where it gave an error | `read`, `typed`, at the decoder's early return (a goal) |
| F13 | a transfer's reply is received as the index 0 | `icrc1_transfer`, `replied` |
| F14 | `one_field`'s `done` made empty (`… ⊎ ⊤`) | `error_value`, `done`, at five early returns (goals) |

F9 and F14 show what the tactic's own proofs stand on: `never_traps` on `transfer_reply`'s `written`, and five of
`error_value`'s early returns on `one_field`'s `done`. As before, an answer that no longer checks shows that the
answer was of the clause as it stood; that a planted clause is false is by reading (F3 and F4: a name or a symbol
of the one byte 255; F5: an owner of 30 bytes; F6: decimals of 255; F8: a fee of `2 ^ 63`; F11: a type that is no
record; F13: a second transfer). F1, F7, F10 and F12 may be true and have no proof here; F1 is what the converse
of `enc-sent` would give ("For the Candid session" above).

Four false steps in the proofs:

| # | Step | Refused with |
|---|---|---|
| Q1 | the name is read at the place 4 of `InitArgs` | the two fields printed: `ty = «Type».Text` expected, `ty = At 15` found |
| Q2 | an install's tree at the fuel 65 | `omega`: the goal does not follow |
| Q3 | an owner from a key has at most 28 bytes | `grind` fails |
| Q4 | the argument's bytes passed for the bytes after the header | `drop at argument` expected, `argument` found |

### Numbers (H7, second part)

| File | Lines added | Removed |
|---|---|---|
| `proofs/Replies.antt` (new) | 154 | 0 |
| `proofs/Install.antt` (new) | 134 | 0 |
| `proofs/Writers.antt` | 43 | 0 |
| `proofs/Lib.antt` | 374 | 16 |
| `specs/Lib.antt` | 41 | 8 |
| `src/lib.rt` (contracts and comments) | 96 | 34 |

705 lines of proof added and 16 removed. Nineteen answers are new and six were written again: the rejects of the
minting account, the metadata and the standards, and a transfer's reply. The tactic proves the rest by itself:
`bounded` twice, `done` of `one_field`, `error_case` and `entry`, the early returns of `account_reply` and five of
the six of `error_value`, `typed` of `read_one`, and `never_traps`.

With H7's first part, what is sent took 1,078 lines of proof for the ten replies and the install.

### Same bytes (H7, second part)

Only contracts, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default
path and 447,278 on the plain path as at H7's first part, H6 and H4, before `wasm-opt`, and the release module is
the same 176,664 bytes; all compared with `cmp`.

### The checks (H7, second part)

On the ledger branch's tip `cd25bf79f` merged in. `bazel build //tools/wasm/canisters/...` passes. `bazel test
//tools/wasm/...`: 311 pass, none run anew: every result is the cache's, as no test's inputs changed.
`tests/check.sh`: 397 ok. `canisters/check.sh`: 2852 ok, none failed. DFINITY's suite: 8/8 on the release
module. The same five were run on the merged tip before any change, with the same counts.


## What is received has its type, from Candid (after H7)

Candid's `header-bytes` and `received-typed`, asked for in "For the Candid session (H7, second part)", are on the
ledger branch since `7b71b7124` (`candid/lemmas/Rest.antt`, `Received.antt`):

```
received-typed : (fuel : ℕ) (types : Types) (us : List «Type») (bs : List ℕ) (ws : Trees) → Bytes bs
  → received fuel bs types us ≡ Some ws → TypedArgs (suc fuel) types us ws
```

It says of the bytes alone what the shell's clause `typed` said of `read` and `read_one` where they gave `Ok`. So
the two clauses, their predicate `specs.ReceivedTyped`, the lemma `read-typed` of `proofs/Install.antt` and the
answer for `read` are gone, and the clause's one user, the answer for `install`'s `sendable`, calls Candid's
lemma:

```
let bytes : Bytes known.args.argument = λ k b h. known.ranges.argument-facts.1 k b h in
let typed : TypedArgs 67 interface (init_type ∷ []) (Trees.More d.0 Trees.End) =
    received-typed 66 interface (init_type ∷ []) known.args.argument (Trees.More d.0 Trees.End) bytes d.1 in
```

`bytes` is the range of a `Vec<u8>`, and `d.1` is what `read_one`'s clause `means` gives at the fuel 66: the
argument is received as the one tree `d.0`. The rest of the answer is as it was. No code changed, and no clause
of a public function: `install` says `sendable` as before.

A clause was taken away, which a proof that doesn't go through would also be helped by, so the reason is here.
No function lost a fact that it used. `typed` had one user, and that user has the same fact, `TypedArgs 67
interface (init_type ∷ []) …`, from a lemma that asks less: the bytes and what is received, and nothing of the
decoder. The prover's trial passed at the first run.

### What the contracts don't say (after H7)

One point less than at H7's second part: "`typed` is of the code, not of the bytes alone" no longer holds, as
the statement is of every message. The others stand: the metadata's two UTF-8 premises, which wait for the
converse of `enc-sent`; one statement over a canister's life; the minting account's owner as it was installed;
and H7's own. The first of them went with the next step ("The metadata without its premises" below).

### The proofs bite (after H7)

Seven mistakes were planted, one at a time, each run through the prover's trial and the tree put back with
`git checkout`. All seven are refused, and the tree is clean after the last.

| # | Mistake | Refused at |
|---|---|---|
| C4 | code: `token_of` opens the token with 300 decimals | `token_of`: its loop's invariant on entry (a goal) |
| F6 | `Sendable` asks for decimals below 255 | `installed-sendable` |
| F15 | `sendable` is said of any token, not of the one that `install` gives | `install`, `sendable`: its answer, and both early returns (goals) |
| Q1 | the name is read at the place 4 of `InitArgs` | `init-sendable` |
| Q2 | `install`'s tree is asked of `read_one` at the fuel 65 | `install`, `sendable`: `65 < 65` |
| Q5 | Candid's lemma is called at the fuel 65 | `install`, `sendable`: what is received is at the fuel 66 |
| Q6 | the argument's bytes are below 256 without the range of a `Vec<u8>` | `install`, `sendable`: `omega` fails at `b` = 256 |

F6 and Q1 are H7's, run again; F15, Q2 as it now reads, Q5 and Q6 are of the new step. C4 is refused in
`token_of`, whose clause `made` both `made` and `sendable` of `install` stand on: `sendable` has no code of its
own to plant a mistake in. Four of H7's twenty-one are of what is gone (F7, F10 and F12 of the clause `typed`,
Q4 of `read-typed`). The other fifteen are of text that this step leaves as it is, and were not run again.

An eighth was planted and not refused, and it is no mistake: `installed-sendable` asked for `Typed 66 interface
init_type w` where it says `Typed 67`. The trial and the build both pass with it, because the checker takes the
two for one type: `InitArgs` is less deep than either number, so both compute to the same statement about `w`.
Tried directly: a term of `Typed 66 interface init_type w` is accepted as one of `Typed 67 interface init_type
w`, and it is refused for `Typed 2` against `Typed 67`, and at 66 against 67 for a type that is a variable. So
the 67 in the lemmas of `proofs/Install.antt` is not a sharp number, and a plant that only changes it to another
depth that the type fits shows nothing.

### Numbers (after H7)

| File | Lines added | Lines removed |
|---|---|---|
| `proofs/Install.antt` | 8 | 23 |
| `proofs/Lib.antt` | 7 | 18 |
| `specs/Lib.antt` | 0 | 7 |
| `src/lib.rt` (contracts and comments) | 6 | 12 |

Two clauses, one predicate, one lemma and one answer are gone, and with `read_one`'s clause the tactic's own
proof of it. One answer changed in one step.

### Same bytes (after H7)

Only contracts, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default
path and 447,278 on the plain path as at H7, H6 and H4, before `wasm-opt`, and the release module is the same
176,664 bytes; all compared with `cmp`, on the ledger branch's tip before the change and after it.

### The checks (after H7)

On the ledger branch's tip `7b71b7124`, which has `wasm-backend` at `98a2873d7` merged in. `bazel build
//tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 323 pass, none run anew.
`tests/check.sh`: 397 ok. `canisters/check.sh`: 3713 ok, none failed. DFINITY's suite: 8/8 on the release
module. The same five were run on that tip before any change, with the same counts (43 of the 323 tests
ran anew there). The counts of tests and of cases are larger than at H7's second part (311 and 2852): they are
the new base's, the same before the change and after it.

## The metadata without its premises (after H7)

Candid's `enc-typed`, the converse of `enc-sent` that "For the Candid session (H7, second part)" asks for, is on
the ledger branch since `4295fdf29` (`candid/lemmas/Accepted.antt`):

```
enc-typed : (d : ℕ) (T : Types) (ty : «Type») (V : Values) (n : ℕ) (t : Tree) (bs : List ℕ) (c : ℕ)
  → unreserved T ≡ true → is_reserved ty ≡ false → Holds V n t → enc d T ty V n ≡ Some (bs, c)
  → Typed (suc d) T ty t × Small t
```

A node that the encoder takes at a type holds a tree of that type. With it `icrc1_metadata`'s clause `received`
loses its two premises, `specs.IsText token.now.name → specs.IsText token.now.symbol →`:

```
ensures received {
    (bytes : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.metadata_type
          (specs.metadata_tree token.now.name token.now.symbol token.now.decimals token.now.core.book.rules.fee)
}
```

The clause is stronger: a caller gets the same conclusion and owes nothing for it. No code changed. The
prover's trial passed at the first run.

Three lemmas carry it. `reply-typed` (`proofs/Sent.antt`) is of any reply of the interface: `Reply interface ty
t bytes` has the encoder's equation for a node that holds `t`, so by `enc-typed` at the encoder's 65 levels `t`
is `Typed 66 interface ty t` and `Small`. The table's condition, `unreserved interface ≡ true`, is `refl` by
computing; the type's, `is_reserved ty ≡ false`, is `refl` at a type that is written out. `metadata-texts`
(`proofs/Replies.antt`) reads two leaves of that: a reply of the metadata means `utf8 name ≡ true` and `utf8
symbol ≡ true`. And `metadata-received` hands `reply-typed`'s two parts to `typed-back`, which is Candid's
`enc-sent`, where it had `metadata-typed` and `metadata-small` with the two premises and the two ranges.

`typed-back` asks for `Typed 65` and is given `Typed 66`. The checker takes the two for one type at
`metadata_type` and `metadata_tree name symbol decimals fee`: the type is less deep than either number and the
tree is written out but for its four leaves, so both compute to the same statement about the leaves. That is
what "The proofs bite (after H7)" found of `InitArgs`. It is not so for a type or a tree that is a variable,
which is why `reply-typed` says 66 (Q10 below).

`metadata_reply`'s clause `written` keeps its two premises, and there they are needed: a name that isn't UTF-8
has no reply. `metadata-typed` and `metadata-small` stay for its answer.

### What the contracts don't say (after H7, the metadata)

One point less: "the metadata's `received` has two premises" of H7's second part is gone. What stands: one
statement over a canister's life; the minting account's owner as it was installed; and H7's own. (Of the
first, see "A token's invariant, and the canister's contracts (after H7)" below; of the second,
"Which account mints, in the invariant (after H7)".)

`reply-typed` is of any reply whose type isn't `reserved`, and no reply of the ledger has that type. Only the
metadata's clause needs it: the minting account's, the standards' and a transfer's reply were proved typed from
what the shell knows of them, without a premise.

### The proofs bite (after H7, the metadata)

Eleven mistakes were planted, one at a time, each run through the prover's trial and the tree put back with
`git checkout`. All eleven are refused, and the tree is clean after the last.

| # | Mistake | Refused at |
|---|---|---|
| C5 | code: `metadata_reply` writes the symbol where the name goes | `metadata_reply`: H5's answer and the answer of `written` |
| F3 | the metadata is rejected for the argument only | `icrc1_metadata`, `rejected`, both returns |
| F4 | the metadata is written whatever the symbol | `metadata_reply`, `written`, and `icrc1_metadata`, `rejected` |
| F16 | the metadata is received by a receiver of the standards' type | `icrc1_metadata`, `received` |
| F17 | the metadata is received at any fuel | `icrc1_metadata`, `received` |
| F18 | the metadata is received even where the method rejected | `icrc1_metadata`, `received`: its answer, and the early return (a goal) |
| F19 | spec: the metadata's tree has the fee under the key of the decimals | `metadata_reply`: H5's answer and the answer of `written` |
| Q8 | the name's UTF-8 is read at the entry of the decimals | `metadata-texts` |
| Q9 | Candid's lemma is called at 64 levels, where the encoder has 65 | `reply-typed` |
| Q10 | a reply's tree is typed 67 levels deep | `reply-typed` |
| Q11 | a reply's tree is typed whatever the type, `reserved` or not | `reply-typed`: `is_reserved ty ≡ false` is no `refl` for a variable |

F3 and F4 are H7's, run again. H7's F1, the clause without its premises, was "may be true and has no proof
here": it is the clause now. As before, an answer that no longer checks shows that the answer was of the
clause as it stood; that a planted clause is false is by reading (F16: the header names another type; F17: at
the fuel 0 nothing is received; F18: a reject has no such bytes; Q11: at `reserved` the encoder takes any
node). Q10 may be true, as a deeper `Typed` asks no more of a tree, and has no proof here: it shows that the
checker tells 66 from 67 where the type and the tree are variables, so the answer for the metadata stands on
computing and not on a loose comparison. The other plants of H7 and of the step before are of text that this
step leaves as it is, and were not run again.

### Numbers (after H7, the metadata)

| File | Lines added | Lines removed |
|---|---|---|
| `proofs/Sent.antt` | 12 | 0 |
| `proofs/Replies.antt` | 15 | 5 |
| `proofs/Lib.antt` | 3 | 5 |
| `src/lib.rt` (one clause and comments) | 9 | 10 |
| `../README.md` | 1 | 1 |

Two lemmas are new (`reply-typed`, `metadata-texts`), one lost its four premises (`metadata-received`), and one
answer is two lines shorter.

### Same bytes (after H7, the metadata)

Only a contract, proofs and comments changed. The ledger's module is the same 439,713 bytes on the default path
and 447,278 on the plain path as at H7, H6 and H4, before `wasm-opt`, and the release module is the same 176,664
bytes; all compared with `cmp`, before the change and after it.

### The checks (after H7, the metadata)

The step was written on the ledger branch's tip `4295fdf29`, and its commit was moved onto `096c0c268` when the
branch took `wasm-backend` at `456e5d7ce`, which changes none of the ledger's files. On `096c0c268` with the
change: `bazel build //tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 329 pass, none run anew.
`tests/check.sh`: 397 ok. `canisters/check.sh`: 4098 ok, none failed. DFINITY's suite: 8/8 on the release
module. The same five were run on `096c0c268` before the change, with the same counts (49 of the tests ran anew
there), and on `4295fdf29` before the change, where there were 323 tests and 3713 cases. The planted mistakes
were run on both tips, and are refused for the same reasons.

## A token's invariant, and the canister's contracts (after H7)

"One statement over a canister's life" of H7's second part has two halves. That every token is one whose replies
Candid can carry is said now, as the invariant of the type `Token`. That the token of one call is the token that
the call before left is not said, and can't be yet (below).

### The invariant

```
pub struct Token {
    name: Vec<u8>, symbol: Vec<u8>, decimals: u64,
    minter_owner: Vec<u8>, minter_subaccount: Option<Vec<u8>>,
    core: Ledger,
    ghost sendable: { (utf8 name ≡ true) × (utf8 symbol ≡ true) × (decimals < 256) },
}
```

A `ghost` field states a type's invariant: code that makes or changes a token proves it, and code that has one
may assume it. The core's `Book` has two such fields. This one is `Sendable` of H7's second part, moved from a
clause of `install` to the type.

Three places prove it. `open` is the only code that writes `Token { … }`. It gets the goal
`invariant_of-result-2`, which is false of arguments that nothing is known of, so it asks for the three facts.
`token_of`, its only caller, asks for the same of its `InitArg`:

```
fn open(name, symbol, decimals, fee, minter_owner, minter_subaccount) -> Option<Token>
    requires sendable { (utf8 name ≡ true) × (utf8 symbol ≡ true) × (decimals < 256) }
fn token_of(arg: InitArg) -> Result<Token, &'static [u8]>
    requires sendable { (utf8 arg.name ≡ true) × (utf8 arg.symbol ≡ true) × (arg.decimals < 256) }
```

Both are private and each has that one caller, so no caller outside the crate owes more than before. `install`,
which is public and asks nothing of its bytes, proves `token_of`'s (`install-token_of-requires-clause-sendable`
in `proofs/Lib.antt`) as it proved its clause `sendable` before: Candid's `received-typed` at the fuel 66, then
`init-sendable`. And `mint_initial` and `icrc1_transfer`, which have a `&mut Token`, get goals named
`invariant_of-token` for their returns. The tactic proves them: neither writes one of the three fields.

### The four queries

With the invariant, the clause `rejected` of `icrc1_name`, `icrc1_symbol`, `icrc1_decimals` and `icrc1_metadata`
is that of the other four queries:

```
ensures rejected {
    (text : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reject text → specs.Unaccepted fuel argument text.now
}
```

A reject is the decoder's, for the argument alone, whatever token the function is handed. The answers read the
invariant of that token (`known.ranges.token-invariant.sendable`) and give it to the writer's clause `written`:
there is a reply, where the clause supposes a reject.

What goes: the specs `Sendable`, `TextRejected`, `DecimalsRejected` and `MetadataRejected`; `install`'s clause
`sendable`; and in `proofs/Install.antt` the seven lemmas `minted-kept`, `installed-sendable`, `sendable-kept`,
`sendable-name`, `sendable-symbol`, `sendable-decimals` and `sendable-metadata`, which carried the three facts
from an install over each transfer to each query, one step at a time and by the caller's hand. The type does
that now, and the prover checks it wherever a token is changed, not only where those lemmas were used.
`init-sendable` stays.

### The canister's functions

`ledger_canister` had no contract. Its eleven functions have 32 clauses now, in the words of a new
`ledger_canister/specs/Lib.antt`. Each is of one call, and true whatever the thread local holds.

| Function | `Reply bytes` | `Reject text` | `Trap text` |
|---|---|---|---|
| the seven queries of a token without arguments | `Replied`: the argument is a Candid message without arguments, and a receiver of the reply's type gets the shell's tree of some token | `Rejected`: `text` is `not_ready`, or the shell's `Unaccepted` | never |
| `icrc1_supported_standards` | `StandardsReplied`: the same with the standards' tree, which is no token's | `Rejected` | never |
| `icrc1_balance_of` | `BalanceReplied`: the shell's `BalanceReply` of some token | `BalanceRefused`: `not_ready`, or the shell's `BalanceRejected` | never |
| `icrc1_transfer` | `TransferReplied`: the shell's `Answered` from some token to some token, for some caller of at most 29 bytes and some time | `TransferRefused`: `not_ready`, or the shell's `TransferRejected` for some such caller | only with the text `caller_too_long` |

And `install`: `Ok` only where the argument makes some token (`Installed`, the shell's `Made`), and `Err text`
with the shell's `NotMade` for the argument. `not_ready` and `caller_too_long` are the bytes of "the ledger is
not initialized" and of "caller too long", written out, as a contract can't name a constant that is a text.

"Some token" is

```
Whole token = (utf8 token.name ≡ true) × (utf8 token.symbol ≡ true) × (token.decimals < 256)
Held P = (token : Token) × Whole token × P token
```

with the invariant's three facts written again. The shell says each clause of the token that it is handed; here
that is the token that the thread local gave, which no clause can name.

The default tactic proves 30 of the 32 from the shell's clauses and the invariant of the token that was taken.
The two of a transfer have answers (`ledger_canister/proofs/Lib.antt`): they name the caller and the time of the
host's message, whose caller has at most 29 bytes by `host`'s contract, and the token after the transfer has the
invariant as the shell's reply says that its name, symbol and decimals are as they were (`Kept`). The crate now
names Candid as a dependency in its `BUILD.bazel`, for the specs.

### What the contracts don't say (after H7, the invariant)

- **The state between calls.** No contract says that the state that one call put is the state that the next
  takes. The thread local of `access` has no model: the macro's `replace` has no contract, and the library's
  `ThreadLocal<T>` owns a value of which its model says nothing (`ghost Value = { Unit }` in
  `library/os/src/thread_local.rt`). Saying it needs that model in the library, which is not the ledger's file
  and means building the compiler anew; and under it, that a canister's memory at the start of a call is its
  memory at the end of the last one, which is the platform's and the backend's to say. So a function here that
  didn't put the state back would break no contract (T21 below). (The functions are handed the state since
  "The state, handed to the proved functions (after H7)" below, and their contracts name it.)
- **Which token.** `Held` says "some token with the invariant". So `NameReplied` and `SymbolReplied` say the
  same in effect: a receiver of a text gets a text that is UTF-8, as a token with any such name exists. The
  clauses say what shape a reply has and that the argument was a Candid message; whose name it is they don't.
  (That the two are the same is by reading. The prover wasn't asked to show it, and the default tactic doesn't
  find the other token: T9 below.)
- **No state.** `not_ready` is a case of every reject. The canister doesn't get there, as `canister_init` runs
  `install` and no upgrade to the module succeeds, but that is of the entry file and of the order of the calls,
  and has no proof.
- **A trap's cause.** `trapped` says which text a trap has, not that the caller was longer than 29 bytes: `host`'s
  contract says only that a message's caller is short.
- **The minting account's owner as it was installed** is not in the invariant. As before, no reply needs it.
  (It is since "Which account mints, in the invariant (after H7)" below.)
- H7's other points stand, and the entry file `icrc1_ledger.rt` is not proved.

### The proofs bite (after H7, the invariant)

Twenty-one mistakes were planted, one at a time, each run through the prover's trial and the tree put back with
`git checkout`. Twenty are refused. One is not, and it is the first point above.

| # | Mistake | Refused at |
|---|---|---|
| T1 | code: minting an initial balance sets the decimals to 300 | `mint_initial`: `invariant_of-token` (and `minted`) |
| T7 | code: a transfer appends a byte to the token's name | `icrc1_transfer`: four goals `invariant_of-token…` (and the three of `rejected`) |
| T2 | `open` asks nothing | `open`: `invariant_of-result-2` |
| T3 | `token_of` asks only for decimals below 257 | `token_of`: `open`'s `requires` |
| T5 | the invariant has the decimals below 257 | the answer of `icrc1_decimals`, `rejected` |
| T6 | the invariant has the decimals below 255 | `open`: `invariant_of-result-2` (and the answer of `icrc1_decimals`) |
| T11 | the invariant says nothing of the symbol | the answers of `icrc1_symbol`, `icrc1_decimals` and `icrc1_metadata`, `rejected` |
| T8 | proof: `install`'s answer reads the argument at the fuel 65 | `install-token_of-requires-clause-sendable`: `omega`, for `65 < 65` |
| T4 | specs: `Rejected` without `not_ready` | the eight queries, `rejected`, at the return for no state |
| T16 | specs: `not_ready` is one byte shorter | all ten methods, `rejected`, at the return for no state |
| T15 | specs: `caller_too_long` ends in another byte | `icrc1_transfer`, `trapped` |
| T14 | the canister's transfer never traps | `icrc1_transfer`, at the return for no message |
| T17 | specs: a replied transfer's caller has at most 28 bytes | the answer of `icrc1_transfer`, `replied` |
| T18 | `icrc1_balance_of` is rejected as a query without arguments is | `icrc1_balance_of`, `rejected` |
| T19 | `icrc1_fee` replies as `icrc1_decimals` does | `icrc1_fee`, `replied` |
| T10 | specs: `Whole` has the decimals below 255 | `install`, `made`; `replied` of the seven queries and of `icrc1_balance_of`; the transfer's answer |
| T20 | code: `install` gives `Ok` also where the shell made no token | `install`, `made`, at that return |
| T24 | specs: `Installed` is of another argument's bytes | `install`, `made` |
| T23 | proof: the token after a transfer has the invariant as the token before had it, with nothing of the reply | the answer of `icrc1_transfer`, `replied` |
| T9 | code: the canister's `icrc1_name` calls the shell's `icrc1_symbol` | `icrc1_name`, `replied` |
| T21 | code: the canister's `icrc1_fee` doesn't put the state back | **not refused**: the trial passes, and so does a build of the crate with its proofs |

T21 is a real mistake: after one call of that `icrc1_fee` the ledger would answer "the ledger is not
initialized" to every call. No contract here is of two calls, so none sees it. The canisters' cases call other
methods after `icrc1_fee`, so they would; they were not run with the plant. T9 is refused, but not because its
clause is false of the planted code (see "Which token" above): the tactic doesn't make another token. In the
trial before this step, where the canister crate had only a reject's clause, the same plant was accepted. That
a planted clause is false is by reading for the others (T4, T16: before an install the text is the 29 bytes;
T14: `host::message()` may give `None`; T17: a principal may have 29 bytes; T18: an account without a key is
rejected; T19: the reply's header names `nat`, and the clause's receiver expects a `nat8`). T5 and T11 make the
invariant weaker, and then `rejected` is false of a token that they allow, one with 256 decimals or with a
symbol that isn't UTF-8. T6 makes it stronger than what `open` asks for. The plants of the steps before are of
text that this step leaves as it is, or of what it removed, and were not run again.

### Numbers (after H7, the invariant)

| File | Lines added | Lines removed |
|---|---|---|
| `ledger_shell/src/lib.rt` | 36 | 30 |
| `ledger_shell/specs/Lib.antt` | 1 | 23 |
| `ledger_shell/proofs/Lib.antt` | 40 | 67 |
| `ledger_shell/proofs/Install.antt` | 5 | 57 |
| `ledger_canister/src/lib.rt` | 111 | 16 |
| `ledger_canister/specs/Lib.antt` (new) | 108 | 0 |
| `ledger_canister/proofs/Lib.antt` | 30 | 0 |
| `ledger_canister/BUILD.bazel` | 2 | 0 |
| `../README.md` | 1 | 1 |

The shell has four specs, one clause and seven lemmas less, and two `requires` more. One answer is replaced,
four lose their two cases, and four lose an `inl`. The canister crate has 19 specs, 32 clauses and two answers,
where it had none.

### Same bytes (after H7, the invariant)

Only contracts, a ghost field, specs, proofs and comments changed. The ledger's module is the same 439,713 bytes
on the default path and 447,278 on the plain path as at H7, H6 and H4, before `wasm-opt`, and the release module
is the same 176,664 bytes; all compared with `cmp`, before the change and after it.

### The checks (after H7, the invariant)

On the ledger branch's tip `3b7250ad6` with the change: `bazel build //tools/wasm/canisters/...` passes.
`bazel test //tools/wasm/...`: 329 pass, none run anew. `tests/check.sh`: 397 ok. `canisters/check.sh`: 4098
ok, none failed. DFINITY's suite: 8/8 on the release module. The same five were run on `3b7250ad6` before the
change, with the same counts.

## Which account mints, in the invariant (after H7)

Two points about the minting account were open. H5's: "which account the minting account is", as the reply is of
the key in the ledger's rules, and that this key is the install's and that a key gives its account back were
"not put together". And H7's, said again at the invariant: the minting account's owner as it was installed was
not in the invariant. A second part of the invariant of the type `Token` says both.

### The invariant's second part

```
pub struct Token {
    name: Vec<u8>, symbol: Vec<u8>, decimals: u64,
    minter_owner: Vec<u8>, minter_subaccount: Option<Vec<u8>>,
    core: Ledger,
    ghost sendable: { (utf8 name ≡ true) × (utf8 symbol ≡ true) × (decimals < 256) },
    ghost minter: { key_of minter_owner minter_subaccount ≡ Some core.book.rules.minter },
}
```

The key in the core's rules, which the core mints from and burns to, is the key of the minting account as the
token has it. That is more than the owner's bound, which is what the point named. By the core's `key-some` an
account with a key has an owner of at most 29 bytes and a subaccount, if it has one, of 32; and the equation
says which key it is.

The same three places prove it, and the tactic takes all six goals: no answer is by hand. `open`
(`invariant_of-result-2`) has it from the contracts of the core's `key_of` and `Ledger::open`: it makes the
rules from that key, and gives no token where the account has none. So nothing more is asked of a caller: no
`requires` was added or made stronger. `mint_initial` (`invariant_of-token`) and `icrc1_transfer` (four goals
`invariant_of-token…`) write neither field, and the core's `transfer`, which they call, leaves the rules as they
are: `Transferred` says `new.book.rules ≡ old.book.rules` of a transfer that is counted, and `new ≡ old` of
every other.

### The minting account's reply

`icrc1_minting_account` has one clause more, and the specs one tree more:

```
ensures as_it_came {
    (bytes : _) (fuel : ℕ) → 65 < fuel → result ≡ types.Reply bytes
      → specs.Received fuel bytes specs.maybe_account_type
          (specs.minter_fields_tree token.now.minter_owner token.now.minter_subaccount)
}

minter_fields_tree owner subaccount = Tree.Present (account_tree owner (or_zeros subaccount))
```

A receiver of an `opt Account` gets the account of the token's own two fields: that owner, with that subaccount
unless it is missing or all zeros. (`or_zeros` makes a missing subaccount 32 zeros, and `account_tree` sends a
subaccount of zeros as none. The two are one account, and the reply doesn't tell them apart.) The clauses
`replied` and `received`, of the account of the rules' key, are as they were. The answer,
`icrc1_minting_account-returns-clause-as_it_came` in `../ledger_shell/proofs/Lib.antt`, makes `received`'s
statement again, reads the invariant of the token that the function was handed
(`known.ranges.token-invariant.minter`), and rewrites by the core's `account-of-key`:
`key_of owner sub ≡ Some key → account_of key ≡ (owner, or_zeros sub)`.

With H2's `Made` (the token that `install` makes is the argument's token opened, which has the argument's two
fields, and then its mints, each of which keeps them) and `Kept` (a transfer leaves them), the account that the
query replies with is the one that the install argument named. That chain is by reading: each link is a clause,
and no statement joins them over the mints and the calls (below).

### The core's lemmas, where the shell can import them

A crate's `proofs/` don't reach another crate, and its `lemmas/` do. So `ledger_core/proofs/Keys.antt` is
`ledger_core/lemmas/Keys.antt` now, with no line changed, and a new `ledger_core/specs/Lemmas.antt` names the
modules, as Candid's does: the lemmas are `Rattle.ledger_core.specs.Lemmas.Keys`. The shell's answer takes
`account-of-key` from there.

`lemmas/Rules.antt` is new, 35 lines: `transferred-rules`,
`Transferred old new request now result → new.book.rules ≡ old.book.rules`, by the cases of `Decided`,
`Deduped` and `Counted`. The canister crate's answer needs it (next).

### The canister's crate

`Whole`, which is the invariant written again for "some token", has the fourth fact:

```
Whole token =
    (utf8 token.name ≡ true) × (utf8 token.symbol ≡ true) × (token.decimals < 256)
    × (key_of token.minter_owner token.minter_subaccount ≡ Some token.core.book.rules.minter)
```

So every clause of `ledger_canister` that is of some token is of one whose minting account has the rules' key.
The tactic still proves 30 of the 32 clauses. The answer of a transfer's `replied` proves the fourth fact of the
token that is put back, by hand: a function that hands on a `&mut Token` is given the invariant of the token
before the call (`known.deref_mut-token.range-invariant`) and nothing of the token after it. So the answer takes
the two fields from the reply's `Kept` and the rules from its `Handled`, by `handled-rules` (in
`../ledger_canister/proofs/Lib.antt`, over the core's `transferred-rules`). The crate names `ledger_core` as a
dependency now, for `key_of` in its specs.

`MinterReplied` is as it was: the account of the rules' key of some token with the invariant. `as_it_came` has
no twin in this crate.

### What the contracts don't say (after H7, the minting account)

- **The state between calls** stands, as at the invariant. `as_it_came` is of the token that the shell is
  handed. That this is the token that `install` made, with the transfers since, no contract says. (The next
  section says it.)
- **The install argument's account, in one statement.** `Made`, `Kept` and `as_it_came` are three clauses. No
  lemma here chains them from an install's argument over its mints and the transfers since to a reply. (For the
  name, the symbol and the decimals H7's second part had such lemmas, by hand, and they went with the invariant.)
- **A subaccount of 32 zeros, or none.** The reply doesn't tell the two apart, and so the clause doesn't: a
  receiver can't learn which of them the install argument had. They are one account in ICRC-1.
- **The owner's bound as a fact of its own.** `length minter_owner ≤ 29` is not written in the invariant. It
  follows from the key's equation by `key-some`, and no function reads it.
- **At the canister, which account.** `MinterReplied` says "the account of the rules' key of some token whose
  minting account has that key". That this account is the token's two fields follows by `account-of-key`; the
  prover wasn't asked to show it for this crate.
- The other points of the invariant's section stand (no state, a trap's cause), as do H7's, and the entry file
  `icrc1_ledger.rt` is not proved.

### The proofs bite (after H7, the minting account)

Eleven mistakes were planted, one at a time, each run through its crate's trial, and the tree put back with
`git checkout`. All eleven are refused.

| # | Mistake | Refused at |
|---|---|---|
| M1 | the invariant has the key of the owner without the subaccount | `open`: `invariant_of-result-2`; and the answer of `as_it_came` |
| M2 | the invariant says only that the owner has at most 29 bytes | the answer of `as_it_came`: the fact that it reads is no key's equation |
| M3 | code: `open` makes the rules from the key of the owner without the subaccount | `open`: `invariant_of-result-2` and `some` |
| M4 | code: a new function without a contract drops the token's minting subaccount | that function: `invariant_of-token` |
| M5 | code: a new function without a contract opens the core again under a key of zeros | that function: `invariant_of-token` |
| M6 | code: minting an initial balance drops the token's minting subaccount | `mint_initial`: `invariant_of-token` and `minted` |
| M7 | `as_it_came` is of the owner's account without the subaccount | the answer of `as_it_came` |
| M8 | specs: `minter_fields_tree` has the owner and the subaccount swapped | the answer of `as_it_came` |
| M9 | lemma: a transfer that is counted leaves the whole book as it was | `counted-rules`: `grind` finds no proof |
| M10 | proof: the canister's transfer answer without the lemma on the rules | the answer of `icrc1_transfer`, `replied` |
| M11 | specs: `Whole` has the key of the owner without the subaccount | `install`, `made`; `replied` of the seven queries of a token and of `icrc1_balance_of`; the transfer's answer |

M4 and M5 are what only the invariant sees: a function that has no contract of its own can't leave a token
whose minting account and rules disagree. M3 and M6 break a clause that was there before as well. M2 is the
invariant that the point named: it holds, but the reply's clause doesn't follow from it.

Two were planted twice. M10 first took `rules` only off the list of `cc`, and was accepted: `cc` also reads what
is in scope, and the `let` of the lemma was still there. Without the `let` it is refused. M11 was first refused
for a `None` that its file didn't import, which is no verdict on the plant; with the import it is refused at the
goals above. That a planted statement is false is by reading for M1, M7, M8 and M11 (a token may have a
subaccount; an owner is no subaccount) and M9 (a transfer changes balances). The plants of the steps before
were not run again.

### Numbers (after H7, the minting account)

| File | Lines added | Lines removed |
|---|---|---|
| `ledger_shell/src/lib.rt` | 19 | 4 |
| `ledger_shell/specs/Lib.antt` | 6 | 1 |
| `ledger_shell/proofs/Lib.antt` | 20 | 1 |
| `ledger_core/lemmas/Keys.antt` (moved from `proofs/`) | 0 | 0 |
| `ledger_core/lemmas/Rules.antt` (new) | 35 | 0 |
| `ledger_core/specs/Lemmas.antt` (new) | 8 | 0 |
| `ledger_core/specs/Lib.antt` | 3 | 0 |
| `ledger_core/proofs/Lib.antt`, `proofs/Identity.antt` | 1 | 2 |
| `ledger_canister/specs/Lib.antt` | 8 | 3 |
| `ledger_canister/proofs/Lib.antt` | 23 | 6 |
| `ledger_canister/BUILD.bazel` | 2 | 0 |
| `../README.md` | 1 | 1 |

One ghost field, one clause, one spec and one answer more in the shell; four lemmas more in the core, in a file
that another crate can import; one lemma more and one answer longer in the canister crate. No `requires`, no
axiom, no unproved module.

### Same bytes (after H7, the minting account)

Only a ghost field, a contract, specs, lemmas, proofs and comments changed. The ledger's module is the same
439,713 bytes on the default path and 447,278 on the plain path, before `wasm-opt`, and the release module is
the same 176,664 bytes; all compared with `cmp`, before the change and after it.

### The checks (after H7, the minting account)

On the ledger branch's tip `529d7ae55` with the change: `bazel build //tools/wasm/canisters/...` passes.
`bazel test //tools/wasm/...`: 329 pass, none run anew. `tests/check.sh`: 397 ok. `canisters/check.sh`: 4098
ok, none failed. DFINITY's suite: 8/8 on the release module. The same five were run on `529d7ae55` before the
change, with the same counts.

## The state, handed to the proved functions (after H7)

Since the invariant, the first point of "What the contracts don't say" was the state between calls: no contract
said that the state that one call left is the state that the next one finds. The library's thread local has no
model, and giving it one is a change of the library, which stays as it is. So the proved crate has no global
any more. Each of `ledger_canister`'s eleven functions is handed the state as a parameter, and the unproved
entry file keeps it between calls. A contract now names the state before a call and the state after it, and the
specs put the calls of a canister's life one after the other.

Done on the minting account's step merged with the ledger branch's tip `e99a80116`. No file under
`rattle/compiler` or `rattle/library` changed.

### The functions

The state is an `Option<Token>`: `None` until an install has made a token.

```
pub fn install(state: &mut Option<Token>, argument: Vec<u8>) -> Result<(), &'static [u8]>
pub fn icrc1_name(state: &Option<Token>, argument: Vec<u8>) -> Answer        // and the other eight queries
pub fn icrc1_transfer(state: &mut Option<Token>, argument: Vec<u8>) -> Answer
```

A query gets the state by `&`: that it leaves the state is the type's to say, and its clauses speak of
`state.now`. An install and a transfer get it by `&mut`, and their clauses speak of `state.old` and `state.new`.
A query's body is `let Some(token) = state else { return Answer::Reject(NOT_READY); };` and the shell's function
on `token`. The transfer reads the host's message first, as before, and lends the shell the token inside the
state. Nothing is taken out and put back, so the `Box` around the token is gone, and so are the crate's
dependencies on `access` and `os`.

The eleven functions have 33 clauses, in the words of `ledger_canister/specs/Lib.antt`:

| Function | `Reply bytes` | `Reject text` | `Trap text` |
|---|---|---|---|
| the seven queries of a token without arguments | `Replied`: the argument is a Candid message without arguments, and a receiver of the reply's type gets the shell's tree of the token that the state holds | `Rejected`: the state holds no token and `text` is `not_ready`; or it holds one, and the shell's `Unaccepted` | never |
| `icrc1_supported_standards` | the same with the standards' tree, which is no token's; it is still given only where the state holds a token | `Rejected` | never |
| `icrc1_balance_of` | `BalanceReplied`: the shell's `BalanceReply` of the token that the state holds | `BalanceRefused`: no token and `not_ready`; or a token, and the shell's `BalanceRejected` | never |
| `icrc1_transfer` | `TransferReplied`: the state held a token and holds a token now, both with the invariant, and the shell's `Answered` from the first to the second, for some caller of at most 29 bytes and some time | `TransferRefused`: the state is as it was; and it holds no token and `text` is `not_ready`, or it holds one, and the shell's `TransferRejected` for some such caller | only with the text `caller_too_long`, and the state is as it was |

The transfer has a fourth clause, `Stepped`, of every answer: the state is as it was, or the transfer replied.
And `install`: `Ok` only where the state now holds the token that the argument makes (`Installed`, the shell's
`Made`), and `Err text` with the shell's `NotMade` for the argument and the state as it was.

```
Held state P = (token : Token) × (state ≡ Some token) × Whole token × P token
Refused state text reason = ((state ≡ None) × (text ≡ not_ready)) ⊎ Held state (λ token. reason)
```

`Held` had no state before, and said "some token with the invariant". Now it is of the token that the function
was handed. `Refused` says which text a reject has for a state without a token: `not_ready`. Every other reject
is of a token that the state holds. That a query of a state without a token is a reject at all is by reading the
clauses, and no lemma states it: a reply is of a token that the state holds, and a query never traps.

The default tactic proves 30 of the 33. The three of the transfer's last return have answers
(`ledger_canister/proofs/Lib.antt`). `replied` and `rejected` name the host's message and the two tokens.
`stepped` goes by the three cases of the shell's answer, which is never a trap. The token after a transfer has
the invariant without a lemma now: the shell was lent the token inside the state, and the prover knows the
invariant of what such a borrow gives back (the fact `ranges-returned-state-field-0`). Through the `Box` it gave
nothing of the token after the call, and the proof rebuilt the invariant from `Kept` and the rules; that part
of the proof went.

### The entry file

`../icrc1_ledger.rt` keeps the state:

```
static STATE: State<Option<Token>> = State::new(None);

fn query(method: impl FnOnce(&Option<Token>, Vec<u8>) -> Answer) {
    let argument = collected();
    respond(STATE.with(|state| method(state, argument)));
}
```

and `update`, the same with `&mut`. `canister_init` calls `install` inside `STATE.with` and traps on an `Err`.
Each query's export is `query(ledger_canister::icrc1_X)`, and the transfer's is
`update(ledger_canister::icrc1_transfer)`. `ic0::State<T>` is the `RefCell` in a static that the other canisters
here use (`../ic0.rt`); its `with` hands out a `&mut T`, which is what the proved functions take. The two
helpers are generic over the method's function. A parameter that is a function pointer was tried first: the
backend refuses the call through it ("unsupported MIR: an indirect call").

So the stored state is the plain static `STATE` of the crate `icrc1_ledger`, of the type
`ic0::State<Option<ledger_shell::Token>>`: no thread local and no `Box`. Before, it was the thread local `STATE`
of `ledger_canister` (`ledger_canister::STATE::SLOT`), of the type `Option<Box<Token>>`. The two upgrade hooks
are as they were.

### A canister's life

```
Stepped old new argument =
    (new ≡ old) ⊎ ((fuel : ℕ) × (bytes : List ℕ) × TransferReplied old new fuel argument bytes)

Lived first [] last = last ≡ first
Lived first (argument ∷ rest) last = (next : Option Token) × Stepped first next argument × Lived next rest last
```

`Lived first arguments last` says that from the state `first` the calls of a life left the state `last`, each
call handed the state that the one before left. Only the transfers are in the list, by their arguments: a query
leaves the state by its type, and an install that fails by its clause. `Stepped` is the transfer's fourth
clause.

`ledger_canister/proofs/Life.antt` proves, from the words of the contracts:

- `life`: if an install of the bytes `argument` succeeded and left the state `first` (`Installed`), and
  `Lived first arguments last`, then the bytes are received as an install argument `arg`, and `last` holds a
  token with the invariant that is `Named arg`: its name, symbol, decimals, fee, and its minting account's owner
  and subaccount are the argument's. Every start of a life is a life, so this is of every state of a life.
- `name-for-good`, `symbol-for-good`, `decimals-for-good`, `fee-for-good`: after any life, what `icrc1_name`,
  `icrc1_symbol`, `icrc1_decimals` and `icrc1_fee` reply is received as the field that the install's argument
  named. Each puts three contracts together: the install's, the transfer's and the query's.
- `held-of`: a clause of the token that a state holds is of any token that the state is known to hold. With it,
  a query's clause on the state that a transfer left is of the token `after` of `TransferReplied`.
- Under these: `made-named` (the token that an install makes is named as its argument, as the mints leave the
  rules and all of the token but its core), `stepped-named`, `lived-named`, and `handled-rules`, which moved
  here from `proofs/Lib.antt`.

### What this rests on

Not proved, and written in the head comments of `../icrc1_ledger.rt` and of `ledger_canister/src/lib.rt`:

- **The entry file hands each call the state that the call before left.** It is unproved. `STATE` is named in
  three places, `canister_init`, `query` and `update`, and each hands it to one function of `ledger_canister`.
- **The Internet Computer keeps a canister's memory from one message to the next, and undoes what a message
  that traps did to it.** So a trap leaves the state that the call before left, wherever it happens. A query's
  changes aren't kept either; a query here makes none.
- **`canister_init` runs once in a life.** `install` on a state that holds a token would replace the token.
  Nothing in the crate forbids that, and `Lived` has no install after the first.
- **The backend.** That the static is memory that the module reads back as it wrote it is the backend's to keep,
  as for all code that it compiles.

No proof refuses a mistake in the entry file (E1 below).

### What the contracts don't say (after H7, the state)

- **The caller and the time** of a transfer are still "some caller of at most 29 bytes and some time": nothing
  models the host.
- **A trap's cause**, as before.
- **The text alone.** For a state without a token a reject has the text `not_ready`. That a reject with those
  bytes is of a state without a token is not said: no clause says that none of the shell's rejects has them.
- **Balances and the supply over a life.** Each step of a life has the shell's `Answered`, and in it the core's
  `Transferred`. No lemma here adds them up over a life.
- **The minting account for good.** `Named` has the token's two fields of the minting account as the
  argument's, and the invariant has their key in the rules. No lemma like `name-for-good` was written for
  `icrc1_minting_account`: the canister's `MinterReplied` is of the rules' key, and the step from the key to the
  account is `account-of-key`, for a subaccount of zeros or none.
- **Upgrades.** Nothing here speaks of one. Both hooks trap, as before.
- The entry file `icrc1_ledger.rt` is not proved, and H7's other points stand.

### The proofs bite (after H7, the state)

Seventeen mistakes were planted in the proved crate, one at a time, each run through the crate's trial, and the
tree put back with `git checkout`. All seventeen are refused.

| # | Mistake | Refused at |
|---|---|---|
| P1 | code: a transfer empties the state after the shell has answered | the transfer's three answers: the state after the call does not hold the token after it |
| P2 | code: a transfer runs on a fresh ledger and leaves the state as it was | the answers of `replied` and `rejected`; and `rejected` at the plant's own return |
| P3 | code: an install that succeeds does not store the token | `install`, `made` |
| P4 | code: an install that fails empties the state | `install`, `refused` |
| P5 | code: a transfer that is rejected empties the state | the transfer's three answers |
| P6 | code: a transfer whose caller is too long empties the state before it traps | `icrc1_transfer`: `trapped` and `stepped` at that return |
| P7 | code: `icrc1_supported_standards` answers whatever the state | `replied` and `rejected` |
| P8 | code: a query takes the token out of the state | the compiler: "this place can't be borrowed as mutable" |
| P9 | code: `icrc1_name` says "the ledger is not initialized" of a state that holds a token | `icrc1_name`, `rejected` |
| P10 | code: `icrc1_name` gives a reject of the argument where the state holds no token | `icrc1_name`, `rejected` at that return |
| P11 | proof: the transfer's reply names the two tokens the other way round | the answer of `replied` |
| P12 | proof: after a reply the state is said to hold the token from before | `stepped-named` |
| P13 | proof: a step of a life is skipped | `lived-named` |
| P14 | specs: the same ledger later has the same core | `minted-same` and `answered-same`: `handled-rules` gives the rules, not the core |
| P15 | specs: a transfer always leaves the state as it was | the answer of `stepped`, and `stepped-named` |
| P16 | specs: a life without calls ends in any state | `lived-named` |
| P17 | contract: a rejected transfer is said to leave the state without a token | the answer of `rejected` |

P1 and P8 are T21 of the invariant's step, which no contract refused then: a function that loses the state. A
query can't even be written that way now. P2 is "which token": the shell's clauses held of the fresh ledger, and
the clause here asks for the token that the state held. P3 to P6 are what the clauses on `state.new` add. For
P1, P2, P5, P11 and P17 what is refused is the hand answer, which no longer fits; that no other answer exists is
by reading (the state after the call is not what the clause says of it).

P2 was also planted on the shape before, on `c07c67977` with the state in the thread local: the transfer takes
the token, runs the shell's transfer on a fresh token in a `Box`, and puts the old one back. With the two hand
answers reading the fresh token's facts (`deref_mut-fresh` for `deref_mut-token`, two names), the trial passes,
and so does a build of the crate with its proofs. So that shape accepted it, as it accepted T21.

One more was planted in the entry file. E1: `query` hands every query a state without a token, not `STATE`.
`bazel build //tools/wasm/canisters/...` passes, as nothing there is proved. DFINITY's suite ran none of its 8
tests on that module: it stops with "No standard is supported by the given ledger", and exits with 0.
`canisters/check.sh` was not run on it.

### Numbers (after H7, the state)

| File | Lines added | Lines removed |
|---|---|---|
| `ledger_canister/src/lib.rt` | 94 | 118 |
| `ledger_canister/specs/Lib.antt` | 100 | 56 |
| `ledger_canister/proofs/Lib.antt` | 43 | 35 |
| `ledger_canister/proofs/Life.antt` (new) | 167 | 0 |
| `ledger_canister/BUILD.bazel` | 2 | 6 |
| `../icrc1_ledger.rt` | 44 | 17 |

One clause more (33), three answers by hand where there were two, and seventeen lemmas in `Life.antt`, of which
`handled-rules` was there before. No `requires`, no axiom, no unproved module.

The module, in bytes:

| | default path | plain path | release (`wasm-opt -O3`) |
|---|---|---|---|
| Before | 439,713 | 447,278 | 176,664 |
| Now | 438,127 | 452,687 | 176,115 |

The release module is 549 bytes smaller. The plain path's is 5,409 bytes larger: by reading, not measured apart,
the two generic helpers are compiled once for each method there.

Instructions per transfer, release, PocketIC 15.0.0, measured as in "Numbers (H1)" with the same cases:

| | 5 accounts | 10,000 accounts |
|---|---|---|
| Before | 255,649 / 257,212 / 257,724 / 257,724 / 257,212 | 263,288 / 261,959 / 262,645 / 262,645 / 261,959 |
| Now | 253,864 / 255,427 / 255,939 / 255,939 / 255,427 | 261,503 / 260,174 / 260,860 / 260,860 / 260,174 |

| created_at_time, 5 accounts | 3 recorded: new / duplicate |
|---|---|
| Before | 298,662 / 286,528 |
| Now | 296,877 / 284,759 |

1,785 fewer per transfer, and 1,769 for the duplicate: 0.7 percent. The before row is the "After the merge" row
of H2's numbers, measured again. What the `Box` cost and what the thread local cost were not measured apart. A
cell without the `RefCell`'s count of borrows would save a check and two writes more for each call; it was not
tried, as it needs an `unsafe` line in the entry file.

### The modules changed (after H7, the state)

Code changed, so the ledger's modules are not the bytes of the steps before. The modules over the crates built
without proofs (`icrc1_ledger.unproved_core`) are the same bytes as the ledger's on both paths, compared with
`cmp`.

### The checks (after H7, the state)

On the change (the minting account's step merged with `e99a80116`, then this): `bazel build
//tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 343 pass, none run anew. `tests/check.sh`: 397
ok, none failed. `canisters/check.sh`: 4533 ok, none failed. DFINITY's suite: 8/8 on the release module. Before
the change, on that merge: the same counts, with 63 of the 343 run anew, and the modules of the steps before.
`vectors-spec.sh` was not run.

## Upgrades that keep the state (after H7)

The ledger's part of the upgrades' step 6 (`NOTES-upgrades-step-6.md`, "What the ledger needs", on the branch
`wasm-history` with the tool's other step notes), which tried it on a copy and left the ledger as it was. The
ledger's module is a kept module (`../../docs/upgrades.md`, "Kept modules"): an upgrade with `keep` hands the next
module the memory, and the balances, the supply, the count of the transactions and the recent transfers are what
they were. Three files carry it: the build file, the entry file and the cases.
No code of a proved crate changed.

### The module

```
LEDGER_KEEPS = ["icrc1_ledger::STATE"]
canister_module(name = "icrc1_ledger_wasm", canister = ":icrc1_ledger", keeps = LEDGER_KEEPS, kept = True)
```

which is `mir_to_wasm canister --kept --keep icrc1_ledger::STATE`. The plain path's module and the two over the
crates built without proofs are built the same way. The names of the targets are as they were, so
`icrc1_ledger_wasm` is the kept module from here on.

The word, not the mark `persist::Kept`: the state's type is `ledger_shell::Token`, of a proved crate, which
can't name the mark's crate, and the entry file can't give another crate's type the mark. The static is the entry
file's since the step before, so its name is `icrc1_ledger::STATE`, with no `::SLOT`: it is no thread local.

The dump (`mir_to_wasm dump-canister` with the same words) lists what the module keeps: 16 statics and thread
locals. Fifteen are the library's, of the heap and of the runtime. One is the ledger's:

```
kept: static icrc1_ledger::STATE, 312 bytes, aligned to 8, slot 12 at 1114208, by the command's word
kept: type of icrc1_ledger::STATE, fingerprint 749f32155ac3b8e3
kept:   t0 = ic0::State<t1>, 312 bytes, aligned to 8: (t31 at 0)
kept:   t1 = core::option::Option<t2>, 304 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t2 at 0)
kept:   t2 = ledger_shell::Token, 304 bytes, aligned to 8: (t3 at 0, t3 at 24, U64 at 48, t3 at 56, t6 at 80, t7 at 104)
```

and 31 lines more, down to the two maps of the core's `Ledger` and their nodes. The token is in the static
itself, with no `Box`; what the maps and the texts point to is in the heap, which the module keeps too. No static
of `ledger_canister`, `ledger_shell` or `ledger_core` is kept, as none holds state.

**The name and the type are for good once a kept ledger is installed.** A later module finds the static by the
name and takes it only with the same fingerprint. The fingerprint is of the whole type: a field more in `Token` or
in the core's `Ledger`, another key or value in a map, the library's layout of a map's node, or the compiler's
layout of any of them gives another one, and that module is refused the memory. `check.sh` has the fingerprint
written out, so a change that moves it fails there and is seen before a module is deployed. There is no way yet to
carry a state to another type: "What is not done" below.

### The hooks

```
#[unsafe(export_name = "canister_post_upgrade")]
pub extern "C" fn post_upgrade() {
    if STATE.with(|state| state.is_none()) {
        ic0::trap(b"post_upgrade: the memory has no ledger's state; install the ledger instead");
    }
}
```

`canister_pre_upgrade` is gone: it refused every upgrade of a ledger, and so the ones that keep the state.

`canister_post_upgrade` runs on the incoming module, after its start function has taken the memory. The tool's
start function takes the memory of any kept module that has no static in its way (`../../docs/upgrades.md`, "Kept
modules"), and an upgrade doesn't run `canister_init`. So a memory without the ledger's static would give a ledger
whose state holds no token, which rejects every call from then on. The hook asks that one thing and traps, and the
Internet Computer then keeps the canister as it was before the upgrade. It is the fourth place that names `STATE`,
and it only reads it.

### Five more builds, for the cases

| Module | What it is |
|---|---|
| `icrc1_ledger_two` | The ledger with one more method, `version`, which replies `two`. Kept, with the word. Its source is the entry file with `../icrc1_ledger_two.part` appended by a `genrule`, so the two can't drift apart. Its crate is `icrc1_ledger` again, by the target's name up to the dot (`icrc1_ledger.two`): a kept static is found by its name, which starts with the crate's. |
| `icrc1_ledger_wordless` | The ledger's crate in a kept module whose command lacks the word. Its state is in the module area, which every upgrade starts anew. |
| `icrc1_ledger_unkept` | The ledger's crate in a module without `--kept`, as the ledger was built before. |
| `icrc1_ledger_drops` | The ledger's crate in a kept module whose command has `--drop icrc1_ledger::STATE`: it takes a memory with that static and leaves the static out. |
| `counter_drops_ledger` | `counter`, another canister, in a kept module with the same `--drop`. |

### The cases

105 more cases in the ledger's part of `../cases.txt` (272, from 167; 1240 in the file, from 1135). The three
cases of the hooks that trapped are gone.

- **`L`**, the first ledger, with its accounts and the transfers of the last minutes: to version two and back.
  After each upgrade the balances and the supply are what they were, and a transfer with the time and the fields
  of one before the upgrade is a duplicate of it.
- **`L2`**: an upgrade to its own module, and the six cases that were there after the refused upgrades pass on
  the upgraded ledger.
- **`LU`**, a new ledger, through the sequence of step 6's trial: two transfers, an upgrade to the same module,
  the five queries of the token, a duplicate found, a transfer and a mint, an upgrade to version two, the
  duplicate found again, a burn, a day and two minutes (`advance 86520`), a transfer whose time is new again,
  which drops the old one from the front of the map of recent transfers, an upgrade back, and the duplicate of the
  new one found.
- **What is refused**, below, on `LU` and on six more canisters.

Who refuses what, as the cases show it. "The ledger" is the kept module with the word; the canister keeps its
module and its memory in every row but the last two.

| From | To | Option | Refused by | With |
|---|---|---|---|---|
| the ledger | the ledger | `replace` | the tool's guard | "kept: an upgrade to this module has to keep the memory of a kept module" |
| the ledger | the ledger | none | the Internet Computer | "Missing upgrade option" |
| the ledger | `icrc1_ledger_wordless`, `counter_kept` | `keep` | the tool's start function | "kept: the memory has a static that this module neither has nor drops: icrc1_ledger::STATE" |
| the ledger | `icrc1_ledger_unkept`, `upgrade_mark` | `keep` | the Internet Computer | "Invalid upgrade option" |
| the ledger | `upgrade_mark` | none | the Internet Computer | "Missing upgrade option" |
| the ledger | `icrc1_ledger_unkept` | `replace` | the ledger's hook | "post_upgrade: the memory has no ledger's state; install the ledger instead" |
| `upgrade_mark` | the ledger | `keep`, `replace`, none | the tool's guard | as above |
| `counter_kept` | the ledger | `keep` | the ledger's hook | as above |
| `icrc1_ledger_wordless` | itself, the ledger | `keep` | the ledger's hook | as above |
| `icrc1_ledger_unkept` | itself | none | the ledger's hook | as above |
| `icrc1_ledger_unkept` | the ledger | `keep` | the tool's start function | "kept: the memory has no record and is not new" |
| `icrc1_ledger_unkept` | the ledger | `replace` | the tool's guard | as above |
| the ledger | `icrc1_ledger_drops` | `keep` | the ledger's hook | as above |
| the ledger | `upgrade_mark` | `replace` | nobody | taken: the state is gone with the memory |
| the ledger | `counter_drops_ledger` | `keep` | nobody | taken: the memory is handed on, and the state is left out of it |

### What the ledger gave up, and what a deployed ledger can't do

- **The last two rows.** With `canister_pre_upgrade` trapping, no upgrade of a ledger succeeded without
  `skip_pre_upgrade`. Now a controller puts another module in the ledger's place, and the state is lost, in two
  ways: with `replace` and a module that is no kept module, whose own hook doesn't object; and with `keep` and a
  kept module of another canister whose command has `--drop icrc1_ledger::STATE`. The second was missing from
  these notes and from the entry file's comment until the review of pull request 52 named it; the last ten cases
  are for it. After it the memory is a kept canister's without the ledger's state, and the ledger's module is
  refused it by the hook. A module of the ledger with that `--drop` is refused by its own hook, and the tool
  refuses a command with `--drop` and `--keep` for one name: "--keep icrc1_ledger::STATE: the command drops this
  name too", run by hand on the ledger's crate. A reinstall lost the state before and does now. A
  `canister_pre_upgrade` can't tell an upgrade that keeps the state from these: it is told nothing of the option
  or of the next module.
- **A ledger installed from a module before this step** can't become a kept ledger with its state. Its own
  `canister_pre_upgrade` refuses every upgrade, and its memory has no record that a kept module takes
  (`icrc1_ledger_unkept` in the table). The first kept ledger is installed new.

### A life across an upgrade

`Lived first arguments last` ("A canister's life" above) is of the calls of one module. Over an upgrade that
keeps the memory, `ledger_canister/proofs/Life.antt` has one lemma more:

```
lived-then : Lived first before middle → Lived middle after last → Lived first (before ++ after) last
```

Two lives, one after the other, are one life. An upgrade with `keep` runs no function of the proved crates: the
start function is the tool's, and the hook reads whether the state holds a token. If the module after the upgrade
is handed the state that the last call before it left, the calls before and the calls after are one life, and
`life`, `name-for-good` and the others hold of it as of any: after any number of upgrades the state holds a token
with the invariant, named as the one install's argument. `canister_init` doesn't run at an upgrade, so "once in a
life" stands.

What that rests on, beyond "What this rests on" above, and none of it proved:

- **The upgrade hands the state on.** The Internet Computer hands the memory to the next module, and the tool's
  kept runtime finds the static and the heap in it. The cases test that; nothing models it.
- **The module after the upgrade is of these crates as they are proved.** The lemma is about one set of
  functions. A later version of the crates is another set, with its own proofs.
- **The fingerprint has no contracts.** It is of names, sizes and fields. `Token`'s invariant is in ghost fields
  and in the specs, which the module doesn't have. A later version whose `Token` has the same fields and another
  invariant would be handed the kept token, and its proofs would assume of that token what the module that made
  it never established. Nothing checks this. Whoever changes the invariant of `Token`, or of the core's `Ledger`
  under it, has to show that every token of the old invariant has the new one, or refuse the old memory.

### What it costs

The module, in bytes:

| | default path | plain path | release (`wasm-opt -O3`) |
|---|---|---|---|
| Before (no kept memory) | 438,127 | 452,687 | 176,115 |
| Now, the ledger | 326,851 | 341,940 | 181,453 |
| Now, `icrc1_ledger_unkept` | 438,189 | 452,821 | 176,116 |
| `icrc1_ledger_two` | 326,923 | 342,069 | 181,503 |
| `icrc1_ledger_wordless` | 326,988 | 342,085 | not made |

The release module is 5,337 bytes larger than the build without `--kept`: 3 percent. Before `wasm-opt` the kept
module is the smaller one. By the dump and not measured apart: the heap's statics, two of them of 82,432 and
32,768 bytes of zeros, are not in a kept module's data segment, which is 4,145 bytes, and `wasm-opt` packs the
zeros of the other.

Instructions per transfer, release, PocketIC 15.0.0, measured as in "Numbers (H1)" with the same cases, on a
scratch copy of the entry file built both ways:

| | 5 accounts | 10,000 accounts |
|---|---|---|
| Without `--kept` | 253,864 / 255,427 / 255,939 / 255,939 / 255,427 | 261,503 / 260,174 / 260,860 / 260,860 / 260,174 |
| Kept, with the word | 254,228 / 255,791 / 256,303 / 256,303 / 255,791 | 261,867 / 260,538 / 261,224 / 261,224 / 260,538 |

| created_at_time, 5 accounts | 3 recorded: new / duplicate |
|---|---|
| Without `--kept` | 296,877 / 284,759 |
| Kept, with the word | 297,303 / 285,203 |

364 more for a transfer without a time, and 426 to 444 more with one: 0.14 to 0.16 percent. The first row is the
"Now" row of the step before, to the instruction.

The kept copy was then upgraded to itself, at 5 and at 10,000 accounts. Both upgrades were taken, and the transfer
after it at 10,000 accounts cost 260,538, as the same transfer before. The scratch hook kept what
`ic0.performance_counter(0)` read at its end: 358 both times, so the hook walks no account. Whether that count has
the start function in it was not looked into, so it is not the cost of an upgrade, which was not measured.

### The cases bite

Eight mistakes were planted in the entry file or the build file, one at a time, and the ledger's cases run on
the default path: the 262 that there were before the ten of the `--drop`. No proof refuses any: both files are
unproved. `check.sh` was not run on them.

| | Planted | What happens |
|---|---|---|
| P1 | The hook checks nothing. | The build passes. 13 cases fail. The first: the upgrade of `counter_kept` to the ledger is taken, and that canister is a ledger without a token. |
| P2 | The hook's test the wrong way round. | 23 cases fail: every upgrade of a ledger is refused by the hook. |
| P3 | A `canister_pre_upgrade` that traps, left in. | 27 cases fail: every upgrade of a ledger is refused by it. |
| P4 | The word dropped from the build file. | 16 cases fail: the upgrade of `L` is refused by the hook, as no module keeps the state. |
| P5 | The static renamed in the entry file, the word as it was. | The build fails: "--keep icrc1_ledger::STATE: the module has no static or thread local of this name". |
| P6 | Version two has the static under another name, and its word names that. | 6 cases fail: the upgrade to version two is refused, "the memory has a static that this module neither has nor drops: icrc1_ledger::STATE". |
| P7 | Version two has one more number beside the token in the state. | 6 cases fail: "kept: a static of the memory has another size or alignment in this module: icrc1_ledger::STATE". |
| P8 | Version two has the state in a tuple of one, the same bytes under another type. | 6 cases fail: "kept: a static of the memory has another type in this module: icrc1_ledger::STATE". |

### What is not done

- **A state of another type.** A later ledger whose `Token` or `Ledger` has a field more, as one with allowances
  would, is refused the memory of this one (P7, P8). Carrying the state over needs a step that this change doesn't
  have: the old module writes the state out where the new one reads it, or the new one keeps the old static under
  its old type beside the new. Neither is written or tried.
- **The cost of an upgrade** in instructions, and an upgrade of a ledger larger than 10,000 accounts.
- **Another system than PocketIC 15.0.0.** The option of `dfx` in `../NOTES-deploy.md` was not run.
- **Balances over a life**, as before: no lemma adds the steps up, with or without an upgrade.
- The section "What the ledger needs" of `NOTES-upgrades-step-6.md`, on the branch `wasm-history`, describes the
  trial on a copy, with the state in a thread local of `ledger_canister`. That file is the upgrades' and was left
  as it is.

### Numbers (upgrades)

| File | Lines added | Lines removed |
|---|---|---|
| `../icrc1_ledger.rt` | 23 | 19 |
| `../icrc1_ledger_two.part` (new) | 12 | 0 |
| `../BUILD.bazel` | 88 | 8 |
| `../cases.txt` | 147 | 9 |
| `../check.sh` | 45 | 7 |
| `ledger_canister/src/lib.rt` | 2 | 2 |
| `ledger_canister/proofs/Life.antt` | 15 | 1 |

The two lines of `ledger_canister/src/lib.rt` are a comment, which said that no upgrade to the module succeeds.
The lemma is in a commit of its own. In `check.sh` the ledger moved from the modules built without `--kept` to the
kept ones, with version two, the build without the word and the two with the `--drop`; `icrc1_ledger_unkept` took
its place among the first; and one check was added, of the kept static's line, its type's first three lines, the
fingerprint on both paths, and the drop in the dumps of the two modules that have it.

### Same bytes (upgrades)

The modules over the crates built without proofs (`icrc1_ledger.unproved_core`) are the same bytes as the ledger's
on both paths, compared with `cmp`. They are not the bytes of the steps before: the module is a kept module.

### The checks (upgrades)

On the commit with the cases of the `--drop` (`7b17157b0`), the third of the change's code, cut from the merge
`3368ff8f0`: `bazel build //tools/wasm/canisters/...` passes. `bazel test //tools/wasm/...`: 353 pass, none run
anew. `tests/check.sh`: 397 ok, none failed. `canisters/check.sh`: 5576 ok, none failed: 4960 of them are the 1240
cases on four builds, and 616 the others. DFINITY's suite: 8/8 on the release module of the ledger, and 8/8 on that
of `icrc1_ledger_unkept`, run two commits before; the two modules are the same bytes since, compared with `cmp`.

On the two commits before the review, the same checks gave the same but for `canisters/check.sh`: 5515 ok, none
failed. The 61 more are the ten cases on four builds, eleven lines of `icrc1_ledger_drops` and ten of
`counter_drops_ledger`, which keeps no static and so has no line for the types.

Before the change, on that merge, this session ran the build, which passed, and `bazel test`: 353 pass, 73 run
anew. It did not run the two scripts or the suite there. The count of `canisters/check.sh` on that merge that was
reported from the merge's own checks is 5101: 380 fewer than the 5515 for 95 cases on four builds, and 34 fewer for
the eleven lines of each of the three kept modules and the one new check. `icrc1_ledger_unkept` has the five lines
that `icrc1_ledger` had. `vectors-spec.sh` and `tests/machine.sh` were not run.

## An upgrade that adds a kept static (version three)

Version three was taken out of the tree on 2026-12-26: see "Version three removed", the last section. This
section is what was done while it was there.

A trial before a ledger that runs is upgraded for the first time with something new in it: one more global beside
the state, here a count of transfers. The ledger's own module is as it was. What is new is a third version of it,
its cases and two builds, as version two was added for the upgrades that keep the state. No code of a proved crate
changed.

### Version three

`icrc1_ledger_three.part` has what the entry file lacks:

```
static TRANSFERS: State<u64> = State::new(0);
fn counted_transfer(state: &mut Option<Token>, argument: Vec<u8>) -> Answer
#[unsafe(export_name = "canister_query_transfer_count")]
```

The build makes version three's source of the entry file, so that the two can't drift apart. It appends the part,
as for version two, and it makes the entry point of `icrc1_transfer` call `counted_transfer`: one line of the entry
file, `update(ledger_canister::icrc1_transfer);`, becomes `update(counted_transfer);`. The rule fails if the entry
file doesn't have that line exactly once. The crate is `icrc1_ledger` again, by the target's name up to the dot
(`icrc1_ledger.three`), so the static's name is `icrc1_ledger::TRANSFERS`.

```
LEDGER_COUNT = ["icrc1_ledger::TRANSFERS"]
canister_module(name = "icrc1_ledger_three_wasm", canister = ":icrc1_ledger.three",
    keeps = LEDGER_KEEPS + LEDGER_COUNT, kept = True)
```

which is `mir_to_wasm canister --kept --keep icrc1_ledger::STATE --keep icrc1_ledger::TRANSFERS`. A second rule
writes version three's interface, `icrc1_ledger_three.did`: the ledger's with one line more,
`transfer_count : () -> (nat64) query;`.

`counted_transfer` calls the proved `ledger_canister::icrc1_transfer` and gives its answer on as it is. The reply
of `transfer_count` is written by hand: `DIDL`, no types, one `nat64`, eight bytes. Its argument is not read.

### What the count is

**It starts at 0 and counts from the upgrade on.** A kept module gives a static that the memory doesn't have its
first value (`../../docs/upgrades.md`, "Kept modules"), and the ledger's memory has none of this name. So after an
upgrade from the ledger the count is 0, whatever the ledger did before, and each transfer that succeeds from then
on makes it one more. It is not the number of the token's transactions. That number is `count` in the core's `Ledger`, which
the proved crates have no reader for, and a reader would be a change to them. (They have one since version four,
below.) Installed new, version three starts
at 0 too: the initial balances are the core's mints and no calls of the method.

**How it knows that a transfer succeeded.** The proved function answers with bytes. Every reply of
`icrc1_transfer` starts with the same header, as it carries the whole table of the interface's types, 23 of them:
273 bytes. The byte after it is the result's case, 0 for `Ok` and 1 for `Err`, the two in the order of their ids.
`counted_transfer` reads that one byte. Nothing proves the number 273 of the shell's writer; the cases hold it. A
change to the interface's table moves it, and the cases then fail, as the first planted mistake below shows.

A transfer that is rejected, or that replies with `Err`, leaves the count. A mint and a burn count: they are
transfers of the method that succeed.

### The dump

Version three keeps 17 statics and thread locals: the ledger's 16 with the fingerprints that they have there, and

```
kept: static icrc1_ledger::TRANSFERS, 16 bytes, aligned to 8, slot 13 at 1114216, by the command's word
kept: type of icrc1_ledger::TRANSFERS, fingerprint f5a9be2c602ca97f
kept:   t0 = ic0::State<U64>, 16 bytes, aligned to 8: (t1 at 0)
kept:   t1 = core::cell::ref_cell::RefCell<U64>, 16 bytes, aligned to 8: (t2 at 0, t3 at 8)
kept:   t2 = core::cell::UnsafeCell<U32>, 4 bytes, aligned to 4: (U32 at 0)
kept:   t3 = core::cell::UnsafeCell<U64>, 8 bytes, aligned to 8: (U64 at 0)
```

`icrc1_ledger::STATE` is at slot 12 with the fingerprint `749f32155ac3b8e3`, as in the ledger. The slots go by the
order of the names, so the library's `wasm_runtime::POOL` and the two thread locals are one slot further on than
in the ledger's module: 14, 15 and 16, from 13, 14 and 15. The start function finds each by its name, not by its
slot, and the cases show that the upgrade finds them.

### The cases

85 more in the ledger's part of `cases.txt` (357, from 272), on three canisters:

- **`LT`**, the ledger with a balance and two transfers, one with a time. `transfer_count` is no method of it.
  Upgraded with `keep` to version three: all ten queries of the ledger answer as before, and the count is 0. A
  duplicate of the transfer from before the upgrade, a transfer for more than the balance and a transfer that is
  rejected for its argument leave it at 0. A transfer, a mint and a burn make it 3, and the token's own indices go
  on from before the upgrade: 3, 4 and 5.
- **Version three onto itself:** the count is still 3, the balances and the supply are as they were, and the next
  transfer makes it 4.
- **The way back.** An upgrade with `keep` to the ledger, and to version two, is refused by the start function:
  "kept: the memory has a static that this module neither has nor drops: icrc1_ledger::TRANSFERS". The canister
  keeps version three, the state and the count. `icrc1_ledger_drops_count` is the ledger's crate in a module with
  `--drop icrc1_ledger::TRANSFERS --keep icrc1_ledger::STATE`: it is handed the memory, has the state, and
  `transfer_count` is no method again. From there version three once more starts the count at 0.
- **The whole way back.** The dropping module is taken once more, and onto itself, where the memory has no count
  to drop. From it the ledger is handed the memory that it was refused while the count was there: the state is as
  it was, and the next transfer has the next index. From the ledger the dropping module is taken too, and version
  two after it. Version three takes version two's memory as it takes the ledger's, and starts the count at 0.
- **`LN`**, version three installed new: the count is 0 after an install with an initial balance, 1 after a
  transfer, and the reply's bytes are `4449444c000178` and the eight of the number.
- **`lk`**, another kept canister: version three's hook is the ledger's and refuses its memory.

### What this says for a ledger that runs

- A later version can add a kept static: the upgrade is taken, the state is found, and the new static has its
  first value. What it should hold of the time before the upgrade it has to work out in `canister_post_upgrade`,
  from what it can read; this version reads nothing and starts at 0.
- Once that version runs, the earlier module is refused the memory. The way back is a build of the earlier
  version with `--drop` for the new static, and it loses the static's value. After that build the earlier module
  itself is taken again: the memory has no static in its way.
- This is an added static. A change to the type of one that is there, `STATE`'s above all, is still refused by
  the fingerprint. The upgrades' step 7 has a way for that, through stable memory and a module with `--restores`
  (`../../docs/upgrades.md`, "Stable memory"); the ledger has no save and no such word, and nothing of it was tried
  here.

### The cases bite (version three)

Four mistakes, one at a time, with the 68 cases that the step had first, on the default build, and the two files
put back, compared with
`cmp`. No proof refuses any of them: the entry file and the part are not proved.

| | Planted | Cases that fail |
|---|---|---|
| P1 | The case byte read at 272, not 273 | 8: the count stays 0 |
| P2 | Version three's module without `--keep icrc1_ledger::TRANSFERS` | 6: the count starts anew at each upgrade, and the ledger is not refused the memory |
| P3 | The build leaves the entry point of `icrc1_transfer` as it is | 8: the count stays 0 |
| P4 | Every reply counts, `Err` too | 6: the transfers that fail move the count |

### The module for the trial

Not in the tree: a built file. It is version three's release module with the interface section before the empty
last section, as `../NOTES-deploy.md` describes for the ledger ("The interface section on the kept module").

| | Bytes | SHA-256 |
|---|---|---|
| Release module, `wasm-opt -O3` of `icrc1_ledger_three_wasm` | 182,146 | `8410280ae2ed627c826527b439508356f590aab25a5a6aaae06937b2a1303ce0` |
| `icrc1_ledger_three.did` | 1,528 | `fa05afd5e57c2133244e652710a1f37b9bb5f3249f464b4e0e3883181ed10825` |
| The release module with the section `icp:public candid:service` of that `.did` | 183,703 | `eb43968c41f993c1ba3789b58a035362d3ba5d764649618a6212e5b07a7426c6` |

The trial was run here on PocketIC 15.0.0 with version three's cases: the ledger's release module with its
interface section (SHA-256 `f16f5cecded84dd39425c8833549fa27d801e7a15d3549d23d18a9820390e788`) as `icrc1_ledger`,
and the module of the last row as version three. All pass: the 68 that the step had first, and the 85 since, with
the dropping module and version two as release modules with the ledger's interface section too. DFINITY's suite
passes 8 of 8 on the module of the last row.
This session ran nothing on the Internet Computer itself; what another session reports of it is next.

### The trial on a network, as reported

Not run by this session: the session that plans the work ran it and reported it, with the three files of the
folder `deploy/three` of the branch `wasm-backend-icrc1-shell-counter-artifact`, which had the hashes above, and
the Candid section of each module equal to its `.did`.

On the Internet Computer, with icp-cli 1.11.0, on a throwaway canister that ran the kept ledger's module
(`f16f5cec…e788`) with two balances from its install:

- before the upgrade `transfer_count` is refused, as no method of the module;
- an upgrade with `--mode upgrade --wasm-memory-persistence keep` to version three is taken: the ledger's queries
  answer as before, and `transfer_count` answers 0;
- a transfer that fails for its funds leaves the count at 0;
- version three onto itself with `keep`: all as before, the count 0;
- back to the kept ledger's module with `keep`: refused with "kept: the memory has a static that this module
  neither has nor drops: icrc1_ledger::TRANSFERS", the module and the state as before;
- version three with `replace`: refused with "kept: an upgrade to this module has to keep the memory of a kept
  module";
- `icrc1_ledger_drops_count` with `keep`: taken, the queries as before and no `transfer_count`; version three
  again with `keep`: the count 0.

**No transfer that succeeds was made there**, so the count was not seen to move on the Internet Computer.

On a local network, with dfx 0.32.0 and the PocketIC that it brings, which is not 15.0.0: a transfer on the kept
ledger before the upgrade; after it the queries as before and the count 0; a transfer, a burn and a transfer with
a time each add one, to 3; a transfer short of funds and a duplicate add nothing; version three onto itself keeps
3; the way back is refused with the same words; the module that drops the count keeps the state, and version
three after it counts from 0. A mint was not in that run.

Reported later, the same way, of the throwaway canister on the Internet Computer: from version three with `keep`
to `icrc1_ledger_drops_count`, taken, the queries as before and no `transfer_count`; that module onto itself, as
before; then the kept ledger's module with `keep`, taken, where it was refused while the memory had the count;
and from the kept ledger's module to the dropping module, with no count in the memory, taken too. The cases have
that path since ("The whole way back", above).

And of another canister: a test ledger on the Internet Computer was installed new with the kept ledger's module
(`f16f5cec…e788`), without the count and with two initial balances in its install argument, which it answers with.
It is upgraded with `keep` from here on. **For that canister the name `icrc1_ledger::STATE` and its type, of the
fingerprint `749f32155ac3b8e3`, are fixed now:** a module with another type for it is refused its memory, as
"Upgrades that keep the state" says of any kept ledger once installed.

Later that day, reported the same way: that canister was upgraded with `keep` to version three, the module of the
last row of the table above (`eb43968c…26c6`). Its queries of the settings and of three balances answered as
before, and `transfer_count` answered 0; no transfer had been made on it since. Its memory has
`icrc1_ledger::TRANSFERS` from then on, with the type of the fingerprint `f5a9be2c602ca97f`: the ledger's own
module is refused it, and the way back is `icrc1_ledger_drops_count`. **So version three runs on a canister that
others can call**, and with it the count that is read from one byte of the reply: what "What is not done" says of
it, below, weighs more than it did for a build that only the cases ran.

### What is not done (version three)

- Nothing of version three is proved, and its test of a transfer's success rests on the layout of the reply.
  Version four, below, is the same ledger with the count under the proofs.
- The instructions of a transfer with the count were not measured.
- `BACKEND.md`, the backend's own document, counted the kept modules that `canisters/check.sh` checks; that file
  is the backend's and was not edited. It is whole on the branch `wasm-history`. The README's count is 51, from 49.

### Numbers (version three)

| Module | Default | Plain | Release |
|---|---|---|---|
| `icrc1_ledger` | 326,851 | 341,940 | 181,453 |
| `icrc1_ledger_three` | 327,962 | 344,088 | 182,146 |
| `icrc1_ledger_drops_count` | 326,891 | 341,980 | 181,630 |

Version three's release module is 693 bytes more than the ledger's. `cases.txt` has 1,511 cases, from 1,426.
`canisters/check.sh` has 51 kept modules, from 49, and one more check, of the two dumps.

### The checks (version three)

On the commit with the 85 cases, cut from the ledger branch at `7d3f5a9d7` with the commits of the deployment notes
between: the build with every proof passes; `bazel test //tools/wasm/...` 355 pass, none run anew;
`tools/wasm/tests/check.sh` 397 ok, none failed; `tools/wasm/canisters/check.sh` 6,741 ok, none failed. Of the
6,741, 6,044 are the 1,511 cases on four builds. On `7d3f5a9d7` the build passed and the three others gave 355, 397
and 6,378: the 363 more are the 85 cases on four builds, eleven lines for each of the two kept modules, and the one
new check. With the 68 cases that the step had first, the same checks gave the same but for the last: 6,673 ok,
none failed.

The ledger's ten modules are the bytes that they were at the first push of the upgrades that keep the state,
compared with `cmp`, and the modules built with and without the proofs are the same bytes on both paths. DFINITY's
suite was not run again on the ledger's module, whose bytes are the same; it was run on version three's module
with the interface section, above. `vectors-spec.sh` and `tests/machine.sh` were not run.

## The count under the proofs (version four)

Version three's count is unproved, and its test of a transfer's success reads one byte of the reply, at a place
that nothing proves. Version four is the same ledger with the same two kept statics, and with the count under the
proofs: whether a transfer succeeded is read off the state that the proved transfer left, and what a call does to
the count and what `transfer_count` replies have contracts.

What is new: a proved crate, `ledger_count`; version four's part of the entry file and its builds; a reader of the
number of transactions in the core and one in the shell, with a file of lemmas in the core; 87 cases; one more
check of a dump. No function that the proved crates had changed, and the 18 modules of the ledger that were built
before are the same bytes.

Since version three was removed (the last section), version four's cases start from the ledger, its check of a
dump has the count's type written in it, and its interface is `icrc1_ledger_four.did`. What follows is the step
as it was done.

### How a transfer's success is known

The core's `Ledger` has a count of its own, the number of the token's transactions, which is the index that the
next one gets. `Transferred`, the contract of the core's `transfer`, already says what a transfer does to it, in
its parts: one more with `Ok`, the same with every `Err`. `lemmas/Count.antt` of the core puts that in one
statement:

```
Moved old new (Ok index) = (index ≡ old.count) × (new.count ≡ old.count + 1) × (old.count + 1 < 2 ^ 64)
Moved old new (Err why) = new.count ≡ old.count
transferred-count : Transferred old new request now result → Moved old new result
```

So that number is another one after a transfer exactly when the core accepted it. Two readers give it to a crate
outside: `ledger_core::count_in` of a ledger and `ledger_shell::transactions` of a token, each with the contract
that its result is that field.

`ledger_count::counted_transfer(state, count, argument)` reads the number, calls
`ledger_canister::icrc1_transfer`, reads the number again, adds one to the count where the two differ, and gives
the transfer's answer on as it is:

```
let before = transactions(state);
let answer = ledger_canister::icrc1_transfer(state, argument);
if transactions(state) != before { *count = one_more(*count); }
answer
```

It looks at no byte of the answer. Its contract:

- **A reply** (`CountedReplied`) says of the state all that `icrc1_transfer`'s reply says (`TransferReplied`), and
  of the count `count' ≡ counted count outcome`, where `outcome` is the core's answer that the reply carries, the
  one that `Answered` says a receiver of the result's type gets from the bytes: `counted count (Ok index)` is
  `min (count + 1) (2 ^ 64 - 1)`, and `counted count (Err why)` is `count`.
- **A reject and a trap** leave the count as they leave the state.
- **`stepped`** is `icrc1_transfer`'s, so a life with these calls is a life (`counted-lived`).
- **`paced`**: where the count is at most the token's number of transactions before the call,
  `count' + transactions old ≡ count + transactions new`. The count moves by as much as that number does.

The other way would have been for the shell's transfer to give the core's answer beside the bytes. That is a
change to proved functions that every module of the ledger is built of. This way adds two readers and changes none.

### The count's reply

`ledger_count::transfer_count(count)` gives the reply of `transfer_count : () -> (nat64) query`: Candid's encoder,
under a table without types, of one `nat64` that holds the count. Its contract:

- **`replied`**: a receiver of one `nat64` gets the count from the bytes, by Candid's `received`:
  `received fuel bytes plain [nat64] ≡ Some (More (Nat count) End)`, for every `fuel` above 65.
- **`always`**: there is a reply for every count. No reject and no trap.

The proofs are in `proofs/Reply.antt`: the header of such a message is written and read back by computing, a `u64`
has the type `nat64`, and Candid's `enc-sent` reads the value back. The shell's lemmas for its replies are of the
interface's table and private to it; these are their like for a table without types.

The argument is not read, as version three doesn't read it: the reply is the same for every argument's bytes. The
bytes are version three's too, `4449444c000178` and the eight of the number. The contract doesn't say that; the
cases compare them.

### Over a life

`CountedLived` is `ledger_canister`'s `Lived` with the count that each transfer left handed to the next.
`counted-life` proves of it: from a count that is at most the token's number of transactions,

```
(count' + transactions first ≡ count + transactions last) × (count' ≤ transactions last)
```

The count grows by one for each transfer that the core accepted and by nothing else, and stays at most a number
that is a `u64`. So the stop at the last `u64` in `one_more` is never reached from such a count. A memory without
the static gives the count 0, which is at most any number.

### A crate of its own, for the bytes

The count was first written into `ledger_shell` and `ledger_canister`. The proofs passed, and the ledger's module
on the default path was then 327,338 bytes where it had been 326,851, though no function that it calls had
changed. The plain path's module was the same bytes. On the default path the tool hands every function of every
crate of a module to the compiler's optimizer as one crate (`../../docs/internals.md`, "The optimizer"), so a
function that no entry point reaches still moves its choices. Taken apart: the shell's writer of the `nat64` alone,
called by nothing, changed the module; the two readers alone did not.

The module that the test ledger runs is version three's, built on the default path. So the count is a crate that
only version four's module is built with, and the ledger's other modules are built of the crates that they were
built of. The two readers had to stay where the fields are private. With them, all 18 modules of the ledger that
were built before are the same bytes as before, compared with `cmp`. That the readers don't move the optimizer is
measured, and no rule says it: a later function in these crates can change those modules again, and the comparison
is how one finds out.

### The module

`icrc1_ledger_four.part` has what the entry file lacks, and nothing of it is proved:

```
static TRANSFERS: State<u64> = State::new(0);
fn counted_transfer(state: &mut Option<Token>, argument: Vec<u8>) -> Answer {
    TRANSFERS.with(|count| ledger_count::counted_transfer(state, count, argument))
}
pub extern "C" fn transfer_count() {
    let count = TRANSFERS.with(|count| *count);
    respond(ledger_count::transfer_count(count));
}
```

The build makes the source as it makes version three's: the entry file with the one line of `icrc1_transfer`'s
entry point changed to call `counted_transfer`, and the part after it. The crate is `icrc1_ledger` again
(`icrc1_ledger.four`), so the static is `icrc1_ledger::TRANSFERS`, with version three's type. The module is built
with `--kept --keep icrc1_ledger::STATE --keep icrc1_ledger::TRANSFERS`, version three's words. Its interface is
version three's file, `icrc1_ledger_three.did`: nothing in it changed.

By the dump, version four keeps what version three keeps: `icrc1_ledger::STATE` with the fingerprint
`749f32155ac3b8e3` and `icrc1_ledger::TRANSFERS` with `f5a9be2c602ca97f`, and nothing else of the ledger's five
crates. `canisters/check.sh` checks both, and that each type is the one in version three's module. So each of the
two modules takes the other's memory with `keep`, and finds the state and the count.

`icrc1_ledger.four_unproved_core` is the same over the crates built without proofs; its modules are the same bytes
as version four's on both paths.

### The cases

87 more in the ledger's part of `cases.txt` (444, from 357), on three canisters:

- **`LF`** goes the way of a ledger that runs version three: the ledger with a transfer, upgraded with `keep` to
  version three, which counts two transfers. Then the upgrade with `keep` to version four: the count is 2, its
  reply is the same 15 bytes, all ten queries of the ledger answer as before, and the balances and the supply are
  as they were. A duplicate of a transfer that version three took, a transfer for more than the balance, one with
  another fee and one that is rejected for its argument leave the count at 2. A transfer, a mint and a burn make
  it 5, and the token's indices go on: 4, 5 and 6.
- **Version four onto itself** keeps the count. **Back to version three** with `keep`: it is handed the memory and
  counts on from version four's count, and version four takes it again.
- **The way back** is version three's: the ledger and version two are refused the memory, with "kept: the memory
  has a static that this module neither has nor drops: icrc1_ledger::TRANSFERS", and `icrc1_ledger_drops_count`
  is handed it, has the state and drops the count. After it, and after the ledger, version four starts the count
  at 0.
- **`LG`**, version four installed new: 0 after the install, 1 after a transfer.
- **`lf`**, another kept canister: version four's hook is the ledger's and refuses its memory.

The same cases were played outside the tree with the module that the test ledger runs as version three: the
published file of 183,703 bytes, SHA-256 `eb43968c41f993c1ba3789b58a035362d3ba5d764649618a6212e5b07a7426c6`, and
the trial's `icrc1_ledger_drops_count` (`f15843d3…be41`), with release modules for the rest. All 87 pass on
PocketIC 15.0.0. The release module of version three as the tree builds it now is still the 182,146 bytes of
`8410280a…3ce0` that the published file is made of.

### What the contracts don't say (version four)

- **The entry part is not proved.** That every transfer of the method goes through `counted_transfer`, that it is
  handed the one `TRANSFERS`, that nothing else changes that static, and that `transfer_count` replies with it:
  the part's two functions and the build's rule say that, and the cases hold it.
- **What the count means** is the part's to say: the transfers that the core accepted while the static was in the
  memory. A mint and a burn through the method count. The initial balances of an install don't: they are the
  core's mints and no calls of the method.
- **A count from version three.** After an upgrade from version three the count is the one that version three
  left, of which no proof says anything. `counted_transfer`'s reply clause has no premise, so from any count an
  accepted transfer adds one, up to the last `u64`. `paced` and `counted-life` ask that the count be at most the
  token's number of transactions. That holds of a count that version three kept right, and it was not proved of
  version three.
- **The reply's bytes** are not in the contract, only what a receiver of one `nat64` under a table without types
  gets from them. What a receiver that expects another type gets is not said.
- **The argument is not read.** A call of `transfer_count` with bytes that are no Candid message is answered like
  any other. The ledger's other queries reject such a call.
- **The two readers** say what they give. That they leave the other modules' bytes alone is measured.
- As before: the Internet Computer keeps the memory between messages and undoes a message that traps; the upgrade
  hands the memory on; and the kept static's type is compared by names, sizes and fields.

### The proofs bite (version four)

Seventeen mistakes, one at a time, each with the build of the crate that it is in, and the file put back. The
build refuses all seventeen.

| | Planted | Refused by |
|---|---|---|
| 1 | Adds one where the number of transactions is the same | `counted_transfer`: the reply's clause and `paced` are handed that the two readings are equal |
| 2 | Adds one at every call | `counted_transfer`: its proofs name the two readings, which are gone |
| 3 | Never adds one | the same |
| 4 | Reads the number only after the transfer | `counted_transfer`: the first reading is of the new state |
| 5 | `one_more` adds two | `one_more`'s contract |
| 6 | `one_more` starts again at 0 after the last `u64` | `one_more`'s contract |
| 7 | Adds one at every reply, also one of an error | `counted_transfer`, as 2 |
| 8 | The count written as a `nat` | `count_message`: the header's type byte, 125 for 120 |
| 9 | The reply is of half the count | `transfer_count`'s `replied` |
| 10 | A count of 7 is rejected | `transfer_count`'s `always` |
| 11 | The specs say that a refused transfer counts | `left-counted` |
| 12 | The specs say that an accepted transfer doesn't count | `left-counted` |
| 13 | `counted-life` claims a count below the number of transactions | `omega`, with the values that refute it |
| 14 | The core's `Moved` says that a refused transfer moves the number | the core's lemmas |
| 15 | The core's reader gives half the number | `count_in`'s contract |
| 16 | The shell's reader gives 0 | `transactions`' contract |
| 17 | The reply's lemma takes a number below 2^65 for a `nat64` | `grind` |

For 2, 3 and 7 the errors are that the written proofs name facts which the changed function no longer has. That
refuses the change; it doesn't show which statement would be false of it.

Four more in what is not proved, with version four's 87 cases on the default build:

| | Planted | Cases that fail |
|---|---|---|
| E1 | The part hands each transfer a count of its own | 12: the count stays where version three left it |
| E2 | The part calls the transfer that doesn't count | 12: the same |
| E3 | The module's command doesn't keep the count | 7: the upgrade from version three is refused, "neither has nor drops" |
| E4 | The count's static has another type | 7: the upgrade is refused, "another size or alignment" |

### What it costs (version four)

Instructions per transfer, release, PocketIC 15.0.0, measured as in "Numbers (H1)" with the same cases, on scratch
copies of the three entry files that keep `ic0.performance_counter(0)` once the transfer has answered:

| | 5 accounts | 10,000 accounts |
|---|---|---|
| The kept ledger | 254,228 / 255,791 / 256,303 / 256,303 / 255,791 | 261,867 / 260,538 / 261,224 / 261,224 / 260,538 |
| Version three | 254,823 / 256,386 / 256,898 / 256,898 / 256,386 | 262,462 / 261,133 / 261,819 / 261,819 / 261,133 |
| Version four | 254,280 / 255,843 / 256,355 / 256,355 / 255,843 | 261,919 / 260,590 / 261,276 / 261,276 / 260,590 |

| created_at_time, 5 accounts | 3 recorded: new / duplicate |
|---|---|
| The kept ledger | 297,303 / 285,203 |
| Version three | 297,898 / 285,759 |
| Version four | 297,355 / 285,238 |

A transfer that the core accepts costs 52 instructions more in version four than in the ledger, and 595 more in
version three. A duplicate, which doesn't count, costs 35 more and 556 more. Where version three's go was not
looked into. The kept ledger's rows are those of "What it costs" above, to the instruction.

### Numbers (version four)

| Module | Default | Plain | Release |
|---|---|---|---|
| `icrc1_ledger` | 326,851 | 341,940 | 181,453 |
| `icrc1_ledger_three` | 327,962 | 344,088 | 182,146 |
| `icrc1_ledger_four` | 329,081 | 344,562 | 182,873 |

Version four's release module is 727 bytes more than version three's and 1,420 more than the ledger's. Its SHA-256
is `31126602eba829224e3a5409623458fd92525ce8d687d97a627f7f1f323b1072`, without an interface section.

`ledger_count` is 105 lines of source, 72 of specs and 299 of proofs in three files. The core's `lemmas/Count.antt`
is 58 lines. `cases.txt` has 1,598 cases, from 1,511. `canisters/check.sh` has 52 kept modules, from 51, and one
more check, of version four's dump.

Outside `ledger_count` the step changes these files: `src/lib.rt` of the core (`count_in`), its `specs/Lemmas.antt`
and the new `lemmas/Count.antt`; `ledger_shell/src/lib.rt` (`transactions`); `ledger_canister/BUILD.bazel`, where
the two crates are now visible to the packages under `canisters/`, so that `ledger_count` can be built on them;
`../BUILD.bazel` and the new `../icrc1_ledger_four.part`; the ledger's cases in `../cases.txt`; in `../check.sh`
the list of kept modules, version four's crate and words, and the check of its dump; and of the tool's pages, a
paragraph on version four in `../../docs/ledger.md`, and the two counts of kept modules and version four's clause
in `../../docs/testing.md`. Nothing of the library, the compiler or Candid's crate.

### What is not done (version four)

- Nothing was installed on a network. The upgrade from the published version three to version four ran on
  PocketIC 15.0.0 only.
- No module with the interface section was made for version four: the script that adds the section is on another
  branch. DFINITY's suite passes 8 of 8 on the release module without it.
- Version three is as it was, unproved, and is what the test ledger runs until that canister is upgraded.
- The count is not the number of the token's transactions, and no method gives that number. `ledger_shell::
  transactions` reads it, so a method could.
- `BACKEND.md`, the backend's own document, counted the kept modules that `canisters/check.sh` checks; that file
  is the backend's and was not edited. It is whole on the branch `wasm-history`. The count in
  `../../docs/testing.md` is 52, from 51.

### The checks (version four)

Cut from the ledger branch at `015d3618e`: the build with every proof passes; `bazel test //tools/wasm/...` 355
pass, none run anew; `tools/wasm/tests/check.sh` 397 ok, none failed; `tools/wasm/canisters/check.sh` 7,109 ok,
none failed. Of the 7,109, 6,392 are the 1,598 cases on four builds. On `015d3618e` the last gave 6,749: the 360
more are the 87 cases on four builds, eleven lines for the one kept module more, and the one new check. Its eight
lines of upgrades to the other kind of build each have 1,598 cases, with 111 upgrades across `wasm-opt` and 95
across the two paths, from 101 and 85.

The 18 modules of the ledger that the tree built before are the bytes that they were on `015d3618e`, compared with
`cmp`: the ledger, versions two and three, the builds without the word, without `--kept` and with a drop, the
counter that drops the ledger's state, and the ledger over the crates without proofs, each on both paths. Version
four's modules are the same bytes with and without the proofs, on both paths. `vectors-spec.sh`,
`tests/machine.sh` and `measure.sh` were not run.

The ledger branch then moved to `1e418b660`, which against `015d3618e` changes no file but the tool's
documentation: `README.md` is one page, and its sections are pages of `../../docs/`. With that tip merged in, the
build with every proof passes, and the three give the same numbers: 355, 397 and 7,109, none failed. The 18
modules are still the bytes of `015d3618e`, and version four's the same with and without the proofs.

## Version three removed

On 2026-12-26 version three was taken out of the tree: its part of the entry file, its crate and its two modules,
its cases and its entries in `canisters/check.sh`. The ledger that ran it runs version four now, by an upgrade
with `keep` to version four's published file. Another session ran that upgrade and reported it; nothing here
checks it. The sections above on version three, and what version four's section says of it, are what was done
while it was there, and are left as they were.

No file of a proved crate changed. What changed is the ledger's: its entries in `BUILD.bazel`, in `cases.txt` and
in `check.sh`, version four's part, in comments alone, and what `docs/ledger.md` and `docs/testing.md` say.

### What went, and what changed for version four

- **Gone:** `icrc1_ledger_three.part`, the rule that made `icrc1_ledger_three.rt` of it, the crate
  `icrc1_ledger.three` and the kept modules `icrc1_ledger_three` of both paths; the module's entries in
  `canisters/check.sh` (the list of the kept modules, its crate, its words) and its check of a dump; and its 85
  cases, on `LT`, `LN` and `lk`.
- **The interface** was a build output under version three's name. It is `icrc1_ledger_four.did` now, of the
  target `icrc1_ledger_four_interface`: the same 1,528 bytes, SHA-256
  `fa05afd5e57c2133244e652710a1f37b9bb5f3249f464b4e0e3883181ed10825`, which is the published `.did`.
- **The check of a dump** for version four compared the count's type with the one in version three's module. It
  has the type's four lines and the fingerprint `f5a9be2c602ca97f` written in it now, as the ledger's check has
  the state's. It also took over the lines of version three's check on the ledger's module, which has no count,
  and on the dropping module. There is one check where there were two.
- **The part's comments** no longer speak of version three's module as one that the tree has. Its lines of code
  are as they were, and so are the module's bytes.

### The cases now

Version four's cases went through version three: `LF` was the ledger, upgraded to version three, which counted
two transfers, and then to version four. Without version three's module they start from the ledger, as version
three's cases did. The new block is version three's 85 cases played by version four's module, and three that
version three's had no like of: a transfer with another fee, which the core refuses, and the count's reply as
bytes for an argument of no bytes and for one byte that is no Candid. That is 88 cases on three canisters, where
the two versions had 85 and 87: `cases.txt` has 1,514, from 1,598, and the ledger's part 360, from 444.

- **`LF`** is the ledger with two transfers, one of them with a time; `transfer_count` is no method of it. After
  the upgrade with `keep` to version four all ten queries answer as before, and the count is 0. A duplicate of
  the transfer from before the upgrade, a transfer for more than the balance, one with another fee and one that
  is rejected for its argument leave it at 0. A transfer, a mint and a burn make it 3, and the token's indices go
  on: 3, 4 and 5. Version four onto itself keeps the 3 and counts on to 4.
- **The way back** is the next part: refused to the ledger and to version two, taken by
  `icrc1_ledger_drops_count`, and from there by the ledger, by version two and by version four again, which
  starts at 0 each time.
- **`LG`**, version four installed new, and **`lf`**, another kept canister, whose memory version four's hook
  refuses, are as they were.

What no case shows any more, since each needs version three's module:

- The upgrade from version three to version four with a count in the memory that version three wrote, which
  version four finds. On `LF` it was 2.
- The upgrade back from version four to version three, which counted on, and to version four again.

Both passed while the tree built version three, and with version three's published file in the place of the
tree's module (above, "The cases" of version four). A count in such a memory is found by its name and by the
fingerprint of its type, which the module's start function compares. What the tree keeps of that is the check of
a dump, with the fingerprint and the type's lines written in `canisters/check.sh`. By the dumps of version four's
step the two versions kept the two statics in the same slots, 12 and 13, with the same fingerprints. So for the
start function a memory that version three left is like one that version four leaves, and version four onto
itself, which is a case, goes the same way.

### The way back from version four

In the tree it is `icrc1_ledger_drops_count`: the ledger's crate in a module whose command drops the count. It is
handed version four's memory, has the state and leaves the count out. The ledger and version two, which are
refused while the count is there, take the memory after it. The count is lost on that way: version four, taken
again, starts at 0.

The way back that kept the count was version three's module, which the tree no longer builds. Its published file
is not in this branch. It is on the branch of the trial's files, `wasm-backend-icrc1-shell-counter-artifact`, for
as long as that branch is kept, and the `README.md` beside version four's published file names it there.

### What stays, and why

- **`icrc1_ledger_drops_count`** stays. Other than version four itself, it is the only module of the tree that is
  handed version four's memory, so it is the only way for a ledger that runs version four to become a ledger
  without the count again. Its release module with the ledger's interface is the published dropping file
  (`f15843d3…be41`), which this tree gives again.
- **Version two** stays. It doesn't lean on version three: it is the ledger with one more method, for the cases
  of an upgrade between two modules that keep the same state, on `L` and `LU`. Without version three it is also
  the only module other than the ledger that version four takes a memory from, and one of the two that are
  refused version four's.
- **The names** stay. Version four is not renamed: its published file, its crate and the reports name it four.
  The build file and `docs/ledger.md` say in a sentence why there is no version three.

### The cases bite (version three removed)

The four mistakes of version four's step in its unproved part and its build rule, planted again one at a time,
with the 88 cases played on each module:

| Planted | Before, of 87 | Now, of 88 |
|---|---|---|
| The entry hands each transfer a count of its own | 12 fail | 9 fail |
| The entry calls the transfer that does not count | 12 fail | 9 fail |
| The module's command does not keep the count | 7 fail | 6 fail |
| The count's static has another type, `State<(u64, u64)>` | 7 fail | none fails |

The last one was caught by the upgrade from version three, which is refused such a module. No case of the tree
has a memory with a count that another module wrote, so the cases don't catch it now. The check of a dump does:
with either of two planted types the whole of `canisters/check.sh` gives 6,760 ok and one failure, "FAILED dump
(version four's count, kept by the command's word)", and every case passes in all four builds.

| Planted type of the count | Its static | Where the check fails | The upgrade from version three's published file |
|---|---|---|---|
| `State<(u64, u64)>` | 24 bytes | at the static's size | refused: "kept: a static of the memory has another size or alignment in this module: icrc1_ledger::TRANSFERS" |
| `State<Count>`, of `struct Count(u64)` | 16 bytes, fingerprint `206772c3df86b6e7` | at the fingerprint | refused: "kept: a static of the memory has another type in this module: icrc1_ledger::TRANSFERS" |

The last column was played outside the tree, with the published file of version three (`eb43968c…26c6`) in a
folder of modules: nine cases, which are the ledger with a transfer, the upgrade to that file, a transfer that it
counts, and the upgrade to version four. With version four as the tree builds it all nine pass, and the count is
the 1 that version three left. With each planted module the upgrade is refused and the canister keeps version
three's module.

### Numbers and the checks (version three removed)

On the ledger branch's tip `9d5d4d6fc` with this change, here:

| | Before | Now |
|---|---|---|
| `bazel build //tools/wasm/canisters/...`, with every proof | passes | passes |
| `bazel test //tools/wasm/...` | 355 pass | 355 pass |
| `tools/wasm/tests/check.sh` | 397 ok | 397 ok |
| `tools/wasm/canisters/check.sh` | 7,109 ok | 6,761 ok |
| Cases of `cases.txt` | 1,598 | 1,514 |
| Kept modules in each build | 52 | 51 |
| Upgrades with `keep` to the other kind, across wasm-opt | 111 | 101 |
| The same across the two paths | 95 | 85 |

None failed. The 348 lines fewer of `canisters/check.sh` are 84 cases in each of the four builds, 11 lines for the
kept module, and one check of a dump.

The 20 modules of the ledger that stay are the bytes that they were on `9d5d4d6fc`, compared with `cmp`: the
ledger, version two, version four, the builds without the word, without `--kept` and with a drop, the one that
drops the count, the counter that drops the ledger's state, and the ledger and version four over the crates
without proofs, each on both paths. Version four's release module is still the 182,873 bytes of `31126602…1072`,
and with the interface's section it is the published file again:
184,430 bytes, SHA-256 `b96d7b9cfd8a158a3bb4bb61c07301aa32479209794a6bc2e54c1c53f195919c`. The dropping module
and the ledger with the ledger's interface are the published `f15843d3…be41` and `f16f5cec…e788` again.

`vectors-spec.sh`, `tests/machine.sh` and `measure.sh` were not run, nor DFINITY's suite, since the modules are
the same bytes. Nothing was run on the Internet Computer.
