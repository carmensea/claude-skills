"""Find live Claude sessions by label or by the tmux session containing their PID."""

import json
import os
from pathlib import Path
import sys

from agents import gas, panes, tmux_sessions


def main(name):
    matches = set()
    listing = panes() or []
    for path in sorted((Path.home() / ".claude" / "sessions").glob("*.json")):
        try:
            entry = json.loads(path.read_text())
            pid = entry["pid"]
            if type(pid) is not int or pid <= 1:
                continue
            Path("/proc/{}/stat".format(pid)).stat()
            session_id, cwd, label = entry["sessionId"], entry["cwd"], entry.get("name") or ""
        except (OSError, KeyError, TypeError, ValueError, AttributeError):
            continue
        if not all(isinstance(value, str) for value in (session_id, cwd, label)):
            continue
        if gas(label, cwd):
            continue
        if name == label or name.replace(".", "_") in tmux_sessions(pid, listing):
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
