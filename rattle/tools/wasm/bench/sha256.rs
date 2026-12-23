// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! The Rust side of the SHA-256 benchmark of `README.md`: everything below the module `ic0` is `sha256.rt` as it is,
//! `sha256_unrolled` included (written by `sha256_gen.py`), with the exports named as the system API wants them, and
//! a method `sha256_crate` on the crate `sha2`. No `std`, no allocator; `ic0` declares the imports it needs.

#![no_std]

use core::panic::PanicInfo;

#[panic_handler]
fn panic(_: &PanicInfo) -> ! {
    ic0::trap(b"panic")
}

/// The functions of `canisters/ic0.rt` that `sha256.rt` uses, over the system API. An address or a size is a
/// `usize`, which is an `i32` on wasm32 and an `i64` on wasm64, as the interface wants.
mod ic0 {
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
    use system::*;

    pub fn trap(message: &[u8]) -> ! {
        unsafe { system::trap(message.as_ptr() as usize, message.len()) }
    }

    /// Copies the argument into `buffer` and gives its size; traps if it doesn't fit.
    pub fn argument(buffer: &mut [u8]) -> usize {
        let size = unsafe { msg_arg_data_size() };
        if size > buffer.len() {
            trap(b"argument too long");
        }
        unsafe { msg_arg_data_copy(buffer.as_mut_ptr() as usize, 0, size) };
        size
    }

    pub fn reply(bytes: &[u8]) {
        unsafe {
            msg_reply_data_append(bytes.as_ptr() as usize, bytes.len());
            msg_reply();
        }
    }

    pub fn performance_counter(kind: u32) -> u64 {
        unsafe { system::performance_counter(kind) }
    }

    pub fn le_bytes(value: u64) -> [u8; 8] {
        value.to_le_bytes()
    }
}

/// SHA-256 of the message with the crate `sha2`, default features off, so without assembly.
fn sha256_crate(message: &[u8]) -> [u8; 32] {
    use sha2::{Digest, Sha256};
    Sha256::digest(message).into()
}

/// Hashes the argument twice in one message with the crate `sha2`, and replies as `reply_twice` says.
#[unsafe(export_name = "canister_query sha256_crate")]
pub extern "C" fn sha256_crate_query() {
    let mut buffer = [0u8; 55];
    let size = ic0::argument(&mut buffer);
    let (message, _) = buffer.split_at(size);
    let c0 = ic0::performance_counter(0);
    let first = sha256_crate(message);
    let c1 = ic0::performance_counter(0);
    let second = sha256_crate(message);
    let c2 = ic0::performance_counter(0);
    reply_twice(first, second, c0, c1, c2);
}

// ---- sha256.rt from here on

static K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

fn rotr(x: u32, n: u32) -> u32 {
    x.rotate_right(n)
}

/// One 64-byte block into the state.
fn compress(state: &mut [u32; 8], block: &[u8; 64]) {
    let mut w = [0u32; 64];
    let mut t = 0;
    while t < 16 {
        w[t] = ((block[4 * t] as u32) << 24) | ((block[4 * t + 1] as u32) << 16) | ((block[4 * t + 2] as u32) << 8)
            | (block[4 * t + 3] as u32);
        t += 1;
    }
    while t < 64 {
        let s0 = rotr(w[t - 15], 7) ^ rotr(w[t - 15], 18) ^ (w[t - 15] >> 3);
        let s1 = rotr(w[t - 2], 17) ^ rotr(w[t - 2], 19) ^ (w[t - 2] >> 10);
        w[t] = w[t - 16].wrapping_add(s0).wrapping_add(w[t - 7]).wrapping_add(s1);
        t += 1;
    }
    let mut a = state[0];
    let mut b = state[1];
    let mut c = state[2];
    let mut d = state[3];
    let mut e = state[4];
    let mut f = state[5];
    let mut g = state[6];
    let mut h = state[7];
    t = 0;
    while t < 64 {
        let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        let ch = (e & f) ^ (!e & g);
        let t1 = h.wrapping_add(s1).wrapping_add(ch).wrapping_add(K[t]).wrapping_add(w[t]);
        let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        let t2 = s0.wrapping_add(maj);
        h = g;
        g = f;
        f = e;
        e = d.wrapping_add(t1);
        d = c;
        c = b;
        b = a;
        a = t1.wrapping_add(t2);
        t += 1;
    }
    state[0] = state[0].wrapping_add(a);
    state[1] = state[1].wrapping_add(b);
    state[2] = state[2].wrapping_add(c);
    state[3] = state[3].wrapping_add(d);
    state[4] = state[4].wrapping_add(e);
    state[5] = state[5].wrapping_add(f);
    state[6] = state[6].wrapping_add(g);
    state[7] = state[7].wrapping_add(h);
}

/// SHA-256 of a message of up to 55 bytes, with loops: the schedule is an array in memory.
fn sha256_loops(message: &[u8]) -> [u8; 32] {
    let mut state: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ];
    let mut block = [0u8; 64];
    let n = message.len();
    let mut i = 0;
    while i < n {
        block[i] = message[i];
        i += 1;
    }
    block[n] = 0x80;
    let bits = (n as u64) * 8;
    let mut k = 0;
    while k < 8 {
        block[63 - k] = (bits >> (8 * k as u64)) as u8;
        k += 1;
    }
    compress(&mut state, &block);
    let mut out = [0u8; 32];
    let mut j = 0;
    while j < 8 {
        out[4 * j] = (state[j] >> 24) as u8;
        out[4 * j + 1] = (state[j] >> 16) as u8;
        out[4 * j + 2] = (state[j] >> 8) as u8;
        out[4 * j + 3] = state[j] as u8;
        j += 1;
    }
    out
}

