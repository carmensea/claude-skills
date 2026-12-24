#!/usr/bin/env bash
# bootstrap and the documented git-only verification, against a realistic existing setup.
# Proves: --dry-run changes nothing; a real run changes only what it lists; existing Claude settings,
# hooks, MCP config, CLAUDE.md files, skills and commands are never overwritten; uninstall restores them.
# Isolation: tests/lib/isolate.sh.
set -u
. "$(dirname "$0")/lib/isolate.sh"
pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | tail -n 15 | sed 's/^/     /'; fail=$((fail+1)); }

# ---------- a signed copy of this repo, cloned the way a user would ----------
ssh-keygen -q -t ed25519 -N '' -C t -f "$T/key"
gc() { git -c user.name=t -c user.email=t@example.com -c gpg.format=ssh -c user.signingkey="$T/key.pub" "$@"; }
mkdir -p "$T/work"
git -C "$SRC" ls-files -z --cached --others --exclude-standard | (cd "$SRC" && xargs -0 tar -cf -) | (cd "$T/work" && tar -xf -)
git -C "$T/work" init -q -b main; gc -C "$T/work" add -A; gc -C "$T/work" commit -q -S -m initial
git init -q --bare -b main "$T/origin.git"; gc -C "$T/work" push -q "$T/origin.git" main
R="$HOME/projects/claude-skills"; C="$HOME/.config/claude-skills"
git clone -q "$T/origin.git" "$R"
mkdir -p "$C"; echo "tester namespaces=\"git\" $(cut -d' ' -f1,2 "$T/key.pub")" > "$C/allowed_signers"

