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
# of a kept module. Last, the cases are played across wasm-opt on each path, and across the two paths: every upgrade
# is to the module after wasm-opt where the installed one is without it, or to the other path's, and back.
# Run it from `rattle/`, with `POCKET_IC_BIN` naming the PocketIC server. It runs outside Bazel's sandbox, so that it
# finds wasm-tools, wasm-opt, Cargo and the server. The runner's build output goes to `CARGO_TARGET_DIR`, which is
# outside the repository: `~/.cache/rattle-wasm-runner` if it isn't set.
# The runs of the tool and the plays of the cases go on several at once (`several`), and what they print comes in the
# order of the lists.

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
# The canisters that the tool builds, in the order of cases.txt. icrc1_ledger_unkept is the ledger's crate in a
# module without `--kept`; the ledger's own modules are kept modules, below.
canisters=(hello echo counter library chain buffer journal buffer_heap journal_heap pool sorts context candid_demo icrc1_ledger_unkept upgrade_trap upgrade_mark upgrade_guard
  vault_one vault_two)
# The first two versions of `vault` (step 7 of the upgrades) are modules without `--kept` of a crate that has a
# folder for each version, as a kept canister's crate has: where the module of such a canister is built, and its
# crate.
plain_built() {
  case $1 in
    vault_*) echo "vault/${1#vault_}/vault" ;;
    *) echo "$1" ;;
  esac
}
plain_crate() {
  case $1 in
    vault_*) echo "//$here/vault/${1#vault_}:vault" ;;
    *) echo "$1" ;;
  esac
}
# The modules written by hand, as text: `handmade`, two that keep their memory across an upgrade, and one that
# reads and changes the memory that a kept module of the tool left.
handwritten=(handmade kept kept_b kept_peek)
# The kept modules (steps 2 to 6 of the upgrades), each with its crate, its built module without the suffix, and
# the words of its command: three of the canisters above, and the versions of `keeper`, of `rooms`, of `locals`, of
# `shapes`, of `visits` and of `till`, each one crate in a folder for each version. keeper_drops is a second module
# of version two of `keeper`, as keeper_eight_drops is of version eight, and rooms_half and rooms_strict are two
# more of version three of `rooms`: they differ in the names that they drop. counter_keep is `counter` once more,
# with its static kept by the command's word. icrc1_ledger is the ledger, whose state the command's word keeps,
# icrc1_ledger_two the same with one more method, and icrc1_ledger_wordless the ledger's crate without the word.
# icrc1_ledger_drops is the ledger's crate, and counter_drops_ledger `counter`, with a word that drops that state.
# icrc1_ledger_three is the ledger with one more static, a count, which the command's word keeps too,
# icrc1_ledger_four the same with the count under the proofs, and icrc1_ledger_drops_count the ledger's crate with
# a word that drops the count.
# The last four are the kept versions of `vault`, of which version five has the word `--restores`.
kept=(counter_kept hello_kept journal_heap_kept keeper_one keeper_two keeper_three keeper_four keeper_five keeper_six
  keeper_seven keeper_eight keeper_idle keeper_drops keeper_eight_drops rooms_one rooms_two rooms_three rooms_half
  rooms_strict locals_one locals_two shapes_one shapes_two shapes_three shapes_four shapes_five shapes_six
  shapes_seven shapes_eight shapes_nine shapes_ten counter_keep visits_one visits_two till_one till_two till_three
  till_four till_five till_six icrc1_ledger icrc1_ledger_two icrc1_ledger_wordless icrc1_ledger_drops
  counter_drops_ledger icrc1_ledger_three icrc1_ledger_four icrc1_ledger_drops_count vault_three vault_four
  vault_five vault_six)
kept_folder() {
  case $1 in
    keeper_drops) echo keeper/two ;;
    keeper_eight_drops) echo keeper/eight ;;
    keeper_*) echo "keeper/${1#keeper_}" ;;
    rooms_half | rooms_strict) echo rooms/three ;;
    rooms_*) echo "rooms/${1#rooms_}" ;;
    locals_*) echo "locals/${1#locals_}" ;;
    shapes_*) echo "shapes/${1#shapes_}" ;;
    visits_*) echo "visits/${1#visits_}" ;;
    till_*) echo "till/${1#till_}" ;;
    vault_*) echo "vault/${1#vault_}" ;;
  esac
}
kept_crate() {
  case $1 in
    keeper_*) echo "//$here/$(kept_folder "$1"):keeper" ;;
    rooms_*) echo "//$here/$(kept_folder "$1"):rooms" ;;
    locals_*) echo "//$here/$(kept_folder "$1"):locals" ;;
    shapes_*) echo "//$here/$(kept_folder "$1"):shapes" ;;
    visits_*) echo "//$here/$(kept_folder "$1"):visits" ;;
    till_*) echo "//$here/$(kept_folder "$1"):till" ;;
    vault_*) echo "//$here/$(kept_folder "$1"):vault" ;;
    counter_keep | counter_drops_ledger) echo "//$here:counter" ;;
    icrc1_ledger_two) echo "//$here:icrc1_ledger.two" ;;
    icrc1_ledger_three) echo "//$here:icrc1_ledger.three" ;;
    icrc1_ledger_four) echo "//$here:icrc1_ledger.four" ;;
    icrc1_ledger_wordless | icrc1_ledger_drops | icrc1_ledger_drops_count) echo "//$here:icrc1_ledger" ;;
    *) echo "//$here:${1%_kept}" ;;
  esac
}
kept_built() {
  case $1 in
    keeper_drops | keeper_eight_drops | rooms_half | rooms_strict) echo "$(kept_folder "$1")/$1" ;;
    keeper_*) echo "$(kept_folder "$1")/keeper" ;;
    rooms_*) echo "$(kept_folder "$1")/rooms" ;;
    locals_*) echo "$(kept_folder "$1")/locals" ;;
    shapes_*) echo "$(kept_folder "$1")/shapes" ;;
    visits_*) echo "$(kept_folder "$1")/visits" ;;
    till_*) echo "$(kept_folder "$1")/till" ;;
    vault_*) echo "$(kept_folder "$1")/vault" ;;
    *) echo "$1" ;;
  esac
}
kept_words() {
  case $1 in
    keeper_drops) echo "--kept --drop keeper::EXTRA" ;;
    keeper_eight_drops) echo "--kept --drop keeper::COUNT" ;;
    shapes_ten) echo "--kept --drop shapes::PAIR" ;;
    rooms_two) echo "--kept --drop rooms::C_BIG --drop rooms::A_BIG --drop rooms::C_BIG" ;;
    rooms_three) echo "--kept --drop rooms::A_BIG --drop rooms::C_BIG" ;;
    rooms_half) echo "--kept --drop rooms::A_BIG" ;;
    counter_keep) echo "--kept --keep counter::COUNT" ;;
    till_one | till_three) echo "--kept --keep till::STATE::SLOT" ;;
    till_two) echo "--kept --keep till::STATE::SLOT --keep till::UPGRADES::SLOT" ;;
    till_four) echo "--kept --drop till::UPGRADES::SLOT --keep till::MOVES::SLOT --keep till::STATE::SLOT" ;;
    till_six) echo "--kept --keep till::STATE" ;;
    icrc1_ledger | icrc1_ledger_two) echo "--kept --keep icrc1_ledger::STATE" ;;
    icrc1_ledger_drops | counter_drops_ledger) echo "--kept --drop icrc1_ledger::STATE" ;;
    icrc1_ledger_three | icrc1_ledger_four) echo "--kept --keep icrc1_ledger::STATE --keep icrc1_ledger::TRANSFERS" ;;
    icrc1_ledger_drops_count) echo "--kept --drop icrc1_ledger::TRANSFERS --keep icrc1_ledger::STATE" ;;
    vault_five) echo "--kept --keep vault::STATE --restores" ;;
    vault_*) echo "--kept --keep vault::STATE" ;;
    *) echo "--kept" ;;
  esac
}
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$HOME/.cache/rattle-wasm-runner}
bazel build //tools/wasm:mir_to_wasm //tools/wasm/canisters:all //tools/wasm/canisters/keeper/... \
  //tools/wasm/canisters/rooms/... //tools/wasm/canisters/locals/... //tools/wasm/canisters/shapes/... \
  //tools/wasm/canisters/visits/... //tools/wasm/canisters/till/... //tools/wasm/canisters/vault/... || exit 1
