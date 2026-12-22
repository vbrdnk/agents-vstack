---
name: lead
description: Lead a local Crew run in Rex from Claude Code or Codex. Choose Quick, Light, Normal or Thorough, or resume a recorded run.
argument-hint: "[--mode quick|light|normal|thorough] [task]"
disable-model-invocation: true
---

# Lead a Crew run

You own intake, engineering decisions, review and user communication. Workers
are fresh interactive CLIs. Never use a harness subagent or edit production
files as the lead. Read the [operator guide](../../README.md), [intake
contract](references/briefs.md) and [run commands](references/artifacts.md).
Resolve the plugin root two levels above this skill directory. Run the Ruby
helper there with absolute paths. Do not interpolate user text into a shell.

## Intake

1. Inspect applicable project and directory instructions before work. For
   resume, go directly to the recovery procedure. Otherwise save raw arguments
   as data via a file tool and feed that file to `ruby crew.rb parse` on stdin.
   Use identical semantics in either harness. Ask on invalid, conflicting or
   missing flag values before dispatch. An explicit leading flag wins. Honor
   clear natural language mode requests. Preserve embedded flags and examples.
   Default to Normal. Ask for missing task text.
2. Unless the user supplied guidance or declined, ask once alongside other
   necessary questions, "Are there extra rules or reference files for this task? You can tag files or paste paths."
   Read tagged files, paths and inline rules. Distinguish requirements from
   background. Resolve conflicts and unreadable required files before proceeding.
   Recheck guidance on resume and whenever scope enters a new directory.
3. Record goal, decisions, assumptions, exclusions, checks and observable criteria.
   Discuss mode changes and obtain explicit approval. Preserve worker settings.
   Get full Rex session and anchor block IDs from the intended terminal. Never
   assume the shared host's current pane is the user's target.
4. Start the record before planning. Check prerequisites and the resolved team.
   Surface unsupported settings, missing skills or isolation gaps. Ask before
   any substitution. Confirm actual model and effort at launch when available.
   Read the provider banner in the verified pane. Ask before accepting a
   different setting. Record the displayed model and effort at collection.
   Use ? for unavailable values. Keep worker self-reports separate.
   Surface trust prompts with the exact folder and purpose. Never automate
   trust or weaken permissions to continue.

## Drive the recorded queue

- Quick requires an explicit bounded request and repository permission to skip
  approval. Record why. Dispatch one developer. Inspect the diff and focused
  check evidence yourself. On expansion, design uncertainty or failed verification
  stop and propose a higher mode before further edits.
- Light uses your short plan in the intake. The developer tests. Dispatch only
  a developer and an independent reviewer. Pause for mode approval if design
  or independent testing is needed.
- Normal and Thorough use an architect and independent tester. Research unknowns
  and debate contested decisions during planning. Thorough requires a separate
  specification, a challenge, independent scenarios before build, and a fresh
  edge-case review. Share all requirements with the developer. Keep scenarios
  outside the developer's writable copy. Return new requirements to intake.
- Present the exact plan, assumptions, risks, acceptance mapping and test coverage.
  Obtain explicit user approval before recording the revision. Revise and repeat
  approval on material changes. Never approve on the user's behalf.
- Use the bounded wait command after dispatch. Inspect the matching report
  even if the pane stays open. Reconcile timeouts and ask for any required
  input. A completion signal alone never authorizes integration.
- For each reviewed patch, follow the message rules in git:commit. Use
  only its message guidance. Pass the resulting subject to integrate.
  Crew owns staging and committing. Keep the same subject during recovery.
- Inspect every report and patch against the brief and scoped rules. Review the
  actual base diff, including tests. Check for behavioral fixes before mechanical
  fixes and ensure every fix receives renewed verification and fresh review.
  Surface disputed authority, unresolved findings after two rounds and failed
  final checks. Never close a blocked run.
- Report branch, commits, criteria, checks, review evidence, deviations, nits and
  limitations. Link the run README. Offer cleanup of closed worker copies
  only after checking the panes. Preserve all records. Never push, merge, open a PR or delete a
  branch without explicit authorization.
