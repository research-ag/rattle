# Proof, step A1: notes

The first contracts of the backend: the encoder's two LEB128 writers end, never panic, and write the bytes that a spec
gives for the number; and the spec's readers read those bytes back as the same number. Only `encoder/` changes, and no
module changes. The work is on top of step 0 (`NOTES-proof-step-0.md`) and of `wasm-backend` at `457cf78b0`.

## What is claimed

In `encoder/src/lib.rt`, with the bodies as they were:

```rattle
#[total]
pub fn unsigned(out: &mut Vec<u8>, n: u64)
    ensures { out.new ≡ out.old ++ specs.uleb n }

#[total]
pub fn signed(out: &mut Vec<u8>, n: i64)
    ensures { out.new ≡ out.old ++ specs.sleb n }
```

In `encoder/lemmas/Read.antt`, about the spec alone:

```antt
pub read-uleb : (n : ℕ) (rest : List ℕ) → read_uleb (uleb n ++ rest) ≡ Some (n, rest)
pub read-sleb : (z : ℤ) (rest : List ℕ) → read_sleb (sleb z ++ rest) ≡ Some (z, rest)
```

`uleb`, `sleb`, `read_uleb` and `read_sleb` are in `encoder/specs/Numbers.antt`, 55 lines. That file is what has to be
read and believed. The round trips say that the spec's writers lose nothing: two numbers never get the same bytes, and
the bytes of a number end where the number ends. They do not say that the spec is WebAssembly's LEB128. That still
rests on the encoder's golden tests and on `wasm-tools`, which reads every module of the tests.

## The files

| File | Lines | What |
|---|---|---|
| `specs/Numbers.antt` | 55 | The two encodings and the two readers |
| `specs/Lib.antt`, `specs/Lemmas.antt` | 16 | The modules, and the names that a clause writes as `specs.NAME` |
| `lemmas/Leb.antt` | 88 | How `uleb` and `sleb` unfold by one byte |
| `lemmas/Read.antt` | 94 | The two round trips, and `above low high ≡ pos low +ℤ pos 128 *ℤ high` |
| `proofs/Invariants.antt` | 28 | An invariant and a measure for each loop |
| `proofs/Steps.antt` | 90 | One step of each loop: the byte's low seven bits, the flag, bit 6 |
| `proofs/Lib.antt` | 78 | The default tactic and four goal answers, two for each writer |
| `src/lib.rt` | 8 added, 2 removed | `#[total]` and an `ensures` on each writer |

449 lines of AnTT in all: 71 of spec, 182 of lemmas that other crates may import, 196 of proofs.

`lemmas/` is the compiler's place for proofs that other crates may import (`docs/REFERENCE.md`): its files are the
modules `Rattle.wasm_encoder.specs.Lemmas.NAME`. The tool's proofs and the reader of the binary format will need them.

## How it went

`canisters/candid` proves the same two loops (`put_unsigned` and `put_signed`), so its specs and its lemmas were the
model: `uleb` and `sleb` are the same definitions, and the lemmas of `proofs/Steps.antt` follow its
`proofs/Leb.antt`. Two things differ.

- The encoder is in the Rust dialect, where a cast and an operator on an `i64` come as terms of the compiler's typing
  logic. `(rest & 0x7f) as u8` gives the fact `byte.result ≡ (converted truncating (int_sort i64) (int_sort u8)
  (arithmetic op_and (int_sort i64) rest (pos 127)).result).result`. One line turns it into the form of the lemmas:
  `grind (known.byte.is, bit_laws)` proves `byte.result ≡ bit_and (modulo rest (2 ^ 64)) 127`. The code did not have
  to change; the Candid crate's `put_signed` casts to unsigned first.
- The readers and the round trips are new. A reader recurs on the list of bytes, so it needs no bound. The signed one
  joins seven bits to the number above them with `above`, which is defined by the sign, so that the proofs stay in
  the natural numbers.

The default tactic proves the goals that say the loops end, with `rest` as the measure for `unsigned` and its distance
from 0 or -1 for `signed`. It left four goals, the same four as in the Candid crate. Both writers passed at the first
trial, and the round trips at the second.

## The checks

On 4 cores and 15 GiB, from `rattle/`, against `wasm-backend` at `457cf78b0`:

| Check | Result |
|---|---|
| `bazel run //tools/wasm/encoder:wasm_encoder.dev` | passes its trial, in 3 to 9 s |
| `bazel build //tools/wasm/encoder/...` after an edit | passes, 30 s, with the tests and their harness's verdict |
| `bazel build //tools/wasm/...` | passes, `mir_to_wasm_proved` included |
| The sha256 of each module (35 of canisters, 193 of tests) | 228 of 228 the same |
| `bazel test //tools/wasm/...` | 305 of 305 pass |
| `tools/wasm/tests/check.sh` | 397 `ok`, no `FAILED`, the same lines |

**Not run:** `canisters/check.sh`, `canisters/measure.sh` and `canisters/vectors.sh`. This machine has no PocketIC. The
modules that they would install are the same bytes as before.

### Planted mistakes

Each was put in alone, `bazel build //tools/wasm/encoder:wasm_encoder` was run, and the file was put back. All eight
are refused, in 9 to 14 s each.

| Where | Mistake | What refuses it |
|---|---|---|
| `unsigned` | `byte \| 0x40` for `byte \| 0x80` | `grind` finds no proof that the loop keeps its invariant |
| `unsigned` | `rest >>= 8` | `omega` shows values that break the goal: `rest` = 128 |
| `signed` | `rest == -1` without the test of bit 6 | the goal's facts no longer fit the answer |
| `signed` | `byte & 0x20` for `byte & 0x40` where the rest is 0 | the fact is about bit 5, and the lemma asks for bit 6 |
| `sleb_neg` in the spec | `126 - n % 128` | the lemmas on how `sleb` unfolds |
| `read_uleb` | `b - 127` | the round trip |
| `read_sleb` | the sign taken from bit 5 | the round trip |
| `above` | `128 * m + low` for a negative rest | the round trip, and `above-is` |

For the two mistakes in `signed` the build stops because the proof's text no longer fits the code, before any tactic
runs. That is a refusal, but it does not show by itself that no other proof exists. That the claim is false with each
is plain from a value: the first writes -128 as the one byte `0x00`, and the second writes 64 as the one byte `0x40`,
which reads as -64.

## What it is not

- **The bounds of the format.** `read_uleb` takes a number of any length. WebAssembly bounds an N-bit number by
  `ceil(N / 7)` bytes, and the reader of the format has to add that.
- **The callers.** `count`, `length`, `section`, the methods of `Code` and `encode` are as they were, without contracts.
  They are the next step.
- **`Module`, `encode`, `Code::memory_init`** and the other parts that the upgrades added are not touched. The two
  writers are the only functions whose text changed, and only above their bodies.

## With the Candid crate

`uleb`, `sleb` and the lemmas on how they unfold are now twice in the repository, here and in `canisters/candid`. They
should become one crate of specs that both import. That touches the Candid crate's files, so it is a step to agree on,
not part of this one.

## What comes next

Step A2: every method of `Code` under `#[total]` with an `ensures` on the bytes that it appends, `memory_init`
included. Three of them were tried before this step and passed without a line of proof.
