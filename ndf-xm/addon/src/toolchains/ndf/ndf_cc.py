#!/usr/bin/env python3
"""Two-stage C/C++ compiler front end for esp-ndf (the old make/project.mk recipes).

Compiling one .c/.cpp file is done in two steps, exactly as make did:

    <gcc> <flags> -MMD -MF <dep> [-MT <obj>] -S <src> -o <tmp.s>
    <fix up the assembly: "wsr <count>, lbeg" before every LOOP opcode>
    <gcc> <flags> -c <tmp.s> -o <obj>

The ESP32-S3 runs a re-entered zero-overhead loop at reduced speed while LBEG
still points at it (components/arch/xtensa/, make/project.mk), so every LOOP
gets its loop register written first on another register.  The second pass is
what produces the object file; the first pass only exists to be modified.

Everything else (--version, -E, -S, -M., .S inputs, linking, probes) is passed
straight through to the real compiler.  The real compiler is

    $NDF_XTENSA_BIN/$NDF_GCC_PREFIX{gcc,g++}         (set by the toolchain)
    $NDF_XTENSA/bin/...                              (--xtensa / env NDF_XTENSA)
    $HOME/.espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf/bin

$NDF_GCC_PREFIX is the prefix of the cross compiler the esp-ndf package
exports (xtensa-esp32s3-elf- when it is not set).
"""
import os
import re
import subprocess
import sys
import tempfile

DEFAULT_ROOT = os.path.expanduser(
    "~/.espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf")

# the exact sed expression from make/project.mk:
#   s/^([[:space:]]+)(loop|loopnez|loopgtz)([[:space:]]+)(a[0-9]+),/\1wsr\t\4, lbeg\n\1\2\3\4,/
LOOP_RE = re.compile(r"^([ \t]+)(loop|loopnez|loopgtz)([ \t]+)(a[0-9]+),")

# options that take their value as the following argument
TWO_ARG = {
    "-o", "-MF", "-MT", "-MQ", "-include", "-imacros", "-isystem", "-iquote",
    "-idirafter", "-iprefix", "-iwithprefix", "-iwithprefixbefore", "-I", "-D",
    "-U", "-L", "-T", "-B", "-x", "-e", "-aux-info", "-dumpbase", "-dumpdir",
    "--param", "-Xlinker", "-Xassembler", "-Xpreprocessor", "-Xclang",
    "-arch", "-target", "-MF", "-MJ",
}

# dependency-file flags copied from the xmake command line: the first stage
# keeps them (that is the whole point), the second stage must not see them
DEP_FLAGS = {"-MMD", "-MD", "-MP", "-MG", "-M"}


def real_cc():
    """The compiler behind the front end."""
    prefix = os.environ.get("NDF_GCC_PREFIX") or "xtensa-esp32s3-elf-"
    name = prefix + ("g++" if os.path.basename(sys.argv[0]).endswith("g++") else "gcc")
    bindir = os.environ.get("NDF_XTENSA_BIN")
    if not bindir:
        root = os.environ.get("NDF_XTENSA") or DEFAULT_ROOT
        bindir = os.path.join(root, "bin")
    return os.path.join(bindir, name)


def split_args(args):
    """-> (pairs, inputs): option/value pairs and plain input files, in order."""
    pairs = []
    inputs = []
    i = 0
    while i < len(args):
        arg = args[i]
        if arg in TWO_ARG:
            pairs.append((arg, args[i + 1] if i + 1 < len(args) else None))
            i += 2
            continue
        if arg.startswith("-"):
            pairs.append((arg, None))
            i += 1
            continue
        inputs.append(arg)
        i += 1
    return pairs, inputs


def flatten(pairs):
    out = []
    for flag, value in pairs:
        out.append(flag)
        if value is not None:
            out.append(value)
    return out


def loop_fix(text):
    out = []
    for line in text.splitlines(True):
        m = LOOP_RE.match(line)
        if m:
            out.append("%swsr\t%s, lbeg\n" % (m.group(1), m.group(4)))
            out.append("%s%s%s%s," % (m.group(1), m.group(2), m.group(3), m.group(4)))
            out.append(line[m.end():])
        else:
            out.append(line)
    return "".join(out)


def is_compile(pairs, inputs):
    """One .c/.cpp input, -c, and no other mode flag: this is a compile."""
    if len(inputs) != 1:
        return False
    if not inputs[0].endswith((".c", ".cpp", ".cc", ".cxx")):
        return False
    for flag, _ in pairs:
        if flag in ("-E", "-S", "-M", "-MM", "-fsyntax-only", "--version", "-v", "-V"):
            return False
    return any(flag == "-c" for flag, _ in pairs)


def main():
    args = sys.argv[1:]
    cc = real_cc()
    pairs, inputs = split_args(args)
    if not is_compile(pairs, inputs):
        os.execv(cc, [cc] + args)

    src = inputs[0]
    objfile = None
    depfile = None
    first = []          # flags for the assembly stage (with the dep flags)
    second = []         # flags for the object stage (without them)
    depflags = []       # -MMD / -MP, appended the way make had them
    for flag, value in pairs:
        if flag == "-c":
            continue
        if flag == "-o":
            objfile = value
            continue
        if flag in DEP_FLAGS:
            if flag in ("-MMD", "-MP", "-MG"):
                depflags.append(flag)
            continue
        if flag in ("-MF", "-MT", "-MQ"):
            if flag == "-MF":
                depfile = value
            first.extend([flag, value])
            continue
        first.extend([flag, value] if value is not None else [flag])
        second.extend([flag, value] if value is not None else [flag])
    if not objfile:
        sys.stderr.write("ndf-cc: no -o for %s\n" % src)
        sys.exit(1)

    # the dependency file must name the object, not the temporary .s
    first = first + depflags + ["-MT", objfile]

    asmdir = os.path.dirname(os.path.abspath(objfile))
    fd, tmps = tempfile.mkstemp(suffix=".s", dir=asmdir)
    os.close(fd)
    try:
        # stage 1: source -> assembly (this also writes the dependency file)
        rc = subprocess.call([cc] + first + ["-S", src, "-o", tmps])
        if rc:
            sys.exit(rc)
        with open(tmps, "r", encoding="utf-8", errors="surrogateescape") as f:
            text = f.read()
        # make turned the fix off with the accelerated paths (SOC_LOOPFIX := 0
        # when NO_ACCEL=1): -DNDF_NO_ACCEL on the command line says so here
        fixed = text if "-DNDF_NO_ACCEL" in args else loop_fix(text)
        if fixed != text:
            with open(tmps, "w", encoding="utf-8", errors="surrogateescape") as f:
                f.write(fixed)
        # stage 2: assembly -> object
        rc = subprocess.call([cc] + second + ["-c", tmps, "-o", objfile])
        sys.exit(rc)
    finally:
        try:
            os.unlink(tmps)
        except OSError:
            pass


if __name__ == "__main__":
    main()
