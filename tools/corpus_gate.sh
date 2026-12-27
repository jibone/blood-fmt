#!/usr/bin/env bash
# External corpus gate for blood-fmt (see README "Corpus gate").
#
# Usage:
#   tools/corpus_gate.sh [PATH_TO_BLOOD_CHECKOUT]
#   BLOOD_REPO=PATH_TO_BLOOD_CHECKOUT tools/corpus_gate.sh
#
# Builds the formatter, walks every .blood file in the reference checkout with
# the documented directory exclusions in deterministic depth-first sorted order,
# formats each file through `blood-fmt --stdin`, and verifies:
#   - formatting succeeds (failures allowed only for paths in corpus-skips.txt)
#   - formatting is idempotent
#   - the output re-lexes to the same significant tokens and comments, checked
#     independently by this script's own Python lexer
#   - `blood-fmt --check` agrees with the stdin result
#
# Exits non-zero on any unskipped failure, non-idempotent file, verification
# failure, or --check disagreement.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

REPO="${1:-${BLOOD_REPO:-}}"
if [ -z "$REPO" ]; then
    echo "usage: tools/corpus_gate.sh <path-to-anomalyco/blood-checkout> (or set BLOOD_REPO)" >&2
    exit 2
fi
if [ ! -d "$REPO" ]; then
    echo "corpus_gate: not a directory: $REPO" >&2
    exit 2
fi
REPO_ABS="$(cd "$REPO" && pwd)"

if ! command -v blood >/dev/null 2>&1; then
    echo "corpus_gate: 'blood' toolchain not found on PATH" >&2
    exit 2
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "corpus_gate: 'python3' not found on PATH (used for independent token verification)" >&2
    exit 2
fi
if ! command -v git >/dev/null 2>&1; then
    echo "corpus_gate: 'git' not found on PATH (needed to print the checkout commit)" >&2
    exit 2
fi
if ! COMMIT="$(git -C "$REPO_ABS" rev-parse HEAD 2>/dev/null)"; then
    echo "corpus_gate: $REPO_ABS is not a git checkout (cannot print checkout commit)" >&2
    exit 2
fi

SKIPS="$ROOT/tools/corpus-skips.txt"
if [ ! -f "$SKIPS" ]; then
    echo "corpus_gate: missing skip list: $SKIPS" >&2
    exit 2
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/blood-fmt-corpus.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "corpus_gate: checkout: $REPO_ABS @ $COMMIT"
echo "corpus_gate: building blood-fmt..."
(cd "$ROOT" && blood --db "$WORK/blood-db" build -o "$WORK/blood-fmt")
BIN="$WORK/blood-fmt"
VERSION="$("$BIN" --version)"
echo "corpus_gate: formatter: $VERSION"

python3 - "$REPO_ABS" "$BIN" "$SKIPS" <<'PY'
import concurrent.futures
import os
import subprocess
import sys

repo, binary, skips_path = sys.argv[1], sys.argv[2], sys.argv[3]
EXCLUDED_DIRS = {".git", ".hg", ".svn", ".blood", "target", "node_modules"}
PUNCT_MULTI = (
    b"...", b"..", b"->", b"=>", b"==", b"!=", b"<=", b">=",
    b"<<", b">>", b"&&", b"||", b"??",
)


class GateError(Exception):
    pass


# --- independent lexical comparison --------------------------------------
# This scanner is deliberately separate from the Blood implementation in src/:
# it only needs to find the same token boundaries and literal/comment extents
# so the harness can verify token/comment preservation without trusting
# blood-fmt's own re-lex verifier.

def is_ascii_word(c):
    return (48 <= c <= 57) or (65 <= c <= 90) or (97 <= c <= 122) or c == 95


def is_word_byte(c):
    return is_ascii_word(c) or c >= 128


def raw_string_quote(b, lo):
    if lo >= len(b) or b[lo] != 114:  # 'r'
        return -1
    i = lo + 1
    while i < len(b) and b[i] == 35:  # '#'
        i += 1
    if i < len(b) and b[i] == 34:  # '"'
        return i
    return -1


def scan_raw_string(b, lo):
    q = raw_string_quote(b, lo)
    if q < 0:
        raise GateError("bad raw string")
    hashes = q - lo - 1
    n = len(b)
    i = q + 1
    while i < n:
        if b[i] == 34:
            k = 0
            while k < hashes and i + 1 + k < n and b[i + 1 + k] == 35:
                k += 1
            if k == hashes:
                return i + 1 + hashes
            i += 1 + k
            continue
        i += 1
    raise GateError("unterminated raw string")


