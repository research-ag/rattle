#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the canisters and checks them in four builds. The release build comes first, without a mark: the module of
# `canister`, which runs the compiler's MIR optimizer, after `wasm-opt -O3 --optimize-instructions`. Then the same
# module without wasm-opt, marked ` (no wasm-opt)`, and the module of `canister-plain`, without the MIR optimizer,
# before and after wasm-opt, marked ` (plain)` and ` (plain, wasm-opt)`. In each build every module is valid and every
# case of cases.txt passes in PocketIC; the hand-written modules are in each, after wasm-opt in the two builds that
# have it. Two runs of each command give the built bytes, the dumps start as they should, and the replies of the two
# paths are the same. The runner fails each case of wrong-cases.txt that is wrong, with the output of
# wrong-expected.txt. The kept modules, which `canister --kept` builds, are in each build too, and each has the parts
# of a kept module. Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server. It runs outside Bazel's
# sandbox, so that it finds wasm-tools, wasm-opt, Cargo and the server. The runner's build output goes to
# `CARGO_TARGET_DIR`, which is outside the repository: `~/.cache/rattle-wasm-runner` if it isn't set.

set -uo pipefail

if [ -z "${POCKET_IC_BIN:-}" ]; then
  echo "FAILED: POCKET_IC_BIN is not set: it has to name the PocketIC server"
  exit 1
fi

if ! command -v wasm-opt > /dev/null; then
  echo "FAILED: wasm-opt is not on the PATH: it is part of Binaryen"
  exit 1
fi

here=tools/wasm/canisters
# The flags of `wasm-opt`: `-O3`, then `optimize-instructions` once more at that level, since `-O3` can end with a
# negated comparison that only that pass folds (`bench/README.md`, on `collatz`); the features that the modules use;
# and nothing that lets it assume that a trap never happens.
WASM_OPT_FLAGS=(-O3 --optimize-instructions --enable-memory64 --enable-bulk-memory)
# The canisters that the tool builds, in the order of cases.txt.
canisters=(hello echo counter library chain buffer journal buffer_heap journal_heap pool sorts context candid_demo icrc1_ledger upgrade_trap upgrade_mark upgrade_guard)
# The modules written by hand, as text: `handmade`, two that keep their memory across an upgrade, and one that
# reads and changes the memory that a kept module of the tool left.
handwritten=(handmade kept kept_b kept_peek)
# The kept modules (steps 2 to 4 of the upgrades), each with its crate, its built module without the suffix, and
# the words of its command: three of the canisters above, and the versions of `keeper`, of `rooms` and of `locals`,
# each one crate in a folder for each version. keeper_drops is a second module of version two of `keeper`, as
# keeper_eight_drops is of version eight, and rooms_half and rooms_strict are two more of version three of `rooms`:
# they differ in the names that they drop.
kept=(counter_kept hello_kept journal_heap_kept keeper_one keeper_two keeper_three keeper_four keeper_five keeper_six
  keeper_seven keeper_eight keeper_idle keeper_drops keeper_eight_drops rooms_one rooms_two rooms_three rooms_half
  rooms_strict locals_one locals_two)
kept_folder() {
  case $1 in
    keeper_drops) echo keeper/two ;;
    keeper_eight_drops) echo keeper/eight ;;
    keeper_*) echo "keeper/${1#keeper_}" ;;
    rooms_half | rooms_strict) echo rooms/three ;;
    rooms_*) echo "rooms/${1#rooms_}" ;;
    locals_*) echo "locals/${1#locals_}" ;;
  esac
}
kept_crate() {
  case $1 in
    keeper_*) echo "//$here/$(kept_folder "$1"):keeper" ;;
    rooms_*) echo "//$here/$(kept_folder "$1"):rooms" ;;
    locals_*) echo "//$here/$(kept_folder "$1"):locals" ;;
    *) echo "//$here:${1%_kept}" ;;
  esac
}
kept_built() {
  case $1 in
    keeper_drops | keeper_eight_drops | rooms_half | rooms_strict) echo "$(kept_folder "$1")/$1" ;;
    keeper_*) echo "$(kept_folder "$1")/keeper" ;;
    rooms_*) echo "$(kept_folder "$1")/rooms" ;;
    locals_*) echo "$(kept_folder "$1")/locals" ;;
    *) echo "$1" ;;
  esac
}
kept_words() {
  case $1 in
    keeper_drops) echo "--kept --drop keeper::EXTRA" ;;
    keeper_eight_drops) echo "--kept --drop keeper::COUNT" ;;
    rooms_two) echo "--kept --drop rooms::C_BIG --drop rooms::A_BIG --drop rooms::C_BIG" ;;
    rooms_three) echo "--kept --drop rooms::A_BIG --drop rooms::C_BIG" ;;
    rooms_half) echo "--kept --drop rooms::A_BIG" ;;
    *) echo "--kept" ;;
  esac
}
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build //tools/wasm:mir_to_wasm //tools/wasm/canisters:all //tools/wasm/canisters/keeper/... \
  //tools/wasm/canisters/rooms/... //tools/wasm/canisters/locals/... || exit 1