cargo build --quiet --release --manifest-path "$here/runner/Cargo.toml" || exit 1
# The runner's own unit tests, in the profile just built, so that its dependencies are built once.
cargo test --quiet --release --manifest-path "$here/runner/Cargo.toml" > /dev/null || exit 1

out=bazel-bin/$here
tool=bazel-bin/tools/wasm/mir_to_wasm
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
failed=0

# How many runs of the tool, of wasm-opt or of wasm-tools go on at once, and how many plays of the cases: a play
# has the runner, the PocketIC server and the canisters' sandboxes, more than one processor's work.
most=$(nproc)
[ "$most" -le 4 ] || most=4
plays=$((most > 1 ? most - 1 : 1))
# several MOST JOB NAME...: the function JOB for each NAME, up to MOST of them at once, each in a shell of its own.
# A job gets the name and a folder for its own files, and says that a check failed with `failed=1`, as the code
# outside a job does. What the jobs print comes when all are done, in the order of the names. A job that doesn't
# come to its end fails the check.
several() {
  local most=$1 job=$2 name dir running=0
  shift 2
  rm -rf "$scratch/jobs"
  for name in "$@"; do
    if [ $running = "$most" ]; then
      wait -n
      running=$((running - 1))
    fi
    dir=$scratch/jobs/$name
    mkdir -p "$dir"
    {
      failed=0
      "$job" "$name" "$dir" > "$dir/printed"
      echo $failed > "$dir/failed"
    } &
    running=$((running + 1))
  done
  wait
  for name in "$@"; do
    dir=$scratch/jobs/$name
    cat "$dir/printed"
    if [ ! -s "$dir/failed" ]; then
      echo "FAILED $job ($name): it didn't come to its end"
      failed=1
    elif [ "$(cat "$dir/failed")" != 0 ]; then
      failed=1
    fi
  done
}

mkdir "$scratch/default" "$scratch/plain"
for name in "${canisters[@]}"; do
  for suffix in _wasm _plain_wasm; do
    dir=$([ $suffix = _wasm ] && echo default || echo plain)
    if ! cp "$out/$(plain_built "$name")${suffix}.wasm" "$scratch/$dir/$name.wasm" 2> "$scratch/errors"; then
      echo "FAILED: can't stage $(plain_built "$name")${suffix}.wasm: $(head -n 1 "$scratch/errors")"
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
  several "$most" optimise_one "${handwritten[@]}" "${canisters[@]}" "${kept[@]}"
}
optimise_one() {
  local name=$1 dir=$2
  if ! wasm-opt "${WASM_OPT_FLAGS[@]}" "$from/$name.wasm" -o "$to/$name.wasm" 2> "$dir/errors"; then
    echo "FAILED valid ($name$mark): wasm-opt refused it: $(head -n 1 "$dir/errors")"
    failed=1
  elif [ ! -f "$to/$name.wasm" ]; then
    echo "FAILED valid ($name$mark): wasm-opt wrote no module"
    failed=1
  fi
}
optimise "$scratch/default" "$scratch/release" ""
optimise "$scratch/plain" "$scratch/plain-opt" ", plain, wasm-opt"

# play BUILD: the cases on the modules of the folder BUILD, or those of wrong-cases.txt for `wrong`. The runner's
# lines go to cases-BUILD, and its exit status to status-BUILD.
play() {
  local cases=$here/cases.txt modules=$scratch/$1
  if [ "$1" = wrong ]; then
    cases=$here/wrong-cases.txt
    modules=$scratch/default
  fi
  "$CARGO_TARGET_DIR/release/runner" "$cases" "$modules" > "$scratch/cases-$1"
  echo $? > "$scratch/status-$1"
}
several "$plays" play release default plain plain-opt wrong

# run_build BUILD MARK: each module of the folder BUILD is valid, and the cases passed on it. The runner's lines are
# printed with ` (MARK)` at their ends.
run_build() {
  local dir=$scratch/$1 mark=$2 cases=$scratch/cases-$1 status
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
  status=$(cat "$scratch/status-$1")
  if [ -n "$mark" ]; then
    sed "s/\$/ ($mark)/" "$cases"
  else
    cat "$cases"
  fi
  if [ "$status" != 0 ] || grep -qv '^ok ' "$cases"; then
    failed=1
  fi
}

