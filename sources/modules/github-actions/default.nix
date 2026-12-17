# devkit's flake, whose commit the generated workflow pins.
{ devkit }:
{ flake-parts-lib, lib, ... }:
let
  inherit (lib) mkOption types;
  inherit (import ../../lib.nix) repository;
in
{
  imports = [
    ../checks
    ../files
  ];

  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      inherit (config.devkit.github-actions) cache flakeChecksWorkflow settings;
      inherit (config.devkit.formats) yaml;
    in
    {
      options.devkit.github-actions.settings = mkOption {
        description = ''
          The workflow `.github/workflows/checks.yml`, which the module writes with devkit's own
          settings when it generates the workflow.
        '';
        type = yaml.type;
        default = { };
      };

      options.devkit.github-actions.flakeChecksWorkflow = mkOption {
        description = ''
          The reference to devkit's reusable workflow `flake-checks.yml` that the generated
          workflow `.github/workflows/checks.yml` calls, or null to generate no workflow.
          It defaults to the workflow at the commit of devkit that the flake locks, or to null if
          no commit holds that version of devkit.
        '';
        type = types.nullOr types.str;
        default =
          if devkit ? rev then
            "${repository}/.github/workflows/flake-checks.yml@${devkit.rev}"
          else
            lib.warn (
              "devkit is at a version that no commit holds, such as a working tree with changes,"
              + " so the github-actions module does not generate .github/workflows/checks.yml"
            ) null;
      };

      options.devkit.github-actions.cache = mkOption {
        description = ''
          The directories of build outputs that each job of a check restores before the check and
          saves after it, or null to cache nothing.
        '';
        type = types.nullOr (
          types.submodule {
            options.directories = mkOption {
              description = "The paths in the repository of the directories to cache.";
              type = types.nonEmptyListOf types.str;
            };
            options.keyFiles = mkOption {
              description = ''
                The paths in the repository of the files whose content the validity of the cached
                directories depends on, such as a lock file of the toolchain and a manifest of
                dependencies.
              '';
              type = types.nonEmptyListOf types.str;
            };
          }
        );
        default = null;
      };

      config.devkit = {
        github-actions.settings = lib.mkIf (flakeChecksWorkflow != null) {
          name = "Checks";
          # A trigger without settings is an empty mapping, to which a repository can add some.
          on = {
            merge_group = { };
            pull_request = { };
            push.branches = [ "main" ];
          };
          jobs.flake = {
            uses = flakeChecksWorkflow;
            # A reusable workflow takes no list as input, so each list is passed one path per line.
            "with" = lib.mkIf (cache != null) (
              lib.mapAttrs (_: lib.concatStringsSep "\n") {
                cache-directories = cache.directories;
                cache-key-files = cache.keyFiles;
              }
            );
          };
        };
        files.".github/workflows/checks.yml" = lib.mkIf (flakeChecksWorkflow != null) {
          source = yaml.generate "checks.yml" settings;
        };
        # Without files, actionlint also checks the workflows that Git does not track.
        checks.actionlint = (import ../checks/tracked-files.nix pkgs).check {
          pathspecs = [
            ".github/workflows/*.yaml"
            ".github/workflows/*.yml"
          ];
          command = "actionlint";
          packages = [ pkgs.actionlint ];
        };
      };
    }
  );
}
