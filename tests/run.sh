#!/usr/bin/env bash
# Run every offline test suite, each in an empty environment and its own sandbox (tests/lib/isolate.sh).
# Around the whole run, take a read-only snapshot of the real machine state and fail if anything changed:
# tmux sessions/windows/pane processes, live Claude processes, Claude settings, skill and command links,
# claude-skills config and registry, shell/tmux rc files, this checkout's git config, the sync timer.
# Usage: tests/run.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

h() { if [ -f "$1" ]; then { command -v sha256sum >/dev/null && sha256sum "$1" || shasum -a 256 "$1"; } | cut -d' ' -f1; else echo absent; fi; }
links() { [ -d "$1" ] && find "$1" -maxdepth 1 -type l -exec sh -c 'for l; do printf "%s -> %s\n" "$l" "$(readlink "$l")"; done' sh {} + | sort; }
snapshot() {
  echo "## tmux (default server, read-only)"
  env -u TMUX -u TMUX_TMPDIR tmux list-panes -a -F '#{session_name}:#{window_index}:#{window_name} pid=#{pane_pid}' 2>/dev/null || echo "no server"
  echo "clients: $(env -u TMUX -u TMUX_TMPDIR tmux list-clients 2>/dev/null | wc -l | tr -d ' ')"
  echo "## live Claude processes"
  for f in "$HOME"/.claude/sessions/*.json; do
    [ -f "$f" ] || continue
    p=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("pid",""))' "$f" 2>/dev/null)
    [ -n "$p" ] && kill -0 "$p" 2>/dev/null && echo "pid $p"
  done | sort
  echo "## files"
  for f in .claude/settings.json .bashrc .bash_profile .profile .zshrc .tmux.conf .gitconfig \
           .config/claude-skills/allowed_signers .config/claude-skills/config .config/claude-skills/projects \
           .local/state/claude-sessions/registry.json .config/claude-sessions/sessions.tsv; do echo "$f $(h "$HOME/$f")"; done
  for dir in paused state history; do
    echo "## recovery $dir"
    if [ -d "$HOME/.config/claude-sessions/$dir" ]; then
      for f in "$HOME/.config/claude-sessions/$dir"/*; do
        [ ! -f "$f" ] || echo "${f##*/} $(h "$f")"
      done | sort
    fi
  done
  echo "## links"; links "$HOME/.claude/skills"; links "$HOME/.local/bin"
  echo "## checkout"; git -C "$repo" config --local --list 2>/dev/null | sort; git -C "$repo" rev-parse HEAD 2>/dev/null
  echo "## timer"
  if [ "$(uname -s)" = Linux ] && command -v systemctl >/dev/null; then
    XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)} systemctl --user is-enabled skill-sync.timer 2>/dev/null || true
  fi
}

before=$(snapshot)
rc=0
for t in "$here"/*-test.sh; do
  echo "### $(basename "$t")"
  env -i PATH="$PATH" TERM="${TERM:-xterm-256color}" LANG="${LANG:-C.UTF-8}" USER="${USER:-}" LOGNAME="${LOGNAME:-}" \
    TMPDIR="${TMPDIR:-/tmp}" "$BASH" "$t" || rc=1   # the bash running this script (CI: /bin/bash 3.2 on macOS)
done
after=$(snapshot)
echo "### real machine state"
if [ "$before" = "$after" ]; then echo "unchanged (tmux, Claude processes, settings, links, config, checkout, timer)"
else echo "FAIL real machine state changed during the tests:"; diff <(echo "$before") <(echo "$after") | sed 's/^/     /'; rc=1; fi
exit $rc
