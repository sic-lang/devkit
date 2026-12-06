{
  imports = [
    ../checks
    ../setups
  ];

  perSystem =
    { config, pkgs, ... }:
    let
      # The function brings_no_content, which succeeds if Git merges two commits, the first two
      # arguments, without a conflict into the tree that the third argument names, and stops the
      # script on an error of Git.
      # Git merges them in an empty repository that reads the objects of the clone, with no
      # configuration, no attributes and no environment but PATH, so that those of the clone and of
      # the user, merge drivers included, cannot change the result.
      bringsNoContent = ''
        scratch=$(mktemp -d)
        trap 'rm -rf "$scratch"' EXIT
        objects=$(git rev-parse --path-format=absolute --git-path objects)
        format=$(git rev-parse --show-object-format)
        isolated() {
          env -i PATH="$PATH" GIT_DIR="$scratch" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
            GIT_ATTR_NOSYSTEM=1 git -c core.attributesFile=/dev/null "$@"
        }
        isolated init -q --bare --template= --object-format="$format"
        echo "$objects" >"$scratch/objects/info/alternates"
        brings_no_content() {
          local tree status=0
          tree=$(isolated merge-tree --write-tree --no-messages "$1" "$2") || status=$?
          if [ "$status" -gt 1 ]; then
            exit "$status"
          fi
          [ "$status" -eq 0 ] && [ "$tree" = "$3" ]
        }
      '';
      # The commit-msg hook rejects a commit that the commits check would refuse, before the commit
      # exists: one without the sign-off of its author, unless it is a merge that brings no content.
      # During a merge, MERGE_HEAD holds a line per merged commit, and the index the merge's tree.
      # It runs the contributor's programs, since its copy outside the Nix store cannot depend on
      # paths that the store may collect, so writeTextFile builds it, with the check of
      # writeShellApplication.
      hook = pkgs.writeTextFile {
        name = "commit-msg";
        executable = true;
        text = ''
          #!/usr/bin/env bash
          set -euo pipefail
          author=$(git var GIT_AUTHOR_IDENT | sed 's/ [0-9]* [-+][0-9]*$//')
          if git interpret-trailers --parse "$1" | grep -qxF "Signed-off-by: $author"; then
            exit 0
          fi
          ${bringsNoContent}
          heads=$(git rev-parse --git-path MERGE_HEAD)
          merged=()
          if [ -f "$heads" ]; then
            mapfile -t merged <"$heads"
          fi
          if [ "''${#merged[@]}" -eq 1 ] &&
            brings_no_content "$(git rev-parse HEAD)" "''${merged[0]}" "$(git write-tree)"; then
            exit 0
          fi
          echo "no Signed-off-by: $author, which git commit -s adds" >&2
          exit 1
        '';
        checkPhase = ''
          ${pkgs.stdenv.shellDryRun} "$target"
          ${pkgs.lib.getExe pkgs.shellcheck} "$target"
        ''
        + import ../commands/shfmt.nix pkgs "commit-msg";
      };
    in
    {
      devkit = {
        # The commits after a base, origin/main by default, up to a head, HEAD by default: each one
        # is signed off by its author, unless it is a merge of two commits that brings no content,
        # whose tree Git's merge of its parents gives without a conflict.
        checks.commits.command = config.devkit.mkCommand {
          name = "check-commits";
          text = ''
            # Replace refs could show other commits in place of those of the history, and grafts
            # other parents.
            # Git advises against a graft file each time it reads one, even an empty one.
            export GIT_NO_REPLACE_OBJECTS=1
            export GIT_GRAFT_FILE=/dev/null
            export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=advice.graftFileDeprecated \
              GIT_CONFIG_VALUE_0=false
            base=''${1:-origin/main}
            head=''${2:-HEAD}
            for ref in "$base" "$head"; do
              if ! git rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
                echo "$ref is not a commit of the clone: fetch it, or give the base and head" \
                  "as arguments" >&2
                exit 1
              fi
            done
            # A format of a commit, without the check of its signature that log.showSignature
            # would print.
            show() {
              git log -1 --no-show-signature --format="$1" "$2"
            }
            ${bringsNoContent}
            status=0
            # Each commit, followed by its parents.
            history=$(git rev-list --parents "$base..$head")
            # The commits that a shallow clone holds without their parents, which hide the commits
            # behind them.
            boundary=$(git rev-parse --git-path shallow)
            commits=$(cut -d " " -f 1 <<<"$history")
            if [ -f "$boundary" ] && grep -qFxf "$boundary" <<<"$commits"; then
              echo "the clone is shallow and misses commits after $base: fetch them with" \
                "git fetch --unshallow" >&2
              exit 1
            fi
            while read -r -a parents; do
              if [ "''${#parents[@]}" -eq 0 ]; then
                continue
              fi
              commit=''${parents[0]}
              author=$(show '%an <%ae>' "$commit")
              signoffs=$(show '%(trailers:key=Signed-off-by,valueonly,unfold)' "$commit")
              # The loop compares whole lines, so that an author on several lines matches none.
              signed=false
              while IFS= read -r signoff; do
                if [ "$signoff" = "$author" ]; then
                  signed=true
                fi
              done <<<"$signoffs"
              if "$signed"; then
                continue
              fi
              if [ "''${#parents[@]}" -eq 3 ]; then
                # Git merges two commits from their common ancestors, which a shallow clone may
                # hide.
                if [ -f "$boundary" ]; then
                  echo "$(show '%h %s' "$commit"): the clone is shallow and misses the history" \
                    "of its parents: fetch it with git fetch --unshallow" >&2
                  exit 1
                fi
                tree=$(git rev-parse "$commit^{tree}")
                if brings_no_content "''${parents[1]}" "''${parents[2]}" "$tree"; then
                  continue
                fi
              fi
              echo "$(show '%h %s' "$commit"): no Signed-off-by: $author" >&2
              status=1
            done <<<"$history"
            exit "$status"
          '';
        };
        setups.hooks = {
          description = "Copy the recommended Git hooks to the hooks of the clone";
          command = config.devkit.mkSetup {
            name = "setup-hooks";
            mode = "755";
            # Where Git looks for the hooks: .git/hooks, unless core.hooksPath says otherwise.
            directory = ''"$(git rev-parse --path-format=absolute --git-path hooks)"'';
            files.commit-msg = hook;
          };
        };
      };
    };
}
