#!/usr/bin/env bash
# Offline tests for claude-sessions: discovery, validation, spawn, naming, registry, adopt, list.
# Isolation: tests/lib/isolate.sh (private tmux socket folder, guarded PATH, temp HOME); the only
# `claude` it can run is the stub below.
set -u
. "$(dirname "$0")/lib/isolate.sh"
command -v tmux >/dev/null || { echo "skip: tmux is not installed (macOS: brew install tmux)"; exit 0; }
mkdir -p "$HOME/.claude/sessions" "$T/roots/apps/alpha" "$T/roots/apps/Beta" "$T/roots/apps/group/alpha2" "$T/roots/proj/beta" "$T/roots/apps/repo/.git" "$T/roots/apps/repo/repo"
export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=parent CLAUDE_CODE_CHILD_SESSION=1 CLAUDE_PID=1
CS="$SRC/bin/claude-sessions"
pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/     /'; fail=$((fail+1)); }
has() { if grep -qE -- "$2" <<<"$3"; then ok "$1"; else bad "$1" "$3"; fi; }
hasnt() { if ! grep -qE -- "$2" <<<"$3"; then ok "$1"; else bad "$1" "$3"; fi; }

# stub claude: records its args and environment, shows a ready screen with a Remote Control link
cat > "$T/stub/claude" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = agents ]; then echo '[]'; exit 0; fi
{ printf '%s\n' "$@"; echo "ENV CLAUDECODE=${CLAUDECODE:-unset} CHILD=${CLAUDE_CODE_CHILD_SESSION:-unset}"; } > "$STUB_LOG.$$"
echo "/remote-control is active · https://claude.ai/code/session_TEST123"
echo "? for shortcuts"
sleep 600
EOF
chmod +x "$T/stub/claude"; export STUB_LOG="$T/stublog"
printf 'spawn_roots=%s:%s\nmachine_label=box\n' "$T/roots/apps" "$T/roots/proj" > "$CLAUDE_SKILLS_CONFIG/config"

# discovery
out=$("$CS" spawn alpha --dry-run 2>&1); has "finds a project by name" "folder: +$T/roots/apps/alpha$" "$out"
out=$("$CS" spawn alpha2 --dry-run 2>&1); has "finds a project two levels down" "group/alpha2" "$out"
out=$("$CS" spawn beta --dry-run 2>&1); has "exact-case match wins over a case-insensitive one" "folder: +$T/roots/proj/beta$" "$out"
out=$("$CS" spawn BETA --dry-run 2>&1); has "ambiguous name lists the candidates" "matches several folders" "$out"
mkdir -p "$T/roots/proj/MixedCase"
out=$("$CS" spawn mixedcase --dry-run 2>&1); has "a folder is reported with its real spelling, once (case-insensitive disks too)" "folder: +$T/roots/proj/MixedCase$" "$out"
out=$("$CS" spawn repo --dry-run 2>&1); has "a repository root wins over a same-named folder inside it" "folder: +$T/roots/apps/repo$" "$out"
echo "BETA $T/roots/apps/Beta" > "$CLAUDE_SKILLS_CONFIG/projects"
out=$("$CS" spawn beta --dry-run 2>&1); has "an alias wins" "folder: +$T/roots/apps/Beta$" "$out"
out=$("$CS" spawn nope --dry-run 2>&1); has "unknown name is an error" "no project called 'nope'" "$out"
out=$("$CS" spawn "$T/roots/apps/alpha" --dry-run 2>&1); has "a path is used as given" "folder: +$T/roots/apps/alpha$" "$out"
out=$("$CS" spawn "$HOME/new-one" --dry-run 2>&1); has "a missing path needs --create" "does not exist" "$out"
out=$("$CS" spawn "$HOME/new-one" --create --dry-run 2>&1); has "--create in dry-run only says so" "would create" "$out"
[ ! -e "$HOME/new-one" ] && ok "--create dry-run makes nothing" || bad "--create dry-run makes nothing"
out=$("$CS" spawn "$T/outside" --create 2>&1); has "--create refuses outside home" "only makes folders inside" "$out"
out=$("$CS" spawn /etc --dry-run 2>&1); has "system folders are refused" "refusing" "$out"

# command line: Remote Control on, no permission flags unless given after --
out=$("$CS" spawn alpha --dry-run 2>&1)
has "Remote Control is on by default" "--remote-control 'box · alpha'" "$out"
has "a session ID is chosen up front" "--session-id [0-9a-f-]{36}" "$out"
hasnt "no permission flags by default" "dangerously|permission-mode" "$out"
out=$("$CS" spawn alpha --dry-run -- --permission-mode plan 2>&1); has "explicit extra flags are passed through" "--permission-mode plan" "$out"
out=$("$CS" spawn alpha --no-rc --dry-run 2>&1); hasnt "--no-rc turns Remote Control off" "remote-control" "$out"

