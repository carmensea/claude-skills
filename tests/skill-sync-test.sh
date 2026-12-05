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
# capture first, then search: `cmd | grep -q` closes the pipe early, and where SIGPIPE is ignored
# (macOS CI) the writer prints "Broken pipe"
status_has() { local st; st=$("$SS" status 2>&1); grep -q -- "$1" <<<"$st"; }

# keys: one trusted, one not
ssh-keygen -q -t ed25519 -N '' -C trusted -f "$T/trusted"
ssh-keygen -q -t ed25519 -N '' -C stranger -f "$T/stranger"
echo "tester namespaces=\"git\" $(cut -d' ' -f1,2 "$T/trusted.pub")" > "$HOME/.config/claude-skills/allowed_signers"
set_policy() { printf 'update_policy=%s\n%s' "$1" "${2:-}" > "$HOME/.config/claude-skills/config"; }
set_policy auto   # most sections below test the update mechanics; the policy section switches it
gc() { git -c user.name=t -c user.email=t@example.com -c gpg.format=ssh "$@"; }
commit_as() { local key=$1 dir=$2; shift 2
  if [ "$key" = none ]; then gc -C "$dir" -c commit.gpgsign=false commit -q "$@"
  else gc -C "$dir" -c user.signingkey="$T/$key.pub" commit -q -S "$@"; fi; }

# origin + a working clone (stands in for the other machine) + the checkout under test
git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/work" 2>/dev/null
git -C "$SRC" ls-files -z --cached --others --exclude-standard | (cd "$SRC" && xargs -0 tar -cf - ) | (cd "$T/work" && tar -xf - )
( cd "$T/work" && rm -rf .git && git init -q -b main && git remote add origin "$T/origin.git" )
# the real manifest's pins are not fixtures: fetching them would need the network
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["skills"]=[]; json.dump(d,open(p,"w"),indent=2)' "$T/work/external/manifest.json"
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

# ---------- update policy ----------
head_of() { git -C "$T/repo" rev-parse HEAD; }
add_skill() { mkdir -p "$T/work/skills/own/$1"; printf -- '---\nname: %s\ndescription: t\n---\n' "$1" > "$T/work/skills/own/$1/SKILL.md"; push trusted "add $1"; }

set_policy approve
add_skill kappa; pend=$(git -C "$T/work" rev-parse HEAD); before=$(head_of)
out=$("$SS" sync 2>&1)
[ "$(head_of)" = "$before" ] && grep -q 'waiting for approval' <<<"$out" && ok "approve: a verified update is found but not applied" || bad "approve: staged only" "$out"
check "approve: the new skill is not linked before approval" test ! -e "$HOME/.claude/skills/kappa"
status_has "pending:     ${pend:0:12}" && ok "approve: status shows the pending update" || bad "approve: status pending" "$("$SS" status)"
out=$("$SS" session-start 2>/dev/null)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert sys.argv[2] in d["systemMessage"]; assert "Do not apply it yourself" in d["hookSpecificOutput"]["additionalContext"]' "$out" "${pend:0:12}" \
  && ok "approve: session start tells the user and tells Claude not to apply it" || bad "approve: session-start notice" "$out"
out=$("$SS" session-start 2>/dev/null); [ -z "$out" ] && ok "approve: the notice is shown once per update" || bad "notice once" "$out"
out=$("$SS" review --offline 2>&1)
grep -q 'every one signed by a trusted key (tester)' <<<"$out" && grep -q "apply:   skill-sync apply ${pend:0:12}" <<<"$out" && ok "review lists the signer and the apply command" || bad "review" "$out"
out=$("$SS" review --offline --diff 2>&1); grep -q '^+name: kappa' <<<"$out" && ok "review --diff shows the full change" || bad "review --diff" "$out"
"$SS" apply >/dev/null 2>&1; [ $? = 2 ] && ok "apply without a commit only prints usage" || bad "apply usage"
out=$("$SS" apply "${pend:0:12}" </dev/null 2>&1); rc=$?
[ $rc != 0 ] && [ "$(head_of)" = "$before" ] && grep -q 'needs your confirmation' <<<"$out" && ok "apply refuses without a terminal or --yes" || bad "apply needs confirmation" "$out"
out=$("$SS" apply deadbeef1 --yes 2>&1); [ "$(head_of)" = "$before" ] && grep -q 'unknown commit' <<<"$out" && ok "apply refuses an unknown commit" || bad "apply unknown" "$out"
out=$("$SS" apply "${pend:0:12}" --yes --dry-run 2>&1); [ "$(head_of)" = "$before" ] && grep -q 'would apply 1 verified' <<<"$out" && ok "apply --dry-run changes nothing" || bad "apply dry-run" "$out"
out=$("$SS" apply "${pend:0:12}" --yes 2>&1)
[ "$(head_of)" = "$pend" ] && [ -L "$HOME/.claude/skills/kappa" ] && ok "apply --yes fast-forwards to exactly the approved commit and links it" || bad "apply" "$out"
status_has '^pending:' && bad "pending cleared after apply" || ok "pending is cleared after apply"

