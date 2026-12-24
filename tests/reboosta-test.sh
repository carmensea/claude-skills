#!/usr/bin/env bash
# Offline tests using the private tmux server and fake service-manager clients.
set -u
. "$(dirname "$0")/lib/isolate.sh"
for tool in tmux flock; do
    command -v "$tool" >/dev/null || { echo "skip: $tool is not installed"; exit 0; }
done

R="$SRC/bin/reboosta"
config="$HOME/.config/claude-sessions/sessions.tsv"
project="$HOME/project space"
metadata="$HOME/.claude/sessions"
transcripts="$HOME/.claude/projects/test"
id1=12345678-1111-2222-3333-444444444444
id2=22345678-1111-2222-3333-444444444444
id3=32345678-1111-2222-3333-444444444444
id4=42345678-1111-2222-3333-444444444444
id5=52345678-1111-2222-3333-444444444444
mkdir -p "$project" "$metadata" "$transcripts" "$HOME/cities/example" "$T/fake-process"
touch "$transcripts/$id1.jsonl" "$transcripts/$id2.jsonl"
cd "$project" || exit 1
export TEST_ROOT="$T"

# A process named claude lets tmux report the real pane command. Link bash, not sleep: uutils
# coreutils is one multicall binary that refuses to run under an unknown name.
ln -s "$(command -v bash)" "$T/fake-process/claude"
cat > "$HOME/.local/bin/claude" <<'STUB'
#!/usr/bin/env bash
case ${1:-} in
    agents)
        if [[ ${2:-} = --hold ]]; then
            exec "$TEST_ROOT/fake-process/claude" -c 'read -r -t 120 _ || true'
        fi
        if [[ -f $TEST_ROOT/agents-delay ]]; then sleep 0.2; fi
        [[ -f $TEST_ROOT/agents ]] || exit 1
        cat "$TEST_ROOT/agents"
        if [[ -f $TEST_ROOT/agents-on-recheck ]]; then
            mv "$TEST_ROOT/agents-on-recheck" "$TEST_ROOT/agents"
        fi
        exit ;;
    --version) echo "2.1.353"; exit ;;
    --bg|respawn)
        { pwd; printf '%s\n' "$@"; } > "$TEST_ROOT/launched-bg"
        echo launch >> "$TEST_ROOT/bg-attempts"
        if [[ -f $TEST_ROOT/agents-after-launch ]]; then
            cp "$TEST_ROOT/agents-after-launch" "$TEST_ROOT/agents"
        fi
        if [[ -f $TEST_ROOT/bg-delay ]]; then
            for _ in $(seq 50); do
                sleep 0.1
                [[ -f $TEST_ROOT/bg-release ]] && break
            done
            touch "$TEST_ROOT/bg-finished"
        fi
        exit ;;
esac
{
    pwd
    printf '%s\n' "$@"
} > "$TEST_ROOT/launched"
exec "$TEST_ROOT/fake-process/claude" -c 'read -r -t 120 _ || true'
STUB
cat > "$T/stub/systemctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_ROOT/systemctl"
printf '%s\n' "$XDG_RUNTIME_DIR" "$DBUS_SESSION_BUS_ADDRESS" > "$TEST_ROOT/bus"
case "$2" in
    is-enabled) [[ ${3:-} = --quiet ]] || echo enabled ;;
    is-active) [[ ${3:-} = --quiet ]] || echo active ;;
esac
STUB
cat > "$T/stub/loginctl" <<'STUB'
#!/usr/bin/env bash
if [[ -e "$TEST_ROOT/linger-off" ]]; then echo Linger=no; else echo Linger=yes; fi
STUB
cat > "$T/stub/journalctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*"
STUB
chmod +x "$HOME/.local/bin/claude" "$T/stub/"{systemctl,loginctl,journalctl}

pass=0 fail=0
check() {
    local label=$1
    shift
    if "$@"; then
        echo "ok   $label"; pass=$((pass + 1))
    else
        echo "FAIL $label"; fail=$((fail + 1))
    fi
}
contains() { [[ $1 = *"$2"* ]]; }
matches() { grep -Eq -- "$2" <<<"$1"; }
absent() { [[ ! -e $1 ]]; }
rejects() { ! "$R" "$@" > "$T/rejected" 2>&1; }
dormant_agent() {
    printf '{"sessionId":"%s","cwd":"%s","name":"native","kind":"background","state":"blocked"%s}' \
        "$1" "$2" "$3"
}
metadata_entry() {
    printf '{"pid":%s,"sessionId":"%s","cwd":"%s","name":"%s"}\n' "$$" "$2" "$project" "$3" > "$metadata/$1.json"
}

