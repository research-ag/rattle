// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! `runner CASES DIRECTORY`: plays the cases of a file against PocketIC, one line of output for each.
//!
//! A case is one of
//!
//! ```text
//! install ID MODULE ARGUMENT
//! upgrade ID MODULE ARGUMENT
//! upgrade ID MODULE ARGUMENT refused TEXT
//! upgrade ID MODULE ARGUMENT skip_pre_upgrade
//! upgrade ID MODULE ARGUMENT skip_pre_upgrade refused TEXT
//! query ID METHOD ARGUMENT reply BYTES
//! update ID METHOD ARGUMENT reply BYTES
//! query ID METHOD ARGUMENT reject CODE TEXT
//! update ID METHOD ARGUMENT reject CODE TEXT
//! memory ID max BYTES
//! ```
//!
//! `upgrade` installs `MODULE` again in the canister `ID` as an upgrade: the canister keeps nothing but what it
//! keeps across one, which for this backend is nothing, as it has no stable memory, and `canister_init` doesn't run.
//! It passes when PocketIC accepts the upgrade; with `refused TEXT`, when PocketIC refuses it with a message that
//! contains `TEXT`, and the canister then keeps the module and the state it had. With `skip_pre_upgrade`, the
//! upgrade asks the system not to run the installed module's `canister_pre_upgrade` (the `skip_pre_upgrade` flag of
//! `install_code`).
//!
//! `query` or `update` may be followed by `@PRINCIPAL`, the textual principal that sends the call; it is the anonymous
//! one otherwise. `advance SECONDS` moves PocketIC's time on.
//!
//! `ARGUMENT` and `BYTES` are lower-case hexadecimal, or `-` for no bytes; `BYTES` may be `*`, any reply.
//! `TEXT` is the rest of the line, which the reject message has to contain; `*` alone is any message. A `memory`
//! case passes when the memory size that PocketIC reports for the canister is at most `BYTES`, a decimal number, and
//! prints the size it read (section 8.9 of `SPEC-step-6.md`).

use candid::Principal;
use pocket_ic::{PocketIc, RejectResponse};
use std::collections::BTreeMap;
use std::panic::{self, AssertUnwindSafe};
use std::process::ExitCode;

/// The cycles that each canister gets.
const CYCLES: u128 = 2_000_000_000_000;

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().collect();
    let [_, cases, directory] = arguments.as_slice() else {
        eprintln!("usage: runner CASES DIRECTORY");
        return ExitCode::from(2);
    };
    let text = match std::fs::read_to_string(cases) {
        Ok(text) => text,
        Err(error) => {
            eprintln!("error: can't read {cases}: {error}");
            return ExitCode::from(2);
        }
    };

    // The server would print its log to our standard output, between the cases' lines.
    if std::env::var_os("POCKET_IC_MUTE_SERVER").is_none() {
        // SAFETY: no other thread runs yet.
        unsafe { std::env::set_var("POCKET_IC_MUTE_SERVER", "1") };
    }
    let pic = PocketIc::new();
    let mut canisters: BTreeMap<String, Option<Principal>> = BTreeMap::new();
    let mut failed = false;
    for (index, line) in text.lines().enumerate() {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let number = index + 1;
        match run(&pic, &mut canisters, directory, line) {
            Ok(None) => println!("ok {number}: {line}"),
            Ok(Some(printed)) => println!("ok {number}: {line} got {printed}"),
            Err(got) => {
                failed = true;
                // A reject message can have line breaks; the case keeps one line.
                println!("FAILED {number}: {line} got {}", got.replace('\n', "\\n"));
            }
        }
    }
    if failed { ExitCode::FAILURE } else { ExitCode::SUCCESS }
}