# ---------- the git-only check from docs/VERIFY.md, run exactly as documented ----------
verify_cmd=$(awk '/verify-command:start/{f=1;next} /verify-command:end/{f=0} f' "$SRC/docs/VERIFY.md" | sed '/^```/d')
[ -n "$verify_cmd" ] && ok "VERIFY.md contains the verification command" || bad "VERIFY.md command"
out=$(bash -c "$verify_cmd" 2>&1); rc=$?
[ $rc = 0 ] && grep -q 'OK: all 1 commits are signed' <<<"$out" && grep -q 'OK: the files match' <<<"$out" && ok "documented check passes a trusted clone" || bad "documented check (trusted)" "$out"
echo tampered >> "$R/README.md"
out=$(bash -c "$verify_cmd" 2>&1); [ $? != 0 ] && grep -q 'STOP: files differ' <<<"$out" && ok "documented check stops on a modified file" || bad "check: modified file" "$out"
git -C "$R" checkout -q -- README.md; touch "$R/.hidden-extra"; printf '.hidden-extra\n' >> "$R/.git/info/exclude"
out=$(bash -c "$verify_cmd" 2>&1); [ $? != 0 ] && ok "documented check stops on an extra ignored file" || bad "check: ignored extra" "$out"
rm "$R/.hidden-extra"
ssh-keygen -q -t ed25519 -N '' -f "$T/evil"; echo x > "$T/work/x"; git -C "$T/work" add x
git -c user.name=e -c user.email=e@e -c gpg.format=ssh -c user.signingkey="$T/evil.pub" -C "$T/work" commit -q -S -m evil
git clone -q "$T/work" "$T/evil-clone"
out=$(cd "$T/evil-clone" && bash -c "$(sed "s#cd ~/projects/claude-skills#cd '$T/evil-clone'#" <<<"$verify_cmd")" 2>&1)
[ $? != 0 ] && grep -q '^U ' <<<"$out" && grep -q 'STOP: 1 commit' <<<"$out" && ok "documented check stops on a commit signed by an untrusted key" || bad "check: untrusted" "$out"
mv "$C/allowed_signers" "$T/signers.off"; out=$(bash -c "$verify_cmd" 2>&1); [ $? != 0 ] && ok "documented check fails closed without allowed_signers" || bad "check: no signers" "$out"
mv "$T/signers.off" "$C/allowed_signers"

# the checkpoint variant: after revoking the key that signed the history
cp_cmd=$(awk '/verify-checkpoint-command:start/{f=1;next} /verify-checkpoint-command:end/{f=0} f' "$SRC/docs/VERIFY.md" | sed '/^```/d')
[ -n "$cp_cmd" ] && ok "VERIFY.md contains the checkpoint command" || bad "VERIFY.md checkpoint command"
cp "$C/allowed_signers" "$T/signers.keep"; ssh-keygen -q -t ed25519 -N '' -f "$T/newkey"
echo "new namespaces=\"git\" $(cut -d' ' -f1,2 "$T/newkey.pub")" > "$C/allowed_signers"
out=$(bash -c "$verify_cmd" 2>&1); [ $? != 0 ] && ok "after revocation the plain check rejects the old history" || bad "plain check after revocation" "$out"
out=$(bash -c "$cp_cmd" 2>&1); [ $? != 0 ] && grep -q 'STOP: no checkpoints' <<<"$out" && ok "checkpoint check fails closed without a checkpoints file" || bad "checkpoint: no file" "$out"
printf '%s\n' 0123456789012345678901234567890123456789 > "$C/trusted_commits"
out=$(bash -c "$cp_cmd" 2>&1); [ $? != 0 ] && grep -q 'not in this clone' <<<"$out" && ok "checkpoint check stops on a checkpoint missing from the clone" || bad "checkpoint: missing" "$out"
printf '%s  reviewed\n' "$(git -C "$R" rev-parse HEAD)" > "$C/trusted_commits"
out=$(bash -c "$cp_cmd" 2>&1); [ $? = 0 ] && grep -q 'OK: all 0 commit(s) after your checkpoints' <<<"$out" && ok "checkpoint check passes history up to the checkpoint" || bad "checkpoint: pass" "$out"
echo n > "$R/new-file"; gc -C "$R" add new-file; git -c user.name=t -c user.email=t@example.com -c gpg.format=ssh -c user.signingkey="$T/newkey.pub" -C "$R" commit -q -S -m "new key"
out=$(bash -c "$cp_cmd" 2>&1); [ $? = 0 ] && grep -q 'OK: all 1 commit(s)' <<<"$out" && ok "checkpoint check accepts new-key commits after the checkpoint" || bad "checkpoint: new key" "$out"
echo o > "$R/old-file"; gc -C "$R" add old-file; gc -C "$R" commit -q -S -m "revoked key, after the checkpoint"
out=$(bash -c "$cp_cmd" 2>&1); [ $? != 0 ] && grep -q 'STOP: 1 commit(s) after your checkpoints' <<<"$out" && ok "checkpoint check rejects the revoked key after the checkpoint" || bad "checkpoint: revoked after" "$out"
git -C "$R" reset -q --hard origin/main; rm -f "$C/trusted_commits"; cp "$T/signers.keep" "$C/allowed_signers"

# ---------- an existing, lived-in setup ----------
mkdir -p "$HOME/.claude/skills/spawn" "$HOME/.claude/skills/mine" "$HOME/.claude/skills/synced/acct" "$HOME/.claude/agents" \
         "$HOME/.claude/commands" "$HOME/.local/bin" "$HOME/dotfiles" "$HOME/code/app/.claude"
cat > "$HOME/.claude/settings.json" <<'J'
{
    "model": "opus",
    "permissions": { "allow": ["Bash(npm test:*)"], "deny": ["Read(./.env)"], "defaultMode": "plan" },
    "env": { "GREETING": "café ✓ 東京" },
    "statusLine": { "type": "command", "command": "~/bin/status" },
    "hooks": {
        "SessionStart": [ { "matcher": "startup", "hooks": [ { "type": "command", "command": "echo mine" } ] } ],
        "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "~/bin/guard" } ] } ]
    },
    "enabledPlugins": { "x@y": true }
}
J
echo '{"mcpServers":{"db":{"command":"db-mcp","env":{"TOKEN":"fixture-not-a-real-token"}}},"projects":{"/p":{"allowedTools":[]}}}' > "$HOME/.claude.json"
echo '{"permissions":{"allow":["Bash(ls:*)"]}}' > "$HOME/.claude/settings.local.json"
echo '# my global instructions' > "$HOME/.claude/CLAUDE.md"
echo '# agent' > "$HOME/.claude/agents/reviewer.md"; echo '# cmd' > "$HOME/.claude/commands/ship.md"
echo '[]' > "$HOME/.claude/keybindings.json"
printf -- '---\nname: spawn\ndescription: my own spawn\n---\n' > "$HOME/.claude/skills/spawn/SKILL.md"
printf -- '---\nname: mine\ndescription: mine\n---\n' > "$HOME/.claude/skills/mine/SKILL.md"
echo 'account skill' > "$HOME/.claude/skills/synced/acct/SKILL.md"
printf '#!/bin/sh\necho my own skill-sync\n' > "$HOME/.local/bin/skill-sync"; chmod +x "$HOME/.local/bin/skill-sync"
echo '# project instructions' > "$HOME/code/app/CLAUDE.md"; echo '{"mcpServers":{}}' > "$HOME/code/app/.mcp.json"
echo '{"hooks":{}}' > "$HOME/code/app/.claude/settings.json"
printf 'set -g mouse off\n' > "$HOME/.tmux.conf"
printf '# my bashrc\nalias ll="ls -l"\n' > "$HOME/.bashrc"
printf '# mine\nmachine_label=laptop\nspawn_roots=~/code\n' > "$C/config"

cat > "$T/snap.py" <<'PY'
import hashlib, os, stat, sys
root, skip = sys.argv[1], sys.argv[2:]
for d, dirs, files in os.walk(root):
    dirs[:] = sorted(x for x in dirs if not any(os.path.join(d, x).startswith(os.path.join(root, s)) for s in skip))
    for n in sorted(dirs + files):
        p = os.path.join(d, n); rel = os.path.relpath(p, root)
        if any(rel == s or rel.startswith(s + "/") for s in skip): continue
        st = os.lstat(p)
        if stat.S_ISLNK(st.st_mode): info = "L " + os.readlink(p)
        elif stat.S_ISDIR(st.st_mode): info = "D %o" % (st.st_mode & 0o7777)
        else: info = "F %o %s" % (st.st_mode & 0o7777, hashlib.sha256(open(p, "rb").read()).hexdigest()[:16])
        print(rel + "\t" + info)
PY
snap() { python3 "$T/snap.py" "$HOME" "$@"; }
cp "$HOME/.claude/settings.json" "$T/settings.orig"; cp "$HOME/.bashrc" "$T/bashrc.orig"

# ---------- dry run: prints the plan, changes nothing at all ----------
s0=$(snap)
out=$("$R/bin/bootstrap" --auto-attach --dry-run 2>&1); rc=$?
s1=$(snap)
[ "$s0" = "$s1" ] && ok "--dry-run changes no file, link or permission anywhere in HOME (including the checkout)" || bad "dry-run changed files" "$(diff <(echo "$s0") <(echo "$s1"))"
[ $rc = 0 ] && ok "--dry-run succeeds" || bad "dry-run rc=$rc" "$out"
for want in 'DRY RUN: nothing will be' 'would add update_policy=approve' 'append to hooks.SessionStart: {' 'every other setting stays exactly' \
            "link skill status-report -> $R/skills/adapted/status-report" "skill 'spawn' already exists and is not managed" \
            "command 'skill-sync' already exists and is not managed" 'would append the block above to ~/.bashrc' 'auto-attach.bash' \
            "never touched" '~/.claude.json (MCP servers'; do
  grep -qF -- "$want" <<<"$out" && ok "dry-run shows: $want" || bad "dry-run shows: $want" "$out"
done

# ---------- real run ----------
out=$("$R/bin/bootstrap" --auto-attach --no-timer 2>&1) && ok "bootstrap succeeds" || bad "bootstrap" "$out"
s2=$(snap .local/state)
changed=$(diff <(echo "$s0" | grep -v '^.local/state') <(echo "$s2") | grep '^[<>]' | cut -c3- | cut -f1 | sort -u)
unexpected=$(grep -vE '^(\.claude/settings\.json|\.claude/skills/(ada-compliance|build-order|move-chat|reboosta|research-spike|sessions|skill-sync|status-report)|\.local/bin/(claude-sessions|reboosta|bootstrap)|\.config/claude-skills/(config|projects)|\.bashrc|\.bashrc\.bak-claude-skills-[0-9T]+|projects/claude-skills/\.git(/.*)?)$' <<<"$changed")
[ -z "$unexpected" ] && ok "only the listed paths changed" || bad "unexpected changes" "$unexpected"
for f in .claude.json .claude/settings.local.json .claude/CLAUDE.md .claude/agents/reviewer.md .claude/commands/ship.md \
         .claude/keybindings.json .claude/skills/spawn/SKILL.md .claude/skills/mine/SKILL.md .claude/skills/synced/acct/SKILL.md \
         .local/bin/skill-sync code/app/CLAUDE.md code/app/.mcp.json code/app/.claude/settings.json .tmux.conf; do
  [ "$(grep -F "$f	" <<<"$s0")" = "$(grep -F "$f	" <<<"$s2")" ] && ok "untouched: ~/$f" || bad "changed: ~/$f"
done
python3 - "$T/settings.orig" "$HOME/.claude/settings.json" "$R" <<'PY' && ok "settings.json: every original value kept; only our one SessionStart hook added" || bad "settings.json merge"
import json, sys
a = json.load(open(sys.argv[1], encoding="utf-8")); b = json.load(open(sys.argv[2], encoding="utf-8")); repo = sys.argv[3]
ours = [g for g in b["hooks"]["SessionStart"] if any(h["command"] == repo + "/bin/skill-sync session-start" for h in g["hooks"])]
assert len(ours) == 1, ours
b["hooks"]["SessionStart"].remove(ours[0])
assert a == b, (a, b)
PY
grep -q 'café ✓ 東京' "$HOME/.claude/settings.json" && ok "non-ASCII text is kept as written" || bad "non-ASCII escaped"
head -c "$(wc -c < "$T/bashrc.orig")" "$HOME/.bashrc" | cmp -s - "$T/bashrc.orig" && ok ".bashrc: original lines kept, block appended" || bad ".bashrc"
grep -qx 'machine_label=laptop' "$C/config" && grep -qx 'spawn_roots=~/code' "$C/config" && grep -qx 'update_policy=approve' "$C/config" && ok "config: your values kept, update_policy=approve added" || bad "config" "$(cat "$C/config")"
grep -q 'my own skill-sync' "$HOME/.local/bin/skill-sync" && ok "a same-named command of yours is left alone" || bad "collision command"
[ -d "$HOME/.claude/skills/spawn" ] && [ ! -L "$HOME/.claude/skills/spawn" ] && ok "a same-named skill of yours is left alone" || bad "collision skill"

# ---------- re-run: nothing changes ----------
s3=$(snap .local/state); "$R/bin/bootstrap" --auto-attach --no-timer >/dev/null 2>&1; s4=$(snap .local/state)
[ "$s3" = "$s4" ] && ok "re-running bootstrap changes nothing" || bad "re-run changed" "$(diff <(echo "$s3") <(echo "$s4"))"

# ---------- policy flags ----------
"$R/bin/bootstrap" --no-timer --update-policy auto >/dev/null 2>&1
grep -qx 'update_policy=auto' "$C/config" && [ "$(grep -c '^update_policy=' "$C/config")" = 1 ] && ok "--update-policy replaces the value in place" || bad "--update-policy" "$(cat "$C/config")"
out=$("$R/bin/bootstrap" --update-policy yolo 2>&1); [ $? = 2 ] && ok "an invalid --update-policy is rejected" || bad "invalid policy" "$out"

# ---------- uninstall: back to the original ----------
"$R/bin/bootstrap" --uninstall >/dev/null 2>&1
python3 -c 'import json,sys; assert json.load(open(sys.argv[1],encoding="utf-8")) == json.load(open(sys.argv[2],encoding="utf-8"))' "$T/settings.orig" "$HOME/.claude/settings.json" \
  && ok "uninstall: settings.json equals the original" || bad "uninstall settings"
python3 -c 'import sys; a, b = (open(p).read().rstrip() for p in sys.argv[1:3]); sys.exit(a != b)' "$HOME/.bashrc" "$T/bashrc.orig" && ok "uninstall: .bashrc is back to the original" || bad "uninstall bashrc" "$(cat "$HOME/.bashrc")"
s5=$(snap .local/state .config/claude-skills projects)
leftover=$(diff <(echo "$s0" | grep -vE '^(\.local/state|\.config/claude-skills|projects)') <(echo "$s5") | grep '^[<>]' | cut -c3- | cut -f1 | grep -vE '^(\.claude/settings\.json|\.bashrc|\.bashrc\.bak-claude-skills-[0-9T]+)$')
[ -z "$leftover" ] && ok "uninstall leaves nothing else behind" || bad "uninstall leftovers" "$leftover"

# ---------- settings.json managed by a dotfiles symlink ----------
mv "$HOME/.claude/settings.json" "$HOME/dotfiles/claude-settings.json"; ln -s ../dotfiles/claude-settings.json "$HOME/.claude/settings.json"
cp "$HOME/dotfiles/claude-settings.json" "$T/dot.orig"
"$R/bin/bootstrap" --no-timer --no-hook >/dev/null 2>&1
cmp -s "$HOME/dotfiles/claude-settings.json" "$T/dot.orig" && grep -qx 'manage_hook=no' "$C/config" && ok "--no-hook: settings.json is not touched at all (manage_hook=no saved)" || bad "--no-hook"
"$R/bin/skill-sync" sync >/dev/null 2>&1; cmp -s "$HOME/dotfiles/claude-settings.json" "$T/dot.orig" && ok "with manage_hook=no, later syncs leave settings.json alone" || bad "sync with manage_hook=no"
grep -v '^manage_hook=' "$C/config" > "$T/c" && cat "$T/c" > "$C/config"
"$R/bin/skill-sync" install --no-timer >/dev/null 2>&1
[ -L "$HOME/.claude/settings.json" ] && grep -qF 'skill-sync session-start' "$HOME/dotfiles/claude-settings.json" && ok "a symlinked settings.json stays a symlink; its target gets the hook" || bad "symlinked settings"
"$R/bin/skill-sync" uninstall >/dev/null 2>&1

# ---------- broken settings.json is never rewritten ----------
rm "$HOME/.claude/settings.json"; printf '{ "model": "opus", // comment\n' > "$HOME/.claude/settings.json"; cp "$HOME/.claude/settings.json" "$T/broken"
out=$("$R/bin/bootstrap" --no-timer 2>&1)
cmp -s "$HOME/.claude/settings.json" "$T/broken" && grep -q 'not valid JSON; not touching it' <<<"$out" && ok "an invalid settings.json is reported and left byte-for-byte alone" || bad "invalid settings" "$out"

# ---------- a hook command identical to ours that you added yourself is never claimed ----------
printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"%s/bin/skill-sync session-start"}]}]}}\n' "$R" > "$HOME/.claude/settings.json"
rm -f "$HOME/.local/state/claude-skills/state.json"; cp "$HOME/.claude/settings.json" "$T/own-hook"
"$R/bin/skill-sync" install --no-timer >/dev/null 2>&1; "$R/bin/skill-sync" uninstall >/dev/null 2>&1
python3 -c 'import json,sys; assert json.load(open(sys.argv[1])) == json.load(open(sys.argv[2]))' "$T/own-hook" "$HOME/.claude/settings.json" \
  && ok "uninstall keeps a matching hook you had added yourself" || bad "own identical hook removed" "$(cat "$HOME/.claude/settings.json")"

sandbox_assert
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