touch "$T/linger-off"
out=$("$R" install --dry-run)
check "install dry-run reports systemd actions" contains "$out" "enable --now claude-watchdog.timer"
check "install dry-run prints the admin linger command" contains "$out" "sudo loginctl enable-linger"
check "install dry-run leaves the registry untouched" absent "$config"
check "install dry-run does not invoke systemctl" absent "$T/systemctl"
rm "$T/linger-off"
check "add explicit ID" "$R" add alpha "$id1"
check "explicit ID uses the project directory" grep -Fxq "alpha|$project|$id1" "$config"
metadata_entry beta "$id2" beta
metadata_entry another "$id3" beta
check "ambiguous discovery fails" rejects add beta
check "ambiguity lists the first candidate" grep -Fq "$id2" "$T/rejected"
check "ambiguity lists the second candidate" grep -Fq "$id3" "$T/rejected"
rm "$metadata/another.json"
check "discover live session by name" "$R" add beta --from-running
check "registry backup retains previous version" grep -Fxq "alpha|$project|$id1" "$config.bak"
check "registry backup excludes new row" bash -c '! grep -q "^beta|" "$1"' bash "$config.bak"
check "reject invalid name" rejects add 'bad/name' "$id3"
check "reject special path component" rejects add .. "$id3"
check "reject invalid ID" rejects add gamma invalid
check "reject duplicate name" rejects add alpha "$id3"
check "reject duplicate ID" rejects add gamma "$id1"
check "reject Gas City name" rejects add dog-3 "$id3"
(cd "$HOME/cities/example" && ! "$R" add city "$id3" >/dev/null 2>&1)
check "reject Gas City directory" test "$?" = 0
out=$("$R" add dog-3 "$id3" --force-gascity 2>&1)
check "forced Gas City add warns" contains "$out" "Warning: forcing Gas City"
check "missing transcript warns" contains "$out" "Warning: no transcript"
out=$("$R" restore dog-3 --dry-run 2>&1)
check "restore skips forced Gas City row" contains "$out" "skipping Gas City registration dog-3"
check "pause creates marker" "$R" pause dog-3
check "remove unregisters" "$R" remove dog-3
check "remove clears marker" absent "${config%/*}/paused/dog-3"
check "remove deletes registry row" bash -c '! grep -q "^dog-3|" "$1"' bash "$config"
check "pause beta" "$R" pause beta
check "resume beta clears marker" "$R" resume beta
check "beta marker gone" absent "${config%/*}/paused/beta"
"$R" pause beta || exit 1

out=$("$R" doctor 2>&1)
check "doctor returns failure before install" rejects doctor
check "doctor reports missing unit" contains "$out" "FAIL claude-sessions.service"
cp "$config" "$T/registry-before-install"
check "install succeeds" "$R" install
check "install preserves existing registry" cmp -s "$config" "$T/registry-before-install"
helper="$HOME/bin/reboosta-agents.py"
check "installed helper matches shipped copy" cmp -s "$helper" "$SRC/skills/own/reboosta/scripts/agents.py"
echo '# locally changed helper' >> "$helper"
cp "$helper" "$T/changed-helper"
unit="$HOME/.config/systemd/user/claude-sessions.service"
echo '# changed locally' >> "$unit"
cp "$unit" "$T/changed-unit"
check "install replaces changed unit" "$R" install
check "install backs up changed unit" cmp -s "$T/changed-unit" "$unit".bak-*
check "install backs up changed helper" cmp -s "$T/changed-helper" "$helper".bak-*
check "install replaces changed helper" cmp -s "$helper" "$SRC/skills/own/reboosta/scripts/agents.py"
check "install is idempotent" "$R" install
set -- "$unit".bak-*
check "identical installation creates no backup" test "$#" = 1
check "doctor reports OK after install" "$R" doctor
printf 'invalid|row\n' >> "$config"
check "doctor rejects malformed registry" rejects doctor
check "doctor identifies malformed row" grep -Fq 'FAIL invalid registry row' "$T/rejected"
cp "$T/registry-before-install" "$config"
out=$("$R" logs 4)
check "logs request uses both services and requested count" contains "$out" '--user -u claude-sessions.service -u claude-watchdog.service -n 4'
ln -s "$R" "$HOME/.local/bin/reboosta"
out=$(unset XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS; "$HOME/.local/bin/reboosta" status)
check "status reports unit states" matches "$out" '^claude-watchdog.timer +enabled +active'
check "sets missing runtime dir" grep -Fxq "/run/user/$(id -u)" "$T/bus"
check "sets missing bus address" grep -Fxq "unix:path=/run/user/$(id -u)/bus" "$T/bus"
out=$("$R" reboot)
check "reboot prints the admin command" contains "$out" "sudo reboot"
check "reboot prints busy agent checklist" contains "$out" "busy agents"
check "reboot only reads systemd state" test "$(tail -n 4 "$T/systemctl")" = "$(printf '%s\n' \
    '--user is-enabled claude-watchdog.timer' '--user is-active claude-watchdog.timer' \
    '--user is-enabled claude-sessions.service' '--user is-active claude-sessions.service')"

