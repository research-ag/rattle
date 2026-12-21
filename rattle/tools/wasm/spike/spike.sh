#!/bin/bash
# Spike: compile each wasm test program as today and after the compiler's -O3 whole-program passes.
# Run from rattle/. Prints a TSV: name expected base_result o3_result base_bytes o3_bytes base_fuel o3_fuel
set -uo pipefail
export PATH=$HOME/.local/bin:$PATH
out=bazel-bin/tools/wasm/tests
tool=bazel-bin/tools/wasm/mir_to_wasm
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

names=$(awk '{print $1}' $out/expected.txt)
targets=$(for n in $names; do printf '//tools/wasm/tests:%s ' "$n"; done)
bazel build $targets >/dev/null 2>&1
bazel cquery "set($targets)" --output=starlark \
  --starlark:expr='target.label.name + " " + " ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' \
  2>/dev/null > "$work/mir"

# Smallest fuel that lets main finish: the count of instructions executed, as wasmtime meters them.
fuel() {
  local lo=1 hi=1 module=$1
  until wasmtime run -W fuel=$hi --invoke main "$module" >/dev/null 2>&1; do
    lo=$hi; hi=$((hi * 4)); [ $hi -gt 100000000000 ] && { echo "-"; return; }
  done
  while [ $((hi - lo)) -gt 1 ]; do
    mid=$(((lo + hi) / 2))
    if wasmtime run -W fuel=$mid --invoke main "$module" >/dev/null 2>&1; then hi=$mid; else lo=$mid; fi
  done
  echo $hi
}

run() { # mode name expected mir... -> result bytes fuel
  local mode=$1 name=$2 expected=$3; shift 3
  local module=$work/$name.$mode.wasm
  if ! "$tool" $mode "$name" "$module" "$@" 2> "$work/$name.$mode.err"; then
    echo "refused:$(head -n 1 "$work/$name.$mode.err" | cut -c1-90 | tr '\t' ' ')	-	-"; return
  fi
  if ! wasm-tools validate "$module" 2> "$work/err"; then echo "INVALID:$(head -n1 "$work/err" | cut -c1-80)	-	-"; return; fi
  # Step 4's expected.txt says `trap` for a program that panics: it passes when wasmtime fails with `unreachable`.
  if [ "$expected" = trap ]; then
    local res="WRONG(no trap)"
    if ! wasmtime run --invoke main "$module" > /dev/null 2> "$work/trap"; then
      grep -q unreachable "$work/trap" && res="ok" || res="WRONG(other failure)"
    fi
    echo "$res	$(stat -c %s "$module")	-"
    return
  fi
  local got; got=$(wasmtime run --invoke main "$module" 2>/dev/null)
  local res="ok"; [ "$got" = "$expected" ] || res="WRONG($got)"
  echo "$res	$(stat -c %s "$module")	$(fuel "$module")"
}

printf 'name\texpected\tbase\tbase_bytes\tbase_fuel\to3\to3_bytes\to3_fuel\n'
while read -r name expected; do
  mir=$(awk -v n="$name" '$1 == n { $1 = ""; print }' "$work/mir")
  printf '%s\t%s\t%s\t%s\n' "$name" "$expected" "$(run compile "$name" "$expected" $mir)" "$(run compile-o3 "$name" "$expected" $mir)"
done < $out/expected.txt
