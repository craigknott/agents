---
name: formal-verification
description: Use when the user asks to formally verify, model check, or prove a design or algorithm, or mentions TLA+, PlusCal, Alloy, or Lean; and when high-risk work depends on concurrency, ordering, retries, leases, locks, distributed protocols, state machines, or permission or data-model invariants that tests cannot exhaust, even if the user only asks to make sure it is correct.
---

# Formal Verification

## Overview

Add machine-checked models for the parts of a project where bugs hide in interleavings, rare states, or unbounded
inputs, and run them in the project's verify command, and in CI when the task includes CI.

**Core principle:** the user confirms what "correct" means before any model exists, and a check counts only after it
has been seen to fail on a planted bug.

## The Confirmation Gate

Steps 1 to 3 are read-only. Make no edits of any kind, including models, proofs, manifests, scripts, tests,
application code, documentation, and CI, until the user has answered the questions in step 3. When nobody can answer,
as in a headless run or a delegated child, finish steps 1 and 2, give the proposal from step 3, and stop.

| Thought | Reality |
|---|---|
| "The properties are obvious from the code." | The code is what is being checked. A spec copied from it agrees with its bugs. |
| "I'll write the model now and confirm later." | A model built on the wrong properties is wasted work and false confidence. Ask first. |
| "The bug is obvious; I'll fix it first." | Report it in the proposal. A fix made before the properties are agreed has nothing to be checked against. |
| "The check passed on the first run." | A check that has never failed proves nothing. Run the witness and the mutants. |
| "The invariant is too strict; I'll relax it." | A counterexample is a finding. Change a confirmed property only when the user agrees. |
| "TLC found no violation, so it is proved." | Say "no violation in any state with 3 workers and 2 jobs". Only a Lean proof without `sorry` is a proof. |

## Workflow

1. **Triage.** Look for shared state under concurrency, leases and locks, retries and idempotency, distributed
   protocols, cache invalidation, state machines, permission models, data-model invariants, and small pure algorithms
   whose correctness matters. For each candidate, give the failure it could cause, why tests miss it, and the code
   paths with `path:line`. Pick the one or two that matter most. When nothing earns a formal check, say so, suggest
   property-based tests instead, and stop.
2. **Choose the tool.** Use the cheapest tool that answers the question.

   | The question | Tool | Why |
   |---|---|---|
   | Can an ordering, interleaving, crash, timeout, or retry break it? | TLA+ with TLC | Explores every interleaving of a bounded model; checks safety and liveness |
   | Can data, configuration, or permissions reach an invalid shape? | Alloy 6 | Relational; finds small counterexamples fast; `var` covers simple change over time |
   | Is this pure function correct for every input? | Lean 4 | Unbounded proof; the most effort, so keep the function small |

3. **Confirm the expected behavior.** Ask the user, with the harness's question tool when there is one. Present:
   - the component and code paths, with `path:line`;
   - each property in plain language, marked safety ("never …") or liveness ("eventually …");
   - the environment assumptions: what can crash, time out, repeat, or arrive out of order, and how clocks behave;
   - the bounds, such as 3 workers, 2 jobs, and 2 retries, and that results hold only within them;
   - the tool, the reason for it, and what is out of scope.

   Ask the user to confirm or correct each item. Write the confirmed list, with the date, to `formal/README.md`.
   From now on these properties are fixed.
4. **Model.** Read the reference for the tool first: [references/tla.md](references/tla.md),
   [references/alloy.md](references/alloy.md), or [references/lean.md](references/lean.md). Model the code at the
   current commit. For concurrency, make each atomic operation of the code one step of the model; a read followed by
   a write in the code is two steps. In `formal/README.md`, map each model action, predicate, or theorem to the code
   it represents, and record the commit. Keep spec and proof files free of comments; explanations go in
   `formal/README.md`.
5. **Check, with a witness.** Check each property. For each one, also add a witness, which shows that the model
   reaches the states the property is about:

   | Tool | Witness | Manifest row |
   |---|---|---|
   | TLA+ | A config whose only invariant says the goal is never reached, with `CHECK_DEADLOCK FALSE` when the model can terminate; TLC must violate it | Its own `violation` row |
   | Alloy | A `run … expect 1` in the same model | Covered by the model's `pass` row |
   | Lean | An `example` proving the theorem's hypotheses can hold | Covered by the project's `pass` row |
6. **Mutate.** For each property, plant one realistic bug in a temporary copy of the model, such as a dropped guard,
   a check-then-act split into two steps, or a missing release. Confirm that the check fails with a counterexample.
   Record each mutant and its result in `formal/README.md`; do not commit the mutants. When no mutant breaks a
   property, the model is too weak: fix it or tell the user.
7. **Counterexamples.** When a real check fails, read the trace and decide whether the model or the code is wrong.
   When the code is wrong, reproduce the trace as a failing test in the project's own test suite when practical, and
   show the user the trace and the test. When the model is wrong, fix the model to match the code, never to make the
   property pass.
8. **Integrate.**
   - Copy `<skill>/assets/verify.sh` to `formal/verify.sh`, where `<skill>` is the folder that contains this file.
     Write `formal/checks`, following `<skill>/assets/checks.example`: a `pass` row for each TLA+ spec, Alloy
     model, and Lean project, and a `violation` row for each TLA+ witness config.
   - Run `sh formal/verify.sh` and confirm that every line passes.
   - Add it to the project's verify command, such as its verify script, Makefile target, or package script, and to
     the `## Verify` section of the project's `AGENTS.md`. Propose that section when it is missing.
   - When the task includes CI, adapt `<skill>/assets/formal-verification.yml` into `.github/workflows/` for GitHub
     Actions, or add `sh formal/verify.sh` to the existing pipeline for other CI. Otherwise propose that CI change.
     Push or open a pull request only when the user asks.
9. **Report.** Give the confirmed properties, the tool and bounds, the result of each check, the witnesses and
   mutants, any counterexamples and what they mean for the code, and what stays unverified, including the gap
   between the model and the code. Use "proved" only for Lean theorems without `sorry`; for TLC and Alloy, say
   "no violation within" the bounds.

## Keeping the Model True

- When the code mapped in `formal/README.md` changes, update the model in the same change and rerun the checks.
- Turn each counterexample that exposed a code bug into a regression test in the project's own suite.
- Where practical, derive property-based tests from the invariants, so the real code is checked against the same
  properties as the model.
