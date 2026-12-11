Use when exploring, changing, or validating a repository.

## Repository Evidence

- Inspect the nearest repository instructions, manifests and lockfiles, scripts, CI, test configuration, and nearby code
  relevant to the task.
- Follow established architecture, naming, ownership, and error-handling patterns.
- Keep a repository's agent instructions in `AGENTS.md`, which Claude Code, Codex, and Antigravity read natively. Do not add a
  `CLAUDE.md` or `CLAUDE.local.md` beside it: either one stops Claude Code from reading `AGENTS.md` by default. When a
  repository already has both, propose merging them into `AGENTS.md`.

## Request and Assumptions

Before you define the contract, state the outcome the user wants in one or two sentences. Then list the assumptions
that outcome depends on: scope, intended behavior, compatibility, data, and delivery destination.

- Resolve each assumption from evidence first: the request, the session, the repository and its history, and its
  documentation. Do not ask a question that you can answer by looking.
- Ask before editing only when an assumption is still open and a wrong guess would materially change the result,
  change a public contract or stored data, be hard to reverse, or waste substantial work. Ask these questions
  together. Give the options and your recommendation. Continue the work that does not depend on the answer.
- For every other open assumption, choose the conventional and most reversible option, record it, and proceed.
- When nobody can answer, as in a delegated child or an unattended run, do not guess a blocking assumption. Finish
  the independent work, then stop and return the question.

## Risk

Set the risk level before editing, and name the concrete driver rather than only the level. Raise the level when you
learn something that changes it.

- **Low:** Documentation, tests, or isolated internal changes with no public behavior change.
- **Medium:** User-visible behavior, shared paths, dependencies, configuration, or non-critical API changes.
- **High:** Authentication, data integrity, payments, migrations, public contracts, difficult rollback, or materially
  incomplete validation.

## Verification Contract

Before editing on any non-trivial task, define this contract and keep it current.

1. **Request:** the outcome and the assumptions it depends on. Mark each assumption as confirmed by evidence or
   chosen by you.
2. **Risk:** the level and its driver.
3. **Done when:** observable acceptance criteria, each tied to one check.
4. **Oracle:** the command or observation that proves each criterion. Prefer, in order: an existing or new failing
   test; the real consumer (run the CLI, call the endpoint, render the page); a typed parse or schema check; recorded
   manual inspection. Reading the code is not an oracle.
5. **Baseline:** run the checks before changing anything. Record failures that already exist so they are not mistaken
   for regressions.
6. **Red first:** for bugs and new behavior, show the check failing before the fix when practical. When you add a
   check, confirm it can fail. When you cannot reproduce a bug, say so: a code-path explanation is a hypothesis, not
   a reproduction.
7. **Loop:** edit, run the narrowest check, then run the full required checks at the end. Broaden or repeat checks
   only for new changes, failures, or a concrete unresolved risk; passing checks should lead to delivery. If one
   check fails three times after different fixes, stop patching and re-diagnose the cause. Do not change, skip, or
   mock away a failing check to make it pass. Change a check only when the check itself is wrong, and report that
   with the reason.
8. **Independent check:** for medium or high risk, ask a reviewer from a different model family to check the request,
   its assumptions, the contract, and the diff. For high risk, also get the request and the contract reviewed before
   you edit. A change that you make after the review, such as a fix for a finding, is unreviewed. Set its risk level
   on its own. For medium or high risk, send it back to the same reviewer role for a re-check. For low risk, verify
   it yourself and report it as not re-checked. A task gets at most two re-checks after the first review. When the
   second one still asks for a change, fix or decline each finding and verify each fix yourself. Do not start a third
   re-check: report those fixes as not re-checked, and do not describe the change as fully reviewed. Follow
   `~/.agents/instructions/delegation.md`, and verify findings before acting on them as
   `~/.agents/instructions/code-review.md` describes.
9. **Report:** give the outcome, then the assumptions you acted on, each with its evidence or reason, so the user can
   correct one without reading the diff. Then give each criterion with its evidence (command and result, or a
   screenshot or recording of the running system), and state what stayed unverified. When the change was reviewed,
   list each finding as fixed or declined, give the reason for a declined one, and name any fix that was not
   re-checked. For a pull request, put this evidence in its description as
   `~/.agents/instructions/git-and-pr.md` describes.

If no oracle exists, say so before you start. Build the smallest one that works, or ask. If the repository has no
documented verification command, take it from CI or the manifests and propose a `## Verify` section for its
`AGENTS.md`.

## Deterministic Tooling

A script that answers a question the same way every time is cheaper and more reliable than a model that answers it
again. Watch for work that a script could do, and close the gap with the smallest deterministic tool.

Each of these is a tooling gap:

- Sustained work starts in a repository that has no single committed command for every required check, or whose CI
  does not run that command.
- A required check cannot run where the work happens: locally, in a delegated checkout, or in CI.
- A check passes or fails depending on machine load or timing.
- You repeat a manual verification step, or write the same throwaway script, a second time.
- The same class of review finding appears a second time, or reviewers find a class of bug that the tests missed.
- A brief or review restates a rule that a hook, lint rule, or analyzer could enforce.
- An agent spends turns waiting on, restarting, or recovering a long job.

