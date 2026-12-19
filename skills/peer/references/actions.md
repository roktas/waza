# Actions

Use the relay command in [Peer](../SKILL.md#run-the-relay). The response to `receive` includes the accepted `message`.
The `next` object gives the request for the next operation. If there is no `next`, wait or report the terminal state. An
empty `allowed` means you cannot send.

## Context

Every working `send`, including `STOP`, needs a Markdown string in `hoff`. Replace the previous summary. Keep the goal,
decisions and reasons, changed files, checks and results, unresolved IDs, and outstanding work. Give one concrete next
step or `None` on completion. Add `## Watch` only for nonobvious hazards. Keep secrets, raw terminal output, and chat
history out of the exchange.

For example, after receiving an invitation, send the returned `next` with `"type":"ACCEPT"`. After receiving acceptance
of a consultation, the first working turn can look like this.

```json
{
  "op": "send",
  "id": "0123456789abcdef0123456789abcdef",
  "seq": 2,
  "type": "REPLY",
  "body": { "text": "Which store survives an interrupted write?" },
  "hoff": "## Context\nChoose a store. No edits. Durability matters most.\n\n## Next\nCompare failure behavior."
}
```

## Checkpoint

Use the current `next` fields, change `op` to `checkpoint`, and add `work`, `action`, `target`, and `verify` as strings.
Give a concrete way to detect the effect. Stop if the checkpoint fails. One checkpoint can cover related, inspectable
edits. Use the returned `next` for the next operation. For a replacement checkpoint include `outcome` with the previous
result and evidence. For a send include that evidence in `hoff`. Read-only work needs no checkpoint.

## Review

In `start`, supply `targets` as an array of objects with a distinct `target` name and `revision`. Use `HEAD`, a full
commit ID, or a shared snapshot digest. For uncommitted work agree on how to identify every file in scope and compare
the same snapshot before and after each assessment. Stop on unexpected drift. For reciprocal review list B's work first,
A's second. Include `fix:true` and the explicit permission in `permissions` only if the user authorized fixes.

- In `request_review`, send `REVIEW` with `body.text` describing the request.
- In `assess`, inspect the target yourself. Send `FINDINGS` or `PASS`. Give the target, revision, coverage, and limits.
  For a pass include `tests` with current results. Retest earlier fixes on the current revision. Never pass with missing
  checks. Use the same ID when a failure recurs.

Example `body` for `FINDINGS` follows. Use the real revision and evidence.

```json
{
  "target": "storage",
  "revision": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "coverage": "Write failure path",
  "limits": "No power-loss test",
  "findings": [
    {
      "id": "X01",
      "state": "open",
      "severity": "high",
      "location": "store.go:34",
      "evidence": "A full disk leaves a zero-byte file.",
      "impact": "Lost preferences",
      "criterion": "The old file survives a failed write."
    }
  ]
}
```

- In `findings_received`, dispute a finding with `REPLY` and `body.target`, `body.revision`, and `body.text` on the same
  revision. For an authorized fix, send `VERIFY` with the target, new revision, `tests`, and `findings`. Each change
  needs `id`, `state` (`fixed`), and `evidence`.
- Only the reviewer can change a finding to `verified`, `reopened`, `dismissed`, or `deferred`. Include the ID and
  evidence or reason. Changes can accompany `PASS`. A deferred finding prevents a pass.
- After an assessment, the implementer may close with open findings. In `review=`, B switches roles by assessing the
  second target with `FINDINGS` or `PASS`. A closes with both results. A completed review can still report defects.
  Write a separate review record only when required. Agree on one writer.

## Consult

Supply `question` in `start`. The requester asks with `REPLY` and `body.text`. In `consult-`, A advises first on B's
accepted question. The adviser gives independent advice with reasons and risks. In `decide`, the requester sends a
follow-up or closes with a decision. Agreement is optional.

## Discuss

Use `REPLY` with `body.text`. Propose an answer, challenge it with evidence, or revise it. Close with the shared
conclusion and reasons, or state the remaining alternatives and the user's decision. Do not repeat a disagreement
without new evidence.

## Handoff

In `handoff-`, A first sends `REPLY` with `body.text` requesting the transfer.

1. Pause the outgoing work. Send `REPLY` with a full, self-contained [HOFF](#context) in `body.hoff`. Omit the separate
   `hoff` on this turn. A file path alone is insufficient. No handoff file is required.
2. The successor compares the HOFF with the actual work. Send `REPLY` with `body.takeover:false` and a correction
   request in `body.text`, or `body.takeover:true` and the first action in `body.next`. Include the usual short `hoff`.
   Keep the task paused. If `correction_allowed` is false and the context needs correction, send an incomplete `STOP`.
3. Only the outgoing agent can confirm with a complete `STOP`. Only after the successor's `receive` records it as
   `handoff.owner` can it continue. Recover `handoff.hoff` and `handoff.next` via `status`. If ownership is uncertain,
   neither agent resumes.

## Custom

Supply `roles` with strings for `A` and `B`, `result`, `criteria`, `decider` (`A` or `B`), and optionally `replies` per
round (default 2). A goes first. Use `REPLY` with `body.text`. Resolve a conflict between the final turn and the
decision authority with the user. Only the decision maker can claim completion.

## End an exchange

Use `STOP` on your turn with a short `hoff` and a body like this one.

```json
{
  "complete": false,
  "text": "The review stopped at the round limit.",
  "evidence": "X01 reproduced on the latest revision.",
  "remaining": "Confirm the fix with the full-disk test."
}
```

Set `complete` to true only when the mode permits it and the result meets the agreed criteria. For a user stop or an
uncertain effect, use `{"op":"halt","id":"…","reason":"user"}` or reason `uncertain` instead. A halt requires no turn. A
terminal exchange admits no further actions.
