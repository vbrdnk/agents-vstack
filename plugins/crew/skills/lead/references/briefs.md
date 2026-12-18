# Intake file

Save JSON outside the target repository. Use real repository commands and
the user's criteria. This illustration is for a Ruby project.

```json
{
  "mode": "normal",
  "task": "Fix zero handling",
  "goal": "Accept zero",
  "constraints": ["Keep the public signature"],
  "exclusions": ["Negative values"],
  "decisions": ["Zero is valid"],
  "assumptions": [],
  "criteria": ["Zero returns success"],
  "checks": [["ruby", "test/zero_test.rb"]],
  "test_paths": ["test/**/*_test.rb"],
  "guidance": [
    {"source": "inline", "rules": "Preserve signatures", "scope": "lib/**", "required": true}
  ]
}
```

For guidance files also record absolute path in `path` and the SHA-256 hex
digest in `sha256` (use `shasum -a 256`). Include relevant rules even for
background sources. Scope each rule to applicable files. Set `typescript`
true for TypeScript. Supply `skill_paths` mapping skill names to absolute
SKILL.md paths when discovery needs an override. Optional `skills` maps
roles to additional required instruction file paths.

Quick requires `explicit` and `skip_allowed` true plus a `skip_reason`.
Light requires a short `plan` mapping tasks and checks to criteria.
Normal and Thorough require `test_paths` with only test, fixture and mock
globs approved by the lead. Thorough also requires `specification` with
all requirements. Record `mode_approval` when changing mode.

Use argv arrays, never the raw task as a command. Verify each command is
safe to execute and appropriate in an isolated clean checkout. Check the
actual project scripts for test, typecheck, lint and formatting commands.
