# Crew v1

Invoke `/crew:lead --mode light Fix tooltip positioning` in Claude Code or
`$crew:lead --mode light Fix tooltip positioning` in Codex. Omit the mode for
Normal. Quick is for explicit bounded changes. Thorough adds a separate
specification, design challenge, independent acceptance cases and a second
review. The lead stays in the conversation. Rex opens each worker in a
labeled, non-focused window, so long runs do not exhaust split space.

## Check every machine

Use a local macOS terminal with Git, Ruby 2.6 or later including JSON and
Psych, macOS sandbox-exec, Rex and at least one signed-in provider. Minitest
and PTY are needed for the tests below. Do not assume macOS ships Ruby or
that another machine has a working sandbox-exec. This version has no
unsandboxed fallback. The lead needs permission to run helpers, contact
the Rex socket, create sibling worktrees, write `~/crew` and
launch sandbox-exec. A nested sandbox may refuse these operations.

From the installed Crew plugin directory run the following. Get the full
IDs from the intended terminal, then verify the block belongs to that session.
A shared host's default pane may be unrelated.

```sh
ruby -rjson -ryaml -e 'puts RUBY_VERSION, Psych::VERSION'
git --version
rex version
rex block ls -s "$SESSION" --json
ruby crew.rb doctor "$SESSION" "$ANCHOR" developer reviewer
```

Omit role arguments to check all providers. Doctor checks the provider CLIs,
login status, flags, OS sandbox and Rex target. Start checks required skills
and roles. Conditional roles are checked on dispatch. Confirm model access
and effective effort in each CLI. A successful login does not prove model
entitlement. If a setting is unavailable stop and consult the user.

Install `git` for commit message guidance, `principles` for type-system and test-behavior, `thinking` for
doubt, `writing` for technical-writing and `practices` for TypeScript.
The helper embeds the role's required skill texts in the brief. It looks
beside the plugin and in agents-vstack caches under ~/.codex and ~/.claude.
Use explicit skill_paths in the [intake file](skills/lead/references/briefs.md)
for other layouts or to pin a version.

## Configure workers

Edit [crew.yaml](crew.yaml) or use the same workers mapping in
~/.config/crew/crew.yaml and then ~/.config/crew/crew.local.yaml.
Later fields win. A provider change resets both model and effort and
requires both in that layer. Use `default` to omit the model argument.
For a single-provider installation override every role you will use.
Example machine override for a Claude-only team with the shipped defaults:

```yaml
workers:
  developer: {provider: claude, model: default, effort: high}
  debater: {provider: claude, model: default, effort: high}
```

A run retains its resolved settings. Resume reports configuration drift.
Never substitute settings silently. For a different team start a new run
with user approval. Workers record actual_model when the CLI exposes it.

## Operation and recovery

Follow the [lead procedure](skills/lead/SKILL.md) and [command reference](skills/lead/references/artifacts.md).
New runs live under `~/crew/<repo>/<slug>/`. Supply an optional short
`slug` in the intake or let Crew derive one from the goal. Repeated names
get a numeric suffix. Start with the run's `README.md` for links to each
role's brief and report. Inspect `events.jsonl` for the sequence of actions
and `state.json` for recovery. Older runs remain at `~/.local/state/crew/`.
Use their original paths with `status` or `resume`.

The run records requested settings in `worker`, lead observations in
`runtime`, and the worker's own claims in `report`. A difference from
an explicit model or effort requires the user's approval. Record unknown
values as `?` on the command line. For organization-specific limits, set
only the affected roles in `~/.config/crew/crew.local.yaml`.

Keep the path private. Records may include project data
and command output. Each dispatch persists intent before contacting Rex.
Resume checks ownership, guidance and the recorded Git revision. If a
launch returned no block ID, inspect the session for the unique attempt
label. Only after independently confirming absence may the lead use an
abandon reason beginning with `confirmed absent: `. A renamed live pane
still owns the attempt. Restore its label before reconciliation.

