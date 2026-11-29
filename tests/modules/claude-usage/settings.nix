{
  consumer,
  flakeModules,
  lib,
  pkgs,
  repository,
  ...
}:
let
  inherit (flakeModules) claude-code claude-usage;
  # The settings that the claude-code module writes alone, those of the plugin.
  plugin = (consumer [ claude-code ]).files.".claude/settings.json".source;
  statusLine = {
    type = "command";
    command = "nix run '.#claude-usage-status-line'";
  };
  # Writes the settings with the setup of a flake that imports `modules`, then fails unless they
  # are those of the plugin with the status line.
  case =
    name: modules:
    repository {
      inherit name;
      command = (consumer modules).apps.setup-files.program;
      output = [ "created .claude/settings.json" ];
      after = ''
        ${lib.getExe pkgs.jq} -e --slurpfile plugin ${plugin} \
          --argjson statusLine ${lib.escapeShellArg (builtins.toJSON statusLine)} \
          '. == $plugin[0] + {$statusLine}' .claude/settings.json
      '';
    };
in
{
  writes = case "writes" [ claude-usage ];
  claude-code-once = case "claude-code-once" [
    claude-code
    claude-usage
  ];
}
