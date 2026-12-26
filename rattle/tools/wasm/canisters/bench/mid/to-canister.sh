#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# to-canister.sh IN OUT: gives a module of the other backend the names that the Internet Computer asks for, and
# changes nothing else. That backend imports every host function from the module `env` under its link name and
# exports a function under its symbol; `mir_to_wasm canister` does the same two renamings itself (docs/canisters.md):
#
#   (import "env" "ic0_NAME")         becomes  (import "ic0" "NAME")
#   (export "canister_query_NAME")    becomes  (export "canister_query NAME")
#   (export "canister_update_NAME")   becomes  (export "canister_update NAME")
#
# The module goes through `wasm-tools print` and `wasm-tools parse`, so its sections are written anew; the functions'
# instructions stay as they are. It needs `wasm-tools` on the `PATH`.

set -euo pipefail

wasm-tools print "$1" \
  | sed -E \
    -e 's/\(import "env" "ic0_([A-Za-z0-9_]+)"/(import "ic0" "\1"/' \
    -e 's/\(export "canister_(query|update)_([^"]+)"/(export "canister_\1 \2"/' \
  | wasm-tools parse -o "$2"
wasm-tools validate "$2"
