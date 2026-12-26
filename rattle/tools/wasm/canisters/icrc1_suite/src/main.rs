// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! `icrc1_suite MODULE`: installs the ledger's module on PocketIC with an account that holds funds, and runs DFINITY's
//! ICRC-1 acceptance suite (`icrc1-test-suite`) against it, printing its TAP report. The suite talks to a ledger
//! through its `LedgerEnv` trait; this is that trait over PocketIC, after the suite's own state-machine environment.
//!
//! It exits with success only if a test ran and none failed. The suite picks its tests by the standards that the
//! module names. For a module that names neither ICRC-1 nor ICRC-2, or that has no such query, it picks none and
//! would report success, so this runner fails that run.

use anyhow::Context;
use async_trait::async_trait;
use candid::Principal;
use candid::utils::{ArgumentDecoder, ArgumentEncoder, decode_args, encode_args};
use icrc1_test_env::LedgerEnv;
use pocket_ic::PocketIc;
use std::process::ExitCode;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

/// The principal of the `n`th caller that the suite forks: opaque ids, as in the suite's own environment.
fn caller(n: u64) -> Principal {
    let mut bytes = n.to_le_bytes().to_vec();
    bytes.extend([0xfe, 0x01]);
    Principal::from_slice(&bytes)
}

#[derive(Clone)]
struct Ledger {
    pic: Arc<PocketIc>,
    canister: Principal,
    sender: Principal,
    count: Arc<AtomicU64>,
}

impl Ledger {
    fn answer<Output: for<'a> ArgumentDecoder<'a>>(
        &self,
        method: &str,
        outcome: Result<Vec<u8>, pocket_ic::RejectResponse>,
    ) -> anyhow::Result<Output> {
        match outcome {
            Ok(bytes) => decode_args(&bytes).with_context(|| format!("can't decode the reply of {method}: {bytes:02x?}")),
            Err(reject) => anyhow::bail!("{method} was rejected: {reject:?}"),
        }
    }
}

#[async_trait(?Send)]
impl LedgerEnv for Ledger {
    fn fork(&self) -> Self {
        Self { sender: caller(self.count.fetch_add(1, Ordering::Relaxed)), ..self.clone() }
    }

    fn principal(&self) -> Principal {
        self.sender
    }

    async fn time(&self) -> std::time::SystemTime {
        std::time::UNIX_EPOCH + std::time::Duration::from_nanos(self.pic.get_time().as_nanos_since_unix_epoch())
    }

    async fn query<Input, Output>(&self, method: &str, input: Input) -> anyhow::Result<Output>
    where
        Input: ArgumentEncoder + std::fmt::Debug,
        Output: for<'a> ArgumentDecoder<'a>,
    {
        let bytes = encode_args(input)?;
        self.answer(method, self.pic.query_call(self.canister, self.sender, method, bytes))
    }

    async fn update<Input, Output>(&self, method: &str, input: Input) -> anyhow::Result<Output>
    where
        Input: ArgumentEncoder + std::fmt::Debug,
        Output: for<'a> ArgumentDecoder<'a>,
    {
        let bytes = encode_args(input)?;
        self.answer(method, self.pic.update_call(self.canister, self.sender, method, bytes))
    }
}

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().collect();
    let [_, module] = arguments.as_slice() else {
        eprintln!("usage: icrc1_suite MODULE");
        return ExitCode::from(2);
    };
    let wasm = std::fs::read(module).expect("can't read the module");
    if std::env::var_os("POCKET_IC_MUTE_SERVER").is_none() {
        // SAFETY: no other thread runs yet.
        unsafe { std::env::set_var("POCKET_IC_MUTE_SERVER", "1") };
    }
    let pic = Arc::new(PocketIc::new());
    // The account with funds: the suite's first caller. The minting account is another; the suite reads it.
    let funded = Principal::from_slice(&[0xab; 10]);
    let minter = Principal::from_slice(&[0xcd; 10]);
    let install = format!(
        "(record {{ token_name = \"Suite Token\"; token_symbol = \"SUITE\"; decimals = 8 : nat8; transfer_fee = 10 : nat; \
         minting_account = record {{ owner = principal \"{minter}\" }}; \
         initial_balances = vec {{ record {{ record {{ owner = principal \"{funded}\" }}; 1_000_000_000_000 : nat }} }} }})"
    );
    let argument = candid_parser::parse_idl_args(&install).expect("the install argument").to_bytes().unwrap();
    let canister = pic.create_canister();
    pic.add_cycles(canister, 100_000_000_000_000);
    pic.install_canister(canister, wasm, argument, None);
    let ledger = Ledger { pic, canister, sender: funded, count: Arc::new(AtomicU64::new(0)) };
    let passed = futures::executor::block_on(async {
        let tests = icrc1_test_suite::test_suite(ledger).await;
        if tests.is_empty() {
            // The list is empty if `icrc1_supported_standards` fails or names neither ICRC-1 nor ICRC-2, and
            // `execute_tests` passes an empty list. No test is no pass.
            eprintln!("icrc1_suite: no test ran: icrc1_supported_standards failed, or names neither ICRC-1 nor ICRC-2");
            return false;
        }
        icrc1_test_suite::execute_tests(tests).await
    });
    if passed { ExitCode::SUCCESS } else { ExitCode::FAILURE }
}
