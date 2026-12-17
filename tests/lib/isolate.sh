# Sealed sandbox for tests. Source it first, right after `set -u`, in every test:
#   . "$(dirname "$0")/lib/isolate.sh"
#
# What it guarantees (and fails closed if it can't):
#   - empty environment: every inherited variable is dropped (TMUX, CLAUDE*, SSH_*, SUDO_*, GIT_*,
#     XDG_RUNTIME_DIR, DBUS_*, ...), then a fresh HOME and XDG dirs under a new temp folder $T
#   - PATH holds only: $T/stub (the test's own fakes) : $T/guard : $T/sysbin (an allowlist of plain tools)
#   - guard stubs replace anything that reaches real infrastructure: claude, systemctl, loginctl,
#     journalctl, sudo, su, crontab, ssh, scp, sftp, rsync, curl, wget, gh. Calling one records it in
#     $T/blocked and exits 97; any blocked call fails the test at exit.
#   - tmux is a wrapper that always uses a private socket folder ($TMUX_DIR) and refuses -S/-L,
#     so the real tmux server and its sessions are unreachable
#   - git: no system or global config, file:// transport only (no network, no SSH)
#   - on exit: the private tmux server is killed and $T removed
# Exposes: SRC (repo root), T (sandbox), TMUX_DIR, sandbox_assert (re-checks the seal), with_tty.
# Works with bash 3.2 (macOS) and later, GNU and BSD userlands.
[ -n "${BASH_VERSION:-}" ] || { echo "isolate.sh needs bash" >&2; exit 2; }
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
__real_path=$PATH
__tmp=${TMPDIR:-/tmp}
T=$(mktemp -d "$__tmp/claude-skills-test.XXXXXX") || { echo "isolate: mktemp failed" >&2; exit 2; }
T=$(cd "$T" && pwd -P)
# tmux sockets live in a short path: macOS's long $TMPDIR would exceed the 104-byte socket path limit
TMUX_DIR=$(mktemp -d /tmp/cst.XXXXXX) || { echo "isolate: mktemp failed" >&2; exit 2; }
TMUX_DIR=$(cd "$TMUX_DIR" && pwd -P); chmod 700 "$TMUX_DIR"

# 1. drop the inherited environment
for __v in $(compgen -e); do
  case $__v in PATH|TERM|LANG|LC_*|USER|LOGNAME) ;; *) unset "$__v" 2>/dev/null ;; esac
done

# 2. fresh home and per-user dirs
mkdir -p "$T/home/.claude" "$T/home/.config/claude-skills" "$T/home/.local/bin" "$T/home/.local/state" \
         "$T/home/.local/share" "$T/home/.cache" "$T/run" "$T/stub" "$T/guard" "$T/sysbin" "$T/tmp"
chmod 700 "$T/run"
: > "$T/home/.gitconfig"
export HOME="$T/home" TMPDIR="$T/tmp" \
  XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" XDG_DATA_HOME="$T/home/.local/share" \
  XDG_CACHE_HOME="$T/home/.cache" XDG_RUNTIME_DIR="$T/run" TMUX_TMPDIR="$TMUX_DIR" \
  CLAUDE_CONFIG_DIR="$T/home/.claude" CLAUDE_SKILLS_CONFIG="$T/home/.config/claude-skills" \
  GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/home/.gitconfig" GIT_ALLOW_PROTOCOL=file GIT_TERMINAL_PROMPT=0 \
  LANG="${LANG:-C.UTF-8}" TERM="${TERM:-xterm-256color}"
case $TERM in dumb|unknown) export TERM=xterm-256color ;; esac