def skip_escape(b, i):
    n = len(b)
    if i + 1 >= n:
        return n
    nxt = b[i + 1]
    if nxt == 117 and i + 2 < n and b[i + 2] == 123:  # \u{
        j = b.find(b"}", i + 3)
        return n if j < 0 else j + 1
    if nxt == 120:  # \xNN
        return i + 4
    return i + 2


def scan_string_hole(b, dollar):
    # b[dollar:dollar+2] == b"${"; return index just past the matching '}'
    n = len(b)
    j = dollar + 2
    depth = 0
    while j < n:
        c = b[j]
        prev_is_word = j > dollar + 2 and is_word_byte(b[j - 1])
        if c == 114 and j + 2 < n and b[j + 1] == 35 and not prev_is_word:  # r#
            c2 = b[j + 2]
            if (is_ascii_word(c2) and not 48 <= c2 <= 57) or c2 >= 128:
                j += 3
                while j < n and is_ascii_word(b[j]):
                    j += 1
                continue
            if raw_string_quote(b, j) >= 0:
                j = scan_raw_string(b, j)
                continue
        if c == 98 and j + 1 < n and b[j + 1] == 34 and not prev_is_word:  # b"
            j = scan_byte_string(b, j)
            continue
        if c == 99 and j + 1 < n and b[j + 1] == 34 and not prev_is_word:  # c"
            j = scan_c_string(b, j)
            continue
        if c == 114 and not prev_is_word and raw_string_quote(b, j) >= 0:
            j = scan_raw_string(b, j)
            continue
        if c == 34:  # "
            j = scan_ordinary_string(b, j)
            continue
        if c == 39:  # '
            j = scan_char(b, j)
            continue
        if c == 123:  # {
            depth += 1
            j += 1
            continue
        if c == 125:  # }
            if depth == 0:
                return j + 1
            depth -= 1
            j += 1
            continue
        j += 1
    raise GateError("unterminated interpolation hole")


def scan_block_string(b, lo):
    # b[lo:lo+3] == b'"""'
    n = len(b)
    i = lo + 3
    while i < n and b[i] in (32, 9):
        i += 1
    if i < n and b[i] == 13:
        i += 2 if i + 1 < n and b[i + 1] == 10 else 1
    elif i < n and b[i] == 10:
        i += 1
    while i < n:
        s = i
        while s < n and b[s] in (32, 9):
            s += 1
        if b[s:s + 3] == b'"""':
            return s + 3
        j = s
        while j < n and b[j] not in (10, 13):
            c = b[j]
            if c == 92:  # \
                j = skip_escape(b, j)
                continue
            if c == 36 and j + 1 < n:
                c1 = b[j + 1]
                if c1 == 36:
                    j += 2
                    continue
                if c1 == 123:
                    j = scan_string_hole(b, j)
                    continue
                if c1 == 95 or (65 <= c1 <= 90) or (97 <= c1 <= 122):
                    j += 2
                    while j < n and is_ascii_word(b[j]):
                        j += 1
                    continue
            j += 1
        if j < n and b[j] == 13:
            i = j + 2 if j + 1 < n and b[j + 1] == 10 else j + 1
        elif j < n and b[j] == 10:
            i = j + 1
        else:
            i = j
    raise GateError("unterminated block string")


def scan_ordinary_string(b, lo):
    if b[lo:lo + 3] == b'"""':
        return scan_block_string(b, lo)
    n = len(b)
    i = lo + 1
    while i < n:
        c = b[i]
        if c == 34:  # "
            return i + 1
        if c == 92:  # \
            i = skip_escape(b, i)
            continue
        if c == 36 and i + 1 < n:
            c1 = b[i + 1]
            if c1 == 36:
                i += 2
                continue
            if c1 == 123:
                i = scan_string_hole(b, i)
                continue
            if c1 == 95 or (65 <= c1 <= 90) or (97 <= c1 <= 122):
                i += 2
                while i < n and is_ascii_word(b[i]):
                    i += 1
                continue
        i += 1
    raise GateError("unterminated string")


def scan_byte_string(b, lo):
    n = len(b)
    i = lo + 2
    while i < n:
        c = b[i]
        if c == 34:
            return i + 1
        if c == 92:
            i = i + 4 if i + 1 < n and b[i + 1] == 120 else i + 2
        else:
            i += 1
    raise GateError("unterminated byte string")


def scan_c_string(b, lo):
    n = len(b)
    i = lo + 2
    while i < n:
        c = b[i]
        if c == 34:
            return i + 1
        if c == 92:
            i = skip_escape(b, i)
        else:
            i += 1
    raise GateError("unterminated C string")


def scan_char(b, lo):
    n = len(b)
    i = lo + 1
    if i < n and b[i] == 92:
        i = skip_escape(b, i)
    elif i < n and b[i] >= 128:
        c = b[i]
        width = 2 if c < 0xE0 else 3 if c < 0xF0 else 4
        i += width
    else:
        i += 1
    if i < n and b[i] == 39:
        return i + 1
    raise GateError("unterminated char literal")


