# The runner

The runner plays a file of cases against canisters in PocketIC; the comment at the top of [`src/main.rs`](src/main.rs)
has the forms of a case, and `../check.sh` and `../measure.sh` run it. These notes are on how it compares a reply with a
pattern, `$ANY` standing for any value, and on how it splits a line.

## A text never stands for `$ANY`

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
is an ordinary one. Tests: that pattern, the `\u{0}` spelling, one inside a record, the label and blob corners,
a `$ANY` in a field name's place alone, and the wildcard tests as before.

## Bytes in a pattern, and what follows a word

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
