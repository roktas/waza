---
name: mint
description: >-
  Reset a pre-announcement or single-owner project so its Git history, releases, changelog, and in-house packages
  present a clean public start. Supports full repository history reset and anchored squash after a preserved release
  tag. Use only when the user explicitly invokes `mint`. Do not activate automatically for ordinary commits, releases,
  history cleanup, or repository maintenance.
---

# Mint

Reset a pre-announcement project so the repository, releases, changelog, and in-house packages look freshly started.
This skill applies only when the user explicitly invokes `mint`.

## Core Rule

Make the final state look as if the project started cleanly right now.
In anchored mode, make the final state look as if the target release landed right after the preserved baseline tag.

## Modes

Choose one mode with the user before you modify the repository:

- **Full mint**: Recreate `.git` with one root commit on the same remote. Remove pre-release tags and releases, then publish a clean release.
- **Anchored mint**: Keep history through a preserved baseline ref (for example `v0.42.0`). Squash later commits into one commit and remove only newer tags and releases.

Use the version in `VERSION` or the project's equivalent version source unless the user explicitly selects a different
target version. Treat approval to proceed as approval for the stated mode and version. If preserving an existing release
or an immutable registry conflicts with that version, resolve the mode or version with the user before rewriting history.

## Pre-Flight and Approval

CAUTION: Do not rewrite history, force-push, delete releases, or reset packages before the user approves the plan. These actions overwrite remote state.

1. Inspect `git status`, `git log`, `git branch -a`, `git tag`, configured remotes, and `gh release list`.
2. Inspect version files, `CHANGELOG.md`, release workflows, and related in-house packages (for example a Homebrew tap).
3. Determine whether the package exists on a public immutable registry (such as RubyGems, npm, PyPI, or crates.io).
4. Ask the user to approve the exact plan:
   - Selected mode (full mint, or anchored mint with the exact preserved ref)
   - Target version and commit message
   - Tags, releases, and extra remote branches to delete
   - In-house packages to reset and any public registry constraints

## Clean-Slate Audit

Complete all repository cleanup before you rewrite Git history.
Every fix belongs inside the clean minted commit.

- **Versions**: Align `VERSION`, package manifests, version constants, lockfiles, README install examples, and documentation to the target version.
- **Changelog**: Rewrite `CHANGELOG.md` and synced component changelogs for the target release dated today. Describe the current state directly. In full mint, remove pre-release iterations, `Unreleased` sections, and unpublished version headings. In anchored mint, apply the rules below.
- **Pre-release residue**: Remove migration notes, deprecation notices, compatibility shims, aliases, TODO items, WIP notices, and dead links left from unpublished iterations.
- **Local files**: Make sure that local files and secrets (for example `AGENTS.md`, `.agents/`, `.env`, `.local/`) remain ignored in `.gitignore` or `.git/info/exclude` and stay untracked.
- **Quality gates**: Run the project lint, test, documentation, and build commands. Commit all cleanup changes so the working tree is clean for tracked files.

### Changelog in Anchored Mode

1. Read the baseline changelog with `git show <baseline>:CHANGELOG.md`. Use the tag annotation and release records to
   identify which entries belong to the history you will keep.
2. Summarize the shipped changes since the baseline in one target release entry. List the target version first, then
   the baseline and any earlier releases you will keep. Keep verified release entries intact. If the baseline imports
   a different version series, describe its origin under the baseline heading. A first snapshot followed by the first
   release has exactly two version headings, for example `1.0.0` and `0.42.0`.
3. Before the dry run, compare the committed version headings with that list in order. Fix extra, missing, or duplicate
   headings before you proceed. Make sure that each entry describes its named release or snapshot and that synced copies match.

## Git History Mint

Run [scripts/git-mint](scripts/git-mint) from this skill directory while your working directory is inside the target repository.
The script is non-interactive and refuses dirty tracked files.
It stages only tracked files from `HEAD` and preserves `.git/info` and local Git configuration.
If local commit creation fails, the script restores `.git`.

1. Run a dry run first. Review the printed plan:

```bash
# Full mint (reuses existing root commit subject unless -m is given)
<skill-dir>/scripts/git-mint --dry-run

# Anchored mint (requires -m)
<skill-dir>/scripts/git-mint --after v0.42.0 -m "feat: release 1.0.0" --dry-run
```

2. Run the local history rewrite without `--push`:

```bash
# Full mint
<skill-dir>/scripts/git-mint -m "chore: initial commit"

# Anchored mint
<skill-dir>/scripts/git-mint --after v0.42.0 -m "feat: release 1.0.0"
```

3. Inspect `git log --oneline --decorate`, `git status --short`, and `git ls-files`. Make sure that local untracked files stayed out of Git.
   In anchored mint, push only after the version headings from `git show HEAD:CHANGELOG.md` match the expected list.
4. Push the rewritten branch to the remote:

```bash
git push --force --set-upstream origin <branch>
```

5. If the user approved branch cleanup, pass `--push --purge-branches` or delete each extra remote branch explicitly.

If the repository uses submodules or a linked worktree, stop full mint and handle `.git` replacement with the user.

## Releases and Tags

1. List all tags (`git tag`) and GitHub releases (`gh release list`).
2. In full mint, delete every old GitHub release and every obsolete local and remote tag:

```bash
gh release delete <tag> --yes --cleanup-tag
git tag -d <tag>
git push origin --delete refs/tags/<tag>
```

3. In anchored mint, delete only releases and tags newer than the preserved baseline. Never delete or move the preserved baseline tag or release.
4. Wait until CI passes on the minted commit.
5. Create the clean release tag and GitHub release through the repository release workflow.

## Packages

Separate owner-controlled in-house packages from public immutable registries.

### In-house packages

In-house packages (for example a personal Homebrew tap) have no external users, so clean version numbers take priority over upgrade compatibility.

1. Reset the package definition directly to the minted target version without artificial version bumps.
2. Remove stale pre-built `bottle` blocks and obsolete release assets for the old archive.
3. Update the source archive URL and SHA-256 checksum to match the newly minted release tarball.
4. Synchronize runtime dependencies and resources with the minted repository.
5. Run package style, build, and smoke tests (for example `brew style` and install tests) and publish the updated formula cleanly.

Unless the user explicitly asks, do not rewrite the Git history of the tap repository.

### Public registries

Public registries (RubyGems, npm, PyPI, crates.io, Go module proxy) treat published versions as immutable or cached by external users.

1. Never overwrite, delete and reuse, or silently replace a version that already exists on a public registry.
2. If the target version already exists on a public immutable registry, agree on a higher version with the user before rewriting history.

## Final Audit

Before you finish, make sure that every item below holds:

1. `git log --oneline --decorate` shows only the minted root commit, or the preserved baseline followed by the single minted release commit.
2. `git status --short` and `git ls-files` show a clean tracked tree with no leaked local files.
3. `git tag` and `gh release list` show only the intended release tags and archives.
4. CI workflows pass on the minted commit and tag.
5. Updated in-house package checksums match the live release archive and pass package tests.
