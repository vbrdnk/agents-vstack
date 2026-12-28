#!/bin/bash
# Find what an uninstalled app or CLI tool left behind on macOS.
# Usage: scan.sh <name> [<name>...]   e.g. scan.sh codexbar com.steipete.codexbar
#
# Read-only: it lists paths and never deletes or changes them. It prints file and entry
# names, never file contents, because leftovers often hold tokens.
# Written for the stock /bin/bash 3.2. Bash keeps an unmatched glob as literal text,
# where zsh aborts the command, so run this file directly and not through zsh.
set -uo pipefail # no -e: one failed check must not hide the ones after it

[ "$(uname)" = Darwin ] || { echo "scan.sh supports macOS only" >&2; exit 2; }
[ $# -gt 0 ] || { echo "usage: scan.sh <name> [<name>...]" >&2; exit 2; }

export LC_ALL=C HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1
# Keep npm from writing logs and rustup from downloading a toolchain when cargo runs.
export npm_config_logs_max=0 npm_config_update_notifier=false RUSTUP_AUTO_INSTALL=0
user_path=$PATH
PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH" # BSD tools first, even with GNU ones installed
HOME=${HOME%/}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
touch "$tmp/strong" "$tmp/loose"

# --- Patterns ---------------------------------------------------------------
# "ai-usagebar" also matches ai_usagebar, "AI Usagebar", and aiusagebar.
# Strong: the name stands alone in the file name (com.x.codexbar, codexbar--1.2.zip).
# Loose: the name is part of a longer word (codexbarhelper).
strong_alt='' loose_alt=''
for name in "$@"; do
  core=$(printf '%s' "$name" | sed -E \
    -e 's#^[-_. /@+~]+##' -e 's#[-_. /@+~]+$##' \
    -e 's#[][\\^$*?(){}|]#\\&#g' \
    -e 's#[-_. /@+~]+#[-_. @+~]?#g')
  [ -n "$core" ] || { echo "cannot search for '$name'" >&2; exit 2; }
  strong_alt="$strong_alt${strong_alt:+|}$core"
  letters=$(printf '%s' "$name" | tr -cd '[:alnum:]')
  if [ ${#letters} -ge 4 ]; then
    loose_alt="$loose_alt${loose_alt:+|}$core"
  else
    echo "note: '$name' is short, so matches inside longer words are not listed"
  fi
done
name_re="(^|[^a-z0-9])($strong_alt)([^a-z0-9]|\$)"
export name_re # awk reads it from ENVIRON, because -v would process its backslashes
strong_path=".*/([^/]*[^a-z0-9/])?($strong_alt)([^a-z0-9/][^/]*)?"
loose_path=$strong_path
[ -z "$loose_alt" ] || loose_path=".*/[^/]*($loose_alt)[^/]*"

# --- Helpers ----------------------------------------------------------------
section() { printf '\n== %s ==\n' "$1"; }
none_if_empty() { awk '{ print; n++ } END { if (!n) print "(none)" }'; }

# Stop a command that hangs, for example on a permission dialog.
limited() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' 20 "$@"; }

# Checks run at the same time. print_checks waits for them and prints them in order.
check_count=0
check() { # check <label> <command...>: report the output lines that name the tool
  check_count=$((check_count + 1))
  run_check "$tmp/check.$check_count" "$@" >"$tmp/check.$check_count" &
}
print_checks() {
  wait
  local i
  for ((i = 1; i <= check_count; i++)); do cat "$tmp/check.$i"; done
  check_count=0
}
run_check() {
  local file=$1 label=$2 status
  shift 2
  if ! command -v "$1" >/dev/null; then
    echo "$label: skipped, $1 is not installed"
    return
  fi
  limited "$@" >"$file.out" 2>/dev/null
  status=$?
  tr ',' '\n' <"$file.out" | sed 's/^[[:space:]]*//' | grep -iE -- "$name_re" | sort -u >"$file.hits"
  if [ -s "$file.hits" ]; then
    sed "s/^/$label: /" "$file.hits"
  elif [ $status -ne 0 ]; then
    echo "$label: CHECK FAILED (exit $status)"
  else
    echo "$label: none"
  fi
}

# Other apps' data. Reading inside these folders makes macOS ask the user for access,
# so only their top level is listed.
private=(
  "$HOME/Library/Containers" "$HOME/Library/Group Containers"
  "$HOME/Library/Mobile Documents" "$HOME/Library/CloudStorage"
  "$HOME/Library/Mail" "$HOME/Library/Messages" "$HOME/Library/Photos" "$HOME/Library/Safari"
)
skip=(-path "${private[0]}")
for dir in "${private[@]:1}"; do skip+=(-o -path "$dir"); done

scan_count=0
scan() { # scan <max depth> <folder>...: runs in the background, so call wait after the last one
  local depth=$1 root
  shift
  for root in "$@"; do
    [ -d "$root" ] || continue
    scan_count=$((scan_count + 1))
    find -H -E "${root%/}" -mindepth 1 -maxdepth "$depth" \
      \( "${skip[@]}" \) -prune -o \
      -iregex "$strong_path" -prune -print -o \
      -iregex "$loose_path" -print >"$tmp/paths.$scan_count" 2>"$tmp/errors.$scan_count" &
  done
}

# --- Files ------------------------------------------------------------------
cargo_home=${CARGO_HOME:-$HOME/.cargo}
go_path=$(limited go env GOPATH 2>/dev/null)
go_path=${go_path:-$HOME/go}
npm_root=$(limited npm root -g 2>/dev/null)
brew_prefix=$(limited brew --prefix 2>/dev/null)
brew_repo=$(limited brew --repository 2>/dev/null)
bin_dirs=(/usr/local/bin "$HOME/.local/bin" "$HOME/bin" "$cargo_home/bin" "$go_path/bin" "$HOME/.bun/bin")
[ -z "$brew_prefix" ] || bin_dirs+=("$brew_prefix/bin" "$brew_prefix/sbin")

scan 1 "$HOME" "$HOME/Downloads" "${private[@]:0:3}" "${bin_dirs[@]}"
scan 2 "$HOME/.Trash" "$HOME/Applications" /Applications
scan 5 "$HOME/Library" "$HOME/.config" "$HOME/.cache" "$HOME/.local"
scan 4 /Library /usr/local
scan 1 /private/var/db/receipts /private/tmp
scan 2 /private/etc "$(getconf DARWIN_USER_CACHE_DIR)" "$(getconf DARWIN_USER_TEMP_DIR)"
# Homebrew keeps files after an uninstall: old kegs, config, locks.
if [ -n "$brew_prefix" ]; then
  scan 1 "$brew_prefix"/{Cellar,Caskroom,opt,lib,include}
  scan 2 "$brew_prefix"/{etc,share}
  scan 3 "$brew_prefix/share/zsh" "$brew_prefix/share/fish"
  scan 4 "$brew_prefix/var"
fi
# Package manager caches: match package names, not the files inside each package.
scan 2 "$cargo_home"/registry/{src,cache} "$cargo_home"/git/{db,checkouts}
scan 6 "$cargo_home/registry/index"
scan 3 "$go_path/pkg/mod"
scan 5 "$go_path/pkg/mod/cache/download"
scan 2 "$HOME/.bun/install/global/node_modules" "$HOME/.bun/install/cache" \
  "$HOME"/.nvm/versions/node/*/lib/node_modules "$HOME/.volta/tools/image/packages"
[ -z "$npm_root" ] || scan 2 "$npm_root"
wait
cat "$tmp"/paths.* >"$tmp/paths"
cat "$tmp"/errors.* >"$tmp/errors"

# Links in bin folders whose target names the tool.
for dir in "${bin_dirs[@]}"; do
  for link in "$dir"/*; do
    [ -L "$link" ] && readlink "$link" | grep -qiE -- "$name_re" && echo "$link" >>"$tmp/paths"
  done
done

shopt -s nocasematch
while IFS= read -r path; do
  [ "$path" != "$tmp" ] || continue
  if [[ ${path##*/} =~ $name_re ]] || { [ -L "$path" ] && [[ $(readlink "$path") =~ $name_re ]]; }; then
    echo "$path" >>"$tmp/strong"
  else
    echo "$path" >>"$tmp/loose"
  fi
