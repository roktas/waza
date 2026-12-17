---
name: quad
description: >-
  Discover and maintain project working documents across agents and sessions. Use for repository reviews, audits,
  re-reviews, fixes to recorded findings, implementation plans, TODOs, handoffs, specifications, dictionaries, and
  project notes (XRAY, PLAN, TODO, HOFF, SPEC, DICT, MEMO). Use when resuming or closing recorded work. A question about
  an approach, a code fragment, or current progress alone needs no file.
---

# Quad

Quad gives each type of project record a four-letter code.
Choose the record by the user's intent. Keep each fact in one place and refer to it from other records.

## Discovery

1. Read the applicable project instructions for document paths and scopes. Reuse the result within that scope.
2. Look for the relevant Markdown basename, regardless of case, in the Git index (`git ls-files`), the project root, and
   `.local/doc/`. Include tracked documents in custom directories. Exclude dependencies, fixtures, templates, and
   unrelated projects. Read enough of each candidate to identify its purpose and scope.
3. Reuse the matching active document. An application SPEC and a collection SPEC can coexist. If two active records cover the
   same kind and scope, report both and ask which to use. Never overwrite an unrelated record to free a name.
4. If creation depends on project practice, inspect nearby record names, project ignore rules, and direct entries in
   `.local/var/doc/`. Read archived content only when the task needs history. Avoid a recursive disk search.

### When to write

For a review, record only the applicable XRAY if allowed. A diagnosis alone creates no record.
An explicit file request or an item the user assigns to TODO authorizes that record. When authorized, record a settled
project term in DICT. For other requests, maintain an applicable record or create one if the project uses the
convention. Otherwise answer in chat. Suggest a record if the work needs to survive a session.

Treat these signs as evidence that the project uses the whole family, even for a kind it never used before.

- The project explicitly adopts Quad, or an archive name follows the convention below. An archived PLAN alone suffices
  to start a new XRAY for a review. Leave the archive intact.
- An XRAY or HOFF serves its expected purpose, even without frontmatter. Ignore rules that name several kinds including
  XRAY or HOFF also show deliberate use.
- A record has the expected metadata and structure, or several records form a consistent set, such as a project
  dictionary, implementation plan, and specification. A lone `.local/doc/dict.md` with canonical terms and definitions
  also suffices, even without frontmatter.

A generic TODO, a plain specification, empty directories, or a blanket ignore rule give insufficient evidence. A lone
ignore pattern for XRAY needs corroboration. A request for a review differs from a question about one line. A possible
future idea is not a TODO. Respect read-only and chat-only requests and all applicable edit restrictions. Discovery
alone never authorizes a migration, a rewrite, or a change to Git tracking.

## Placement

- **New local records.** If `.local/` exists, use `.local/doc/plan.md` and equivalent lowercase names in the same directory.
  Otherwise use `PLAN.md` and equivalent uppercase names in the root. Never create `.local/` to select a layout. Keep
  every root record in one file.
- **Existing records.** Preserve their paths. If local Quad use is evident under `.local/` and an untracked uppercase
  record remains at the root, report the mixed layout and ask before moving or reorganizing files. A root move always
  needs an explicit request or approval. Update affected links with an approved move.
- **Git.** Keep volatile records and archives ignored. Permanent records default to ignored. If the project tracks
  permanent records, prefer `doc/` for new shared ones. Preserve existing tracked paths. Report tracked volatile files
  and ask before changing their tracking. Never stage private notes.
- Before a local write, check the index and `git check-ignore`. If necessary, add only the exact root-anchored path to
  the file from `git rev-parse --git-path info/exclude`, unless project policy specifies another method. Make sure the
  exclusion works before writing. If it fails, report the conflict.

## Format and purpose

Start each managed Markdown file, including each SPEC part, with YAML frontmatter. Preserve the creation date. Set
`updated` when the content or state changes. Use calendar dates. Never invent missing history.

```yaml
---
state: active
created: 2026-12-15
updated: 2026-12-17
---
```

### Volatile records

- **XRAY** tracks findings through review, fixes, and re-review. Read [the review rules](references/xray.md) before
  recording a round or changing a finding. Keep fixes with their findings until a deliberate transfer.
- **PLAN** gives a goal and the order of implementation. Use numbered checkboxes or numbered steps with checklists.
  State how to tell when each step is done. Record dependencies and blockers where they affect the next step. Keep
  completed steps visible. A plan describes intent and cannot prove implementation.
- **TODO** holds independent actions as Markdown checkboxes. Group them under headings when helpful. Order carries no
  dependency. If execution order matters, transfer the sequence to PLAN and avoid a second checklist.
- **HOFF** helps the next agent resume. Under `Context`, summarize current work, uncommitted changes, and pending
  checks. Under `Next`, give the first concrete action. Use `Watch` for nonobvious hazards when needed. Refer to PLAN or
  XRAY by step or finding. Carry unresolved details into a replacement handoff.

### Permanent records

Use `draft` for proposals, `active` for current material, and `retired` for superseded material. Keep retired records.

- **SPEC** defines behavior, constraints, and invariants. Separate proposals from accepted rules. Outside the root, a
  large SPEC can use `spec.md` as the index and `spec/*.md` for coherent topics. Keep shared rules in the index.
- **DICT** defines project terms. Use the project's dictionary format. If none exists, list the terms alphabetically
  under `## Terms`. Give each term its canonical spelling in bold and a short definition. List synonyms to avoid
  when they could cause confusion. Put the behavior of the named concept in SPEC.
- **MEMO** preserves dated notes worth consulting later. Give each note a date and a topic. Record research,
  alternatives, and rationale here. Put binding decisions in SPEC, open work in PLAN or TODO, and session details in
  HOFF. Omit incidental conversation.

## Completion

When resuming, compare relevant records with the working tree, tests, and decisions. Correct stale entries as evidence
permits. Update related records as each item changes, including when a user says only “fix those.” Age alone never
changes state. Group unresolved discrepancies for the user.

Start volatile records as `active`. Mark them `completed` automatically when the evidence meets their condition.

- XRAY meets the [review closure rules](references/xray.md).
- PLAN meets all step criteria and its goal.
- TODO has no open items.
- HOFF has a successor who took over the work and retained all necessary context. Reading it alone is insufficient.

Use `abandoned` only on a user decision. Before closing, preserve lasting rules, terms, and rationale in SPEC, DICT, and
MEMO as applicable. Transfer outstanding commitments to their owners. If a required transfer lacks permission, leave the
record open and report what remains.

After closure, delete the ignored root record or move the record from `.local/doc/` to `.local/var/doc/<kind>-YYYYMMDDTHHMMSSZ.md`.
Use the lowercase kind and UTC closure time, for example `xray-20261217T093000Z.md`. Never overwrite an archive.
For a custom location, follow the project cleanup policy or ask. Respect move and deletion approvals, including
synced-folder rules. If cleanup needs consent, retain the closed file and report the pending action.
Never treat a closed file as active or erase it to start another task.
