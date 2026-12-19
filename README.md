# Waza

Waza is a collection of [Agent Skills](https://agentskills.io/) for working in software repositories.
Each skill works on its own.

| Skill | When to use it | Example request |
| --- | --- | --- |
| [LFHS](skills/lfhs/SKILL.md) | Choose where to put local tools, build output, caches, and working files under `.local/`. | Use LFHS to separate disposable test output from the logs I want to keep. |
| [Mint](skills/mint/SKILL.md) | Replace Git history with one commit or squash the commits after a release tag. | Use Mint to plan a release that keeps the history through `v0.42.0`. |
| [Quad](skills/quad/SKILL.md) | Find and maintain review findings, plans, handoffs, specifications, and other project records across sessions. | Use Quad to check the open review findings against the current revision. |

Mint requires an explicit request and your approval of the plan before it rewrites history or deletes releases.
The [git-mint](skills/mint/scripts/git-mint) script uses Git and Bash. A full reset requires Bash with `mapfile`.

Quad uses four-letter codes for project records. For example, `XRAY` tracks review findings,
`PLAN` orders implementation steps, and `HOFF` helps another agent resume work.

[Peer](doc/spec.md) is a draft protocol for agents that work together through Rex. It has no installable skill yet.
You can use all Waza skills without Rex.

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
