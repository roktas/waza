# Waza

Waza is a collection of [Agent Skills](https://agentskills.io/) for working in software repositories.
Each skill works on its own.

| Skill | When to use it | Example request |
| --- | --- | --- |
| [LFHS](skills/lfhs/SKILL.md) | Choose where to put local tools, build output, caches, and working files under `.local/`. | Use LFHS to separate disposable test output from the logs I want to keep. |
| [Mint](skills/mint/SKILL.md) | Replace Git history with one commit or squash the commits after a release tag. | Use Mint to plan a release that keeps the history through `v0.42.0`. |
| [Peer](skills/peer/SKILL.md) | Work with another coding agent in a separate Rex terminal. | Ask Claude to review my last commit for data loss. |
| [Quad](skills/quad/SKILL.md) | Find and maintain review findings, plans, handoffs, specifications, and other project records across sessions. | Use Quad to check the open review findings against the current revision. |

Mint requires an explicit request and your approval of the plan before it rewrites history or deletes releases.
The [git-mint](skills/mint/scripts/git-mint) script uses Git and Bash. A full reset requires Bash with `mapfile`.

Quad uses four-letter codes for project records. For example, `XRAY` tracks review findings,
`PLAN` orders implementation steps, and `HOFF` helps another agent resume work.

## Work with a peer

Install Peer for both clients. Run them in separate [Rex](https://www.superlogical.com/rex/docs) terminals on the same
host, under the same account, in the same working directory. Start with a request in either terminal. You can use
ordinary language or name a mode. The suffix sets the role of the agent you ask.

| Request                                      | Mode      | Result                                                                                   |
| -------------------------------------------- | --------- | ---------------------------------------------------------------------------------------- |
| Review Claude's patch for data loss.         | `review`  | Your agent assesses Claude's work. A review alone does not permit edits.                 |
| Ask Claude to review my last commit.         | `review-` | Claude assesses your agent's work.                                                       |
| Have the agents review each other's patches. | `review=` | Each agent reviews one target in turn.                                                   |
| Ask Claude which storage design to use.      | `consult` | Claude advises. Your agent decides.                                                      |
| Discuss the tradeoffs with Claude.           | `discuss` | Both agents seek agreement and report any open decision.                                 |
| Hand this task to Claude.                    | `handoff` | Your agent sends a HOFF in the exchange. Claude takes over only after confirmed receipt. |

The default is `+` for review, consultation, and handoff. Use `-` to reverse the roles. Discussion always uses `=` for
equal roles. For example, `$peer handoff- from Claude` asks your agent to take over Claude's task.

Peer recognizes Codex, Claude, Antigravity CLI, Gemini CLI, and OpenCode. It can start a named client once if
it finds no match in the current Rex session. If several agents qualify, choose one. Both agents must accept
the terms before work starts.

For example, `$peer review- Gemini HEAD` asks Antigravity CLI to review your latest commit. You can also use
`Antigravity` or `agy`. All three names start `agy` if needed. The name `Gemini` also matches a running Gemini CLI.
Use `agy` to select only Antigravity CLI.

Use dedicated terminals. Peer sends a notice automatically only when it can verify a ready, empty prompt.
It recognizes a limited set of Codex, Claude, and Antigravity CLI prompts. If a client asks you to trust a folder,
decide in that terminal. After a missed notice, a change of layout, or a loss of context, ask the recipient to
check Peer status and receive the pending message.

The [Lua relay](skills/peer/scripts/relay.lua) runs with `rex do`. It uses `/usr/bin/perl` with `Fcntl` and
`Digest::SHA` for local file operations and Git to resolve `HEAD`. Both terminals must share the same private runtime
directory. Peer stores up to 64 records of 1 MiB each under `$XDG_RUNTIME_DIR/peer` on Linux or `$TMPDIR/peer` on macOS.
It removes expired records after their retention period on the next admission. See the [protocol](doc/spec.md) for role,
recovery, and cleanup rules. Run `rex do tests/relay.lua` from the repository root to test the relay. The other skills
do not require Rex.

## Install

Waza uses the [Agent Plugins](https://agent-plugins.org/) format. In a client that supports version 1.1,
use `https://github.com/roktas/waza` as the plugin source. The [manifest](plugin.json) is at the repository root.

### Ask an agent

> Install all skills from https://github.com/roktas/waza for Codex in the current project.
> Inspect the skills first. If any skill is already installed, stop before replacing it.
> Use the installation commands in the README. Make sure that Codex can discover all skills
> and report their paths. Leave my global configuration unchanged.

For a single skill, name it in the request and ask the agent to report only its path.

### Use the Skills CLI

With Node.js and npm available, run one of the following commands from your project root.
The examples use the [Skills CLI](https://github.com/vercel-labs/skills) and target Codex.

Install all Waza skills for this project.

```sh
npx skills add roktas/waza --agent codex --project --skill '*' --yes
```

To install one skill, run the command for that skill.

```sh
npx skills add roktas/waza --agent codex --project --skill lfhs --yes
npx skills add roktas/waza --agent codex --project --skill mint --yes
npx skills add roktas/waza --agent codex --project --skill peer --yes
npx skills add roktas/waza --agent codex --project --skill quad --yes
```

Replace `--project` with `--global` for a user-wide installation. To use another supported agent, replace
`codex` with its CLI identifier. Omit `--yes` to review the selection before installation.

Check the installed skills and their paths.

```sh
npx skills list --agent codex --project
```

For a global installation, use `--global` here too. Start a new agent session if the client loads skills at startup.

## License

[GNU Affero General Public License v3.0](LICENSE)
