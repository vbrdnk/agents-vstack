# Run commands

Run `ruby crew.rb` followed by the arguments below. Use file paths and
individual argv values, never shell expansion of a task. Save the returned
absolute run path R. The authoritative state is R/state.json. Each attempt
uses a role folder such as developer or developer-2. Find its brief.md,
changes.diff, and any frozen patch or planning document there. Collection
archives report.json beside the brief. Keep using the opaque attempt ID
from state for commands.

| Arguments | When to use |
|---|---|
| `start REPO INTAKE.json` | Prepare before planning. Read next, required, skipped and workers. |
| `status R` | Inspect the snapshot without a live probe. |
| `resume R` | Recheck guidance, prerequisites, candidate and active ownership. Compare current settings with snapshot. |
| `dispatch R SESSION BLOCK` | Start exactly the next worker in a new labeled Rex window. |
| `dispatch R SESSION BLOCK research QUESTION` or `debate QUESTION` | Insert a conditional planning task. |
| `wait R ID [SECONDS]` | Wait up to 30 seconds by default, from 0 to 120. Returns the observed reason without advancing the queue. |
| `reconcile R` | Poll the recorded pane's OSC 7501 records and attempt output. |
| `collect R ID MODEL EFFORT [CONSENT]` | Use the observed values or `?`. Quote the user's approval for differences. The worker report remains separate. |
| `abandon R ID REASON` | Only after confirming the worker stopped, the pane disappeared and no usable evidence exists. |
| `approve R REVISION CONSENT` | Use returned revision and the user's actual approval. |
| `revise R INTAKE.json REASON` | Reopen intake for changed guidance, requirements, plan or mode. |
| `integrate R DIGEST SUBJECT` | Review pending.patch. Supply one quoted Conventional Commit subject up to 50 characters. A retry may omit the saved subject. |
| `verify R VERDICT` | Record your diff and rules review, run checks on the candidate. |
| `close R VERDICT` | Confirm reviews and rerun final checks. Only closed=true permits success. |
| `cleanup R ID` | After close, remove one verified worker checkout after the pane exits. Keep the run worktree, branch, reports, and nonempty scratch directories. |

For interrupted work locate the run under `~/crew/<repo>/<slug>/` or the
legacy `~/.local/state/crew/` by repo, base and goal. Read resume, the intake, accepted documents, all active
findings and latest attempt. Never launch while active. If ownership is
uncertain inspect Rex by session, label and stored block ID. A renamed
pane needs reconciliation. Do not abandon it. If integration was interrupted
inspect the tree and pending patch before repeating the same digest.

Working means wait. Surface waiting or blocked reasons to the decision owner.
On completion inspect the report. On idle, timeout, missing event or lost
pane compare artifacts, candidate and worker state. Repeat wait while the worker is active.
No event advances the queue. BLOCKED preserves the reason until
retry. Escalate when the queue says upgrade, intake or escalate. Inspect
the failure and remaining evidence before retrying an open check.
