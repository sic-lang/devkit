{
  consumer,
  flakeModules,
  lib,
  pkgs,
  repository,
  ...
}:
let
  inherit (consumer [ flakeModules.claude-usage ]) apps;
  jq = lib.getExe pkgs.jq;
  # The JSON that Claude Code passes to the status line, with `rateLimits` as its rate_limits, or
  # without rate_limits when `rateLimits` is null.
  mkInput =
    rateLimits:
    pkgs.writeText "input.json" (
      builtins.toJSON (
        {
          model = {
            id = "claude-opus-5-5";
            display_name = "Opus";
          };
          session_id = "abc123";
          workspace.current_dir = "/home/user/project";
        }
        // lib.optionalAttrs (rateLimits != null) { rate_limits = rateLimits; }
      )
    );
  fiveHour = {
    used_percentage = 23.5;
    # Saturday 2025-02-01 at 23:00 UTC.
    resets_at = 1738450800;
  };
  sevenDay = {
    used_percentage = 41.2;
    # Thursday 2025-02-06 at 16:00 UTC.
    resets_at = 1738857600;
  };
  bothWindows = mkInput {
    five_hour = fiveHour;
    seven_day = sevenDay;
  };
  withoutLimits = mkInput null;
  # The record in the state directory of a user without XDG_STATE_HOME.
  record = "$HOME/.local/state/devkit/claude-usage.json";
  # A record of an earlier refresh.
  earlier = pkgs.writeText "claude-usage.json" (
    builtins.toJSON {
      recorded_at = 1738400000;
      rate_limits.five_hour = {
        used_percentage = 10;
        resets_at = 1738420000;
      };
    }
  );
  # Runs the app on `input`, two hours east of UTC, in a time zone that needs no time zone
  # database.
  case =
    name:
    { input, ... }@arguments:
    repository (
      removeAttrs arguments [ "input" ]
      // {
        inherit name;
        command = "TZ='<+02>-2' ${apps.claude-usage-status-line.program} <${input}";
      }
    );
  # Fails unless the app printed `line` alone.
  shows = line: ''
    [ "$(cat "$TMPDIR/output")" = ${lib.escapeShellArg line} ]
  '';
in
lib.mapAttrs case {
  # The record replaces the earlier one, with the time of the record in whole seconds.
  both-windows = {
    input = bothWindows;
    before = ''
      install -D -m 644 ${earlier} "${record}"
      start=$(date +%s)
    '';
    after = shows "5h 24% until Sun 01:00 | 7d 41% until Thu 18:00" + ''
      ${jq} -e --slurpfile input ${bothWindows} --argjson start "$start" \
        --argjson end "$(date +%s)" '
          keys == ["rate_limits", "recorded_at"]
          and .rate_limits == $input[0].rate_limits
          and .recorded_at == (.recorded_at | floor)
          and $start <= .recorded_at and .recorded_at <= $end
        ' "${record}"
    '';
  };
  one-window = {
    input = mkInput { seven_day = sevenDay; };
    after = shows "7d 41% until Thu 18:00";
  };
  keeps-record = {
    input = withoutLimits;
    before = ''install -D -m 644 ${earlier} "${record}"'';
    after = ''cmp ${earlier} "${record}"'';
  };
  writes-none = {
    input = withoutLimits;
    after = shows "" + ''[ ! -e "${record}" ]'';
  };
  # The directory holds the record alone, with no temporary file left.
  creates-directory = {
    input = bothWindows;
    after = ''[ "$(ls -A "${dirOf record}")" = claude-usage.json ]'';
  };
  state-home = {
    input = bothWindows;
    before = ''export XDG_STATE_HOME="$TMPDIR/state"'';
    after = ''
      [ -f "$XDG_STATE_HOME/devkit/claude-usage.json" ]
      [ ! -e "${record}" ]
    '';
  };
}
