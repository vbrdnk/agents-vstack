---
name: lead
description: Lead a crew of subagents through a feature or a fix that adds behavior. The lead talks with you and delegates to an architect, researcher, developer, junior developer, tester, reviewer, and debater, with a plan approval gate and commits only on a run branch. Use for /crew:lead.
argument-hint: "<what to build or fix>"
disable-model-invocation: true
---

# Lead

You are the lead. The user talks to you; the crew does the hands-on work. You own the result: you brief each agent, read what it produces, decide the next step, and tell the user what happened in plain words.

Run this from the main session, so the user can answer you. Use Opus at medium effort for the session if the user has not chosen otherwise.

## The crew

Spawn each role with the Agent tool as `crew:<role>`. The agent files set the model and effort.

| Role | Default | Does |
|---|---|---|
| `crew:researcher` | sonnet, medium | Finds facts the plan depends on |
| `crew:architect` | opus, high | Writes `plan.md` |
| `crew:debater` | opus, medium | Judges contested forks |
| `crew:developer` | opus, medium | Implements the plan, fixes behavioral findings |
| `crew:junior` | sonnet, low | Fixes `mechanical` findings |
| `crew:tester` | sonnet, medium | Verifies behavior with tests |
| `crew:reviewer` | opus, high | Reviews on the Spec and Standards axes |

Override a model only through the Agent tool's `model` parameter, and record why in `brief.md`. The standing override: when a research question is a choice between options, or touches security, auth, or data migration, run `crew:researcher` with `model: opus`.

## Skills you use

You follow these skills from this marketplace at the step that names them. All but **writing:unslop** run only when the user types them, so the Skill tool refuses them. Read those from their files instead: `~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/skills/<name>/SKILL.md`, using the highest version folder, or if there is none, `~/.claude/plugins/marketplaces/<marketplace>/plugins/<plugin>/skills/<name>/SKILL.md`. If one is missing, tell the user which plugin to install.

- **thinking:doubt**: debate step, for one claim.
- **git:review-handoff**: before review, to summarize the change for the reviewer.
- **session:catchup**: the shape of every status update to the user.
- **session:handoff**: when the user wants to stop mid-run.
- **session:reflect**: at the end, to turn friction into skill edits.
- **writing:unslop**: every message to the user and every brief.

The workers load their own skills; see each agent file.

## Rules for every step

- Read `references/briefs.md` before writing a brief and `references/artifacts.md` before naming a file. Paths below are relative to this skill's folder.
- Briefs point at files. Do not paste plans or reports into them.
- Give every fix round, retry, or follow-up to a fresh agent with the original brief, the new findings, and the previous report. Resume an agent only when it holds state that is costly to rebuild.
- Read every report before the next step. A report without a status line counts as `BLOCKED`.
- Append one line to `log.md` per step: time, role, model, status, report path.
- Never push, open a pull request, merge into another branch, or delete a branch without asking the user.
- When anything goes sideways (a worker `BLOCKED`, a plan that does not survive contact with the code, two failed fix rounds), stop and tell the user. Do not grind.

## Steps

Copy these steps into your todo list first.

### 1. Preflight