done < <(sort -u "$tmp/paths")
shopt -u nocasematch

secret_re='.*/[^/]*(credential|token|secret|cookie|auth|api[-_]?key|config)[^/]*\.(json|toml|ya?ml|plist|sqlite|db|binarycookies)|.*/\.env[^/]*|.*/HTTPStorages/.*'
may_hold_secrets() {
  case $1 in
    "$cargo_home"/registry/* | "$go_path"/pkg/* | */Caches/Homebrew/* | */node_modules/*) return 1 ;;
  esac
  [ -n "$(find -E "$1" -maxdepth 4 -name node_modules -prune -o -iregex "$secret_re" -print 2>/dev/null | head -1)" ]
}

section "Names searched"
printf '%s\n' "$@"

section "Files: name matches"
while IFS= read -r path; do
  size=$(du -sh "$path" 2>/dev/null | cut -f1 | tr -d ' ')
  changed=$(stat -f '%Sm' -t '%Y-%m-%d' "$path" 2>/dev/null)
  note=''
  [ ! -L "$path" ] || note=" -> $(readlink "$path")"
  ! may_hold_secrets "$path" || note="$note  [may hold credentials]"
  printf '%s\t%s\t%s%s\n' "${size:-?}" "${changed:-?}" "$path" "$note"
done <"$tmp/strong" | none_if_empty

section "Files: loose matches, probably unrelated"
head -40 "$tmp/loose" | none_if_empty
extra=$(($(wc -l <"$tmp/loose") - 40))
[ "$extra" -le 0 ] || echo "... and $extra more"

section "Elsewhere on disk (Spotlight), may be the user's own files"
for name in "$@"; do limited mdfind -name "$name" 2>/dev/null; done |
  grep -vE '^/(System|Library/Developer)/' | sort -u >"$tmp/spotlight"
awk -F/ -v known="$tmp/strong" '
  tolower($NF) !~ tolower(ENVIRON["name_re"]) { next }
  BEGIN { while ((getline line < known) > 0) seen[line] = 1 }
  { path = $0; while (path != "") { if (path in seen) next; if (!sub(/\/[^\/]*$/, "", path)) break } print }
' "$tmp/spotlight" >"$tmp/elsewhere"
head -30 "$tmp/elsewhere" | none_if_empty
extra=$(($(wc -l <"$tmp/elsewhere") - 30))
[ "$extra" -le 0 ] || echo "... and $extra more"

# --- Still installed or running ---------------------------------------------
section "Still installed?"
{
  IFS=:
  for dir in $user_path; do
    for file in "$dir"/*; do
      [ -x "$file" ] && [ ! -d "$file" ] && printf '%s\n' "$file"
    done
  done
  unset IFS
  limited mdfind "kMDItemContentType == 'com.apple.application-bundle'" 2>/dev/null
} | awk -F/ 'tolower($NF) ~ tolower(ENVIRON["name_re"])' | sort -u >"$tmp/installed"
sed 's/^/program: /' "$tmp/installed"
[ -s "$tmp/installed" ] || echo "program: none"
check "brew formula" brew list --formula -1
check "brew cask" brew list --cask -1
check "cargo" cargo install --list
check "npm" npm ls -g --depth=0 --parseable
check "pipx" pipx list --short
check "uv" uv tool list
check "pkg receipt" pkgutil --pkgs
print_checks

section "Running processes"
# Skip this script and its parents, whose arguments contain the name.
# Arguments can hold secrets, so print the program only.
ps -axo pid=,comm= >"$tmp/programs"
ps -axo pid=,ppid=,args= >"$tmp/ps"
awk -v self=$$ '
  { pid = $1; line = $0 }
  FNR == NR { sub(/^ *[0-9]+ +/, "", line); program[pid] = line; next }
  { parent[pid] = $2; sub(/^ *[0-9]+ +[0-9]+ +/, "", line); args[pid] = line }
  END {
    for (p = self; p > 1 && !(p in skip); p = parent[p]) skip[p] = 1
    for (p in args) if (!(p in skip) && parent[p] != self && tolower(args[p]) ~ tolower(ENVIRON["name_re"])) print p, program[p]
  }' "$tmp/programs" "$tmp/ps" | none_if_empty

# --- Entries outside the file system ----------------------------------------
section "System entries"
check "launchd job" launchctl list
check "login item" osascript -e 'tell application "System Events" to get the name of every login item'
check "preferences domain" defaults domains
check "keychain" security dump-keychain # attributes only: without -d it never reads a secret
print_checks
crontab -l 2>/dev/null | grep -iE -- "$name_re" | awk '{ n++ } END { print "crontab: " (n ? n " matching lines" : "none") }'

section "Launch agents and daemons that name it"
for plist in "$HOME"/Library/LaunchAgents/*.plist /Library/LaunchAgents/*.plist /Library/LaunchDaemons/*.plist; do
  [ -f "$plist" ] || continue
  if printf '%s' "${plist##*/}" | grep -qiE -- "$name_re" ||
    plutil -convert xml1 -o - "$plist" 2>/dev/null | grep -qiE -- "$name_re"; then
    echo "$plist"
  fi
