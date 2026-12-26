#!/usr/bin/env bash
# Fail if tracked files reference the removed blood-fmt-mvp plan document.
#
# Usage:
#   tools/check_stale_refs.sh
#
# Exits 0 when no stale references are found, 1 when stale references exist,
# and 2 for tooling errors.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

if ! command -v git >/dev/null 2>&1; then
    echo "check_stale_refs: 'git' not found on PATH" >&2
    exit 2
fi
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "check_stale_refs: $ROOT is not a git checkout" >&2
    exit 2
fi

set +e
MATCHES="$(git grep -n -I -E 'blood-fmt-mv[p]\.md' -- .)"
STATUS=$?
set -e

if [ "$STATUS" -eq 0 ]; then
    echo "check_stale_refs: stale references to the removed blood-fmt-mvp plan found:" >&2
    printf '%s\n' "$MATCHES" >&2
    exit 1
fi
if [ "$STATUS" -ne 1 ]; then
    echo "check_stale_refs: git grep failed (exit $STATUS)" >&2
    exit 2
fi
