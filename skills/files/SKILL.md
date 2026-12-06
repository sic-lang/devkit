---
name: files
description: Generate a repository-specific file, such as a tool's configuration, with devkit's `files` module. Use this when a repository needs a generated file that no devkit module provides.
---

# files

The `files` module writes generated files into the repository.
The repository commits them, so that editors, GitHub and fresh clones all see the same files as the checks.
A setup and a check handle them:

- `nix run .#setup-files` writes them.
  It keeps any existing file that differs from the generated one, unless given `--force`.
- `nix run .#check-files` fails if a file is missing or differs from the generated one, and shows the difference.
  To change a generated file, change its source in `devkit.files`, then run `nix run .#setup-files -- --force`.
- Neither touches a file that is no longer generated: delete it by hand.

## Generate a configuration

A configuration file is built from a Nix value, so that an option of its type can merge the values of several modules.
`devkit.formats.json` and `devkit.formats.yaml` work like nixpkgs' [`pkgs.formats`](https://nixos.org/manual/nixos/unstable/#sec-settings-nix-representable), with their types, and write with [yq](https://github.com/mikefarah/yq) at the indentation of [devkit's library](https://github.com/sic-lang/devkit/blob/main/sources/lib.nix).
yq indents the sequences of a mapping, as the check of the [`yaml`](../yaml/SKILL.md) module requires, but neither wraps a long value nor quotes a string such as `on` that YAML 1.1 reads as a Boolean, so the check still refuses such a value.
A format that devkit does not give comes from `pkgs.formats` itself, as the [`editorconfig`](../editorconfig/SKILL.md) module does for INI.
`devkit.files.<path>.source` takes the built file, which devkit copies as it is.
This example writes a JSON file:

```nix
perSystem =
  { config, ... }:
  {
    devkit.files."example.json".source = config.devkit.formats.json.generate "example.json" {
      a = 1;
    };
  };
```

## Share a value

A value that generated files share is a constant of [devkit's library](https://github.com/sic-lang/devkit/blob/main/sources/lib.nix).
A repository reads it as `inputs.devkit.lib.<name>` and puts it in the value of a configuration.
The value then has one source, and no repository can change it.
