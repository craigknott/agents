# Agents

Personal, cross-repository instructions for coding agents in Claude Code, Codex, and Gemini (Antigravity).

`AGENTS.md` and its referenced topic files are the source of truth for these cross-agent preferences. Tool-specific
instruction files stay as thin forwarders so the same guidance is loaded everywhere without copying it. Harness-specific
orchestration, such as T3 Code's delegation tools, stays in that harness's own configuration.

The two most important topics are:

- [Verification contract](instructions/workflow.md#verification-contract) — define done, the oracle, and the baseline
  before editing, so agents can work and check themselves unattended.
- [Delegation](instructions/delegation.md) — role routing across Claude, Codex, and Gemini models, effort levels by
  risk, and cross-provider review.

The routing is a workload policy, not a benchmark result. Compare task outcomes, latency, and usage before retuning
effort or routing.

## Setup

Clone this repository into `~/.agents` and run the installer:

```sh
git clone git@github.com:craigknott/agents.git ~/.agents
~/.agents/scripts/install.sh
```

`install.sh` runs all three tool installers. Each is idempotent, preserves unrelated files, and contains no credentials.
Before replacing a role file that differs from this pack's version, or removing a retired one, an installer moves it to
`backups/agents-pack/` in that tool's home under a timestamped name.

**Codex** (`scripts/install-codex.sh`) uses `$CODEX_HOME` or `~/.codex`. It:

- copies the role files from [codex/agents](codex/agents) into `agents/` and removes retired roles from this pack;
- adds a loader line for the thin forwarder [codex/AGENTS.md](codex/AGENTS.md) to the active global instruction file.
  That is `AGENTS.override.md` when it is non-empty, otherwise `AGENTS.md`. It also removes the legacy loader line.

It does not read or modify `config.toml`. The forwarder also includes `~/.codex/RTK.md`; remove that line if RTK is
not installed. Configure Context7 in your own Codex config if `docs_researcher` should use it.

**Claude Code** (`scripts/install-claude.sh`) uses `$CLAUDE_CONFIG_DIR` or `~/.claude`. It:

- copies the role files from [claude/agents](claude/agents) into `agents/`;
- links each shared skill in [skills](skills) into `skills/`, keeping any existing entry of the same name, and removes
  links to shared skills that no longer exist;
- adds `@~/.agents/AGENTS.md` to the user `CLAUDE.md`.

Claude Code reads a repository's `AGENTS.md` natively, but not anything under `~/.agents`, so the user import is still
needed for these global instructions.

**Gemini / Antigravity** (`scripts/install-gemini.sh`) uses `$GEMINI_CONFIG_DIR` when set, otherwise `~/.gemini` (plus
`$GEMINI_HOME` when it points to a different directory, such as a harness-isolated Antigravity home). It:

- links each shared skill in [skills](skills) into `config/skills/`, keeping any existing entry of the same name, and
  removes links to shared skills that no longer exist;
- adds `@[Global Agent Defaults](~/.agents/AGENTS.md)` to `AGENTS.md`.

It does not install role files in `config/agents/`, because Antigravity custom agents only accept coarse model tiers
(`inherit`, `flash_lite`, `flash`, `pro`) rather than exact `gemini-4-neon` / `gemini-4-carbon` and `thought_level` pins. It does not
read or modify `config/config.json` or `config/mcp_config.json`.

### Skills

`skills/` is the one home for shared skills in the open Agent Skills format. Codex reads `~/.agents/skills` natively as
its user skills folder; the Claude and Gemini installers link each skill into `~/.claude/skills` and
`~/.gemini/config/skills`. When a third-party tool installs and updates a skill there, list it in `.gitignore` so that
only skills authored here are tracked.

`AGENTS.md`, which all three tools load globally, lists each skill with its trigger, so an agent uses the skill whenever the
task matches, even when the user does not name it. `tests/skills.sh` fails when that list and `skills/` disagree.

| Skill | What it does | Needs |
|---|---|---|
| `c4-architecture` | Builds one static HTML page with an interactive C4 model of the code: double-click drill-down, tooltips and detail panels, and request flows with sequence diagrams | Node 18 or later |
| `formal-verification` | Confirms the properties with the user, then checks them with TLA+, Alloy 6, or Lean 4 through `formal/verify.sh` in the project's verify command, and in CI when the task includes it | Java 17 or later and curl; elan for Lean |
| `deterministic-tooling` | Finds costs in a project's development loop that a script could remove, builds the smallest tool that removes each one as its own change, and proposes the tools that need a service, money, or settings changes | Nothing |

### Roles

| Role | Claude | Codex | Gemini | Writes |
|---|---|---|---|---|
| `scout` | Haiku medium | `gpt-6-luna` high | `gemini-4-neon` low | no |
| `explorer` | Sonnet medium | `gpt-6.2-sol` medium | `gemini-4-neon` medium | no |
| `worker` | Sonnet medium | `gpt-6.2-sol` medium | `gemini-4-neon` medium | yes |
| `deep_worker` | Fable xhigh | `gpt-6.2-astra` xhigh | `gemini-4-carbon` high | yes |
| `reviewer` | Opus high | `gpt-6.2-sol` high | `gemini-4-neon` high | no |
| `deep_reviewer` | Fable high | `gpt-6.2-astra` high | `gemini-4-carbon` high | no |
| `docs_researcher` | — | `gpt-6.2-sol` medium | — | no |

Claude and Codex role files pin model and effort independently of the configured child defaults. Gemini subagents do not
ship separate role files here; apply the role instructions and pin `gemini-4-neon` or `gemini-4-carbon` with
`thought_level` through the active harness's delegation tool. [Delegation](instructions/delegation.md#routing) defines
the `gemini-4-neon`/`gemini-4-carbon`-only restriction (no Hydrogen or orchestrator subagent pins) and selective
Google-ecosystem and Google Cloud review guidance, and [Effort](instructions/delegation.md#effort) says when a task runs
above its role's pinned effort. Native subagents inherit the parent session's permissions. Codex ignores
`sandbox_mode` in a role file and keeps the parent's sandbox, so its read-only roles rely on their instructions, and its
writing roles can write only when the parent can
([subagent sandbox controls](https://learn.chatgpt.com/docs/agent-configuration/subagents#approvals-and-sandbox-controls)).
Native Claude read-only roles block the edit tools but keep Bash so reviewers can rerun checks.

### Cross-provider delegation

This pack ships no cross-provider tooling. Agents reach another provider through the active harness's own delegation
mechanism, such as T3 Code's. [instructions/delegation.md](instructions/delegation.md#cross-provider-review) says when
a cross-provider review is needed and what its brief must contain. In a harness without such a mechanism, agents use a
same-provider reviewer and say so in the report.

### Codex config

To reproduce this setup's model defaults and six-child concurrency ceiling, merge these settings into the Codex home's
`config.toml`. Put root keys before any table, and update existing keys instead of duplicating them. The
[Codex configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference) defines them. OpenAI lists
the GPT-6.2 models for the Codex app and CLI only, and the Codex role files pin them too. If you also use the IDE
extension, which shares this configuration, pick a [model](https://learn.chatgpt.com/docs/models) that every client you
use offers.

```toml
model = "gpt-6.2-sol"
model_reasoning_effort = "xhigh"

[agents]
enabled = true
max_concurrent_threads_per_session = 6
default_subagent_model = "gpt-6.2-sol"
default_subagent_reasoning_effort = "medium"

[features]
multi_agent = true
multi_agent_v2 = false
```

### Other tools

For another agent tool that supports `@` includes, point its instruction file at the shared entry point:

```sh
printf '@~/.agents/AGENTS.md\n' > /path/to/tool/instructions-file.md
```

## Repository Files

- `AGENTS.md` — global entry point and router for topic-specific instructions.
- `instructions/` — focused guidance loaded only when the task matches the topic.
- `codex/AGENTS.md`, `codex/agents/` — Codex forwarder and role definitions.
- `claude/agents/` — Claude Code role definitions.
- `skills/` — shared skills, read by Codex directly and linked into Claude Code and Gemini (Antigravity).
- `scripts/` — installers, their shared helpers, and `verify.sh`, which runs every check.
- `tests/` — checks for the installers, pinned models, role parity, the routing tables, and the shared skills.
- `tests/behavior/` — scenario prompts that show how a real agent reads the instructions and when it loads a skill.
  They call a model, so they run only when you ask.
- `tests/toolchain/` — runs the formal verification runner against the real tools. It downloads them, so it runs only
  when you ask.

## Verify

Run the checks after changing the pack:

```sh
sh scripts/verify.sh
```

It runs every stage in order and exits non-zero when any fails: `syntax` (`sh -n` on each shell script), `tests` (each
`tests/*.sh`), `whitespace` (`git diff --check` on every tracked file), `shellcheck` (`-S warning`), and `actionlint`. Name
stages to run only those, such as `sh scripts/verify.sh tests`. A missing `shellcheck` or `actionlint` fails its stage
rather than skipping it.

[`check.yml`](.github/workflows/check.yml) runs the same script on Ubuntu and macOS for every push to `main` and every
pull request; its lint job runs the `shellcheck` stage and actionlint from its pinned container image. `.shellcheckrc`
disables SC1007, because `CDPATH= cd` is intentional. CI has no Codex models cache, so the Codex half of
`tests/models.sh` runs only locally.

`tests/models.sh` checks that every pinned Codex model is offered by the local Codex CLI (`models_cache.json`), and that
Claude models are valid aliases or IDs. `tests/role-parity.sh` checks that each shared role has the same name and
instructions on both platforms. `tests/routing-tables.sh` checks that the routing tables in this file and in `instructions/delegation.md` show the model
and effort that each Claude and Codex role file pins, and keep the Gemini (`gemini-4-neon` and `gemini-4-carbon`)
routing column valid and matching across both files. `tests/skills.sh` checks each skill's
frontmatter, the bundled files its `SKILL.md` refers to, and its line in the Skills section of `AGENTS.md`.
`tests/c4-architecture.sh` tests the C4 model validator and page builder with Node. `tests/formal-verification.sh`
tests the formal verification runner against stubs that replay the real tools' output, so it runs offline.
`tests/verify.sh` checks that `scripts/verify.sh` rejects unknown or merged stage names. The other tests check the
installers. None of these checks shows how a model interprets the instructions.

To see that, run the scenario prompts after you change how agents handle a request or when a skill should load:

```sh
sh tests/behavior/assumptions.sh claude
sh tests/behavior/assumptions.sh codex
sh tests/behavior/skill-triggers.sh claude
sh tests/behavior/skill-triggers.sh codex
```

Each scenario runs one prompt in a throwaway repository with your own CLI configuration. `assumptions.sh` checks what
the agent did to the files, and prints the reply for you to read against the stated expectation. `skill-triggers.sh`
checks that each shared skill loads from a prompt that does not name it and stays unloaded for a near-miss prompt, and
that formal verification changes no files before the user confirms the properties. The runs call a model and take a
few minutes.

To check the formal verification runner against the real TLA+, Alloy, and Lean tools, put Java 17 or later, `lake`
from elan, and curl on `PATH`, then run:

```sh
sh tests/toolchain/formal-verification.sh
```

It downloads the pinned TLA+ and Alloy jars on first use and takes under a minute after that.

After installing, confirm the tools load the shared instructions, roles, and skills:

```sh
cat ~/.claude/CLAUDE.md                 # contains @~/.agents/AGENTS.md
cat ~/.gemini/AGENTS.md                 # contains @[Global Agent Defaults](~/.agents/AGENTS.md)
ls ~/.claude/agents ~/.codex/agents ~/.claude/skills ~/.gemini/config/skills
cd /tmp && claude -p "Which topic file covers delegation in your global instructions?"
cd /tmp && agy -p "Which topic file covers delegation in your global instructions?"
```

After changes are pushed, update another machine with:

```sh
git -C ~/.agents pull --ff-only && ~/.agents/scripts/install.sh
```
