# blood-fmt

A small, safe, deterministic formatter for Blood source files.

> [!WARNING]
> `blood-fmt` is an **early alpha** release. The Blood language itself is still
> early pre-alpha, so things will break from time to time: syntax, compiler
> versions, and formatting behavior may change without backward compatibility.
> Do not rely on this.

`blood-fmt` is a conservative lexical formatter: it normalizes whitespace,
indentation, comments, blank lines, line endings, and line-boundary hygiene
while preserving the token stream, comments, existing line-break placement,
and string/character literal contents.

## Why this exists

I wanted “format on save” when writing Blood in Neovim. At the time of writing,
there was no formatter in the main Blood repository
([`anomalyco/blood`](https://github.com/anomalyco/blood)), so I created
`blood-fmt`.

If there is now an official Blood formatter from the official Blood repository,
**use that instead of `blood-fmt`**.

## Installation

`blood-fmt` v0.3.0 is released for the platforms supported by the Blood
toolchain:

| Platform                      | Release asset            |
| ----------------------------- | ------------------------ |
| macOS (Apple Silicon / arm64) | `blood-fmt-macos-arm64`  |
| Linux x86-64                  | `blood-fmt-linux-x86_64` |
| Linux arm64                   | `blood-fmt-linux-arm64`  |

macOS Intel (x86-64) is not currently built because Blood 0.0.21 ships a macOS
Apple Silicon toolchain only.

### Download a prebuilt executable

Download the executable for your platform from
[GitHub Releases](https://github.com/jibone/blood-fmt/releases), make it
executable, and put it on your `PATH`.

macOS (Apple Silicon):

```sh
mkdir -p ~/.local/bin
curl -fsSL -o ~/.local/bin/blood-fmt \
  https://github.com/jibone/blood-fmt/releases/latest/download/blood-fmt-macos-arm64
chmod +x ~/.local/bin/blood-fmt
blood-fmt --version
```

Linux x86-64:

```sh
mkdir -p ~/.local/bin
curl -fsSL -o ~/.local/bin/blood-fmt \
  https://github.com/jibone/blood-fmt/releases/latest/download/blood-fmt-linux-x86_64
chmod +x ~/.local/bin/blood-fmt
blood-fmt --version
```

For Linux arm64, use `blood-fmt-linux-arm64` in place of the asset name above.
Checksums are published as `SHA256SUMS.txt` on each release.

### Build from source

You need the Blood toolchain version `0.0.21` (or a compatible version). See the
[Blood repository](https://github.com/anomalyco/blood) for installation
instructions.

```sh
git clone git@github.com:jibone/blood-fmt.git
cd blood-fmt
blood build --release -o ./blood-fmt
./blood-fmt --version
```

Then copy or symlink `./blood-fmt` somewhere on your `PATH`, for example
`~/.local/bin/blood-fmt`.

## What it does

`blood-fmt` is a lexical formatter, not a full AST pretty-printer.

It normalizes:

- indentation (four spaces per level) and continuation lines,
- horizontal spacing around punctuation, delimiters, operators, and keywords,
- leading, trailing, and excess blank lines, including blank lines directly
  after a line ending in an opening delimiter (`{`, `(`, `[`) or directly
  before a closer-only line (`}`, `)`, `]`, optionally followed by `,` or `;`),
- line endings (`\r\n`, `\n`, and lone `\r` are normalized consistently),
- trailing spaces and tabs,
- comments and shebangs (preserving text while trimming trailing whitespace).

It preserves:

- the significant token sequence,
- all comments, in order,
- multiline literal and interpolation contents byte-for-byte,
- existing code-line break placement and blank lines between top-level items
  (it does not join, split, or reflow lines),
- leading UTF-8 BOMs and shebang lines.

It does **not** parse or type-check Blood semantically, reorder items or match
arms, resolve imports/packages, apply lint fixes, or validate that a file would
pass `blood check`. A lexically valid file with semantic errors is still
formattable.

After rendering, `blood-fmt` re-lexes its own output and verifies that the
significant token sequence and comments were preserved before writing anything.

## Usage

```text
blood-fmt [OPTIONS] [PATH...]
blood-fmt --stdin
```

- With no `PATH` arguments, `blood-fmt` scans the current directory recursively.
- A file path is formatted directly, regardless of extension.
- A directory path is scanned recursively for `.blood` files, skipping `.git`,
  `.hg`, `.svn`, `.blood`, `target`, and `node_modules`.
- Manifests named `package.blood` and `workspace.blood` are formatted as `.blood`
  files.
- Symlinks are resolved according to the CLI contract; symlinked directories
  discovered during recursive walks are not followed.

### Options

| Option                    | Meaning                                                                                 |
| ------------------------- | --------------------------------------------------------------------------------------- |
| `--stdin`                 | Read source from stdin and write formatted source to stdout. No path arguments allowed. |
| `--stdin-filepath PATH`   | Stdin mode only. Use `PATH` as the display name in diagnostics instead of `<stdin>`. `PATH` is not accessed or validated as a filesystem path. |
| `--check`                 | Path mode only. Do not write files; print files that would change.                      |
| `--diff`                  | Path mode only. Do not write files; print unified diffs of changes. Implies `--check` semantics. |
| `--no-ignore`             | Path mode only. Do not read `.bloodfmtignore` files during directory walks.             |
| `-h`, `--help`            | Print usage to stdout and exit 0.                                                       |
| `-V`, `--version`         | Print the version to stdout and exit 0.                                                 |
| `--`                      | End of options; remaining arguments are paths.                                          |

`--stdin-filepath PATH` is accepted only with `--stdin`. Its value is consumed
even when it starts with `-` (or is `--`); if repeated, the last value wins. A
missing or empty value and use without `--stdin` are usage errors.

`--diff` prints deterministic unified diffs (no timestamps, three context lines)
for files that would change, in walk order, and leaves files untouched. It exits
`1` when diffs are printed and `0` when clean; errors are written to stderr and
force exit `2` even if other files produced diffs. `--diff` cannot be combined
with `--stdin`; when combined with `--check`, diff output takes precedence over
the path list.

### Ignore files

Recursive directory walks read `.bloodfmtignore` files from the walked
directory and its subdirectories, applying them root-to-leaf. Ignore files
outside the walked root are not loaded. Explicit file arguments are always
formatted regardless of ignore rules; explicit directory arguments act as the
walk root and use ignore files below them. The built-in directory exclusions
(`.git`, `.hg`, `.svn`, `.blood`, `target`, `node_modules`) still apply.

Pattern subset (case-sensitive, byte-based, last matching rule wins across all
active ignore files):

- Lines are trimmed of ASCII whitespace; blank lines and lines starting with
  `#` are comments.
- `*` matches any run of bytes within one path segment; `**` as a whole path
  segment matches zero or more path segments (a trailing `/**` matches contents
  of the directory, not the directory itself). Other characters, including
  `?`, are literal; there are no character classes.
- A pattern without `/` matches the basename at any depth. A leading `/` or an
  internal `/` anchors the pattern to the ignore file's directory.
- A trailing `/` makes the rule directory-only.
- A leading `!` negates the rule.

A path inside an excluded parent directory cannot be re-included. An unreadable
or non-UTF-8 `.bloodfmtignore` produces a diagnostic and is skipped; the walk
continues with the remaining rules.

The repository's `fixtures/.bloodfmtignore` ignores only `*.input.blood`, so
`blood-fmt --check .` checks source and canonical expected fixtures without
rewriting the messy golden inputs.

Use `--no-ignore` to disable `.bloodfmtignore` loading during directory walks.
`.gitignore` files are not read; `.bloodfmtignore` is the only ignore file.

### Exit codes

| Code | Meaning                                                                                     |
| ---- | ------------------------------------------------------------------------------------------- |
| `0`  | Success, no changes reported, or help/version.                                              |
| `1`  | `--check` or `--diff` found at least one file that would change, with no errors.            |
| `2`  | Usage error, I/O error, invalid UTF-8, lexer/layout error, or any file failed.              |

Diagnostics are written to stderr as
`blood-fmt: <path>:<line>:<column>: <message>` for source errors and
`blood-fmt: <path>: <message>` for location-less errors (I/O, invalid UTF-8,
internal verification). Stdin mode uses `<stdin>` as the display name, or the
verbatim `--stdin-filepath PATH` value when given.

Source-located errors follow the primary line with a compact source snippet and
a caret pointing at the reported column:

```text
blood-fmt: src/a.blood:1:9: unterminated string
1 | let s = "unterminated
            ^
```

Snippet tabs expand to four-column tab stops and every other Unicode scalar
counts as one display column (wide characters are approximated as width 1).
Lines wider than 100 display columns are windowed around the error with `...`
markers at truncated ends without splitting UTF-8 scalars; offsets at
end-of-line or EOF place the caret after the last scalar. Delimiter mismatch
messages report the opening delimiter as `line:column`.

### Examples

```sh
blood-fmt src/main.blood      # format one file in place
blood-fmt src                 # format a directory tree
blood-fmt                     # format the current directory tree
blood-fmt --check src         # CI/pre-commit: list files that would change
blood-fmt --diff src          # show unified diffs without writing
blood-fmt --stdin < file.blood
blood-fmt --stdin --stdin-filepath src/a.blood < file.blood  # diagnostics show src/a.blood
```

## Neovim format-on-save

If Neovim does not already recognize `.blood` files as the `blood` filetype, add
this to your config (for example in `ftdetect/blood.lua`):

```lua
vim.filetype.add({
  extension = {
    blood = "blood",
  },
})
```

Then configure [conform.nvim](https://github.com/stevearc/conform.nvim) to run
`blood-fmt --stdin --stdin-filepath` on save (`$FILENAME` is a documented
conform.nvim argument placeholder):

```lua
local conform = require("conform")

conform.formatters.blood_fmt = {
  command = "blood-fmt",
  args = { "--stdin", "--stdin-filepath", "$FILENAME" },
  stdin = true,
}

conform.setup({
  formatters_by_ft = {
    blood = { "blood_fmt" },
  },
  format_on_save = {
    lsp_fallback = true,
    timeout_ms = 500,
  },
})
```

If `blood-fmt` is not on your `PATH`, set `command` to its absolute path (for
example `vim.fn.expand("~/.local/bin/blood-fmt")`).

Expected behavior:

- `blood-fmt --stdin --stdin-filepath $FILENAME` receives the current buffer
  contents.
- stdout replaces the buffer only on success.
- Non-zero exit leaves the buffer unchanged and displays the error with the
  buffer's real file path.
- Formatting should stay within the default 500 ms timeout for normal files.
- `:ConformInfo` shows whether `blood_fmt` is available for the `blood` filetype.

Manual verification without conform:

```vim
:%!blood-fmt --stdin --stdin-filepath %:p
```

## Development

Requires the Blood toolchain (`0.0.21`). From the repository root, run the local
gate after edits:

```sh
blood check
blood test
blood lint
tools/check_stale_refs.sh
blood build --release -o ./blood-fmt
tools/check_expected_fixtures.sh ./blood-fmt
./blood-fmt --check .
```

The self-format check relies on `fixtures/.bloodfmtignore`, which excludes
golden `*.input.blood` fixtures while keeping `*.expected.blood` fixtures in
the walk. `tools/check_expected_fixtures.sh` mutates all expected fixtures in a
temporary copy and verifies the root walk reports each of them (while still
ignoring `*.input.blood`), so an over-broad ignore rule cannot make the check
vacuous. In CI the release binary is built to `$RUNNER_TEMP/blood-fmt` so build
output stays outside the tree.

`blood test` includes the golden fixture pairs under `fixtures/` (see
`fixtures/README.md`). Pull requests targeting `master` run the same gates
(`blood check`, `blood test`, `blood lint`, the stale-reference check, a release
build, the expected-fixture check, and root `--check .`) in GitHub Actions.
Pushing a `v*` tag runs the release workflow and publishes the macOS arm64,
Linux x86-64, and Linux arm64 executables to the GitHub Release.

### Idempotence and property tests

`src/property_tests.blood` uses Blood's built-in seeded-test support. Blood's
built-in seed sweep, replay token, shrinker, and fuzzing cover this suite
without adding a `verify` dependency or lockfile:

- Native `(seed: u64)` tests read all golden fixtures (inputs and expected
  outputs) plus in-source edge samples, mutate inter-token whitespace, and apply
  seeded malformed/truncated mutations. Successful formatting must satisfy the
  canonical postconditions (consistent line-ending style, one final newline
  when content exists, no trailing whitespace outside literals, spaces-only
  indentation in multiples of four, no tabs outside literals/comments),
  preserve significant tokens and comments, and be idempotent. Malformed inputs
  must return a clean `FormatError.Source` with `at <= src.len()` and never
  `FormatError.Internal`.
- A deterministic token-pair spacing matrix checks representative token
  adjacencies (including punctuation/operator pairs and fractional literals) for
  canonical, preservation, idempotence, and clean-diagnostic invariants.
- VM `(seed: u64, mut t: std.Tape)` tests run the built-in shrinker and
  `--fuzz` over the embedded edge samples without touching the filesystem.

`blood test` runs seeds `0..7` for every seeded test, with four whitespace
mutations per fixture/sample and two malformed mutations per fixture. With the
default seed ring, the three native seeded tests take about 1 second total on
macOS arm64, and the VM tape tests take under 0.1 second total. Extended sweeps,
fuzzing, and replay:

```sh
blood test src/property_tests.blood --seeds 0:128
blood test -k "tape-driven" --fuzz 5000   # or --fuzz 30s
blood test -k "<test name>" --seed 7
blood test --replay '<bt1_... token from a failure>' --engine <printed engine>
```

Native failure messages include the fixture/sample index, mutation index, and
seed, so a `--seed` run reproduces the case. Tape failures include the sample
index and seed and print a shrunk `bt1_` replay token.

### Benchmarks

Performance has two complementary measurements:

- In-process `blood bench` runs every `pub fn bench_*` in `src/bench.blood`
  through `std.perf.Bencher`. The suite covers normal source at small/medium/
  large sizes, CRLF, blank-line-heavy, comment/shebang-heavy, long-line,
  deeply nested delimiters, long block strings/interpolations, malformed input,
  plus lex-only and re-lex-verification-only runs over the large source. Use
  `--save TAG` and `--compare TAG` to track regressions:

  ```sh
  blood bench
  blood bench -k bench_format_large
  blood bench --save baseline
  blood bench --compare baseline
  ```

- `tools/bench.sh` builds a release binary into a temporary directory and
  measures end-to-end `blood-fmt --stdin` wall time over `src/`, `fixtures/`,
  and generated large/pathological files (~1 MiB normal source, long line,
  blank lines, comments, CRLF, nested delimiters, block strings, malformed).
  It exits non-zero if any valid input exceeds the 500 ms format-on-save
  budget. `BENCH_ITERS` controls timed repetitions (default 3):

  ```sh
  tools/bench.sh
  BENCH_ITERS=5 tools/bench.sh
  ```

`blood test` includes `src/perf_tests.blood`, which guards scaling without
wall-clock assertions: it compares per-thread `heap_bytes()`/`heap_allocs()`
deltas for doubled ordinary and deeply nested inputs and formats large shapes
under a private `@budget(max_heap_allocs: 128, max_buffer_copies: 4096)`
wrapper. Native wall-clock benchmarks are reference baselines, not CI gates.

Recorded baseline (2026-12-30, macOS arm64, Blood `0.0.21`, `blood-fmt`
`0.3.0`):

| End-to-end input (`tools/bench.sh`)                    |       Size |   Median |      Min |
| ------------------------------------------------------ | ---------: | -------: | -------: |
| `generated-1mb.blood` (normal)                         | 1,253,376 B | 27.25 ms | 26.37 ms |
| `generated-block-strings.blood`                        |   734,534 B |  6.83 ms |  6.70 ms |
| `generated-crlf.blood`                                 |   331,776 B |  8.57 ms |  8.57 ms |
| `generated-blank-lines.blood`                          |   277,780 B |  9.50 ms |  9.39 ms |
| `generated-long-line.blood`                            |   244,930 B |  8.27 ms |  8.26 ms |
| `generated-comments.blood`                             |   230,803 B |  3.70 ms |  3.63 ms |
| `generated-malformed.blood` (expected source error)    |   459,022 B |  5.89 ms |  5.88 ms |
| `generated-nested.blood` (depth 4096)                  |     8,220 B |  2.89 ms |  2.82 ms |

All `src/*.blood` and fixture files ran in about 2–4 ms each (dominated by
process startup); the slowest valid input was the 1.25 MiB generated file at
27.25 ms median, well inside the 500 ms budget.

In-process `blood bench` baseline (median ns/iter): `bench_format_small`
17,124 (1,224 B), `bench_format_medium` 1,027,255 (78,336 B),
`bench_format_large` 18,308,458 (1,253,376 B), `bench_lex_large` 2,511,208,
`bench_verify_relex_large` 5,370,875, `bench_format_crlf` 524,865,
`bench_format_blank_lines` 2,519,209, `bench_format_comments` 255,418,
`bench_format_long_line` 961,005, `bench_format_nested_delimiters` 141,133
(depth 1024), `bench_format_block_strings` 324,448,
`bench_format_malformed` 759,813.

### Corpus gate

The external corpus gate builds the formatter into a temporary directory and
runs it over every `.blood` file in an `anomalyco/blood` checkout, verifying
success, idempotence, token and comment preservation (with an independent
tokenizer), and `--check` agreement. Pass the checkout path as an argument or
via `BLOOD_REPO`:

```sh
tools/corpus_gate.sh ../blood
# or
BLOOD_REPO=../blood tools/corpus_gate.sh
```

The recorded reference checkout is commit
`8e21fca5ff17b076b7e0f07ce73b66ee9ca4f054`. Failures are only allowed for paths
listed in `tools/corpus-skips.txt`; the goal is an empty skip list.

The `Corpus Gate` GitHub Actions workflow (`.github/workflows/corpus.yml`) runs
the same gate automatically every Monday and can be dispatched manually from
the Actions tab. It checks out the pinned `anomalyco/blood` commit, verifies
the commit matches `BLOOD_REF`, and runs `./tools/corpus_gate.sh` with the
empty skip list. The job fails on any unskipped failure.

To update the pinned reference checkout:

1. Change `BLOOD_REF` in `.github/workflows/corpus.yml` and the commit above.
2. Run `tools/corpus_gate.sh` locally against a checkout of the new commit (or
   dispatch the workflow from a branch) and resolve or document any failures.
3. Record the new pin and gate result in the release notes.

### Release checklist

The version is recorded in several places, so every release must update all of
them in the same change:

- bump `version` in `package.blood`,
- update `version_line()` in `src/cli.blood`,
- update the version assertions in `src/main_tests.blood`,
- update version references in this README (search for the previous version),
- add a `CHANGELOG.md` entry and comparison link; the release workflow extracts
  release notes from the matching `## [<version>]` heading.

Before tagging, run `blood check`, `blood test`, `blood lint`, the stale-reference
and expected-fixture checks, the self-format check, any phase acceptance checks,
and a green `Corpus Gate` workflow run on `master` (or a recorded local
`tools/corpus_gate.sh` run against the pinned checkout). Then build a release
binary and confirm its version matches the tag without the leading `v`:

```sh
blood build --release -o ./blood-fmt
./blood-fmt --version  # must print "blood-fmt <version>"
```

Tag the release (`v<version>`) only after all checks pass.

See [CHANGELOG.md](CHANGELOG.md) for release notes and version history.