// BEGIN: written by sha256_gen.py; edit that instead.
/// SHA-256 of a message of up to 55 bytes, written out: the 64 words of the schedule and the eight working
/// variables are locals, the constants are inline, and the digest is stored from the locals.
fn sha256_unrolled(message: &[u8]) -> [u8; 32] {
    let mut block = [0u8; 64];
    let n = message.len();
    let mut i = 0;
    while i < n {
        block[i] = message[i];
        i += 1;
    }
    block[n] = 0x80;
    // The length in bits is at most 440, so it takes the last two bytes.
    let bits = n * 8;
    block[62] = (bits >> 8) as u8;
    block[63] = bits as u8;
    let w0 = ((block[0] as u32) << 24) | ((block[1] as u32) << 16) | ((block[2] as u32) << 8) | (block[3] as u32);
    let w1 = ((block[4] as u32) << 24) | ((block[5] as u32) << 16) | ((block[6] as u32) << 8) | (block[7] as u32);
    let w2 = ((block[8] as u32) << 24) | ((block[9] as u32) << 16) | ((block[10] as u32) << 8) | (block[11] as u32);
    let w3 = ((block[12] as u32) << 24) | ((block[13] as u32) << 16) | ((block[14] as u32) << 8) | (block[15] as u32);
    let w4 = ((block[16] as u32) << 24) | ((block[17] as u32) << 16) | ((block[18] as u32) << 8) | (block[19] as u32);
    let w5 = ((block[20] as u32) << 24) | ((block[21] as u32) << 16) | ((block[22] as u32) << 8) | (block[23] as u32);
    let w6 = ((block[24] as u32) << 24) | ((block[25] as u32) << 16) | ((block[26] as u32) << 8) | (block[27] as u32);
    let w7 = ((block[28] as u32) << 24) | ((block[29] as u32) << 16) | ((block[30] as u32) << 8) | (block[31] as u32);
    let w8 = ((block[32] as u32) << 24) | ((block[33] as u32) << 16) | ((block[34] as u32) << 8) | (block[35] as u32);
    let w9 = ((block[36] as u32) << 24) | ((block[37] as u32) << 16) | ((block[38] as u32) << 8) | (block[39] as u32);
    let w10 = ((block[40] as u32) << 24) | ((block[41] as u32) << 16) | ((block[42] as u32) << 8) | (block[43] as u32);
    let w11 = ((block[44] as u32) << 24) | ((block[45] as u32) << 16) | ((block[46] as u32) << 8) | (block[47] as u32);
    let w12 = ((block[48] as u32) << 24) | ((block[49] as u32) << 16) | ((block[50] as u32) << 8) | (block[51] as u32);
    let w13 = ((block[52] as u32) << 24) | ((block[53] as u32) << 16) | ((block[54] as u32) << 8) | (block[55] as u32);
    let w14 = ((block[56] as u32) << 24) | ((block[57] as u32) << 16) | ((block[58] as u32) << 8) | (block[59] as u32);
    let w15 = ((block[60] as u32) << 24) | ((block[61] as u32) << 16) | ((block[62] as u32) << 8) | (block[63] as u32);
    let w16 = w0
        .wrapping_add(w1.rotate_right(7) ^ w1.rotate_right(18) ^ (w1 >> 3))
        .wrapping_add(w9)
        .wrapping_add(w14.rotate_right(17) ^ w14.rotate_right(19) ^ (w14 >> 10));
    let w17 = w1
        .wrapping_add(w2.rotate_right(7) ^ w2.rotate_right(18) ^ (w2 >> 3))
        .wrapping_add(w10)
        .wrapping_add(w15.rotate_right(17) ^ w15.rotate_right(19) ^ (w15 >> 10));
    let w18 = w2
        .wrapping_add(w3.rotate_right(7) ^ w3.rotate_right(18) ^ (w3 >> 3))
        .wrapping_add(w11)
        .wrapping_add(w16.rotate_right(17) ^ w16.rotate_right(19) ^ (w16 >> 10));
    let w19 = w3
        .wrapping_add(w4.rotate_right(7) ^ w4.rotate_right(18) ^ (w4 >> 3))
        .wrapping_add(w12)
        .wrapping_add(w17.rotate_right(17) ^ w17.rotate_right(19) ^ (w17 >> 10));
    let w20 = w4
        .wrapping_add(w5.rotate_right(7) ^ w5.rotate_right(18) ^ (w5 >> 3))
        .wrapping_add(w13)
        .wrapping_add(w18.rotate_right(17) ^ w18.rotate_right(19) ^ (w18 >> 10));
    let w21 = w5
        .wrapping_add(w6.rotate_right(7) ^ w6.rotate_right(18) ^ (w6 >> 3))
        .wrapping_add(w14)
        .wrapping_add(w19.rotate_right(17) ^ w19.rotate_right(19) ^ (w19 >> 10));
    let w22 = w6
        .wrapping_add(w7.rotate_right(7) ^ w7.rotate_right(18) ^ (w7 >> 3))
        .wrapping_add(w15)
        .wrapping_add(w20.rotate_right(17) ^ w20.rotate_right(19) ^ (w20 >> 10));
    let w23 = w7
        .wrapping_add(w8.rotate_right(7) ^ w8.rotate_right(18) ^ (w8 >> 3))
        .wrapping_add(w16)
        .wrapping_add(w21.rotate_right(17) ^ w21.rotate_right(19) ^ (w21 >> 10));
    let w24 = w8
        .wrapping_add(w9.rotate_right(7) ^ w9.rotate_right(18) ^ (w9 >> 3))
        .wrapping_add(w17)
        .wrapping_add(w22.rotate_right(17) ^ w22.rotate_right(19) ^ (w22 >> 10));
    let w25 = w9
        .wrapping_add(w10.rotate_right(7) ^ w10.rotate_right(18) ^ (w10 >> 3))
        .wrapping_add(w18)
        .wrapping_add(w23.rotate_right(17) ^ w23.rotate_right(19) ^ (w23 >> 10));
    let w26 = w10
        .wrapping_add(w11.rotate_right(7) ^ w11.rotate_right(18) ^ (w11 >> 3))
        .wrapping_add(w19)
        .wrapping_add(w24.rotate_right(17) ^ w24.rotate_right(19) ^ (w24 >> 10));
    let w27 = w11
        .wrapping_add(w12.rotate_right(7) ^ w12.rotate_right(18) ^ (w12 >> 3))
        .wrapping_add(w20)
        .wrapping_add(w25.rotate_right(17) ^ w25.rotate_right(19) ^ (w25 >> 10));
    let w28 = w12
        .wrapping_add(w13.rotate_right(7) ^ w13.rotate_right(18) ^ (w13 >> 3))
        .wrapping_add(w21)
        .wrapping_add(w26.rotate_right(17) ^ w26.rotate_right(19) ^ (w26 >> 10));
    let w29 = w13
        .wrapping_add(w14.rotate_right(7) ^ w14.rotate_right(18) ^ (w14 >> 3))
        .wrapping_add(w22)
        .wrapping_add(w27.rotate_right(17) ^ w27.rotate_right(19) ^ (w27 >> 10));
    let w30 = w14
        .wrapping_add(w15.rotate_right(7) ^ w15.rotate_right(18) ^ (w15 >> 3))
        .wrapping_add(w23)
        .wrapping_add(w28.rotate_right(17) ^ w28.rotate_right(19) ^ (w28 >> 10));
    let w31 = w15
        .wrapping_add(w16.rotate_right(7) ^ w16.rotate_right(18) ^ (w16 >> 3))
        .wrapping_add(w24)
        .wrapping_add(w29.rotate_right(17) ^ w29.rotate_right(19) ^ (w29 >> 10));
    let w32 = w16
        .wrapping_add(w17.rotate_right(7) ^ w17.rotate_right(18) ^ (w17 >> 3))
        .wrapping_add(w25)
        .wrapping_add(w30.rotate_right(17) ^ w30.rotate_right(19) ^ (w30 >> 10));
    let w33 = w17
        .wrapping_add(w18.rotate_right(7) ^ w18.rotate_right(18) ^ (w18 >> 3))
        .wrapping_add(w26)
        .wrapping_add(w31.rotate_right(17) ^ w31.rotate_right(19) ^ (w31 >> 10));
    let w34 = w18
        .wrapping_add(w19.rotate_right(7) ^ w19.rotate_right(18) ^ (w19 >> 3))
        .wrapping_add(w27)
        .wrapping_add(w32.rotate_right(17) ^ w32.rotate_right(19) ^ (w32 >> 10));
    let w35 = w19
        .wrapping_add(w20.rotate_right(7) ^ w20.rotate_right(18) ^ (w20 >> 3))
        .wrapping_add(w28)
        .wrapping_add(w33.rotate_right(17) ^ w33.rotate_right(19) ^ (w33 >> 10));
    let w36 = w20
        .wrapping_add(w21.rotate_right(7) ^ w21.rotate_right(18) ^ (w21 >> 3))
        .wrapping_add(w29)
        .wrapping_add(w34.rotate_right(17) ^ w34.rotate_right(19) ^ (w34 >> 10));
    let w37 = w21
        .wrapping_add(w22.rotate_right(7) ^ w22.rotate_right(18) ^ (w22 >> 3))
        .wrapping_add(w30)
        .wrapping_add(w35.rotate_right(17) ^ w35.rotate_right(19) ^ (w35 >> 10));
    let w38 = w22
        .wrapping_add(w23.rotate_right(7) ^ w23.rotate_right(18) ^ (w23 >> 3))
        .wrapping_add(w31)
        .wrapping_add(w36.rotate_right(17) ^ w36.rotate_right(19) ^ (w36 >> 10));
    let w39 = w23
        .wrapping_add(w24.rotate_right(7) ^ w24.rotate_right(18) ^ (w24 >> 3))
        .wrapping_add(w32)
        .wrapping_add(w37.rotate_right(17) ^ w37.rotate_right(19) ^ (w37 >> 10));
    let w40 = w24
        .wrapping_add(w25.rotate_right(7) ^ w25.rotate_right(18) ^ (w25 >> 3))
        .wrapping_add(w33)
        .wrapping_add(w38.rotate_right(17) ^ w38.rotate_right(19) ^ (w38 >> 10));
    let w41 = w25
        .wrapping_add(w26.rotate_right(7) ^ w26.rotate_right(18) ^ (w26 >> 3))
        .wrapping_add(w34)
        .wrapping_add(w39.rotate_right(17) ^ w39.rotate_right(19) ^ (w39 >> 10));
    let w42 = w26
        .wrapping_add(w27.rotate_right(7) ^ w27.rotate_right(18) ^ (w27 >> 3))
        .wrapping_add(w35)
        .wrapping_add(w40.rotate_right(17) ^ w40.rotate_right(19) ^ (w40 >> 10));
    let w43 = w27
        .wrapping_add(w28.rotate_right(7) ^ w28.rotate_right(18) ^ (w28 >> 3))
        .wrapping_add(w36)
        .wrapping_add(w41.rotate_right(17) ^ w41.rotate_right(19) ^ (w41 >> 10));
    let w44 = w28
        .wrapping_add(w29.rotate_right(7) ^ w29.rotate_right(18) ^ (w29 >> 3))
        .wrapping_add(w37)
        .wrapping_add(w42.rotate_right(17) ^ w42.rotate_right(19) ^ (w42 >> 10));
    let w45 = w29
        .wrapping_add(w30.rotate_right(7) ^ w30.rotate_right(18) ^ (w30 >> 3))
        .wrapping_add(w38)
        .wrapping_add(w43.rotate_right(17) ^ w43.rotate_right(19) ^ (w43 >> 10));
    let w46 = w30
        .wrapping_add(w31.rotate_right(7) ^ w31.rotate_right(18) ^ (w31 >> 3))
        .wrapping_add(w39)
        .wrapping_add(w44.rotate_right(17) ^ w44.rotate_right(19) ^ (w44 >> 10));
    let w47 = w31
        .wrapping_add(w32.rotate_right(7) ^ w32.rotate_right(18) ^ (w32 >> 3))
        .wrapping_add(w40)
        .wrapping_add(w45.rotate_right(17) ^ w45.rotate_right(19) ^ (w45 >> 10));
    let w48 = w32
        .wrapping_add(w33.rotate_right(7) ^ w33.rotate_right(18) ^ (w33 >> 3))
        .wrapping_add(w41)
        .wrapping_add(w46.rotate_right(17) ^ w46.rotate_right(19) ^ (w46 >> 10));
    let w49 = w33
        .wrapping_add(w34.rotate_right(7) ^ w34.rotate_right(18) ^ (w34 >> 3))
        .wrapping_add(w42)
        .wrapping_add(w47.rotate_right(17) ^ w47.rotate_right(19) ^ (w47 >> 10));
    let w50 = w34
        .wrapping_add(w35.rotate_right(7) ^ w35.rotate_right(18) ^ (w35 >> 3))
        .wrapping_add(w43)
        .wrapping_add(w48.rotate_right(17) ^ w48.rotate_right(19) ^ (w48 >> 10));
    let w51 = w35
        .wrapping_add(w36.rotate_right(7) ^ w36.rotate_right(18) ^ (w36 >> 3))
        .wrapping_add(w44)
        .wrapping_add(w49.rotate_right(17) ^ w49.rotate_right(19) ^ (w49 >> 10));
    let w52 = w36
        .wrapping_add(w37.rotate_right(7) ^ w37.rotate_right(18) ^ (w37 >> 3))
        .wrapping_add(w45)
        .wrapping_add(w50.rotate_right(17) ^ w50.rotate_right(19) ^ (w50 >> 10));
    let w53 = w37
        .wrapping_add(w38.rotate_right(7) ^ w38.rotate_right(18) ^ (w38 >> 3))
        .wrapping_add(w46)
        .wrapping_add(w51.rotate_right(17) ^ w51.rotate_right(19) ^ (w51 >> 10));
    let w54 = w38
        .wrapping_add(w39.rotate_right(7) ^ w39.rotate_right(18) ^ (w39 >> 3))
        .wrapping_add(w47)
        .wrapping_add(w52.rotate_right(17) ^ w52.rotate_right(19) ^ (w52 >> 10));
    let w55 = w39
        .wrapping_add(w40.rotate_right(7) ^ w40.rotate_right(18) ^ (w40 >> 3))
        .wrapping_add(w48)
        .wrapping_add(w53.rotate_right(17) ^ w53.rotate_right(19) ^ (w53 >> 10));
    let w56 = w40
        .wrapping_add(w41.rotate_right(7) ^ w41.rotate_right(18) ^ (w41 >> 3))
        .wrapping_add(w49)
        .wrapping_add(w54.rotate_right(17) ^ w54.rotate_right(19) ^ (w54 >> 10));
    let w57 = w41
        .wrapping_add(w42.rotate_right(7) ^ w42.rotate_right(18) ^ (w42 >> 3))
        .wrapping_add(w50)
        .wrapping_add(w55.rotate_right(17) ^ w55.rotate_right(19) ^ (w55 >> 10));
    let w58 = w42
        .wrapping_add(w43.rotate_right(7) ^ w43.rotate_right(18) ^ (w43 >> 3))
        .wrapping_add(w51)
        .wrapping_add(w56.rotate_right(17) ^ w56.rotate_right(19) ^ (w56 >> 10));
    let w59 = w43
        .wrapping_add(w44.rotate_right(7) ^ w44.rotate_right(18) ^ (w44 >> 3))
        .wrapping_add(w52)
        .wrapping_add(w57.rotate_right(17) ^ w57.rotate_right(19) ^ (w57 >> 10));
    let w60 = w44
        .wrapping_add(w45.rotate_right(7) ^ w45.rotate_right(18) ^ (w45 >> 3))
        .wrapping_add(w53)
        .wrapping_add(w58.rotate_right(17) ^ w58.rotate_right(19) ^ (w58 >> 10));
    let w61 = w45
        .wrapping_add(w46.rotate_right(7) ^ w46.rotate_right(18) ^ (w46 >> 3))
        .wrapping_add(w54)
        .wrapping_add(w59.rotate_right(17) ^ w59.rotate_right(19) ^ (w59 >> 10));
    let w62 = w46
        .wrapping_add(w47.rotate_right(7) ^ w47.rotate_right(18) ^ (w47 >> 3))
        .wrapping_add(w55)
        .wrapping_add(w60.rotate_right(17) ^ w60.rotate_right(19) ^ (w60 >> 10));
    let w63 = w47
        .wrapping_add(w48.rotate_right(7) ^ w48.rotate_right(18) ^ (w48 >> 3))
        .wrapping_add(w56)
        .wrapping_add(w61.rotate_right(17) ^ w61.rotate_right(19) ^ (w61 >> 10));
    let a0: u32 = 0x6a09e667;
    let b0: u32 = 0xbb67ae85;
    let c0: u32 = 0x3c6ef372;
    let d0: u32 = 0xa54ff53a;
    let e0: u32 = 0x510e527f;
    let f0: u32 = 0x9b05688c;
    let g0: u32 = 0x1f83d9ab;
    let h0: u32 = 0x5be0cd19;
    let t0 = h0
        .wrapping_add(e0.rotate_right(6) ^ e0.rotate_right(11) ^ e0.rotate_right(25))
        .wrapping_add((e0 & f0) ^ (!e0 & g0))
        .wrapping_add(0x428a2f98)
        .wrapping_add(w0);
    let u0 = (a0.rotate_right(2) ^ a0.rotate_right(13) ^ a0.rotate_right(22))
        .wrapping_add((a0 & b0) ^ (a0 & c0) ^ (b0 & c0));
    let e1 = d0.wrapping_add(t0);
    let a1 = t0.wrapping_add(u0);
    let t1 = g0
        .wrapping_add(e1.rotate_right(6) ^ e1.rotate_right(11) ^ e1.rotate_right(25))
        .wrapping_add((e1 & e0) ^ (!e1 & f0))
        .wrapping_add(0x71374491)
        .wrapping_add(w1);
    let u1 = (a1.rotate_right(2) ^ a1.rotate_right(13) ^ a1.rotate_right(22))
        .wrapping_add((a1 & a0) ^ (a1 & b0) ^ (a0 & b0));
    let e2 = c0.wrapping_add(t1);
    let a2 = t1.wrapping_add(u1);
    let t2 = f0
        .wrapping_add(e2.rotate_right(6) ^ e2.rotate_right(11) ^ e2.rotate_right(25))
        .wrapping_add((e2 & e1) ^ (!e2 & e0))
        .wrapping_add(0xb5c0fbcf)
        .wrapping_add(w2);
    let u2 = (a2.rotate_right(2) ^ a2.rotate_right(13) ^ a2.rotate_right(22))
        .wrapping_add((a2 & a1) ^ (a2 & a0) ^ (a1 & a0));
    let e3 = b0.wrapping_add(t2);
    let a3 = t2.wrapping_add(u2);
    let t3 = e0
        .wrapping_add(e3.rotate_right(6) ^ e3.rotate_right(11) ^ e3.rotate_right(25))
        .wrapping_add((e3 & e2) ^ (!e3 & e1))
        .wrapping_add(0xe9b5dba5)
        .wrapping_add(w3);
    let u3 = (a3.rotate_right(2) ^ a3.rotate_right(13) ^ a3.rotate_right(22))
        .wrapping_add((a3 & a2) ^ (a3 & a1) ^ (a2 & a1));
    let e4 = a0.wrapping_add(t3);
    let a4 = t3.wrapping_add(u3);
    let t4 = e1
        .wrapping_add(e4.rotate_right(6) ^ e4.rotate_right(11) ^ e4.rotate_right(25))
        .wrapping_add((e4 & e3) ^ (!e4 & e2))
        .wrapping_add(0x3956c25b)
        .wrapping_add(w4);
    let u4 = (a4.rotate_right(2) ^ a4.rotate_right(13) ^ a4.rotate_right(22))
        .wrapping_add((a4 & a3) ^ (a4 & a2) ^ (a3 & a2));
    let e5 = a1.wrapping_add(t4);
    let a5 = t4.wrapping_add(u4);
    let t5 = e2
        .wrapping_add(e5.rotate_right(6) ^ e5.rotate_right(11) ^ e5.rotate_right(25))
        .wrapping_add((e5 & e4) ^ (!e5 & e3))
        .wrapping_add(0x59f111f1)
        .wrapping_add(w5);
    let u5 = (a5.rotate_right(2) ^ a5.rotate_right(13) ^ a5.rotate_right(22))
        .wrapping_add((a5 & a4) ^ (a5 & a3) ^ (a4 & a3));
    let e6 = a2.wrapping_add(t5);
    let a6 = t5.wrapping_add(u5);
    let t6 = e3
        .wrapping_add(e6.rotate_right(6) ^ e6.rotate_right(11) ^ e6.rotate_right(25))
        .wrapping_add((e6 & e5) ^ (!e6 & e4))
        .wrapping_add(0x923f82a4)
        .wrapping_add(w6);
    let u6 = (a6.rotate_right(2) ^ a6.rotate_right(13) ^ a6.rotate_right(22))
        .wrapping_add((a6 & a5) ^ (a6 & a4) ^ (a5 & a4));
    let e7 = a3.wrapping_add(t6);
    let a7 = t6.wrapping_add(u6);
    let t7 = e4
        .wrapping_add(e7.rotate_right(6) ^ e7.rotate_right(11) ^ e7.rotate_right(25))
        .wrapping_add((e7 & e6) ^ (!e7 & e5))
        .wrapping_add(0xab1c5ed5)
        .wrapping_add(w7);
    let u7 = (a7.rotate_right(2) ^ a7.rotate_right(13) ^ a7.rotate_right(22))
        .wrapping_add((a7 & a6) ^ (a7 & a5) ^ (a6 & a5));
    let e8 = a4.wrapping_add(t7);
    let a8 = t7.wrapping_add(u7);
    let t8 = e5
        .wrapping_add(e8.rotate_right(6) ^ e8.rotate_right(11) ^ e8.rotate_right(25))
        .wrapping_add((e8 & e7) ^ (!e8 & e6))
        .wrapping_add(0xd807aa98)
        .wrapping_add(w8);
    let u8 = (a8.rotate_right(2) ^ a8.rotate_right(13) ^ a8.rotate_right(22))
        .wrapping_add((a8 & a7) ^ (a8 & a6) ^ (a7 & a6));
    let e9 = a5.wrapping_add(t8);
    let a9 = t8.wrapping_add(u8);
    let t9 = e6
        .wrapping_add(e9.rotate_right(6) ^ e9.rotate_right(11) ^ e9.rotate_right(25))
        .wrapping_add((e9 & e8) ^ (!e9 & e7))
        .wrapping_add(0x12835b01)
        .wrapping_add(w9);
    let u9 = (a9.rotate_right(2) ^ a9.rotate_right(13) ^ a9.rotate_right(22))
        .wrapping_add((a9 & a8) ^ (a9 & a7) ^ (a8 & a7));
    let e10 = a6.wrapping_add(t9);
    let a10 = t9.wrapping_add(u9);
    let t10 = e7
        .wrapping_add(e10.rotate_right(6) ^ e10.rotate_right(11) ^ e10.rotate_right(25))
        .wrapping_add((e10 & e9) ^ (!e10 & e8))
        .wrapping_add(0x243185be)
        .wrapping_add(w10);
    let u10 = (a10.rotate_right(2) ^ a10.rotate_right(13) ^ a10.rotate_right(22))
        .wrapping_add((a10 & a9) ^ (a10 & a8) ^ (a9 & a8));
    let e11 = a7.wrapping_add(t10);
    let a11 = t10.wrapping_add(u10);
    let t11 = e8
        .wrapping_add(e11.rotate_right(6) ^ e11.rotate_right(11) ^ e11.rotate_right(25))
        .wrapping_add((e11 & e10) ^ (!e11 & e9))
        .wrapping_add(0x550c7dc3)
        .wrapping_add(w11);
    let u11 = (a11.rotate_right(2) ^ a11.rotate_right(13) ^ a11.rotate_right(22))
        .wrapping_add((a11 & a10) ^ (a11 & a9) ^ (a10 & a9));
    let e12 = a8.wrapping_add(t11);
    let a12 = t11.wrapping_add(u11);
    let t12 = e9
        .wrapping_add(e12.rotate_right(6) ^ e12.rotate_right(11) ^ e12.rotate_right(25))
        .wrapping_add((e12 & e11) ^ (!e12 & e10))
        .wrapping_add(0x72be5d74)
        .wrapping_add(w12);
    let u12 = (a12.rotate_right(2) ^ a12.rotate_right(13) ^ a12.rotate_right(22))
        .wrapping_add((a12 & a11) ^ (a12 & a10) ^ (a11 & a10));
    let e13 = a9.wrapping_add(t12);
    let a13 = t12.wrapping_add(u12);
    let t13 = e10
        .wrapping_add(e13.rotate_right(6) ^ e13.rotate_right(11) ^ e13.rotate_right(25))
        .wrapping_add((e13 & e12) ^ (!e13 & e11))
        .wrapping_add(0x80deb1fe)
        .wrapping_add(w13);
    let u13 = (a13.rotate_right(2) ^ a13.rotate_right(13) ^ a13.rotate_right(22))
        .wrapping_add((a13 & a12) ^ (a13 & a11) ^ (a12 & a11));
    let e14 = a10.wrapping_add(t13);
    let a14 = t13.wrapping_add(u13);
    let t14 = e11
        .wrapping_add(e14.rotate_right(6) ^ e14.rotate_right(11) ^ e14.rotate_right(25))
        .wrapping_add((e14 & e13) ^ (!e14 & e12))
        .wrapping_add(0x9bdc06a7)
        .wrapping_add(w14);
    let u14 = (a14.rotate_right(2) ^ a14.rotate_right(13) ^ a14.rotate_right(22))
        .wrapping_add((a14 & a13) ^ (a14 & a12) ^ (a13 & a12));
    let e15 = a11.wrapping_add(t14);
    let a15 = t14.wrapping_add(u14);
    let t15 = e12
        .wrapping_add(e15.rotate_right(6) ^ e15.rotate_right(11) ^ e15.rotate_right(25))
        .wrapping_add((e15 & e14) ^ (!e15 & e13))
        .wrapping_add(0xc19bf174)
        .wrapping_add(w15);
    let u15 = (a15.rotate_right(2) ^ a15.rotate_right(13) ^ a15.rotate_right(22))
        .wrapping_add((a15 & a14) ^ (a15 & a13) ^ (a14 & a13));
    let e16 = a12.wrapping_add(t15);
    let a16 = t15.wrapping_add(u15);
    let t16 = e13
        .wrapping_add(e16.rotate_right(6) ^ e16.rotate_right(11) ^ e16.rotate_right(25))
        .wrapping_add((e16 & e15) ^ (!e16 & e14))
        .wrapping_add(0xe49b69c1)
        .wrapping_add(w16);
    let u16 = (a16.rotate_right(2) ^ a16.rotate_right(13) ^ a16.rotate_right(22))
        .wrapping_add((a16 & a15) ^ (a16 & a14) ^ (a15 & a14));
    let e17 = a13.wrapping_add(t16);
    let a17 = t16.wrapping_add(u16);
    let t17 = e14
        .wrapping_add(e17.rotate_right(6) ^ e17.rotate_right(11) ^ e17.rotate_right(25))
        .wrapping_add((e17 & e16) ^ (!e17 & e15))
        .wrapping_add(0xefbe4786)
        .wrapping_add(w17);
    let u17 = (a17.rotate_right(2) ^ a17.rotate_right(13) ^ a17.rotate_right(22))
        .wrapping_add((a17 & a16) ^ (a17 & a15) ^ (a16 & a15));
    let e18 = a14.wrapping_add(t17);
    let a18 = t17.wrapping_add(u17);
    let t18 = e15
        .wrapping_add(e18.rotate_right(6) ^ e18.rotate_right(11) ^ e18.rotate_right(25))
        .wrapping_add((e18 & e17) ^ (!e18 & e16))
        .wrapping_add(0x0fc19dc6)
        .wrapping_add(w18);
    let u18 = (a18.rotate_right(2) ^ a18.rotate_right(13) ^ a18.rotate_right(22))
        .wrapping_add((a18 & a17) ^ (a18 & a16) ^ (a17 & a16));
    let e19 = a15.wrapping_add(t18);
    let a19 = t18.wrapping_add(u18);
    let t19 = e16
        .wrapping_add(e19.rotate_right(6) ^ e19.rotate_right(11) ^ e19.rotate_right(25))
        .wrapping_add((e19 & e18) ^ (!e19 & e17))
        .wrapping_add(0x240ca1cc)
        .wrapping_add(w19);
    let u19 = (a19.rotate_right(2) ^ a19.rotate_right(13) ^ a19.rotate_right(22))
        .wrapping_add((a19 & a18) ^ (a19 & a17) ^ (a18 & a17));
    let e20 = a16.wrapping_add(t19);
    let a20 = t19.wrapping_add(u19);
    let t20 = e17
        .wrapping_add(e20.rotate_right(6) ^ e20.rotate_right(11) ^ e20.rotate_right(25))
        .wrapping_add((e20 & e19) ^ (!e20 & e18))
        .wrapping_add(0x2de92c6f)
        .wrapping_add(w20);
    let u20 = (a20.rotate_right(2) ^ a20.rotate_right(13) ^ a20.rotate_right(22))
        .wrapping_add((a20 & a19) ^ (a20 & a18) ^ (a19 & a18));
    let e21 = a17.wrapping_add(t20);
    let a21 = t20.wrapping_add(u20);
    let t21 = e18
        .wrapping_add(e21.rotate_right(6) ^ e21.rotate_right(11) ^ e21.rotate_right(25))
        .wrapping_add((e21 & e20) ^ (!e21 & e19))
        .wrapping_add(0x4a7484aa)
        .wrapping_add(w21);
    let u21 = (a21.rotate_right(2) ^ a21.rotate_right(13) ^ a21.rotate_right(22))
        .wrapping_add((a21 & a20) ^ (a21 & a19) ^ (a20 & a19));
    let e22 = a18.wrapping_add(t21);
    let a22 = t21.wrapping_add(u21);
    let t22 = e19
        .wrapping_add(e22.rotate_right(6) ^ e22.rotate_right(11) ^ e22.rotate_right(25))
        .wrapping_add((e22 & e21) ^ (!e22 & e20))
        .wrapping_add(0x5cb0a9dc)
        .wrapping_add(w22);
    let u22 = (a22.rotate_right(2) ^ a22.rotate_right(13) ^ a22.rotate_right(22))
        .wrapping_add((a22 & a21) ^ (a22 & a20) ^ (a21 & a20));
    let e23 = a19.wrapping_add(t22);
    let a23 = t22.wrapping_add(u22);
    let t23 = e20
        .wrapping_add(e23.rotate_right(6) ^ e23.rotate_right(11) ^ e23.rotate_right(25))
        .wrapping_add((e23 & e22) ^ (!e23 & e21))
        .wrapping_add(0x76f988da)
        .wrapping_add(w23);
    let u23 = (a23.rotate_right(2) ^ a23.rotate_right(13) ^ a23.rotate_right(22))
        .wrapping_add((a23 & a22) ^ (a23 & a21) ^ (a22 & a21));
    let e24 = a20.wrapping_add(t23);
    let a24 = t23.wrapping_add(u23);
    let t24 = e21
        .wrapping_add(e24.rotate_right(6) ^ e24.rotate_right(11) ^ e24.rotate_right(25))
        .wrapping_add((e24 & e23) ^ (!e24 & e22))
        .wrapping_add(0x983e5152)
        .wrapping_add(w24);
    let u24 = (a24.rotate_right(2) ^ a24.rotate_right(13) ^ a24.rotate_right(22))
        .wrapping_add((a24 & a23) ^ (a24 & a22) ^ (a23 & a22));
    let e25 = a21.wrapping_add(t24);
    let a25 = t24.wrapping_add(u24);
    let t25 = e22
        .wrapping_add(e25.rotate_right(6) ^ e25.rotate_right(11) ^ e25.rotate_right(25))
        .wrapping_add((e25 & e24) ^ (!e25 & e23))
        .wrapping_add(0xa831c66d)
        .wrapping_add(w25);
    let u25 = (a25.rotate_right(2) ^ a25.rotate_right(13) ^ a25.rotate_right(22))
        .wrapping_add((a25 & a24) ^ (a25 & a23) ^ (a24 & a23));
    let e26 = a22.wrapping_add(t25);
    let a26 = t25.wrapping_add(u25);
    let t26 = e23
        .wrapping_add(e26.rotate_right(6) ^ e26.rotate_right(11) ^ e26.rotate_right(25))
        .wrapping_add((e26 & e25) ^ (!e26 & e24))
        .wrapping_add(0xb00327c8)
        .wrapping_add(w26);
    let u26 = (a26.rotate_right(2) ^ a26.rotate_right(13) ^ a26.rotate_right(22))
        .wrapping_add((a26 & a25) ^ (a26 & a24) ^ (a25 & a24));
    let e27 = a23.wrapping_add(t26);
    let a27 = t26.wrapping_add(u26);
    let t27 = e24
        .wrapping_add(e27.rotate_right(6) ^ e27.rotate_right(11) ^ e27.rotate_right(25))
        .wrapping_add((e27 & e26) ^ (!e27 & e25))
        .wrapping_add(0xbf597fc7)
        .wrapping_add(w27);
    let u27 = (a27.rotate_right(2) ^ a27.rotate_right(13) ^ a27.rotate_right(22))
        .wrapping_add((a27 & a26) ^ (a27 & a25) ^ (a26 & a25));
    let e28 = a24.wrapping_add(t27);
    let a28 = t27.wrapping_add(u27);
    let t28 = e25
        .wrapping_add(e28.rotate_right(6) ^ e28.rotate_right(11) ^ e28.rotate_right(25))
        .wrapping_add((e28 & e27) ^ (!e28 & e26))
        .wrapping_add(0xc6e00bf3)
        .wrapping_add(w28);
    let u28 = (a28.rotate_right(2) ^ a28.rotate_right(13) ^ a28.rotate_right(22))
        .wrapping_add((a28 & a27) ^ (a28 & a26) ^ (a27 & a26));
    let e29 = a25.wrapping_add(t28);
    let a29 = t28.wrapping_add(u28);
    let t29 = e26
        .wrapping_add(e29.rotate_right(6) ^ e29.rotate_right(11) ^ e29.rotate_right(25))
        .wrapping_add((e29 & e28) ^ (!e29 & e27))
        .wrapping_add(0xd5a79147)
        .wrapping_add(w29);
    let u29 = (a29.rotate_right(2) ^ a29.rotate_right(13) ^ a29.rotate_right(22))
        .wrapping_add((a29 & a28) ^ (a29 & a27) ^ (a28 & a27));
    let e30 = a26.wrapping_add(t29);
    let a30 = t29.wrapping_add(u29);
    let t30 = e27
        .wrapping_add(e30.rotate_right(6) ^ e30.rotate_right(11) ^ e30.rotate_right(25))
        .wrapping_add((e30 & e29) ^ (!e30 & e28))
        .wrapping_add(0x06ca6351)
        .wrapping_add(w30);
    let u30 = (a30.rotate_right(2) ^ a30.rotate_right(13) ^ a30.rotate_right(22))
        .wrapping_add((a30 & a29) ^ (a30 & a28) ^ (a29 & a28));
    let e31 = a27.wrapping_add(t30);
    let a31 = t30.wrapping_add(u30);
    let t31 = e28
        .wrapping_add(e31.rotate_right(6) ^ e31.rotate_right(11) ^ e31.rotate_right(25))
        .wrapping_add((e31 & e30) ^ (!e31 & e29))
        .wrapping_add(0x14292967)
        .wrapping_add(w31);
    let u31 = (a31.rotate_right(2) ^ a31.rotate_right(13) ^ a31.rotate_right(22))
        .wrapping_add((a31 & a30) ^ (a31 & a29) ^ (a30 & a29));
    let e32 = a28.wrapping_add(t31);
    let a32 = t31.wrapping_add(u31);
    let t32 = e29
        .wrapping_add(e32.rotate_right(6) ^ e32.rotate_right(11) ^ e32.rotate_right(25))
        .wrapping_add((e32 & e31) ^ (!e32 & e30))
        .wrapping_add(0x27b70a85)
        .wrapping_add(w32);
    let u32 = (a32.rotate_right(2) ^ a32.rotate_right(13) ^ a32.rotate_right(22))
        .wrapping_add((a32 & a31) ^ (a32 & a30) ^ (a31 & a30));
    let e33 = a29.wrapping_add(t32);
    let a33 = t32.wrapping_add(u32);
    let t33 = e30
        .wrapping_add(e33.rotate_right(6) ^ e33.rotate_right(11) ^ e33.rotate_right(25))
        .wrapping_add((e33 & e32) ^ (!e33 & e31))
        .wrapping_add(0x2e1b2138)
        .wrapping_add(w33);
    let u33 = (a33.rotate_right(2) ^ a33.rotate_right(13) ^ a33.rotate_right(22))
        .wrapping_add((a33 & a32) ^ (a33 & a31) ^ (a32 & a31));
    let e34 = a30.wrapping_add(t33);
    let a34 = t33.wrapping_add(u33);
    let t34 = e31
        .wrapping_add(e34.rotate_right(6) ^ e34.rotate_right(11) ^ e34.rotate_right(25))
        .wrapping_add((e34 & e33) ^ (!e34 & e32))
        .wrapping_add(0x4d2c6dfc)
        .wrapping_add(w34);
    let u34 = (a34.rotate_right(2) ^ a34.rotate_right(13) ^ a34.rotate_right(22))
        .wrapping_add((a34 & a33) ^ (a34 & a32) ^ (a33 & a32));
    let e35 = a31.wrapping_add(t34);
    let a35 = t34.wrapping_add(u34);
    let t35 = e32
        .wrapping_add(e35.rotate_right(6) ^ e35.rotate_right(11) ^ e35.rotate_right(25))
        .wrapping_add((e35 & e34) ^ (!e35 & e33))
        .wrapping_add(0x53380d13)
        .wrapping_add(w35);
    let u35 = (a35.rotate_right(2) ^ a35.rotate_right(13) ^ a35.rotate_right(22))
        .wrapping_add((a35 & a34) ^ (a35 & a33) ^ (a34 & a33));
    let e36 = a32.wrapping_add(t35);
    let a36 = t35.wrapping_add(u35);
    let t36 = e33
        .wrapping_add(e36.rotate_right(6) ^ e36.rotate_right(11) ^ e36.rotate_right(25))
        .wrapping_add((e36 & e35) ^ (!e36 & e34))
        .wrapping_add(0x650a7354)
        .wrapping_add(w36);
    let u36 = (a36.rotate_right(2) ^ a36.rotate_right(13) ^ a36.rotate_right(22))
        .wrapping_add((a36 & a35) ^ (a36 & a34) ^ (a35 & a34));
    let e37 = a33.wrapping_add(t36);
    let a37 = t36.wrapping_add(u36);
    let t37 = e34
        .wrapping_add(e37.rotate_right(6) ^ e37.rotate_right(11) ^ e37.rotate_right(25))
        .wrapping_add((e37 & e36) ^ (!e37 & e35))
        .wrapping_add(0x766a0abb)
        .wrapping_add(w37);
    let u37 = (a37.rotate_right(2) ^ a37.rotate_right(13) ^ a37.rotate_right(22))
        .wrapping_add((a37 & a36) ^ (a37 & a35) ^ (a36 & a35));
    let e38 = a34.wrapping_add(t37);
    let a38 = t37.wrapping_add(u37);
    let t38 = e35
        .wrapping_add(e38.rotate_right(6) ^ e38.rotate_right(11) ^ e38.rotate_right(25))
        .wrapping_add((e38 & e37) ^ (!e38 & e36))
        .wrapping_add(0x81c2c92e)
        .wrapping_add(w38);
    let u38 = (a38.rotate_right(2) ^ a38.rotate_right(13) ^ a38.rotate_right(22))
        .wrapping_add((a38 & a37) ^ (a38 & a36) ^ (a37 & a36));
    let e39 = a35.wrapping_add(t38);
    let a39 = t38.wrapping_add(u38);
    let t39 = e36
        .wrapping_add(e39.rotate_right(6) ^ e39.rotate_right(11) ^ e39.rotate_right(25))
        .wrapping_add((e39 & e38) ^ (!e39 & e37))
        .wrapping_add(0x92722c85)
        .wrapping_add(w39);
    let u39 = (a39.rotate_right(2) ^ a39.rotate_right(13) ^ a39.rotate_right(22))
        .wrapping_add((a39 & a38) ^ (a39 & a37) ^ (a38 & a37));
    let e40 = a36.wrapping_add(t39);
    let a40 = t39.wrapping_add(u39);
    let t40 = e37
        .wrapping_add(e40.rotate_right(6) ^ e40.rotate_right(11) ^ e40.rotate_right(25))
        .wrapping_add((e40 & e39) ^ (!e40 & e38))
        .wrapping_add(0xa2bfe8a1)
        .wrapping_add(w40);
    let u40 = (a40.rotate_right(2) ^ a40.rotate_right(13) ^ a40.rotate_right(22))
        .wrapping_add((a40 & a39) ^ (a40 & a38) ^ (a39 & a38));
    let e41 = a37.wrapping_add(t40);
    let a41 = t40.wrapping_add(u40);
    let t41 = e38
        .wrapping_add(e41.rotate_right(6) ^ e41.rotate_right(11) ^ e41.rotate_right(25))
        .wrapping_add((e41 & e40) ^ (!e41 & e39))
        .wrapping_add(0xa81a664b)
        .wrapping_add(w41);
    let u41 = (a41.rotate_right(2) ^ a41.rotate_right(13) ^ a41.rotate_right(22))
        .wrapping_add((a41 & a40) ^ (a41 & a39) ^ (a40 & a39));
    let e42 = a38.wrapping_add(t41);
    let a42 = t41.wrapping_add(u41);
    let t42 = e39
        .wrapping_add(e42.rotate_right(6) ^ e42.rotate_right(11) ^ e42.rotate_right(25))
        .wrapping_add((e42 & e41) ^ (!e42 & e40))
        .wrapping_add(0xc24b8b70)
        .wrapping_add(w42);
    let u42 = (a42.rotate_right(2) ^ a42.rotate_right(13) ^ a42.rotate_right(22))
        .wrapping_add((a42 & a41) ^ (a42 & a40) ^ (a41 & a40));
    let e43 = a39.wrapping_add(t42);
    let a43 = t42.wrapping_add(u42);
    let t43 = e40
        .wrapping_add(e43.rotate_right(6) ^ e43.rotate_right(11) ^ e43.rotate_right(25))
        .wrapping_add((e43 & e42) ^ (!e43 & e41))
        .wrapping_add(0xc76c51a3)
        .wrapping_add(w43);
    let u43 = (a43.rotate_right(2) ^ a43.rotate_right(13) ^ a43.rotate_right(22))
        .wrapping_add((a43 & a42) ^ (a43 & a41) ^ (a42 & a41));
    let e44 = a40.wrapping_add(t43);
    let a44 = t43.wrapping_add(u43);
    let t44 = e41
        .wrapping_add(e44.rotate_right(6) ^ e44.rotate_right(11) ^ e44.rotate_right(25))
        .wrapping_add((e44 & e43) ^ (!e44 & e42))
        .wrapping_add(0xd192e819)
        .wrapping_add(w44);
    let u44 = (a44.rotate_right(2) ^ a44.rotate_right(13) ^ a44.rotate_right(22))
        .wrapping_add((a44 & a43) ^ (a44 & a42) ^ (a43 & a42));
    let e45 = a41.wrapping_add(t44);
    let a45 = t44.wrapping_add(u44);
    let t45 = e42
        .wrapping_add(e45.rotate_right(6) ^ e45.rotate_right(11) ^ e45.rotate_right(25))
        .wrapping_add((e45 & e44) ^ (!e45 & e43))
        .wrapping_add(0xd6990624)
        .wrapping_add(w45);
    let u45 = (a45.rotate_right(2) ^ a45.rotate_right(13) ^ a45.rotate_right(22))
        .wrapping_add((a45 & a44) ^ (a45 & a43) ^ (a44 & a43));
    let e46 = a42.wrapping_add(t45);
    let a46 = t45.wrapping_add(u45);
    let t46 = e43
        .wrapping_add(e46.rotate_right(6) ^ e46.rotate_right(11) ^ e46.rotate_right(25))
        .wrapping_add((e46 & e45) ^ (!e46 & e44))
        .wrapping_add(0xf40e3585)
        .wrapping_add(w46);
    let u46 = (a46.rotate_right(2) ^ a46.rotate_right(13) ^ a46.rotate_right(22))
        .wrapping_add((a46 & a45) ^ (a46 & a44) ^ (a45 & a44));
    let e47 = a43.wrapping_add(t46);
    let a47 = t46.wrapping_add(u46);
    let t47 = e44
        .wrapping_add(e47.rotate_right(6) ^ e47.rotate_right(11) ^ e47.rotate_right(25))
        .wrapping_add((e47 & e46) ^ (!e47 & e45))
        .wrapping_add(0x106aa070)
        .wrapping_add(w47);
    let u47 = (a47.rotate_right(2) ^ a47.rotate_right(13) ^ a47.rotate_right(22))
        .wrapping_add((a47 & a46) ^ (a47 & a45) ^ (a46 & a45));
    let e48 = a44.wrapping_add(t47);
    let a48 = t47.wrapping_add(u47);
    let t48 = e45
        .wrapping_add(e48.rotate_right(6) ^ e48.rotate_right(11) ^ e48.rotate_right(25))
        .wrapping_add((e48 & e47) ^ (!e48 & e46))
        .wrapping_add(0x19a4c116)
        .wrapping_add(w48);
    let u48 = (a48.rotate_right(2) ^ a48.rotate_right(13) ^ a48.rotate_right(22))
        .wrapping_add((a48 & a47) ^ (a48 & a46) ^ (a47 & a46));
    let e49 = a45.wrapping_add(t48);
    let a49 = t48.wrapping_add(u48);
    let t49 = e46
        .wrapping_add(e49.rotate_right(6) ^ e49.rotate_right(11) ^ e49.rotate_right(25))
        .wrapping_add((e49 & e48) ^ (!e49 & e47))
        .wrapping_add(0x1e376c08)
        .wrapping_add(w49);
    let u49 = (a49.rotate_right(2) ^ a49.rotate_right(13) ^ a49.rotate_right(22))
        .wrapping_add((a49 & a48) ^ (a49 & a47) ^ (a48 & a47));
    let e50 = a46.wrapping_add(t49);
    let a50 = t49.wrapping_add(u49);
    let t50 = e47
        .wrapping_add(e50.rotate_right(6) ^ e50.rotate_right(11) ^ e50.rotate_right(25))
        .wrapping_add((e50 & e49) ^ (!e50 & e48))
        .wrapping_add(0x2748774c)
        .wrapping_add(w50);
    let u50 = (a50.rotate_right(2) ^ a50.rotate_right(13) ^ a50.rotate_right(22))
        .wrapping_add((a50 & a49) ^ (a50 & a48) ^ (a49 & a48));
    let e51 = a47.wrapping_add(t50);
    let a51 = t50.wrapping_add(u50);
    let t51 = e48
        .wrapping_add(e51.rotate_right(6) ^ e51.rotate_right(11) ^ e51.rotate_right(25))
        .wrapping_add((e51 & e50) ^ (!e51 & e49))
        .wrapping_add(0x34b0bcb5)
        .wrapping_add(w51);
    let u51 = (a51.rotate_right(2) ^ a51.rotate_right(13) ^ a51.rotate_right(22))
        .wrapping_add((a51 & a50) ^ (a51 & a49) ^ (a50 & a49));
    let e52 = a48.wrapping_add(t51);
    let a52 = t51.wrapping_add(u51);
    let t52 = e49
        .wrapping_add(e52.rotate_right(6) ^ e52.rotate_right(11) ^ e52.rotate_right(25))
        .wrapping_add((e52 & e51) ^ (!e52 & e50))
        .wrapping_add(0x391c0cb3)
        .wrapping_add(w52);
    let u52 = (a52.rotate_right(2) ^ a52.rotate_right(13) ^ a52.rotate_right(22))
        .wrapping_add((a52 & a51) ^ (a52 & a50) ^ (a51 & a50));
    let e53 = a49.wrapping_add(t52);
    let a53 = t52.wrapping_add(u52);
    let t53 = e50
        .wrapping_add(e53.rotate_right(6) ^ e53.rotate_right(11) ^ e53.rotate_right(25))
        .wrapping_add((e53 & e52) ^ (!e53 & e51))
        .wrapping_add(0x4ed8aa4a)
        .wrapping_add(w53);
    let u53 = (a53.rotate_right(2) ^ a53.rotate_right(13) ^ a53.rotate_right(22))
        .wrapping_add((a53 & a52) ^ (a53 & a51) ^ (a52 & a51));
    let e54 = a50.wrapping_add(t53);
    let a54 = t53.wrapping_add(u53);
    let t54 = e51
        .wrapping_add(e54.rotate_right(6) ^ e54.rotate_right(11) ^ e54.rotate_right(25))
        .wrapping_add((e54 & e53) ^ (!e54 & e52))
        .wrapping_add(0x5b9cca4f)
        .wrapping_add(w54);
    let u54 = (a54.rotate_right(2) ^ a54.rotate_right(13) ^ a54.rotate_right(22))
        .wrapping_add((a54 & a53) ^ (a54 & a52) ^ (a53 & a52));
    let e55 = a51.wrapping_add(t54);
    let a55 = t54.wrapping_add(u54);
    let t55 = e52
        .wrapping_add(e55.rotate_right(6) ^ e55.rotate_right(11) ^ e55.rotate_right(25))
        .wrapping_add((e55 & e54) ^ (!e55 & e53))
        .wrapping_add(0x682e6ff3)
        .wrapping_add(w55);
    let u55 = (a55.rotate_right(2) ^ a55.rotate_right(13) ^ a55.rotate_right(22))
        .wrapping_add((a55 & a54) ^ (a55 & a53) ^ (a54 & a53));
    let e56 = a52.wrapping_add(t55);
    let a56 = t55.wrapping_add(u55);
    let t56 = e53
        .wrapping_add(e56.rotate_right(6) ^ e56.rotate_right(11) ^ e56.rotate_right(25))
        .wrapping_add((e56 & e55) ^ (!e56 & e54))
        .wrapping_add(0x748f82ee)
        .wrapping_add(w56);
    let u56 = (a56.rotate_right(2) ^ a56.rotate_right(13) ^ a56.rotate_right(22))
        .wrapping_add((a56 & a55) ^ (a56 & a54) ^ (a55 & a54));
    let e57 = a53.wrapping_add(t56);
    let a57 = t56.wrapping_add(u56);
    let t57 = e54
        .wrapping_add(e57.rotate_right(6) ^ e57.rotate_right(11) ^ e57.rotate_right(25))
        .wrapping_add((e57 & e56) ^ (!e57 & e55))
        .wrapping_add(0x78a5636f)
        .wrapping_add(w57);
    let u57 = (a57.rotate_right(2) ^ a57.rotate_right(13) ^ a57.rotate_right(22))
        .wrapping_add((a57 & a56) ^ (a57 & a55) ^ (a56 & a55));
    let e58 = a54.wrapping_add(t57);
    let a58 = t57.wrapping_add(u57);
    let t58 = e55
        .wrapping_add(e58.rotate_right(6) ^ e58.rotate_right(11) ^ e58.rotate_right(25))
        .wrapping_add((e58 & e57) ^ (!e58 & e56))
        .wrapping_add(0x84c87814)
        .wrapping_add(w58);
    let u58 = (a58.rotate_right(2) ^ a58.rotate_right(13) ^ a58.rotate_right(22))
        .wrapping_add((a58 & a57) ^ (a58 & a56) ^ (a57 & a56));
    let e59 = a55.wrapping_add(t58);
    let a59 = t58.wrapping_add(u58);
    let t59 = e56
        .wrapping_add(e59.rotate_right(6) ^ e59.rotate_right(11) ^ e59.rotate_right(25))
        .wrapping_add((e59 & e58) ^ (!e59 & e57))
        .wrapping_add(0x8cc70208)
        .wrapping_add(w59);
    let u59 = (a59.rotate_right(2) ^ a59.rotate_right(13) ^ a59.rotate_right(22))
        .wrapping_add((a59 & a58) ^ (a59 & a57) ^ (a58 & a57));
    let e60 = a56.wrapping_add(t59);
    let a60 = t59.wrapping_add(u59);
    let t60 = e57
        .wrapping_add(e60.rotate_right(6) ^ e60.rotate_right(11) ^ e60.rotate_right(25))
        .wrapping_add((e60 & e59) ^ (!e60 & e58))
        .wrapping_add(0x90befffa)
        .wrapping_add(w60);
    let u60 = (a60.rotate_right(2) ^ a60.rotate_right(13) ^ a60.rotate_right(22))
        .wrapping_add((a60 & a59) ^ (a60 & a58) ^ (a59 & a58));
    let e61 = a57.wrapping_add(t60);
    let a61 = t60.wrapping_add(u60);
    let t61 = e58
        .wrapping_add(e61.rotate_right(6) ^ e61.rotate_right(11) ^ e61.rotate_right(25))
        .wrapping_add((e61 & e60) ^ (!e61 & e59))
        .wrapping_add(0xa4506ceb)
        .wrapping_add(w61);
    let u61 = (a61.rotate_right(2) ^ a61.rotate_right(13) ^ a61.rotate_right(22))
        .wrapping_add((a61 & a60) ^ (a61 & a59) ^ (a60 & a59));
    let e62 = a58.wrapping_add(t61);
    let a62 = t61.wrapping_add(u61);
    let t62 = e59
        .wrapping_add(e62.rotate_right(6) ^ e62.rotate_right(11) ^ e62.rotate_right(25))
        .wrapping_add((e62 & e61) ^ (!e62 & e60))
        .wrapping_add(0xbef9a3f7)
        .wrapping_add(w62);
    let u62 = (a62.rotate_right(2) ^ a62.rotate_right(13) ^ a62.rotate_right(22))
        .wrapping_add((a62 & a61) ^ (a62 & a60) ^ (a61 & a60));
    let e63 = a59.wrapping_add(t62);
    let a63 = t62.wrapping_add(u62);
    let t63 = e60
        .wrapping_add(e63.rotate_right(6) ^ e63.rotate_right(11) ^ e63.rotate_right(25))
        .wrapping_add((e63 & e62) ^ (!e63 & e61))
        .wrapping_add(0xc67178f2)
        .wrapping_add(w63);
    let u63 = (a63.rotate_right(2) ^ a63.rotate_right(13) ^ a63.rotate_right(22))
        .wrapping_add((a63 & a62) ^ (a63 & a61) ^ (a62 & a61));
    let e64 = a60.wrapping_add(t63);
    let a64 = t63.wrapping_add(u63);
    let s0 = a64.wrapping_add(0x6a09e667);
    let s1 = a63.wrapping_add(0xbb67ae85);
    let s2 = a62.wrapping_add(0x3c6ef372);
    let s3 = a61.wrapping_add(0xa54ff53a);
    let s4 = e64.wrapping_add(0x510e527f);
    let s5 = e63.wrapping_add(0x9b05688c);
    let s6 = e62.wrapping_add(0x1f83d9ab);
    let s7 = e61.wrapping_add(0x5be0cd19);
    [
        (s0 >> 24) as u8, (s0 >> 16) as u8, (s0 >> 8) as u8, s0 as u8,
        (s1 >> 24) as u8, (s1 >> 16) as u8, (s1 >> 8) as u8, s1 as u8,
        (s2 >> 24) as u8, (s2 >> 16) as u8, (s2 >> 8) as u8, s2 as u8,
        (s3 >> 24) as u8, (s3 >> 16) as u8, (s3 >> 8) as u8, s3 as u8,
        (s4 >> 24) as u8, (s4 >> 16) as u8, (s4 >> 8) as u8, s4 as u8,
        (s5 >> 24) as u8, (s5 >> 16) as u8, (s5 >> 8) as u8, s5 as u8,
        (s6 >> 24) as u8, (s6 >> 16) as u8, (s6 >> 8) as u8, s6 as u8,
        (s7 >> 24) as u8, (s7 >> 16) as u8, (s7 >> 8) as u8, s7 as u8,
    ]
}
// END: written by sha256_gen.py.

