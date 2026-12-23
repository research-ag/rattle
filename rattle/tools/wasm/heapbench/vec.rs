// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! The heap benchmark's Rust canister, a port of `vec.rt`: a `Vec<u64>` kept between messages, on `std`'s allocator
//! for wasm32-unknown-unknown, dlmalloc. A thread local with a `RefCell` stands for `ic0::State`. See `README.md`.

use std::cell::RefCell;

#[allow(dead_code)]
#[path = "ic0.rs"]
mod ic0;

thread_local! {
    static LIST: RefCell<Vec<u64>> = const { RefCell::new(Vec::new()) };
}

/// Pushes 0, 1, …, n − 1. Replies with the length, the instructions of the pushes, the capacity, and 0.
#[unsafe(export_name = "canister_update grow")]
pub extern "C" fn grow() {
    let n = ic0::number();
    let c0 = ic0::performance_counter();
    let (length, capacity) = LIST.with(|list| {
        let mut list = list.borrow_mut();
        let mut i = 0u64;
        while i < n {
            list.push(i);
            i += 1;
        }
        (list.len() as u64, list.capacity() as u64)
    });
    let c1 = ic0::performance_counter();
    ic0::reply_numbers(&[length, c1 - c0, capacity, 0]);
}

/// Pops every element, last first, into a checksum, then gives the buffer back with `shrink_to_fit`. Replies with the
/// checksum, the instructions of the pops, those of `shrink_to_fit`, and the capacity left.
#[unsafe(export_name = "canister_update shrink")]
pub extern "C" fn shrink() {
    let c0 = ic0::performance_counter();
    let sum = LIST.with(|list| {
        let mut list = list.borrow_mut();
        let mut sum = 0u64;
        while let Some(x) = list.pop() {
            sum = sum.wrapping_mul(31).wrapping_add(x);
        }
        sum
    });
    let c1 = ic0::performance_counter();
    let capacity = LIST.with(|list| {
        let mut list = list.borrow_mut();
        list.shrink_to_fit();
        list.capacity() as u64
    });
    let c2 = ic0::performance_counter();
    ic0::reply_numbers(&[sum, c1 - c0, c2 - c1, capacity]);
}
