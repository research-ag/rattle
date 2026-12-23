// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// The heap benchmark's sorts in Motoko: 100,000 numbers of xorshift64 (13, 7, 17), or 0, 1, 2, …, in a
// `[var Nat64]` allocated and filled before the first counter read, sorted by `VarArray.sortInPlace` of `core` with
// `Nat64.compare`, a stable merge sort. Each query replies with the checksum of the sorted array, the instructions of
// the sort and the bytes it allocated, and traps if the array isn't ascending.

import Prim "mo:⛔";
import Nat64 "mo:core/Nat64";
import VarArray "mo:core/VarArray";

actor {
  let size = 100_000;

  func random() : [var Nat64] {
    let xs = Prim.Array_init<Nat64>(size, 0);
    var x : Nat64 = 88172645463325252;
    var i = 0;
    while (i < size) {
      x ^= x << 13;
      x ^= x >> 7;
      x ^= x << 17;
      xs[i] := x;
      i += 1;
    };
    xs
  };

  func rising() : [var Nat64] {
    let xs = Prim.Array_init<Nat64>(size, 0);
    var i = 0;
    while (i < size) {
      xs[i] := Prim.natToNat64(i);
      i += 1;
    };
    xs
  };

  func checksum(xs : [var Nat64]) : Nat64 {
    var sum : Nat64 = 0;
    var i = 0;
    while (i < xs.size()) {
      if (i > 0 and xs[i - 1] > xs[i]) { Prim.trap("not sorted") };
      sum := sum *% 31 +% xs[i];
      i += 1;
    };
    sum
  };

  func measure(xs : [var Nat64], sort : Bool) : (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    if (sort) { xs.sortInPlace(Nat64.compare) };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func sort_none() : async (Nat64, Nat64, Nat64) { measure(rising(), false) };

  public query func sort_stable() : async (Nat64, Nat64, Nat64) { measure(random(), true) };

  public query func sort_stable_rising() : async (Nat64, Nat64, Nat64) { measure(rising(), true) };
};
