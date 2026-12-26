#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# build.sh OUT: builds the Blood side of the benchmark for wasm32, for `../mid/play.sh OUT/blood/modules`.
#
# In OUT/blood/modules/KIND, where KIND is `bench` or `sha256`, NAME_raw.wasm is what `blood build` wrote with the
# names of its imports and exports changed by `../mid/to-canister.sh`, and NAME.wasm is that after `wasm-opt`:
#
#   blood         the package as it is in KIND/
#   blood_wrap    with `@overflow(wrap)` on every function of the package, which takes Blood's overflow checks out
#   blood_cmp     `bench` only: the library sort called as `sort_unstable_by` with `a.cmp(b)`, a comparison sort
#   blood_nosimd  built with `BLOOD_CPU=-mno-simd128`, without vector instructions
#   ours, theirs  copies of OUT/modules/KIND/, if `../mid/ours.sh` and `../mid/theirs.sh` made them
#
# OUT/blood/built has what `blood build` wrote, before the renaming, and OUT/blood/src the sources of each variant.
# Run it with `blood` (0.0.23), Clang with its wasm32 target, `wasm-ld`, `wasm-opt` (Binaryen 133) and `wasm-tools`
# on the `PATH`.

set -euo pipefail

mkdir -p "$1"
out=$(realpath "$1")
here=$(dirname "$(realpath "$0")")

python3 -I "$here/sha256_gen.py" "$here/../sha256.rt" | cmp - "$here/sha256/unrolled.blood"

# A source file of the variant $1, from the file $2.
variant() {
  case $1 in
    # On an exported function the attribute goes above `@export`.
    blood_wrap)
      sed -E 's/^(priv fn |pub fn |@export)/@overflow(wrap)\n\1/' "$2" |
        awk '{ if ($0 == "@overflow(wrap)" && before ~ /^@export/) next; print; before = $0 }' ;;
    blood_cmp)
      sed 's/std\.slice\.sort_unstable(mut xs)/std.slice.sort_unstable_by(mut xs) { a, b => a.cmp(b) }/' "$2" ;;
    *) cat "$2" ;;
  esac
}

for kind in bench sha256; do
  package=$(sed -n 's/^ *name: "\(.*\)"$/\1/p' "$here/$kind/package.blood")
  modules=$out/blood/modules/$kind
  mkdir -p "$modules" "$out/blood/built/$kind"
  for name in blood blood_wrap blood_cmp blood_nosimd; do
    if [ $name = blood_cmp ] && [ $kind != bench ]; then continue; fi
    sources=$out/blood/src/$name/$kind
    mkdir -p "$sources"
    cp "$here/$kind/package.blood" "$sources/"
    for file in "$here/$kind"/*.blood; do
      [ "$(basename "$file")" = package.blood ] && continue
      variant $name "$file" > "$sources/$(basename "$file")"
    done
    # `mir_to_wasm`'s flags without `--enable-memory64`, and with `--enable-simd` where the module has vectors.
    flags=(-O3 --optimize-instructions --enable-bulk-memory --enable-simd)
    cpu=()
    if [ $name = blood_nosimd ]; then
      flags=(-O3 --optimize-instructions --enable-bulk-memory)
      cpu=(BLOOD_CPU=-mno-simd128)
    fi
    (cd "$sources" && env "${cpu[@]}" blood build "$package" --emit cdylib --target wasm32-unknown-unknown \
      -o "$out/blood/built/$kind/$name.wasm") > "$out/blood/built/$kind/$name.log" 2>&1 ||
      { cat "$out/blood/built/$kind/$name.log"; exit 1; }
    "$here/../mid/to-canister.sh" "$out/blood/built/$kind/$name.wasm" "$modules/${name}_raw.wasm"
    wasm-opt "${flags[@]}" "$modules/${name}_raw.wasm" -o "$modules/$name.wasm"
    wasm-tools validate "$modules/$name.wasm"
    echo "built: $kind $name"
  done
  for other in ours theirs; do
    if [ -f "$out/modules/$kind/$other.wasm" ]; then cp "$out/modules/$kind/$other.wasm" "$modules/"; fi
  done
done
