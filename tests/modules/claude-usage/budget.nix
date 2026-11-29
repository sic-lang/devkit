{
  consumer,
  flakeModules,
  lib,
  pkgs,
  repository,
  ...
}:
let
  inherit (import ../../libs/claude-usage.nix) record timeZone;
  # The app claude-usage of a flake that imports the module and the module `settings`.
  appWith =
    settings:
    (consumer [
      flakeModules.claude-usage
      settings
    ]).apps.claude-usage.program;
  # The app with a budget that the consuming flake sets, whole or not.
  withBudget = appWith {
    perSystem.devkit.claude-usage.budget = {
      fiveHour = 62.5;
      sevenDay = 90;
    };
  };
  hour = 60 * 60;
  # The time from the record to the reset of each window, in seconds.
  # The seven-day window is then at half its length, where its budget is half its share.
  resets = {
    five_hour = hour;
    seven_day = 84 * hour;
  };
  # The used percentages of a record over the budget that the flake sets in both windows, but
  # within the budget by default.
  overSet = {
    five_hour = 75;
    seven_day = 48;
  };
  # Runs `app` on a record taken `age` seconds before, whose windows have the used percentages of
  # `used`, or on no record when `used` is null.
  # The case then fails unless the app printed `lines`, in which Bash expands $recorded, $five_hour
  # and $seven_day to the local times of the record and of the resets of its windows.
  case =
    name:
    {
      app ? withBudget,
      age ? 4 * 60 + 30,
      used,
      status ? 0,
      lines,
    }:
    repository {
      inherit name status;
      before = ''
        export TZ=${lib.escapeShellArg timeZone}
        recorded_at=$(($(date +%s) - ${toString age}))
        # The local time of the Unix epoch seconds $1, as the app shows it.
        show() { date -d "@$1" '+%a %H:%M'; }
        recorded=$(show "$recorded_at")
        five_hour=$(show $((recorded_at + ${toString resets.five_hour})))
        seven_day=$(show $((recorded_at + ${toString resets.seven_day})))
      ''
      + lib.optionalString (used != null) ''
        mkdir -p "${dirOf record}"
        ${lib.getExe pkgs.jq} -n --argjson recorded "$recorded_at" \
          --argjson used ${lib.escapeShellArg (builtins.toJSON used)} \
          --argjson resets ${lib.escapeShellArg (builtins.toJSON resets)} '
            {
              recorded_at: $recorded,
              rate_limits: (
                $used
                | with_entries(
                    .value = {used_percentage: .value, resets_at: ($recorded + $resets[.key])}
                  )
              )
            }
          ' >"${record}"
      '';
      command = app;
      after = ''
        cat >"$TMPDIR/expected" <<EOF
        ${lib.concatLines lines}EOF
        diff "$TMPDIR/expected" "$TMPDIR/output"
      '';
    };
in
lib.mapAttrs case {
  within = {
    used = {
      five_hour = 23.5;
      seven_day = 41.2;
    };
    lines = [
      "5h 23.5% until $five_hour, within its budget of 62.5%"
      "7d 41.2% until $seven_day, within its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
  five-hour-over = {
    used = {
      five_hour = 75;
      seven_day = 41.2;
    };
    status = 1;
    lines = [
      "5h 75% until $five_hour, over its budget of 62.5%"
      "7d 41.2% until $seven_day, within its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
  # The seven-day window is over its budget at the time of the record, but under its share.
  seven-day-over = {
    used = {
      five_hour = 23.5;
      seven_day = 50;
    };
    status = 1;
    lines = [
      "5h 23.5% until $five_hour, within its budget of 62.5%"
      "7d 50% until $seven_day, over its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
  equal = {
    used = {
      five_hour = 62.5;
      seven_day = 45;
    };
    lines = [
      "5h 62.5% until $five_hour, within its budget of 62.5%"
      "7d 45% until $seven_day, within its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
  # The record lacks the seven-day window, whose budget at the time of the record depends on the
  # window.
  lacks-window = {
    used.five_hour = 23.5;
    lines = [
      "5h 23.5% until $five_hour, within its budget of 62.5%"
      "7d has no measure in the record"
      "recorded $recorded, 4 min ago"
    ];
  };
  # The five-hour window reset an hour after the record, so its usage, over its budget, does not
  # fail the app.
  reset = {
    age = 2 * hour + 30;
    used = {
      five_hour = 75;
      seven_day = 41.2;
    };
    lines = [
      "5h has reset since the record"
      "7d 41.2% until $seven_day, within its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 2 h 0 min ago"
    ];
  };
  no-record = {
    used = null;
    status = 1;
    lines = [
      (
        "${record} is missing: the status line of a Claude Code session writes it after the first"
        + " response of the session"
      )
    ];
  };
  set-budget = {
    used = overSet;
    status = 1;
    lines = [
      "5h 75% until $five_hour, over its budget of 62.5%"
      "7d 48% until $seven_day, over its budget of 45%, 90% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
  default-budget = {
    app = appWith { };
    used = overSet;
    lines = [
      "5h 75% until $five_hour, within its budget of 100%"
      "7d 48% until $seven_day, within its budget of 50%, 100% smoothed over the week"
      "recorded $recorded, 4 min ago"
    ];
  };
}
