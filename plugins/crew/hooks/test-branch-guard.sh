#!/usr/bin/env bash
# Regression tests for branch-guard.sh. Run from anywhere: plugins/crew/hooks/test-branch-guard.sh
# Builds throwaway repos in a temp folder, feeds the guard hook-shaped JSON, and checks exit codes.
set -u

guard="$(cd "$(dirname "$0")" && pwd)/branch-guard.sh"
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkrepo() {
  git init -q -b main "$1"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
}

repo=$tmp/a/api
other=$tmp/b/api # same folder name, different repo
spaced="$tmp/sp ace"
mkrepo "$repo"
mkrepo "$other"
mkrepo "$spaced"

pass=0
fail=0
expect() { # expect <exit code> <command> [cwd]
  local want=$1 cmd=$2 dir=${3:-$repo} got
  jq -n --arg c "$cmd" --arg d "$dir" '{tool_input: {command: $c}, cwd: $d}' |
    "$guard" >/dev/null 2>"$tmp/err"
  got=$?
  if [ "$got" = "$want" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: want $want, got $got: $cmd (cwd $dir) $(cat "$tmp/err")"
  fi
}

g() { git -C "$repo" "$@"; }

# No run active: everything passes.
expect 0 "git commit -m x"

g config crew.activeBranch crew/foo

# On main with a run active: every form of a history change is blocked.
expect 2 "git commit -m x"
expect 2 "git --no-pager commit -m x"
expect 2 "git -c a=b commit -m x"
expect 2 "git commit -m x;git log"
expect 2 "ls && git commit -m x"
expect 2 "echo \$(git commit -m x)"
expect 2 "/usr/bin/git commit -m x"
expect 2 "git push"

# Read-only commands and near misses pass.
expect 0 "git status"
expect 0 "echo gitcommit"
expect 0 "git log --oneline"

# On the run branch: history changes pass, push never does.
g checkout -q -b crew/foo
expect 0 "git commit -m 'msg; with | chars & stuff'"
expect 0 "git merge main"
expect 2 "git push origin HEAD:main"
expect 2 "git push&&echo ok"
expect 2 "git --git-dir=.git push -f origin crew/foo:main"

# On another branch.
g checkout -q -b other
expect 2 "git commit -m x"
expect 0 "git log --grep commit"

# Same-named repo without a run, and -C pointing across repos.
expect 0 "git commit -m x" "$other"
expect 2 "git -C $repo commit -m x" "$other"
expect 0 "git -C $other commit -m x" "$repo"
git -C "$spaced" config crew.activeBranch crew/z
expect 2 "git -C \"$spaced\" commit -m x" "$repo"

# Detached HEAD.
g checkout -q --detach
expect 2 "git commit -m x"

# Run closed: the guard is off again.
g config --unset crew.activeBranch
g checkout -q main
expect 0 "git commit -m x"
expect 0 "git push"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
