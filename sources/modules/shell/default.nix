{
  imports = [ ../checks ];

  perSystem =
    { pkgs, ... }:
    let
      indentSize = toString (import ../../lib.nix).indentSize;
      onScripts =
        command: package:
        (import ../checks/tracked-files.nix pkgs).check {
          pathspecs = [
            ".envrc"
            "*.sh"
          ];
          inherit command;
          packages = [ package ];
        };
    in
    {
      devkit.checks = {
        shellcheck = onScripts "shellcheck" pkgs.shellcheck;
        shfmt = onScripts "shfmt --indent ${indentSize} --diff" pkgs.shfmt;
      };
    };
}