done | none_if_empty

section "Homebrew taps"
if [ -n "$brew_repo" ]; then
  { brew list --formula --full-name; brew list --cask --full-name; } >"$tmp/brewed" 2>/dev/null
  for tap in $(brew tap 2>/dev/null); do
    dir="$brew_repo/Library/Taps/${tap%%/*}/homebrew-${tap#*/}"
    offers=$(find -H -E "$dir" -name .git -prune -o -iregex "$strong_path" -name '*.rb' -print 2>/dev/null | head -1)
    [ -z "$offers" ] || echo "$tap: offers ${offers##*/}"
    grep -q "^$tap/" "$tmp/brewed" || echo "$tap: nothing installed from it"
  done | none_if_empty
else
  echo "(skipped, brew is not installed)"
fi

section "References in config files (file: line numbers)"
{
  for file in "$HOME"/.{zshrc,zprofile,zshenv,zlogin,bashrc,bash_profile,profile,tmux.conf,gitconfig,Brewfile} \
    "$HOME/Brewfile" "$HOME"/.claude/settings{,.local}.json "$HOME/.claude/CLAUDE.md" \
    "$HOME/.codex/config.toml" "$HOME/.ssh/config" /etc/paths /etc/paths.d/*; do
    [ -f "$file" ] && printf '%s\0' "$file"
  done
  # -L: dotfile managers such as stow link these folders from elsewhere.
  find -L "$HOME/.config" -maxdepth 4 \( -name .git -o -name node_modules \) -prune -o \
    -type f -size -1024k -print0 2>/dev/null
} | xargs -0 grep -lIiE -- "$name_re" 2>/dev/null | sort -u | while IFS= read -r file; do
  echo "$file: $(grep -nIiE -- "$name_re" "$file" | cut -d: -f1 | paste -sd, -)"
done | none_if_empty

# --- What this scan cannot see ----------------------------------------------
section "Not covered"
echo "iCloud data, iCloud keychain, privacy permissions, the npm download cache, other apps' containers"
grep -E 'Operation not permitted|Permission denied' "$tmp/errors" |
  sed -E 's/^find: (.*): (Operation not permitted|Permission denied)$/unreadable: \1/' | grep -v '/com\.apple\.' | sort -u >"$tmp/unreadable"
head -15 "$tmp/unreadable"
extra=$(($(wc -l <"$tmp/unreadable") - 15))
[ "$extra" -le 0 ] || echo "... and $extra more unreadable folders"

printf '\n== Scan complete ==\n'
