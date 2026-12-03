# Signing keys

Every commit is signed with an SSH key. Each machine keeps its own list of trusted public keys in `~/.config/claude-skills/allowed_signers`, outside the repo, so a push can never change which keys a machine trusts. Sync applies an update only if every new commit verifies against that list; otherwise it stays on the last good commit and says so.

Each machine gets its own key. Private keys never leave the machine they were made on; only public lines are copied between machines.

## On each machine

1. Create a signing key, separate from the key you use to log in to GitHub:
   ```
   ssh-keygen -t ed25519 -C "claude-skills signing ($(hostname -s))" -f ~/.ssh/claude-skills-signing
   ```
   - **Laptop:** use a passphrase. On macOS, store it in the keychain with `ssh-add --apple-use-keychain ~/.ssh/claude-skills-signing`.
   - **Server where an agent commits unattended:** no passphrase (`-N ''`). The account's file permissions are the protection; see SECURITY.md.
2. Print this machine's trust line. The first word, the principal, is just a label:
   ```
   echo "$(hostname -s) namespaces=\"git\" $(cut -d' ' -f1,2 ~/.ssh/claude-skills-signing.pub)"
   ```
3. Put the trust lines of **every** machine that publishes changes into `~/.config/claude-skills/allowed_signers` on **every** machine:
   ```
   mkdir -p ~/.config/claude-skills
   $EDITOR ~/.config/claude-skills/allowed_signers
   ```
   A machine that only receives updates doesn't need a key of its own, just the list.
4. Run `bin/bootstrap`. It configures the checkout to sign automatically (`gpg.format=ssh`, `user.signingkey`, `commit.gpgsign=true`) when `~/.ssh/claude-skills-signing.pub` exists. Use `CLAUDE_SKILLS_SIGNING_KEY=/path/to/key` for another path.
5. Optional: add each public key to GitHub as a **Signing key** (Settings → SSH and GPG keys → New SSH key → Key type: Signing key), so GitHub shows "Verified". Sync doesn't rely on GitHub.

## Adding a machine later

Create its key (step 1), append its trust line to `allowed_signers` on all existing machines, and copy the full list to the new one. Until the other machines trust it, they refuse its commits, and `skill-sync status` shows this as "last refused".

## Checking

```
skill-sync verify            # every commit in the checkout
git log --show-signature -1  # the latest commit
skill-sync status            # shows "last refused" if an update was rejected
```

## Rules and edge cases

- **Don't edit files on github.com.** Web commits are signed by GitHub's own key, which isn't in your list, so every machine refuses them and everything after them.
- **A refused update.** `skill-sync status` names it. Check the content, then re-sign it on a trusted machine (for example `git rebase --exec 'git commit --amend --no-edit -S' <last-good>`) and force-push.
- **Rotating a key.** Add the new line, then end the old one with `valid-before="YYYYMMDD"` instead of deleting it, so commits it already signed still verify.
- **Losing a machine.** Delete its line everywhere. If you suspect its key signed something malicious, review the history since the loss before trusting it again.
