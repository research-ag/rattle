# Step 4 notes: the first canister

What step 4 of `SPEC-step-4.md` did, in the parts of its section 11. All of it is on `wasm-backend-step-4`.

## 3. PocketIC

- **Server:** `pocket-ic-server 16.1.0`, the file `pocket-ic-x86_64-linux.gz` of the release `16.1.0` of `dfinity/pocketic` (sha256 of the `.gz`: `131219d90dcf9bf6f3ed8ee02d8f55504ea24a6db382f5680675b7bd6b7ed3bf`), unpacked with `gunzip` and made executable, outside the repository. `POCKET_IC_BIN` names it.
- **Crate:** `pocket-ic` 16.1.0, the newest on crates.io; it takes a server from 16.0.0 to below 17, and names 16.1.0 as the latest. The runner pins it (`=16.1.0`), with `candid` 0.10 for `Principal`.
- **Runner:** builds in 1 min 39 s from nothing (`cargo build --release`, build output in `CARGO_TARGET_DIR` outside the repository). It sets `POCKET_IC_MUTE_SERVER`, since the server otherwise prints its log to the runner's standard output. `install_canister` panics when PocketIC refuses a module, so the runner catches that panic and reports a failed case with its message.
