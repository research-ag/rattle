// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! The heap benchmark's sorts in Rust, as `sort.rt`: 100,000 numbers in a `Vec<u64>`, built before the first counter
//! read, sorted by `sort_unstable` or by the stable `sort`, whose buffer comes from dlmalloc. Each query replies with
//! the checksum of the sorted vector, the instructions of the sort, and 0, and traps if the vector isn't ascending.

#[allow(dead_code)]
#[path = "ic0.rs"]
mod ic0;

/// How many numbers.
const N: usize = 100000;

/// The steps of xorshift64 (13, 7, 17) from the seed of the benchmark without a heap.
fn random() -> Vec<u64> {
    let mut xs = Vec::with_capacity(N);
    let mut x: u64 = 88172645463325252;
    let mut i = 0;
    while i < N {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        xs.push(x);
        i += 1;
    }
    xs
}

/// 0, 1, 2, …
fn rising() -> Vec<u64> {
    let mut xs = Vec::with_capacity(N);
    let mut i = 0;
    while i < N {
        xs.push(i as u64);
        i += 1;
    }
    xs
}

/// `sum * 31 + x` over `xs`, wrapping; traps if `xs` isn't ascending.
fn checksum(xs: &[u64]) -> u64 {
    let mut sum: u64 = 0;
    let mut i = 0;
    while i < xs.len() {
        if i > 0 && xs[i - 1] > xs[i] {
            ic0::trap(b"not sorted");
        }
        sum = sum.wrapping_mul(31).wrapping_add(xs[i]);
        i += 1;
    }
    sum
}

fn report(xs: &[u64], before: u64, after: u64) {
    ic0::reply_numbers(&[checksum(xs), after - before, 0]);
}

#[unsafe(export_name = "canister_query sort_none")]
pub extern "C" fn sort_none() {
    let xs = rising();
    let before = ic0::performance_counter();
    let after = ic0::performance_counter();
    report(&xs, before, after);
}

#[unsafe(export_name = "canister_query sort_unstable")]
pub extern "C" fn sort_unstable() {
    let mut xs = random();
    let before = ic0::performance_counter();
    xs.sort_unstable();
    let after = ic0::performance_counter();
    report(&xs, before, after);
}

#[unsafe(export_name = "canister_query sort_unstable_rising")]
pub extern "C" fn sort_unstable_rising() {
    let mut xs = rising();
    let before = ic0::performance_counter();
    xs.sort_unstable();
    let after = ic0::performance_counter();
    report(&xs, before, after);
}

#[unsafe(export_name = "canister_query sort_stable")]
pub extern "C" fn sort_stable() {
    let mut xs = random();
    let before = ic0::performance_counter();
    xs.sort();
    let after = ic0::performance_counter();
    report(&xs, before, after);
}

#[unsafe(export_name = "canister_query sort_stable_rising")]
pub extern "C" fn sort_stable_rising() {
    let mut xs = rising();
    let before = ic0::performance_counter();
    xs.sort();
    let after = ic0::performance_counter();
    report(&xs, before, after);
}
