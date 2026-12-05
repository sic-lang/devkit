{
  consumer,
  flakeModules,
  lib,
  repository,
  ...
}@args:
let
  inherit (consumer [ flakeModules.commits ]) apps;
  inherit (import ../../libs/commits.nix args)
    branches
    changedMerge
    commit
    conflicting
    octopus
    resolution
    ;
  case =
    name:
    {
      flags ? "",
      before ? "",
      command ? "git commit -q --allow-empty -m Change ${flags}",
      ...
    }@arguments:
    repository (
      removeAttrs arguments [ "flags" ]
      // {
        inherit name command;
        # The sandbox has no /usr/bin/env, which the hook's shebang names.
        before = ''
          git config user.name "A U Thor"
          git config user.email author@example.com
          ${apps.setup-hooks.program}
          patchShebangs --build "$(git rev-parse --git-path hooks)/commit-msg"
          ${before}
        '';
      }
    );
  # The commit that the hook rejected does not exist.
  rejected = {
    status = 1;
    after = "if git rev-parse -q --verify HEAD; then exit 1; fi";
  };
  # A clone with the branch topic from a commit signed off by its author.
  clone = ''
    ${commit} --signoff -m Base
    git switch -q -c topic
  '';
  # A merge, whose commit exists only if the hook accepts it.
  merge =
    {
      before,
      command ? "git commit -q --no-edit",
      accepted ? false,
    }:
    {
      before = clone + before;
      inherit command;
    }
    // (
      if accepted then
        { after = "git rev-parse -q --verify HEAD^2"; }
      else
        {
          status = 1;
          output = [ "no Signed-off-by: A U Thor <author@example.com>, which git commit -s adds" ];
          after = "if git rev-parse -q --verify HEAD^2; then exit 1; fi";
        }
    );
in
lib.mapAttrs case {
  signed-off.flags = "--signoff";
  # A trailer's value may continue on an indented line.
  folded-sign-off.flags = ''-m "$(printf 'Signed-off-by: A U Thor\n <author@example.com>')"'';
  no-sign-off = rejected // {
    output = [ "no Signed-off-by: A U Thor <author@example.com>, which git commit -s adds" ];
  };
  sign-off-of-someone-else = rejected // {
    flags = ''--trailer "Signed-off-by: Someone Else <else@example.com>"'';
    output = [ "no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # git commit --signoff signs off as the committer, who is not the author here.
  sign-off-of-the-committer = rejected // {
    flags = ''--signoff --author "Someone Else <else@example.com>"'';
    output = [ "no Signed-off-by: Someone Else <else@example.com>" ];
  };
  # A value that starts with the author's ident, but holds more, is not the author's sign-off.
  sign-off-with-more = rejected // {
    flags = ''--trailer "Signed-off-by: A U Thor <author@example.com>x"'';
    output = [ "no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # A merge that brings no content needs no sign-off, as when GitHub merges a pull request.
  merge-without-sign-off = merge {
    before = branches;
    command = "git merge -q --no-edit other";
    accepted = true;
  };
  merge-with-a-change-without-sign-off = merge { before = branches + changedMerge; };
  conflict = merge {
    before = conflicting + resolution;
    command = "git commit -q --no-edit --signoff";
    accepted = true;
  };
  conflict-without-sign-off = merge { before = conflicting + resolution; };
  # Git merges only two commits without a conflict, so a merge of more needs a sign-off.
  octopus-merge-without-sign-off = merge {
    before = octopus;
    command = "git merge -q --no-edit other another";
  };
  # The attributes of the clone do not change the merge that the hook computes: a union merge driver
  # resolves the conflict here.
  attributes-of-the-clone = merge {
    before = ''
      echo "file merge=union" >.git/info/attributes
      ${conflicting}
    '';
    command = "git merge -q --no-edit other";
  };
}