printf 'gone|%s/missing|%s\nplain|%s|%s\n' "$HOME" "$id3" "$project" "$id4" >> "$config"
out=$("$R" restore --dry-run 2>&1)
if [[ $out = *"health is unknown"* ]]; then
    check "dry restore warns when tmux is unreadable" contains "$out" "Warning: alpha health is unknown"
else
    check "dry restore previews launch" contains "$out" "Would restore: alpha"
fi
check "dry restore skips paused" contains "$out" "Paused: beta"
check "dry restore reports missing directory" contains "$out" "Missing directory:"
check "dry restore leaves processes untouched" absent "$T/launched"
out=$(flock "${config%/*}/reboosta.lock" "$R" restore 2>&1)
check "held lock makes restore quiet" test -z "$out"
out=$(flock "${config%/*}/reboosta.lock" "$R" restore --dry-run 2>&1)
check "dry restore reads the registry while the lock is held" contains "$out" "Paused: beta"

# Keep non-tmux checks runnable under sandboxes that deny socket creation.
if tmux new-session -d -s plain -c "$project" sleep 120 2>"$T/tmux-error"; then
    before=$(tmux list-panes -t =plain -F '#{pane_pid}')
    printf 'invalid JSON\n' > "$T/agents"
    out=$("$R" restore 2>&1)
    check "restore launches missing legacy session despite invalid agents JSON" contains "$out" "Restoring: alpha"
    check "restore skips paused session" contains "$out" "Paused: beta"
    check "restore reports missing directory" contains "$out" "Missing directory:"
    check "restore warns about a tmux session without Claude" contains "$out" "Warning: plain exists but Claude is not running"
    check "no-Claude pane keeps its process" test "$(tmux list-panes -t =plain -F '#{pane_pid}')" = "$before"
    for _ in $(seq 20); do
        [[ -f $T/launched && $(tmux list-panes -t =alpha -F '#{pane_current_command}') = claude ]] && break
        sleep 0.1
    done
    printf '%s\n' "$project" --resume "$id1" --remote-control alpha > "$T/expected"
    check "restored Claude uses the directory, ID and Remote Control name" cmp -s "$T/expected" "$T/launched"
    alpha_pid=$(tmux list-panes -t =alpha -F '#{pane_pid}')
    tmux new-session -d -s dashboard -c "$project" "$HOME/.local/bin/claude" agents --hold
    printf 'dashboard|%s|%s\n' "$project" "$id3" >> "$config"
    for _ in $(seq 20); do
        [[ $(tmux list-panes -t =dashboard -F '#{pane_current_command}') = claude ]] && break
        sleep 0.1
    done
    dashboard_pid=$(tmux list-panes -t =dashboard -F '#{pane_pid}')
    echo '[]' > "$T/agents"
    out=$("$R" restore dashboard 2>&1)
    check "dashboard without an agents element warns" contains "$out" "no conversation"
    check "dashboard pane keeps its process" test "$(tmux list-panes -t =dashboard -F '#{pane_pid}')" = "$dashboard_pid"
    check "dashboard never launched a conversation" cmp -s "$T/expected" "$T/launched"
    "$R" remove dashboard
    printf -v alpha_agent '{"pid":%s,"sessionId":"%s","cwd":"%s","name":"alpha","kind":"interactive","status":"idle"}' \
        "$alpha_pid" "$id1" "$project"
    printf '[%s]\n' "$alpha_agent" > "$T/agents"
    printf 'duplicate|%s|%s|bg\n' "$project" "$id1" >> "$config"
    "$R" restore duplicate
    check "existing tmux conversation blocks background launch" absent "$T/launched-bg"
    "$R" remove duplicate
    out=$("$HOME/bin/restore-claude-sessions" 2>&1)
    check "installed restore script detects healthy Claude" contains "$out" "Healthy: alpha"
    printf '[%s,%s]\n' "$alpha_agent" \
        "$(dormant_agent "$id2" "$project" ',"id":"22345678"')" > "$T/agents"
    printf 'native|%s|%s|bg\n' "$project" "$id2" >> "$config"
    out=$("$R" status)
    check "status shows interactive healthy alongside dormant background" matches "$out" '^alpha +healthy .*12345678 +tmux +running +ok +unknown$'
    check "status shows dormant background missing" matches "$out" '^native +missing .* bg +missing +none'
    "$R" remove native
    printf '[%s]\n' "$alpha_agent" > "$T/agents"
    check "status shows paused" matches "$out" '^beta +paused '
    check "status shows missing" matches "$out" '^gone +missing '
    check "status shows no-claude" matches "$out" '^plain +no-claude '
    printf '{"pid":%s,"sessionId":"%s","cwd":"%s","name":"different"}\n' "$before" "$id5" "$project" > "$metadata/plain.json"
    cp "$T/agents" "$T/alpha-agent"
    printf '[{"pid":%s,"sessionId":"%s","cwd":"%s","name":"different","kind":"interactive","status":"idle"}]\n' \
        "$before" "$id5" "$project" > "$T/agents"
    "$R" remove plain
    check "discover from tmux session name" "$R" add plain
    check "tmux discovery picked the pane's metadata" grep -Fxq "plain|$project|$id5|tmux" "$config"
    cp "$T/alpha-agent" "$T/agents"
    "$R" remove alpha
    out=$("$R" doctor)
    check "unregistered dashboard is ignored" bash -c '[[ $1 != *"add dashboard"* ]]' bash "$out"
    check "unregistered running session is reported" contains "$out" "consider reboosta add alpha"
    check "remove keeps running session" tmux has-session -t =alpha
