# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""tables.py DIRECTORY: the tables of README.md, from what `../mid/play.sh` left in DIRECTORY.

It is `../mid/tables.py` run twice with this measurement's columns, first the result's and then the further ones:
the same checks of every checksum and digest, and the same exit status.
"""

import importlib.util
import os
import sys

sys.dont_write_bytecode = True
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "mid", "tables.py")
spec = importlib.util.spec_from_file_location("mid_tables", path)
mid = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mid)

RESULT = [
    ("ours", "Rattle"),
    ("theirs", "Rattle, from Mid"),
    ("blood_raw", "Blood as written"),
    ("blood", "Blood after `wasm-opt`"),
    ("blood_wrap_raw", "Blood, wrapping, as written"),
    ("blood_wrap", "Blood, wrapping, after `wasm-opt`"),
]
RESULT_RATIOS = [
    ("blood", "Blood / Rattle"),
    ("blood_wrap", "Blood, wrapping / Rattle"),
]
FURTHER = [
    ("blood", "Blood after `wasm-opt`"),
    ("blood_cmp_raw", "Blood, comparison sort, as written"),
    ("blood_cmp", "Blood, comparison sort, after `wasm-opt`"),
    ("blood_nosimd_raw", "Blood, no vectors, as written"),
    ("blood_nosimd", "Blood, no vectors, after `wasm-opt`"),
]

if __name__ == "__main__":
    mid.COLUMNS, mid.RATIOS = RESULT, RESULT_RATIOS
    status = mid.main(sys.argv[1])
    mid.COLUMNS, mid.RATIOS = FURTHER, []
    sys.exit(mid.main(sys.argv[1]) or status)