When you find one:

- Name the tool, what it replaces, and what it costs, in your report, even when you build nothing.
- Build the smallest version when the task's oracle needs it, or when the user or the repository's instructions ask
  for tooling work, and it stays in the repository's tracked files, adds no dependency the owner has not accepted, and
  you can verify it now. Deliver it as its own change with its own verification contract. Show once that it fails on a
  planted defect, and add it to the repository's verify command and `## Verify` section, or propose that section when
  it is missing.
- Otherwise propose it, and keep the task's diff to the task.
- Propose, and do not do, anything that installs or starts a persistent service, spends money or usage, changes CI
  configuration or repository settings that the task did not ask for, touches another machine, or changes how every
  agent works, such as a new MCP server or global configuration. Continue the task without it.
- A skill or instruction that governs the tool keeps its own gates, such as a confirmation step. When it calls for a
  CI change that the task did not ask for, propose that change instead of making it.
- A delegated child reports the gap and does not build the tool.

The `deterministic-tooling` skill has a catalogue of common gaps and the tools that close them.

## Backward Compatibility

- Preserve existing public contracts unless the requested outcome requires changing them. Infer routine compatibility
  choices from the task, callers, tests, and repository conventions.
- Treat an unresolved compatibility choice as an assumption, and handle it as Request and Assumptions describes. Apply
  the decision consistently to implementation, tests, documentation, and rollout.

## Design and Implementation

- Reuse canonical definitions and existing abstractions. Generalize only for concrete reuse; avoid duplicate paths,
  speculative indirection, and mechanical fragmentation.
- Keep domain logic and control flow direct. Separate responsibilities when it improves cohesion, understanding, or
  testing.
- Follow the repository's language- and framework-specific style, formatter, linter, and idioms. When local guidance is
  absent, follow the language's official or broadly accepted conventions.
- Keep the diff focused and prefer the underlying fix over a duplicate path, workaround, or unrelated refactor.

## Reviewability and Readability

- Treat reviewability as part of correctness. Shape work as the smallest coherent slice that delivers understandable,
  testable behavior; do not use one-shot completion to justify a diff that is too broad to review confidently.
- Use size as a trigger to split, not as a hard limit. Aim for about 200 changed lines of reviewable code per pull
  request, and split or explain the coupling above about 400. Count hand-written code and tests. Exclude generated
  files, lockfiles, snapshots, vendored code, pure deletions, and mechanical changes from a trusted tool, and say how
  those were produced. A change spread across many unrelated files is too large even when its line count is small.
- When a change is likely to exceed that size, plan the slices before editing and put them in the verification
  contract. Splitting a finished diff afterwards is harder and tends to leave layers that cannot be tested alone.
- Separate independent refactors, dependency or generated-file churn, migrations, and behavior changes when practical.
  If a change cannot be divided safely, explain the coupling and give reviewers a clear path through it.
- Use names that convey intent and keep control flow direct. Express invariants in types, assertions, or tests.
  Record design decisions in project documentation when the reason cannot be inferred from the code.
- Do not sacrifice clarity merely to reduce line count or diff size.

## Comment Checks at Project Setup

Add a parser-based comment check to the project's lint command and run it in CI. Scope it to hand-written source and
tests. When adopting it in an existing project, use a baseline or filter diagnostics to added lines so unrelated
edits do not require deleting old comments. Allow only the specific notices and directives the project requires.

- In an ESLint project, use a local rule that visits `Program`, calls `context.sourceCode.getAllComments()`, and
  reports tokens of type `Line` or `Block`. This preserves executable shebangs. [ESLint comment API](https://eslint.org/docs/latest/extend/custom-rules#accessing-comments)
- For projects using ast-grep, match the comment node kinds in each language's grammar. For example, save the
  following JavaScript rule as `rules/no-js-comments.yml` and run `ast-grep scan --rule rules/no-js-comments.yml`
  against the project's source and test paths. [ast-grep scan](https://ast-grep.github.io/reference/cli/scan.html)

```yaml
id: no-js-comments
language: JavaScript
severity: error
message: Write code without comments.
rule:
  kind: comment
```

Verify the lint command fails on a standalone comment and a trailing comment, and passes on comment markers inside
strings and on each required directive or notice.

## Feature Gates

- Use the repository's existing feature-gate system when new behavior needs staged rollout or independent operational
  control. Avoid adding a gate to a routine fix without a rollout need, or introducing a parallel flag system.
- Test enabled and disabled paths, choose the default according to the compatibility and rollout decisions, and define
  when temporary gates and old paths will be removed.

## Completion and Validation

- Deliver the complete requested behavior, including necessary wiring, edge cases, cleanup, tests, and documentation.
  Do not stop at scaffolding, a partial code path, or avoidable TODOs when the remaining work is in scope and feasible.
- Add or update tests for meaningful behavior changes and regressions. For low-impact documentation, configuration,
  or cosmetic changes, prefer the relevant parser, linter, existing checks, or visual inspection. Do not add tests that
  merely match implementation text or restate instructions.
- Inspect the final diff for unrelated churn, debugging residue, accidental local paths, and test coverage of the
  changed behavior.
