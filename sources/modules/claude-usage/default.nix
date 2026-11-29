# devkit's flake, whose claude-code module this module imports.
{ devkit }:
{ flake-parts-lib, lib, ... }:
let
  inherit (lib) mkOption types;
  # The start of both apps: the path of the record, and the language of their lines.
  common = ''
    # The limits are those of the account, so the record lives outside the repositories.
    record=''${XDG_STATE_HOME:-$HOME/.local/state}/devkit/claude-usage.json
    # The weekdays are in English, the language of the lines.
    export LC_ALL=C
  '';
  # The jq filter that shows a time, in Unix epoch seconds, as a weekday and a time of the local
  # time zone.
  time = ''strflocaltime("%a %H:%M")'';
  # The jq program that prints the comparison of the record with the budget, $fiveHour and
  # $sevenDay, and fails when a window is over budget.
  comparison = ''
    # The percentage of the input, to one decimal place.
    def percent: (. * 10 | round) / 10 | "\(.)%";
    # The duration of the input, a number of seconds, in whole minutes, and in hours and minutes
    # from an hour on.
    def duration:
      . / 60
      | floor
      | if . < 60 then "\(.) min" else "\(. / 60 | floor) h \(. % 60) min" end;
    now as $now
    | .recorded_at as $recorded
    | (7 * 24 * 60 * 60) as $week
    # The time from the start of the window of the input to the record, bounded by 0 and the
    # length of the window.
    | def elapsed: $recorded - (.resets_at - $week) | [., 0] | max | [., $week] | min;
    # The comparison of the window of the input with budget, its budget at the time of the record:
    # whether the window is over budget, and its line, labeled $label, with $details after its
    # budget.
    def compare($label; budget; $details):
      if . == null then
        {line: "\($label) has no measure in the record"}
      elif .resets_at <= $now then
        {line: "\($label) has reset since the record"}
      else
        budget as $budget
        | (.used_percentage > $budget) as $over
        | (if $over then "over" else "within" end) as $verdict
        | {
            $over,
            line: "\($label) \(.used_percentage | percent) until \(.resets_at | ${time}),"
              + " \($verdict) its budget of \($budget | percent)\($details)"
          }
      end;
    [
      (.rate_limits.five_hour | compare("5h"; $fiveHour; "")),
      (
        .rate_limits.seven_day
        | compare(
            "7d";
            $sevenDay * elapsed / $week;
            ", \($sevenDay | percent) smoothed over the week"
          )
      )
    ]
    | .[].line,
      "recorded \($recorded | ${time}), \($now - $recorded | duration) ago",
      # The line of a window over budget already says so, and the failure adds no message.
      if any(.[]; .over) then "" | halt_error(1) else empty end
  '';
  # The option of the repository's share of a limit of the Claude subscription, as a percentage,
  # whole or not, and the whole limit by default.
  share =
    description:
    mkOption {
      inherit description;
      type = types.numbers.between 0 100;
      default = 100;
    };
in
{
  imports = [
    ../commands
    # The module of devkit's flake, so that a flake that imports it too gets it once.
    devkit.flakeModules.claude-code
  ];

  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      inherit (config.devkit) mkCommand;
      inherit (config.devkit.claude-usage) budget;
      statusLine = "claude-usage-status-line";
    in
    {
      options.devkit.claude-usage.budget = {
        fiveHour = share ''
          The repository's share of the limit of each five-hour window of the Claude subscription,
          as a percentage, which the app `claude-usage` compares with the usage of the window.
        '';
        sevenDay = share ''
          The repository's share of the limit of the seven-day window of the Claude subscription,
          as a percentage, which the app `claude-usage` smooths over the window: the budget grows
          linearly from 0 when the window starts to this share when it resets.
        '';
      };

      config.devkit.claude-code.settings.statusLine = {
        type = "command";
        # The quotes keep a shell with extended globbing from reading # as a glob operator.
        command = "nix run '.#${statusLine}'";
      };
      config.devkit.commands.${statusLine} = {
        description = "Record and show the usage of the Claude subscription";
        command = mkCommand {
          name = statusLine;
          packages = [ pkgs.jq ];
          text = common + ''
            input=$(cat)
            if jq -e .rate_limits <<<"$input" >/dev/null; then
              mkdir -p "''${record%/*}"
              # A rename replaces the record in one step, so that a reader never sees a partial one.
              temporary=$(mktemp "$record.XXXXXX")
              trap 'rm -f "$temporary"' EXIT
              jq -c '{recorded_at: (now | floor), rate_limits}' <<<"$input" >"$temporary"
              mv "$temporary" "$record"
            fi
            jq -r '
              def window($label):
                select(.)
                | (.resets_at | ${time}) as $reset
                | "\($label) \(.used_percentage | round)% until \($reset)";
              [(.rate_limits.five_hour | window("5h")), (.rate_limits.seven_day | window("7d"))]
              | join(" | ")
            ' <<<"$input"
          '';
        };
      };
      config.devkit.commands.claude-usage = {
        description = "Compare the recorded usage of the Claude subscription with the budget";
        command = mkCommand {
          name = "claude-usage";
          packages = [ pkgs.jq ];
          text = common + ''
            if [ ! -e "$record" ]; then
              echo "$record is missing: the status line of a Claude Code session writes it after" \
                "the first response of the session" >&2
              exit 1
            fi
            jq -r --argjson fiveHour ${lib.escapeShellArg (builtins.toJSON budget.fiveHour)} \
              --argjson sevenDay ${lib.escapeShellArg (builtins.toJSON budget.sevenDay)} \
              ${lib.escapeShellArg comparison} "$record"
          '';
        };
      };
    }
  );
}
