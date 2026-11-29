# devkit's flake, whose claude-code module this module imports.
{ devkit }:
let
  name = "claude-usage-status-line";
in
{
  imports = [
    ../commands
    # The module of devkit's flake, so that a flake that imports it too gets it once.
    devkit.flakeModules.claude-code
  ];

  perSystem =
    { config, pkgs, ... }:
    {
      devkit.claude-code.settings.statusLine = {
        type = "command";
        # The quotes keep a shell with extended globbing from reading # as a glob operator.
        command = "nix run '.#${name}'";
      };
      devkit.commands.${name} = {
        description = "Record and show the usage of the Claude subscription";
        command = config.devkit.mkCommand {
          inherit name;
          packages = [ pkgs.jq ];
          text = ''
            input=$(cat)
            # The limits are those of the account, so the record lives outside the repositories.
            record=''${XDG_STATE_HOME:-$HOME/.local/state}/devkit/claude-usage.json
            if jq -e .rate_limits <<<"$input" >/dev/null; then
              mkdir -p "''${record%/*}"
              # A rename replaces the record in one step, so that a reader never sees a partial one.
              temporary=$(mktemp "$record.XXXXXX")
              trap 'rm -f "$temporary"' EXIT
              jq -c '{recorded_at: (now | floor), rate_limits}' <<<"$input" >"$temporary"
              mv "$temporary" "$record"
            fi
            # The weekdays are in English, the language of the line.
            LC_ALL=C jq -r '
              def window($label):
                select(.)
                | (.resets_at | strflocaltime("%a %H:%M")) as $reset
                | "\($label) \(.used_percentage | round)% until \($reset)";
              [(.rate_limits.five_hour | window("5h")), (.rate_limits.seven_day | window("7d"))]
              | join(" | ")
            ' <<<"$input"
          '';
        };
      };
    };
}