Use `rex block call -s "$SESSION" -b "$BLOCK" program_status` for a snapshot
or `rex events -s "$SESSION" --json` to watch live events. Reconcile polls
the status and records observations. Neither harness resumes the lead
automatically. Use `ruby crew.rb wait RUN ID 30` to check for a report
or a blocked, done, or error signal. The helper polls every two seconds,
releases the lock between checks, and records changes. Inspect the target
after timeout. Trust decisions remain with the user.
Completion requires a matching attempt report even if the TUI stays open.

## Isolation and limits

- The lead creates a dedicated sibling worktree from the recorded commit.
  It never writes shared Git guard settings. Workers use disposable local
  shared-object clones without remotes. Keep the source object store available.
  Each checkout still needs space for the working files. After closure and
  worker exit, use `ruby crew.rb cleanup RUN ID` to reclaim a verified copy.
  Keep the Rex session available for ownership checks. Cleanup leaves
  unexpected files for manual inspection and never closes panes.
- Only the lead stages explicitly listed files in the disposable clone,
  freezes a patch, checks its digest and expected tree, and commits to the run
  branch. Inspect every patch before integration. Test changes are limited to
  approved test_paths. No automated push, merge, PR or branch deletion.
- Claude runs under macOS sandbox-exec. Writes are limited to the provider
  home, attempt output and temp paths and, for writers, the disposable copy.
  Claude internal scratch files use the attempt's `CLAUDE_CODE_TMPDIR`.
  Git metadata, source and candidate writes and common Git, publishing and
  Rex executables are denied. Network reads and provider state remain available.
- Native Codex workspace-write runs with approval escalation disabled and
  network and extra temp writes disabled for shell commands. macOS refused
  nested Seatbelt policies. Writers use their disposable checkout with a
  private .crew-ID output subdirectory. Other roles run from the output
  directory and read the checkout by absolute path. Git metadata is protected
  by Codex. Managed settings may differ. Check the native tests below.
- The policies protect local changes. They do not make arbitrary tools,
  MCP servers, credentials or network services safe for untrusted code.
  Use trusted repositories and check configured integrations. Scenarios
  are outside developer write scope, not secret. Each check runs from a
  fresh checkout under sandbox-exec with Git execution blocked. Checks
  needing dependencies must provision them inside that same invocation.
  No installed node_modules, ignored files or local source edits are copied.
- The lead must confirm semantic compliance, actual consent and the safety
  of approved check commands. Machine checks bind evidence to attempts,
  paths, revisions and exit status. They cannot judge the quality of a report.

## Verification

From plugins/crew run the repository checks below. Tests create disposable
Git repositories under test/. The second command includes the actual
macOS and Codex policy probes and must run outside a nested sandbox.

```sh
ruby -I. -e 'Dir["test/*_test.rb"].sort.each { |f| require f }'
CREW_POLICY_TEST=1 ruby -I. -e 'Dir["test/*_test.rb"].sort.each { |f| require f }'
for file in crew.rb lib/*.rb test/*.rb; do ruby -c "$file" || exit 1; done
git diff --check
claude plugin validate .
claude plugin validate ../../.claude-plugin/marketplace.json
ruby test/startup.rb
```

The startup probe opens disposable no-task PTYs. On this machine Ruby 2.6.10,
Git 2.56.1 and Rex 1.0.1 passed the checks. Codex 0.178.0 emitted OSC 7501
idle in the probe and Rex reported working for the lead. Claude Code
2.1.351 queried OSC 7501 support. Its startup banner displayed medium despite
a high effort request. Verify effective effort before work. Neither startup
probe demonstrates completed model turns. The workflow tests use a simulated
Rex adapter and real disposable Git repositories.

For live A10 use different providers for lead and reviewer on an approved
small run. Confirm the reviewer opens without taking focus, reads the
attempt brief, uses the requested settings, reports against the candidate,
and remains collectible with the pane open. Record actual Rex observations.
Repeat reconciliation after a missed event and check that duplicate collection
does not advance twice. This live case requires a separate worker session.
