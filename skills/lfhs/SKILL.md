---
name: lfhs
description: >-
  Local FHS (LFHS) convention for project-local ignored files under `.local/` in a repository root. Use when choosing,
  configuring, documenting, or cleaning paths for local scripts, build output, language toolchains, `node_modules`,
  packages, coverage, generated docs, local specs, temporary files, or CLI tool outputs (such as `playwright-cli` or
  Bundler) inside a project, or when the user mentions `lfhs`. Do not activate for `~/.local` home-directory management
  or ordinary source edits unrelated to `.local/`.
---

# LFHS

LFHS organizes project-local, Git-ignored files under `<repo>/.local/` using names from the Filesystem Hierarchy Standard.
Keep the repository root clean of generated directories such as `pkg/`, `coverage/`, or `tmp/`.

## Directory Layout

Paths below are relative to the repository root.
Create only the directories that the project actually needs.

| Path | Purpose | Cleanup rule |
| --- | --- | --- |
| `.local/bin/` | Local development scripts (often added to `PATH` through `direnv`). | Author-owned. Ask before deletion. |
| `.local/lib/` | Helper libraries and modules consumed by `.local/bin/`. | Author-owned. Ask before deletion. |
| `.local/src/` | Larger compiled helper tools or local third-party checkouts (for example `.local/src/qpdf/`). | Rebuildable. Ask before deletion. |
| `.local/var/` | Generated state, language bundles, builds, packages, coverage, API docs, and retained evidence. | Rebuildable. Review cost and retained evidence first. |
| `.local/var/doc/` | Archived working documents and retained evidence. | Preserve history. Ask before deletion. |
| `.local/var/<lang>/` | Language-scoped tool output (for example `.local/var/ruby/`, `.local/var/js/`, `.local/var/python/`, `.local/var/c/`, `.local/var/cpp/`). | Rebuildable. |
| `.local/var/<os>-<arch>/` | Host-platform runtime layouts (for example `direnv` layouts under `.local/var/linux-x86_64/`). | Rebuildable per host. |
| `.local/var/tmp/` | Temporary artifacts that are expensive to regenerate and must survive `.local/tmp/` cleanup. | Rebuildable. Ask before deletion. |
| `.local/tmp/` | Strictly disposable scratch files, test PDFs, and temporary outputs. Group into subdirectories (for example `.local/tmp/toji/`) when files accumulate. | Safe to delete freely. |
| `.local/doc/` | Local development documents, specs, drafts, and agent notes not tracked in Git. | Author-owned. Ask before deletion. |
| `.local/srv/` | Local web or data service roots used during development. | Inspect before deletion. |
| `.local/etc/` | Rare local configuration for a specific project tool. | Author-owned. Ask before deletion. |

If `quad` is installed, use it to manage working documents in `.local/doc/` and their archives.

## Core Rules

- **Git ignore**: Unless a project explicitly tracks a specific subpath, ignore `/.local/` in `.gitignore`. Exclude `.local/**/*` in linters and formatters so generated files never fail checks.
- **No tracked sources**: Keep project source code, public documentation, test helpers, and versioned fixtures in Git, never under `.local/`.
- **No ad-hoc roots**: Put tool and scratch outputs inside the matching LFHS subdirectory (for example `.local/tmp/toji/` or `.local/var/ruby/pkg/`), never directly at `.local/<tool>/` or at the repository root.
- **Language scoping**: Group language-owned generated artifacts under `.local/var/<lang>/` (for example `.local/var/ruby/coverage`, `.local/var/ruby/doc/api`, `.local/var/ruby/pkg`, `.local/var/ruby/yardoc`).
- **Disposability tiers**: Use `.local/tmp/` only for outputs that anyone can delete without harm. If regeneration is slow or expensive, use `.local/var/tmp/` instead.
- **Redirect tool defaults**: Never let a tool create a default output folder (such as `.playwright-cli/`, `.bundle/`, `.direnv/`, `coverage/`, `pkg/`, or `tmp/`) outside `.local/`. Configure every required override before you run the tool.
- **Author-owned local files**: Although `.local/` as a whole is untracked, `.local/bin/`, `.local/lib/`, `.local/doc/`, and `.local/etc/` can hold unversioned scripts or notes. Never wipe `.local/` wholesale without explicit user approval.

