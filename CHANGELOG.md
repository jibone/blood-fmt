# Changelog

All notable changes to `blood-fmt` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- Blank lines directly after a line ending in an opening delimiter (`{`, `(`,
  `[`) and directly before a closer-only line (`}`, `)`, `]`, optionally
  followed by `,` or `;`) are now removed. Top-level separation and blank
  lines inside literals remain unchanged; comment text is never modified.

## [0.3.0] - 2026-12-30

### Added

- `--stdin-filepath PATH` stdin-mode flag using `PATH` as the diagnostic display
  name instead of `<stdin>`; the path is never read, its value may start with
  `-`, repeats use the last value, and missing/empty values or use without
  `--stdin` are usage errors.
- `--diff` path-mode flag printing deterministic unified diffs without writing
  files, with standard exit codes, deterministic walk-order output, and a usage
  error when combined with `--stdin`.
- Source-context diagnostics: lexer and delimiter errors append a source
  snippet and caret line under the primary `path:line:column: message` line.
  Tabs expand to four-column tab stops, non-tab scalars count as one display
  column, and long lines are windowed with `...` markers without splitting
  UTF-8 scalars.

### Changed

- `--help` now includes an exit-code summary.
- Delimiter mismatch messages report the opening delimiter as `line:column`
  instead of a raw byte offset.

## [0.2.0] - 2026-12-27

### Added

- `.bloodfmtignore` support in recursive directory walks with documented
  pattern subset, nested precedence, negation, directory pruning, and
  diagnostics for unreadable/non-UTF-8 ignore files.
- `--no-ignore` path-mode escape hatch to disable ignore files.
- `fixtures/.bloodfmtignore` protecting golden `*.input.blood` inputs from
  self-formatting while keeping expected fixtures checked.
- Seeded property/fuzz tests in `src/property_tests.blood` covering
  idempotence, token/comment preservation, canonical postconditions, and clean
  diagnostics for malformed and truncated inputs, plus a deterministic
  token-pair spacing matrix.
- CI gates for `blood lint`, stale references, expected-fixture discovery, and
  self-formatting, plus a scheduled/manual `Corpus Gate` workflow against the
  pinned `anomalyco/blood` reference checkout.
- `blood bench` benchmark suite in `src/bench.blood` covering small/medium/large
  normal sources, CRLF, blank-line-heavy, comment/shebang-heavy, long-line,
  deeply nested delimiter, block-string/interpolation, malformed, lex-only, and
  re-lex-verification shapes, plus `tools/bench.sh` for end-to-end wall-clock
  measurements with a recorded baseline in the README.
- Deterministic performance scaling and allocation-budget tests in
  `src/perf_tests.blood` (per-thread `heap_bytes()`/`heap_allocs()` ratios and a
  private `@budget` wrapper).

### Fixed

- Fixed `FormatError.Internal` failures when spacing would join unary `!` with
  `==` or `=>`, unary `-` with `>=`, or `.` with a fractional numeric literal
  such as `1.5`. These token pairs now keep a separating space so formatting
  remains token-preserving.
- Removed quadratic delimiter-stack copying on closing delimiters by truncating
  the stack in place instead of cloning its prefix, and reduced formatting
  allocations by rendering into a preallocated `std.bytes.Bytes` buffer without
  a filtered token copy and by comparing re-lexed tokens without temporary
  vectors.

## [0.1.0] - 2026-12-26

### Added

- Initial early-alpha release of the conservative Blood source formatter.
- CLI path mode: explicit files, recursive `.blood` discovery, directory
  exclusions, symlink handling, file-identity deduplication, and `--check`.
- Stdin/stdout mode via `blood-fmt --stdin`.
- Standalone Blood lexer matching the pinned reference checkout, including
  ordinary/raw/block/byte/C/tagged strings, interpolation holes, character
  literals, numeric forms, comments, shebangs, BOM handling, and pins.
- Deterministic formatting: indentation, continuation lines, blank lines, line
  endings, trailing whitespace, comment handling, and centralized spacing rules.
- Delimiter validation and post-format re-lex verification of significant
  tokens and comments.
- Located and location-less diagnostics with exit codes `0`, `1`, and `2`.
- Neovim/conform.nvim format-on-save documentation.
- Unit, CLI, stdin, golden-fixture, and external corpus-gate tests.

[Unreleased]: https://github.com/jibone/blood-fmt/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/jibone/blood-fmt/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/jibone/blood-fmt/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/jibone/blood-fmt/releases/tag/v0.1.0
