#!/usr/bin/env bash
# Blocks history-changing git commands outside the branch of an active /crew:lead run.
# A run is active in a repo while its git config holds crew.activeBranch.
# While a run is active:
#   - push is always blocked (the lead pushes only after the run closes, with the user's yes);
#   - commit, merge, rebase, cherry-pick, pull, am, and revert are blocked unless HEAD is the run branch.
set -uo pipefail

input=$(cat)

block() {
  echo "crew branch guard: $1" >&2
  exit 2
}

guarded='commit|merge|rebase|cherry-pick|pull|am|revert|push'

if ! command -v jq >/dev/null 2>&1; then
  # Without jq, fail closed when the project repo has an active run and the input mentions a guarded command.
  if git -C "${CLAUDE_PROJECT_DIR:-.}" config --get crew.activeBranch >/dev/null 2>&1 &&
    grep -Eq "(^|[^[:alnum:]_-])git[^[:alnum:]_-].*(^|[^[:alnum:]_-])($guarded)([^[:alnum:]_-]|$)" <<<"$input"; then
    block "jq is not installed, so the command cannot be checked. Install jq."
  fi
  exit 0
fi

cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cmd" ] || exit 0
grep -Eq "($guarded)" <<<"$cmd" || exit 0
[ -n "$cwd" ] && cd "$cwd" 2>/dev/null

# Split into simple commands on ; & | and newlines, then find each git invocation's subcommand.
tokenize() {
  # xargs honors quotes and never runs substitutions; fall back to plain word splitting.
  xargs printf '%s\n' <<<"$1" 2>/dev/null || tr -s '[:space:]' '\n' <<<"$1"
}

check() {
  local sub=$1 dir=$2 expected current default
  expected=$(git -C "$dir" config --get crew.activeBranch 2>/dev/null) || return 0
  [ -n "$expected" ] || return 0

  [ "$sub" = push ] &&
    block "push is blocked while crew run '$expected' is active. The lead offers to push after the run closes."

  current=$(git -C "$dir" branch --show-current 2>/dev/null)
  [ -n "$current" ] || block "HEAD is detached. Check out '$expected' first."

  default=$(git -C "$dir" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)
  default=${default#origin/}
  case "$current" in
    main | master) block "refusing to $sub on '$current'. Check out '$expected'." ;;
  esac
  [ -n "$default" ] && [ "$current" = "$default" ] &&
    block "refusing to $sub on the default branch '$current'. Check out '$expected'."
  [ "$current" = "$expected" ] ||
    block "on '$current', but crew run works on '$expected'. Check out '$expected' first."
}

while IFS= read -r segment; do
  [ -n "$segment" ] || continue
  mapfile -t toks < <(tokenize "$segment")
  i=0
  n=${#toks[@]}
  while [ $i -lt $n ]; do
    t=${toks[$i]}
    t=${t#\$\(}
    t=${t#\(}
    t=${t#\`}
    i=$((i + 1))
    case "$t" in git | */git) ;; *) continue ;; esac

    dir=.
    sub=
    while [ $i -lt $n ]; do
      o=${toks[$i]}
      i=$((i + 1))
      case "$o" in
        -C) dir=${toks[$i]:-.}; i=$((i + 1)) ;;
        -c | --git-dir | --work-tree | --namespace | --exec-path | --config-env) i=$((i + 1)) ;;
        --git-dir=* | --work-tree=*) ;;
        -*) ;;
        *) sub=$o; break ;;
      esac
    done

    sub=${sub%%[)\`]*}
    if grep -Eqx "$guarded" <<<"$sub"; then
      check "$sub" "$dir"
    fi
  done
done < <(tr ';&|\n' '\n\n\n\n' <<<"$cmd")

exit 0
