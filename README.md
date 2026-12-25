# blood-fmt

A small, safe, deterministic formatter for Blood source files. It is a
conservative lexical formatter: it normalizes whitespace, indentation,
comments, and line-boundary hygiene while preserving the token stream,
comments, existing line-break placement, and string/character literal
contents.

## Usage

```text
blood-fmt [OPTIONS] [PATH...]
blood-fmt --stdin
```

- With no `PATH` arguments, `blood-fmt` scans the current directory recursively.
- A file path is formatted directly, regardless of extension.
- A directory path is scanned recursively for `.blood` files, skipping `.git`,
  `.hg`, `.svn`, `.blood`, `target`, and `node_modules`.

### Options

| Option | Meaning |
|---|---|
| `--stdin` | Read source from stdin and write formatted source to stdout. No path arguments allowed. |
| `--check` | Path mode only. Do not write files; print files that would change. |
| `-h`, `--help` | Print usage to stdout and exit 0. |
| `-V`, `--version` | Print the version to stdout and exit 0. |
| `--` | End of options; remaining arguments are paths. |

### Exit codes

| Code | Meaning |
|---|---|
| `0` | Success, no `--check` changes, or help/version. |
| `1` | `--check` found at least one file that would change, with no errors. |
| `2` | Usage error, I/O error, invalid UTF-8, lexer/layout error, or any file failed. |

Diagnostics are written to stderr as
`blood-fmt: <path>:<line>:<column>: <message>` for source errors and
`blood-fmt: <path>: <message>` for location-less errors (I/O, invalid UTF-8,
internal verification). Stdin mode uses `<stdin>` as the display name.

### Examples

```sh
blood-fmt src/main.blood      # format one file in place
blood-fmt src                 # format a directory tree
blood-fmt                     # format the current directory tree
blood-fmt --check src         # CI/pre-commit: list files that would change
blood-fmt --stdin < file.blood
```

## Neovim format-on-save

Neovim/conform.nvim invokes the formatter through stdin/stdout, so saving never
depends on path-mode file writes.

```lua
local conform = require("conform")

conform.formatters.blood_fmt = {
  command = "blood-fmt",
  args = { "--stdin" },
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

Expected behavior:

- `blood-fmt --stdin` receives the current buffer contents.
- stdout replaces the buffer only on success.
- Non-zero exit leaves the buffer unchanged and displays the error.
- Formatting should stay within the default 500 ms timeout for normal files.

Manual verification without conform:

```vim
:%!blood-fmt --stdin
```

## Development

Requires the Blood toolchain (0.0.21). Run `blood check` and `blood test` after
edits, and `blood build -o ./blood-fmt` to build the binary.

`blood test` includes the golden fixture pairs under `fixtures/` (see
`fixtures/README.md`).

### Corpus gate

The external corpus gate builds the formatter and runs it over every `.blood`
file in an `anomalyco/blood` checkout, verifying success, idempotence, token
and comment preservation (with an independent tokenizer), and `--check`
agreement. Pass the checkout path as an argument or via `BLOOD_REPO`:

```sh
tools/corpus_gate.sh ../blood
# or
BLOOD_REPO=../blood tools/corpus_gate.sh
```

The recorded reference checkout is commit
`8e21fca5ff17b076b7e0f07ce73b66ee9ca4f054`. Failures are only allowed for paths
listed in `tools/corpus-skips.txt`; the goal is an empty skip list.
