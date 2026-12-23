// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! The Rust side of the benchmark of `README.md`, a line-by-line port of `bench.rt`: each query reads the instruction
//! counter, runs its kernel, reads the counter again, and replies with the checksum, the difference of the two reads,
//! and 0 bytes allocated, each as 8 bytes, least significant first. No `std`, no allocator, and the system API's
//! imports declared here. The profile `release` doesn't check overflow and `checked` does (`rust/Cargo.toml`).

#![no_std]

use core::panic::PanicInfo;

// The system API. An address or a size is a `usize`, which is an `i32` on wasm32 and an `i64` on wasm64, as the
// interface wants.
#[link(wasm_import_module = "ic0")]
unsafe extern "C" {
    fn msg_reply_data_append(src: usize, size: usize);
    fn msg_reply();
    fn performance_counter(counter_type: u32) -> u64;
    fn trap(src: usize, size: usize) -> !;
}

#[panic_handler]
fn panic(_: &PanicInfo) -> ! {
    fail(b"panic")
}

fn fail(message: &[u8]) -> ! {
    unsafe { trap(message.as_ptr() as usize, message.len()) }
}

fn counter() -> u64 {
    unsafe { performance_counter(0) }
}

fn reply(bytes: &[u8]) {
    unsafe {
        msg_reply_data_append(bytes.as_ptr() as usize, bytes.len());
        msg_reply();
    }
}

/// Replies with the three numbers.
fn report(checksum: u64, before: u64, after: u64) {
    let mut out = [0u8; 24];
    let numbers = [checksum, after - before, 0];
    let mut k = 0;
    while k < 3 {
        let bytes = numbers[k].to_le_bytes();
        let mut i = 0;
        while i < 8 {
            out[8 * k + i] = bytes[i];
            i += 1;
        }
        k += 1;
    }
    reply(&out);
}

#[unsafe(export_name = "canister_query empty")]
pub extern "C" fn empty() {
    let before = counter();
    let after = counter();
    report(0, before, after);
}

#[unsafe(export_name = "canister_query mix")]
pub extern "C" fn mix() {
    let before = counter();
    let mut s: u64 = 0;
    let mut i: u64 = 0;
    while i < 1000000 {
        s = (s ^ i).wrapping_mul(0x9E3779B97F4A7C15).wrapping_add(i >> 3);
        i += 1;
    }
    let after = counter();
    report(s, before, after);
}

fn gcd(a: u32, b: u32) -> u32 {
    let mut a = a;
    let mut b = b;
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    a
}

#[unsafe(export_name = "canister_query gcd")]
pub extern "C" fn gcd_sum() {
    let before = counter();
    let mut total: u32 = 0;
    let mut i: u32 = 1;
    while i <= 300 {
        let mut j: u32 = 1;
        while j <= 300 {
            total += gcd(i, j);
            j += 1;
        }
        i += 1;
    }
    let after = counter();
    report(total as u64, before, after);
}

#[unsafe(export_name = "canister_query primes")]
pub extern "C" fn primes() {
    let before = counter();
    let mut count: u32 = 0;
    let mut n: u32 = 2;
    while n < 20000 {
        let mut prime = true;
        let mut d: u32 = 2;
        while d * d <= n {
            if n % d == 0 {
                prime = false;
                break;
            }
            d += 1;
        }
        if prime {
            count += 1;
        }
        n += 1;
    }
    let after = counter();
    report(count as u64, before, after);
}

#[unsafe(export_name = "canister_query collatz")]
pub extern "C" fn collatz() {
    let before = counter();
    let mut total: u64 = 0;
    let mut n: u64 = 1;
    while n <= 10000 {
        let mut x: u64 = n;
        while x != 1 {
            x = if x % 2 == 0 { x / 2 } else { 3 * x + 1 };
            total += 1;
        }
        n += 1;
    }
    let after = counter();
    report(total, before, after);
}