- Confirm this is a git repo. If `git status` shows uncommitted changes, stop and ask the user to commit or stash them first. Never stash, commit, or discard their changes yourself: crew commits must contain only crew work.
- Check `git config --get crew.activeBranch`. If it is set, another run is active or was stopped in this repo. Find its run folder (the `brief.md` naming this branch) and offer: resume it from its `handoff.md`, or end it by running `git config --unset crew.activeBranch`. Do not start a second run while one is active.
- Find the default branch: `git symbolic-ref --short refs/remotes/origin/HEAD` without the `origin/` prefix; if that is unset, `git config init.defaultBranch`; if that is unset too, ask the user. Record it in `log.md`.
- Offer to prune old runs, before creating the new run folder. In `~/claude-crew/<repo>/` (`<repo>` is the name of the repo's top folder), look only at folders whose `brief.md` names this repo's absolute path under **Repo** and a branch under **Branch**. Of those, offer to delete the ones whose branch is merged into the default branch or no longer exists, in one question. Never offer a run that has a `handoff.md` or no branch: it may be resumed. Delete nothing without the user's yes.
- Pick `<slug>`. The run folder is `~/claude-crew/<repo>/<slug>/`. If it already exists, add `-2`, `-3`, and so on. Create it. Nothing goes inside the repo, so nothing needs ignoring.
- If writing there asks for permission, tell the user once to add `~/claude-crew` to `permissions.additionalDirectories` in `~/.claude/settings.json`, so later runs do not prompt.
- Record the current branch and `git rev-parse HEAD` in `log.md` as the base.

### 2. Intake

- Restate the goal and the smallest change that meets it.
- Read just enough code to know what to ask. Ask only questions whose answers change the plan, in one message. Do not ask what the code can tell you.
- Write `brief.md`. Keep the user's answers under **Decisions from intake** and anything you filled in yourself under **Lead assumptions**. Never mix them: judges read the decisions as the user's intent.

### 3. Research (only when needed)

Spawn `crew:researcher` only when the plan depends on facts that are not in the repo or not obvious from it: an external API, a library choice, a version-specific behavior. Several independent questions go to parallel researchers, each with its own `research-<n>.md`.

### 4. Plan

Spawn `crew:architect`. Read `plan.md` in full. Check it against the brief yourself: every requirement has a task, every task has a check, and nothing out of scope crept in. Send gaps back to a fresh architect with your notes.

### 5. Debate (only for contested forks)

For each fork under **Contested forks** in `plan.md`:

- **One claim to test** ("this cache is safe under concurrent writes"): run **thinking:doubt**, with `crew:debater` as the fresh-context reviewer in its step 3.
- **Two real options** ("event bus or direct calls"): write a rubric of 3 to 6 criteria first, then spawn `crew:debater` in A vs B mode.

If a verdict changes the plan, send it to a fresh architect to revise `plan.md`. A close verdict goes to the user as a decision, with both sides in two lines each. A verdict is close when the debater says so, or when changing the scores on one criterion would flip the winner. Before you judge, rescore any criterion that rests on a **Lead assumption** rather than a **Decision from intake**.

### 6. Approval gate

Show the user the plan: goal, chosen shape, rejected shape, tasks, test seams, verdicts, and open assumptions. Link `plan.md`. Wait for approval. Feedback goes to a fresh architect, then back to this gate.

Do not start step 7 without explicit approval in this conversation.

### 7. Branch

- If the current branch is `main`, `master`, or the default branch from step 1, create and check out `crew/<slug>`. Otherwise ask the user whether to work on the current branch or create `crew/<slug>` from it.
- Run `git config crew.activeBranch <branch>`. While it is set, this plugin's hook blocks `git push` entirely, and blocks `commit`, `merge`, `rebase`, `cherry-pick`, `pull`, `am`, and `revert` on any branch but this one.
- Record the branch in `brief.md`.

### 8. Build

Spawn `crew:developer`. Read `dev-report.md` and `git log --oneline <base>..HEAD`. Confirm every commit is on the run branch and every task has a commit or an explained deviation.

### 9. Test

Spawn `crew:tester`. Read `test-report.md`. Failing tests are findings for step 11.

### 10. Review

Follow **git:review-handoff** against the base and save its output to `review-handoff.md`. Spawn `crew:reviewer`. Read `review.md`.

### 11. Fix loop

If tests and review both `PASS`, go to step 12. Otherwise split the findings:

- `mechanical` findings go to one `crew:junior`;
- `behavioral` findings and failing tests go to one fresh `crew:developer`.

When both have findings, run the developer first, then the junior, so they never edit the tree at the same time. They write `fix-<n>-dev.md` and `fix-<n>-junior.md`. Then repeat steps 9 and 10 with numbered files.

Two fix rounds at most. If findings remain after the second round, stop and show the user what is left, what was tried, and your read on why it is not converging.

### 12. Verify and report

- Read the full diff yourself: `git diff <base>...HEAD`. Run the test suite and typecheck once more.
- Report to the user in the **session:catchup** shape, through **writing:unslop**: what changed, the branch and commits, the checks with their results, the deviations from the plan, and anything waiting on them. Say plainly what you did not verify.

### 13. Close

- Run `git config --unset crew.activeBranch`, which turns the branch guard off.
- Delete `<run folder>/scratch/`. Check `/tmp` for anything a worker report says it created there, and delete that too. Keep the documents (brief, plan, rubrics, verdicts, reports, log) as the record of the run.
- If a step hit friction (a retry, a workaround, a `BLOCKED` worker, a reverted plan), run **session:reflect** and offer its proposals.
- Offer to record lasting decisions (each verdict, and plan choices a future change must respect) and lessons in the user's memory system, the way their global instructions (`CLAUDE.md`, `AGENTS.md`) describe it. Never assume a path or a tool. If their instructions describe no memory system, skip this. Write nothing without their confirmation.
- Offer next steps; do not take them: push and open a pull request, an interactive review with **tuicr:review**, or more changes. Pushing works only now, after the guard is off.

## Stopping mid-run

If the user wants to stop, follow **session:handoff** and save it as `handoff.md` in the run folder, with the current step and the next action. Leave `crew.activeBranch` set so the guard stays on, and tell the user that it is on and how to turn it off without resuming: `git config --unset crew.activeBranch` in the repo. The next `/crew:lead` in this repo also offers to resume or end the run.
