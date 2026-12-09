---
name: deterministic-tooling
description: Use when the user asks to improve a project's development loop, developer tooling, verify command, CI, or how efficiently agents work in it; when starting sustained or multi-agent work in a repository; and when work hits a tooling gap that the Deterministic Tooling section of workflow.md lists, such as a check that cannot run where the work happens, a result that depends on machine load, the same review-finding class twice, a repeated manual step, an agent waiting on a long job, or a rule repeated as prose, even if nobody mentions tooling.
---

# Deterministic Tooling

## Overview

Find the places where agents pay, again and again, for an answer that a script could give, and replace them with the
smallest deterministic tool: a script, fixture, test, lint rule, analyzer, hook, or CI job that gives the same answer
every time without a model's judgment.

**Core principle:** a tool counts only when it runs from one committed command and has been seen to fail on a planted
defect. A tool that has never failed proves nothing.

## Build or Propose

Build the tool in the current session only when all of these hold:

- the user or the repository's instructions ask for tooling work, or the current task's oracle needs the tool;
- it lives in the repository's tracked files;
- it adds no running service, paid resource, or dependency that the repository's owner has not accepted;
- you can verify it now, in this session.

Propose it instead, with what it replaces and what it costs, when it would:

- install or start a persistent service, daemon, or scheduled job;
- spend money or provider usage;
- change CI configuration or repository settings that the task did not ask for;
- touch another machine, such as a remote test host;
- change how every agent works, such as a new MCP server, a global hook, or global configuration.

A skill or instruction that governs the tool keeps its own gates, such as the `formal-verification` confirmation
gate. When it calls for a CI change that the task did not ask for, propose that change instead of making it. A
delegated child never builds tooling. It reports the gap and the check it could not run.

## Workflow

1. **Inventory.** Record what exists, with `path:line`: the documented verify command, what CI actually runs (a CI
   that starts no jobs is not a check), how a fresh or delegated checkout is prepared, lint and analyzer rules,
   commit hooks, test kinds (unit, property, end-to-end, mutation), how long jobs run, and where task state lives.
2. **Collect costs.** List what the work paid for without a tool: checks run by hand, manual setup, flaky or
   load-dependent results, repeated review findings, rules restated in briefs, turns spent waiting. Use the session,
   review reports, and the tooling lines that implementers and reviewers return.
3. **Match.** Map each cost to a tool with the catalogue below. Rank by the cost it removes against the effort to
   build and maintain it. Keep the top one or two.
4. **Build.** For each tool that passes Build or Propose, make it its own small change with its own verification
   contract (`~/.agents/instructions/workflow.md`). Plant one realistic defect and show that the tool fails on it,
   then remove the defect. Add the tool to the repository's verify command and its `## Verify` section, or propose
   that section when it is missing.
5. **Propose.** For each other tool, give the cost it removes, what it needs, and what it changes outside the
   repository. Do not start it.
6. **Report.** List each tool as built (with the failing and passing runs) or proposed (with its cost), and the gaps
   you saw but did not rank.

## Catalogue

| Cost seen | Tool | Proof it can fail |
|---|---|---|
| CI starts no jobs, or each agent runs the gate by hand | One committed verify command that CI also runs | Break one check; the command exits non-zero locally and in CI |
| Verify needs a hand-made database or service, or two runs collide | A verify command that provisions throwaway services on free ports with unique names and cleans up | Run two copies at once; both pass. Stop a service; the run fails clearly |
| Delegated checkouts cannot run checks | A checkout bootstrap script, run before dispatch | Run it in a fresh worktree; the verify command then passes there |
| Behavior is checked with a throwaway browser or CLI script, or external services block end-to-end tests | A committed end-to-end harness with stubs for external services | Break the stubbed flow; the harness fails |
| Reviews report the same defect class twice | A lint rule or static check for that class | The rule flags a planted instance and passes the fixed code |
| A rule is restated as prose: commit format, paths never to stage, banned APIs | A hook, lint rule, or analyzer that fails the build, such as a banned-API analyzer for sources of nondeterminism | Commit or build a planted violation; it is refused |
| An invariant is proven one code path at a time, or reviewers find livelocks that tests missed | An invariant or livelock detector run by the tests, such as "the same entity repeats the same transition N times in M steps" or a lock-order assertion | Plant the bad transition or order; the detector names it |
| A deterministic system drifts, or save and load disagree | A divergence finder that hashes state per step and subsystem and reports the first step and subsystem that differ | Inject one nondeterministic change; it reports that step and subsystem |
| Serialization, boundary, or precision bugs reach review | Property tests or fuzzing on round trips and boundaries | Break the round trip for one value; a property fails with a minimal case |
| Reviewers ask whether a test can fail | Mutation testing on changed files | It reports surviving mutants on a weak test |
| Golden fixtures are re-recorded by hand and collide | A re-record script that shows intended differences and refuses unexpected ones | Change an unrelated field; the script refuses |
| Timing checks pass or fail with machine load | A quiet gate before timing stages that reports "inconclusive", never "fail", when the machine is busy; resource groups that limit parallel heavy jobs | Load the machine; the gate reports inconclusive instead of a failure |
| Agents wait on, restart, or lose long jobs; locks stall delegates | A persistent job queue with resource groups (propose: it is a service) | A queued job survives a harness restart |
| Task state is lost at hand-offs | Task state in the issue tracker or a committed ledger | A fresh session can resume from it alone |
| Worktrees or build output fill the disk | A worktree and cache prune that lists what it would remove before removing it | Its dry run lists a merged worktree and keeps an unmerged one |
| A dispatch fails because a machine is asleep or a usage limit is reached | A readiness check before dispatch: the machine answers, and usage leaves room for the job | Point it at an unreachable host; it stops the dispatch with a clear message |

For a design-level invariant that tests cannot exhaust, use the `formal-verification` skill instead of a runtime
detector.

## Keeping Tools True

- Run each tool from the verify command, so a tool nobody runs cannot rot quietly.
- When a tool fails on correct code, fix the tool, report why, and keep its planted-defect proof.
- Remove a tool when the cost it removed no longer exists.
