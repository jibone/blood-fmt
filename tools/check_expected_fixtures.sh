#!/usr/bin/env bash
# Verify that root directory walks actually check canonical expected fixtures.
#
# Copies the working tree to a temporary directory, appends whitespace drift to
# every fixtures/*.expected.blood file, and asserts that `blood-fmt --check .`
# reports every one of them while still ignoring *.input.blood fixtures. This
# guards against overly broad ignore rules making the self-format gate vacuous.
#
# Usage:
#   tools/check_expected_fixtures.sh [PATH_TO_BLOOD_FMT]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="${1:-$ROOT/blood-fmt}"
case "$BIN" in
  /*) ;;
  *) BIN="$ROOT/$BIN" ;;
esac

if [ ! -x "$BIN" ]; then
    echo "check_expected_fixtures: formatter binary not found or not executable: $BIN" >&2
    exit 2
fi

cd "$ROOT"
EXPECTED_LIST="$(find fixtures -type f -name '*.expected.blood' | sort)"
if [ -z "$EXPECTED_LIST" ]; then
    echo "check_expected_fixtures: no fixtures/*.expected.blood files found; the self-format gate would be vacuous" >&2
    exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/blood-fmt-fixtures.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/repo"
cp -R "$ROOT/." "$WORK/repo/"
rm -rf "$WORK/repo/.git"

while IFS= read -r rel; do
    printf '   \n' >> "$WORK/repo/$rel"
done <<< "$EXPECTED_LIST"

set +e
OUTPUT="$(cd "$WORK/repo" && "$BIN" --check . 2>&1)"
RC=$?
set -e

if [ "$RC" -ne 1 ]; then
    echo "check_expected_fixtures: expected --check . to exit 1 after mutating expected fixtures, got $RC" >&2
    printf '%s\n' "$OUTPUT" >&2
    exit 1
fi

while IFS= read -r rel; do
    if ! printf '%s\n' "$OUTPUT" | grep -Fxq "$rel"; then
        echo "check_expected_fixtures: expected fixture was not checked by root walk: $rel" >&2
        printf '%s\n' "$OUTPUT" >&2
        exit 1
    fi
done <<< "$EXPECTED_LIST"

if printf '%s\n' "$OUTPUT" | grep -q '\.input\.blood$'; then
    echo "check_expected_fixtures: ignored fixture input was reported by root walk" >&2
    printf '%s\n' "$OUTPUT" >&2
    exit 1
fi

COUNT="$(printf '%s\n' "$EXPECTED_LIST" | wc -l | tr -d ' ')"
echo "check_expected_fixtures: ok ($COUNT expected fixtures exercised)"
