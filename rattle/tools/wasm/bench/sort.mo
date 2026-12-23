// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// The sort tasks of `README.md` in Motoko: 1,000 numbers of xorshift64 (13, 7, 17), or 0, 1, 2, …, in a
// `[var Nat64]` allocated and filled before the first counter read. Each query replies with the checksum of the
// sorted array (`sum *% 31 +% x`), the instructions of the sort and the bytes it allocated, and traps if the array
// isn't ascending. The library sort is `VarArray.sortInPlace` of the package `core` 2.7.1.

import Prim "mo:⛔";
import Nat64 "mo:core/Nat64";
import VarArray "mo:core/VarArray";

actor {
  let size = 1_000;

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

  // The insertion sort of `canisters/generic.rt`, written for `Nat64`.
  func sort(xs : [var Nat64]) {
    let n = xs.size();
    var i = 1;
    while (i < n) {
      var j = i;
      while (j > 0 and xs[j - 1] > xs[j]) {
        let t = xs[j - 1];
        xs[j - 1] := xs[j];
        xs[j] := t;
        j -= 1;
      };
      i += 1;
    };
  };

  // The same, generic, with a compare function.
  func sortBy<T>(xs : [var T], compare : (T, T) -> { #less; #equal; #greater }) {
    let n = xs.size();
    var i = 1;
    while (i < n) {
      var j = i;
      while (j > 0 and compare(xs[j - 1], xs[j]) == #greater) {
        let t = xs[j - 1];
        xs[j - 1] := xs[j];
        xs[j] := t;
        j -= 1;
      };
      i += 1;
    };
  };

  // The other tasks without the sort: what their counter reads cost, and the bytes that they share.
  public query func sort_none() : async (Nat64, Nat64, Nat64) {
    let xs = rising();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func sort_insertion() : async (Nat64, Nat64, Nat64) {
    let xs = random();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    sort(xs);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func sort_insertion_generic() : async (Nat64, Nat64, Nat64) {
    let xs = random();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    sortBy<Nat64>(xs, Nat64.compare);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func sort_unstable() : async (Nat64, Nat64, Nat64) {
    let xs = random();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    xs.sortInPlace(Nat64.compare);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func sort_unstable_rising() : async (Nat64, Nat64, Nat64) {
    let xs = rising();
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    xs.sortInPlace(Nat64.compare);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (checksum(xs), c1 - c0, Prim.natToNat64(a1 - a0))
  };
};