## Required Tool Overrides

Some tools write automatic state or artifacts into the current working directory unless you redirect them. Never run these tools with their default output path inside an LFHS repository. Set the override before you start or attach a session. When a tool resolves paths relative to the current working directory, pass an absolute path anchored to the repository root (`git rev-parse --show-toplevel`).

If a command already created a stray default directory (such as `.playwright-cli/`), apply the override first. Then move or delete the stray directory before you continue.

| Tool | Default stray path | Required LFHS override |
| --- | --- | --- |
| `playwright-cli` | `.playwright-cli/` | `PLAYWRIGHT_MCP_OUTPUT_DIR="<repo>/.local/tmp/playwright-cli"` |
| npm | `node_modules/` | Install project dependencies in `.local/var/js/node_modules/`. See [Node.js dependencies](#nodejs-dependencies). |
| Bundler (`bundle`) | `.bundle/`, `vendor/bundle/` | `BUNDLE_PATH="<repo>/.local/var/ruby"` and `BUNDLE_APP_CONFIG="<repo>/.local/var/ruby"` |
| `direnv` | `.direnv/` | `direnv_layout_dir="$PWD/.local/var"` in `.envrc` |
| Build, coverage, and doc tools | `build/`, `dist/`, `pkg/`, `coverage/`, `doc/` | Point build/output flags and config to `.local/var/<lang>/...` |

### Node.js dependencies

Keep the package manifest and lockfile in Git. Use the project's setup command to install dependencies under
`.local/var/js/`. Do not link `node_modules` back into the source tree.

- **Installation** — For a single npm package, copy both manifests to a temporary directory under `.local/var/js/`.
  Run `npm ci --no-bin-links` there. Install the resulting `node_modules` in `.local/var/js/` only after success.
  Remove the temporary directory. A copied manifest above the build output can change ESM package resolution.
- **Resolution** — Run tools by their installed paths. Configure TypeScript type roots and declaration paths where
  needed. Node resolves bare ESM imports from the importing file's ancestors. Emit runnable code below
  `.local/var/js/` or resolve tooling from that location. `NODE_PATH` does not redirect ESM imports.
- **Verification** — Check setup, compilation, tests, and package consumption with no source-tree `node_modules`
  directory or symlink. If a workspace or framework requires a different layout, identify the constraint before
  changing its installation process.

### Playwright CLI

Before you open or attach any `playwright-cli` session, set `PLAYWRIGHT_MCP_OUTPUT_DIR` to the absolute path of `<repo>/.local/tmp/playwright-cli/`. Relative paths break when commands run from a subdirectory and leak `.playwright-cli/` or nested `.local/` folders into the checkout.

```sh
repo_root=$(git rev-parse --show-toplevel) &&
  PLAYWRIGHT_MCP_OUTPUT_DIR="$repo_root/.local/tmp/playwright-cli" playwright-cli open
```

Use the same root-anchored `.local/tmp/playwright-cli/` path (or the project's matching `.local/tmp/<topic>/` directory) for explicit capture flags such as `--filename=...`. Do not let `playwright-cli` write captures into the repository root or current working directory.

## Synced Checkouts and Large Toolchains

When a repository lives inside a synced folder (such as Dropbox), keep large SDKs, compiler toolchains, browser runtimes, and host-specific caches outside `.local/`.

- Place large SDKs and runtimes in standard platform home locations (for example `~/.local/share/` or `/Applications/`).
- Place volatile per-host build caches in standard cache locations (for example `~/.cache/<project>/` or `~/Library/Caches/<project>/`).
- Do not add symlinks inside `.local/` that point to external SDKs.
- Separate host-specific binaries inside `.local/var/<os>-<arch>/` so different operating systems or architectures do not overwrite each other.

## Project Documentation Pattern

In a project `AGENTS.md`, reference `lfhs` and list only the concrete `.local/` subpaths that the repository uses:

```markdown
## Local Layout

This repository follows `lfhs` under `.local/`.

- `.local/var/ruby/coverage`: SimpleCov reports.
- `.local/var/ruby/doc/api`: YARD HTML output.
- `.local/var/ruby/pkg`: Default gem packages and release manifest.
- `.local/tmp/playwright-cli`: Automatic Playwright CLI output.
- `.local/tmp/toji`: Disposable Toji integration PDFs.
```
