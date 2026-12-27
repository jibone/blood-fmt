# Changelog

All notable changes to `blood-fmt` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `.bloodfmtignore` support in recursive directory walks with documented
  pattern subset, nested precedence, negation, directory pruning, and
  diagnostics for unreadable/non-UTF-8 ignore files.
- `--no-ignore` path-mode escape hatch to disable ignore files.
- `fixtures/.bloodfmtignore` protecting golden `*.input.blood` inputs from
  self-formatting while keeping expected fixtures checked.

### Fixed

- Fixed `FormatError.Internal` failures when spacing would join unary `!` with
  `==` or `=>`, unary `-` with `>=`, or `.` with a fractional numeric literal
  such as `1.5`. These token pairs now keep a separating space so formatting
  remains token-preserving.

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

[Unreleased]: https://github.com/jibone/blood-fmt/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/jibone/blood-fmt/releases/tag/v0.1.0
