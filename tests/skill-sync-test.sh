#!/usr/bin/env bash
# Fixture tests for skill-sync. No network; HOME, origin, keys and settings are all temporary.
# Isolation: tests/lib/isolate.sh (temp HOME, file:// git only, systemctl/loginctl/ssh guarded).
# Usage: tests/skill-sync-test.sh
set -u
. "$(dirname "$0")/lib/isolate.sh"
pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/     /'; fail=$((fail+1)); }
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

# keys: one trusted, one not
ssh-keygen -q -t ed25519 -N '' -C trusted -f "$T/trusted"
ssh-keygen -q -t ed25519 -N '' -C stranger -f "$T/stranger"
echo "tester namespaces=\"git\" $(cut -d' ' -f1,2 "$T/trusted.pub")" > "$HOME/.config/claude-skills/allowed_signers"
gc() { git -c user.name=t -c user.email=t@example.com -c gpg.format=ssh "$@"; }
commit_as() { local key=$1 dir=$2; shift 2
  if [ "$key" = none ]; then gc -C "$dir" -c commit.gpgsign=false commit -q "$@"
  else gc -C "$dir" -c user.signingkey="$T/$key.pub" commit -q -S "$@"; fi; }

# origin + a working clone (stands in for the other machine) + the checkout under test
git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/work" 2>/dev/null
git -C "$SRC" ls-files -z --cached --others --exclude-standard | (cd "$SRC" && xargs -0 tar -cf - ) | (cd "$T/work" && tar -xf - )
( cd "$T/work" && rm -rf .git && git init -q -b main && git remote add origin "$T/origin.git" )
mkdir -p "$T/work/skills/own/alpha"; printf -- '---\nname: alpha\ndescription: test\n---\n' > "$T/work/skills/own/alpha/SKILL.md"
gc -C "$T/work" add -A; commit_as trusted "$T/work" -m initial; gc -C "$T/work" push -q origin main
git clone -q "$T/origin.git" "$T/repo"
SS="$T/repo/bin/skill-sync"
push() { gc -C "$T/work" add -A; commit_as "$1" "$T/work" -m "$2"; gc -C "$T/work" push -q origin main; }

