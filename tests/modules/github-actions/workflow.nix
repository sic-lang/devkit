# The generated workflow, with and without a cache, passes the check of the module and that of the
# yaml module, which checks every YAML file.
{
  consumer,
  flakeModules,
  lib,
  repository,
  ...
}:
let
  checks = [
    "actionlint"
    "yamllint"
  ];
  # The cases of the workflow that the modules `modules` generate, named after the check with
  # `suffix`.
  cases =
    suffix: modules:
    let
      inherit
        (consumer (
          [
            flakeModules.github-actions
            flakeModules.yaml
          ]
          ++ modules
        ))
        apps
        ;
      case =
        check:
        lib.nameValuePair "${check}${suffix}" (repository {
          name = "${check}${suffix}";
          before = import ../../libs/setup-tracked.nix apps;
          command = apps."check-${check}".program;
        });
    in
    lib.listToAttrs (map case checks);
in
cases "" [ ]
// cases "-cache" [
  {
    perSystem.devkit.github-actions.cache = {
      directories = [
        "a/.lake"
        "b/.lake"
      ];
      keyFiles = [
        "a/lake-manifest.json"
        "a/lean-toolchain"
      ];
    };
  }
]
