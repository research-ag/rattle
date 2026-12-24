# `canister_post_upgrade`

The tool now exports a function named `canister_post_upgrade` under that name, as it does `canister_init`.

## What changed

- `export_name` in `src/canister.rt` takes `canister_post_upgrade`. The rules are the ones for every entry point:
  no parameters, a result of `()`, and no two entry points with one export name. `canister_pre_upgrade`, and every
  other `canister_` name that isn't an update or a query, is still refused.
- The runner (`canisters/runner`) has `upgrade ID MODULE ARGUMENT`, which passes when PocketIC accepts the upgrade,
  and `upgrade ID MODULE ARGUMENT refused TEXT`, which passes when PocketIC refuses it with a message that contains
  `TEXT`. Before, there was no `upgrade` case on this branch, so a refused upgrade couldn't be expected.

## What `canister_init` has that `canister_post_upgrade` needs

Nothing beyond its export. The tool treats `canister_init` as one more entry point: the walk starts from it, it is
exported, and that is all. It has no prologue that the others lack, and the tool adds no start function. What a
function finds when it runs first in a fresh memory comes from the module itself: the stack pointer's global and
the heap's start are globals with their initial values, statics are data segments, and the page runtime's state is
a static. After an upgrade, the system makes a new instance of the new module, so `canister_post_upgrade` starts
from those same initial values, as `canister_init` does after an install. The canister keeps nothing across an
upgrade, as the backend has no stable memory.

## Tests

- `upgrade_trap.rt`: its `canister_post_upgrade` traps. The case installs it, sets its value to 7, upgrades it to
  the same module, which is refused with the trap's message, and reads 7 back; a later update still works.
- `upgrade_mark.rt`: its `canister_post_upgrade` sets the value to 42. The case sets it to 7, upgrades, and reads 42:
  the function ran, in a fresh memory.
- `refuses_entry` is as it was, and `refuses_pre_upgrade` is new: a crate that exports `canister_pre_upgrade` is
  refused with the same error, on both paths.
- Both new canisters are in `check.sh`, on every path.

## Same bytes

Every module that `bazel build //tools/wasm/...` built before this change was built again after it: 247 modules,
all the same bytes.

## Checks at the tip

`bazel test //tools/wasm/...` 307 pass, `tests/check.sh` 392 ok, `canisters/check.sh` 980 ok.
