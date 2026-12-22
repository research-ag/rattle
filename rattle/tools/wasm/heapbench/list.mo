// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// The heap benchmark's Motoko canister: a `List<Nat>` of the package `core`, kept between messages. See `README.md`.
import List "mo:core/List";
import Prim "mo:⛔";

actor {
  let list = List.empty<Nat>();

  // Adds 0, 1, …, n − 1. Replies with the size, the instructions of the adds, and the bytes allocated by them.
  public func grow(n : Nat) : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var i = 0;
    while (i < n) {
      list.add(i);
      i += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.natToNat64(list.size()), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  // Removes every element, last first, into a checksum. Replies with the checksum, the instructions of the removals,
  // and the bytes allocated by them.
  public func shrink() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var sum : Nat64 = 0;
    label removing loop {
      switch (list.removeLast()) {
        case (?x) { sum := sum *% 31 +% Prim.natToNat64(x) };
        case null { break removing };
      };
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (sum, c1 - c0, Prim.natToNat64(a1 - a0))
  };
};
