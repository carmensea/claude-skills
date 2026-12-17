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
unit="$HOME/.config/systemd/user/claude-sessions.service"
echo '# changed locally' >> "$unit"
cp "$unit" "$T/changed-unit"
check "install replaces changed unit" "$R" install
check "install backs up changed unit" cmp -s "$T/changed-unit" "$unit".bak-*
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
check "dry restore previews launch" contains "$out" "Would restore: alpha"
check "dry restore skips paused" contains "$out" "Paused: beta"
check "dry restore reports missing directory" contains "$out" "Missing directory:"
check "dry restore leaves processes untouched" absent "$T/launched"
out=$(flock "${config%/*}/reboosta.lock" "$R" restore 2>&1)
check "held lock makes restore quiet" test -z "$out"
out=$(flock "${config%/*}/reboosta.lock" "$R" restore --dry-run 2>&1)
check "held lock makes dry restore quiet" test -z "$out"

# Keep non-tmux checks runnable under sandboxes that deny socket creation.
if tmux new-session -d -s plain -c "$project" sleep 120 2>"$T/tmux-error"; then
    before=$(tmux list-panes -t =plain -F '#{pane_pid}')
    out=$("$R" restore 2>&1)
    check "restore launches missing session" contains "$out" "Restoring: alpha"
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
    out=$("$HOME/bin/restore-claude-sessions" 2>&1)
    check "installed restore script detects healthy Claude" contains "$out" "Healthy: alpha"
    out=$("$R" status)
    check "status shows healthy" matches "$out" '^alpha +healthy .*12345678$'
    check "status shows paused" matches "$out" '^beta +paused '
    check "status shows missing" matches "$out" '^gone +missing '
    check "status shows no-claude" matches "$out" '^plain +no-claude '
    printf '{"pid":%s,"sessionId":"%s","cwd":"%s","name":"different"}\n' "$before" "$id5" "$project" > "$metadata/plain.json"
    "$R" remove plain
    check "discover from tmux session name" "$R" add plain
    check "tmux discovery picked the pane's metadata" grep -Fxq "plain|$project|$id5" "$config"
    "$R" remove alpha
    out=$("$R" doctor)
    check "unregistered running session is reported" contains "$out" "consider reboosta add alpha"
    check "remove keeps running session" tmux has-session -t =alpha
elif grep -qiE 'operation not permitted|permission denied' "$T/tmux-error"; then
    echo "skip: tmux socket creation blocked by sandbox"
else
    check "private tmux server starts" false
    cat "$T/tmux-error"
fi

sandbox_assert
echo "== $pass passed, $fail failed"
[[ $fail = 0 ]]
