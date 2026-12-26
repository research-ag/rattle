#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# theirs.sh CHECKOUT COMPILER OUT: builds the benchmark's canisters with the other project's backend, which writes
# WebAssembly from Mid (pull request 558 of rattle-foundation/rattle; README.md has the commit).
#
# CHECKOUT is a clone of that repository at that commit, COMPILER the compiler that its `rattle/bootstrap.sh` made
# of it (`rattle/build/rattle`), and OUT a folder for everything this writes. Nothing of the checkout is kept
# changed: for the variant with the options on, one line of one file is edited, the program is built, and the file
# is put back.
#
# It builds, with their own steps (`rattle/bootstrap/steps.sh`, as their `tests/wasm/run.sh` does):
#
#   OUT/build_wasm/build_wasm        their program that writes a module of a library
#   OUT/build_wasm_on/build_wasm     the same with the optimizer's options `unrolls`, `vectorizes` and `doubles` on
#
# and then, of `../bench.rt` and `../sha256.rt` with `../../ic0.rt` below them, all three files as they are:
#
#   OUT/built/KIND/NAME.wasm         what `build_wasm` wrote
#   OUT/modules/KIND/NAME_raw.wasm   that with the Internet Computer's names (`to-canister.sh`)
#   OUT/modules/KIND/NAME.wasm       that after `wasm-opt`, with the flags of our release build
#
# KIND is `bench` or `sha256`, and NAME is `theirs` (built with `--unchecked`, as a Bazel build with
# `proved = False` is: no run-time checks), `theirs_on` (the same, options on) or `theirs_checked` (without
# `--unchecked`: their default, which checks each index, sum, division and shift at run time). A build that their
# program refuses leaves no module, and its messages are in OUT/built/KIND/NAME.log.
#
# It needs what their bootstrap needs, and `wasm-tools` and `wasm-opt` on the `PATH`.

set -euo pipefail

checkout=$(realpath "$1")
compiler=$(realpath "$2")
mkdir -p "$3"
out=$(realpath "$3")
here=$(dirname "$(realpath "$0")")
sources=$(realpath "$here/..")
ic0=$(realpath "$here/../../ic0.rt")
# `steps.sh` puts their antt first on the PATH; these are ours.
wasm_opt=$(command -v wasm-opt)
export PATH="$(dirname "$(command -v wasm-tools)"):$PATH"

WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
OPTIONS_FILE=compiler/backend/wasm/src/compile.rt

cd "$checkout/rattle"
source bootstrap/steps.sh

# program FOLDER: their program, built of the checkout as it is now.
program() {
  mkdir -p "$1"
  compile "$compiler" "$1" compiler/cli/build_wasm > "$1/build.log" 2>&1
  link "$compiler" "$1" build_wasm >> "$1/build.log" 2>&1
}

[ -x "$out/build_wasm/build_wasm" ] || program "$out/build_wasm"

if [ ! -x "$out/build_wasm_on/build_wasm" ]; then
  # The one change to their sources: the three options that their backend turns off stay as `Options::usual()` has
  # them, which is on.
  [ -z "$(git status --porcelain --untracked-files=no -- "$OPTIONS_FILE")" ] || { echo "error: $OPTIONS_FILE has changes" >&2; exit 1; }
  trap 'git checkout --quiet -- "$OPTIONS_FILE"' EXIT
  sed -i 's/unrolls: false, vectorizes: false, doubles: false, //' "$OPTIONS_FILE"
  [ "$(git diff --numstat -- "$OPTIONS_FILE" | cut -f1,2)" = "1	1" ] || { echo "error: the options' line was not found" >&2; exit 1; }
  program "$out/build_wasm_on"
  git checkout --quiet -- "$OPTIONS_FILE"
  trap - EXIT
fi

# The library's crates, as words of `build`, from source (their `tests/wasm/run.sh`).
browser=wasm64-unknown-unknown
words=() libraries=()
for below in $(TARGET=$browser crates library/std); do
  word=$(name "$below")=$(TARGET=$browser root "$below")
  for dependency in $(TARGET=$browser dependencies "$below"); do word+=,$(name "$dependency"); done
  words+=("$word")
  libraries+=("$(name "$below")")
done
all=$(IFS=,; echo "${libraries[*]}")

# module PROGRAM KIND NAME [OPTION...]: the module of the crate KIND, over `ic0` and the library.
module() {
  local program=$1 kind=$2 name=$3 built=$out/built/$2 modules=$out/modules/$2
  mkdir -p "$built" "$modules"
  rm -f "$built/$name.wasm" "$modules/$name.wasm" "$modules/${name}_raw.wasm"
  if ! "$program/build_wasm" build --unproved --target $browser --crate-name "$kind" --output "$built/$name.wasm" \
    --library-crates "$all" "${@:4}" "${words[@]}" "ic0=$ic0,core" "$kind=$sources/$kind.rt,ic0,core" \
    > "$built/$name.log" 2>&1; then
    echo "refused: $kind $name (see $built/$name.log)"
    return 0
  fi
  "$here/to-canister.sh" "$built/$name.wasm" "$modules/${name}_raw.wasm"
  # Our flags first. `wasm-opt` refuses a module whose functions give more than one result unless it is told of
  # that feature, so a refused module gets one flag more, and the line below says so.
  local note=""
  if ! "$wasm_opt" "${WASM_OPT_FLAGS[@]}" "$modules/${name}_raw.wasm" -o "$modules/$name.wasm" \
    > "$built/$name.wasm-opt.log" 2>&1; then
    "$wasm_opt" "${WASM_OPT_FLAGS[@]}" --enable-multivalue "$modules/${name}_raw.wasm" -o "$modules/$name.wasm"
    note=" (wasm-opt refused it with our flags, see $built/$name.wasm-opt.log; --enable-multivalue added)"
  fi
  wasm-tools validate "$modules/$name.wasm"
  echo "built: $kind $name$note"
}

for kind in bench sha256; do
  module "$out/build_wasm" $kind theirs --unchecked
  module "$out/build_wasm_on" $kind theirs_on --unchecked
  module "$out/build_wasm" $kind theirs_checked
done