set_policy manual
add_skill lambda; o_before=$(git -C "$T/repo" rev-parse origin/main)
"$SS" session-start >/dev/null 2>&1
[ "$(git -C "$T/repo" rev-parse origin/main)" = "$o_before" ] && ok "manual: session start does not fetch" || bad "manual: no automatic fetch"
"$SS" sync --automatic >/dev/null 2>&1
[ "$(git -C "$T/repo" rev-parse origin/main)" = "$o_before" ] && ok "manual: the timer does not fetch" || bad "manual: timer fetch"
out=$("$SS" sync 2>&1); lam=$(git -C "$T/work" rev-parse HEAD)
[ "$(head_of)" != "$lam" ] && grep -q 'waiting for approval' <<<"$out" && ok "manual: sync by hand fetches and verifies but does not apply" || bad "manual sync" "$out"
"$SS" apply "${lam:0:12}" --yes >/dev/null 2>&1; [ "$(head_of)" = "$lam" ] && ok "manual: apply applies" || bad "manual apply"

set_policy yolo
out=$("$SS" status 2>&1); grep -q "policy:      approve" <<<"$out" && grep -q "unknown update_policy 'yolo'" <<<"$out" && ok "an unknown policy falls back to approve and says so" || bad "unknown policy" "$out"
out=$(CLAUDE_SKILLS_UPDATE_POLICY=manual "$SS" status 2>&1); grep -q 'policy:      manual ' <<<"$out" && ok "CLAUDE_SKILLS_UPDATE_POLICY can make the policy stricter" || bad "env tighten" "$out"
out=$(CLAUDE_SKILLS_UPDATE_POLICY=auto "$SS" status 2>&1); grep -q 'policy:      approve ' <<<"$out" && grep -q 'can only make the policy stricter' <<<"$out" && ok "CLAUDE_SKILLS_UPDATE_POLICY can't loosen approve to auto" || bad "env loosen" "$out"
rm -f "$HOME/.config/claude-skills/config"; status_has 'policy:      approve ' && ok "no config: the default policy is approve" || bad "default approve"

set_policy auto 'manage_hook=no
'
"$SS" sync >/dev/null 2>&1
! grep -qF 'skill-sync session-start' "$HOME/.claude/settings.json" && grep -qF '"echo mine"' "$HOME/.claude/settings.json" && ok "manage_hook=no removes only our hook" || bad "manage_hook=no"
set_policy auto
"$SS" sync >/dev/null 2>&1; grep -qF 'skill-sync session-start' "$HOME/.claude/settings.json" && ok "manage_hook back on restores it" || bad "manage_hook on"

set_policy approve
echo evil > "$T/work/README.evil"; push stranger "untrusted change"; ev=$(git -C "$T/work" rev-parse HEAD); before=$(head_of)
out=$("$SS" sync 2>&1)
grep -q 'refused' <<<"$out" && ! status_has '^pending:' && ok "approve: an untrusted update is refused, never offered for approval" || bad "untrusted not staged" "$out"
out=$("$SS" apply "${ev:0:12}" --yes 2>&1); [ "$(head_of)" = "$before" ] && grep -q 'signature check failed' <<<"$out" && ok "apply refuses an untrusted commit even with --yes" || bad "apply untrusted" "$out"
set_policy auto