# 3. allowlisted plain tools; `bash` is the bash running the test, so `/bin/bash tests/run.sh` tests that bash
ln -sf "$BASH" "$T/sysbin/bash"
for __b in sh env git python3 ssh-keygen script mkdir rm rmdir cat sed grep egrep date find dirname basename \
           readlink realpath ln sort seq tail head cut mktemp cp mv chmod touch sleep uname id awk printf ls tr \
           wc diff file flock test true false xargs ps pgrep kill hostname stat tee uniq comm od shasum sha256sum less tar cmp paste; do
  __p=$(PATH=$__real_path command -v "$__b" 2>/dev/null) && case $__p in /*) ln -sf "$__p" "$T/sysbin/$__b" ;; esac
  :
done

# 4. guards for real infrastructure
for __b in claude systemctl loginctl journalctl sudo su crontab ssh scp sftp rsync curl wget gh; do
  cat > "$T/guard/$__b" <<G
#!/bin/sh
echo "$__b \$*" >> "$T/blocked"
echo "BLOCKED by test sandbox: $__b \$*" >&2
exit 97
G
  chmod +x "$T/guard/$__b"
done

# 5. tmux pinned to the private socket folder
__real_tmux=$(PATH=$__real_path command -v tmux 2>/dev/null || true)
if [ -n "$__real_tmux" ]; then
  cat > "$T/guard/tmux" <<G
#!/bin/sh
for a in "\$@"; do case "\$a" in -S|-L|-S*|-L*) echo "tmux \$*" >> "$T/blocked"; echo "BLOCKED by test sandbox: tmux \$*" >&2; exit 97 ;; esac; done
unset TMUX
TMUX_TMPDIR="$TMUX_DIR"; export TMUX_TMPDIR
exec "$__real_tmux" "\$@"
G
  chmod +x "$T/guard/tmux"
fi
# a login shell for tmux panes that never reads the real /etc/profile or rc files (they reset PATH)
printf '#!/bin/sh\nexec "%s" --noprofile --norc "$@"\n' "$T/sysbin/bash" > "$T/guard/sandbox-shell"; chmod +x "$T/guard/sandbox-shell"
export SHELL="$T/guard/sandbox-shell"
export PATH="$T/stub:$T/guard:$T/sysbin"
unset __v __b __p __real_path

sandbox_assert() {
  local ok=1 w
  case $HOME in "$T"/*) ;; *) ok=0; echo "isolate: HOME escaped: $HOME" >&2 ;; esac
  [ -z "${TMUX:-}" ] || { ok=0; echo "isolate: TMUX is set" >&2; }
  [ "${TMUX_TMPDIR:-}" = "$TMUX_DIR" ] || { ok=0; echo "isolate: TMUX_TMPDIR changed" >&2; }
  for w in systemctl loginctl sudo ssh; do
    case $(command -v $w) in "$T"/*) ;; *) ok=0; echo "isolate: $w resolves outside the sandbox" >&2 ;; esac
  done
  case $(command -v claude) in "$T"/*) ;; *) ok=0; echo "isolate: claude resolves outside the sandbox" >&2 ;; esac
  if [ -n "$__real_tmux" ]; then case $(command -v tmux) in "$T/guard/tmux") ;; *) ok=0; echo "isolate: tmux is not the guarded wrapper" >&2 ;; esac; fi
  [ $ok = 1 ] || exit 2
}
sandbox_assert

__sandbox_exit() {
  local rc=$?
  [ -x "$T/guard/tmux" ] && "$T/guard/tmux" kill-server >/dev/null 2>&1
  if [ -s "$T/blocked" ]; then
    echo "FAIL sandbox: the test tried to reach real infrastructure:" >&2
    sed 's/^/     /' "$T/blocked" >&2
    rc=1
  fi
  cd / && rm -rf "$T" "$TMUX_DIR"
  exit $rc
}
trap __sandbox_exit EXIT

# with_tty <command line>: run it with a pseudo-terminal as its controlling terminal, feeding it this
# function's stdin. python3 rather than script(1): BSD script refuses to start when its own stdin is not
# a terminal (CI), and the two script(1) dialects differ. Output goes to stdout; 30-second limit.
with_tty() {
  python3 -I -c '
import fcntl, os, select, subprocess, sys, termios, time
m, s = os.openpty()
def pre():
    os.setsid()
    if hasattr(termios, "TIOCSCTTY"): fcntl.ioctl(0, termios.TIOCSCTTY, 0)
p = subprocess.Popen(["sh", "-c", sys.argv[1]], stdin=s, stdout=s, stderr=s, preexec_fn=pre, close_fds=True)
os.close(s)
data = b"" if os.isatty(0) else sys.stdin.buffer.read()
if data: os.write(m, data)
end = time.time() + 30
while time.time() < end:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        try: chunk = os.read(m, 4096)
        except OSError: break
        if not chunk: break
        sys.stdout.buffer.write(chunk); sys.stdout.flush()
    elif p.poll() is not None: break
else:
    p.kill()
sys.exit(p.wait())' "$1"
}