def scan_number(b, lo):
    n = len(b)
    i = lo
    if b[i] == 48 and i + 1 < n and b[i + 1] in b"xXoObB":
        i += 2
        while i < n and is_word_byte(b[i]):
            i += 1
        return i
    while i < n and (48 <= b[i] <= 57 or b[i] == 95):
        i += 1
    after_member_dot = lo > 0 and b[lo - 1] == 46 and not (lo > 1 and b[lo - 2] == 46)
    if (i + 1 < n and b[i] == 46 and 48 <= b[i + 1] <= 57 and not after_member_dot):
        i += 1
        while i < n and (48 <= b[i] <= 57 or b[i] == 95):
            i += 1
    if i < n and b[i] in (101, 69):  # e/E
        j = i + 1
        if j < n and b[j] in (43, 45):
            j += 1
        while j < n and (48 <= b[j] <= 57 or b[j] == 95):
            j += 1
        i = j
    if i < n and is_word_byte(b[i]):
        while i < n and is_word_byte(b[i]):
            i += 1
    return i


def tokenize(b):
    tokens = []
    n = len(b)
    i = 0
    if b[:3] == b"\xef\xbb\xbf":
        tokens.append(("Bom", b[:3]))
        i = 3
    if b[i:i + 2] == b"#!":
        j = i + 2
        while j < n and b[j] not in (10, 13):
            j += 1
        tokens.append(("Shebang", b[i:j]))
        i = j
    while i < n:
        c = b[i]
        if c in (32, 9, 10, 11, 12, 13):
            i += 1
            continue
        if c == 47 and i + 1 < n and b[i + 1] == 47:  # //
            j = i + 2
            while j < n and b[j] not in (10, 13):
                j += 1
            tokens.append(("Comment", b[i:j]))
            i = j
            continue
        if 97 <= c <= 122:  # lowercase
            if c == 114 and i + 1 < n:  # r
                nxt = b[i + 1]
                if nxt == 34:
                    j = scan_raw_string(b, i)
                    tokens.append(("String", b[i:j]))
                    i = j
                    continue
                if nxt == 35:
                    if i + 2 < n and ((is_ascii_word(b[i + 2]) and not 48 <= b[i + 2] <= 57) or b[i + 2] >= 128):
                        j = i + 3
                        while j < n and is_ascii_word(b[j]):
                            j += 1
                        tokens.append(("Word", b[i:j]))
                        i = j
                        continue
                    if raw_string_quote(b, i) >= 0:
                        j = scan_raw_string(b, i)
                        tokens.append(("String", b[i:j]))
                        i = j
                        continue
            if c == 98 and i + 1 < n and b[i + 1] == 34:  # b"
                j = scan_byte_string(b, i)
                tokens.append(("String", b[i:j]))
                i = j
                continue
            if c == 99 and i + 1 < n and b[i + 1] == 34:  # c"
                j = scan_c_string(b, i)
                tokens.append(("String", b[i:j]))
                i = j
                continue
            j = i + 1
            while j < n and is_ascii_word(b[j]):
                j += 1
            tokens.append(("Word", b[i:j]))
            i = j
            continue
        if 65 <= c <= 90 or c == 95:  # uppercase / _
            j = i + 1
            while j < n and is_ascii_word(b[j]):
                j += 1
            tokens.append(("Word", b[i:j]))
            i = j
            continue
        if 48 <= c <= 57:  # digit
            j = scan_number(b, i)
            tokens.append(("Number", b[i:j]))
            i = j
            continue
        if c == 34:
            j = scan_ordinary_string(b, i)
            tokens.append(("String", b[i:j]))
            i = j
            continue
        if c == 39:
            j = scan_char(b, i)
            tokens.append(("Char", b[i:j]))
            i = j
            continue
        if c == 64 and i + 1 < n and b[i + 1] == 35:  # @# pin
            j = i + 2
            while j < n and (48 <= b[j] <= 57 or 97 <= b[j] <= 102):
                j += 1
            tokens.append(("Pin", b[i:j]))
            i = j
            continue
        matched = None
        for p in PUNCT_MULTI:
            if b.startswith(p, i):
                matched = p
                break
        if matched is not None:
            tokens.append(("Punct", matched))
            i += len(matched)
            continue
        if c >= 128:
            raise GateError("non-ASCII byte outside literal/comment at byte %d" % i)
        tokens.append(("Punct", b[i:i + 1]))
        i += 1
    return tokens