# model: -m, then the project's own setting, then spawn_model (default sonnet); never for resume
out=$("$CS" spawn alpha --dry-run 2>&1); has "new conversations default to spawn_model (sonnet)" "--model sonnet" "$out"
out=$("$CS" spawn alpha -m opus --dry-run 2>&1); has "-m picks the model" "--model opus" "$out"; hasnt "-m replaces the default" "--model sonnet" "$out"
out=$("$CS" spawn alpha --dry-run -- --model haiku 2>&1); n=$(grep -o -- '--model' <<<"$out" | grep -c .)
[ "$n" = 1 ] && has "a --model after -- is used as given, once" "--model haiku" "$out" || bad "--model after --" "$out"
mkdir -p "$T/roots/proj/beta/.claude"; echo '{"model": "haiku"}' > "$T/roots/proj/beta/.claude/settings.json"
out=$("$CS" spawn "$T/roots/proj/beta" --dry-run 2>&1); hasnt "a project's own model setting is not overridden" "--model" "$out"; has "and the reason is shown" "model: haiku, from the project" "$out"
rm -rf "$T/roots/proj/beta/.claude"
out=$(ANTHROPIC_MODEL=opus "$CS" spawn alpha --dry-run 2>&1); hasnt "ANTHROPIC_MODEL is respected" "--model" "$out"
printf 'spawn_model=\n' >> "$CLAUDE_SKILLS_CONFIG/config"
out=$("$CS" spawn alpha --dry-run 2>&1); hasnt "an empty spawn_model leaves the choice to Claude" "--model" "$out"
sed '/^spawn_model=/d' "$CLAUDE_SKILLS_CONFIG/config" > "$T/cfg" && cat "$T/cfg" > "$CLAUDE_SKILLS_CONFIG/config"
out=$("$CS" spawn alpha -w feat --dry-run 2>&1); has "-w outside a repo is refused" "needs a git repository" "$out"

# real launches against the private tmux server
out=$("$CS" spawn alpha 2>&1)
has "spawn reports the window" "tmux window: +claude:alpha" "$out"
has "spawn reports the Remote Control link" "session_TEST123" "$out"
win=$(tmux list-windows -t =claude -F '#W' | tr '\n' ' ')
has "window is named after the project" "^alpha $" "$win"
out=$("$CS" spawn alpha 2>&1); has "second conversation in a project gets -2" "claude:alpha-2" "$out"
log=$(cat "$T"/stublog.* 2>/dev/null)
has "child gets no CLAUDECODE from the caller" "CLAUDECODE=unset" "$log"
has "child gets no CLAUDE_CODE_ variables" "CHILD=unset" "$log"
[ "$(tmux show-options -w -t =claude:alpha -v allow-rename)" = off ] && ok "window names are protected from renames" || bad "allow-rename off"
n=$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["sessions"]))' "$XDG_STATE_HOME/claude-sessions/registry.json")
[ "$n" = 2 ] && ok "both conversations are registered" || bad "registry count" "$n"

# list: a running conversation is mapped to its tmux window through its process tree
pid=$(tmux list-panes -t =claude:alpha -F '#{pane_pid}')
cpid=$(pgrep -P "$pid" | head -n 1)
sid=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))["sessions"]; print([k for k,v in d.items() if v["window_name"]=="alpha"][0])' "$XDG_STATE_HOME/claude-sessions/registry.json")
printf '{"pid": %s, "sessionId": "%s", "cwd": "%s", "name": "box · alpha", "status": "idle"}\n' "${cpid:-$pid}" "$sid" "$T/roots/apps/alpha" > "$HOME/.claude/sessions/x.json"
out=$("$CS" list 2>&1); has "list maps a conversation to its window" "claude:alpha +idle +box · alpha" "$out"
out=$("$CS" resume alpha 2>&1); has "resume refuses a running conversation" "still running" "$out"

# a conversation inside another tmux server (TMUX points elsewhere) must not steer claude-sessions to that server
printf '#!/bin/sh\necho "${TMUX:-unset}" >> "%s/tmux-env"\nexec "%s/guard/tmux" "$@"\n' "$T" "$T" > "$T/stub/tmux"; chmod +x "$T/stub/tmux"
TMUX="$T/other-server,1,0" "$CS" list >/dev/null 2>&1
grep -qv '^unset$' "$T/tmux-env" && bad "TMUX of another server is ignored" "$(sort -u "$T/tmux-env")" || ok "TMUX of another server is ignored"
: > "$T/tmux-env"; dflt="$TMUX_DIR/tmux-$(id -u)/default"
TMUX="$dflt,1,0" "$CS" list >/dev/null 2>&1
grep -q "^$dflt,1,0$" "$T/tmux-env" && ok "TMUX of the default server is kept (attach can switch the client)" || bad "default TMUX kept" "$(sort -u "$T/tmux-env")"
rm -f "$T/stub/tmux" "$T/tmux-env"

# adopt moves a window from another session without restarting it
tmux new-session -d -s other -n x "sleep 600"
before=$(tmux list-panes -t =other:x -F '#{pane_pid}')
out=$("$CS" adopt other:x -n moved 2>&1); has "adopt reports the move" "to claude:moved without restarting" "$out"
after=$(tmux list-panes -t =claude:moved -F '#{pane_pid}' 2>/dev/null)
[ -n "$after" ] && [ "$before" = "$after" ] && ok "adopt keeps the same process" || bad "adopt keeps the process" "$before vs $after"
tmux has-session -t =other 2>/dev/null && bad "empty source session is gone" || ok "empty source session is gone"

# restore skips conversations without a transcript
tmux kill-session -t =claude; rm -f "$HOME/.claude/sessions/x.json"
out=$("$CS" restore --dry-run 2>&1); has "restore skips entries with no transcript" "has no transcript" "$out"
mkdir -p "$HOME/.claude/projects/p"; touch "$HOME/.claude/projects/p/$sid.jsonl"
out=$("$CS" restore --dry-run 2>&1); has "restore lists a resumable conversation" "would resume box · alpha" "$out"

# feed is sanitized
out=$("$CS" feed 2>&1); hasnt "feed has no session IDs or paths" "$sid|$T" "$out"

sandbox_assert
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