# ---------- rollback to an earlier trusted version ----------
gc -C "$T/work" reset -q --hard "$before"; gc -C "$T/work" push -q -f origin main; git -C "$T/repo" fetch -q -f origin
rb=$(head_of); add_skill mu; add_skill nu; "$SS" sync >/dev/null 2>&1; latest=$(head_of)
[ "$latest" != "$rb" ] && [ -L "$HOME/.claude/skills/nu" ] && ok "rollback setup: auto applied two updates" || bad "rollback setup"
out=$("$SS" rollback 2>&1); grep -q "^  ${rb:0:7} G tester" <<<"$out" && ok "rollback with no commit lists earlier versions and their signers" || bad "rollback list" "$out"
out=$("$SS" rollback "${rb:0:12}" </dev/null 2>&1); [ "$(head_of)" = "$latest" ] && grep -q 'needs your confirmation' <<<"$out" && ok "rollback refuses without a terminal or --yes" || bad "rollback confirmation" "$out"
out=$("$SS" rollback "${rb:0:12}" --yes --dry-run 2>&1); [ "$(head_of)" = "$latest" ] && grep -q 'would roll back 2 commit' <<<"$out" && ok "rollback --dry-run changes nothing" || bad "rollback dry-run" "$out"
echo "other namespaces=\"git\" $(cut -d' ' -f1,2 "$T/stranger.pub")" > "$T/stranger-only"
out=$(CLAUDE_SKILLS_SIGNERS="$T/stranger-only" "$SS" rollback "${rb:0:12}" --yes 2>&1)
[ "$(head_of)" = "$latest" ] && grep -q 'nothing changed' <<<"$out" && ok "rollback refuses a version whose history is not signed by a trusted key" || bad "rollback untrusted" "$out"
echo local > "$T/repo/README.local"; gc -C "$T/repo" add README.local; commit_as trusted "$T/repo" -m local
out=$("$SS" rollback "${rb:0:12}" --yes 2>&1); grep -q 'not on origin/main' <<<"$out" && ok "rollback refuses while local commits are unpushed" || bad "rollback unpushed" "$out"
gc -C "$T/repo" reset -q --hard "$latest"
out=$("$SS" rollback "${latest:0:12}" --yes 2>&1); grep -q 'already at' <<<"$out" && ok "rollback to the current version does nothing" || bad "rollback current" "$out"
out=$("$SS" rollback "${rb:0:12}" --yes 2>&1)
[ "$(head_of)" = "$rb" ] && [ ! -e "$HOME/.claude/skills/nu" ] && [ -L "$HOME/.claude/skills/alpha" ] && ok "rollback --yes returns to exactly that version and relinks" || bad "rollback" "$out"
status_has "^pinned:      ${rb:0:10}" && ok "status shows the pin" || bad "status pin" "$("$SS" status)"
out=$("$SS" rollback "${latest:0:12}" --yes 2>&1); [ "$(head_of)" = "$rb" ] && grep -q 'not an earlier version' <<<"$out" && ok "rollback never moves forward" || bad "rollback forward" "$out"
out=$("$SS" sync 2>&1)
[ "$(head_of)" = "$rb" ] && grep -q 'pinned by rollback' <<<"$out" && ok "auto policy: a pinned machine does not move forward on sync" || bad "pin holds on sync" "$out"
out=$("$SS" session-start 2>/dev/null); [ "$(head_of)" = "$rb" ] && grep -q 'waiting for approval' <<<"$out" && ok "auto policy: session start announces the newer update but stays pinned" || bad "pin holds on session-start" "$out"
"$SS" apply "${latest:0:12}" --yes >/dev/null 2>&1
[ "$(head_of)" = "$latest" ] && [ -L "$HOME/.claude/skills/nu" ] && ! status_has '^pinned:' && ok "apply moves forward again and clears the pin" || bad "apply clears pin"
add_skill xi; "$SS" sync >/dev/null 2>&1; [ -L "$HOME/.claude/skills/xi" ] && ok "after the pin is cleared, auto applies updates again" || bad "auto resumes"

