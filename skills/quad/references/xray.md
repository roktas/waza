# Review rounds and findings

State the scope in the title or opening lines. Give each review or re-review a new round number. Record the date,
reviewer, scope changes, and revision when known. Identify uncommitted work explicitly. A different agent can continue
the same record. The same agent can perform a separate verification round.

```markdown
# Import review

## Rounds

- R1 · 2026-12-15 · Codex · a41bc92
- R2 · 2026-12-16 · Claude · bf3102a
- R3 · 2026-12-17 · Codex · c920dd1

## X01 · high · reopened · Partial writes

A failed import can destroy the original destination in `lib/import.rb:84`. The destination must survive all failures.

- R1 · Opened. Malformed input left a partial file.
- Fixed in bf3102a. The importer now writes to a temporary file.
- R2 · Verified with malformed input.
- R3 · Reopened. A failed rename still removes the destination.
```

Give each new finding a stable ID, severity (`critical`, `high`, `medium`, or `low`), current state, and short title.
Describe the problem and its effect. Include a location and acceptance criterion when useful. Append a reason or
evidence for each transition in chronological order. Preserve earlier entries and IDs.

| State       | Evidence                                                                                           |
| ----------- | -------------------------------------------------------------------------------------------------- |
| `open`      | The reviewer identifies a new problem.                                                             |
| `fixed`     | A change addresses it. Record the change and any tests. Verification is pending.                   |
| `verified`  | A later review round checks the original failure against the current work and records the result.  |
| `reopened`  | A fix falls short or the same problem recurs. Keep its ID. A subsequent fix returns it to `fixed`. |
| `dismissed` | Evidence or an explicit decision rules out the finding. Record why.                                |
| `deferred`  | A decision postpones the work. Identify the destination item in PLAN or TODO before closing XRAY.  |

For each re-review, revisit the findings in scope and add any new ones. Silence leaves a finding unchanged. Tests in the
fixing step alone cannot close it. Record a clean round explicitly, including its coverage and limits.

Close only after the requested review is complete and every finding is verified, dismissed, or transferred after
deferral. Any open, fixed, or reopened finding blocks closure. If a review permits only XRAY edits, report any pending
transfer without editing another record.
