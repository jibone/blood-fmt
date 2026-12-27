#!/usr/bin/env bash
# End-to-end wall-clock benchmark for blood-fmt (see README "Benchmarks").
#
# Builds the release binary into a temporary directory, generates large and
# pathological synthetic Blood sources, and times `blood-fmt --stdin` over
# `src/`, `fixtures/`, and the generated shapes. Formatting through --stdin
# includes the post-format re-lex verification pass.
#
# Usage:
#   tools/bench.sh
#   BENCH_ITERS=5 tools/bench.sh
#
# The script never writes to the repository tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ITERS="${BENCH_ITERS:-3}"

if ! command -v blood >/dev/null 2>&1; then
    echo "bench: 'blood' toolchain not found on PATH" >&2
    exit 2
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "bench: 'python3' not found on PATH (used to generate inputs and time runs)" >&2
    exit 2
fi

case "$ITERS" in
    ''|*[!0-9]*)
        echo "bench: BENCH_ITERS must be a positive integer, got '$ITERS'" >&2
        exit 2
        ;;
esac
if [ "$((10#$ITERS))" -le 0 ]; then
    echo "bench: BENCH_ITERS must be a positive integer, got '$ITERS'" >&2
    exit 2
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/blood-fmt-bench.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

TOOLCHAIN_VERSION="$(blood --version)"
echo "bench: toolchain: $TOOLCHAIN_VERSION"
echo "bench: building release binary..."
(cd "$ROOT" && blood --db "$WORK/blood-db" build --release -o "$WORK/blood-fmt")
BIN="$WORK/blood-fmt"
FORMATTER_VERSION="$("$BIN" --version)"
echo "bench: formatter: $FORMATTER_VERSION"
echo "bench: platform: $(uname -sm)"

python3 - "$ROOT" "$BIN" "$WORK" "$ITERS" <<'PY'
import os
import statistics
import subprocess
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
binary = sys.argv[2]
work = Path(sys.argv[3])
iters = int(sys.argv[4])
inputs = work / "inputs"
inputs.mkdir(parents=True, exist_ok=True)

CHUNK = (
    "namespace bench_sample\n"
    "\n"
    "/// A documented helper.\n"
    "pub struct Point { x: i64, y: i64 }\n"
    "\n"
    "pub fn area(w: u64, h: u64) -> u64 {\n"
    "    let total = w * h\n"
    "    if total > 0 {\n"
    "        return total\n"
    "    }\n"
    "    0\n"
    "}\n"
    "\n"
    "test \"sample\" {\n"
    "    let name = \"value ${1 + 2} and $$money\" // inline note\n"
    "    assert area(3, 4) == 12\n"
    "}\n"
    "\n"
)


def write_generated(name: str, data: str) -> Path:
    path = inputs / name
    path.write_text(data, encoding="utf-8")
    return path


# Representative normal source: ~1.25 MiB / ~53k lines.
large = CHUNK * 4096
write_generated("generated-1mb.blood", large)
# One long physical line (~2k tokens? scale to ~220 KiB).
write_generated(
    "generated-long-line.blood",
    "fn long_line() { let total = 0" + "".join(f" + {i}" for i in range(32000)) + "; total }\n",
)
# Many blank lines (~275 KiB).
write_generated(
    "generated-blank-lines.blood",
    "".join(f"fn line_{i}() {{ let x = {i} }}\n\n\n\n" for i in range(8000)),
)
# Comment/shebang-heavy (~230 KiB).
write_generated(
    "generated-comments.blood",
    "#!/usr/bin/env blood   \n"
    + "".join(
        f"// comment line {i} with trailing text   \n"
        + (f"let x = {i} // inline comment   \n" if i % 10 == 0 else "")
        for i in range(5000)
    ),
)
# CRLF-heavy (~313 KiB).
write_generated("generated-crlf.blood", (CHUNK * 1024).replace("\n", "\r\n"))
# Deeply nested delimiters (depth 4096).
write_generated(
    "generated-nested.blood",
    "fn deep() {\n    let x = " + "(" * 4096 + "1" + ")" * 4096 + "\n}\n",
)
# Long block strings with interpolation holes (~735 KiB).
write_generated(
    "generated-block-strings.blood",
    "".join(
        f"let s_{b} = \"\"\"\n"
        + "".join(f"line {i} with text and ${{x + 1}} and more text\n" for i in range(1000))
        + "\"\"\"\n"
        for b in range(16)
    ),
)
# Valid prefix followed by an unterminated string (expected source error).
write_generated(
    "generated-malformed.blood",
    CHUNK * 1500 + "let s = \"unterminated\n",
)


def measure(path: Path, expect_error: bool) -> dict:
    data = path.read_bytes()
    times = []
    for _ in range(iters):
        t0 = time.perf_counter()
        proc = subprocess.run(
            [binary, "--stdin"],
            input=data,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        if expect_error:
            if proc.returncode != 2:
                raise SystemExit(
                    f"bench: expected {path.name} to exit 2 (source error), got {proc.returncode}: "
                    f"{proc.stderr.decode(errors='replace')[:200]}"
                )
        else:
            if proc.returncode != 0 or proc.stderr:
                raise SystemExit(
                    f"bench: formatting {path.name} failed (exit {proc.returncode}): "
                    f"{proc.stderr.decode(errors='replace')[:200]}"
                )
        times.append(elapsed_ms)
    median_ms = statistics.median(times)
    min_ms = min(times)
    mb_per_s = (len(data) / 1_000_000.0) / (median_ms / 1000.0) if median_ms > 0 else 0.0
    return {
        "path": path,
        "bytes": len(data),
        "median_ms": median_ms,
        "min_ms": min_ms,
        "mb_per_s": mb_per_s,
        "expect_error": expect_error,
    }


rows = []
for label, paths in [
    ("src", sorted((root / "src").glob("*.blood"))),
    ("fixtures", sorted((root / "fixtures").glob("*.blood"))),
]:
    for path in paths:
        row = measure(path, False)
        row["label"] = label
        row["name"] = str(path.relative_to(root))
        rows.append(row)

for path in sorted(inputs.glob("*.blood")):
    expect_error = path.name == "generated-malformed.blood"
    row = measure(path, expect_error)
    row["label"] = "generated"
    row["name"] = path.name
    rows.append(row)

print()
header = f"{'group':<10} {'file':<48} {'bytes':>10} {'median ms':>10} {'min ms':>9} {'MB/s':>8}  status"
print(header)
print("-" * len(header))
for row in rows:
    status = "expected-source-error" if row["expect_error"] else "ok"
    print(
        f"{row['label']:<10} {row['name']:<48} {row['bytes']:>10} "
        f"{row['median_ms']:>10.2f} {row['min_ms']:>9.2f} {row['mb_per_s']:>8.1f}  {status}"
    )

valid = [r for r in rows if not r["expect_error"]]
over_budget = [r for r in valid if r["median_ms"] > 500.0]
slowest = max(valid, key=lambda r: r["median_ms"])
print()
print(f"bench: {len(valid)} valid inputs, median max {slowest['median_ms']:.2f} ms ({slowest['name']})")
if over_budget:
    for row in over_budget:
        print(f"bench: OVER 500 ms format-on-save budget: {row['name']} ({row['median_ms']:.2f} ms)", file=sys.stderr)
    raise SystemExit(1)
print("bench: all valid inputs within the 500 ms format-on-save budget")
PY
