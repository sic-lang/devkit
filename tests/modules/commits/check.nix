{
  consumer,
  flakeModules,
  lib,
  pkgs,
  repository,
  ...
}@args:
let
  inherit (consumer [ flakeModules.commits ]) apps;
  inherit (import ../../libs/commits.nix args)
    branches
    change
    changedMerge
    commit
    conflicting
    octopus
    resolution
    ;
  # A clone whose origin/main is a commit signed off by its author, with the branch topic from it.
  clone = ''
    git config user.name "A U Thor"
    git config user.email author@example.com
    ${commit} --signoff -m Base
    git update-ref refs/remotes/origin/main HEAD
    git switch -q -c topic
  '';
  # A clone of the branch topic and of origin/main, each with its last commit only.
  shallow = ''
    git clone -q --depth 1 --branch topic "file://$PWD" ../shallow
    cd ../shallow
    git fetch -q --depth 1 origin refs/remotes/origin/main:refs/remotes/origin/main
  '';
  # An SSH key that signs the commits, and whose signatures git log checks and shows.
  signing =
    let
      ssh-keygen = lib.getExe' pkgs.openssh "ssh-keygen";
    in
    ''
      ${ssh-keygen} -q -t ed25519 -N "" -C "" -f "$TMPDIR/key"
      echo "author@example.com $(cat "$TMPDIR/key.pub")" >"$TMPDIR/signers"
      git config gpg.format ssh
      git config gpg.ssh.program ${ssh-keygen}
      git config gpg.ssh.allowedSignersFile "$TMPDIR/signers"
      git config user.signingKey "$TMPDIR/key"
      git config log.showSignature true
    '';
  case =
    name:
    {
      before ? "",
      ...
    }@arguments:
    repository (
      arguments
      // {
        inherit name;
        command = apps.check-commits.program;
        before = clone + before;
      }
    );
