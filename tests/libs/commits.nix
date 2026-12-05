# The helpers that the test files of the commits module share.
{ lib, ... }:
rec {
  commit = "git commit -q --allow-empty";
  # A commit signed off by its author that writes its message into a file.
  change = file: message: ''
    echo ${lib.escapeShellArg message} >${file}
    git add ${file}
    ${commit} --signoff -m ${lib.escapeShellArg message}
  '';
  # A commit on the branch other, from topic, and one on topic, which change the files that the
  # arguments name.
  diverge = theirs: ours: ''
    git switch -q -c other
    ${change theirs "Change of another branch"}
    git switch -q topic
    ${change ours "Change"}
  '';
  branches = diverge "other" "topic";
  # Branches that change the same file, whose merge conflicts.
  conflicting = diverge "file" "file";
  # A merge of the branch other that changes a file that neither parent changes.
  changedMerge = ''
    git merge -q --no-commit other
    echo Change of the merge >merge
    git add merge
  '';
  # A merge of the branch other whose conflict the file's change resolves.
  resolution = ''
    if git merge -q other; then
      exit 1
    fi
    echo Resolution >file
    git add file
  '';
  # Commits on the branches other and another, from topic, and on topic, which change distinct
  # files.
  octopus = ''
    ${branches}
    git switch -q -c another other~
    ${change "another" "Change of a third branch"}
    git switch -q topic
  '';
}
