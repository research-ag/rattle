// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// SHA-256 in Motoko for the benchmark of `README.md`, with the package `sha2` 0.4.0 of mops.one.

import Prim "mo:⛔";
import Sha256 "mo:sha2/Sha256";
import Hasher "mo:sha2/Hasher/Sha256";

actor {
  // Hashes the argument twice with the general engine: the digest, the instructions of the first run and of the
  // second, the counter at the end of the message, and the bytes allocated by both runs.
  public query func sha256(data : Blob) : async (Blob, Nat64, Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    let first = Sha256.fromBlob(data);
    let c1 = Prim.performanceCounter(0);
    let second = Sha256.fromBlob(data);
    let c2 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    if (first != second) { Prim.trap("two runs gave two digests") };
    (first, c1 - c0, c2 - c1, Prim.performanceCounter(0), Prim.natToNat64(a1 - a0))
  };

  // Hashes a 32-byte argument twice with the allocation-free `Hasher`, made before the first counter read. The
  // digest is read out after the last one. The same numbers as `sha256`.
  public query func hasher32(data : Blob) : async (Blob, Nat64, Nat64, Nat64, Nat64) {
    let h = Hasher.new();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    h.hashBlob32(data);
    let c1 = Prim.performanceCounter(0);
    h.hashBlob32(data);
    let c2 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (h.readSum(), c1 - c0, c2 - c1, Prim.performanceCounter(0), Prim.natToNat64(a1 - a0))
  };
};
