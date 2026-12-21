# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""Rules that turn a program's or a canister's MIR into a WebAssembly module."""

load("//bazel:rules.bzl", "CrateInfo")

def _crate_name(program):
    """The crate of a program target: a crate's helper targets, such as `gcd.baseline`, add a dot and a suffix."""
    return program.label.name.partition(".")[0]

def _wasm_module_impl(ctx):
    mir = ctx.attr.program[CrateInfo].mir.to_list()
    out = ctx.actions.declare_file(ctx.label.name + ".wasm")
    arguments = ctx.actions.args()
    arguments.add("compile-o3" if ctx.attr.optimized else "compile")
    arguments.add(_crate_name(ctx.attr.program))
    arguments.add(out)
    arguments.add_all(mir)
    ctx.actions.run(
        executable = ctx.executable._tool,
        arguments = [arguments],
        inputs = mir,
        outputs = [out],
        mnemonic = "MirToWasm",
        progress_message = "Writing the WebAssembly module of %s" % ctx.attr.program.label,
    )
    return [DefaultInfo(files = depset([out]))]

wasm_module = rule(
    doc = "The WebAssembly module of a program, which exports its `main` as `main`.",
    implementation = _wasm_module_impl,
    attrs = {
        "optimized": attr.bool(doc = "Whether the tool runs the compiler's MIR optimizer first: `compile-o3`."),
        "program": attr.label(providers = [CrateInfo], mandatory = True),
        "_tool": attr.label(default = "//tools/wasm:mir_to_wasm", executable = True, cfg = "exec"),
    },
)

def _canister_module_impl(ctx):
    mir = ctx.attr.canister[CrateInfo].mir.to_list()
    out = ctx.actions.declare_file(ctx.label.name + ".wasm")
    arguments = ctx.actions.args()
    arguments.add("canister-o3" if ctx.attr.optimized else "canister")
    arguments.add(out)
    arguments.add_all(mir)
    ctx.actions.run(
        executable = ctx.executable._tool,
        arguments = [arguments],
        inputs = mir,
        outputs = [out],
        mnemonic = "MirToWasm",
        progress_message = "Writing the WebAssembly module of the canister %s" % ctx.attr.canister.label,
    )
    return [DefaultInfo(files = depset([out]))]

canister_module = rule(
    doc = "The WebAssembly module of a canister: a library crate whose `extern \"C\"` exports are its methods.",
    implementation = _canister_module_impl,
    attrs = {
        "canister": attr.label(providers = [CrateInfo], mandatory = True),
        "optimized": attr.bool(doc = "Whether the tool runs the compiler's MIR optimizer first: `canister-o3`."),
        "_tool": attr.label(default = "//tools/wasm:mir_to_wasm", executable = True, cfg = "exec"),
    },
)

def _refusal_script(ctx, mir, words):
    """The test script: the tool fails, writes nothing, and says the error as one whole line."""
    words = [ctx.executable._tool.short_path] + words + [file.short_path for file in mir]
    text = """#!/bin/sh
{command} 2> $TEST_TMPDIR/errors
status=$?
cat $TEST_TMPDIR/errors
[ $status != 0 ] && [ ! -e $TEST_TMPDIR/out.wasm ] && grep -qxF '{error}' $TEST_TMPDIR/errors
""".format(command = " ".join(words), error = ctx.attr.error.replace("'", "'\\''"))
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(script, text, is_executable = True)
    return [DefaultInfo(executable = script, runfiles = ctx.runfiles([ctx.executable._tool] + mir))]

def _wasm_refusal_test_impl(ctx):
    mir = ctx.attr.program[CrateInfo].mir.to_list()
    return _refusal_script(ctx, mir, ["compile", _crate_name(ctx.attr.program), "$TEST_TMPDIR/out.wasm"])

_wasm_refusal_test = rule(
    implementation = _wasm_refusal_test_impl,
    attrs = {
        "error": attr.string(doc = "Text that the tool's errors have to contain.", mandatory = True),
        "program": attr.label(providers = [CrateInfo], mandatory = True),
        "_tool": attr.label(default = "//tools/wasm:mir_to_wasm", executable = True, cfg = "target"),
    },
    test = True,
)

def wasm_refusal_test(name, program, error, **kwargs):
    """Checks that `mir_to_wasm compile` refuses the program, writes nothing, and says `error` as one whole line."""
    _wasm_refusal_test(name = name, program = program, error = error, **dict({"size": "small"}, **kwargs))

def _canister_refusal_test_impl(ctx):
    mir = ctx.attr.canister[CrateInfo].mir.to_list()
    command = "canister-o3" if ctx.attr.optimized else "canister"
    return _refusal_script(ctx, mir, [command, "$TEST_TMPDIR/out.wasm"])

_canister_refusal_test = rule(
    implementation = _canister_refusal_test_impl,
    attrs = {
        "canister": attr.label(providers = [CrateInfo], mandatory = True),
        "error": attr.string(doc = "Text that the tool's errors have to contain.", mandatory = True),
        "optimized": attr.bool(doc = "Whether the command is `canister-o3`."),
        "_tool": attr.label(default = "//tools/wasm:mir_to_wasm", executable = True, cfg = "target"),
    },
    test = True,
)

def canister_refusal_test(name, canister, error, **kwargs):
    """Checks that `mir_to_wasm canister`, or `canister-o3` with `optimized = True`, refuses the crate, writes nothing,
    and says `error` as one whole line."""
    _canister_refusal_test(name = name, canister = canister, error = error, **dict({"size": "small"}, **kwargs))

def _crate_mir_impl(ctx):
    return [DefaultInfo(files = ctx.attr.crate[CrateInfo].mir)]

crate_mir = rule(
    doc = "The MIR files of a crate and of the crates below it, for running the tool by hand or from a script.",
    implementation = _crate_mir_impl,
    attrs = {"crate": attr.label(providers = [CrateInfo], mandatory = True)},
)
