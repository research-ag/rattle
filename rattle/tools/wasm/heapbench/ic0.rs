// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! The system API for the heap benchmark's Rust canisters, `vec.rs` and `sort.rs`, which include it: the imports
//! declared by hand, and the few functions of `canisters/ic0.rt` that they use. An address or a size is a `usize`.

mod system {
    #[link(wasm_import_module = "ic0")]
    unsafe extern "C" {
        pub fn msg_arg_data_size() -> usize;
        pub fn msg_arg_data_copy(dst: usize, offset: usize, size: usize);
        pub fn msg_reply_data_append(src: usize, size: usize);
        pub fn msg_reply();
        pub fn performance_counter(counter_type: u32) -> u64;
        pub fn trap(src: usize, size: usize) -> !;
    }
}

pub fn trap(message: &[u8]) -> ! {
    unsafe { system::trap(message.as_ptr() as usize, message.len()) }
}

/// The argument as a `u64`, low byte first.
pub fn number() -> u64 {
    let mut bytes = [0u8; 8];
    let size = unsafe { system::msg_arg_data_size() };
    if size != 8 {
        trap(b"the argument is 8 bytes");
    }
    unsafe { system::msg_arg_data_copy(bytes.as_mut_ptr() as usize, 0, 8) };
    u64::from_le_bytes(bytes)
}

pub fn performance_counter() -> u64 {
    unsafe { system::performance_counter(0) }
}

/// Replies with the numbers, 8 bytes each, low byte first.
pub fn reply_numbers(values: &[u64]) {
    let mut out = [0u8; 32];
    for (k, value) in values.iter().enumerate() {
        out[8 * k..8 * k + 8].copy_from_slice(&value.to_le_bytes());
    }
    unsafe {
        system::msg_reply_data_append(out.as_ptr() as usize, 8 * values.len());
        system::msg_reply();
    }
}
