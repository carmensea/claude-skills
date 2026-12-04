# Verify a clone before running anything from it

Cloning runs no code from the repository: git creates `.git/config` itself and never copies hooks. Before you run any script from a fresh clone, including `bin/bootstrap` and `bin/skill-sync`, check it with git alone. You need `~/.config/claude-skills/allowed_signers` first (SIGNING.md).

<!-- verify-command:start -->
```sh
cd ~/projects/claude-skills &&
git -c gpg.ssh.allowedSignersFile="$HOME/.config/claude-skills/allowed_signers" log --format='%G? %h %GS %s' |
  awk '{ print } $1 != "G" { bad++ }
       END { if (bad || NR == 0) { print "STOP: " bad+0 " commit(s) not signed by a trusted key. Run nothing from this clone."; exit 1 }
             print "OK: all " NR " commits are signed by trusted keys." }' &&
git status --porcelain --ignored | awk '{ print }
       END { if (NR) { print "STOP: files differ from the verified commits."; exit 1 }
             print "OK: the files match the verified commits." }'
```
<!-- verify-command:end -->

Read the output, not just the last line. Each commit is listed as `<status> <commit> <signer> <subject>`:

| Status | Meaning |
|---|---|
| `G` | good signature from a key in your `allowed_signers`; the signer column shows its name |
| `U` | validly signed, but by a key you don't trust |
| `N` | not signed, or `allowed_signers` is missing |
| `B`, `E`, `X`, `Y`, `R` | bad, unverifiable, expired or revoked |

Anything but `G` stops the check. So does any file that differs from the verified commits. `--ignored` also catches files that `.gitignore` hides.

Why this is enough to trust the scripts:
- Every commit, not only the newest, must be signed by a key you chose. A clone holds the whole history, so one bad commit anywhere fails the check.
- The files on disk are checked out from those commits, and the second check proves nothing else is there.
- The only programs involved are git, `ssh-keygen` (which git calls to check SSH signatures) and `awk`.

The same check later: `skill-sync verify`, which checks every commit, and `skill-sync review`, which checks an update waiting for approval.

## After revoking a key: checking with checkpoints

Removing a key from `allowed_signers` makes every commit it ever signed fail the check above, including old, good history. To keep that history, list the last commit you reviewed and trust in `~/.config/claude-skills/trusted_commits`, one full 40-character commit id per line (SIGNING.md, "Revoking a key"). A checkpoint vouches for itself and everything before it by commit id, so no signature from the revoked key is needed or accepted. Every commit after a checkpoint must still be signed by a key you trust now.

Copy the checkpoint id from a machine you trust, the same way you check a key fingerprint; never from the repository or from a message you can't verify.

<!-- verify-checkpoint-command:start -->
```sh
cd ~/projects/claude-skills &&
cps=$(cat "$HOME/.config/claude-skills/trusted_commits" 2>/dev/null | sed -n 's/^\([0-9a-f]\{40\}\).*/\1/p') &&
if [ -z "$cps" ] || ! git rev-list --no-walk $cps >/dev/null 2>&1; then
  echo "STOP: no checkpoints, or a checkpoint is not in this clone."; false
else
  echo "Checkpoints (trusted by id, with everything before them):"; git log --no-walk --format='  %h %cs %s' $cps
fi &&
git -c gpg.ssh.allowedSignersFile="$HOME/.config/claude-skills/allowed_signers" log --format='%G? %h %GS %s' HEAD $(printf '^%s ' $cps) |
  awk '{ print } $1 != "G" { bad++ }
       END { if (bad) { print "STOP: " bad " commit(s) after your checkpoints are not signed by a trusted key. Run nothing from this clone."; exit 1 }
             print "OK: all " NR " commit(s) after your checkpoints are signed by trusted keys." }' &&
git status --porcelain --ignored | awk '{ print }
       END { if (NR) { print "STOP: files differ from the verified commits."; exit 1 }
             print "OK: the files match the verified commits." }'
```
<!-- verify-checkpoint-command:end -->

`skill-sync verify`, `review`, `apply` and `rollback` read the same file.
