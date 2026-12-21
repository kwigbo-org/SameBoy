#!/usr/bin/env bash
# SameBoy's full check: the builds other projects rely on, and the tester's
# own checks. Run through ../Agent-Manager/scripts/run-tests.sh, which reads
# docs/tests.json ("Test record" in the process doc; SameBoy's answer to
# Manager's tests plan, 2026-12-17).
#
#   ./scripts/check.sh
#
# Everything is built into build/check/, never into build/bin, so a check
# never replaces GB-SDK's tester (build/bin/tester) or RoS-Map's app
# (build/ros-map) with code that hasn't been merged.
#
# Stages, each printed as "==> <name>" and ended by "    <name>: passed",
# "FAILED" or "skipped":
#   tester         make tester, release, as GB-SDK builds it      (GB-SDK)
#   tester-checks  Misc/tester/check_screenshot_frames.py on it   (GB-SDK, D-10)
#   app            make cocoa                                     (RoS-Map, GB-AI-Player)
#   spm-macos      swift build                                    (GB-Suite)
#   spm-ios        xcodebuild for an iOS destination              (GB-Suite; a macOS
#                  build alone doesn't prove iOS, see CLAUDE.md)
#
# The tester is a release build, as GB-SDK checks its goldens on one; the app
# is the Makefile's default (debug) build, as RoS-Map's app is (D-8). Each
# has its own OBJ folder, since OBJ is shared between CONFs.
#
# Exit: 0 every stage passed, 1 one failed, 3 couldn't run (a tool missing),
# which docs/tests.json names as couldnt_run_exit. Every tool is required up
# front: a check that skipped a stage for a missing tool would pass without
# testing what another project relies on.

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) || exit 3
cd "$ROOT" || exit 3

# A session the dashboard app starts has a bare PATH; RGBDS and Homebrew's
# python live here on this Mac.
for extra in /opt/homebrew/bin /usr/local/bin; do
    if [ -d "$extra" ]; then PATH="$PATH:$extra"; fi
done
export PATH

missing=""
for tool in make python3 rgbasm rgblink rgbfix swift xcodebuild; do
    if ! command -v "$tool" >/dev/null 2>&1; then missing="$missing $tool"; fi
done
if [ -n "$missing" ]; then
    echo "check: couldn't run: missing$missing" >&2
    exit 3
fi

OUT=build/check
FAILED=""

run() {
    local name=$1
    shift
    echo "==> $name"
    if "$@"; then
        echo "    $name: passed"
    else
        echo "    $name: FAILED"
        FAILED="$FAILED $name"
    fi
    echo
}

tester_checks() {
    if [ ! -x "$OUT/bin/tester/sameboy_tester" ]; then
        echo "no tester at $OUT/bin/tester/sameboy_tester" >&2
        return 1
    fi
    # The check script wants an empty folder of its own each run
    rm -rf "$OUT/tester-checks" || return 1
    python3 -I Misc/tester/check_screenshot_frames.py \
        "$OUT/bin/tester/sameboy_tester" "$OUT/tester-checks"
}

run tester        make tester CONF=release BIN="$OUT/bin" OBJ="$OUT/obj-tester-release" -j8 -s
if [[ " $FAILED " == *" tester "* ]]; then
    # The build failed, so there's nothing new to check; the run fails anyway
    echo "==> tester-checks"
    echo "    tester-checks: skipped"
    echo
else
    # A build that "passed" but left no tester must fail here, not skip
    run tester-checks tester_checks
fi
run app           make cocoa BIN="$OUT/bin" OBJ="$OUT/obj-cocoa" -j8 -s
run spm-macos     swift build --scratch-path "$OUT/spm"
run spm-ios       xcodebuild -scheme SameBoy -destination generic/platform=iOS \
                      -derivedDataPath "$OUT/dd" -quiet build

if [ -n "$FAILED" ]; then
    echo "FAIL:$FAILED"
    exit 1
fi
echo "PASS"
