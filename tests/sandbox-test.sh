#!/usr/bin/env bash
# Tests for tests/lib/isolate.sh itself: the sandbox must fail closed.
set -u
real_home=$(python3 -I -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')
# a hostile parent environment: inside tmux, inside Claude, with a runtime dir and git overrides
export TMUX=/tmp/should-not-be-used,1,0 CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=x CLAUDE_BIN=/bin/true \
       XDG_RUNTIME_DIR=/run/user/$(id -u) GIT_DIR=/nonexistent SSH_AUTH_SOCK=/tmp/agent.sock SKILLS_REPO=/x
. "$(dirname "$0")/lib/isolate.sh"
pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1${2:+ ($2)}"; fail=$((fail+1)); }
is() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "got '$2', want '$3'"; fi; }

is "TMUX is stripped" "${TMUX-unset}" unset
is "CLAUDECODE is stripped" "${CLAUDECODE-unset}" unset
is "CLAUDE_CODE_* is stripped" "${CLAUDE_CODE_SESSION_ID-unset}" unset
is "CLAUDE_BIN is stripped" "${CLAUDE_BIN-unset}" unset
is "SSH agent is stripped" "${SSH_AUTH_SOCK-unset}" unset
is "GIT_DIR is stripped" "${GIT_DIR-unset}" unset
is "XDG_RUNTIME_DIR points into the sandbox" "$XDG_RUNTIME_DIR" "$T/run"
[ ! -e "$XDG_RUNTIME_DIR/bus" ] && ok "no systemd user bus inside the sandbox" || bad "user bus present"
case $HOME in "$T"/*) ok "HOME is inside the sandbox" ;; *) bad "HOME inside sandbox" "$HOME" ;; esac
[ "$HOME" != "$real_home" ] && ok "HOME is not the real home" || bad "HOME is not the real home"

for b in claude systemctl loginctl journalctl sudo ssh rsync curl gh crontab; do
  "$b" --version >/dev/null 2>&1; rc=$?
  is "$b is blocked (exit 97)" "$rc" 97
done
grep -q '^claude --version$' "$T/blocked" && ok "blocked calls are recorded" || bad "blocked calls are recorded"

tmux -S /tmp/elsewhere list-sessions >/dev/null 2>&1; is "tmux -S (another socket) is blocked" $? 97
tmux -L default list-sessions >/dev/null 2>&1; is "tmux -L (another server) is blocked" $? 97
: > "$T/blocked"
if [ -x "$T/guard/tmux" ]; then
  TMUX_TMPDIR=/tmp tmux new-session -d -s probe "sleep 30"
  sock=$(tmux display-message -p -t probe '#{socket_path}' 2>/dev/null)
  case $sock in "$TMUX_DIR"/*) ok "tmux server lives in the sandbox even if TMUX_TMPDIR is overridden" ;; *) bad "tmux socket" "$sock" ;; esac
  tmux kill-server
fi

out=$(git ls-remote https://github.com/git/git 2>&1); rc=$?
[ $rc != 0 ] && grep -qi 'not allowed\|transport' <<<"$out" && ok "git network transports are refused" || bad "git network refused" "$out"
out=$(git ls-remote git@github.com:git/git.git 2>&1); [ $? != 0 ] && ok "git over SSH is refused" || bad "git ssh refused" "$out"
is "git ignores global config" "$(git config --global --list 2>/dev/null | wc -l | tr -d ' ')" 0

# a test that leaves a blocked call behind must fail at exit
out=$(bash -c '. "$1"; claude x >/dev/null 2>&1; exit 0' _ "$(dirname "$0")/lib/isolate.sh" 2>&1); rc=$?
[ $rc != 0 ] && grep -q 'tried to reach real infrastructure' <<<"$out" && ok "a stray blocked call fails the test even if it exits 0" || bad "stray call fails" "rc=$rc $out"
: > "$T/blocked"

sandbox_assert
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
