# AGENTS.md — go-mod-ts-extras-mode

## Purpose

`go-mod-ts-extras-mode`: Emacs minor mode that adds pkg.go.dev integration to
`go-mod-ts-mode` buffers. Emacs 31.1 or newer. License: AGPL-3.0-or-later. The
`;;; Commentary:` header in `go-mod-ts-extras-mode.el` holds the feature list.

## Layout

- `go-mod-ts-extras-mode.el` — the mode.
- `test/go-mod-ts-extras-mode-test.el` — ERT suite.
- `flake.nix` — the house Emacs flake part (`pkgs.emacsPackages.melpaBuild`)
  plus this package's two options: the gomod grammar for the build and the
  shortened lint prefix.

## Build and test

- `nix flake check` — the gate: package build, ERT, lint, treefmt.
- `nix build` — the package. Byte-compile warnings are errors.
- `nix fmt` — nixfmt through treefmt.
- `emacs --batch -L . -L test -l test/go-mod-ts-extras-mode-test.el -f
  ert-run-tests-batch-and-exit` — run the suite by hand.

Some tests need the `gomod` grammar and skip themselves when it is absent. The
flake lists the aggregated grammar in `buildRequires`, so the ERT phase and the
devShell see it through `treesit-extra-load-path`; a plain Emacs outside that
shell needs the grammar supplied by hand.

Do not hand-bump the version: the header's `Version:` is the truth and the part
appends `-unstable-<YYYY-MM-DD>` from the last commit date. The same header
carries the description, licence, homepage and maintainers.

## Rules

- `thing-at-point` for `url` returns nil for the `module` directive path, and nil
  for the original left-hand module path of a `replace` spec.
- A `replace` spec resolves to the replacement path and its version. It never
  resolves to the original version.
- `GOPRIVATE` matching follows Go `path.Match` semantics. The `*` wildcard does
  not match `/`.
- When set, `GOMODCACHE` overrides the default module-cache prefix. The override
  does not apply when `go-mod-ts-extras-pkg-file-prefix` holds an explicit value.
- Keep the package free of external runtime dependencies beyond Emacs itself.
- Keep `test/<unit>-test.el` free of `Package-Requires`. The lint gate points
  `package-lint-main-file` at the main file instead.
- Keep the metadata in the `;;; go-mod-ts-extras-mode.el` header: the flake reads
  description, licence, homepage and maintainers from it, so a copy in `flake.nix`
  would be a second truth.
- Keep the `;; Version:` header at the upstream value. The part appends
  `-unstable-<YYYY-MM-DD>` to it, because upstream holds no release yet. The date
  comes from the consumer's last commit, so never hardcode it.
- Keep the grammar out of `Package-Requires`. It is a build and test dependency
  of this minor mode, not something a user must install to load it, and the
  grammar has to be the aggregated `treesit-grammars.with-grammars` form or no
  Emacs looks in the right directory.
- Expose no `apps.default`. The package is an Elisp library with no executable.

## Conventions

- Prefix public symbols with `go-mod-ts-extras-` and internal helpers with
  `go-mod-ts-extras--`.
- Use `cl-lib` functions (`cl-loop`, `cl-letf`, and the rest). Do not use the
  deprecated `cl` counterparts.
- Put tests in `test/`, one file per source unit, named `<unit>-test.el`. Shared
  helpers stay in the test file or in `test/<name>-test-helper.el`. Name every
  `ert-deftest` with the `go-mod-ts-extras-` prefix.
