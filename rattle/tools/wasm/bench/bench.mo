// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

// The Motoko side of the benchmark of `README.md`. Each query reads the runtime's allocation counter and the
// instruction counter, runs its kernel, reads both again, and replies with the checksum, the difference of the two
// instruction counts and the bytes allocated in between. Only `Nat32`, `Nat64` and `Bool` values, in `var` locals or
// as the scalars that a private function takes and returns, all below 2^30 across a call: nothing on the heap.
// Tasks 1 to 6 have a `_checked` variant with the plain operators, which trap on overflow, and a `_wrapping` one.

import Prim "mo:⛔";

actor {
  func gcd(a0 : Nat32, b0 : Nat32) : Nat32 {
    var a = a0;
    var b = b0;
    while (b != 0) {
      let t = a % b;
      a := b;
      b := t;
    };
    a
  };

  func fibChecked(n : Nat32) : Nat32 {
    if (n < 2) { n } else { fibChecked(n - 1) + fibChecked(n - 2) }
  };

  func fibWrapping(n : Nat32) : Nat32 {
    if (n < 2) { n } else { fibWrapping(n -% 1) +% fibWrapping(n -% 2) }
  };

  public query func empty() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (0, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func mix_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var s : Nat64 = 0;
    var i : Nat64 = 0;
    while (i < 1_000_000) {
      s := ((s ^ i) *% 0x9E3779B97F4A7C15) +% (i >> 3);
      i += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (s, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func mix_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var s : Nat64 = 0;
    var i : Nat64 = 0;
    while (i < 1_000_000) {
      s := ((s ^ i) *% 0x9E3779B97F4A7C15) +% (i >> 3);
      i +%= 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (s, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func gcd_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var total : Nat32 = 0;
    var i : Nat32 = 1;
    while (i <= 300) {
      var j : Nat32 = 1;
      while (j <= 300) {
        total += gcd(i, j);
        j += 1;
      };
      i += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(total), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func gcd_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var total : Nat32 = 0;
    var i : Nat32 = 1;
    while (i <= 300) {
      var j : Nat32 = 1;
      while (j <= 300) {
        total +%= gcd(i, j);
        j +%= 1;
      };
      i +%= 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(total), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func primes_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var count : Nat32 = 0;
    var n : Nat32 = 2;
    while (n < 20_000) {
      var prime = true;
      var d : Nat32 = 2;
      label scan while (d * d <= n) {
        if (n % d == 0) {
          prime := false;
          break scan;
        };
        d += 1;
      };
      if (prime) { count += 1 };
      n += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(count), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func primes_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var count : Nat32 = 0;
    var n : Nat32 = 2;
    while (n < 20_000) {
      var prime = true;
      var d : Nat32 = 2;
      label scan while (d *% d <= n) {
        if (n % d == 0) {
          prime := false;
          break scan;
        };
        d +%= 1;
      };
      if (prime) { count +%= 1 };
      n +%= 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(count), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func collatz_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var total : Nat64 = 0;
    var n : Nat64 = 1;
    while (n <= 10_000) {
      var x : Nat64 = n;
      while (x != 1) {
        x := if (x % 2 == 0) { x / 2 } else { 3 * x + 1 };
        total += 1;
      };
      n += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (total, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func collatz_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var total : Nat64 = 0;
    var n : Nat64 = 1;
    while (n <= 10_000) {
      var x : Nat64 = n;
      while (x != 1) {
        x := if (x % 2 == 0) { x / 2 } else { 3 *% x +% 1 };
        total +%= 1;
      };
      n +%= 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (total, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func fib_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    let result = fibChecked(24);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(result), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func fib_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    let result = fibWrapping(24);
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (Prim.nat32ToNat64(result), c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func xorshift_checked() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var x : Nat64 = 88_172_645_463_325_252;
    var i : Nat32 = 0;
    while (i < 1_000_000) {
      x := x ^ (x << 13);
      x := x ^ (x >> 7);
      x := x ^ (x << 17);
      i += 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (x, c1 - c0, Prim.natToNat64(a1 - a0))
  };

  public query func xorshift_wrapping() : async (Nat64, Nat64, Nat64) {
    let a0 = Prim.rts_total_allocation();
    let c0 = Prim.performanceCounter(0);
    var x : Nat64 = 88_172_645_463_325_252;
    var i : Nat32 = 0;
    while (i < 1_000_000) {
      x := x ^ (x << 13);
      x := x ^ (x >> 7);
      x := x ^ (x << 17);
      i +%= 1;
    };
    let c1 = Prim.performanceCounter(0);
    let a1 = Prim.rts_total_allocation();
    (x, c1 - c0, Prim.natToNat64(a1 - a0))
  };
};
