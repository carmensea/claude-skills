# Working in claude-skills

- Keep provenance visible: our skills in `skills/own/`, derived ones in `skills/adapted/` with `UPSTREAM.md`. Third-party code is never copied in unless adapted with attribution; otherwise it is pinned in `external/manifest.json`.
- Never commit secrets, tokens, credentials, transcripts, memory files or machine-specific paths and settings. Machine settings live in `~/.config/claude-skills/` (not synced).
- `allowed_signers` must never be added to this repo.
- Scripts must run on macOS (bash 3.2-compatible where they are bash, BSD userland, no `timeout`/`flock`) and on Ubuntu with uutils coreutils (use `tail -n N`, not `tail -N`).
- Run `tests/run.sh` before every commit. Commits here are SSH-signed automatically; never pass `--no-gpg-sign` and never edit files through the GitHub web UI (those commits are refused by sync).
- Changing an external pin needs a review of the upstream diff first (`skill-sync upstream-check` prints the compare link).
- Nothing here may need sudo.

## Tests must never touch real infrastructure

Tests run on machines where real Claude conversations, tmux sessions and synced settings are live. A test that reaches them can type into a running conversation, disable the sync timer or rewrite settings.

- Every test file sources `tests/lib/isolate.sh` first, right after `set -u`, and nothing runs before it. It empties the environment, gives the test a temp `HOME`/XDG dirs, a private tmux socket folder and a PATH of allowlisted tools, and replaces `claude`, `systemctl`, `loginctl`, `journalctl`, `sudo`, `su`, `crontab`, `ssh`, `scp`, `sftp`, `rsync`, `curl`, `wget` and `gh` with guards that refuse (exit 97) and fail the test.
- Fakes go in `$T/stub` (first on PATH). Never put the real PATH, `/usr/bin` or `/bin` back on PATH, and never call a tool by absolute path from the host (`/usr/bin/tmux`): if a stub is missing, the guard must be what runs, not the real program.
- Never pass `-S`/`-L` to tmux, never set `TMUX`, `TMUX_TMPDIR`, `HOME` or `XDG_*` to anything outside `$T`, and never `cd` into or write to the real home, `~/.claude`, `~/.config/claude-skills` or the checkout under test (copy what you need into `$T`).
- Git in tests uses only `file://` remotes inside `$T` (`GIT_ALLOW_PROTOCOL=file`); signing keys for tests are generated inside `$T`.
- A call a guard refuses is a failure unless the test declares it expected, as narrowly as possible (see `expect_blocked` in `tests/skill-sync-test.sh`).
- Run tests only through `tests/run.sh`. It runs each suite in an empty environment and compares a read-only snapshot of the real machine (tmux panes, live Claude processes, settings, links, config, registry, checkout config, timer) before and after; any difference fails the run.
- A new kind of outside effect (another service, CLI or socket) gets a guard in `isolate.sh` and a check in `tests/sandbox-test.sh` in the same change.
- When a test fails, fix the test or the code. Never weaken the sandbox, and never re-run a test outside it "to see".
- Tests must also pass on macOS: bash 3.2 (`/bin/bash tests/run.sh`), BSD userland and macOS paths. Use `${1+"$@"}` for possibly-empty argument lists, `with_tty` instead of calling `script` directly, `python3` for anything GNU-specific (`sed -i`, `readlink -f`, `stat -c`, `date -d`), and no bash 4+ features. Capture a command's output before searching it (`out=$(cmd); grep -q x <<<"$out"`), never `cmd | grep -q`: grep exits early and, where SIGPIPE is ignored (macOS CI), the writer prints broken-pipe errors. Skip a suite (exit 0 with `skip:`) when an optional tool such as tmux is missing; never fall back to a real one. CI (`.github/workflows/tests.yml`) runs the suites on Ubuntu and macOS.