/// Replies with the digest, then three numbers of 8 bytes, least significant first: the instructions of the first
/// run, those of the second, and the counter at the end of the message. Traps if the two runs differ.
fn reply_twice(first: [u8; 32], second: [u8; 32], c0: u64, c1: u64, c2: u64) {
    let mut out = [0u8; 56];
    let mut i = 0;
    while i < 32 {
        if first[i] != second[i] {
            ic0::trap(b"two runs gave two digests");
        }
        out[i] = first[i];
        i += 1;
    }
    let a = ic0::le_bytes(c1 - c0);
    let b = ic0::le_bytes(c2 - c1);
    let c = ic0::le_bytes(ic0::performance_counter(0));
    let mut k = 0;
    while k < 8 {
        out[32 + k] = a[k];
        out[40 + k] = b[k];
        out[48 + k] = c[k];
        k += 1;
    }
    ic0::reply(&out);
}

/// Hashes the argument twice in one message with `sha256_unrolled`, and replies as `reply_twice` says.
#[unsafe(export_name = "canister_query sha256")]
pub extern "C" fn sha256() {
    let mut buffer = [0u8; 55];
    let size = ic0::argument(&mut buffer);
    let (message, _) = buffer.split_at(size);
    let c0 = ic0::performance_counter(0);
    let first = sha256_unrolled(message);
    let c1 = ic0::performance_counter(0);
    let second = sha256_unrolled(message);
    let c2 = ic0::performance_counter(0);
    reply_twice(first, second, c0, c1, c2);
}

