# Attach interactive remote logins to the shared tmux session of Claude conversations.
# Sourced from ~/.bashrc by a marked block (bootstrap --auto-attach adds and removes it).
#
# It attaches only when ALL of these hold:
#   - the shell is interactive and has a terminal (so scp, sftp, rsync, `ssh host cmd`,
#     `sudo -iu user cmd`, cron and systemd jobs never attach)
#   - it came in over SSH or through sudo (a local console is left alone)
#   - it is not already inside tmux, and the terminal is not a tmux/screen one
#     (sudo clears $TMUX but keeps $TERM, which is how nesting is still noticed)
#   - it is not a Claude Code tool shell, and no bypass is set
# Bypass:  touch ~/.no-auto-tmux             (until you delete it)
#          NO_AUTO_TMUX=1 bash -l, or through sudo:  sudo -iu user env NO_AUTO_TMUX=1 bash -l
# Detach with Ctrl-b d: you land in this normal shell, and Claude keeps running.
__claude_auto_attach() {
  case $- in *i*) ;; *) return 0 ;; esac
  [ -t 0 ] && [ -t 1 ] || return 0
  [ -z "${TMUX:-}" ] || return 0
  [ -z "${CLAUDECODE:-}" ] || return 0
  [ -z "${NO_AUTO_TMUX:-}" ] || return 0
  [ ! -e "$HOME/.no-auto-tmux" ] || return 0
  case "${TERM:-dumb}" in dumb|unknown|screen*|tmux*) return 0 ;; esac
  case "${TERM_PROGRAM:-}" in vscode|tmux) return 0 ;; esac
  [ -n "${SUDO_USER:-}${SSH_TTY:-}${SSH_CONNECTION:-}" ] || return 0
  command -v tmux >/dev/null 2>&1 || return 0
  local s=${CLAUDE_TMUX_SESSION:-claude}
  printf 'Attaching to tmux session "%s".  Detach: Ctrl-b d   Skip next time: touch ~/.no-auto-tmux\n' "$s"
  tmux new-session -A -s "$s"
}
__claude_auto_attach
unset -f __claude_auto_attach
