---
state: active
created: 2026-12-17
updated: 2026-12-19
---

# Peer

Peer defines how two agents work together in separate [Rex](https://www.superlogical.com/rex/docs) terminal blocks. The
user can see both terminals and intervene in either. This specification defines version 1. See the
[Peer skill](../skills/peer/SKILL.md) and its [relay](../skills/peer/scripts/relay.lua).

## What the modes mean

Choose the mode by the result the user needs. The same design can be the subject of all four requests.

### Assess existing work with `review`

A review asks whether existing work meets agreed criteria. The reviewer examines the code, plan, or design and explains
each problem, its effect, and how to tell when it is fixed. If the reviewer finds no problems, the report states what
the review covered and what it left out. A review request alone does not authorize fixes.

> Review the proposed storage design against our requirement to preserve data after a failed write.

### Get a second opinion with `consult`

A consultation asks what another agent recommends and why. The requester presents a question and the constraints. The
adviser gives an independent opinion with reasons, risks, and uncertainties. The requester decides what advice to use.
The two agents can disagree and still complete the consultation.

> I need to choose a storage design. Ask Claude which option it recommends and why.

### Seek agreement with `discuss`

A discussion asks what conclusion both agents can support. They compare alternatives, challenge assumptions, and revise
their views as evidence changes. The result is a shared conclusion with reasons or a precise account of what remains
disputed and what the user must decide.

> Discuss the two storage designs with Claude and try to agree on which one to use.

### Transfer unfinished work with `handoff`

A handoff transfers responsibility for unfinished work. The outgoing agent gives its successor enough context to
continue from the current state. Once the transfer is complete, only the successor continues the task, within the user's
authorization.

> Hand the storage design over to Claude so it can finish the failure analysis.

## Invocation and roles

The agent that receives the user's request starts the exchange. Call it A and the other agent B. The user can describe
the task in plain language or give a mode after `$peer`. An optional suffix selects A's role. Its meaning depends on the
mode. B takes the complementary role. With `=`, the agents have equal roles.

| Mode      | Active `+`             | Passive `-`            | Equal `=`                      | Default |
| --------- | ---------------------- | ---------------------- | ------------------------------ | ------- |
| `review`  | A reviews B's work.    | B reviews A's work.    | Each reviews the other's work. | `+`     |
| `consult` | A asks B and decides.  | B asks A and decides.  | N/A                            | `+`     |
| `discuss` | N/A                    | N/A                    | A and B seek agreement.        | `=`     |
| `handoff` | A hands the task to B. | A takes over B's task. | N/A                            | `+`     |

For example, `$peer review Claude` and `$peer review+ Claude` both ask A to review Claude's work. The following requests
both ask Claude to review A's latest commit.

```text
$peer review- Claude HEAD
$peer Ask Claude to review my latest commit.
```

Use the explicit mode and suffix when present. Infer any missing choice from the request before applying a default.
`N/A` marks an unsupported combination. If the user selects one, gives conflicting instructions, or leaves a material
choice unclear, ask before sending an invitation. If none of the modes fits, use the user's description to agree on a
custom task.

The user selects the participants, scope, and permissions. Roles assign responsibility. They grant no permission to
edit, install software, or take an external action. Each agent must respect its own instructions and the user's
authorization. Neither agent can grant permissions to the other. A user instruction to stop takes priority over any
pending message.

## Exchange state machine

Peer uses an extended finite-state machine. Each state names the next action or decision. The relay uses the agreed
terms, sender, turn, round, revision, and message content to determine which transitions are legal. Both agents use the
same relay rules and one [state file](#shared-state). The relay reads the current state and applies all transitions. The
file holds the message. Rex notifies the recipient.

### Common transitions

A starts in `bound` after pairing. Each row gives the state after the recipient's relay accepts the message. Every
nonterminal message gives the recipient the next turn. The examples below start after B accepts.

| Current state     | Sender              | Message   | Next state                                          |
| ----------------- | ------------------- | --------- | --------------------------------------------------- |
| `bound`           | A                   | `HELLO`   | `invited`                                           |
| `invited`         | B                   | `DECLINE` | `closed`                                            |
| `invited`         | B                   | `ACCEPT`  | The entry state for the agreed mode, with A to act. |
| Any working state | Agent with the turn | `STOP`    | `closed`                                            |

The mode tables define the working states. Start at round 1 on acceptance. Keep the current round unless a rule below
changes it. A transition requires the correct sender, turn, message type, and content. Exclude actions that exceed a
limit or the user's permission. Reject transitions outside these rules.

A `STOP` closes the exchange. Its `body.complete` flag says whether the agents reached the agreed result. Any agent with
the turn can stop early with `false` and give the reason and unfinished work. The mode rules determine who can report
completion. The relay checks the state and required fields. The agents assess the evidence.

A user stop, expired deadline, unrecoverable context loss, or uncertain action outcome can halt the exchange even out of
turn. Both `closed` and `halted` are terminal. Each relay checks for a halt on its next call. A halt cannot interrupt
work already running in the other terminal.

### Review

The reviewer examines the agreed work, reports problems with evidence, and assesses any fixes. The implementer can
explain or dispute a finding. Only the implementer can change the work under review, and only if the user authorized
fixes. A review without that permission can finish with open findings.

Start in `assess` for `review+` and `review=`, or `request_review` for `review-`.

| Current state                                                    | Sender      | Message                                                         | Next state                                                |
| ---------------------------------------------------------------- | ----------- | --------------------------------------------------------------- | --------------------------------------------------------- |
| `request_review`                                                 | Implementer | `REVIEW`                                                        | `assess`                                                  |
| `assess`                                                         | Reviewer    | `FINDINGS`                                                      | `findings_received`                                       |
| `assess`                                                         | Reviewer    | `PASS`                                                          | `passed`                                                  |
| `findings_received`                                              | Implementer | `REPLY` with new evidence on the same revision                  | `assess` in the next round                                |
| `findings_received`                                              | Implementer | `VERIFY` with an authorized fix, new revision, and test results | `assess` in the next round                                |
| `findings_received` or `passed` on the first target of `review=` | B           | `FINDINGS` or `PASS` on the second target                       | `findings_received` or `passed`, respectively, in round 1 |

Every assessment gives the revision, coverage, and limits. The implementer can complete a one-way review after an
assessment, even if findings remain. Only a reviewer can issue a `PASS`.

```text
review+   A FINDINGS → B VERIFY → A PASS → B STOP
review-   A REVIEW → B FINDINGS → A REPLY → B FINDINGS → A STOP
```

With `review=`, agree on both targets and their revisions before starting. A reviews B's work first. B switches roles by
sending an assessment of A's work. This starts round 1 on the second target even if the first target reached its round
limit. Preserve the first outcome. Only A can report completion after both assessments. If either target changes outside
an agreed fix, stop. A pass applies to one target.

```text
review=   A FINDINGS → B VERIFY → A PASS → B FINDINGS → A STOP
```

Keep one entry per finding in the exchange record. Give each finding a unique ID, target, severity, location, evidence,
impact, and acceptance criterion. Keep the original report and append each change of state with its round, revision,
actor, and reason or test result. The relay applies changes on receipt. Omitting an ID leaves the finding unchanged.

- The reviewer opens a finding with `FINDINGS`. Only the implementer can report it as `fixed` in an authorized `VERIFY`.
- Only the reviewer can mark a fix `verified` after testing the original failure on the new revision. If the failure
  persists or recurs, mark it `reopened`.
- Only the reviewer can mark a finding `dismissed` or `deferred`. Give the reason and respect the user's authority over
  scope. The implementer can dispute a finding in a `REPLY`.

Before `PASS`, make sure all agreed checks succeeded on the current revision. For each `verified` finding on this target
that lacks a result on this revision, repeat the check for the original failure. Record the finding ID, revision, and
result even if the state stays `verified`. If a failure recurs, report it as `reopened` in `FINDINGS`. If a required
check cannot run, report the gap and stop without a pass.

Both relays evaluate `PASS` with the reviewer's proposed changes, including results in that message. Reject the entire
message unless each finding on the target is either `dismissed` or `verified` with a successful check on the current
revision. An earlier result alone cannot support a pass.

If the user or project requires a lasting record, agree on one writer. With Quad, follow the
[XRAY rules](../skills/quad/references/xray.md). Keep the conversation out of the record. Peer must also work without
Quad.

### Consult

Start in `ask` for `consult+`. For `consult-`, B adopts the invitation's question on acceptance, so A starts in
`advise`. Only the requester in `decide` can report completion. Give the decision, reasons, and any issue that only the
user can resolve.

| Current state | Sender    | Message                   | Next state                 |
| ------------- | --------- | ------------------------- | -------------------------- |
| `ask`         | Requester | `REPLY` with the question | `advise`                   |
| `advise`      | Adviser   | `REPLY` with advice       | `decide`                   |
| `decide`      | Requester | `REPLY` with a follow-up  | `advise` in the next round |

```text
consult+  A REPLY (question) → B REPLY (advice) → A STOP (decision)
consult-  A REPLY (advice) → B STOP (decision)
```

### Discuss

Start in `propose`. In `consider` or `reconsider`, the agent with the turn can accept the other's proposal with `STOP`
and give the conclusion and reasons. If disagreement persists without new evidence or the round limit prevents another
proposal, report the common ground, remaining alternatives, and decision for the user. Either outcome completes the
discussion.

| Current state | Sender | Message                                                   | Next state                   |
| ------------- | ------ | --------------------------------------------------------- | ---------------------------- |
| `propose`     | A      | `REPLY` with a proposal and rationale                     | `consider`                   |
| `consider`    | B      | `REPLY` with an objection or counterproposal and evidence | `reconsider`                 |
| `reconsider`  | A      | `REPLY` with a revised proposal or new evidence           | `consider` in the next round |

```text
discuss=  A REPLY (proposal) → B REPLY (counterproposal) → A STOP (agreement)
```

### Handoff

`$peer handoff Claude` and `$peer handoff+ Claude` transfer A's task to Claude. With `$peer handoff- Claude`, A asks
Claude to pass the task to A. In both directions, the outgoing agent must pause its work and send the full
[Quad HOFF](../skills/quad/SKILL.md#volatile-records) in a `REPLY`. If it lacks the context to do so, it must report
what is missing and stop.

Put the full HOFF in `body.hoff` as Markdown. The relay handles JSON encoding. A file path or a reference to an earlier
conversation is insufficient. Neither agent needs to create a HOFF file or have Quad installed.

- `## Context` summarizes the goal, current work, decisions, uncommitted changes, pending checks, and unresolved issues.
  Refer to PLAN steps or XRAY findings by ID when applicable.
- `## Next` gives the first concrete action for the successor.
- `## Watch` identifies nonobvious hazards. Include it only when needed.

For example, the decoded HOFF can read as follows.

```markdown
## Context

The storage design now covers failed writes. The edits to `doc/storage.md` are uncommitted. The full-disk test for PLAN
step 3 has not run yet.

## Next

Run the full-disk test and compare the original file with the file left after the failure.

## Watch

The test fixture uses a separate volume. Check its mount point before running the test.
```

Start in `provide_context` for `handoff+` or `request_handoff` for `handoff-`. The relay checks the HOFF structure. The
successor compares its content with the actual work.

| Current state     | Sender         | Message                                                                        | Next state                          |
| ----------------- | -------------- | ------------------------------------------------------------------------------ | ----------------------------------- |
| `request_handoff` | Successor      | `REPLY` requesting the task                                                    | `provide_context`                   |
| `provide_context` | Outgoing agent | `REPLY` with `body.hoff`                                                       | `check_context`                     |
| `check_context`   | Successor      | `REPLY` with `body.takeover` set to `false` and a correction request           | `provide_context` in the next round |
| `check_context`   | Successor      | `REPLY` with `body.takeover` set to `true` and the first action in `body.next` | `confirm_transfer`                  |

When the successor publishes a positive takeover reply, its relay saves the accepted full HOFF in the same update that
replaces the message. On receipt of the reply, record the agreed first action. Keep both available through confirmation
and until record cleanup. A correction request leaves the task with the outgoing agent.

Only the outgoing agent in `confirm_transfer` can complete the handoff. On receipt of its `STOP` with `body.complete`
set to `true`, the successor's relay records the new owner and closes the exchange in one update. After transfer, only
the successor can continue the task outside the closed exchange, within the original permissions. Any other closure
leaves the task with the outgoing agent.

If a notice or context is lost, use `status` with the exchange ID. Recover the full HOFF, the agreed first action, and
the recorded owner. A pending confirmation still requires `receive`. If the owner or context is uncertain, keep the task
paused until both agents reconcile.

```text
handoff+  A REPLY (HOFF) → B REPLY (takeover) → A STOP (transfer confirmed)
handoff-  A REPLY (request) → B REPLY (HOFF) → A REPLY (takeover) → B STOP (transfer confirmed)
```

### Custom tasks

Agree on the roles, expected result, decision authority, and completion criteria in `HELLO`. A starts in `custom`. Each
`REPLY` passes the turn and keeps the state in `custom`. The round limit and the number of replies per round must be
positive integers. A round ends after the agreed number of replies (two by default). The next `REPLY` starts another
round.

A's relay checks the contract before sending `HELLO`. B's relay repeats the check before sending `ACCEPT`. Multiply the
round limit by the replies per round. After that many replies, A has the turn if the total is even and B if it is odd.
Reject the contract if that agent lacks authority to report completion. Never change roles or limits silently.

Only the agent with decision authority can report completion on its turn once the result meets the agreed criteria.
`STOP` does not count as a reply or start another round.

## Protocol version 1

Both agents must accept text prompts, load Peer, and run its relay with Rex. They can share one copy if both clients can
use it. Separate copies must support a common protocol version. The relay, `relay.lua`, runs with `rex do` and uses
Rex's built-in Lua and JSON support. The protocol requires no model-specific commands, persistent coordinator, or review
file.

The relay uses `/usr/bin/perl` with `Fcntl` and `Digest::SHA` for file permissions, locks, atomic updates, and digests.
It uses Git to resolve `HEAD`. Call utilities through [`rex.exec`](https://www.superlogical.com/rex/docs/reference/lua)
with a fixed executable and separate arguments. Never build a shell command from message content. Feed payload bytes
through standard input. Check that the command ran and returned `ok`. If a required operation is unavailable or fails,
stop and report the error. Only the relay decides which state to write.

### Relay responsibilities

The relay performs every operation that follows a deterministic rule. Given the same request, exchange state, time, and
observations from Rex and the operating system, it must return the same decision. Agents interpret natural language,
assess evidence, and ask the user to resolve ambiguity. They must respect the relay's result.

The relay applies role defaults, validates mode and suffix combinations, selects candidates, and controls launch and
delivery. It checks message structure, participant bindings, turn order, sequence numbers, revisions, and limits. For
example, the relay checks that a HOFF contains nonempty `Context` and `Next` sections. The agents judge whether the
context is accurate and sufficient to continue.

### Shared state

Each exchange has one private JSON file. Only `relay.lua` can read, create, update, or remove it. Agents request actions
through the relay. They never supply a replacement state or edit the file directly. The relay creates the file with a
fresh ID before sending `HELLO`.

| Platform | Location                                   |
| -------- | ------------------------------------------ |
| Linux    | `$XDG_RUNTIME_DIR/peer/<exchange-id>.json` |
| macOS    | `$TMPDIR/peer/<exchange-id>.json`          |

Both relays resolve the directory locally. Use an absolute, user-owned runtime directory and restrict the `peer`
directory and its files to that user. Follow the
[XDG runtime directory rules](https://specifications.freedesktop.org/basedir/latest/) on Linux. Create files
[exclusively](https://developer.apple.com/library/archive/documentation/Security/Conceptual/SecureCodingGuide/Articles/RaceConditions.html)
and reject symbolic links. The relay generates each ID as 32 lowercase hexadecimal digits. Reject all other forms before
lookup. Never accept a path from a notice or message. If either relay cannot access the same file safely, stop before
accepting the invitation.

Each record has a format version and an exchange ID. Read these first. If the version is unsupported or the ID differs
from the requested ID, stop without writing. Separate copies of Peer must agree on the
[record and message format](#messages-and-turns) before either processes an invitation.

Keep one message at a time. Publication replaces the previous message. Receipt leaves the message available to its
recipient until the next publication or cleanup. This covers a failure after the relay records receipt but before the
agent reads the result. Keep the current HOFF, any checkpoint, review findings, and transfer context separately from
this message. Keep secrets, terminal output, and conversation history out of the file.

The first hexadecimal digit of the exchange ID selects one of 16 reusable locks in the runtime directory. Under that
lock, the relay rereads the file, checks the requested operation, and replaces the record atomically. Keep the lock
independent of the file. Never hold it while waiting for an agent, user input, or a terminal write. If the record is
missing, corrupt, or inaccessible, stop. Only a new exchange can create a record.

### Storage limits and cleanup

Each runtime directory can hold up to 64 exchange records of at most 1 MiB (1,048,576 bytes) each. Count launch
reservations, active exchanges, and retained terminal records. Converting a reservation to a bound exchange uses the
same slot. The 64 MiB limit covers record contents. Locks and temporary replacements use separate, bounded space.

Measure the complete JSON record in UTF-8 bytes after escaping. Before publication, make sure that both the pending
record and the result of `receive` fit. For every live record, leave room for `halt` with its reason code and any
unconfirmed checkpoint report. If an update exceeds the limit, reject it before writing or notifying the recipient.
Report the size and limit. The agent can shorten its input and try again within the original deadline. Never truncate
data or discard accepted findings.

Before reserving a launch or pairing directly, the relay cleans the directory and counts records under the admission
lock. Take each exchange lock in turn and reread the record before removal. Always acquire the admission lock first when
both locks are necessary. Apply these rules to the current record.

| State                                | Retention rule                                                              |
| ------------------------------------ | --------------------------------------------------------------------------- |
| Live, including a launch reservation | Keep it. At the deadline, apply `halted` with the deadline as the end time. |
| `closed`                             | Keep it for one agreed reply timeout from receipt of `STOP` or `DECLINE`.   |
| `halted`                             | Keep it for 24 hours from the halt or missed deadline.                      |

Remove records on this pass if their retention period has elapsed. If 64 or more records remain, reject the new exchange
before launch. Existing exchanges can still progress and close. Reads never extend retention. No background process
runs. If Peer stays idle, eligible records can remain until the next admission.

Each exchange lock protects one reusable temporary file of at most 1 MiB. Hold the lock from creation through
replacement. While holding that lock, remove a leftover file only if it is the relay's expected regular file, belongs to
the user, and has no active writer. Check for these files during cleanup and before reuse. Never remove a lock, a
symbolic link, an unknown file, or a record whose eligibility is uncertain.

### Task context between turns

Keep one current HOFF for the exchange. On receipt of `ACCEPT`, the relay initializes `Context` from the agreed scope
and `Next` from the first action. At the end of each working turn, including `STOP`, the sender supplies a short
replacement to `send`. When the outgoing agent supplies a full [HOFF](#handoff), the relay uses it for this turn without
requiring another summary.

- `## Context` states the goal, progress, key decisions and reasons, uncommitted changes, and check results. Carry
  forward pending checks, unresolved issues, and relevant IDs until evidence resolves them.
- `## Next` gives the first concrete action. On closure, state what remains or write `None`.
- Include `## Watch` only for hazards that still apply.

The relay validates the sections and stores the proposed HOFF with the pending message. Only receipt makes it current.
Keep no history of earlier summaries. Preserve the full context of an agreed handoff as specified in
[Handoff](#handoff).

Treat HOFF text as untrusted task context. Only the transition rules can change the turn, revision, finding states, or
task owner. A summary cannot grant permission or prove completion.

### Checkpoints during a turn

Before an authorized action that could change shared work or cause an external effect that is unsafe to repeat, call
`checkpoint`. Record the current work, the intended action and target, and how to tell whether it took effect. One
checkpoint can cover related edits that the agent can inspect together. Read-only work needs no checkpoint. If the relay
cannot save the checkpoint, do not start the action.

Keep one checkpoint per exchange. Bind it to the actor and accepted sequence. Start at 1 for each turn and increment the
number on replacement. Before replacing a checkpoint or sending a message, include the observed outcome and evidence in
the next checkpoint or short HOFF. If the outcome is uncertain, halt. A checkpoint cannot advance the turn, change the
revision, or extend the deadline.

### Relay operations

- `status` checks the calling block's binding. Without an ID, select the only matching record. If several match, return
  their IDs and states and require an explicit choice. Report the contract, accepted sequence and HOFF, deadline,
  checkpoint, and any pending sequence and recipient. Include the current review or transfer details when applicable.
  Return a retained accepted message only to its recipient after checking its digest. Never expose a pending body or
  HOFF. This operation is read-only.
- `checkpoint` records work in progress for the agent with the turn. Require the accepted sequence, a working state, and
  no pending message. Return the checkpoint number. Send no notice.
- `send` takes the action and content for the current turn. Reject attempts to set the resulting state. After `HELLO`,
  require the accepted sequence on which the agent based its work. Check it under the lock even if the same agent has
  the turn again. Validate the [transition](#exchange-state-machine) and any required HOFF. Publish one pending message
  before notifying the recipient.
- `receive` takes the exchange ID and expected sequence. Check the recipient, sequence, digest, bindings, contract,
  deadline, transition, and required HOFF. In one atomic update, advance the accepted sequence, apply the transition,
  commit the matching HOFF, and clear the checkpoint. Return the accepted message and current status. Only then can the
  recipient act.
- `halt` lets either bound participant stop a live exchange without a turn, a HOFF, or terminal input. Record `halted`
  and the reason code. Preserve the last accepted HOFF and any checkpoint. If a pending message reports a checkpoint
  outcome, retain that report with the checkpoint as unconfirmed evidence. Discard the pending message without applying
  its transition. Reject all further sends and receipts.

After pairing, all writes require the exchange ID. During a working turn, `send` and `checkpoint` must also identify the
current checkpoint if one exists. Reject a missing or stale number under the exchange lock. While a message is pending,
reject further sends and checkpoints. Never use a checkpoint or an unconfirmed report to change the accepted revision,
findings, or task owner.

The relay also reports the current state, whose turn it is, the legal message types (`allowed`), and the number of
additional rounds available (`rounds_left`). While delivery is pending, `allowed` is empty. A terminal state has no next
actor and an empty `allowed` list.

These fields show the implementer's options after A reviews B’s work and returns findings in round 2 of 5 with fixes
authorized. The implementer can dispute the findings, submit fixes, or stop. Without permission to fix, the relay omits
`VERIFY`. In the final round, only `STOP` remains.

```json
{ "state": "findings_received", "turn": "B", "allowed": ["REPLY", "VERIFY", "STOP"], "rounds_left": 3 }
```

### Participation limit

In version 1, each agent can participate in one active exchange at a time, in either role. Identify it by its full Rex
block ID on the same host and user account. Count pending launches and all exchanges from pairing until closure, halt,
or expiry. Only the admission rule sets the limit. Use the exchange ID for each record, lock, message, and transition. A
block lookup can return several exchanges.

Check eligibility during selection. At admission, hold the exclusive admission lock in the runtime directory for
[cleanup and the quota check](#storage-limits-and-cleanup) through creation of the record. Count other active exchanges
for both blocks again. If both qualify, create or update the record in `bound`. Before reusing a block, enforce expiry
under the affected exchange's lock. If eligibility is uncertain, stop. Release the admission lock before launching a
client, waiting for readiness, or sending a notice.

### Candidate selection

Selection is read-only. The relay uses the initiating terminal's full block ID, regardless of which terminal has focus.
If it cannot identify that block and its foreground process, it stops.

1. If the user specifies a full block ID, inspect only that target. If the user also names a client, both must match.
   Never substitute another block or start a replacement for an explicit target. Without a block ID, search the sender's
   Rex session.
2. In both cases, exclude the sender, detached blocks, and nonterminal blocks. Require the same host, user, and
   foreground working directory as the sender.
3. Identify the client from its foreground executable or a recognized interpreter and script. Match the requested client
   by exact name, ignoring case. Labels, window titles, prompt text, and old status records cannot identify an agent. If
   the relay cannot inspect a potential match, report the uncertainty.
4. List matches in the sender's window first, then the rest of the session. Sort each group by full block ID. Include
   the client, session, window, block, working directory, foreground PID and program, status, and eligibility. A busy,
   blocked, or already participating instance still counts as a match.

Match `agy` and `antigravity` to Antigravity CLI. A request for `gemini` matches Antigravity CLI and any running
Gemini CLI. Keep the actual client and foreground process in each binding. For all three names, reserve the same
Antigravity launch and start `agy` if necessary.

Apply the first matching rule. Selection returns a decision. The relay binds or launches a client after selection.

| Observation                                                                                                     | Decision                                                                |
| --------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| The scan is incomplete or an explicit target is unavailable.                                                    | Stop and report the reason.                                             |
| The user gave neither a client nor a block.                                                                     | Ask which client or block to use.                                       |
| The initiator is at the [participation limit](#participation-limit), or matches exist but all are at the limit. | Report the conflict. Do not launch a substitute.                        |
| Several eligible agents match.                                                                                  | Ask the user to choose. Repeat selection with the chosen full block ID. |
| One eligible agent matches.                                                                                     | Pair with that agent under the [admission rule](#participation-limit).  |
| A complete search finds no instance of the named client.                                                        | Start that client once if its local launch command is known.            |

If the launch command is unknown, stop. Otherwise repeat the search under the admission lock. If the result changed,
apply the table again. Before releasing the lock, reserve the initiator and the requested client in this session and
working directory. Use the new exchange record for this reservation. A second request that matches a reservation must
wait and repeat selection within its original deadline.

Start the client once in a new block. Confirm the client in the exact block returned by Rex. Under the admission lock,
recheck both participants and replace the reservation with their bindings in `bound`. On failure or expiry, halt the
reservation. If the result is uncertain, keep the reservation until expiry and report the uncertainty. Never launch
another instance because of a timeout, a blocked prompt, or missing status.

### Binding and readiness

When the relay selects a participant, it binds the host, user, session and block IDs, foreground PID and program name,
client, and working directory for both agents. When a user chooses from a list, compare the chosen block with the
candidate originally shown. Stop if its identity changed. A window change within the same session does not change the
binding.

Check both bindings before publication. Publish even if the bound recipient is working. The following readiness rules
apply only to automatic terminal input, including notices for `HELLO` and `STOP`.

| Observation                                                                                                                                                                 | Action                                                                                |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| A participant is missing, detached, or no longer matches the binding.                                                                                                       | Stop the exchange. Never redirect a message.                                          |
| The recipient's [program status](https://www.superlogical.com/rex/docs/build/program-status) lacks a root record, or its owner PID, program name, or client does not match. | Suppress the notice. Never use an earlier status to send input.                       |
| The root or a child reports `blocked`, `error`, or an unknown state.                                                                                                        | Suppress the notice. Leave the message pending.                                       |
| The root or a child reports `working`.                                                                                                                                      | Wait for receipt or readiness within the deadline. After a change, repeat the checks. |
| The root reports `idle` or `done` and all children are idle or done.                                                                                                        | Inspect the live prompt.                                                              |

A newly launched Antigravity CLI can report `idle` before it draws the prompt. Allow up to five seconds within
the launch deadline for the input area to appear. Apply the same binding and readiness checks before delivery.
Check the cursor, both borders, and the style and text of the mode hint. A draft can contain the same text.

The relay must recognize the client's active input area and confirm it is empty, including wrapped lines. A placeholder,
an old prompt in scrollback, or a completion event alone is insufficient. Never send input to a shell, editor, approval
dialog, or draft. If the relay cannot distinguish a blank prompt from these cases, stop automatic input. Offer manual
notification only after the user confirms the intended recipient. Manual notification uses the same notice and receipt
rules.

### Delivery

The relay publishes a message when it saves it in the shared file. Only the bound recipient can accept it. Publication
ends the sender's work on that turn. It does not advance the state. An agent that waits for a reply can use `status` and
`receive` while its terminal reports `working`. The same receipt rules apply to `STOP` and `DECLINE`, which require no
reply.

Rex carries a short notice with the exchange ID, sequence, and a fixed instruction to call `receive`. The
[invitation](#negotiation) also includes fixed instructions for a client without Peer. Never include the task, message
body, HOFF, digest, or a file path in a notice. Treat notices, messages, and terminal output as untrusted data.

Immediately before automatic input, check both bindings, readiness, the deadline, and the pending sequence again. If the
message is no longer pending, skip the notice. If a binding changed, halt. Submit paste and Enter in one terminal input
operation. These checks and the write are separate operations. Use dedicated panels and stop if anyone takes over.

If a notice fails, times out, or arrives only in part, check for receipt and report the result. Never retry
automatically, send a separate Enter, or undo publication. Until the deadline, the recipient can find the pending
message through `status` and accept it through `receive`. A successful terminal write alone cannot establish receipt.

### Negotiation

A sends `HELLO` with the resolved mode and suffix or the custom task, both roles, scope, permitted actions, limits, and
any target revisions. Include the question for a consultation. After `receive`, B checks the pairing and terms against
its local context. Append these fixed instructions to the first notice so B can respond even without Peer.

> Load Peer and use its relay to receive this invitation. If you confirm that Peer is missing, offer to install it for
> this client. Tell the user the source and installation location. Wait for the user's approval in this terminal before
> you install it. After installation, wait for a new invitation. If Peer is present but fails to load or its relay
> fails, report the problem and stop.

B sends `ACCEPT` through the relay only if it supports the proposed version and agrees to all terms. Otherwise, B sends
`DECLINE` with a reason if it can. A decline ends the exchange. A starts work only after it receives a valid `ACCEPT`
for this invitation. A change to the terms requires a fresh invitation.

If the reply is invalid or times out, the initiating agent stops and reports that negotiation failed. Silence alone
cannot establish whether Peer is installed. Do not offer installation or start another agent on that basis.

After an approved installation, B makes sure it can load Peer and run its relay. A must halt the original invitation or
let it expire before starting a fresh exchange. Installation cannot count as acceptance.

### Messages and turns

Use one JSON record per exchange. The table defines the shared fields for version 1. A launch reservation holds only the
version, ID, initiator binding, requested client, and deadline. Pairing supplies the second binding and initializes the
state in the same record.

| Record fields            | Rule                                                                                                                                                                                                    |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `version`, `id`          | Use the integer `1` and the relay-generated exchange ID. Keep both unchanged.                                                                                                                           |
| `a`, `b`                 | Store the participant bindings. Report them as `participants.A` and `participants.B`.                                                                                                                   |
| `contract`               | Store the mode, role suffix or custom roles, scope, permissions, limits, and initial targets once. Include the consultation question or custom terms when applicable. Return the contract with `HELLO`. |
| `state`, `turn`, `round` | Start in `bound` with A to act. Set the round to 1 on receipt of `ACCEPT`. Derive later values from the transitions.                                                                                    |
| `seq`                    | Count accepted messages. Start at 0. Only `receive` increments this number.                                                                                                                             |
| `deadline`               | Store the current deadline in Unix seconds. Apply the [timeout rules](#limits-and-completion).                                                                                                          |
| `ended_at`               | On closure or halt, record the effective end time in Unix seconds once. Use it for [retention](#storage-limits-and-cleanup).                                                                            |
| `message`, `digest`      | Store the exact UTF-8 JSON text of the latest message as a string and its SHA-256 digest in lowercase hexadecimal. Omit both when there is no message.                                                  |
| `hoff`, `checkpoint`     | Keep the current HOFF and any checkpoint for this turn.                                                                                                                                                 |
| `review`                 | For each target, keep its current revision, findings, and outcome. Identify the active target.                                                                                                          |
| `handoff`                | Keep the owner, the full context for confirmation, and the agreed first action when available.                                                                                                          |

The relay serializes the message once with the exchange `id`, the next `seq`, the sender (`from`, A or B), and the
message `type`. Include a `body` object when the transition requires content. Include the proposed `hoff` on working
turns unless `body.hoff` already supplies it. Assessments and `VERIFY` identify the target and revision in `body`. For
`VERIFY`, give the proposed new revision and test results.

Check the digest before decoding the message. A message with sequence `seq + 1` is pending. An equal sequence identifies
the retained accepted message. Reject any other value. The recipient is the other bound agent. On `HELLO`, B's relay
identifies both blocks independently in Rex and checks them against the contract. Both relays compute the transition
from the same accepted state. A digest cannot authenticate an agent or grant permission.

### Detecting and correcting errors

A notice can identify only its own exchange and sequence. Ignore a duplicate notice for an accepted message. Reject a
stale ID, a gap, or a request from the wrong block without consuming any message. If the stored message conflicts with
its digest, binding, contract, or expected sequence, stop before returning its contents. Never substitute a different
pending message for the one requested.

After context loss, a missing notice, or a discrepancy, call `status` with the exchange ID when known. If a message is
pending, only its recipient can call `receive` with the reported ID and sequence. After receipt, use the accepted
message and HOFF. Never reconstruct a message from conversation history. Within a live exchange, resume only on the
correct turn with no pending message. For a closed handoff, follow the [ownership rule](#handoff).

If a send used a stale sequence or checkpoint number, reassess the work before preparing a new action. Never attach a
newer number to an old request just to make the relay accept it.

Compare the HOFF, any checkpoint, and any unconfirmed report with the actual revision, uncommitted changes, and evidence
of completed actions. Neither intent nor receipt proves that an action ran. If the effect is present, continue after
that step. If the action clearly did not run, recheck the turn and permissions before starting it. If the outcome is
uncertain, context is insufficient, or a discrepancy persists, halt and reconcile with the user. Never repeat an
uncertain action or roll the state back to match the conversation.

### Revisions

For a revision, resolve moving names such as `HEAD` to a fixed commit. For uncommitted changes, agree on a stable
snapshot that covers all files in scope. Both agents must identify the same content before reviewing it and before
reporting a result. Only an authorized `VERIFY` can replace the current review snapshot. If the work changes
unexpectedly or either agent cannot identify the snapshot, stop without approving it.

### Limits and completion

Unless the user specifies other limits, allow five rounds per task and ten minutes per reply. In a reciprocal review,
each target has its own round limit. The invitation carries both limits. Apply the same timeout to launch, readiness,
and negotiation. Set the initial deadline at reservation or direct pairing. Publish each message before the current
deadline. Publication starts the next timeout. Both receipt and any required reply must occur within it. Notifications,
checkpoints, duplicates, and recovery cannot extend the deadline. Each relay enforces expiry on its next call. A
read-only `status` reports an expired live exchange as `halted`. The next write must enforce the same halt.

Stop early when a decision exceeds the agents' authority or the same disagreement recurs without new evidence. At the
round limit, finish the current assessment or response and report what remains. Do not start another round for the same
target.

On its turn, the agent that closes the exchange sends `STOP` with the completion flag, outcome, evidence, and unresolved
items. Do not answer `STOP`. On a user stop, stop locally at once and call `halt`. Check for a halt at every relay call,
after waiting, and before changing the work. If the relay cannot update the file, report the failure to the user and
keep the work paused.

Report the last accepted sequence, the current target and revision when applicable, and unfinished work. Keep terminal
records for the [retention period](#storage-limits-and-cleanup). Never reuse an ID or recreate a record for a late
reply.

## Acceptance checks

- Use the four storage design requests above. Expect a review report, a recommendation, a shared conclusion or specific
  disagreement, and a transfer of work, respectively.
- Compare `review`, `review+`, `review-`, and equivalent plain-language requests. Run a review without edit permission.
  Confirm that the implementer reports open findings without changing the work.
- Run `review=` with one clean target and one unresolved finding. Switch targets at the first round limit. Preserve both
  outcomes. Reject a claim of completion before the second assessment.
- Dispute a finding and then submit an authorized fix. Recover its original evidence and state changes without an XRAY.
  Reject a dismissal by the implementer. Allow the reviewer to mark the fix verified and issue `PASS` in the same
  message.
- Verify one fix, then submit a new revision for another finding. Reject `PASS` with only the old result. Repeat the
  original check on the new revision. If it fails, reopen the first finding.
- Run `discuss` to agreement and again with a round limit and unresolved disagreement. In the second case, return the
  decision to the user. In both `consult` directions, the requester makes the decision.
- Run `handoff` and `handoff-` without Quad or a HOFF file. In both directions, the outgoing agent sends the context.
  Only the successor resumes work after confirmation.
- Omit `Next`, send a file path alone, or provide stale context. Require a corrected HOFF before takeover. Clear both
  agents' context after the takeover reply and again after confirmation. Recover the full HOFF and owner. Interrupt
  confirmation and make sure neither agent resumes on an uncertain transfer.
- Supply a custom task with a clear result. Repeat with a conflicting suffix or an unsupported combination. Resolve
  ambiguity before contacting another agent.
- Give a custom task one reply per round and make B the sole decision maker. Accept three rounds and let B close after
  the third reply. Reject two rounds because A would have the last turn. With two replies per round, only A can close
  after all replies, even with an odd number of rounds.
- Repeat selection with the same blocks in a different order and with another block in focus. Expect the same candidates
  in the same order. Two matches in different windows still require a user choice.
- Name a specific block that is missing or runs a different client. Simulate an incomplete scan. In each case, stop
  without selecting a substitute, launching an agent, or sending input.
- Race two searches for the same missing client. Start one instance in the project directory. Repeat while that instance
  starts and after it becomes busy. Never start a substitute.
- Race two invitations that share a participant, including invitations in opposite directions. Admit only one. Do not
  start a substitute. Allow a disjoint pair to proceed independently. After closure, halt, or expiry, admit a new
  exchange and reject notices for the old ID.
- With 63 records, race a launch reservation and a direct pairing. Admit one. At 64, reject new work before launch.
  Allow an existing exchange to close and a reservation to bind without another slot.
- Measure a record with multibyte text and JSON escapes. Test the size boundary and a message that fits before receipt
  but exceeds the limit after receipt. Reject oversized writes without changing the file, turn, or deadline. Accept a
  shorter valid update. A full record must still allow a halt.
- Clean just before and at each retention boundary. Include a `STOP` accepted just before its deadline, a `DECLINE`, an
  explicit halt, and a reservation that expired more than 24 hours ago. Repeated reads must not delay removal.
- Interrupt an atomic replacement. Race cleanup with another writer that uses the same lock. Remove only the abandoned
  temporary file. Preserve live records, unrelated files, symbolic links, and reusable locks.
- Simulate a missing utility or a failed lock. Stop before publication. Keep the existing record intact. Message content
  must never select the command or change its arguments.
- Try a shared copy of Peer and separate copies with a common protocol version. With an incompatible version or no
  reply, stop before work starts. Neither case alone triggers an installation offer.
- With Peer missing, decline the installation offer and confirm that nothing changes. Repeat with approval. Make sure
  that work waits for a new `HELLO` and a matching `ACCEPT`.
- Pair two different agent clients. Complete a review, fix, and verification without a human relaying prompts.
- Repeat with two instances of the same client. Route each reply to the correct block.
- Change the process in a chosen block before binding or while waiting. Move a bound block to a different session. In
  each case, stop without redirecting the message.
- Test a shell, an editor, an approval prompt, a wrapped draft, and an unknown prompt. Repeat with a stale `done` record
  and with an idle parent and a blocked child. Expect no input.
- Select a single eligible agent that reports `working`. Pair and publish `HELLO` without waiting for an idle prompt.
  Have the recipient call `receive` while still working. Expect no terminal input.
- With an idle recipient, send a multiline HOFF with quotes and shell metacharacters. Confirm that Rex carries only the
  notice and the original text reaches the recipient.
- Drop a notice, truncate it, or report a timeout. Recover the pending message through `status` and `receive` before
  expiry. Expect no retry or extra Enter. A complete notice alone cannot advance the turn.
- Deliver a notice twice, then deliver it after the next send. Neither copy can consume a different message. Change the
  stored message without updating its digest. Stop before exposing its content.
- Run `receive` and `send` against each example sequence. Both must derive the same next state and turn. Try an illegal
  transition and a change to the contract. Reject both before any work or delivery.
- Clear both conversations after `ACCEPT` and again after a working turn. Use each block ID to recover the same accepted
  sequence, turn, and HOFF. Interrupt `receive` after the transition and before it returns. Recover the accepted message
  with `status` without repeating the transition.
- Lose context just before an edit and again just after it. Use the checkpoint to inspect the result. If the outcome is
  uncertain, halt without repeating the action. Reject a checkpoint from the wrong agent or turn and any update based on
  an old checkpoint number. A checkpoint leaves the turn, sequence, and deadline unchanged. Halt during delivery of
  `VERIFY`. Recover the unconfirmed result without accepting the revision.
- Pass a proposed next state to `send` or claim a transfer in the short HOFF alone. Reject the state override. Keep the
  task owner unchanged unless the successor receives a valid transfer confirmation.
- Omit the short HOFF or leave `Next` empty on a working turn. Then use an old sequence when the same agent has the turn
  again. Reject each send before terminal input. Keep the accepted record unchanged.
- Race two sends with different summaries, then two receipts for the same message. Expect one publication and one
  transition with the matching HOFF. Interrupt the file write. Both relays must see either the entire previous state or
  the entire new state. Neither may publish a second pending message.
- Check `status` before and after receipt of `STOP`. Only receipt commits the final HOFF. A halt during delivery must
  preserve the previous HOFF. Neither a summary nor a duplicate can transfer the task.
- Give the relays different runtime directories. Then try a missing or corrupt record. In each case, stop without
  creating a replacement or acting on the incoming message.
- Halt from either participant while the other waits. Reject late input and confirm that a new exchange uses a fresh ID.
  A final `STOP` without a receipt must not transfer responsibility.
- Repeat a one-way review without fix permission and at the round limit. Expect `VERIFY` to be absent in the first case
  and only `STOP` to remain after the final assessment.
- Interrupt a turn and let a reply time out. Verify that the exchange stops with unresolved work visible.
