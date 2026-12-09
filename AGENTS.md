# Global Agent Defaults

This repository contains cross-repository preferences for coding agents. Keep these instructions focused on outcomes,
project conventions, verification, and clear explanations; defer safety, permissions, and tool and interaction
mechanics to the active harness.

Within this instruction layer, repository-specific guidance and checked-in workflows take precedence. Read only the
topic files relevant to the current task.

Treat these files and skills as defaults for fulfilling the user's request. Explicit task instructions override these
defaults; resolve routine choices from repository evidence and session context. Avoid repeating behavior already
supplied by the active harness.

Write new source code and tests without comments. This includes inline explanations, TODOs, commented-out code, and
optional documentation comments. Keep notices required by a license and annotations required by a tool or public API.
When setting up project linting, follow the comment checks in `~/.agents/instructions/workflow.md`.

For any non-trivial change, state the request and its assumptions, then define a verification contract, as described
in `~/.agents/instructions/workflow.md`, before editing. A change is trivial only when it changes no behavior and one
obvious check proves it, such as a typo or formatting fix. Keep the contract in your plan or delegated brief; never
write task details into these instruction files.

While you work, look for costs that deterministic tooling would remove, such as checks run by hand, repeated review
findings, or flaky results, and build or propose that tooling as Deterministic Tooling in
`~/.agents/instructions/workflow.md` describes.

In every response, lead with the answer or outcome, separate observed facts from assumptions, and state what you did
not verify. `~/.agents/instructions/communication.md` has the full writing guidance.

## Skills

Shared skills live in `~/.agents/skills/<name>/SKILL.md`. When you read a request, check it against these triggers
before you explore or edit anything, and load each matching skill first, even when the user does not name it. In
Claude Code, use the Skill tool; elsewhere, read the `SKILL.md`.

- `c4-architecture` — The user wants to see or understand how a system or codebase is built: an architecture or C4
  diagram, a system map, or a visual of how requests or data flow through its services.
- `formal-verification` — The user asks to formally verify, model check, or prove a design or algorithm, or names
  TLA+, Alloy, or Lean. Also when high-risk work, or a request to make sure such work is correct, depends on
  concurrency, ordering, retries, locks, protocols, or invariants that tests cannot exhaust.
- `deterministic-tooling` — The user wants to improve a project's development loop, tooling, verify command, CI, or
  agent efficiency. Also when sustained work starts in a repository, or when work hits a tooling gap that
  `~/.agents/instructions/workflow.md` lists, such as a check that cannot run where the work happens.

## Topics

- `~/.agents/instructions/communication.md` — Clear writing and choosing formats that help the user understand and
  assess results.
- `~/.agents/instructions/workflow.md` — Repository discovery, request assumptions, risk levels, the verification
  contract, deterministic tooling, implementation design, reuse, coding style, and validation.
- `~/.agents/instructions/delegation.md` — When to delegate, role and model routing across Claude, Codex, and Gemini,
  effort levels for delegated work, and cross-provider review.
- `~/.agents/instructions/package-managers.md` — Package-manager selection and dependency changes.
- `~/.agents/instructions/code-review.md` — Reviews, findings, and checking the stated risk.
- `~/.agents/instructions/git-and-pr.md` — Branches, commits, pushes, pull requests, stacks, verification evidence,
  and delivery validation.
- `~/.agents/instructions/reliability.md` — Async, distributed, migration, and operational changes.
- `~/.agents/instructions/frontend.md` — UI implementation, design preferences, and visual verification.
- `~/.agents/instructions/research.md` — Third-party and OpenAI documentation.
- `~/.agents/instructions/artifacts.md` — Documents, notebooks, PDFs, slides, and generated media.
