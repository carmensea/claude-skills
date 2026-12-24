#!/usr/bin/env python3
"""Discovery and persistent state for Reboosta."""

from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

HOME = Path.home()
BASE = HOME / ".config/claude-sessions"
CONFIG = BASE / "sessions.tsv"
UUID = re.compile(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", re.I)
BACKOFF = (60, 300, 900)
GAS = re.compile(r"pool worker|gas city|mayor|(?<![\w])dog-[0-9]", re.I)


def gas(name, cwd):
    for path in (Path(cwd), Path(cwd).resolve()):
        roots = (HOME / "cities", HOME.resolve() / "cities")
        if ".gc" in path.parts or any(path == root or root in path.parents for root in roots):
            return True
    return bool(GAS.search(name))


def discover(claude, dormant=None):
    try:
        timeout = float(os.environ.get("REBOOSTA_AGENTS_TIMEOUT", "20"))
        query = subprocess.Popen([claude, "agents", "--json"], stdin=subprocess.DEVNULL,
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        try:
            output, _ = query.communicate(timeout=timeout)
        finally:
            # Bound the read while leaving the short-lived discovery command alone.
            query.stdout.close()
        if query.returncode:
            return None
        entries = json.loads(output)
        if not isinstance(entries, list) or any(not isinstance(entry, dict) for entry in entries):
            return None
        live, stopped = [], []
        for entry in entries:
            pid = entry.get("pid")
            is_dormant = entry.get("kind") == "background" and pid is None
            if ((not is_dormant and (type(pid) is not int or pid <= 1))
                    or any(not isinstance(entry.get(field), str)
                           for field in ("cwd", "kind", "sessionId"))
                    or ((not is_dormant or "status" in entry)
                        and not isinstance(entry.get("status"), str))
                    or entry.get("name") is not None and not isinstance(entry["name"], str)
                    or not UUID.fullmatch(entry["sessionId"])
                    or not Path(entry["cwd"]).is_absolute()
                    or entry["kind"] not in ("interactive", "background")):
                return None
            if not gas(entry.get("name") or "", entry["cwd"]):
                (stopped if is_dormant else live).append(entry)
        if dormant is not None:
            dormant.extend(stopped)
        return live
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def panes():
    try:
        result = subprocess.run(["tmux", "list-panes", "-a", "-F",
                                 "#{pane_pid}\t#{session_name}\t#{pane_current_command}"],
                                capture_output=True, text=True)
    except OSError:
        return None
    if result.returncode:
        if "no server running" in result.stderr or "No such file or directory" in result.stderr:
            return []
        return None
    return [(int(pid), name, command) for pid, name, command in
            (line.split("\t", 2) for line in result.stdout.splitlines()) if pid.isdecimal()]


def tmux_sessions(pid, listing):
    while pid > 1:
        if any(pane == pid for pane, _, _ in listing):
            return {name for pane, name, _ in listing if pane == pid}
        try:
            pid = int(Path("/proc/{}/stat".format(pid)).read_text().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return set()


def same_project(entry, name, cwd):
    return entry.get("name") == name and Path(entry["cwd"]).resolve() == Path(cwd).resolve()


def find(name, entries, listing, cwd=None):
    matches = [entry for entry in entries if entry.get("name") == name
               or name.replace(".", "_") in tmux_sessions(entry["pid"], listing or [])
               or (cwd is not None and Path(entry["cwd"]).resolve() == Path(cwd).resolve())]
    if len(matches) != 1:
        print(("Ambiguous live sessions" if matches else "No live Claude session matches") + " " + name,
              file=sys.stderr)
        for entry in matches:
            print("  {sessionId}  {cwd}".format(**entry), file=sys.stderr)
        return 1
    entry = matches[0]
    for field in (entry["sessionId"], entry["cwd"], entry.get("name") or "",
                  "bg" if entry["kind"] == "background" else "tmux"):
        sys.stdout.buffer.write(os.fsencode(field) + b"\0")
    return 0


def transcripts(session_id):
    for path in sorted((HOME / ".claude/projects").glob("*/" + session_id + ".jsonl")):
        try:
            with path.open() as source:
                records = []
                for line in source:
                    try:
                        record = json.loads(line)
                    except ValueError:
                        continue
                    if isinstance(record, dict):
                        records.append(record)
            yield records
        except (OSError, UnicodeError):
            continue


def uuids(records):
    return {record["uuid"] for record in records
            if record.get("type") in ("user", "assistant") and isinstance(record.get("uuid"), str)
            and not (record["type"] == "assistant"
                     and isinstance(record.get("message"), dict)
                     and record["message"].get("model") == "<synthetic>")}


def verify_lineage(old, new):
    old_records = list(transcripts(old))
    expected = set().union(*(uuids(records) for records in old_records))
    derived = False
    present = 0
    for records in transcripts(new):
        found = any(record.get("type") == "derived-from"
                    and record.get("sessionId") == new
                    and isinstance(record.get("sessions"), list)
                    and any(isinstance(parent, dict) and parent.get("id") == old
                            and parent.get("type") == "claude_code_session"
                            for parent in record["sessions"]) for record in records)
        count = len(expected & uuids(records))
        if (found, count) > (derived, present):
            derived, present = found, count
    print("derived-from {} ({} of {} uuids present)".format("yes" if derived else "no", present, len(expected)))
    return bool(old_records) and derived and present == len(expected)


def remote(session_id):
    events = [record for records in transcripts(session_id) for record in records
              if record.get("type") == "system" and record.get("subtype") == "bridge_status"
              and isinstance(record.get("timestamp"), str)]
    latest = max(events, key=lambda record: record["timestamp"], default={})
    if str(latest.get("content", "")).startswith("/remote-control is active"):
        return "unknown (last reported active {})".format(latest["timestamp"])
    return "unknown"


def state_path(name):
    return BASE / "state" / (name + ".json")


def load_state(name):
    try:
        return json.loads(state_path(name).read_text())
    except FileNotFoundError:
        return {}


def atomic(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temporary = Path(temp.name)
        try:
            temp.write(data)
            temp.flush()
            os.fsync(temp.fileno())
            os.replace(temporary, path)
        finally:
            if temporary.exists():
                temporary.unlink()


def save_registry(data):
    if CONFIG.exists():
        atomic(CONFIG.with_suffix(".tsv.bak"), CONFIG.read_bytes())
    atomic(CONFIG, data)


def history(name, event, old, new, detail):
    return "\t".join((datetime.now(timezone.utc).isoformat(timespec="seconds"),
                      event, old, new, detail))


def append_history(name, line):
    path = BASE / "history" / (name + ".log")
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a") as log:
        log.write(line + "\n")


def replace_row(name, row, event, old, new, detail, dry=False):
    try:
        content = CONFIG.read_bytes().split(b"\n")
    except FileNotFoundError:
        content = []
    prefix = os.fsencode(name + "|")
    index = next((i for i, value in enumerate(content) if value.startswith(prefix)), None)
    if index is None:
        print("Warning: registry row no longer exists for " + name, file=sys.stderr)
        return False
    line = history(name, event, old, new, detail)
    if event != "recovered-new-id":
        print("Current: " + os.fsdecode(content[index]))
        print("New: " + row)
        print("History: " + line)
    if not dry:
        content[index] = os.fsencode(row)
        save_registry(b"\n".join(content))
        append_history(name, line)
    return True


def health(name, cwd, session_id, mode, entries, listing):
    target = name.replace(".", "_")
    matching = []
    process = "unknown"
    if entries is not None and not gas(name, cwd):
        if mode == "bg":
            matching = [entry for entry in entries
                        if entry["sessionId"] == session_id or same_project(entry, name, cwd)]
            process = "running" if any(entry["kind"] == "background" for entry in matching) else "missing"
        elif listing is not None:
            matching = [entry for entry in entries if target in tmux_sessions(entry["pid"], listing)]
    if mode == "tmux" and listing is not None:
        commands = [command for _, session, command in listing if session == target]
        process = "running" if commands else "missing"

    exact = [entry for entry in matching if entry["sessionId"] == session_id]
    drift = [entry for entry in matching if same_project(entry, name, cwd)]
    conversation = "unknown"
    if entries is not None and (mode == "bg" or listing is not None):
        conversation = "ok" if exact else "drifted:" + drift[0]["sessionId"][:8] if drift else "none"

    if (BASE / "paused" / name).is_file():
        state, process = "paused", "paused"
    elif mode == "bg" and load_state(name).get("gave_up"):
        state = "gave-up"
    elif process != "running":
        state = process
    elif conversation.startswith("drifted:"):
        state = "drifted"
    elif conversation == "ok":
        statuses = {entry["status"] for entry in exact}
        state = next((value for value in ("waiting", "busy") if value in statuses), "healthy")
    elif mode == "tmux" and "claude" not in commands and conversation != "ok":
        state = "no-claude"
    elif conversation == "none":
        state = "no-conversation"
    else:
        state = "unknown"
    return state, process, conversation


def restore_bg(claude, name, cwd, session_id, dry):
    entries = discover(claude)
    if entries is None:
        print("Warning: discovery unknown for " + name)
        return
    state = load_state(name)
    now = time.time()
    pending = state.get("pending")
    matching = [entry for entry in entries if entry["kind"] == "background" and same_project(entry, name, cwd)]
    if pending and pending["old_id"] == session_id and matching:
        if len(matching) != 1:
            print("Warning: ambiguous background verification for " + name)
            return
        new_id = matching[0]["sessionId"]
        if new_id != session_id:
            if not verify_lineage(session_id, new_id):
                print("Warning: lineage verification failed for " + name)
                return
            if not dry:
                if not replace_row(name, "|".join((name, cwd, new_id, "bg")),
                                   "recovered-new-id", session_id, new_id, "verified background restore"):
                    return
        if not dry:
            state.pop("pending")
            atomic(state_path(name), json.dumps(state).encode())
        return
    if state.get("gave_up") or any(entry["sessionId"] == session_id or same_project(entry, name, cwd)
                                  for entry in entries):
        return
    if pending and now - pending["launched"] < 300:
        return
    recorded = state.get("attempts", [])
    attempts = [attempt for attempt in recorded if now - attempt < 3600]
    # A pending third attempt exhausted the budget when launched, even if an
    # earlier attempt ages out while waiting for verification.
    if pending and len(recorded) == len(BACKOFF):
        attempts = recorded
    if attempts and now - attempts[-1] < BACKOFF[len(attempts) - 1]:
        return
    if len(attempts) == len(BACKOFF):
        print("Gave up: " + name)
        if not dry:
            state["gave_up"] = True
            atomic(state_path(name), json.dumps(state).encode())
        return
    if dry:
        print("Would restore: " + name)
        return
    if not Path(cwd).is_dir():
        print("Missing directory: " + cwd)
        return
    # Recheck immediately before recording an attempt. The caller holds the registry lock.
    dormant = []
    entries = discover(claude, dormant)
    if entries is None:
        print("Warning: discovery unknown for " + name)
        return
    if any(entry["sessionId"] == session_id or same_project(entry, name, cwd) for entry in entries):
        return
    args = [claude, "--bg", "--resume", session_id, "--remote-control", name]
    for entry in dormant:
        short_id = entry.get("id")
        if (entry["sessionId"] == session_id and isinstance(short_id, str)
                and re.fullmatch(r"[0-9a-f]{8}", short_id)):
            args = [claude, "respawn", short_id]
            break
    # A systemd service kills everything left in its cgroup when it ends, including the
    # background daemon that this launch starts. Give the launch a scope of its own.
    if os.environ.get("INVOCATION_ID") and shutil.which("systemd-run"):
        args = ["systemd-run", "--user", "--scope", "--quiet", "--collect"] + args
    print("Restoring: " + name, flush=True)
    state = {"attempts": attempts + [now], "pending": {"launched": now, "old_id": session_id}}
    atomic(state_path(name), json.dumps(state).encode())
    try:
        timeout = float(os.environ.get("REBOOSTA_BG_LAUNCH_TIMEOUT", "60"))
        launch = subprocess.Popen(args, cwd=cwd, stdin=subprocess.DEVNULL)
        if launch.wait(timeout=timeout):
            print("Failed to restore: " + name, file=sys.stderr)
    except subprocess.TimeoutExpired:
        print("Warning: {} launch still running, leaving it".format(name), file=sys.stderr)
    except (OSError, ValueError) as error:
        print("Failed to restore {}: {}".format(name, error), file=sys.stderr)


def migrate(claude, name, cwd, old, mode, requested, dry):
    if gas(name, cwd):
        print("Gas City migration refused: " + name, file=sys.stderr)
        return 1
    if not dry and (BASE / "paused" / name).is_file() and mode == "bg":
        print("Resume {} before migrating".format(name), file=sys.stderr)
        return 1
    new = requested or old
    if mode == "bg":
        entries = discover(claude)
        matches = [entry for entry in entries or [] if entry["kind"] == "background"
                   and (entry["sessionId"] == requested if requested else entry.get("name") == name)]
        if entries is None or len(matches) != 1:
            reason = "discovery unknown" if entries is None else "ambiguous background elements" if matches else "no background element"
            print("Migration refused: " + reason, file=sys.stderr)
            return 1
        if Path(matches[0]["cwd"]).resolve() != Path(cwd).resolve():
            print("Migration refused: background cwd differs from " + cwd, file=sys.stderr)
            return 1
        new = matches[0]["sessionId"]
        if new != old and not verify_lineage(old, new):
            return 1
        if any(session == name.replace(".", "_") for _, session, _ in panes() or []):
            print("Tmux session still exists: " + name)
    else:
        if not UUID.fullmatch(new):
            print("Warning: invalid session ID: " + new, file=sys.stderr)
            return 1
        if not any(True for _ in transcripts(new)):
            print("Warning: no transcript for " + new, file=sys.stderr)
            return 1
    event = "migrate" if mode == "bg" else "rollback"
    if not replace_row(name, "|".join((name, cwd, new, mode)), event, old, new, mode, dry):
        return 1
    if mode == "tmux" and not dry:
        print("Rollback leaves the background session running if present. The owner decides whether to close it.")
    return 0


def main(command, *args):
    if command == "save":
        save_registry(sys.stdin.buffer.read())
    elif command == "edit":
        action, name, folder, session_id, mode = args
        previous = CONFIG.read_bytes() if CONFIG.exists() else b""
        if action == "add":
            separator = b"\n" if previous and not previous.endswith(b"\n") else b""
            fields = [name, folder, session_id] + ([mode] if mode else [])
            save_registry(previous + separator + os.fsencode("|".join(fields)) + b"\n")
            line = history(name, "add", "", session_id, mode or "tmux")
        else:
            prefix = os.fsencode(name + "|")
            save_registry(b"\n".join(row for row in previous.split(b"\n") if not row.startswith(prefix)))
            line = history(name, "remove", session_id, "", "unregistered")
        append_history(name, line)
    elif command == "gas":
        return 0 if gas(*args) else 1
    elif command == "history":
        name, event, old, new, detail = args
        append_history(name, history(name, event, old, new, detail))
    elif command == "verify-lineage":
        return 0 if all(UUID.fullmatch(value) for value in args) and verify_lineage(*args) else 1
    elif command == "rc-evidence":
        print(remote(*args))
    elif command == "restore-bg":
        restore_bg(*args[:-1], args[-1] == "yes")
    elif command == "migrate":
        return migrate(*args[:-1], args[-1] == "yes")
    else:
        claude, *fields = args
        if command == "has-pane":
            return 0 if any(name == fields[0] for _, name, _ in panes() or []) else 1
        entries = discover(claude)
        if command == "check":
            return 0 if entries is not None else 2
        listing = panes()
        if command == "find":
            return 2 if entries is None else find(fields[0], entries, listing, *fields[1:])
        if command == "health":
            print("\t".join((*health(*fields, entries, listing), remote(fields[2]))))
        if command == "registered-panes":
            if entries is None or listing is None:
                return 2
            for name in sorted({name for entry in entries for name in tmux_sessions(entry["pid"], listing)}):
                print(name)
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
