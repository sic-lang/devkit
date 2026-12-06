---
name: commits
description: Check that every commit of a branch that brings content is signed off by its author, and install a Git hook that rejects such a commit without its author's sign-off, with devkit's `commits` module. Use this when setting up the commits check or the hook, or when the check or the hook fails.
---

# commits

The `commits` module checks the commits of a branch, from its base to its head.
It also provides a `commit-msg` hook that rejects a commit that the check would refuse before Git creates it.

## Set it up

These steps set up the module in a repository:

1. Import `inputs.devkit.flakeModules.commits`, as the [`devkit:adopt`](../adopt/SKILL.md) skill shows.
2. Run `nix run .#setup-hooks` to install the hook.
3. Run `nix run .#check-commits`.

## What the check requires

`nix run .#check-commits -- <base> <head>` checks the commits after `<base>` up to `<head>`.
`<base>` is `origin/main` by default, and `<head>` is `HEAD`.
The check fails if the clone lacks either of them, or if it is shallow and misses commits between them or the history of the parents of a merge that it checks.
It requires that every commit has a `Signed-off-by` trailer equal to its author's name and email, except a merge that brings no content.
A merge brings no content when it has two parents and [`git merge-tree --write-tree`](https://git-scm.com/docs/git-merge-tree) merges them without a conflict into the tree of the merge, as when GitHub merges a pull request.
Git merges them with its default configuration and no attributes, so that the configuration and the attributes of the clone and of the user cannot change the result.
A merge that resolves a conflict, that changes the result of Git's merge, or that has more than two parents needs the sign-off of its author.

The author commits with `git commit --signoff`.

A pull request's workflow gives the check the base and the head of the pull request, and fetches the history of both, as [devkit's reusable workflow](https://github.com/sic-lang/devkit/blob/main/.github/workflows/flake-checks.yml) does.

## The hook

`nix run .#setup-hooks` installs the `commit-msg` hook in the clone.
It accepts a merge that brings no content without a sign-off, as the check does.
The hook needs Bash, the core utilities, `grep`, `sed` and Git 2.38 or later, the first version with `git merge-tree --write-tree`, on the contributor's `PATH`.