elif grep -qiE 'operation not permitted|permission denied' "$T/tmux-error"; then
    echo "skip: tmux socket creation blocked by sandbox"
else
    check "private tmux server starts" false
    cat "$T/tmux-error"
fi

# Native background scenarios run even if tmux sockets are unavailable.
base=${config%/*}
printf 'legacy|%s|%s\n' "$project" "$id2" > "$config"
agent() {
    printf '{"pid":%s,"sessionId":"%s","cwd":"%s","name":"%s","kind":"%s","status":"%s","state":"done","waitingFor":"permission prompt"}' \
        "$$" "$1" "$2" "$3" "$4" "$5"
}
fixture() { printf '[%s]\n' "$*" > "$T/agents"; }
fixture "$(agent "$id3" "$project" foreground interactive idle)"
check "discover interactive mode from agents" "$R" add foreground --from-running
check "interactive mode recorded" grep -Fxq "foreground|$project|$id3|tmux" "$config"
native=$(agent "$id1" "$project" native background idle)
fixture "$native,$native"
check "ambiguous agents discovery refused" rejects add native --from-running
fixture "$(agent "$id1" "$HOME/cities/example" native background idle)"
check "Gas City cwd excluded" rejects add native --from-running
fixture "$(agent "$id1" "$project" mayor background idle)"
check "Gas City agent name excluded" rejects add mayor --from-running
fixture "$(agent "$id1" "$project/.gc/crew" native background idle)"
check "Gas City .gc cwd excluded" rejects add native --from-running
fixture "$native"
check "discover background mode from agents" "$R" add native --from-running
check "background mode recorded" grep -Fxq "native|$project|$id1|bg" "$config"
check "legacy row preserved" grep -Fxq "legacy|$project|$id2" "$config"
printf '%s\n' '{"type":"user","uuid":"user-entry"}' \
    '{"type":"assistant","uuid":"assistant-entry","message":{"model":"example"}}' \
    '{"type":"assistant","uuid":"synthetic-entry","message":{"model":"<synthetic>"}}' \
    '{"type":"system","subtype":"bridge_status","content":"/remote-control is active","timestamp":"2026-01-01T00:00:00Z"}' > "$transcripts/$id1.jsonl"
out=$("$R" status)
check "done and idle is healthy" matches "$out" '^native +healthy .* bg +running +ok +unknown'
check "Remote Control evidence is historical" contains "$out" 'unknown (last reported active 2026-01-01T00:00:00Z)'
for state in busy waiting; do
    fixture "$(agent "$id1" "$project" native background "$state")"
    out=$("$R" status)
    check "$state reported with healthy axes" matches "$out" "^native +$state .* bg +running +ok"
    "$R" restore native
    check "$state leaves background alone" absent "$T/launched-bg"
done
for bad in invalid "" '{}'; do
    printf '%s' "$bad" > "$T/agents"
    out=$("$R" restore native)
    check "unusable discovery leaves restore alone" contains "$out" "discovery unknown"
    check "unusable discovery never launches" absent "$T/launched-bg"
done
fixture
touch "$T/agents-delay"
out=$(REBOOSTA_AGENTS_TIMEOUT=0.05 "$R" restore native)
check "timed-out discovery is unknown" contains "$out" "discovery unknown"
check "timed-out discovery never launches" absent "$T/launched-bg"
rm "$T/agents-delay"
without_pid=$(dormant_agent "$id1" "$project" ',"status":"idle"')
for bad in "${without_pid/background/interactive}" \
    "$(dormant_agent "$id1" "$project" ',"pid":0,"status":"idle"')" \
    "$(dormant_agent "$id1" "$project" ',"pid":"x","status":"idle"')"; do
    fixture "$bad"
    out=$("$R" restore native)
    check "invalid agent PID makes discovery unknown" contains "$out" "discovery unknown"
    check "invalid agent PID never launches" absent "$T/launched-bg"
done
dormant=$(dormant_agent "$id1" "$project" ',"id":"64e9c9a0"')
fixture "$(agent "$id3" "$project" foreground interactive idle),$dormant"
out=$("$R" doctor)
check "doctor accepts a live interactive and dormant background mix" contains "$out" "OK   agents discovery"
out=$("$R" status)
check "dormant background is missing with readable discovery" matches "$out" '^native +missing .* bg +missing +none'
out=$("$R" restore native --dry-run)
check "dormant dry run previews recovery" contains "$out" "Would restore: native"
check "dormant dry run never launches" absent "$T/launched-bg"
check "dormant dry run leaves state untouched" absent "$base/state/native.json"
cp "$config" "$T/before-respawn"
# Make the dormant entry appear only on the final discovery recheck.
mv "$T/agents" "$T/agents-on-recheck"
fixture
"$R" restore native
printf '%s\n' "$project" respawn 64e9c9a0 > "$T/expected-respawn"
check "dormant restore respawns with exact directory and args" cmp -s "$T/expected-respawn" "$T/launched-bg"
check "respawn records pending state" grep -Fq '"pending"' "$base/state/native.json"
"$R" restore native
check "pending prevents a second respawn" test "$(wc -l < "$T/bg-attempts" | tr -d ' ')" = 1
fixture "$native"
"$R" restore native
check "respawn verification clears pending state" python3 -I -c \
    'import json, sys; assert "pending" not in json.load(open(sys.argv[1]))' "$base/state/native.json"
check "respawn verification preserves the registry" cmp -s "$config" "$T/before-respawn"
"$R" resume native
rm -f "$T/launched-bg" "$T/bg-attempts"
# Under a systemd service the launch must get its own scope, or it dies with the service.
mkdir -p "$T/scope-bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$TEST_ROOT/scope-args"\nwhile [[ $1 = --* ]]; do shift; done\nexec "$@"\n' > "$T/scope-bin/systemd-run"
chmod +x "$T/scope-bin/systemd-run"
fixture "$dormant"
INVOCATION_ID=test PATH="$T/scope-bin:$PATH" "$R" restore native
check "restore under systemd uses its own scope" bash -c '[[ $(head -4 "$1" | tr "\n" " ") = "--user --scope --quiet --collect " ]]' bash "$T/scope-args"
check "scoped restore still respawns" cmp -s "$T/expected-respawn" "$T/launched-bg"
"$R" resume native
rm -f "$T/launched-bg" "$T/bg-attempts"

printf '%s\n' "$project" --bg --resume "$id1" --remote-control native > "$T/expected-bg"
for fallback in \
    "$(dormant_agent "$id2" "$project" ',"id":"64e9c9a0"')" \
    "$(dormant_agent "$id1" "$project" '')" \
    "$(dormant_agent "$id1" "$project" ',"pid":null,"id":"64E9C9A0"')" \
    "$(dormant_agent "$id1" "$HOME/cities/example" ',"id":"64e9c9a0"')"; do
    fixture "$fallback"
    "$R" restore native
    check "ineligible dormant entry falls back to resume ($fallback)" cmp -s "$T/expected-bg" "$T/launched-bg"
    "$R" resume native
    rm -f "$T/launched-bg" "$T/bg-attempts"
done
fixture
check "restore rejects force without a name" rejects restore --force
check "restore explains force usage on stderr" grep -Fq 'Restore --force requires a registration name' "$T/rejected"
check "restore rejects an invalid name" rejects restore bad/name
check "restore explains the invalid argument" grep -Fq 'Invalid or unexpected restore argument: bad/name' "$T/rejected"
out=$("$HOME/bin/restore-claude-sessions" --dry-run)
check "installed background dry run previews launch" contains "$out" "Would restore: native"
check "background dry run leaves state untouched" absent "$base/state/native.json"
check "background dry run never launches" absent "$T/launched-bg"
out=$("$HOME/bin/restore-claude-sessions")
check "installed restore with no arguments reports the launch" contains "$out" "Restoring: native"
check "installed restore launches with exact directory and args" cmp -s "$T/expected-bg" "$T/launched-bg"
"$R" resume native
rm -f "$T/launched-bg" "$T/bg-attempts"
touch "$T/bg-delay"
REBOOSTA_BG_LAUNCH_TIMEOUT=0.2 "$R" restore > "$T/slow-restore" 2>&1
check "CLI restore with no arguments reports the launch" grep -Fq 'Restoring: native' "$T/slow-restore"
check "CLI restore bounds the launch wait" grep -Fq 'launch still running, leaving it' "$T/slow-restore"
check "slow launch uses exact directory and args" cmp -s "$T/expected-bg" "$T/launched-bg"
check "slow launch outlives restore" absent "$T/bg-finished"
check "slow launch does not hold the restore lock" flock -n "$base/reboosta.lock" bash -c ':'
touch "$T/bg-release"
for _ in $(seq 30); do
    [[ -f $T/bg-finished ]] && break
    sleep 0.1
done
check "slow launch finishes on its own" test -f "$T/bg-finished"
rm "$T/bg-delay"
"$R" restore native
check "pending prevents another background launch" test "$(wc -l < "$T/bg-attempts" | tr -d ' ')" = 1
cp "$config" "$T/before-bg"
fixture "$native"
"$R" restore native
check "matching ID verifies without a registry write" cmp -s "$config" "$T/before-bg"
"$R" resume native
fixture
"$R" restore native
fixture "$(agent "$id4" "$project" native background idle)"
derived=$(printf '{"type":"derived-from","v":1,"sessionId":"%s","sessions":[{"type":"claude_code_session","id":"%s","via":"fork"}]}' "$id4" "$id1")
printf '%s\n' '{"type":"user","uuid":"user-entry"}' > "$transcripts/$id4.jsonl"
out=$("$R" restore native)
check "missing derived-from warns" contains "$out" "lineage verification failed"
check "missing derived-from leaves the registry alone" cmp -s "$config" "$T/before-bg"
printf '%s\n' "$derived" >> "$transcripts/$id4.jsonl"
out=$("$R" restore native)
check "missing copied UUID warns" contains "$out" "1 of 2 uuids present"
check "missing UUID leaves the registry alone" cmp -s "$config" "$T/before-bg"
printf '%s\n' '{"type":"assistant","uuid":"assistant-entry"}' >> "$transcripts/$id4.jsonl"
# Simulate a row removed after restore read it, before verified ID replacement.
grep -v '^native|' "$config" > "$T/without-native"
cp "$T/without-native" "$config"
cp "$config.bak" "$T/before-missing-backup"
cp "$base/history/native.log" "$T/before-missing-history"
cp "$base/state/native.json" "$T/before-missing-state"
out=$(python3 -I "$helper" restore-bg "$HOME/.local/bin/claude" native "$project" "$id1" no 2>&1)
check "removed row warns during verified ID replacement" contains "$out" "registry row no longer exists for native"
check "removed row produces no traceback" bash -c '[[ $1 != *Traceback* ]]' bash "$out"
check "removed row leaves registry untouched" cmp -s "$config" "$T/without-native"
check "removed row leaves backup untouched" cmp -s "$config.bak" "$T/before-missing-backup"
check "removed row leaves history untouched" cmp -s "$base/history/native.log" "$T/before-missing-history"
check "removed row leaves pending state untouched" cmp -s "$base/state/native.json" "$T/before-missing-state"
cp "$T/before-bg" "$config"
"$R" restore native
check "verified replacement ID is registered" grep -Fxq "native|$project|$id4|bg" "$config"
check "replacement backup has the old row" cmp -s "$config.bak" "$T/before-bg"
out=$("$R" history native)
check "history records a recovered ID" contains "$out" $'recovered-new-id\t'"$id1"$'\t'"$id4"

# Age each attempt without waiting for the watchdog's real backoff.
"$R" resume native
fixture
rm "$T/bg-attempts"
for _ in 1 2 3; do
    "$R" restore native
    python3 -I -c '
import json, sys
p = sys.argv[1]
with open(p) as f:
    state = json.load(f)
state["pending"]["launched"] -= 901
state["attempts"] = [t - 901 for t in state["attempts"]]
with open(p, "w") as f:
    json.dump(state, f)
' "$base/state/native.json"
done
"$R" restore native
out=$("$R" status)
check "three attempts give up" matches "$out" '^native +gave-up '
check "fourth launch refused" test "$(wc -l < "$T/bg-attempts" | tr -d ' ')" = 3
"$R" resume native
check "resume clears attempt state" absent "$base/state/native.json"
"$R" restore native
"$R" restore native --force
check "force retries a pending registration" test "$(wc -l < "$T/bg-attempts" | tr -d ' ')" = 5

"$R" remove native
"$R" add native "$id1"
replacement=$(agent "$id4" "$project" native background idle)
fixture "$replacement"
cp "$config" "$T/before-migrate"
cp "$config.bak" "$T/before-migrate-backup"
cp "$base/history/native.log" "$T/before-migrate-history"
out=$("$R" migrate native --to bg --dry-run)
check "migration previews verified lineage" contains "$out" "derived-from yes (2 of 2 uuids present)"
check "migration dry run leaves registry untouched" cmp -s "$config" "$T/before-migrate"
check "migration dry run leaves backup untouched" cmp -s "$config.bak" "$T/before-migrate-backup"
check "migration dry run leaves history untouched" cmp -s "$base/history/native.log" "$T/before-migrate-history"
fixture "$replacement,$replacement"
check "migration rejects ambiguous candidates" rejects migrate native --to bg
fixture "$(agent "$id4" "$HOME" native background idle)"
check "migration rejects cwd mismatch" rejects migrate native --to bg
fixture "$(agent "$id5" "$project" native background idle)"
check "migration rejects failed lineage" rejects migrate native --to bg
fixture "$replacement"
"$R" pause native
check "migration rejects paused apply" rejects migrate native --to bg
"$R" resume native
check "apply background migration" "$R" migrate native --to bg
check "migration updates mode and ID" grep -Fxq "native|$project|$id4|bg" "$config"
check "migration appends history" grep -Fq $'\tmigrate\t' "$base/history/native.log"
check "rollback requires a transcript" rejects migrate native --to tmux --id "$id5"
check "apply tmux rollback" "$R" migrate native --to tmux --id "$id1"
check "rollback restores mode and chosen ID" grep -Fxq "native|$project|$id1|tmux" "$config"
check "rollback appends history" grep -Fq $'\trollback\t' "$base/history/native.log"

no_process_control() {
    ! grep -En '(^|[^[:alnum:]_])(kill|pkill|send-keys)([^[:alnum:]_]|$)|tmux[[:space:]]+kill-|claude[[:space:]]+stop' \
        "$R" "$SRC"/skills/own/reboosta/scripts/*
}
check "Reboosta sources contain no process-control calls" no_process_control

sandbox_assert
echo "== $pass passed, $fail failed"
[[ $fail = 0 ]]
