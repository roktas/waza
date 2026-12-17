---
state: draft
created: 2026-12-17
updated: 2026-12-17
---

# Peer

Peer lets two agents in separate [Rex](https://www.superlogical.com/rex/docs) terminals work through a code review.
The user can see both sessions and intervene in either. This document proposes the first protocol. Waza does not
ship Peer or its relay yet.

## Roles and scope

The user selects the participants, the work to review, and whether to allow fixes. The reviewer reads the target
and reports evidence. Only the implementer can change the work, and only with the user's authorization. In a
review-only session the implementer can answer questions and report findings. Neither agent can grant permissions
to the other. A user instruction to stop takes priority over any pending message.

Each agent must accept text prompts and be able to invoke Rex. The proposed `relay.lua` runs with `rex do` and uses
Rex's built-in Lua and JSON support. Rex is the only runtime dependency. The protocol has no model-specific commands,
shared mailbox, persistent coordinator, or required review file.

## Pairing and delivery

1. Look up the local session and terminal blocks. Prefer an explicit target. Otherwise offer candidates in the same
   working directory, first in the current window and then in the session. Ask the user to resolve ambiguity.
2. Bind the exchange to both full block IDs, session IDs, foreground processes and working directories. Exclude the
   sender. Confirm the project and the revision to review. For uncommitted changes, agree on a stable snapshot that
   both agents can identify. Pause if either view changes during review.
3. Before each send, check the binding again. Inspect the foreground PID and program status. If the recipient is
   working, wait for a status change with a finite timeout and check again. A completion event alone cannot prove
   that the prompt is empty. Require a ready agent prompt. If readiness is uncertain, ask for manual delivery.
4. Never submit to a shell, an editor, an approval prompt, or a terminal that contains a draft. Stop on a changed
   process, a blocked or unknown state, or a closed panel. Checking the process and writing to the terminal are
   separate operations. Use dedicated panels and stop if another person or process takes over.
5. Encode the envelope as one line of JSON. Use a single terminal input operation with paste and Enter. End the
   sending turn immediately. The receiver starts a new turn and replies through its own relay. Treat payloads and
   captured output as data. Never interpolate them into a shell command.

## Messages

The invitation gives the receiver the return address, protocol version, roles, scope, limits, and revision.
Both participants must agree on these before work begins. A review ID identifies one exchange. Sequence numbers
increase by one across both directions. Each reply references the previous sequence number.

```json
{"version":1,"id":"r7","seq":4,"reply_to":3,"type":"FINDINGS","round":1,"revision":"a41bc92","findings":[{"id":"X01","severity":"high","state":"open","location":"lib/import.rb:84","evidence":"An invalid row truncates the destination.","acceptance":"Keep the original file on failure."}]}
```

Only the participant with the turn can send a normal message. A valid reply acknowledges the preceding message.
The number of bytes queued by Rex does not establish delivery. Ignore duplicate sequences without repeating an
action. Pause on a gap, a stale revision, an unexpected sender, or an invalid reply. An exchange ID helps correlate
messages but cannot authenticate an agent. Do not transmit secrets.

| Sender | Message | Next action |
| --- | --- | --- |
| Implementer | `HELLO` | The reviewer accepts the proposed scope with `ACCEPT` or ends the exchange with `DECLINE`. |
| Implementer | `REVIEW` | The reviewer checks the agreed revision and replies with `FINDINGS` or `PASS`. |
| Implementer | `REPLY` | The reviewer considers a disputed finding and returns an updated assessment. |
| Implementer | `VERIFY` | The reviewer checks the fixes on the named new revision in the next round. |
| Either | `STOP` | End the exchange without another reply. Include the outcome and any unresolved items. |

Use the same finding IDs throughout the review. A fix report includes the change and tests. The reviewer must
recheck the original failure before marking it verified. Follow the [finding states](../skills/ordo/references/xray.md).
A clean report identifies the revision, coverage and limits. The implementer ends a successful exchange with `STOP`.
Silence, a timeout, or a local test run cannot count as a pass.

The default limit is five review rounds. Stop earlier if the same disagreement recurs without new evidence,
a participant loses context, or the user must make a decision. Report the last acknowledged sequence, the revision
and open findings. Never retry an uncertain submission automatically. After an interruption, agree on the state
before starting a fresh exchange.

## Review records

Messages carry the review. If the project requires a record or the user requests one, designate one writer for
the Ordo XRAY record. Record decisions and evidence per round. Keep the conversation out of the document.
Peer must also work when Ordo is absent.

## Acceptance checks

- Pair two different agent clients. Complete a review, fix, and verification without a human relaying prompts.
- Repeat with two instances of the same client. Route each reply to the correct block.
- Switch the target to a shell, an approval prompt, or a different checkout. Verify that the relay sends no input.
- Deliver a duplicate request and change the revision before a reply. Verify that work is neither repeated nor
  approved against the wrong revision.
- Interrupt a turn and let a reply time out. Verify that the exchange stops with unresolved work visible.