def normalized_tokens(b):
    out = []
    for kind, text in tokenize(b):
        if kind in ("Comment", "Shebang"):
            text = text.rstrip(b" \t")
        out.append((kind, text))
    return out


def compare_tokens(original, formatted):
    before = normalized_tokens(original)
    after = normalized_tokens(formatted)
    limit = min(len(before), len(after))
    for i in range(limit):
        if before[i] != after[i]:
            raise GateError(
                "independent token mismatch at #%d: input %r vs output %r"
                % (i, before[i], after[i])
            )
    if len(before) != len(after):
        extra = before[limit] if len(before) > limit else after[limit]
        side = "input" if len(before) > limit else "output"
        raise GateError(
            "independent token count mismatch: %d vs %d (extra %s token %r)"
            % (len(before), len(after), side, extra)
        )


# --- gate -----------------------------------------------------------------

def load_skips(path):
    skips = {}
    with open(path, "r", encoding="utf-8") as f:
        for lineno, line in enumerate(f, 1):
            line = line.rstrip("\r\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = line.split(None, 1)
            if len(parts) != 2 or not parts[1].strip():
                raise GateError(
                    "%s:%d: expected '<relative-path> <one-line reason>'" % (path, lineno)
                )
            rel, reason = parts
            if rel in skips:
                raise GateError("%s:%d: duplicate skip entry: %s" % (path, lineno, rel))
            skips[rel] = reason.strip()
    return skips


def collect_files(root):
    files = []

    def walk(directory):
        entries = sorted(os.scandir(directory), key=lambda e: e.name.encode("utf-8", "surrogateescape"))
        for entry in entries:
            if entry.is_dir(follow_symlinks=False):
                if entry.name in EXCLUDED_DIRS:
                    continue
                walk(entry.path)
            elif entry.name.endswith(".blood"):
                if entry.is_file(follow_symlinks=False):
                    files.append(entry.path)
                elif entry.is_symlink() and os.path.isfile(entry.path):
                    files.append(entry.path)

    walk(root)
    return files


def check_file(path, skips):
    rel = os.path.relpath(path, repo).replace(os.sep, "/")
    if rel in skips:
        return ("skip", rel, "skipped: " + skips[rel])
    with open(path, "rb") as f:
        data = f.read()
    first = subprocess.run([binary, "--stdin"], input=data, capture_output=True)
    if first.returncode != 0:
        detail = first.stderr.decode("utf-8", "replace").strip()
        return ("fail", rel, "format failed (exit %d): %s" % (first.returncode, detail))
    out = first.stdout
    second = subprocess.run([binary, "--stdin"], input=out, capture_output=True)
    if second.returncode != 0:
        detail = second.stderr.decode("utf-8", "replace").strip()
        return ("fail", rel, "re-format failed (exit %d): %s" % (second.returncode, detail))
    if second.stdout != out:
        return ("fail", rel, "not idempotent: second formatting differs")
    try:
        compare_tokens(data, out)
    except GateError as e:
        return ("fail", rel, str(e))
    check = subprocess.run([binary, "--check", path], capture_output=True)
    changed = out != data
    expected_rc = 1 if changed else 0
    expected_stdout = (path + "\n").encode() if changed else b""
    if check.returncode != expected_rc or check.stderr or check.stdout != expected_stdout:
        return (
            "fail",
            rel,
            "--check cross-check failed: rc=%d stderr=%r stdout=%r (expected rc=%d)"
            % (check.returncode, check.stderr, check.stdout, expected_rc),
        )
    return ("ok", rel, changed)


def main():
    skips = load_skips(skips_path)
    paths = collect_files(repo)
    if not paths:
        raise GateError("no .blood files found under %s" % repo)

    results = []
    workers = min(8, max(1, os.cpu_count() or 4))
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(check_file, p, skips) for p in paths]
        for fut in futures:
            results.append(fut.result())

    formatted = 0
    changed = 0
    skipped = 0
    failures = []
    for status, rel, detail in results:
        if status == "skip":
            skipped += 1
        elif status == "ok":
            formatted += 1
            if detail:
                changed += 1
        else:
            failures.append((rel, detail))

    listed = set(skips)
    found = {os.path.relpath(p, repo).replace(os.sep, "/") for p in paths}
    for missing in sorted(listed - found):
        failures.append((missing, "skip-list entry names no discovered .blood file"))

    for rel, detail in failures:
        print("corpus_gate: FAIL %s: %s" % (rel, detail), file=sys.stderr)
    print(
        "corpus_gate: summary: formatted=%d changed=%d skipped=%d failed=%d"
        % (formatted, changed, skipped, len(failures))
    )
    return 1 if failures else 0


try:
    sys.exit(main())
except GateError as e:
    print("corpus_gate: %s" % e, file=sys.stderr)
    sys.exit(2)
PY
