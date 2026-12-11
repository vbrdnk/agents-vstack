#!/usr/bin/env bash
# Blocks history-changing git commands outside the branch a /crew:lead run recorded.
# Active only while ~/claude-crew/<repo>/active-branch exists; a no-op otherwise.
# <repo> is the name of the repo's top folder.
set -uo pipefail

input=$(cat)

block() {
  echo "crew branch guard: $1" >&2
  exit 2
}

pattern='(^|[^[:alnum:]_-])git([[:space:]]+-[cC][[:space:]]+[^[:space:]]+)*[[:space:]]+(commit|merge|rebase|cherry-pick|push|am|revert|pull)([[:space:]]|$)'

if ! command -v jq >/dev/null 2>&1; then
  # Without jq, fail closed only when a run is active and the input mentions a guarded command.
  proj=$(cd "${CLAUDE_PROJECT_DIR:-.}" && git rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$proj" ] && [ -f "$HOME/claude-crew/$(basename "$proj")/active-branch" ] && grep -Eq "$pattern" <<<"$input"; then
    block "jq is not installed, so the branch cannot be checked. Install jq."
  fi
  exit 0
fi

cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cmd" ] || exit 0
grep -Eq "$pattern" <<<"$cmd" || exit 0

[ -n "$cwd" ] && cd "$cwd" 2>/dev/null
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
marker="$HOME/claude-crew/$(basename "$root")/active-branch"
[ -f "$marker" ] || exit 0

expected=$(tr -d '[:space:]' <"$marker")
current=$(git branch --show-current 2>/dev/null)
default=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)
default=${default#origin/}

[ -n "$expected" ] || block "$marker is empty. The lead must write the run's branch name there."
[ -n "$current" ] || block "HEAD is detached. Check out '$expected' first."

case "$current" in
  main | master) block "refusing to change history on '$current'. Check out '$expected'." ;;
esac
[ -n "$default" ] && [ "$current" = "$default" ] &&
  block "refusing to change history on the default branch '$current'. Check out '$expected'."
[ "$current" = "$expected" ] ||
  block "on '$current', but this crew run works on '$expected'. Check out '$expected' first."

exit 0
