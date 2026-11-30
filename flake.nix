{
  description = "pkg.go.dev extras for go-mod-ts-mode";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      # One nixpkgs closure, so the formatter shares the package set.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The house Emacs package build, ERT run, lint gate and formatter.
    common.url = "github:nagy/common";
  };

  outputs =
    inputs@{
      flake-parts,
      treefmt-nix,
      common,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        treefmt-nix.flakeModule
        common.flakeModules.treefmt
        common.flakeModules.emacs
      ];

      # The grammar is an ELF library, so every output stays tied to the
      # platform it was built on.  Extend the list after a real build on
      # another system.
      systems = [ "x86_64-linux" ];

      perSystem =
        { pkgs, ... }:
        {
          # Version, description, licence, homepage and maintainers come from
          # the header of go-mod-ts-extras-mode.el.  The ERT suite runs inside
          # the package build, and the package is also `checks.go-mod-ts-extras-mode',
          # which is what `nix flake check' gates.
          nagy.emacs = {
            enable = true;
            src = ./.;
            name = "go-mod-ts-extras-mode";

            # The grammar is for the build and the suite alone: the package
            # declares no runtime dependency beyond Emacs, and a user in a
            # go-mod-ts-mode buffer has the gomod grammar already.  The
            # aggregated form is the only one a wrapped Emacs can see, because
            # an individual `tree-sitter-*' derivation keeps its library in
            # `parser/' and only the wrapper fills `treesit-extra-load-path'.
            # Without it every grammar-dependent test skips itself and the gate
            # proves nothing.
            buildRequires = [
              (pkgs.emacsPackages.treesit-grammars.with-grammars (grammars: [
                grammars.tree-sitter-gomod
              ]))
            ];

            # The modes under test use the shorter `go-mod-ts-extras-' prefix,
            # which package-lint cannot derive from the file name.
            lint.prefixes = [ "go-mod-ts-extras" ];
          };
        };
    };
}