fn fib(n: u32) -> u32 {
    if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

#[unsafe(export_name = "canister_query fib")]
pub extern "C" fn fib24() {
    let before = counter();
    let result = fib(24);
    let after = counter();
    report(result as u64, before, after);
}

#[unsafe(export_name = "canister_query xorshift")]
pub extern "C" fn xorshift() {
    let before = counter();
    let mut x: u64 = 88172645463325252;
    let mut i: u32 = 0;
    while i < 1000000 {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        i += 1;
    }
    let after = counter();
    report(x, before, after);
}

// ---- Sorting 1,000 numbers

/// How many numbers the sort tasks sort.
const SORTED: usize = 1000;

/// The insertion sort of `canisters/generic.rt`.
fn sort<T: Ord + Copy>(xs: &mut [T]) {
    let n = xs.len();
    let mut i = 1;
    while i < n {
        let mut j = i;
        while j > 0 && xs[j - 1] > xs[j] {
            xs.swap(j - 1, j);
            j -= 1;
        }
        i += 1;
    }
}

/// The same insertion sort without `swap`: the two elements are exchanged by indexing, which has no run-time check
/// in Rattle (in-bounds is a precondition); in Rust indexing checks as `swap` does, and LLVM removes both.
fn sort_indexed<T: Ord + Copy>(xs: &mut [T]) {
    let n = xs.len();
    let mut i = 1;
    while i < n {
        let mut j = i;
        while j > 0 && xs[j - 1] > xs[j] {
            let t = xs[j - 1];
            xs[j - 1] = xs[j];
            xs[j] = t;
            j -= 1;
        }
        i += 1;
    }
}

/// Fills `xs` with the steps of xorshift64 (13, 7, 17) from the seed of `xorshift`.
fn fill_random(xs: &mut [u64]) {
    let mut x: u64 = 88172645463325252;
    let mut i = 0;
    while i < xs.len() {
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        xs[i] = x;
        i += 1;
    }
}

/// Fills `xs` with 0, 1, 2, …
fn fill_rising(xs: &mut [u64]) {
    let mut i = 0;
    while i < xs.len() {
        xs[i] = i as u64;
        i += 1;
    }
}

/// `sum * 31 + x` over `xs`, wrapping; traps if `xs` isn't ascending.
fn checksum(xs: &[u64]) -> u64 {
    let mut sum: u64 = 0;
    let mut i = 0;
    while i < xs.len() {
        if i > 0 && xs[i - 1] > xs[i] {
            fail(b"not sorted");
        }
        sum = sum.wrapping_mul(31).wrapping_add(xs[i]);
        i += 1;
    }
    sum
}

/// The other sort tasks without the sort: what their counter reads cost, and the bytes that they share.
#[unsafe(export_name = "canister_query sort_none")]
pub extern "C" fn sort_none() {
    let mut xs = [0u64; SORTED];
    fill_rising(&mut xs);
    let before = counter();
    let after = counter();
    report(checksum(&xs), before, after);
}

#[unsafe(export_name = "canister_query sort_insertion")]
pub extern "C" fn sort_insertion() {
    let mut xs = [0u64; SORTED];
    fill_random(&mut xs);
    let before = counter();
    sort(&mut xs);
    let after = counter();
    report(checksum(&xs), before, after);
}

#[unsafe(export_name = "canister_query sort_insertion_indexed")]
pub extern "C" fn sort_insertion_indexed() {
    let mut xs = [0u64; SORTED];
    fill_random(&mut xs);
    let before = counter();
    sort_indexed(&mut xs);
    let after = counter();
    report(checksum(&xs), before, after);
}

#[unsafe(export_name = "canister_query sort_unstable")]
pub extern "C" fn sort_unstable() {
    let mut xs = [0u64; SORTED];
    fill_random(&mut xs);
    let before = counter();
    xs.sort_unstable();
    let after = counter();
    report(checksum(&xs), before, after);
}

#[unsafe(export_name = "canister_query sort_unstable_rising")]
pub extern "C" fn sort_unstable_rising() {
    let mut xs = [0u64; SORTED];
    fill_rising(&mut xs);
    let before = counter();
    xs.sort_unstable();
    let after = counter();
    report(checksum(&xs), before, after);
}
