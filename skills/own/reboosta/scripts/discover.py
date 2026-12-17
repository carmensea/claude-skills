"""Find live Claude sessions by label or by the tmux session containing their PID."""

import json
import os
from pathlib import Path
import subprocess
import sys


def panes():
    result = subprocess.run(
        ["tmux", "list-panes", "-a", "-F", "#{pane_pid}\t#{session_name}"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
    )
    by_pid = {}
    for line in result.stdout.splitlines():
        pid, _, session = line.partition("\t")
        if pid.isdecimal():
            by_pid.setdefault(int(pid), set()).add(session)
    return by_pid


def tmux_sessions(pid, by_pid):
    while pid > 1:
        if pid in by_pid:
            return by_pid[pid]
        try:
            parent = Path("/proc/{}/stat".format(pid)).read_text().rsplit(")", 1)[1].split()[1]
            pid = int(parent)
        except (OSError, ValueError, IndexError):
            break
    return set()


def main(name):
    matches = set()
    by_pid = panes()
    for path in sorted((Path.home() / ".claude" / "sessions").glob("*.json")):
        try:
            entry = json.loads(path.read_text())
            pid = entry["pid"]
            if type(pid) is not int or pid <= 1:
                continue
            os.kill(pid, 0)
            session_id, cwd, label = entry["sessionId"], entry["cwd"], entry.get("name") or ""
        except (OSError, KeyError, TypeError, ValueError, AttributeError):
            continue
        if not all(isinstance(value, str) for value in (session_id, cwd, label)):
            continue
        if name == label or name.replace(".", "_") in tmux_sessions(pid, by_pid):
            matches.add((session_id, cwd, label))
    if len(matches) != 1:
        if matches:
            print("Ambiguous live sessions for {}:".format(name), file=sys.stderr)
            for session_id, cwd, label in sorted(matches):
                print("  {}  {}  {}".format(session_id, cwd, label), file=sys.stderr)
        else:
            print("No live Claude session matches {}. Supply a session ID from its project folder.".format(name),
                  file=sys.stderr)
        return 1
    for field in next(iter(matches)):
        sys.stdout.buffer.write(os.fsencode(field) + b"\0")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
