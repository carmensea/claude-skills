#!/usr/bin/env bash
# Tests for shell/auto-attach.bash: attaches only for interactive SSH/sudo terminals, never otherwise.
# A stub tmux records whether it was called; `script` provides a real terminal where one is needed.
# Isolation: tests/lib/isolate.sh; the shells under test get PATH=$T/stub only and a private
# TMUX_TMPDIR, so the real tmux server can never be reached, even in the "tmux missing" case.
set -u
. "$(dirname "$0")/lib/isolate.sh"
# The shells under test get an even smaller PATH: only $T/stub, where the fake tmux lives.
case "$(script --version 2>&1)" in *util-linux*) ;; *) script -q /dev/null true </dev/null >/dev/null 2>&1 || { echo "skip: script(1) unusable here"; exit 0; } ;; esac
printf '#!/bin/sh\necho "$*" > "%s/called"\n' "$T" > "$T/stub/tmux"
chmod +x "$T/stub/tmux"
BASH_BIN=$(command -v bash)
pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1${2:+ ($2)}"; fail=$((fail+1)); }
command -v script >/dev/null || { echo "skip: no script(1)"; exit 0; }

# run <name> <expect attach: yes|no> <tty: tty|notty> <mode: i (interactive) | c (command)> [VAR=value ...]
run() {
  local name=$1 expect=$2 tty=$3 mode=$4; shift 4
  rm -f "$T/called"
  local rc="$T/rc"; printf '. %q\n' "$SRC/shell/auto-attach.bash" > "$rc"
  local base=(env -i HOME="$HOME" PATH="$T/stub" TMUX_TMPDIR="$TMUX_DIR" TERM=xterm-256color ${1+"$@"})
  local cmd
  case $mode in
    i) cmd=("$BASH_BIN" --rcfile "$rc" -i) ;;
    c) cmd=("$BASH_BIN" --rcfile "$rc" -c "true") ;;
  esac
  if [ "$tty" = tty ]; then
    local q; q=$(printf '%q ' "${base[@]}" "${cmd[@]}")
    echo exit | with_tty "$q" >/dev/null 2>&1
  else
    echo exit | "${base[@]}" "${cmd[@]}" >/dev/null 2>&1
  fi
  local got=no; [ -f "$T/called" ] && got=yes
  if [ "$got" = "$expect" ]; then ok "$name"; else bad "$name" "attached=$got, expected $expect"; fi
}

run "sudo -iu user (interactive login with a terminal) attaches"    yes tty  i SUDO_USER=admin
run "direct SSH login attaches"                                     yes tty  i SSH_TTY=/dev/pts/9 SSH_CONNECTION="1 2 3 4"
run "attach command creates or joins the claude session"            yes tty  i SUDO_USER=admin
grep -q 'new-session -A -s claude' "$T/called" 2>/dev/null && ok "uses tmux new-session -A -s claude" || bad "attach command"
run "sudo -iu user <command> (non-interactive) does not attach"     no  tty  c SUDO_USER=admin
run "no terminal (scp/sftp/rsync/cron) does not attach"             no  notty i SUDO_USER=admin SSH_CONNECTION="1 2 3 4"
run "already inside tmux does not attach"                           no  tty  i SUDO_USER=admin TMUX=/tmp/x,1,0
run "outer tmux noticed through TERM (nested) does not attach"      no  tty  i SUDO_USER=admin TERM=tmux-256color
run "screen terminal does not attach"                               no  tty  i SUDO_USER=admin TERM=screen-256color
run "Claude Code tool shell does not attach"                        no  tty  i SUDO_USER=admin CLAUDECODE=1
run "NO_AUTO_TMUX=1 bypasses"                                       no  tty  i SUDO_USER=admin NO_AUTO_TMUX=1
run "local console (no SSH, no sudo) does not attach"               no  tty  i
run "dumb terminal does not attach"                                 no  tty  i SUDO_USER=admin TERM=dumb
run "VS Code terminal does not attach"                              no  tty  i SUDO_USER=admin TERM_PROGRAM=vscode
touch "$HOME/.no-auto-tmux"
run "~/.no-auto-tmux bypasses"                                      no  tty  i SUDO_USER=admin
rm "$HOME/.no-auto-tmux"
rm -f "$T/stub/tmux"
run "missing tmux does not break the shell"                         no  tty  i SUDO_USER=admin

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
