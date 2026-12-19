#!/usr/bin/env bash
#
# addon/tests/run.sh -- the esp-ndf addon suite.
#
# For every line of tests/projects.tsv ("<name><TAB><app path in the SDK>"):
#
#   1. rebuild the in-tree oracle from scratch:  (cd "$SDK/$path" && rm -rf build && xmake -j8)
#   2. copy tests/projects/<name> to a temporary directory outside the SDK,
#      configure it with `xmake f --board=devkit -c` and build it with
#      `xmake -j8`.  The SDK and the toolchain come from the esp-ndf xmake
#      package, so no NDF_SDK_DIR is needed; this script only hands the
#      package the dev variables: NDF_ADDON_DIR (the local package repository
#      of this tree) and NDF_SDK_DEVDIR (install the payload from this tree
#      instead of downloading the release tarball)
#   3. compare app.bin, loader.bin, rtcboot.bin, xip.bin and ota.bin with the
#      oracle; the first difference fails the project and the run
#
# and prints one line per project plus a final "<N> projects, <M> failed".
#
# The suite never touches the board: no flashing, no monitoring, no `make`.
#
# Options:
#   --no-oracle        skip step 1 and compare against the existing in-tree build/
#   --only <pattern>   only the projects whose name matches the shell glob
#                      (quote it: --only 'rf_*')
#   --dry-run          print the commands instead of running them
#   --keep             keep the temporary directory (the build trees and the logs)
#   -j <n>             parallel build jobs (default 8, like the acceptance report)
#   -h, --help         this text
#
# Environment:
#   NDF_SDK_DIR        the SDK tree of the in-tree oracle; defaults to the
#                      sibling esp-ndf-sdk/ directory of this addon checkout.
#                      It is *not* passed to the external builds: set it
#                      yourself to override the SDK of the external build too
#                      (a debug switch, the normal flow resolves the SDK from
#                      the package)
#   NDF_SDK_DEVDIR     alternative override of the oracle SDK tree (the same
#                      variable the esp-ndf-sdk package reads)
#   TMPDIR             where the temporary directory is created (/tmp)
#
# Exit status: 0 when every selected project built and matched, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
MANIFEST="$HERE/projects.tsv"
PROJECTS="$HERE/projects"
IMAGES="app.bin loader.bin rtcboot.bin xip.bin ota.bin"

# the SDK is the sibling directory of this addon checkout:
#   <repo>/esp-ndf-addon/tests/run.sh  ->  <repo>/esp-ndf-sdk
SDK=${NDF_SDK_DIR:-${NDF_SDK_DEVDIR:-$(cd "$HERE/../../esp-ndf-sdk" && pwd)}}
# the addon directory of this tree: the repo-root packages/ holds the package recipes
ADDON=$(cd "$HERE/.." && pwd)
JOBS=8
ORACLE=1
ONLY=""
DRY=0
KEEP=0

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case $1 in
        --no-oracle) ORACLE=0 ;;
        --only)
            [ $# -ge 2 ] || { echo "run.sh: --only needs a pattern" >&2; exit 2; }
            ONLY=$2; shift ;;
        --only=*) ONLY=${1#--only=} ;;
        --dry-run) DRY=1 ;;
        --keep) KEEP=1 ;;
        -j)
            [ $# -ge 2 ] || { echo "run.sh: -j needs a number" >&2; exit 2; }
            JOBS=$2; shift ;;
        -j*) JOBS=${1#-j} ;;
        -h|--help) usage 0 ;;
        *) echo "run.sh: unknown option $1 (try --help)" >&2; exit 2 ;;
    esac
    shift
done

case $JOBS in
    ''|*[!0-9]*) echo "run.sh: -j wants a positive number, got '$JOBS'" >&2; exit 2 ;;
esac

