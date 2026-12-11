# Run artifacts

Every run keeps its files in `~/claude-crew/<repo>/<slug>/`, outside the repo. `<repo>` is the name of the repo's top folder; `<slug>` is a short kebab-case name for the goal, for example `add-csv-export`. While a run is between the branch step and close, the repo's git config holds its branch as `crew.activeBranch`; the branch guard reads it there. Agents pass these paths to each other, never pasted contents.

| File | Written by | Purpose |
|---|---|---|
| `brief.md` | lead | Goal, constraints, answers to intake questions, model choices |
| `research.md`, `research-<n>.md` | researcher | Facts the plan depends on, each with a source; numbered when researchers run in parallel |
| `plan.md` | architect | The contract the developer builds against |
| `verdict-<n>.md` | debater | One verdict per contested fork |
| `dev-report.md` | developer | Tasks, commits, checks, deviations |
| `test-report.md` | tester | Test-case table, results, commands |
| `review-handoff.md` | lead | Change summary from **git:review-handoff** |
| `review.md` | reviewer | Spec and Standards findings |
| `fix-<n>-dev.md` | developer | Behavioral fixes in fix round n |
| `fix-<n>-junior.md` | junior | Mechanical fixes in fix round n |
| `log.md` | lead | One line per step: time, role, model, status |
| `scratch/` | any worker | Temporary files; deleted at close |

A later round never overwrites an earlier file. Number it instead, for example `review-2.md`.

## brief.md

```markdown
# <goal in one line>

## Repo
<absolute path of the repo's top folder>

## Goal
<what the user asked for, restated, and the smallest change that meets it>

## Constraints
<stack, files or areas in scope, what must not change>

## Decisions from intake
<only what the user said: each question and their answer, quoted or closely paraphrased>

## Lead assumptions
<everything the lead filled in on its own: defaults, conventions, readings of an ambiguous ask; each with why.
Judges and reviewers weigh these as proposals, not requirements.>

## Branch
<run branch, filled in at the branch step>

## Model choices
<any per-call model override and why, for example "researcher on opus: library choice">
```

## plan.md

```markdown
# Plan: <goal>

## Goal
<one or two lines, copied from the brief>

## Current state
<what exists today, with path:line pointers>

## Chosen shape
<types, signatures, module boundaries; sketches only>

## Rejected shape
<the other shape, and why it lost>

## Tasks
1. <task>: <files> - done when <check>
2. ...

## Test seams
<where tests attach, highest seam possible, and the existing tests to follow>

## Contested forks
<each decision where either side is defensible and costly to reverse; "None" if none>

## Assumptions
<every claim not checked against code or docs>

## Out of scope
<what this change does not do>
```

## Status line

Every worker report ends with one status line and its evidence:

- `PASS`: done and checked. Name the check and its result.
- `ISSUES`: problems found. List every one with a location or a command and its output.
- `BLOCKED`: cannot continue. Name the blocker and what would remove it.

A report without a status line or evidence counts as `BLOCKED`.

## review.md

```markdown
# Review

## Spec
- [blocker|should-fix|nit] [mechanical|behavioral] path:line - <finding> (plan: "<quoted line>")

## Standards
- [blocker|should-fix|nit] [mechanical|behavioral] path:line - <finding> (rule: <source>)

## Summary
<count per axis; worst finding per axis>

<status line>
```