/// Hashes the argument twice in one message with `sha256_loops`, the version with loops, and replies as `reply_twice` says.
#[unsafe(export_name = "canister_query sha256_loops")]
pub extern "C" fn sha256_loops_query() {
    let mut buffer = [0u8; 55];
    let size = ic0::argument(&mut buffer);
    let (message, _) = buffer.split_at(size);
    let c0 = ic0::performance_counter(0);
    let first = sha256_loops(message);
    let c1 = ic0::performance_counter(0);
    let second = sha256_loops(message);
    let c2 = ic0::performance_counter(0);
    reply_twice(first, second, c0, c1, c2);
}

/// Reads `K[5]`, then `K[6]`: the instructions of each read, 8 bytes each. The first read is the message's first
/// access to the page of the statics.
#[unsafe(export_name = "canister_query statics")]
pub extern "C" fn statics() {
    let c0 = ic0::performance_counter(0);
    let x = K[5];
    let c1 = ic0::performance_counter(0);
    let y = K[6];
    let c2 = ic0::performance_counter(0);
    let mut out = [0u8; 17];
    let a = ic0::le_bytes(c1 - c0);
    let b = ic0::le_bytes(c2 - c1);
    let mut k = 0;
    while k < 8 {
        out[k] = a[k];
        out[8 + k] = b[k];
        k += 1;
    }
    out[16] = (x ^ y) as u8;
    ic0::reply(&out);
}

/// Makes a 64 KiB array on the stack, then reads `K[5]`: the instructions of each step, 8 bytes each. The array
/// spans pages that the message has not touched yet, so it is its second page access, before the statics.
#[unsafe(export_name = "canister_query order")]
pub extern "C" fn order() {
    let c0 = ic0::performance_counter(0);
    let mut big = [0u8; 65536];
    big[65535] = 1;
    let c1 = ic0::performance_counter(0);
    let x = K[5];
    let c2 = ic0::performance_counter(0);
    let mut out = [0u8; 17];
    let a = ic0::le_bytes(c1 - c0);
    let b = ic0::le_bytes(c2 - c1);
    let mut k = 0;
    while k < 8 {
        out[k] = a[k];
        out[8 + k] = b[k];
        k += 1;
    }
    out[16] = (x as u8) ^ big[65535] ^ big[0];
    ic0::reply(&out);
}