[ -f "$SDK/xmake/ndf.lua" ] || { echo "run.sh: $SDK is not an esp-ndf-sdk tree (no xmake/ndf.lua)" >&2; exit 2; }
[ -f "$MANIFEST" ] || { echo "run.sh: no manifest at $MANIFEST" >&2; exit 2; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/ndf-suite.XXXXXX") || exit 2
LOGS="$WORK/logs"
mkdir -p "$LOGS"
case $WORK in
    "$SDK"/*|"$SDK")
        echo "run.sh: the temporary directory $WORK is inside the SDK tree" >&2
        exit 2 ;;
esac

cleanup() {
    if [ "$KEEP" = 1 ] || [ "$FAILED" -gt 0 ]; then
        [ "$DRY" = 1 ] || echo "work tree: $WORK" >&2
    else
        rm -rf "$WORK"
    fi
}
FAILED=0
trap cleanup EXIT

# the environment of the external project: the package finds the local
# repository and installs the SDK payload from this tree, no download
BUILD_ENV=(env "NDF_ADDON_DIR=$ADDON" "NDF_SDK_DEVDIR=$SDK")
# an explicitly exported NDF_SDK_DIR stays an override of the external SDK too
if [ -n "${NDF_SDK_DIR:-}" ]; then
    BUILD_ENV+=("NDF_SDK_DIR=$NDF_SDK_DIR")
fi

# the first difference of two images, as "<byte>/0x<offset>: project 0x<..>, oracle 0x<..>"
# or "size <a> != <b> bytes"; empty when the files are equal
image_diff() {
    _a=$1 _b=$2
    cmp -s "$_a" "$_b" && return 0
    # cmp -l: "<byte> <octal> <octal>" per difference, byte is 1-based
    set -- $(cmp -l "$_a" "$_b" 2>/dev/null | head -n 1)
    if [ $# -ge 3 ]; then
        _off=$1
        printf 'byte %s (offset 0x%x): project 0x%02x, oracle 0x%02x' \
            "$_off" "$((_off - 1))" "$((0$2))" "$((0$3))"
    else
        printf 'size %s != %s bytes' "$(wc -c < "$_a")" "$(wc -c < "$_b")"
    fi
}

# last lines of a build log, indented
show_log() {
    [ -f "$1" ] || return 0
    echo "    --- $(basename "$1") (tail) ---"
    tail -n 25 "$1" | sed 's/^/    /'
}

total=0
ok=0
run_start=$(date +%s)
line_no=0

while IFS= read -r line || [ -n "$line" ]; do
    line_no=$((line_no + 1))
    line=${line%$'\r'}
    case $line in
        ''|'#'*) continue ;;
    esac

    name=$(printf '%s' "$line" | cut -f1)
    path=$(printf '%s' "$line" | cut -f2)
    rest=$(printf '%s' "$line" | cut -f3)
    if [ -z "$name" ] || [ -z "$path" ] || [ -n "$rest" ] || [ "$name" = "$line" ]; then
        echo "run.sh: $MANIFEST:$line_no: want '<name><TAB><path>', got '$line'" >&2
        exit 2
    fi
    if [ -n "$ONLY" ]; then
        # shellcheck disable=SC2254
        case $name in
            $ONLY) ;;
            *) continue ;;
        esac
    fi
    total=$((total + 1))

    if [ -t 2 ] && [ "$DRY" = 0 ]; then
        printf '[%s] %s\r' "$total" "$name" >&2
    fi

    src="$PROJECTS/$name"
    oracle="$SDK/$path"
    if [ ! -d "$src" ]; then
        echo "FAIL $name: no project in $src"
        FAILED=$((FAILED + 1))
        continue
    fi
    if [ ! -d "$oracle" ]; then
        echo "FAIL $name: no in-tree application at $oracle"
        FAILED=$((FAILED + 1))
        continue
    fi

    start=$(date +%s)

    # 1. the in-tree oracle, from scratch
    if [ "$ORACLE" = 1 ]; then
        if [ "$DRY" = 1 ]; then
            echo "(cd $oracle && rm -rf build && xmake -j$JOBS)"
        elif ! ( cd "$oracle" && rm -rf build && xmake -j"$JOBS" ) > "$LOGS/$name.oracle.log" 2>&1 < /dev/null; then
            echo "FAIL $name: the in-tree oracle did not build (see $LOGS/$name.oracle.log)"
            show_log "$LOGS/$name.oracle.log"
            FAILED=$((FAILED + 1))
            continue
        fi
    elif [ "$DRY" = 0 ] && [ ! -f "$oracle/build/app.bin" ]; then
        echo "FAIL $name: --no-oracle, but $oracle/build/app.bin does not exist"
        FAILED=$((FAILED + 1))
        continue
    fi

    # 2. the external project, in a copy outside the SDK tree
    dst="$WORK/$name"
    if [ "$DRY" = 1 ]; then
        echo "(cd $dst && ${BUILD_ENV[*]} xmake f --board=devkit -c -y && ${BUILD_ENV[*]} xmake -j$JOBS)"
        echo "cmp $dst/build/app.bin $oracle/build/app.bin   # and loader.bin, rtcboot.bin, xip.bin, ota.bin"
        continue
    fi

    rm -rf "$dst"
    if ! cp -R "$src" "$dst"; then
        echo "FAIL $name: cannot copy $src to $dst"
        FAILED=$((FAILED + 1))
        continue
    fi
    # a stale build directory must never mask a configure problem
    rm -rf "$dst/build"

    # @note -y and </dev/null: the package install may ask a question, and a
    # prompt would read the manifest of this very loop from stdin
    if ! ( cd "$dst" && "${BUILD_ENV[@]}" xmake f --board=devkit -c -y ) \
            > "$LOGS/$name.config.log" 2>&1 < /dev/null; then
        echo "FAIL $name: xmake f --board=devkit failed (see $LOGS/$name.config.log)"
        show_log "$LOGS/$name.config.log"
        FAILED=$((FAILED + 1))
        continue
    fi
    if ! ( cd "$dst" && "${BUILD_ENV[@]}" xmake -j"$JOBS" ) \
            > "$LOGS/$name.build.log" 2>&1 < /dev/null; then
        echo "FAIL $name: xmake -j$JOBS failed (see $LOGS/$name.build.log)"
        show_log "$LOGS/$name.build.log"
        FAILED=$((FAILED + 1))
        continue
    fi

    # 3. byte-identical images
    diff=""
    diff_img=""
    for img in $IMAGES; do
        if [ ! -f "$dst/build/$img" ]; then
            diff="$img missing from the external build"
            diff_img=$img
            break
        fi
        if [ ! -f "$oracle/build/$img" ]; then
            diff="$img missing from the oracle build"
            diff_img=$img
            break
        fi
        d=$(image_diff "$dst/build/$img" "$oracle/build/$img")
        if [ -n "$d" ]; then
            diff="$img $d"
            diff_img=$img
            break
        fi
    done
    if [ -n "$diff" ]; then
        echo "FAIL $name: $diff"
        FAILED=$((FAILED + 1))
        continue
    fi

    size=$(wc -c < "$oracle/build/app.bin")
    echo "OK $name $size"
    ok=$((ok + 1))
done < "$MANIFEST"

[ -t 2 ] && [ "$DRY" = 0 ] && printf '\r\033[K' >&2

if [ "$total" = 0 ]; then
    echo "run.sh: no project selected (manifest $MANIFEST${ONLY:+, --only '$ONLY'})" >&2
    exit 2
fi

if [ "$DRY" = 1 ]; then
    echo "$total projects, 0 failed (dry run)"
    exit 0
fi

elapsed=$(( $(date +%s) - run_start ))
printf 'total time: %dm%02ds\n' $((elapsed / 60)) $((elapsed % 60))
echo "$total projects, $FAILED failed"
[ "$FAILED" -eq 0 ]