/// Runs one case. `Ok(Some(..))` is a reply that `*` let pass, to be printed; `Err` says what came back.
fn run(
    pic: &PocketIc,
    canisters: &mut BTreeMap<String, Option<Principal>>,
    directory: &str,
    line: &str,
) -> Result<Option<String>, String> {
    let words: Vec<&str> = line.split(' ').collect();
    match words.as_slice() {
        ["install", id, module, argument] => {
            let argument = bytes(argument)?;
            let path = format!("{directory}/{module}.wasm");
            let wasm = std::fs::read(&path).map_err(|error| format!("can't read {path}: {error}"))?;
            let canister = pic.create_canister();
            pic.add_cycles(canister, CYCLES);
            // `install_canister` panics when PocketIC refuses the module: that is a failed case.
            let hook = panic::take_hook();
            panic::set_hook(Box::new(|_| {}));
            let installed =
                panic::catch_unwind(AssertUnwindSafe(|| pic.install_canister(canister, wasm, argument, None)));
            panic::set_hook(hook);
            match installed {
                Ok(()) => {
                    canisters.insert(id.to_string(), Some(canister));
                    Ok(None)
                }
                Err(payload) => {
                    canisters.insert(id.to_string(), None);
                    Err(format!("not installed: {}", message(&payload)))
                }
            }
        }
        ["upgrade", id, module, argument, expected @ ..] => {
            let canister = match canisters.get(*id) {
                Some(Some(canister)) => *canister,
                Some(None) => return Err(format!("the canister {id} was not installed")),
                None => return Err(format!("no canister {id}")),
            };
            let argument = bytes(argument)?;
            let path = format!("{directory}/{module}.wasm");
            let wasm = std::fs::read(&path).map_err(|error| format!("can't read {path}: {error}"))?;
            let (skip, expected) = match expected {
                ["skip_pre_upgrade", rest @ ..] => (true, rest),
                rest => (false, rest),
            };
            let outcome = if skip {
                upgrade_skipping_pre_upgrade(pic, canister, wasm, argument)
            } else {
                pic.upgrade_canister(canister, wasm, argument, None)
            };
            match (expected, outcome) {
                ([], Ok(())) => Ok(None),
                ([], Err(reject)) => Err(format!("not upgraded: {}", reject.reject_message)),
                (["refused", text @ ..], Ok(())) => Err(format!("upgraded, not refused with {}", text.join(" "))),
                (["refused", text @ ..], Err(reject)) => {
                    let text = text.join(" ");
                    if reject.reject_message.contains(&text) {
                        Ok(None)
                    } else {
                        Err(format!("refused: {}", reject.reject_message))
                    }
                }
                _ => Err(String::from("a line that is no case")),
            }
        }
        [kind, id, method, argument, expected @ ..] if kind.starts_with("query") || kind.starts_with("update") => {
            let (kind, sender) = match kind.split_once('@') {
                Some((kind, sender)) => {
                    let sender = Principal::from_text(sender).map_err(|_| format!("{sender} is no principal"))?;
                    (kind, sender)
                }
                None => (*kind, Principal::anonymous()),
            };
            if kind != "query" && kind != "update" {
                return Err(String::from("a line that is no case"));
            }
            let canister = match canisters.get(*id) {
                Some(Some(canister)) => *canister,
                Some(None) => return Err(format!("the canister {id} was not installed")),
                None => return Err(format!("no canister {id}")),
            };
            let argument = bytes(argument)?;
            let outcome = if kind == "query" {
                pic.query_call(canister, sender, method, argument)
            } else {
                pic.update_call(canister, sender, method, argument)
            };
            judge(outcome, expected, line)
        }
        ["advance", seconds] => {
            let seconds: u64 = seconds.parse().map_err(|_| format!("{seconds} is no number of seconds"))?;
            pic.advance_time(std::time::Duration::from_secs(seconds));
            pic.tick();
            Ok(None)
        }
        ["memory", id, "max", bound] => {
            let canister = match canisters.get(*id) {
                Some(Some(canister)) => *canister,
                Some(None) => return Err(format!("the canister {id} was not installed")),
                None => return Err(format!("no canister {id}")),
            };
            let bound: u128 = bound.parse().map_err(|_| format!("the bound {bound} is no number"))?;
            // The anonymous principal created the canister, so it is a controller and may ask.
            let status = pic.canister_status(canister, None).map_err(|reject| format!("no status: {reject:?}"))?;
            let size: u128 = status.memory_size.0.to_string().parse().map_err(|_| String::from("a huge memory size"))?;
            if size <= bound { Ok(Some(size.to_string())) } else { Err(size.to_string()) }
        }
        _ => Err(String::from("a line that is no case")),
    }
}

