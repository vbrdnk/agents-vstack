# Briefs

A brief is the whole prompt a worker gets. Workers start with a fresh context, so the brief stands alone. Keep it short and point at files instead of pasting them.

Every brief has these parts:

```
Goal: <one line from brief.md>
Run folder: <absolute path to ~/claude-crew/<repo>/<slug>/>
Branch: <run branch>                      (developer, junior, tester only)
Read first: <paths, in reading order>
Task: <what this agent does in this step>
Write: <absolute path of the report file>
Done when: <the check that proves it>
Scratch: <run folder>/scratch/           (temporary files: fixtures, probes, sample data; never /tmp)
```

Use absolute paths. In `brief.md`, only **Decisions from intake** is the user's intent; **Lead assumptions** are proposals. Tell debaters and reviewers to score fidelity only against the decisions, and that they may argue against an assumption.

Never paste the lead's opinion, preference, or reasoning into a reviewer or debater brief: a judge that sees the conclusion leans toward it.

## Per role

**researcher**
- Task: the question, and what a complete answer looks like.
- Say whether it is a lookup or a comparison. For a comparison, list the options and the criteria.

**architect**
- Read first: `brief.md`, then each `research*.md` in the run folder, listed by name.
- Task: "Plan this change. Write plan.md in the format from `<path to references/artifacts.md>`."
- On a re-plan, add the user's feedback or the verdicts, and the previous plan's path.

**debater, doubt mode**
- Paste the adversarial prompt from step 3 of **thinking:doubt**, with the ARTIFACT (the fork as written in plan.md, plus the code it touches) and the CONTRACT (the constraints from brief.md). Not the claim, not the lead's view.

**debater, A vs B mode**
- Option A, option B, the constraints, and a rubric of 3 to 6 criteria the lead wrote before reading any argument.

**developer**
- Read first: `brief.md`, `plan.md`, every `verdict-*.md`.
- Task: "Implement the tasks in plan.md in order."
- On a fix round: write to `fix-<n>-dev.md`. Also the findings it owns (copied from the latest review file, `review.md` or `review-<n>.md`, with their locations), the previous reports, and "fix only these findings".

**junior**
- Read first: the latest review file, `review.md` or `review-<n>.md`.
- Task: the list of `mechanical` findings it owns, copied with their locations.
- Write: `fix-<n>-junior.md`.

**tester**
- Read first: `plan.md`, the latest developer or fix report.
- Task: "Verify the change against plan.md. Add missing behavior tests at the plan's test seams."

**reviewer**
- Read first: `brief.md`, `plan.md`, `review-handoff.md`, the latest developer and test reports.
- Base: the commit the run branched from, recorded in `log.md`.
- Task: "Review on the Spec and Standards axes."