cargo build --quiet --release --manifest-path "$here/runner/Cargo.toml" || exit 1
# The runner's own unit tests, in the profile just built, so that its dependencies are built once.
cargo test --quiet --release --manifest-path "$here/runner/Cargo.toml" > /dev/null || exit 1

out=bazel-bin/$here
tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

mkdir "$scratch/default" "$scratch/plain"
for name in "${canisters[@]}"; do
  for suffix in _wasm _plain_wasm; do
    dir=$([ $suffix = _wasm ] && echo default || echo plain)
    if ! cp "$out/${name}${suffix}.wasm" "$scratch/$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "FAILED: can't stage ${name}${suffix}.wasm: $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
done
for name in "${kept[@]}"; do
  for suffix in _wasm _plain_wasm; do
    dir=$([ $suffix = _wasm ] && echo default || echo plain)
    built=$out/$(kept_built "$name")$suffix.wasm
    if ! cp "$built" "$scratch/$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "FAILED: can't stage $built: $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
done
for name in "${handwritten[@]}"; do
  if wasm-tools parse "$here/$name.wat" -o "$scratch/$name.wasm"; then
    cp "$scratch/$name.wasm" "$scratch/default/$name.wasm"
    cp "$scratch/$name.wasm" "$scratch/plain/$name.wasm"
  else
    echo "FAILED: can't make $name.wasm"
    failed=1
  fi
done

# optimise FROM TO MARK: each module of FROM after `wasm-opt`.
optimise() {
  local from=$1 to=$2 mark=$3
  mkdir "$to"
  for name in "${handwritten[@]}" "${canisters[@]}" "${kept[@]}"; do
    if ! wasm-opt "${WASM_OPT_FLAGS[@]}" "$from/$name.wasm" -o "$to/$name.wasm" \
      2> "$scratch/errors"; then
      echo "FAILED valid ($name$mark): wasm-opt refused it: $(head -n 1 "$scratch/errors")"
      failed=1
    elif [ ! -f "$to/$name.wasm" ]; then
      echo "FAILED valid ($name$mark): wasm-opt wrote no module"
      failed=1
    fi
  done
}
optimise "$scratch/default" "$scratch/release" ""
optimise "$scratch/plain" "$scratch/plain-opt" ", plain, wasm-opt"

# run_build DIR MARK CASES: each module of DIR is valid, and the cases pass on DIR. The runner's lines go to CASES,
# and are printed with ` (MARK)` at their ends.
run_build() {
  local dir=$1 mark=$2 cases=$3
  for name in "${handwritten[@]}" "${canisters[@]}" "${kept[@]}"; do
    if [ ! -f "$dir/$name.wasm" ]; then
      echo "FAILED valid ($name${mark:+, $mark}): the module $name.wasm is not there"
      failed=1
    elif wasm-tools validate "$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "ok valid ($name${mark:+, $mark})"
    else
      echo "FAILED valid ($name${mark:+, $mark}): $(head -n 1 "$scratch/errors")"
      failed=1
    fi
  done
  "$CARGO_TARGET_DIR/release/runner" "$here/cases.txt" "$dir" > "$cases"
  local status=$?
  if [ -n "$mark" ]; then
    sed "s/\$/ ($mark)/" "$cases"
  else
    cat "$cases"
  fi
  if [ $status != 0 ] || grep -qv '^ok ' "$cases"; then
    failed=1
  fi
}