# A crate's MIR files, and then the page runtime's that are not among them, as the rules of `defs.bzl` pass them.
# One query gives the files of every crate, a line for each: its label, which Bazel writes with `@@` in front, and
# its files.
declare -A mir_files
while read -r label files; do
  mir_files[${label#@@}]=$files
done < <(bazel cquery --output=starlark --starlark:expr='" ".join([str(target.label)] + [f.path for f in providers(target)["//bazel:rules.bzl%CrateInfo"].mir.to_list()]) if "//bazel:rules.bzl%CrateInfo" in providers(target) else ""' \
  "//$here/... + //tools/wasm/runtime:all" 2> /dev/null | grep .)
crate_mir_files() {
  echo "${mir_files[$1]:-}"
}
mir_of() {
  local own label=$1
  case $label in
    //*) ;;
    icrc1_ledger_unkept) label=//$here:icrc1_ledger ;;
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
run_build release ""

# The default path without wasm-opt.
run_build default "no wasm-opt"

# The runner fails a case that is wrong, and says what came instead: the output for wrong-cases.txt is that of
# wrong-expected.txt, with HASH for each hash of a module, which changes with the tool that wrote the module.
status=$(cat "$scratch/status-wrong")
sed -E -i 's/[0-9a-f]{64}/HASH/g' "$scratch/cases-wrong"
if [ "$status" = 1 ] && diff "$here/wrong-expected.txt" "$scratch/cases-wrong" > "$scratch/diff"; then
  echo "ok wrong cases fail"
else
  echo "FAILED wrong cases fail: status $status, $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

# The same input gives the same bytes: on the default path for each canister, and on the plain path for counter.
same_bytes() {
  local name=$1 dir=$2 mir
  mir=$(mir_of "$(plain_crate "$name")")
  if [ -n "$mir" ] && "$tool" canister "$dir/first.wasm" $mir && "$tool" canister "$dir/second.wasm" $mir \
    && cmp -s "$dir/first.wasm" "$dir/second.wasm" && cmp -s "$dir/first.wasm" "$scratch/default/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs of canister didn't give the bytes of the built module"
    failed=1
  fi
}
several "$most" same_bytes "${canisters[@]}"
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
# keeps them, but for the segment, which it may cut into several: where the module area ends with the zeros of
# thread locals, as in `till`, it fills those and leaves them out. Each segment is passive then too, so the system
# still writes nothing into the memory.
kept_module() {
  local name=$1 dir=$2 mir words build text sections segments
  mir=$(kept_mir_of "$(kept_crate "$name")")
  words=$(kept_words "$name")
  if [ -n "$mir" ] && "$tool" canister $words "$dir/first.wasm" $mir \
    && "$tool" canister $words "$dir/second.wasm" $mir \
    && cmp -s "$dir/first.wasm" "$dir/second.wasm" \
    && cmp -s "$dir/first.wasm" "$scratch/default/$name.wasm" \
    && "$tool" canister-plain $words "$dir/first.wasm" $mir \
    && "$tool" canister-plain $words "$dir/second.wasm" $mir \
    && cmp -s "$dir/first.wasm" "$dir/second.wasm" \
    && cmp -s "$dir/first.wasm" "$scratch/plain/$name.wasm"; then
    echo "ok determinism ($name)"
  else
    echo "FAILED determinism ($name): two runs with --kept didn't give the bytes of the built modules"
    failed=1
  fi
  for build in default release plain plain-opt; do
    text=$(wasm-tools print "$scratch/$build/$name.wasm" 2> /dev/null)
    sections=$(wasm-tools objdump "$scratch/$build/$name.wasm" 2> /dev/null)
    segments=$(grep -cE '^ *\(data ' <<< "$text")
    if grep -qE '^ *\(memory \(;0;\) i64 64\)$' <<< "$text" && grep -qE '^ *\(start [0-9]+\)$' <<< "$text" \
      && { [ "$segments" = 1 ] || { [ "$segments" -ge 1 ] && [ "$build" != default ] && [ "$build" != plain ]; }; } \
      && [ "$(grep -cE '^ *\(data \(;[0-9]+;\) "' <<< "$text")" = "$segments" ] \
      && grep -qE '^ *data count .* 1 count$' <<< "$sections" \
      && tail -n 1 <<< "$sections" \
      | grep -qE '^ *custom "icp:private enhanced-orthogonal-persistence" .* 0 bytes \| 1 count$'; then
      echo "ok kept parts ($name, $build)"
    else
      echo "FAILED kept parts ($name, $build): $(tr -s ' ' <<< "$sections" | tr '\n' '|')"
      failed=1
    fi
  done
}
several "$most" kept_module "${kept[@]}"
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
# none: neither has a static that is `Kept`, and neither reaches one of the library's. counter_drops_ledger is
# `counter` again.
keeps_none() {
  [ "$1" = hello_kept ] || [ "$1" = counter_kept ] || [ "$1" = counter_drops_ledger ]
}
kept_dump() {
  local name=$1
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
}
several "$most" kept_dump "${kept[@]}"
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
  && grep -qE '^kept: static keeper::MARK, 8 bytes, aligned to 8, slot 14 at 1114224, has to start as 4bd7a317074c5b62: 07( 00){7}$' \
    "$scratch/items-keeper_six" \
  && grep -qE '^kept: static keeper::MARK, 8 bytes, aligned to 8, slot 14 at 1114224, has to start as [0-9a-f]{16}: 08( 00){7}$' \
    "$scratch/items-keeper_seven" \
  && ! grep -q 'has to start as 4bd7a317074c5b62' "$scratch/items-keeper_seven" \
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
# Step 5: the type of a kept static. After the line of each kept static and thread local the dump has the
# fingerprint of its type and the lines that describe the type. The fingerprint is the FNV-1a hash of 64 bits of
# those lines, each with a line feed after it: `fnv` computes it here, apart from the tool. A kept module's start
# function compares it with the one that the memory's record has for the static's name.
fnv() {
  local hash=-3750763034362895579 byte
  while read -r byte; do
    hash=$(((hash ^ byte) * 1099511628211))
  done < <(od -An -v -tu1 -w1)
  printf '%016x\n' "$hash"
}
# Whether every fingerprint of the dump $1 is the hash of the lines after it, and the dump has one.
types_hold() {
  local line name="" print="" text=""
  while IFS= read -r line; do
    case $line in
      "kept: type of "*)
        if [ -n "$name" ] && [ "$(printf '%s' "$text" | fnv)" != "$print" ]; then return 1; fi
        name=${line#kept: type of }
        print=${name##*, fingerprint }
        name=${name%%, fingerprint *}
        text="" ;;
      *) text+="${line#kept:   }"$'\n' ;;
    esac
  done < <(grep -e '^kept: type of ' -e '^kept:   t[0-9]* = ' "$1")
  [ -n "$name" ] && [ "$(printf '%s' "$text" | fnv)" = "$print" ]
}
kept_types() {
  local name=$1
  if keeps_none "$name"; then
    return
  fi
  if awk '/^kept: (static|thread local) / { if (want != "") bad = 1; want = ($2 == "static") ? $3 : $4; next }
      /^kept: type of / { if ($4 != want) bad = 1; want = ""; next }
      END { exit bad || want != "" }' "$scratch/kept-$name" \
    && types_hold "$scratch/kept-$name"; then
    echo "ok dump ($name, the types of the kept statics)"
  else
    echo "FAILED dump ($name, the types of the kept statics): $(grep '^kept: type of ' "$scratch/kept-$name" | head -n 4 | tr '\n' '|')"
    failed=1
  fi
}
several "$most" kept_types "${kept[@]}"
# The lines that describe the type of the kept static $2 of the module $1, and its fingerprint.
type_of() {
  awk -v head="kept: type of $2, fingerprint " 'index($0, head) == 1 { on = 1; next }
    on && /^kept:   t[0-9]+ = / { print substr($0, 9); next } { on = 0 }' "$scratch/kept-$1"
}
print_of() {
  sed -n "s/^kept: type of $2, fingerprint \([0-9a-f]\{16\}\)$/\1/p" "$scratch/kept-$1"
}
# The versions of shapes. Each of two to eight differs from one in one type, and in the fingerprint of the one
# static that has the type; six differs from one and from two in the name of `PAIR`'s type alone. Nine has every
# static of one with its type, and one more, `WIDE`; ten has that and no `PAIR`, which its module drops. What a `Box` or a
# `Vec` points to is described through the generic argument: `HEAD`'s lines name `Item`, which names the `Option`
# of the `Box` again. `GRID`'s lines have a number among the generic arguments, a `MaybeUninit`, an array and a
# tuple, whose type the compiler names by the number of its fields. The library's statics have the same types in
# all versions. The lines here are those of the library as it is: a change of `ic0::State`, of `RefCell`, of
# `Option`, of `Box` or of the tool's words changes them, and with them the fingerprint of every static that has
# such a part, so that no module built after the change takes a memory from before it.
same_print() {
  local static=shapes::$1 first other
  shift
  first=$(print_of shapes_one "$static")
  [ -n "$first" ] || return 1
  for other in "$@"; do
    [ "$(print_of "shapes_$other" "$static")" = "$first" ] || return 1
  done
}
other_print() {
  local static=shapes::$1 version=$2 it
  it=$(print_of "shapes_$version" "$static")
  [ -n "$it" ] && [ "$it" != "$(print_of shapes_one "$static")" ]
}
library_types() {
  awk '/^kept: type of / { on = index($4, "shapes::") != 1 } /^kept: (static|thread local) / { on = 0 }
    on && /^kept: (type of |  t[0-9]+ = )/' "$scratch/kept-$1"
}
if same_print PAIR three four five seven nine && other_print PAIR two && other_print PAIR six && other_print PAIR eight \
  && [ "$(print_of shapes_two shapes::PAIR)" != "$(print_of shapes_six shapes::PAIR)" ] \
  && [ "$(print_of shapes_two shapes::PAIR)" != "$(print_of shapes_eight shapes::PAIR)" ] \
  && [ "$(print_of shapes_six shapes::PAIR)" != "$(print_of shapes_eight shapes::PAIR)" ] \
  && same_print HEAD two four five six seven eight nine ten && other_print HEAD three \
  && same_print ROWS two three five six seven eight nine ten && other_print ROWS four \
  && same_print MODE two three four six seven eight nine ten && other_print MODE five \
  && same_print SCALE two three four five six eight nine ten && other_print SCALE seven \
  && same_print GRID two three four five six seven eight nine ten \
  && [ -n "$(print_of shapes_nine shapes::WIDE)" ] \
  && [ "$(print_of shapes_nine shapes::WIDE)" = "$(print_of shapes_ten shapes::WIDE)" ] \
  && [ -z "$(print_of shapes_ten shapes::PAIR)" ] && [ -z "$(print_of shapes_one shapes::WIDE)" ] \
  && [ "$(grep '^kept: drops ' "$scratch/kept-shapes_ten")" = "kept: drops shapes::PAIR" ] \
  && ! grep -q '^kept: drops ' "$scratch/kept-shapes_nine" \
  && [ "$(type_of shapes_nine shapes::WIDE | sed -n 3p)" = 't2 = shapes::Wide, 24 bytes, aligned to 8: (U64 at 0, U64 at 8, Bool at 16)' ] \
  && [ -n "$(library_types shapes_one)" ] \
  && [ "$(for version in two three four five six seven eight nine ten; do library_types "shapes_$version"; done)" \
  = "$(for version in two three four five six seven eight nine ten; do library_types shapes_one; done)" ] \
  && [ "$(type_of shapes_one shapes::HEAD)" = 't0 = persist::Kept<t1>, 16 bytes, aligned to 8: (t1 at 0)
t1 = ic0::State<t2>, 16 bytes, aligned to 8: (t6 at 0)
t2 = core::option::Option<t3>, 8 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t3 at 0)
t3 = alloc::boxed::Box<t4, t5, impl>, 8 bytes, aligned to 8: (NonNull at 0, t5 at 8)
t4 = shapes::Item, 16 bytes, aligned to 8: (U64 at 0, t2 at 8)
t5 = alloc::alloc::Global, 0 bytes, aligned to 1: ()
t6 = core::cell::ref_cell::RefCell<t2>, 16 bytes, aligned to 8: (t7 at 0, t8 at 8)
t7 = core::cell::UnsafeCell<U32>, 4 bytes, aligned to 4: (U32 at 0)
t8 = core::cell::UnsafeCell<t2>, 8 bytes, aligned to 8: (t2 at 0)' ] \
  && [ "$(type_of shapes_three shapes::HEAD | sed -n 5p)" = 't4 = shapes::Item, 24 bytes, aligned to 8: (U64 at 0, U64 at 8, t2 at 16)' ] \
  && [ "$(type_of shapes_one shapes::GRID)" = 't0 = persist::Kept<t1>, 16 bytes, aligned to 4: (t1 at 0)
t1 = ic0::State<t2>, 16 bytes, aligned to 4: (t7 at 0)
t2 = shapes::Grid<3>, 12 bytes, aligned to 4: (t3 at 0, t4 at 4, t6 at 8)
t3 = [U8; 3], 3 bytes, aligned to 1
t4 = core::mem::maybe_uninit::MaybeUninit<U32>, 4 bytes, aligned to 4: (t5 at 0)
t5 = MaybeUninit<U32>, 4 bytes, aligned to 4
t6 = generated_5515cc7a453fbe40<U16, U16>, 4 bytes, aligned to 2: (U16 at 0, U16 at 2)
t7 = core::cell::ref_cell::RefCell<t2>, 16 bytes, aligned to 4: (t8 at 0, t9 at 4)
t8 = core::cell::UnsafeCell<U32>, 4 bytes, aligned to 4: (U32 at 0)
t9 = core::cell::UnsafeCell<t2>, 12 bytes, aligned to 4: (t2 at 0)' ] \
  && [ "$(type_of shapes_one shapes::SCALE)" = 't0 = persist::Kept<t1>, 8 bytes, aligned to 8: (t1 at 0)
t1 = shapes::Scale, 8 bytes, aligned to 8: (U64 at 0)' ] \
  && [ "$(print_of shapes_one shapes::SCALE)" = 811c0bc95b25d599 ] \
  && [ "$(type_of shapes_seven shapes::SCALE | sed -n 2p)" = 't1 = shapes::Scale, 8 bytes, aligned to 8: (I64 at 0)' ] \
  && [ "$(type_of shapes_one shapes::MODE | sed -n 3p)" = 't2 = shapes::Mode, 8 bytes, aligned to 4, tag of 4 bytes at 0: 0 () | 1 (U32 at 4)' ] \
  && [ "$(type_of shapes_five shapes::MODE | sed -n 3p)" = 't2 = shapes::Mode, 8 bytes, aligned to 4, tag of 4 bytes at 0: 0 () | 1 (U32 at 4) | 2 ()' ] \
  && [ "$(type_of shapes_one shapes::PAIR | sed -n 3p)" = 't2 = shapes::Pair, 16 bytes, aligned to 8: (U32 at 8, U32 at 12, U64 at 0)' ] \
  && [ "$(type_of shapes_two shapes::PAIR | sed -n 3p)" = 't2 = shapes::Pair, 16 bytes, aligned to 8: (U64 at 0, U64 at 8)' ] \
  && [ "$(type_of shapes_six shapes::PAIR | sed -n 3p)" = 't2 = shapes::Couple, 16 bytes, aligned to 8: (U32 at 8, U32 at 12, U64 at 0)' ] \
  && [ "$(type_of shapes_eight shapes::PAIR | sed -n 3p)" = 't2 = shapes::Pair, 16 bytes, aligned to 8: (U32 at 0, U32 at 4, U64 at 8)' ] \
  && [ "$(type_of shapes_four shapes::ROWS | sed -n 4p)" = 't3 = shapes::Row, 8 bytes, aligned to 8: (U64 at 0)' ]; then
  echo "ok dump (shapes, versions)"
else
  echo "FAILED dump (shapes, versions): $(grep -h '^kept: type of shapes::' "$scratch"/kept-shapes_* | sed 's/kept: type of shapes:://; s/, fingerprint / /' | tr '\n' '|')"
  failed=1
fi
# The plain path describes the types as the default path does, so a module of either path takes the memory of a
# module of the other: the lines of shapes's own statics are the same in both dumps.
own_types() {
  awk '/^kept: type of / { on = index($4, "shapes::") == 1 } /^kept: (static|thread local) / { on = 0 }
    on && /^kept: (type of |  t[0-9]+ = )/'
}
plain=$("$tool" dump-canister-plain --kept $(kept_mir_of "$(kept_crate shapes_one)") 2> /dev/null | own_types)
if [ "$(grep -c '^kept: type of ' <<< "$plain")" = 6 ] && [ "$plain" = "$(own_types < "$scratch/kept-shapes_one")" ]; then
  echo "ok dump (shapes_one, the plain path's types)"
else
  echo "FAILED dump (shapes_one, the plain path's types): $(grep '^kept: type of ' <<< "$plain" | tr '\n' '|')"
  failed=1
fi
# Step 6 (`NOTES-upgrades-step-6.md`). No module keeps the library's list of the thread locals that were used,
# `os::thread_local::REGISTERED`: its nodes are in the thread locals, and one that is not kept is new after an
# upgrade. A module that names the list has it in the module area, as zeros: the versions of `visits` and of
# `till` do.
kept_list=""
for name in "${kept[@]}"; do
  if grep -q '^kept: thread local os::thread_local::REGISTERED' "$scratch/kept-$name"; then
    kept_list="$kept_list $name"
  fi
done
unlisted=""
for name in visits_one visits_two till_one till_two till_three till_four till_five till_six; do
  if ! grep -qE '^thread local os::thread_local::REGISTERED at [0-9]+, 8 bytes: 00( 00){7}$' "$scratch/dump-$name"; then
    unlisted="$unlisted $name"
  fi
done
if [ -z "$kept_list" ] && [ -z "$unlisted" ]; then
  echo "ok dump (the list of thread locals is kept by no module)"
else
  echo "FAILED dump (the list of thread locals is kept by no module): kept by:$kept_list; not in the module area of:$unlisted"
  failed=1
fi
# What the command's word keeps: `--keep NAME` keeps a static or a thread local of the canister whose source has
# no mark, and the dump says so in its line. `counter_keep` is `counter` with `--keep counter::COUNT`, and
# `counter_kept`, without the word, keeps nothing. `till` has its state in a thread local of
# `access::thread_local!`, `till::STATE::SLOT`, which versions one to four keep by the word; version five has no
# word, and has it in the module area. `TALLY` is kept by the mark, and `CALLS`, a thread local without a word, is
# in the module area in every version. Two keeps `UPGRADES` too; four drops that name and keeps `MOVES`. Six has
# the state in a plain static with a cell, `till::STATE`, which the word keeps as it keeps a thread local.
word=", by the command's word"
if grep -qE "^kept: static counter::COUNT, 8 bytes, aligned to 8, slot 0 at 1114112$word: 00( 00){7}\$" "$scratch/items-counter_keep" \
  && [ "$(grep -c '' "$scratch/items-counter_keep")" = 1 ] \
  && [ "$(grep -c "$word" "$scratch"/items-till_one)" = 1 ] && [ "$(grep -c "$word" "$scratch"/items-till_two)" = 2 ] \
  && [ "$(grep -c "$word" "$scratch"/items-till_three)" = 1 ] && [ "$(grep -c "$word" "$scratch"/items-till_four)" = 2 ] \
  && [ "$(grep -c "$word" "$scratch"/items-till_five)" = 0 ] && [ "$(grep -c "$word" "$scratch"/items-till_six)" = 1 ] \
  && grep -qE "^kept: static till::STATE, 16 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){15}\$" "$scratch/items-till_six" \
  && ! grep -q 'till::STATE::SLOT' "$scratch/dump-till_six" \
  && (for name in till_one till_two till_three till_four; do
    grep -qE "^kept: thread local till::STATE::SLOT, 72 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word\$" "$scratch/items-$name" \
      || exit 1
  done) \
  && ! grep -q 'till::STATE::SLOT' "$scratch/items-till_five" \
  && grep -qE '^thread local till::STATE::SLOT at [0-9]+, 72 bytes: 00( 00){71}$' "$scratch/dump-till_five" \
  && grep -qE "^kept: thread local till::UPGRADES::SLOT, 72 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word\$" "$scratch/items-till_two" \
  && grep -qE "^kept: thread local till::MOVES::SLOT, 72 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word\$" "$scratch/items-till_four" \
  && [ "$(grep '^kept: drops ' "$scratch/kept-till_four")" = "kept: drops till::UPGRADES::SLOT" ] \
  && ! grep -q 'till::UPGRADES::SLOT' "$scratch/items-till_four" \
  && (for name in till_one till_two till_three till_four till_five till_six; do
    grep -qE '^kept: static till::TALLY, 64 bytes, aligned to 8, slot [0-9]+ at [0-9]+: 00( 00){63}$' "$scratch/items-$name" \
      && grep -qE '^thread local till::CALLS::SLOT at [0-9]+, 72 bytes: 00( 00){71}$' "$scratch/dump-$name" \
      && ! grep -q 'till::CALLS::SLOT' "$scratch/items-$name" || exit 1
  done); then
  echo "ok dump (what the command's word keeps)"
else
  echo "FAILED dump (what the command's word keeps): $(grep -h -e 'counter::COUNT' -e 'till::' "$scratch"/items-counter_keep "$scratch"/items-till_* | cut -c 1-100 | tr '\n' '|')"
  failed=1
fi
# The type of a kept thread local of `access::thread_local!` is the library's `ThreadLocal` of the value's type,
# and its lines have the value's types: the state's struct, its `Vec`, its two maps, each with the block that has
# the map's pointer, and the boxed slice that is one map's key, with the `Slots` that have its pointer. Versions
# one, two and four have the state with one fingerprint. Three, whose amounts are `u32`, has another: the block of
# its map of amounts names `U32`. `TALLY` has one fingerprint in all six. Six, whose state is a static in a cell,
# has the state's struct in the lines of `till::STATE`, under another fingerprint than the thread local's. The
# plain path has the lines of the default path.
till_types() {
  awk '/^kept: type of / { on = index($4, "till::") == 1 } /^kept: (static|thread local) / { on = 0 }
    on && /^kept: (type of |  t[0-9]+ = )/'
}
plain=$("$tool" dump-canister-plain $(kept_words till_one) $(kept_mir_of "$(kept_crate till_one)") 2> /dev/null | till_types)
if [ -n "$(print_of till_one till::STATE::SLOT)" ] \
  && [ "$(print_of till_one till::STATE::SLOT)" = "$(print_of till_two till::STATE::SLOT)" ] \
  && [ "$(print_of till_one till::STATE::SLOT)" = "$(print_of till_four till::STATE::SLOT)" ] \
  && [ -n "$(print_of till_three till::STATE::SLOT)" ] \
  && [ "$(print_of till_one till::STATE::SLOT)" != "$(print_of till_three till::STATE::SLOT)" ] \
  && [ -z "$(print_of till_five till::STATE::SLOT)" ] \
  && [ -n "$(print_of till_one till::TALLY)" ] \
  && (for name in till_two till_three till_four till_five till_six; do
    [ "$(print_of till_one till::TALLY)" = "$(print_of "$name" till::TALLY)" ] || exit 1
  done) \
  && [ "$(type_of till_one till::STATE::SLOT | sed -n 1p)" = 't0 = os::thread_local::ThreadLocal<t1>, 72 bytes, aligned to 8: (t28 at 0)' ] \
  && [ "$(type_of till_one till::STATE::SLOT | sed -n 4p)" = 't3 = till::Till, 144 bytes, aligned to 8: (t4 at 0, t7 at 24, t17 at 80, U64 at 136)' ] \
  && [ "$(type_of till_one till::STATE::SLOT | sed -n 14p)" = 't13 = std::collections::btree_map::block::Block<t8, U64>, 8 bytes, aligned to 8: (NonNull at 0)' ] \
  && [ "$(type_of till_three till::STATE::SLOT | sed -n 14p)" = 't13 = std::collections::btree_map::block::Block<t8, U32>, 8 bytes, aligned to 8: (NonNull at 0)' ] \
  && [ "$(type_of till_one till::STATE::SLOT | sed -n 19,20p)" = 't18 = alloc::boxed::slice::BoxSlice<U8>, 16 bytes, aligned to 8: (t19 at 0)
t19 = alloc::vec::block::Slots<U8>, 16 bytes, aligned to 8: (NonNull at 0, U64 at 8)' ] \
  && [ "$(type_of till_one till::STATE::SLOT | sed -n 31p)" = 't30 = os::thread_local::Node, 32 bytes, aligned to 8: (RawPointer at 0, RawPointer at 8, RawPointer at 16, U64 at 24)' ] \
  && [ "$(type_of till_one till::STATE::SLOT | grep -c '')" = 34 ] \
  && [ -n "$(print_of till_six till::STATE)" ] && [ "$(print_of till_six till::STATE)" != "$(print_of till_one till::STATE::SLOT)" ] \
  && [ "$(type_of till_six till::STATE | sed -n 1p)" = 't0 = ic0::State<t1>, 16 bytes, aligned to 8: (t28 at 0)' ] \
  && [ "$(type_of till_six till::STATE | sed -n 4p)" = 't3 = till::Till, 144 bytes, aligned to 8: (t4 at 0, t7 at 24, t17 at 80, U64 at 136)' ] \
  && [ "$(grep -c '^kept: type of ' <<< "$plain")" = 2 ] && [ "$plain" = "$(till_types < "$scratch/kept-till_one")" ]; then
  echo "ok dump (till, the type of a kept thread local and its versions)"
else
  echo "FAILED dump (till, the type of a kept thread local and its versions): $(grep -h '^kept: type of till::' "$scratch"/kept-till_* | sed 's/kept: type of till:://; s/, fingerprint / /' | tr '\n' '|')"
  failed=1
fi
# The ledger (`ledger_core/NOTES.md`). Its modules keep the entry file's one static of state, `icrc1_ledger::STATE`,
# by the command's word, and nothing else of the ledger's crates; version two keeps it with the same type. The build
# without the word has it in the module area, and so has the one that drops it, which names the drop, as the
# counter's module with that word does. The fingerprint is that of the type in the memory of an installed
# ledger. Another one, by a field of the token or of the core's ledger, by the library's maps or by the compiler's
# layout, makes every later module refuse that memory, so it is written here and changes only with intent.
ledger_print=749f32155ac3b8e3
if grep -qE "^kept: static icrc1_ledger::STATE, 312 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){311}\$" "$scratch/items-icrc1_ledger" \
  && [ "$(grep -c "$word" "$scratch/items-icrc1_ledger")" = 1 ] \
  && [ "$(grep -c -e 'icrc1_ledger::' -e 'ledger_canister::' -e 'ledger_shell::' -e 'ledger_core::' "$scratch/items-icrc1_ledger")" = 1 ] \
  && [ "$(print_of icrc1_ledger icrc1_ledger::STATE)" = "$ledger_print" ] \
  && [ "$(print_of icrc1_ledger_two icrc1_ledger::STATE)" = "$ledger_print" ] \
  && [ "$(type_of icrc1_ledger icrc1_ledger::STATE)" = "$(type_of icrc1_ledger_two icrc1_ledger::STATE)" ] \
  && [ "$(type_of icrc1_ledger icrc1_ledger::STATE | sed -n 1,3p)" = 't0 = ic0::State<t1>, 312 bytes, aligned to 8: (t31 at 0)
t1 = core::option::Option<t2>, 304 bytes, aligned to 8, tag of 8 bytes at 0: 0 () | other (t2 at 0)
t2 = ledger_shell::Token, 304 bytes, aligned to 8: (t3 at 0, t3 at 24, U64 at 48, t3 at 56, t6 at 80, t7 at 104)' ] \
  && [ "$("$tool" dump-canister-plain $(kept_words icrc1_ledger) $(kept_mir_of "$(kept_crate icrc1_ledger)") 2> /dev/null \
    | sed -n 's/^kept: type of icrc1_ledger::STATE, fingerprint //p')" = "$ledger_print" ] \
  && ! grep -q 'icrc1_ledger::STATE' "$scratch/kept-icrc1_ledger_wordless" \
  && grep -qE '^static icrc1_ledger::STATE at [0-9]+, 312 bytes: 00( 00){311}$' "$scratch/dump-icrc1_ledger_wordless" \
  && [ "$(grep 'icrc1_ledger::STATE' "$scratch/kept-icrc1_ledger_drops")" = "kept: drops icrc1_ledger::STATE" ] \
  && grep -qE '^static icrc1_ledger::STATE at [0-9]+, 312 bytes: 00( 00){311}$' "$scratch/dump-icrc1_ledger_drops" \
  && [ "$(grep '^kept: drops ' "$scratch/kept-counter_drops_ledger")" = "kept: drops icrc1_ledger::STATE" ]; then
  echo "ok dump (the ledger's state, kept by the command's word)"
else
  echo "FAILED dump (the ledger's state, kept by the command's word): $(grep -h -e 'icrc1_ledger::STATE' "$scratch"/kept-icrc1_ledger "$scratch"/kept-icrc1_ledger_two "$scratch"/kept-icrc1_ledger_wordless "$scratch"/kept-icrc1_ledger_drops "$scratch"/kept-counter_drops_ledger | cut -c 1-110 | tr '\n' '|')"
  failed=1
fi
# Version three of the ledger keeps one more static, the count, by the command's word too, and the state with the
# type that it has in the ledger's module: the two lines with the word are these two. The ledger's module that
# drops the count names the drop, and keeps the state with that type.
count_print=f5a9be2c602ca97f
if grep -qE "^kept: static icrc1_ledger::TRANSFERS, 16 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){15}\$" "$scratch/items-icrc1_ledger_three" \
  && grep -qE "^kept: static icrc1_ledger::STATE, 312 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){311}\$" "$scratch/items-icrc1_ledger_three" \
  && [ "$(grep -c "$word" "$scratch/items-icrc1_ledger_three")" = 2 ] \
  && [ "$(print_of icrc1_ledger_three icrc1_ledger::TRANSFERS)" = "$count_print" ] \
  && [ "$(type_of icrc1_ledger_three icrc1_ledger::TRANSFERS | sed -n 1p)" = 't0 = ic0::State<U64>, 16 bytes, aligned to 8: (t1 at 0)' ] \
  && [ "$(print_of icrc1_ledger_three icrc1_ledger::STATE)" = "$ledger_print" ] \
  && [ "$(type_of icrc1_ledger_three icrc1_ledger::STATE)" = "$(type_of icrc1_ledger icrc1_ledger::STATE)" ] \
  && [ "$("$tool" dump-canister-plain $(kept_words icrc1_ledger_three) $(kept_mir_of "$(kept_crate icrc1_ledger_three)") 2> /dev/null \
    | sed -n 's/^kept: type of icrc1_ledger::TRANSFERS, fingerprint //p')" = "$count_print" ] \
  && ! grep -q 'icrc1_ledger::TRANSFERS' "$scratch/kept-icrc1_ledger" \
  && [ "$(grep '^kept: drops ' "$scratch/kept-icrc1_ledger_drops_count")" = "kept: drops icrc1_ledger::TRANSFERS" ] \
  && [ "$(grep -c "$word" "$scratch/items-icrc1_ledger_drops_count")" = 1 ] \
  && [ "$(print_of icrc1_ledger_drops_count icrc1_ledger::STATE)" = "$ledger_print" ]; then
  echo "ok dump (version three's count, kept by the command's word)"
else
  echo "FAILED dump (version three's count, kept by the command's word): $(grep -h -e 'icrc1_ledger::TRANSFERS' -e '^kept: drops ' "$scratch"/kept-icrc1_ledger_three "$scratch"/kept-icrc1_ledger_drops_count | cut -c 1-110 | tr '\n' '|')"
  failed=1
fi
# Version four of the ledger, whose count is under the proofs, keeps the same two statics by the command's word,
# each with the type that it has in version three's module, and nothing else of the ledger's crates, of which it
# has one more, `ledger_count`. So each of the two modules takes the other's memory.
if grep -qE "^kept: static icrc1_ledger::TRANSFERS, 16 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){15}\$" "$scratch/items-icrc1_ledger_four" \
  && grep -qE "^kept: static icrc1_ledger::STATE, 312 bytes, aligned to 8, slot [0-9]+ at [0-9]+$word: 00( 00){311}\$" "$scratch/items-icrc1_ledger_four" \
  && [ "$(grep -c "$word" "$scratch/items-icrc1_ledger_four")" = 2 ] \
  && [ "$(grep -c -e 'icrc1_ledger::' -e 'ledger_count::' -e 'ledger_canister::' -e 'ledger_shell::' -e 'ledger_core::' "$scratch/items-icrc1_ledger_four")" = 2 ] \
  && [ "$(print_of icrc1_ledger_four icrc1_ledger::TRANSFERS)" = "$count_print" ] \
  && [ "$(type_of icrc1_ledger_four icrc1_ledger::TRANSFERS)" = "$(type_of icrc1_ledger_three icrc1_ledger::TRANSFERS)" ] \
  && [ "$(print_of icrc1_ledger_four icrc1_ledger::STATE)" = "$ledger_print" ] \
  && [ "$(type_of icrc1_ledger_four icrc1_ledger::STATE)" = "$(type_of icrc1_ledger icrc1_ledger::STATE)" ] \
  && [ "$("$tool" dump-canister-plain $(kept_words icrc1_ledger_four) $(kept_mir_of "$(kept_crate icrc1_ledger_four)") 2> /dev/null \
    | sed -n 's/^kept: type of icrc1_ledger::TRANSFERS, fingerprint //p')" = "$count_print" ]; then
  echo "ok dump (version four's count and state, kept as version three's)"
else
  echo "FAILED dump (version four's count and state, kept as version three's): $(grep -h -e 'icrc1_ledger::TRANSFERS' -e 'icrc1_ledger::STATE' "$scratch"/kept-icrc1_ledger_four | cut -c 1-110 | tr '\n' '|')"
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
# The same for `--keep`, and `--keep` without `--kept` before it is taken for a file as `--drop` is.
if (cd "$scratch" && "$OLDPWD/$tool" canister --kept --keep third.wasm $(for path in $mir; do basename "$path"; done)) \
  > /dev/null 2> "$scratch/errors"; then
  echo "FAILED words (--keep without a name): the tool took it"
  failed=1
elif grep -qx 'error: --keep third.wasm: not the name of a static, which is as the dump prints it' "$scratch/errors" \
  && [ ! -e "$scratch/third.wasm" ] && [ "$(cat "$scratch"/*.rtm | sha256sum)" = "$before" ]; then
  echo "ok words (--keep without a name)"
else
  echo "FAILED words (--keep without a name): $(head -n 1 "$scratch/errors")"
  failed=1
fi
if "$tool" canister --keep counter::COUNT "$scratch/first.wasm" $mir > /dev/null 2> "$scratch/errors"; then
  echo "FAILED words (--keep without --kept): the tool took it"
  failed=1
elif grep -q "^error: can't read counter::COUNT" "$scratch/errors"; then
  echo "ok words (--keep without --kept)"
else
  echo "FAILED words (--keep without --kept): $(head -n 1 "$scratch/errors")"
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

# Step 7 of the upgrades: stable memory. Its four imports are the last rows of the table of the system API, so a
# module that calls them has them after its other imports, in the table's order, and only those that it calls: all
# four in vault_one, which writes and reads a save, after `time`, the row before them, which it calls too; and three
# in vault_three, which looks whether there is a save and makes one none, and never grows stable memory. No other
# canister's module has one, on either path.
imports_of() {
  wasm-tools print "$1" 2> /dev/null | sed -n 's/^ *(import "ic0" "\([a-z0-9_]*\)".*/\1/p' | tr '\n' ' '
}
calls="trap msg_arg_data_size msg_arg_data_copy msg_reply_data_append msg_reply "
for build in default plain; do
  others=""
  for name in "${canisters[@]}" "${kept[@]}"; do
    case $name in
      vault_*) ;;
      *) grep -q stable64 <<< "$(imports_of "$scratch/$build/$name.wasm")" && others="$others $name" ;;
    esac
  done
  if [ "$(imports_of "$scratch/$build/vault_one.wasm")" \
    = "${calls}performance_counter time stable64_size stable64_grow stable64_write stable64_read " ] \
    && [ "$(imports_of "$scratch/$build/vault_three.wasm")" = "${calls}stable64_size stable64_write stable64_read " ] \
    && [ -z "$others" ]; then
    echo "ok imports (stable memory, $build)"
  else
    echo "FAILED imports (stable memory, $build): vault_one has $(imports_of "$scratch/$build/vault_one.wasm"), vault_three $(imports_of "$scratch/$build/vault_three.wasm"); others with one:$others"
    failed=1
  fi
done
# The word `--restores`: the dump of vault_five says of the guard that it calls the canister's own
# `canister_post_upgrade` in a new memory too, and the dump of vault_three, without the word, does not. The word may
# come before the names or after them: the module has the same bytes.
guard_of() {
  grep '^  export canister_post_upgrade = ' "$scratch/dump-$1"
}
if grep -qE '^  export canister_post_upgrade = fn [0-9]+, the guard of a kept module, which calls fn [0-9]+ vault::post_upgrade, on a new memory too$' \
  <<< "$(guard_of vault_five)" \
  && grep -qE '^  export canister_post_upgrade = fn [0-9]+, the guard of a kept module, which calls fn [0-9]+ vault::post_upgrade$' \
    <<< "$(guard_of vault_three)"; then
  echo "ok dump (vault, the guard and --restores)"
else
  echo "FAILED dump (vault, the guard and --restores): $(guard_of vault_five)|$(guard_of vault_three)"
  failed=1
fi
mir=$(kept_mir_of "$(kept_crate vault_five)")
if [ -n "$mir" ] && "$tool" canister --kept --restores --keep vault::STATE "$scratch/first.wasm" $mir \
  && cmp -s "$scratch/first.wasm" "$scratch/default/vault_five.wasm" \
  && "$tool" canister-plain --kept --restores --keep vault::STATE "$scratch/first.wasm" $mir \
  && cmp -s "$scratch/first.wasm" "$scratch/plain/vault_five.wasm" \
  && "$tool" canister --kept --keep vault::STATE "$scratch/first.wasm" $mir \
  && ! cmp -s "$scratch/first.wasm" "$scratch/default/vault_five.wasm"; then
  echo "ok words (vault_five, --restores before the names)"
else
  echo "FAILED words (vault_five, --restores before the names): not the built module's bytes, or the same bytes without the word"
  failed=1
fi

# The plain path, before and after wasm-opt.
run_build plain "plain"
run_build plain-opt "plain, wasm-opt"

# A case that takes any reply prints it: the release build's are the plain path's, but for `cost`'s count and the
# memory sizes, which take in the size of the code.
if diff <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-plain") \
  <(grep -v -e ' cost ' -e ': memory ' "$scratch/cases-release") > "$scratch/diff"; then
  echo "ok same replies (release, plain)"
else
  echo "FAILED same replies (release, plain): $(head -n 4 "$scratch/diff" | tr '\n' '|')"
  failed=1
fi

# Across wasm-opt and across the two paths (upgrades 8). What a kept module finds in the memory does not go by the
# build of the module that left it: a module after wasm-opt takes the memory of one without it, of the same version
# or of another, and so does a module of one path the memory of a module of the other. In each of the four runs
# above the two modules of an upgrade are of one build. Here a folder has every module twice, as NAME__ONE and
# NAME__OTHER for the two kinds, and the cases are played with every upgrade to the kind that the canister does not
# run; every install is of one kind, ONE in the first run and OTHER in the second. A `status` case asks for the
# kind that is installed: the hash that the system gives then says which of the two files the upgrade took.
#
# The kinds are raw and opt, without wasm-opt and after it, or default and plain, the two paths.
kind_words() {
  case $1 in
    raw) echo "without wasm-opt" ;;
    opt) echo "after wasm-opt" ;;
    default) echo "the default path" ;;
    plain) echo "the plain path" ;;
  esac
}
# The four pairs of folders, as the arguments of the function that is named: first `cross`, which makes the folder
# and the cases of a pair's two runs, and after the plays `crossed`, which prints what they gave.
crossings() {
  "$1" default release "default path" raw opt
  "$1" plain plain-opt "plain path" raw opt
  "$1" default plain "without wasm-opt" default plain same
  "$1" release plain-opt "after wasm-opt" default plain same
}
# FOLDER_ONE FOLDER_OTHER WHAT ONE OTHER [same]: the cases on the modules of the two folders, which are of the
# kinds ONE and OTHER; WHAT says what both are. A line for each of the two runs, and before it the runner's line
# for each case that failed. The count of a line is of the upgrades with `keep` that are taken where both modules,
# the one that goes and the one that comes, have other bytes in the other kind: a run without one fails. A module
# with the same bytes in both kinds fails the check too, unless the last word is `same`: wasm-opt changes every
# module, but the hand-written modules are the same files on both paths, and a small module can come out of wasm-opt
# the same on both, as `hello` does.
crossed_runs=()
cross() {
  local one=$4 other=$5 name first alike=""
  local both=$scratch/crossed/$1-$2
  mkdir -p "$both"
  for name in "${handwritten[@]}" "${canisters[@]}" "${kept[@]}"; do
    cmp -s "$scratch/$1/$name.wasm" "$scratch/$2/$name.wasm" && alike="$alike $name"
    ln "$scratch/$1/$name.wasm" "$both/${name}__$one.wasm" 2> /dev/null
    ln "$scratch/$2/$name.wasm" "$both/${name}__$other.wasm" 2> /dev/null
  done
  echo "$alike" > "$both-alike"
  for first in $one $other; do
    crossed_runs+=("$1-$2-$first")
    awk -v first=$first -v one=$one -v other=$other -v same="$alike" -v count="$both-$first-count" '
      BEGIN {
        n = split(same, names, " ")
        for (i = 1; i <= n; i++) alike[names[i]] = 1
      }
      $1 == "install" {
        kind[$2] = first
        module[$2] = $3
        sub(/^install[ \t]+[^ \t]+[ \t]+[^ \t]+/, "&__" first)
      }
      $1 == "upgrade" {
        from = kind[$2]
        to = from == one ? other : one
        keep = 0
        refused = 0
        for (i = 5; i <= NF && !refused; i++) {
          if ($i == "refused") refused = 1
          else if ($i == "keep") keep = 1
        }
        if (!refused) {
          if (keep && to != from && !(module[$2] in alike) && !($3 in alike)) taken++
          kind[$2] = to
          module[$2] = $3
        }
        sub(/^upgrade[ \t]+[^ \t]+[ \t]+[^ \t]+/, "&__" to)
      }
      $1 == "status" && $3 == "module" {
        sub(/^status[ \t]+[^ \t]+[ \t]+module[ \t]+[^ \t]+/, "&__" kind[$2])
      }
      { print }
      END { print taken + 0 > count }
    ' "$here/cases.txt" > "$both-$first-cases"
  done
}
play_crossed() {
  local run=$scratch/crossed/$1
  "$CARGO_TARGET_DIR/release/runner" "$run-cases" "${run%-*}" > "$run-out"
  echo $? > "$run-status"
}
crossed() {
  local what=$3 one=$4 other=$5 may=${6:-} name first mark run taken passed
  if [ "$may" != same ]; then
    for name in $(cat "$scratch/crossed/$1-$2-alike"); do
      echo "FAILED crossed ($name, $what): the same bytes $(kind_words $one) and $(kind_words $other)"
      failed=1
    done
  fi
  for first in $one $other; do
    mark="$what, first $(kind_words $first)"
    run=$scratch/crossed/$1-$2-$first
    taken=$(cat "$run-count")
    passed=$(grep -c '^ok ' "$run-out")
    if [ "$(cat "$run-status")" = 0 ] && ! grep -qv '^ok ' "$run-out" && [ "$taken" -gt 0 ]; then
      echo "ok crossed ($mark): $passed cases, $taken upgrades with keep to the other kind"
    else
      grep -v '^ok ' "$run-out" | sed "s/\$/ (crossed, $mark)/"
      echo "FAILED crossed ($mark): $passed cases passed; $taken upgrades with keep are to the other kind"
      failed=1
    fi
  done
}
crossings cross
several "$plays" play_crossed "${crossed_runs[@]}"
crossings crossed

exit $failed
