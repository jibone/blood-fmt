# Golden fixtures

Each `<name>.input.blood` / `<name>.expected.blood` pair is checked by
`src/golden_tests.blood`: formatting the input must produce the expected bytes,
and formatting the expected bytes again must be byte-identical.

Fixtures whose input and expected bytes are identical are canonical inputs that
must stay unchanged. Sources marked "Blood checkout" are copied verbatim from
the pinned `anomalyco/blood` checkout (`8e21fca5ff17b076b7e0f07ce73b66ee9ca4f054`).

| Fixture | Coverage | Input |
|---|---|---|
| `hello-app` | simple CLI app with `main`, IO, and tests | Blood checkout: `skills/blood/examples/hello.blood` |
| `concurrency` | doc/inline comments, derives, `needs`/`fails`/`provide`, block arguments, tests | Blood checkout: `skills/blood/examples/concurrency.blood` |
| `return-arms` | enums, structs, match arms/patterns, derives, doc comments | Blood checkout: `compiler/check/return_arms_tests.blood` |
| `positional-variants` | enums, structs, match, block strings, `needs`/`fails`/`provide`, tests | Blood checkout: `compiler/check/positional_variant_e2e_tests.blood` |
| `for-mut-block-strings` | block strings, structs, `fails`, tests, inline comments | Blood checkout: `compiler/check/for_mut_move_clone_tests.blood` |
| `cstr` | C strings, enums, match, derives, `needs`/`fails` | Blood checkout: `std/ffi/cstr.blood` |
| `parse-bytes` | byte/C strings, block strings, match, tests, comments | Blood checkout: `compiler/syntax/parse_bytes_tests.blood` |
| `package-manifest` | `package.blood` manifest with doc comments and deps | Blood checkout: `pkg/md/package.blood` |
| `workspace-manifest` | `workspace.blood` manifest with doc/inline comments | Blood checkout: `workspace.blood` |
| `spacing-layout-messy` | spacing, indentation, blank lines, attributes/derives, structs/enums/match, closures, block arguments | handcrafted messy input |
| `strings-comments-messy` | doc/inline comments, raw/triple/tagged/byte/C/char/interpolated strings, attributes/derives | handcrafted messy input |
