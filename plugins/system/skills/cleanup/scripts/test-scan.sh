#!/bin/bash
# Regression tests for scan.sh. Run from anywhere: plugins/system/skills/cleanup/scripts/test-scan.sh
# Plants leftovers and lookalikes in a throwaway home folder, scans it, and checks the report.
set -u

scan="$(cd "$(dirname "$0")" && pwd)/scan.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
home="$tmp/home"
unset CARGO_HOME GOPATH

plant() { # plant <path under home> [content]
  mkdir -p "$home/$(dirname "$1")"
  printf '%s\n' "${2:-x}" >"$home/$1"
}

# Leftovers of a made-up tool, zzfoo-bar (com.acme.zzfoobar).
plant "Library/Application Support/ZZFoo Bar/state.db"
plant "Library/Preferences/com.acme.zzfoobar.plist"
plant "Library/Containers/com.acme.zzfoobar.widget/x"
plant "Library/Group Containers/TEAM1.com.acme.zzfoobar/x"
plant ".zzfoo_bar/x"
plant ".config/zzfoo-bar/config.json" "token=PLANTED_SECRET"
plant ".Trash/zzfoo-bar/x"
plant ".cargo/registry/cache/index/zzfoo-bar-1.0.0.crate"
plant "Library/LaunchAgents/com.other.helper.plist" '<plist version="1.0"><string>/opt/zzfoo-bar/run</string></plist>'
plant ".zshrc" $'# first line\nexport ZZFOO_BAR_KEY=PLANTED_SECRET'
mkdir -p "$home/.local/bin"
ln -s ../gone/zzfoo-bar/main "$home/.local/bin/zz"
# A config folder that a dotfile manager links from elsewhere.
mkdir -p "$tmp/dotfiles/term"
echo "run zzfoo-bar" >"$tmp/dotfiles/term/term.conf"
ln -s "$tmp/dotfiles/term" "$home/.config/term"
# Lookalikes and places the scan must leave alone.
plant "Library/Caches/zzfoobarista/x"
plant "Library/Caches/zzfoo/x"
plant "Library/Containers/com.other.app/Data/zzfoo-bar/x"
plant "Library/Caches/qzxy/x"
plant "Library/Caches/aqzxyb/x"

# Stub package managers, so the tests neither depend on the real ones nor let them write caches.
stub() { # stub <command> <case branches>
  mkdir -p "$tmp/stubs"
  printf '#!/bin/bash\ncase "$*" in\n%s\nesac\n' "$2" >"$tmp/stubs/$1"
  chmod +x "$tmp/stubs/$1"
}
brew_root="$tmp/brew"
mkdir -p "$brew_root/bin" "$brew_root/Library/Taps/acme/homebrew-tap/Formula" "$brew_root/Library/Taps/other/homebrew-tap"
touch "$brew_root/Library/Taps/acme/homebrew-tap/Formula/zzfoo-bar.rb"
stub brew "--prefix | --repository) echo '$brew_root' ;;
  tap) printf 'acme/tap\nother/tap\n' ;;
  'list --formula --full-name') echo other/tap/thing ;;
  'list --formula -1') echo qzxy ;;"
stub cargo "'install --list') printf 'qzxy v1.0.0:\n    qzxy\n' ;;"
stub npm "ls*) exit 1 ;;"
run() { HOME=$home PATH="$tmp/stubs:/usr/bin:/bin" "$scan" "$@"; }

listing() { (cd "$1" && find . -print | sort); }
listing "$home" >"$tmp/before"

run zzfoo-bar com.acme.zzfoobar >"$tmp/full" 2>"$tmp/full.err" &
run qzx qzxy >"$tmp/pair" 2>&1 &
run qzx >"$tmp/short" 2>&1 &
run 'zz(foo[bar' >"$tmp/meta" 2>"$tmp/meta.err" &
wait

pass=0 fail=0
ok() { # ok <what> <command...>
  local what=$1
  shift
  if "$@"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $what"; fi
}
part() { sed -n "/^== $2/,/^== /p" "$tmp/$1"; } # part <report> <section title>
has() { part "$1" "$2" | grep -qF -- "$3"; }
lacks() { ! has "$@"; }
silent() { [ ! -s "$tmp/$1" ]; }

for path in "Library/Application Support/ZZFoo Bar" "Library/Preferences/com.acme.zzfoobar.plist" \
  "Library/Containers/com.acme.zzfoobar.widget" "Library/Group Containers/TEAM1.com.acme.zzfoobar" \
  ".zzfoo_bar" ".config/zzfoo-bar" ".Trash/zzfoo-bar" ".cargo/registry/cache/index/zzfoo-bar-1.0.0.crate" \
  ".local/bin/zz ->"; do
  ok "finds $path" has full "Files: name matches" "$home/$path"
done
ok "flags a config that may hold credentials" has full "Files: name matches" "$home/.config/zzfoo-bar  [may hold"
ok "lists a longer word as loose" has full "Files: loose" "zzfoobarista"
ok "keeps a longer word out of the matches" lacks full "Files: name matches" "zzfoobarista"
ok "ignores a shorter name" lacks full "Files" "Caches/zzfoo/"
ok "does not look inside other apps' containers" eval '! grep -q com.other.app "$tmp/full"'
ok "finds a launch agent by content" has full "Launch agents" "com.other.helper.plist"
ok "gives the line of a config reference" has full "References" "$home/.zshrc: 2"
ok "follows linked config folders" has full "References" "$home/.config/term/term.conf: 1"
ok "never prints file contents" eval '! grep -q PLANTED_SECRET "$tmp/full"'
ok "reports nothing installed" has full "Still installed" "program: none"
ok "reports a tool that is still installed" has pair "Still installed" "cargo: qzxy v1.0.0:"
ok "reports a formula that is still installed" has pair "Still installed" "brew formula: qzxy"
ok "tells a failed check from a clean one" has full "Still installed" "npm: CHECK FAILED"
ok "tells a missing tool from a clean one" has full "Still installed" "uv: skipped"
ok "names a tap that offers the tool" has full "Homebrew taps" "acme/tap: offers zzfoo-bar.rb"
ok "names a tap with nothing installed" has full "Homebrew taps" "acme/tap: nothing installed"
ok "leaves out a tap in use" lacks full "Homebrew taps" "other/tap"
ok "runs to the end" grep -q '^== Scan complete ==$' "$tmp/full"
ok "prints no errors" silent full.err
ok "short name lists no longer words" lacks short "Files: loose" "qzxy"
ok "short name says so" grep -q "^note: 'qzx' is short" "$tmp/short"
ok "a longer name next to a short one still gets loose matches" has pair "Files: loose" "aqzxyb"
ok "handles regex characters in a name" grep -q '^== Scan complete ==$' "$tmp/meta"
ok "regex characters cause no errors" silent meta.err
ok "rejects a missing name" eval '! "$scan" >/dev/null 2>&1'
ok "rejects a name with nothing to search for" eval '! "$scan" -- >/dev/null 2>&1'
listing "$home" >"$tmp/after"
ok "changes nothing in the home folder" diff "$tmp/before" "$tmp/after"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