in
lib.mapAttrs case {
  # A check that passes prints nothing.
  signed-off = {
    before = "${commit} --signoff -m Change";
    after = ''test ! -s "$TMPDIR/output"'';
  };
  no-sign-off = {
    before = "${commit} -m Change";
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  sign-off-of-someone-else = {
    before = ''${commit} --trailer "Signed-off-by: Someone Else <else@example.com>" -m Change'';
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # git commit --signoff signs off as the committer, who is not the author here.
  sign-off-of-the-committer = {
    before = ''${commit} --signoff --author "Someone Else <else@example.com>" -m Change'';
    status = 1;
    output = [ "Change: no Signed-off-by: Someone Else <else@example.com>" ];
  };
  # A trailer's value may continue on an indented line.
  folded-sign-off.before = ''
    ${commit} -m Change -m "$(printf 'Signed-off-by: A U Thor\n <author@example.com>')"
  '';
  # A value that starts with the author's ident, but holds more, is not the author's sign-off.
  sign-off-with-more = {
    before = ''${commit} --trailer "Signed-off-by: A U Thor <author@example.com>x" -m Change'';
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  author-under-another-key = {
    before = ''${commit} --trailer "Co-authored-by: A U Thor <author@example.com>" -m Change'';
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # With log.showSignature, git log prints the signature's check before the format, in the author
  # and in the sign-offs alike.
  no-sign-off-with-show-signature = {
    before = ''
      ${signing}
      ${commit} --gpg-sign -m Change
    '';
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  signed-off-with-show-signature.before = ''
    ${signing}
    ${commit} --gpg-sign --signoff -m Change
  '';
  merge-of-the-base.before = ''
    ${commit} --signoff -m Change
    git switch -q --detach origin/main
    ${commit} --signoff -m "Change of the base"
    git update-ref refs/remotes/origin/main HEAD
    git switch -q topic
    git merge -q --no-edit --signoff origin/main
  '';
  merge-of-another-branch.before = ''
    ${branches}
    git merge -q --no-edit --signoff other
  '';
  # A merge that brings no content needs no sign-off, as when GitHub merges a pull request.
  merge-of-the-base-without-sign-off.before = ''
    ${commit} --signoff -m Change
    git switch -q --detach origin/main
    ${commit} --signoff -m "Change of the base"
    git update-ref refs/remotes/origin/main HEAD
    git switch -q topic
    git merge -q --no-edit origin/main
  '';
  merge-of-another-branch-without-sign-off.before = ''
    ${branches}
    git merge -q --no-edit other
  '';
  merge-with-a-change.before = ''
    ${branches}
    ${changedMerge}
    git commit -q --no-edit --signoff
  '';
  merge-with-a-change-without-sign-off = {
    before = ''
      ${branches}
      ${changedMerge}
      git commit -q --no-edit
    '';
    status = 1;
    output = [ "Merge branch 'other' into topic: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  conflict.before = ''
    ${conflicting}
    ${resolution}
    git commit -q --no-edit --signoff
  '';
  conflict-without-sign-off = {
    before = ''
      ${conflicting}
      ${resolution}
      git commit -q --no-edit
    '';
    status = 1;
    output = [ "Merge branch 'other' into topic: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  octopus-merge.before = ''
    ${octopus}
    git merge -q --no-edit --signoff other another
  '';
  # Git merges only two commits without a conflict, so a merge of more needs a sign-off.
  octopus-merge-without-sign-off = {
    before = ''
      ${octopus}
      git merge -q --no-edit other another
    '';
    status = 1;
    output = [ "Merge branches 'other' and 'another' into topic: no Signed-off-by" ];
  };
  # The attributes and the configuration of the clone and of the user do not change the merge that
  # the check computes: a union merge driver resolves the conflict here, and the lack of rename
  # detection would make a conflict of a clean merge.
  attributes-of-the-clone = {
    before = ''
      echo "file merge=union" >.git/info/attributes
      ${conflicting}
      git merge -q --no-edit other
    '';
    status = 1;
    output = [ "Merge branch 'other' into topic: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  attributes-of-the-user = {
    before = ''
      echo "file merge=union" >"$TMPDIR/attributes"
      git config --global core.attributesFile "$TMPDIR/attributes"
      ${conflicting}
      git merge -q --no-edit other
    '';
    status = 1;
    output = [ "Merge branch 'other' into topic: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  configuration-of-the-clone.before = ''
    ${change "file" "Original"}
    git switch -q -c other
    ${change "file" "Change of another branch"}
    git switch -q topic
    git mv file moved
    ${commit} --signoff -m Move
    git merge -q --no-edit other
    git config merge.renames false
  '';
  # The commits from a base to a head that the arguments give, as in a pull request, with no
  # origin/main and a commit after the head that would fail.
  base-and-head = {
    before = ''
      git tag base
      ${commit} --signoff -m Change
      git tag head
      ${commit} -m Later
      git update-ref -d refs/remotes/origin/main
    '';
    arguments = [
      "base"
      "head"
    ];
  };
  base-only = {
    before = ''
      git tag base
      ${commit} --signoff -m Change
      git update-ref -d refs/remotes/origin/main
      ${commit} -m Later
    '';
    arguments = [ "base" ];
    status = 1;
    output = [ "Later: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # A shallow clone, such as a workflow's checkout, may lack the base, which would hide the commits.
  no-origin-main = {
    before = ''
      ${commit} -m Change
      git update-ref -d refs/remotes/origin/main
    '';
    status = 1;
    output = [ "origin/main is not a commit of the clone" ];
  };
  # The deepest commits of a shallow clone have no parents, which hides the commits and the merges
  # behind them.
  shallow-unsigned = {
    before = ''
      ${commit} -m Change
      ${shallow}
    '';
    status = 1;
    output = [ "the clone is shallow" ];
  };
  shallow-merge-of-another-branch = {
    before = ''
      git switch -q -c other
      ${commit} -m "Change of another branch"
      git switch -q topic
      git merge -q --no-edit --signoff other
      ${shallow}
    '';
    status = 1;
    output = [ "the clone is shallow" ];
  };
  # A shallow clone that holds every commit after the base hides none.
  shallow-complete.before = ''
    ${commit} --signoff -m Change
    git clone -q --depth 2 --branch topic "file://$PWD" ../shallow
    cd ../shallow
    git fetch -q --depth 1 origin refs/remotes/origin/main:refs/remotes/origin/main
  '';
  # Git merges two commits from their common ancestors, which a shallow clone may hide even when it
  # holds every commit after the base.
  shallow-merge-without-sign-off = {
    before = ''
      ${branches}
      git merge -q --no-edit other
      git clone -q --depth 3 --branch topic "file://$PWD" ../shallow
      cd ../shallow
      git fetch -q --depth 1 origin refs/remotes/origin/main:refs/remotes/origin/main
    '';
    status = 1;
    output = [ "into topic: the clone is shallow and misses the history of its parents" ];
  };
  missing-base = {
    before = "${commit} -m Change";
    arguments = [ "missing" ];
    status = 1;
    output = [ "missing is not a commit of the clone" ];
  };
  missing-head = {
    before = "${commit} -m Change";
    arguments = [
      "origin/main"
      "missing"
    ];
    status = 1;
    output = [ "missing is not a commit of the clone" ];
  };
  # A ref may name another object than a commit, such as a tree.
  tree-base = {
    before = "${commit} -m Change";
    arguments = [ "HEAD^{tree}" ];
    status = 1;
    output = [ "HEAD^{tree} is not a commit of the clone" ];
  };
  tree-head = {
    before = "${commit} -m Change";
    arguments = [
      "origin/main"
      "HEAD^{tree}"
    ];
    status = 1;
    output = [ "HEAD^{tree} is not a commit of the clone" ];
  };
  # A commit that git cannot read stops the check, rather than leaving the commits behind it unseen.
  missing-object = {
    before = ''
      ${commit} --signoff -m Change
      git switch -q --detach origin/main
      ${commit} --signoff -m "Change of the base"
      merged=$(git rev-parse HEAD)
      git update-ref refs/remotes/origin/main HEAD
      git switch -q topic
      git merge -q --no-edit --signoff origin/main
      git switch -q --detach origin/main
      ${commit} --signoff -m "Later change of the base"
      git update-ref refs/remotes/origin/main HEAD
      git switch -q topic
      rm ".git/objects/''${merged:0:2}/''${merged:2}"
    '';
    status = 128;
  };
  # A replace ref would show git another commit in place of the one in the history.
  replaced = {
    before = ''
      ${commit} -m Change
      signoff="Signed-off-by: A U Thor <author@example.com>"
      signed=$(git commit-tree -p HEAD^ -m Change -m "$signoff" HEAD^{tree})
      git replace HEAD "$signed"
    '';
    status = 1;
    output = [ "Change: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # A graft would give a commit other parents than those of the history.
  grafted = {
    before = ''
      ${commit} -m Unsigned
      ${commit} --signoff -m Signed
      echo "$(git rev-parse HEAD) $(git rev-parse origin/main)" >.git/info/grafts
    '';
    status = 1;
    output = [ "Unsigned: no Signed-off-by: A U Thor <author@example.com>" ];
  };
  # A pull request with no commit after its base, such as one that its base merged.
  no-commits.arguments = [
    "origin/main"
    "origin/main"
  ];
}
