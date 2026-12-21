# Step 4 notes: the first canister

What step 4 of `SPEC-step-4.md` did, in the parts of its section 11. All of it is on `wasm-backend-step-4`.

## 3. PocketIC

- **Server:** `pocket-ic-server 16.1.0`, the file `pocket-ic-x86_64-linux.gz` of the release `16.1.0` of `dfinity/pocketic` (sha256 of the `.gz`: `131219d90dcf9bf6f3ed8ee02d8f55504ea24a6db382f5680675b7bd6b7ed3bf`), unpacked with `gunzip` and made executable, outside the repository. `POCKET_IC_BIN` names it.
- **Crate:** `pocket-ic` 16.1.0, the newest on crates.io; it takes a server from 16.0.0 to below 17, and names 16.1.0 as the latest. The runner pins it (`=16.1.0`), with `candid` 0.10 for `Principal`.
- **Runner:** builds in 1 min 39 s from nothing (`cargo build --release`, build output in `CARGO_TARGET_DIR` outside the repository). It sets `POCKET_IC_MUTE_SERVER`, since the server otherwise prints its log to the runner's standard output. `install_canister` panics when PocketIC refuses a module, so the runner catches that panic and reports a failed case with its message.
- **The hand-written module (T2).** `wasm-tools` 1.264.0 here (the spec used 1.249.0) parses `handmade.wat` into 625 bytes and validates it. PocketIC installs it as it is: **the export `main` is accepted**, beside the entry points, so no case and no export had to change. All ten cases pass, with the texts of section 9.4 unchanged.
- **Reject messages**, whole, as PocketIC 16.1.0 gave them (the canister id varies):
  - `ic0.trap` (`inc_then_trap`): code 5, ``Error from Canister xp3jw-ot777-77777-aaaaa-cai: Canister called `ic0.trap` with message: 'hello'.`` then a line break and `Consider gracefully handling failures from this canister or altering the canister to handle exceptions. See documentation: https://docs.internetcomputer.org/references/execution-errors#trapped-explicitly`.
  - `unreachable` (`stop`): code 5, `Error from Canister xp3jw-ot777-77777-aaaaa-cai: Canister trapped: unreachable.`, a line break, and the same sentence with `#trapped`.
  - A method that does not reply (`silent`, as an update): code 5, `Canister xp3jw-ot777-77777-aaaaa-cai did not reply to the call`.
  - A query call of an update method, or of no method: code 5, `Error from Canister xp3jw-ot777-77777-aaaaa-cai: Canister has no query method 'silent'..`, a line break, and `Check that the method being called is exported by the target canister. See documentation: https://docs.internetcomputer.org/references/execution-errors#method-not-found`.
- Since a reject message can have line breaks, the runner prints a failed case's message with `\n` for each, so that every case stays one line.