# A crate's MIR files, and then the page runtime's that are not among them, as the rules of `defs.bzl` pass them.
crate_mir_files() {
  bazel cquery --output=starlark --starlark:expr='" ".join([f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()])' "$1" 2> /dev/null
}
mir_of() {
  local own label=$1
  case $label in
    //*) ;;
    *) label=//$here:$label ;;
  esac
  own=$(crate_mir_files "$label")
  [ -n "$own" ] || return 0
  { echo "$own"; crate_mir_files //tools/wasm/runtime:wasm_runtime; } | tr ' ' '\n' | awk 'NF && !seen[$0]++' | tr '\n' ' '
}
# The same for a kept module, whose MIR files end with the kept runtime's.
kept_mir_of() {
  local mir
  mir=$(mir_of "$1")
  [ -n "$mir" ] || return 0
  { echo "$mir"; crate_mir_files //tools/wasm/runtime:wasm_kept; } | tr ' ' '\n' | awk 'NF && !seen[$0]++' | tr '\n' ' '
}

# The release build.
run_build "$scratch/release" "" "$scratch/cases-release"

# The default path without wasm-opt.
run_build "$scratch/default" "no wasm-opt" "$scratch/cases-default"

# The runner fails a case that is wrong, and says what came instead: the output for wrong-cases.txt is that of
# wrong-expected.txt, with HASH for each hash of a module, which changes with the tool that wrote the module.
"$CARGO_TARGET_DIR/release/runner" "$here/wrong-cases.txt" "$scratch/default" > "$scratch/wrong"
status=$?
sed -E -i 's/[0-9a-f]{64}/HASH/g' "$scratch/wrong"
if [ $status = 1 ] && diff "$here/wrong-expected.txt" "$scratch/wrong" > "$scratch/diff"; then
  echo "ok wrong cases fail"
else
  echo "FAILED wrong cases fail: status $status, $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

# The same input gives the same bytes: on the default path for each canister, and on the plain path for counter.
for name in "${canisters[@]}"; do
  mir=$(mir_of "$name")
  if [ -n "$mir" ] && "$tool" canister "$scratch/first.wasm" $mir && "$tool" canister "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/default/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs of canister didn't give the bytes of the built module"
    failed=1
  fi
done
mir=$(mir_of counter)
if [ -n "$mir" ] && "$tool" canister-plain "$scratch/first.wasm" $mir && "$tool" canister-plain "$scratch/second.wasm" $mir \
  && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" && cmp -s "$scratch/first.wasm" "$scratch/plain/counter.wasm"; then
  echo "ok determinism (counter, plain)"
else
  echo "FAILED determinism (counter, plain): two runs of canister-plain didn't give the bytes of the built module"
  failed=1
fi

# A kept module: two runs of `canister --kept`, with the names that it drops, give the built bytes, and of
# `canister-plain --kept` the plain path's.
# The module has the parts that the system and the tool's own start function go by: the custom section, which is
# empty and comes last, a start function, one passive data segment with its count, and a memory of 64 pages. wasm-opt
# keeps them.
for name in "${kept[@]}"; do
  mir=$(kept_mir_of "$(kept_crate "$name")")
  words=$(kept_words "$name")
  if [ -n "$mir" ] && "$tool" canister $words "$scratch/first.wasm" $mir \
    && "$tool" canister $words "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" \
    && cmp -s "$scratch/first.wasm" "$scratch/default/$name.wasm" \
    && "$tool" canister-plain $words "$scratch/first.wasm" $mir \
    && "$tool" canister-plain $words "$scratch/second.wasm" $mir \
    && cmp -s "$scratch/first.wasm" "$scratch/second.wasm" \
    && cmp -s "$scratch/first.wasm" "$scratch/plain/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs with --kept didn't give the bytes of the built modules"
    failed=1
  fi
  for build in default release plain plain-opt; do
    text=$(wasm-tools print "$scratch/$build/$name.wasm" 2> /dev/null)
    sections=$(wasm-tools objdump "$scratch/$build/$name.wasm" 2> /dev/null)
    if grep -qE '^ *\(memory \(;0;\) i64 64\)$' <<< "$text" && grep -qE '^ *\(start [0-9]+\)$' <<< "$text" \
      && [ "$(grep -cE '^ *\(data ' <<< "$text")" = 1 ] && grep -qE '^ *\(data \(;0;\) "' <<< "$text" \
      && grep -qE '^ *data count .* 1 count$' <<< "$sections" \
      && tail -n 1 <<< "$sections" \
      | grep -qE '^ *custom "icp:private enhanced-orthogonal-persistence" .* 0 bytes \| 1 count$'; then
      echo "ok kept parts ($name, $build)"
    else
      echo "FAILED kept parts ($name, $build): $(tr -s ' ' <<< "$sections" | tr '\n' '|')"
      failed=1
    fi
  done
done
# Without `--kept` the same crate gives a module with none of those parts: `keeper` is built that way only here.
mir=$(mir_of "$(kept_crate keeper_one)")
if [ -n "$mir" ] && "$tool" canister "$scratch/first.wasm" $mir && wasm-tools validate "$scratch/first.wasm" \
  && sections=$(wasm-tools objdump "$scratch/first.wasm") \
  && ! grep -qE '^ *(start|custom|data count) ' <<< "$sections"; then
  echo "ok kept parts (keeper_one without --kept has none)"
else
  echo "FAILED kept parts (keeper_one without --kept has none)"
  failed=1
fi
# The dump of a kept module. Its lines `kept: static` and `kept: thread local` are the kept statics in the order of
# their slots: each group in the order of its names, and slot k at 1114112 + 8 k. hello_kept and counter_kept have
# none: neither has a static that is `Kept`, and neither reaches one of the library's.
keeps_none() {
  [ "$1" = hello_kept ] || [ "$1" = counter_kept ]
}
for name in "${kept[@]}"; do
  "$tool" dump-canister $(kept_words "$name") $(kept_mir_of "$(kept_crate "$name")") > "$scratch/dump-$name" 2> /dev/null
  grep '^kept: ' "$scratch/dump-$name" > "$scratch/kept-$name"
  grep -e '^kept: static ' -e '^kept: thread local ' "$scratch/kept-$name" > "$scratch/items-$name"
  if { [ "$(grep -c '' "$scratch/items-$name")" -ge 1 ] || keeps_none "$name"; } \
    && { [ "$(grep -c '' "$scratch/items-$name")" = 0 ] || ! keeps_none "$name"; } \
    && grep -qE '^kept: a data segment of [0-9]+ bytes$' "$scratch/kept-$name" \
    && sed -n 's/^kept: static \([^ ,]*\), .*/\1/p' "$scratch/kept-$name" | LC_ALL=C sort -c 2> /dev/null \
    && sed -n 's/^kept: thread local \([^ ,]*\), .*/\1/p' "$scratch/kept-$name" | LC_ALL=C sort -c 2> /dev/null \
    && ! grep -B 1 '^kept: static ' "$scratch/items-$name" | grep -q '^kept: thread local ' \
    && sed -n 's/.*, slot \([0-9]*\) at \([0-9]*\).*/\1 \2/p' "$scratch/items-$name" \
    | awk '$1 != NR - 1 || $2 != 1114112 + 8 * (NR - 1) { bad = 1 } END { exit bad }'; then
    echo "ok dump ($name, kept statics by name)"
  else
    echo "FAILED dump ($name, kept statics by name): $(head -n 8 "$scratch/kept-$name" | cut -c 1-120 | tr '\n' '|')"
    failed=1
  fi
done
# The versions of keeper. One and two keep the same statics at the same slots. Three has `EXTRA` more. Four has the
# lines of two but for the bytes that `UPGRADES` starts with. Six and seven have `MARK`, which holds no cell (an
# array of no cells is none) and so has the hash of its first bytes in its line, another in each. The idle version has the canister's three statics
# and nothing of the library. keeper_drops has the lines of two, and the name that it drops.
items_of() {
  cat "$scratch/items-$1"
}
if [ -n "$(items_of keeper_one)" ] && [ "$(items_of keeper_one)" = "$(items_of keeper_two)" ] \
  && [ "$(items_of keeper_two)" = "$(items_of keeper_drops)" ] \
  && [ "$(grep -v 'keeper::EXTRA' "$scratch/items-keeper_three" | sed 's/, slot [0-9]* at [0-9]*//')" \
  = "$(sed 's/, slot [0-9]* at [0-9]*//' "$scratch/items-keeper_two")" ] \
  && grep -qE '^kept: static keeper::EXTRA, 8 bytes, aligned to 8, slot 13 at 1114216: 00( 00){7}$' \
    "$scratch/items-keeper_three" \
  && grep -qE '^kept: static keeper::EXTRA, 4 bytes, aligned to 4, slot 13 at 1114216: 00( 00){3}$' \
    "$scratch/items-keeper_five" \
  && [ "$(grep -v 'keeper::UPGRADES' "$scratch/items-keeper_four")" \
  = "$(grep -v 'keeper::UPGRADES' "$scratch/items-keeper_two")" ] \
  && grep -qE '^kept: static keeper::UPGRADES, 8 bytes, aligned to 8, slot 14 at 1114224: 00( 00){7}$' \
    "$scratch/items-keeper_two" \
  && grep -qE '^kept: static keeper::UPGRADES, 8 bytes, aligned to 8, slot 14 at 1114224: 64( 00){7}$' \
    "$scratch/items-keeper_four" \
  && grep -qE '^kept: static keeper::MARK, 16 bytes, aligned to 8, slot 14 at 1114224, has to start as 2b2fca9e40318602: 00( 00){7} 07( 00){7}$' \
    "$scratch/items-keeper_six" \
  && grep -qE '^kept: static keeper::MARK, 16 bytes, aligned to 8, slot 14 at 1114224, has to start as [0-9a-f]{16}: 00( 00){7} 08( 00){7}$' \
    "$scratch/items-keeper_seven" \
  && ! grep -q 'has to start as 2b2fca9e40318602' "$scratch/items-keeper_seven" \
  && [ "$(sed 's/: [0-9a-f ]*$//' "$scratch/items-keeper_idle" | tr '\n' '|')" \
  = "kept: static keeper::COUNT, 8 bytes, aligned to 8, slot 0 at 1114112|kept: static keeper::LOG, 32 bytes, aligned to 8, slot 1 at 1114120|kept: static keeper::UPGRADES, 8 bytes, aligned to 8, slot 2 at 1114128|" ] \
  && [ "$(grep '^kept: drops ' "$scratch/kept-keeper_drops")" = "kept: drops keeper::EXTRA" ] \
  && ! grep -q '^kept: drops ' "$scratch/kept-keeper_two"; then
  echo "ok dump (keeper, versions)"
else
  echo "FAILED dump (keeper, versions): $(grep -h 'keeper::' "$scratch"/items-keeper_* | cut -c 1-100 | tr '\n' '|')"
  failed=1
fi
# The versions of rooms: the names that each module drops, in the order of their bytes and each once, though the
# command of rooms_two has them in another order and one of them twice; and `A_B`'s first bytes.
if [ "$(grep '^kept: drops ' "$scratch/kept-rooms_three" | tr '\n' '|')" = "kept: drops rooms::A_BIG|kept: drops rooms::C_BIG|" ] \
  && [ "$(grep '^kept: drops ' "$scratch/kept-rooms_two" | tr '\n' '|')" = "kept: drops rooms::A_BIG|kept: drops rooms::C_BIG|" ] \
  && [ "$(grep '^kept: drops ' "$scratch/kept-rooms_half" | tr '\n' '|')" = "kept: drops rooms::A_BIG|" ] \
  && ! grep -q '^kept: drops ' "$scratch/kept-rooms_strict" && ! grep -q '^kept: drops ' "$scratch/kept-rooms_one" \
  && [ "$(items_of rooms_three)" = "$(items_of rooms_strict)" ] && [ "$(items_of rooms_three)" = "$(items_of rooms_half)" ] \
  && grep -qE '^kept: static rooms::A_B, 1024 bytes, aligned to 8, slot 0 at 1114112: 00( 00){7} 11( 00){1007} 22( 00){7}$' \
    "$scratch/items-rooms_three" \
  && [ "$(sed 's/: [0-9a-f ]*$//' "$scratch/items-rooms_one" | tr '\n' '|')" \
  = "kept: static rooms::A_BIG, 900004 bytes, aligned to 4, slot 0 at 1114112|kept: static rooms::B_MID, 68 bytes, aligned to 4, slot 1 at 1114120|kept: static rooms::C_BIG, 900004 bytes, aligned to 4, slot 2 at 1114128|" ]; then
  echo "ok dump (rooms, versions)"
else
  echo "FAILED dump (rooms, versions): $(grep -h -e 'drops' -e 'rooms::' "$scratch"/kept-rooms_* | cut -c 1-100 | tr '\n' '|')"
  failed=1
fi
# Step 4: a kept module keeps the canister's statics and thread locals that are `Kept`, and the library's. The other
# ones are in the module area, with the bytes that they start with. `own_of` gives the names of the kept ones that
# aren't the library's. journal_heap_kept keeps nothing of its own, and its log is in the module area. keeper keeps
# three statics, and `CALLS` and `DRAFT` are in the module area; version eight keeps two, and its `COUNT` is there
# too. locals keeps one of its two thread locals, and the other one follows the statics of the module area, at the
# same address in both versions; it keeps `PAIR` too, whose cells are an array's elements, so its line has no hash,
# and other first bytes in version two. What is kept has no address in the module area.
own_of() {
  grep -v ', of the library' "$scratch/items-$1" | sed 's/^kept: [a-z ]* \([^ ,]*\), .*/\1/' | tr '\n' ' '
}
if [ -n "$(items_of journal_heap_kept)" ] && [ -z "$(own_of journal_heap_kept)" ] \
  && grep -qE '^static journal_heap::LOG at [0-9]+, 32 bytes: ' "$scratch/dump-journal_heap_kept" \
  && [ "$(own_of keeper_one)" = "keeper::COUNT keeper::LOG keeper::UPGRADES " ] \
  && ! grep -q -e '^static keeper::COUNT at ' -e '^static keeper::LOG at ' "$scratch/dump-keeper_one" \
  && grep -qE '^static keeper::CALLS at [0-9]+, 8 bytes: f4 01( 00){6}$' "$scratch/dump-keeper_one" \
  && grep -qE '^static keeper::CALLS at [0-9]+, 8 bytes: bc 02( 00){6}$' "$scratch/dump-keeper_two" \
  && grep -qE '^static keeper::DRAFT at [0-9]+, 32 bytes: ' "$scratch/dump-keeper_one" \
  && [ "$(own_of keeper_eight)" = "keeper::LOG keeper::UPGRADES " ] \
  && [ "$(items_of keeper_eight)" = "$(items_of keeper_eight_drops)" ] \
  && grep -qE '^static keeper::COUNT at [0-9]+, 8 bytes: 28( 00){7}$' "$scratch/dump-keeper_eight" \
  && [ "$(grep '^kept: drops ' "$scratch/kept-keeper_eight_drops")" = "kept: drops keeper::COUNT" ] \
  && ! grep -q '^kept: drops ' "$scratch/kept-keeper_eight" \
  && [ "$(items_of locals_one)" = "kept: static locals::PAIR, 16 bytes, aligned to 8, slot 0 at 1114112: 01 00 00 00 00 00 00 00 02 00 00 00 00 00 00 00
kept: thread local locals::KEPT_TICKS, 8 bytes, aligned to 8, slot 1 at 1114120" ] \
  && [ "$(items_of locals_two)" = "kept: static locals::PAIR, 16 bytes, aligned to 8, slot 0 at 1114112: 05 00 00 00 00 00 00 00 06 00 00 00 00 00 00 00
kept: thread local locals::KEPT_TICKS, 8 bytes, aligned to 8, slot 1 at 1114120" ] \
  && ! grep -q '^thread local locals::KEPT_TICKS at ' "$scratch/dump-locals_one" \
  && grep -qE '^static locals::SEVEN at [0-9]+, 8 bytes: 07( 00){7}$' "$scratch/dump-locals_one" \
  && grep -qE '^thread local locals::TICKS at [0-9]+, 8 bytes: 00( 00){7}$' "$scratch/dump-locals_one" \
  && [ "$(grep -e '^static locals::SEVEN at ' -e '^thread local locals::TICKS at ' "$scratch/dump-locals_one")" \
  = "$(grep -e '^static locals::SEVEN at ' -e '^thread local locals::TICKS at ' "$scratch/dump-locals_two")" ] \
  && [ "$(grep -e '^static ' -e '^thread local ' "$scratch/dump-locals_one" | tail -n 1 | cut -d ' ' -f 1-3)" \
  = "thread local locals::TICKS" ]; then
  echo "ok dump (what is kept, and what is not)"
else
  lines=$(grep -h -e '^static [a-z_]*::[A-Z_]* at ' -e '^thread local ' -e '^kept: [a-z ]* [a-z_]*::[A-Z_]*,' \
    "$scratch/dump-keeper_one" "$scratch/dump-keeper_eight" "$scratch/dump-locals_one" | cut -c 1-90 | tr '\n' '|')
  echo "FAILED dump (what is kept, and what is not): $lines"
  failed=1
fi
dump=$("$tool" dump-canister --kept $(kept_mir_of "$(kept_crate keeper_one)") 2> /dev/null)
guard='export canister_post_upgrade = fn [0-9]+, the guard of a kept module'
if grep -qE "^  $guard, which calls fn 1 keeper::post_upgrade\$" <<< "$dump" \
  && grep -qE '^kept: fn [0-9]+ is the guard, fn [0-9]+ the start function$' <<< "$dump" \
  && [ "$(grep -E "^kept: fn [0-9]+ is the kept runtime's " <<< "$dump" | sed 's/.* //' | tr '\n' ' ')" = "begin find sweep add " ] \
  && grep -qE '^fn [0-9]+ wasm_kept::begin\(_0: Usize, _1: Usize\) -> Unit$' <<< "$dump" \
  && grep -qE '^kept: a data segment of [0-9]+ bytes$' <<< "$dump" \
  && grep -qE '^kept: static heap::alloc::HEAPS, 1 bytes, aligned to 1, slot 0 at 1114112, of the library, has to start as af63bd4c8601b7df: 00$' <<< "$dump" \
  && grep -qE '^kept: static keeper::COUNT, 8 bytes, aligned to 8, slot 12 at 1114208: 00( 00){7}$' <<< "$dump" \
  && grep -qE '^kept: thread local heap::HEAP, 8 bytes, aligned to 8, slot [0-9]+ at [0-9]+, of the library$' <<< "$dump"; then
  echo "ok dump (keeper_one, kept)"
else
  lines=$(grep -e '^kept' -e 'canister_post_upgrade' <<< "$dump" | head -n 8 | cut -c 1-120 | tr '\n' '|')
  echo "FAILED dump (keeper_one, kept): $lines"
  failed=1
fi
dump=$("$tool" dump-canister-plain --kept $(kept_mir_of "$(kept_crate counter_kept)") 2> /dev/null)
if grep -qE "^  $guard\$" <<< "$dump" \
  && grep -qx 'exports: 9' <<< "$dump" \
  && grep -qE '^static counter::COUNT at [0-9]+, 8 bytes: 00( 00){7}$' <<< "$dump" \
  && ! grep -q -e '^kept: static ' -e '^kept: thread local ' <<< "$dump"; then
  echo "ok dump (counter_kept, plain)"
else
  lines=$(grep -e '^kept' -e '^exports' -e 'canister_post_upgrade' <<< "$dump" | head -n 6 | tr '\n' '|')
  echo "FAILED dump (counter_kept, plain): $lines"
  failed=1
fi
# What the tool says of the words that it refuses. A name to drop without `--kept` before it is taken for a file.
# After `--kept`, a `--drop` whose name is missing takes the output for the name: that is no static's name, and the
# tool writes nothing, where it would have taken the first MIR file for the output.
if "$tool" canister --drop counter::COUNT "$scratch/first.wasm" $(kept_mir_of "$(kept_crate counter_kept)") \
  > /dev/null 2> "$scratch/errors"; then
  echo "FAILED words (--drop without --kept): the tool took it"
  failed=1
elif grep -q "^error: can't read counter::COUNT" "$scratch/errors"; then
  echo "ok words (--drop without --kept)"
else
  echo "FAILED words (--drop without --kept): $(head -n 1 "$scratch/errors")"
  failed=1
fi
mir=$(kept_mir_of "$(kept_crate counter_kept)")
for path in $mir; do cp "$path" "$scratch/$(basename "$path")"; done
before=$(cat "$scratch"/*.rtm | sha256sum)
if (cd "$scratch" && "$OLDPWD/$tool" canister --kept --drop third.wasm $(for path in $mir; do basename "$path"; done)) \
  > /dev/null 2> "$scratch/errors"; then
  echo "FAILED words (--drop without a name): the tool took it"
  failed=1
elif grep -qx 'error: --drop third.wasm: not the name of a static, which is as the dump prints it' "$scratch/errors" \
  && [ ! -e "$scratch/third.wasm" ] && [ "$(cat "$scratch"/*.rtm | sha256sum)" = "$before" ]; then
  echo "ok words (--drop without a name)"
else
  echo "FAILED words (--drop without a name): $(head -n 1 "$scratch/errors")"
  failed=1
fi
rm -f "$scratch"/*.rtm

# The dumps: on the default path, counter's imports and exports; on the plain path, hello's first lines.
dump=$("$tool" dump-canister $(mir_of counter) 2> /dev/null)
if grep -qx 'imports: 6' <<< "$dump" && grep -qx '  import 0 ic0.trap' <<< "$dump" && grep -qx 'exports: 8' <<< "$dump"; then
  echo "ok dump (counter)"
else
  echo "FAILED dump (counter): it starts with $(head -n 4 <<< "$dump" | tr '\n' '|')"
  failed=1
fi
# Step 7 (section 7.4 of `BRIEF-step-7.md`): a canister with `heap` names the page runtime's two functions.
dump=$("$tool" dump-canister $(mir_of journal_heap) 2> /dev/null)
if grep -qE '^page runtime: fn [0-9]+ wasm_runtime::map_pages$' <<< "$dump" \
  && grep -qE '^page runtime: fn [0-9]+ wasm_runtime::unmap_pages$' <<< "$dump"; then
  echo "ok dump (journal_heap)"
else
  echo "FAILED dump (journal_heap): $(grep '^page runtime' <<< "$dump" | tr '\n' '|')"
  failed=1
fi
# A canister with a heap: `ic0.trap` is still import 0 (task T4 of `SPEC-step-6.md`).
dump=$("$tool" dump-canister $(mir_of buffer) 2> /dev/null)
if grep -qx '  import 0 ic0.trap' <<< "$dump"; then
  echo "ok dump (buffer)"
else
  echo "FAILED dump (buffer): it starts with $(head -n 4 <<< "$dump" | tr '\n' '|')"
  failed=1
fi
expected=$'instances: 1 of 1 functions\nimports: 3\n  import 0 ic0.trap'
first=$("$tool" dump-canister-plain $(mir_of hello) 2> /dev/null | head -n 3)
if [ "$first" = "$expected" ]; then
  echo "ok dump (hello, plain)"
else
  echo "FAILED dump (hello, plain): it starts with $(printf '%s' "$first" | tr '\n' '|')"
  failed=1
fi

# The plain path, before and after wasm-opt.
run_build "$scratch/plain" "plain" "$scratch/cases-plain"
run_build "$scratch/plain-opt" "plain, wasm-opt" "$scratch/cases-plain-opt"

# A case that takes any reply prints it: the release build's are the plain path's, but for `cost`'s count and the
# memory sizes, which take in the size of the code.
if diff <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-plain") \
  <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-release") > "$scratch/diff"; then
  echo "ok same replies (release, plain)"
else
  echo "FAILED same replies (release, plain): $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

exit $failed
