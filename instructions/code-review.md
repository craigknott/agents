Use for code reviews, audits, readiness checks, and risk assessments. Review without editing unless fixes are requested.

## Findings

- Lead with actionable findings ordered by severity.
- Check the request before the diff: confirm that the change does what was asked, and report a wrong or unstated
  assumption as a finding.
- Prioritize correctness, regressions, security, missing tests, reliability, and maintainability.
- Give each finding a precise file and line reference, explain its impact, and avoid style-only comments.
- Say how you confirmed each finding, such as the check you ran or the code path you traced. Mark a suspicion that
  you could not confirm as unconfirmed.
- For each finding, name the deterministic check that would have caught it, such as a test, lint rule, or invariant
  check, or say that none would.
- Apply the reviewability and readability guidance in `~/.agents/instructions/workflow.md`. Treat its size guidance as
  a trigger to check reviewability, not a hard limit. Report concrete blind spots or maintainability risks rather than
  personal style preferences.
- Treat missing verification evidence for behavior a person can see or run as a validation gap. Treat a check that
  was changed, skipped, or mocked to pass, without a stated reason, as a finding.
- If there are no findings, say so and note any validation gaps or residual risk.

## Re-checks

When you are asked to re-check fixes for earlier findings:

- Mark each earlier finding as resolved or still open, and say what you checked. When the author declined a finding,
  say whether you accept the reason.
- Review the fixes for new problems. Leave the unchanged code alone, unless a fix exposes a problem in it or the
  first review missed a serious defect.

## Acting on Findings

When you receive findings from a reviewer, a review tool, or several reviewers:

- Treat each finding as a claim, not a fact. Reviewers, including strong models, produce false findings: they misread
  code, assume behavior it does not have, or flag something the change already handles. Before you act on a finding,
  confirm it in the code, and reproduce it with a check when practical.
- Decline a finding that does not hold up, and give the evidence. Do not change code only because a reviewer asked.
- Weigh a finding by its evidence, not by the reviewer's model, confidence, or how many reviewers repeated it.
  Reviewers can share a blind spot, and a lone reviewer can be right.
- When reviews disagree, such as one flagging a defect that another passed or two asking for conflicting fixes,
  reconcile them before you act. Name the specific claim they differ on, settle it with the code or a check, and
  record which position held and why. When the evidence cannot settle it, send the disputed claim and both positions
  to a fresh reviewer, or report it to the user as unresolved. Never settle it by majority or by picking one side.
- In the report, list each finding as fixed or declined with its evidence, and each disagreement with how you
  resolved it.

## Risk

Classify risk with the levels in `~/.agents/instructions/workflow.md`. Name the concrete risk driver rather than
reporting only the level. When the author stated a level, check it against the diff.
