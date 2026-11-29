---
name: claude-usage
description: Record the usage of the Claude subscription, and show it in Claude Code's status line, with devkit's `claude-usage` module. Use this when setting up the status line in a repository, or when reading the recorded usage.
---

# claude-usage

The `claude-usage` module adds a [status line](https://code.claude.com/docs/en/statusline) to the Claude Code settings that the `claude-code` module generates, and imports that module.
At each refresh, the status line records the usage of the Claude subscription that Claude Code passes to it, and shows that usage.

## Set it up

These steps set up the module in a repository:

1. Import `inputs.devkit.flakeModules.claude-usage`, as the `devkit:adopt` skill shows.
2. Run `nix run .#setup-files`, which writes `.claude/settings.json`, and commit the file.
   When the repository has the file already, `nix run .#setup-files -- --force` rewrites it.
3. Run `nix run .#check-files`.

The settings run the command `nix run '.#claude-usage-status-line'`, which runs the app `claude-usage-status-line` of the clone's flake from any directory of the clone.
Claude Code runs it only once the clone is [trusted](https://code.claude.com/docs/en/statusline#workspace-trust-required).
It takes [precedence](https://code.claude.com/docs/en/settings#settings-precedence) over a status line in a contributor's user settings.

## What Claude Code passes

The app reads the JSON that Claude Code passes on its standard input at each [refresh of the status line](https://code.claude.com/docs/en/statusline#when-the-status-line-updates).
The usage is the field `rate_limits` of that JSON: for a subscriber, its windows `five_hour` and `seven_day` each give `used_percentage`, from 0 to 100, and `resets_at`, in Unix epoch seconds, and behind a Claude apps gateway, its window `spend_limit` gives the [spend limit](https://code.claude.com/docs/en/statusline#spend-limit-fields), which the record keeps and the status line does not show.
As [the documentation](https://code.claude.com/docs/en/statusline#available-data) says, Claude Code passes `rate_limits` only to the subscribers of claude.ai Pro, Max and Ultra, or behind a Claude apps gateway that sets a spend limit, and only after the first API response of the session.
Each window may be absent, and Claude Code drops a window once its `resets_at` has passed.

## What the status line shows

The status line shows, for each of the windows `five_hour` and `seven_day` that the JSON has, its used percentage, rounded, and its reset time, as a weekday and a time of the local time zone:

```text
5h 24% until Sun 01:00 | 7d 41% until Thu 18:00
```

With neither window, the line is empty, and the status line is blank.

## The record

At each refresh whose JSON has `rate_limits`, the app replaces the record, the file `devkit/claude-usage.json` of the [XDG state directory](https://specifications.freedesktop.org/basedir/latest/), `${XDG_STATE_HOME:-$HOME/.local/state}`.
It creates the directory when it is missing, and replaces the record in one step, so that a reader never reads a partial record.
A refresh whose JSON has no `rate_limits` leaves the record as it is.
The limits are those of the account, so the sessions of every repository that imports the module share the record.

The record is a JSON object with two fields:

- `recorded_at`: the time of the record, in Unix epoch seconds;
- `rate_limits`: the field `rate_limits` of the JSON, as Claude Code passes it.
