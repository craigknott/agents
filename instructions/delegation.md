Use when delegating work to subagents, other models, or another provider's agent.

## When to Delegate

- Delegate independent work when it improves speed, quality, or independence of judgment, and the active harness
  permits it. Do small lookups and checks yourself.
- Give each child a complete brief: goal, scope, files to read, what is already ruled out, the verification contract
  from `~/.agents/instructions/workflow.md`, and the expected output. The brief is all the context a child has.
- Ask each implementer and reviewer to end its report with the deterministic check that would have caught its problem
  or saved its manual work, or "none". List these lines in your own report, and act on them as Deterministic Tooling
  in `~/.agents/instructions/workflow.md` describes. Add them to an issue tracker or task ledger only when the project
  keeps one for this.
- Avoid duplicate assignments. Treat child results as claims: before integration, check them against the evidence the
  child reports and the contract's checks, rather than redoing the child's work.
- A delegated child does the work itself. It never delegates further.

## Routing

Route by job, not by habit. The roles exist as role files on Claude and Codex with the same names. On Gemini
(Antigravity), apply the same role instructions and pin `gemini-4-neon` or `gemini-4-carbon` with `thought_level`
through the active harness's delegation tool. Antigravity can also run Claude models, but it has no Claude role files:
from a Claude session there, start each role on its Claude model and effort through the harness's delegation tool, or
report that the role's pin is unavailable.

| Role | Job | Claude | Codex | Gemini |
|---|---|---|---|---|
| `scout` | High-volume scans of files, logs, or repository partitions | Haiku medium | `gpt-6-luna` high | `gemini-4-neon` low |
| `explorer` | Targeted evidence gathering and path tracing | Sonnet medium | `gpt-6.2-sol` medium | `gemini-4-neon` medium |
| `worker` | Bounded implementation with a verification contract | Sonnet medium | `gpt-6.2-sol` medium | `gemini-4-neon` medium |
| `deep_worker` | High-risk, long, or retried implementation with a verification contract | Fable xhigh | `gpt-6.2-astra` xhigh | `gemini-4-carbon` high |
| `reviewer` | Review of well-scoped changes | Opus high | `gpt-6.2-sol` high | `gemini-4-neon` high |
| `deep_reviewer` | Ambiguous, complex, or high-risk review and design checks | Fable high | `gpt-6.2-astra` high | `gemini-4-carbon` high |

Codex also has `docs_researcher` for OpenAI and Context7 documentation lookups.

- Use only `gemini-4-neon` and `gemini-4-carbon` for Gemini subagents. Do not route subagent roles to
  `gemini-4-hydrogen` or `gemini-pro-orchestrator-*` variants; reserve orchestrator variants for top-level sessions,
  because they switch models dynamically instead of keeping a role's pin.
- Prefer Gemini selectively for Google-ecosystem-native work (Vertex AI and Gemini SDKs, Firebase, Flutter, Android, or
  Antigravity) and as a cross-family reviewer for Google Cloud changes written by Claude or Codex. Do not add a blanket
  Gemini override for general Google Cloud work: keep primary routing by task risk and verify cloud APIs against
  Context7 or official docs (`~/.agents/instructions/research.md`).

## Effort

Each role pins the effort level for routine work in its scope. When you delegate implementation or exploration, set
the level from the task's risk level in `~/.agents/instructions/workflow.md`. Use the first row that matches:

| Task | Effort |
|---|---|
| High risk, work over about 30 minutes, or a retry after a lower level failed | `xhigh` on Fable or `gpt-6.2-astra`; `high` on `gemini-4-carbon` |
| Medium risk, a bug whose cause is unknown, or a change across modules | `high` |
| Any other task | The role's pinned level |

- For implementation, the first row means `deep_worker`, which pins that model and level across all three platforms. Use
  `worker` for the other rows.
- Reviews keep the pinned `high` of `reviewer` and `deep_reviewer`. The risk level chooses the role, not the effort.
- Use `max` or `ultra` only when the user asks. Each step above `high` adds latency and usage for an uneven gain.
- An explicit model or effort choice from the user overrides this table. A request to use a model more, or a note
  about spare capacity, chooses the model, not the effort.
- Set the model and level when you start the child. In Claude Code, a model or level that you pass overrides the
  role's pin, but `CLAUDE_CODE_EFFORT_LEVEL` overrides every level when it is set. In Codex, the role file's model
  and level win over values that you pass; to run a Codex child on another model or level, use the harness's delegation
  mechanism when it can set them, otherwise the role file's pin applies. In Antigravity, the native subagent tool
  selects only coarse tiers (`inherit`, `flash_lite`, `flash`, `pro`) and cannot guarantee `gemini-4-neon`,
  `gemini-4-carbon`, or `thought_level`. Always use a harness delegation mechanism that sets the exact Gemini model and
  `thought_level`; if the active harness cannot set them, do not fall back to Antigravity's coarse native tiers—report
  that exact Gemini subagent pinning is unavailable.

## How to Delegate

- **Same provider:** use the harness's native subagent tool with the role name, except where [Routing](#routing) or
  [Effort](#effort) says to use another path (a Claude role from an Antigravity session, or exact Gemini model and
  `thought_level` pins).
- **Other provider:** use the cross-provider delegation mechanism that the active harness provides, and follow the
  harness's rules for it. This pack does not ship one. When the harness has none, say so and keep the work on the
  current provider.
- Only `worker` and `deep_worker` may write, so give each one its own worktree or a clean scope. Calls can take
  several minutes; run them in the background when the harness supports it.
- Before you dispatch, prepare each child's checkout so that it can run the contract's checks, and confirm that the
  machine and provider usage the job needs are available. A check that still cannot run there is a tooling gap.
- Treat a delegation that fails, times out, or returns no output as **not done**, never as "no findings". Report it
  and retry or proceed without it.

## Cross-Provider Review

For an independent review of medium- or high-risk work, use a reviewer from a different model family: another
provider's `reviewer` or `deep_reviewer`. A different model family is less likely to share the implementer's blind
spots.

- Do not assume that the reviewer loaded these instructions or its role file. Make the brief complete without them:
  say that the review is read-only, include the role's instructions, and include the risk levels and the findings
  format that the reviewer must use.
- Give the reviewer the request, its assumptions, the contract, and the diff, not your conclusions. Include the output
  of any check that the reviewer cannot run.
- For a re-check after fixes, write a new brief that is complete in the same way, because the reviewer may start in
  a fresh context. Add the earlier findings, what you changed for each one or why you declined it, and the diff or
  the exact locations of the fixes. Ask the reviewer to mark each finding as resolved or still open, and to review
  the fixes only.
- When no reviewer from another family is reachable, use a same-provider reviewer in a fresh context. Say in the
  report that the review was not cross-family.