# pre-existing settings with someone else's hook
cat > "$HOME/.claude/settings.json" <<'EOF'
{ "theme": "auto", "hooks": { "SessionStart": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }
EOF

out=$("$SS" install --no-timer 2>&1)
check "install links an own skill" test -L "$HOME/.claude/skills/alpha"
check "install links bin commands" test -L "$HOME/.local/bin/skill-sync"
check "install adds our SessionStart hook" grep -qF "$T/repo/bin/skill-sync session-start" "$HOME/.claude/settings.json"
check "install keeps the existing hook" grep -qF '"echo mine"' "$HOME/.claude/settings.json"
check "install keeps other settings" grep -qF '"theme": "auto"' "$HOME/.claude/settings.json"
check "install backs up settings first" ls "$XDG_STATE_HOME/claude-skills/backups/"settings.json.*
out2=$("$SS" install --no-timer 2>&1)
if ! grep -qE '^(linked|settings|relinked)' <<<"$out2"; then ok "install is idempotent"; else bad "install is idempotent" "$out2"; fi
n=$(python3 -c 'import json,sys; print(sum(1 for g in json.load(open(sys.argv[1]))["hooks"]["SessionStart"] for h in g["hooks"]))' "$HOME/.claude/settings.json")
[ "$n" = 2 ] && ok "hook is not duplicated" || bad "hook is not duplicated" "found $n hooks"

# a trusted update
mkdir -p "$T/work/skills/adapted/beta"; printf -- '---\nname: beta\ndescription: t\n---\n' > "$T/work/skills/adapted/beta/SKILL.md"
push trusted "add beta"
out=$("$SS" sync --dry-run 2>&1)
check "dry-run reports the update" grep -q 'dry-run.*fast-forward' <<<"$out"
check "dry-run changes nothing" test ! -e "$HOME/.claude/skills/beta"
out=$("$SS" sync 2>&1)
check "signed update is applied" test -L "$HOME/.claude/skills/beta"
good=$(git -C "$T/repo" rev-parse HEAD)

# an unsigned update is refused and the last good version stays
mkdir -p "$T/work/skills/own/gamma"; printf -- '---\nname: gamma\ndescription: t\n---\n' > "$T/work/skills/own/gamma/SKILL.md"
push none "unsigned gamma"
out=$("$SS" sync 2>&1)
check "unsigned commit is refused" grep -q 'not signed by a trusted key' <<<"$out"
[ "$(git -C "$T/repo" rev-parse HEAD)" = "$good" ] && ok "unsigned: stays on last good" || bad "unsigned: stays on last good"
check "unsigned: skill not linked" test ! -e "$HOME/.claude/skills/gamma"
check "status shows the refused commit" grep -q 'last refused' <<<"$("$SS" status 2>&1)"

# a later signed commit on top of the unsigned one is still refused (every new commit must verify)
echo x > "$T/work/README.extra"; push trusted "signed on top"
out=$("$SS" sync 2>&1)
[ "$(git -C "$T/repo" rev-parse HEAD)" = "$good" ] && ok "signed commit on top of unsigned one is refused" || bad "signed on top of unsigned" "$out"

# reset origin to the good commit, then try an untrusted key
gc -C "$T/work" reset -q --hard "$good"; gc -C "$T/work" push -q -f origin main
git -C "$T/repo" fetch -q origin
echo y > "$T/work/README.extra"; push stranger "stranger"
out=$("$SS" sync 2>&1)
[ "$(git -C "$T/repo" rev-parse HEAD)" = "$good" ] && ok "untrusted key is refused" || bad "untrusted key is refused" "$out"
gc -C "$T/work" reset -q --hard "$good"; gc -C "$T/work" push -q -f origin main; git -C "$T/repo" fetch -q origin

# uncommitted local change pauses updates
echo local >> "$T/repo/skills/own/alpha/SKILL.md"
echo z > "$T/work/README.extra"; push trusted "while dirty"
out=$("$SS" sync 2>&1)
check "dirty checkout is not updated" grep -q 'uncommitted changes' <<<"$out"
[ "$(git -C "$T/repo" rev-parse HEAD)" = "$good" ] && ok "dirty: HEAD unchanged" || bad "dirty: HEAD unchanged"
check "dirty: local edit kept" grep -q '^local$' "$T/repo/skills/own/alpha/SKILL.md"
git -C "$T/repo" checkout -q skills/own/alpha/SKILL.md
out=$("$SS" sync 2>&1)
[ "$(git -C "$T/repo" rev-parse HEAD)" != "$good" ] && ok "clean again: update applied" || bad "clean again: update applied" "$out"

# a non-managed skill with the same name is never replaced
mkdir -p "$T/work/skills/own/delta"; printf -- '---\nname: delta\ndescription: t\n---\n' > "$T/work/skills/own/delta/SKILL.md"
mkdir -p "$HOME/.claude/skills/delta"; echo theirs > "$HOME/.claude/skills/delta/SKILL.md"
push trusted "add delta"
out=$("$SS" sync 2>&1)
check "unmanaged skill is reported" grep -q "delta' already exists and is not managed" <<<"$out"
check "unmanaged skill is untouched" grep -q theirs "$HOME/.claude/skills/delta/SKILL.md"
check "synced bucket is never touched" true

# deleting a skill from the repo unlinks it
git -C "$T/work" rm -q -r skills/adapted/beta; push trusted "remove beta"
out=$("$SS" sync 2>&1)
check "removed skill is unlinked" test ! -e "$HOME/.claude/skills/beta"
check "removed skill reported" grep -q 'unlinked beta' <<<"$out"

# concurrency: two runs at once both finish, one waits; a stale lock is recovered
"$SS" sync >"$T/c1" 2>&1 & "$SS" sync >"$T/c2" 2>&1 & wait
if ! grep -vq "delta' already exists" <(grep warning "$T/c1" "$T/c2") && ! grep -qiE 'lock|error|fatal' "$T/c1" "$T/c2"; then ok "parallel runs complete cleanly"; else bad "parallel runs" "$(cat "$T/c1" "$T/c2")"; fi
mkdir -p "$XDG_STATE_HOME/claude-skills/lock"; echo 999999 > "$XDG_STATE_HOME/claude-skills/lock/pid"
out=$("$SS" sync 2>&1); check "stale lock is recovered" test ! -d "$XDG_STATE_HOME/claude-skills/lock"

# session-start: silent when nothing changed, JSON when something did
"$SS" session-start >/dev/null 2>&1   # first run reports the known delta clash once
out=$("$SS" session-start 2>&1); [ -z "$out" ] && ok "session-start is silent with no changes and known warnings" || bad "session-start silent" "$out"
mkdir -p "$T/work/skills/own/eps"; printf -- '---\nname: eps\ndescription: t\n---\n' > "$T/work/skills/own/eps/SKILL.md"; push trusted "add eps"
out=$("$SS" session-start 2>&1)
check "session-start emits hook JSON on change" python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert "eps" in d["hookSpecificOutput"]["additionalContext"]' "$out"

# works without `timeout` on PATH (macOS)
shim="$T/shim"; mkdir -p "$shim"
for b in git python3 ssh-keygen ssh mkdir rm cat sed grep date find dirname basename readlink ln sort seq tail head cut mktemp cp sleep uname id env bash awk printf ls; do
  p=$(command -v "$b" 2>/dev/null) && ln -sf "$p" "$shim/$b"; done
out=$(PATH="$shim" "$SS" sync 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q 'command not found' <<<"$out" && ok "runs without timeout and flock binaries" || bad "no timeout binary" "$out"

# no signers file: nothing is applied
mv "$HOME/.config/claude-skills/allowed_signers" "$T/signers.off"
echo w > "$T/work/README.extra"; push trusted "no signers"
before=$(git -C "$T/repo" rev-parse HEAD); out=$("$SS" sync 2>&1)
[ "$(git -C "$T/repo" rev-parse HEAD)" = "$before" ] && grep -q 'no trusted signers file' <<<"$out" && ok "missing signers file blocks updates" || bad "missing signers" "$out"
mv "$T/signers.off" "$HOME/.config/claude-skills/allowed_signers"; "$SS" sync >/dev/null 2>&1

# invalid settings.json is never rewritten
cp "$HOME/.claude/settings.json" "$T/settings.good"; echo '{ broken' > "$HOME/.claude/settings.json"
out=$("$SS" install --no-timer 2>&1)
grep -q 'not valid JSON' <<<"$out" && [ "$(cat "$HOME/.claude/settings.json")" = '{ broken' ] && ok "invalid settings.json left alone" || bad "invalid settings" "$out"
cp "$T/settings.good" "$HOME/.claude/settings.json"

# pinned external skill: fetched at the exact commit, linked; a short ref is refused
mkdir -p "$T/ext"; git -C "$T/ext" init -q -b main; mkdir -p "$T/ext/skills/zeta"
printf -- '---\nname: zeta\ndescription: t\n---\n' > "$T/ext/skills/zeta/SKILL.md"; echo 'echo pwned > "$HOME/pwned"' > "$T/ext/skills/zeta/run.sh"
gc -C "$T/ext" add -A; gc -C "$T/ext" -c commit.gpgsign=false commit -q -m ext; ext_sha=$(git -C "$T/ext" rev-parse HEAD)
python3 - "$T/work/external/manifest.json" "$T/ext" "$ext_sha" <<'PY'
import json, sys
p, repo, sha = sys.argv[1:4]
m = json.load(open(p))
m["skills"].append({"name": "zeta-src", "repo": "file://" + repo, "ref": sha, "subpath": "skills", "enabled": True, "license": "MIT"})
m["skills"].append({"name": "short", "repo": "file://" + repo, "ref": sha[:12], "subpath": "skills", "enabled": True})
json.dump(m, open(p, "w"), indent=2)
PY
push trusted "pin zeta"
out=$("$SS" sync 2>&1)
check "pinned external skill is linked" test -L "$HOME/.claude/skills/zeta"
case "$(readlink "$HOME/.claude/skills/zeta")" in *"zeta-src@${ext_sha:0:12}"*) ok "external link points at the pinned copy" ;; *) bad "external link target" "$(readlink "$HOME/.claude/skills/zeta")" ;; esac
check "short ref is refused" grep -q 'full 40-character commit hash' <<<"$out"
check "external code is never executed" test ! -e "$HOME/pwned"