/// Compares what came back with the case's expectation, the words after the argument.
fn judge(outcome: Result<Vec<u8>, RejectResponse>, expected: &[&str], line: &str) -> Result<Option<String>, String> {
    let got = |outcome: &Result<Vec<u8>, RejectResponse>| match outcome {
        Ok(reply) => format!("reply {}", hex(reply)),
        Err(reject) => format!("reject {} {}", reject.reject_code as u64, reject.reject_message),
    };
    match expected {
        ["reply", "*"] => match &outcome {
            Ok(reply) => Ok(Some(hex(reply))),
            Err(_) => Err(got(&outcome)),
        },
        ["reply", wanted] => match &outcome {
            Ok(reply) if *reply == bytes(wanted)? => Ok(None),
            _ => Err(got(&outcome)),
        },
        ["reject", code, ..] => {
            let text = reject_text(line);
            let code: u64 = code.parse().map_err(|_| String::from("a reject code that is no number"))?;
            match &outcome {
                Err(reject)
                    if reject.reject_code as u64 == code
                        && (text == "*" || reject.reject_message.contains(text)) =>
                {
                    Ok(None)
                }
                _ => Err(got(&outcome)),
            }
        }
        _ => Err(String::from("a line that is no case")),
    }
}

/// The text of a `reject` case: the rest of the line after its first six fields, which are the kind, the id, the
/// method, the argument, `reject` and the code. `run` splits a line at single spaces, so spaces in the text stay.
/// Empty when no text follows.
fn reject_text(line: &str) -> &str {
    line.splitn(7, ' ').nth(6).unwrap_or("")
}

/// The argument of the management canister's `install_code`, for an upgrade: only what `upgrade_canister` doesn't
/// offer, the flag that skips the installed module's `canister_pre_upgrade`.
#[derive(candid::CandidType)]
struct InstallCode {
    mode: Mode,
    canister_id: Principal,
    wasm_module: Vec<u8>,
    arg: Vec<u8>,
    sender_canister_version: Option<u64>,
}

#[allow(non_camel_case_types)]
#[derive(candid::CandidType)]
enum Mode {
    upgrade(Option<UpgradeFlags>),
}

#[derive(candid::CandidType)]
struct UpgradeFlags {
    skip_pre_upgrade: Option<bool>,
}

/// Upgrades the canister with `skip_pre_upgrade`, as its controller, the anonymous principal, as `upgrade_canister`
/// does (the modules here are far below the size that it would install in chunks).
fn upgrade_skipping_pre_upgrade(
    pic: &PocketIc,
    canister: Principal,
    wasm: Vec<u8>,
    argument: Vec<u8>,
) -> Result<(), RejectResponse> {
    let install = InstallCode {
        mode: Mode::upgrade(Some(UpgradeFlags { skip_pre_upgrade: Some(true) })),
        canister_id: canister,
        wasm_module: wasm,
        arg: argument,
        sender_canister_version: None,
    };
    let payload = candid::encode_one(install).expect("install_code's argument encodes");
    let effective = pocket_ic::common::rest::RawEffectivePrincipal::CanisterId(canister.as_slice().to_vec());
    pic.update_call_with_effective_principal(
        Principal::management_canister(),
        effective,
        Principal::anonymous(),
        "install_code",
        payload,
    )
    .map(|_| ())
}

fn bytes(text: &str) -> Result<Vec<u8>, String> {
    if text == "-" {
        return Ok(Vec::new());
    }
    let malformed = || format!("{text} is not lower-case hexadecimal");
    if text.len() % 2 != 0 || !text.bytes().all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte)) {
        return Err(malformed());
    }
    (0..text.len())
        .step_by(2)
        .map(|at| u8::from_str_radix(&text[at..at + 2], 16).map_err(|_| malformed()))
        .collect()
}

fn hex(bytes: &[u8]) -> String {
    if bytes.is_empty() {
        return String::from("-");
    }
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn message(payload: &Box<dyn std::any::Any + Send>) -> String {
    if let Some(text) = payload.downcast_ref::<String>() {
        text.clone()
    } else if let Some(text) = payload.downcast_ref::<&str>() {
        text.to_string()
    } else {
        String::from("a panic without a message")
    }
}

#[cfg(test)]
mod tests {
    use super::reject_text;

    #[test]
    fn reject_text_is_taken_by_position() {
        assert_eq!(reject_text("update c greet - reject 5 the canister trapped"), "the canister trapped");
        assert_eq!(reject_text("query c reject - reject 4 no method reject"), "no method reject");
        assert_eq!(reject_text("query reject greet 00 reject 5 *"), "*");
        assert_eq!(reject_text("query c greet - reject 5"), "");
    }
}