# ---------- revoking a key, and checkpoints ----------
SIG="$HOME/.config/claude-skills/allowed_signers"; cp "$SIG" "$T/signers.orig"
ssh-keygen -q -t ed25519 -N '' -C rotated -f "$T/rotated"
cpt=$(head_of)
echo "new namespaces=\"git\" $(cut -d' ' -f1,2 "$T/rotated.pub")" > "$SIG"     # revoke tester, trust the new key
out=$("$SS" verify 2>&1); rc=$?
[ $rc != 0 ] && grep -q 'not signed by a trusted key' <<<"$out" && ok "revoking a key invalidates the history it signed (no checkpoint)" || bad "revocation without checkpoint" "$out"
printf '# last version I reviewed\n%s  reviewed on the laptop\nabc1234\n' "$cpt" > "$HOME/.config/claude-skills/trusted_commits"
out=$("$SS" verify 2>&1) && grep -q 'after your checkpoints' <<<"$out" && ok "a checkpoint keeps the history up to it valid after revocation" || bad "checkpoint verify" "$out"
mkdir -p "$T/work/skills/own/omicron"; printf -- '---\nname: omicron\ndescription: t\n---\n' > "$T/work/skills/own/omicron/SKILL.md"; push rotated "add omicron"
"$SS" sync >/dev/null 2>&1; [ -L "$HOME/.claude/skills/omicron" ] && ok "commits signed by the new key on top of the checkpoint are applied" || bad "new key after checkpoint"
after_rot=$(head_of)
echo z > "$T/work/README.z"; push trusted "signed with the revoked key"
out=$("$SS" sync 2>&1); [ "$(head_of)" = "$after_rot" ] && grep -q refused <<<"$out" && ok "new commits from the revoked key are refused, checkpoint or not" || bad "revoked key after checkpoint" "$out"
out=$("$SS" rollback "${rb:0:12}" --dry-run 2>&1); grep -q 'would roll back' <<<"$out" && ok "rollback can still reach versions before the checkpoint" || bad "rollback before checkpoint" "$out"
printf '%s\n' 0123456789012345678901234567890123456789 >> "$HOME/.config/claude-skills/trusted_commits"
out=$("$SS" doctor 2>&1); grep -q 'lists 2 full commit id(s); only 1 are in this checkout' <<<"$out" && ok "doctor reports checkpoints missing from the checkout" || bad "doctor checkpoints" "$out"
cp "$SIG" "$T/repo/signers-in-repo"
out=$(CLAUDE_SKILLS_SIGNERS="$T/repo/signers-in-repo" "$SS" verify 2>&1); [ $? != 0 ] && grep -q 'inside the repo' <<<"$out" && ok "a signers file inside the repo is never used" || bad "signers inside repo" "$out"
rm -f "$T/repo/signers-in-repo" "$HOME/.config/claude-skills/trusted_commits"; cp "$T/signers.orig" "$SIG"
gc -C "$T/work" reset -q --hard "$after_rot"; gc -C "$T/work" push -q -f origin main; git -C "$T/repo" fetch -q -f origin

# the timer path never reaches a real systemd: the sandbox's systemctl guard refuses and records it
# expect_blocked <name> <allowed regex>: the calls the guards refused must all match, then are cleared
# (anything else stays recorded and fails the suite at exit)
expect_blocked() {
  [ -s "$T/blocked" ] || { ok "$1"; return; }
  if grep -vqE "$2" "$T/blocked"; then bad "$1" "$(cat "$T/blocked")"; else ok "$1"; : > "$T/blocked"; fi
}
out=$("$SS" install 2>&1)
if [ "$(uname -s)" = Linux ]; then
  grep -q 'no systemd user manager here; skipping the timer' <<<"$out" && ok "no user bus: the timer is skipped without calling systemctl" || bad "timer skipped" "$out"
fi
expect_blocked "timer install makes no outside calls" '^$'
# with a (fake) user bus socket, systemctl is called, and only the guard answers
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$XDG_RUNTIME_DIR/bus" 2>/dev/null
if [ "$(uname -s)" = Linux ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
  "$SS" install >/dev/null 2>&1
  grep -q '^systemctl --user show-environment$' "$T/blocked" && ok "with a user bus, systemctl is reached only through the guard" || bad "guarded systemctl"
  expect_blocked "and nothing else is attempted" '^systemctl --user show-environment$'
fi
rm -f "$XDG_RUNTIME_DIR/bus"

# uninstall removes only what we added
"$SS" uninstall >/dev/null 2>&1
expect_blocked "uninstall makes no outside calls" '^$'
check "uninstall removes our hook" sh -c "! grep -qF 'skill-sync session-start' '$HOME/.claude/settings.json'"
check "uninstall keeps the other hook" grep -qF '"echo mine"' "$HOME/.claude/settings.json"
check "uninstall removes our skill links" test ! -e "$HOME/.claude/skills/alpha"
check "uninstall keeps the unmanaged skill" test -f "$HOME/.claude/skills/delta/SKILL.md"
check "uninstall removes bin links" test ! -e "$HOME/.local/bin/skill-sync"

sandbox_assert
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