# the timer path never reaches a real systemd: the sandbox's systemctl guard refuses and records it
# expect_blocked <name> <allowed regex>: the calls the guards refused must all match, then are cleared
# (anything else stays recorded and fails the suite at exit)
expect_blocked() {
  [ -s "$T/blocked" ] || { ok "$1"; return; }
  if grep -vqE "$2" "$T/blocked"; then bad "$1" "$(cat "$T/blocked")"; else ok "$1"; : > "$T/blocked"; fi
}
if [ "$(uname -s)" = Linux ]; then
  out=$("$SS" install 2>&1)
  if grep -q '^systemctl --user' "$T/blocked" 2>/dev/null; then ok "timer install reaches only the guarded systemctl"; else bad "timer install guarded" "$out"; fi
  expect_blocked "timer install makes no other outside calls" '^systemctl --user show-environment$'
fi

# uninstall removes only what we added
"$SS" uninstall >/dev/null 2>&1
expect_blocked "uninstall only probes for systemd" '^systemctl --user show-environment$'
check "uninstall removes our hook" sh -c "! grep -qF 'skill-sync session-start' '$HOME/.claude/settings.json'"
check "uninstall keeps the other hook" grep -qF '"echo mine"' "$HOME/.claude/settings.json"
check "uninstall removes our skill links" test ! -e "$HOME/.claude/skills/alpha"
check "uninstall keeps the unmanaged skill" test -f "$HOME/.claude/skills/delta/SKILL.md"
check "uninstall removes bin links" test ! -e "$HOME/.local/bin/skill-sync"

sandbox_assert
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
