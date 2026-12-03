# Several agents on one repository

Two conversations editing the same checkout will trip over each other: one's uncommitted changes, branch switches and test runs land in the other's working tree. Give each parallel line of work its own git worktree.

```
/spawn myapp -w fix-login        # or: claude-sessions spawn myapp -w fix-login
```

This passes Claude's own `--worktree fix-login`: it creates `<repo>/.claude/worktrees/fix-login` on a new branch `worktree-fix-login`, and the conversation works there. The window is named `myapp-fix-login`.

## Recommendations

- One worktree per ticket or task. `build-order` tickets map one-to-one onto worktrees.
- Several conversations that only read, review or plan can share the main checkout. Anything that edits files gets a worktree.
- Merge back through normal branches and pull requests. Don't let two worktrees edit the same files; `build-order` marks those tickets `serializes_with`.
- Add `.claude/worktrees/` to the repository's `.gitignore` (or `.git/info/exclude`).

## Requirements

- The repository must be writable by the user running Claude. Read-only checkouts can't have worktrees.
- Claude only creates worktrees in a folder that was trusted directly. If spawn says so, start one normal conversation there first and accept the trust prompt (`/spawn <project> --trust`).

## Cleaning up

Closing a worktree conversation (`claude-sessions close`) always keeps the worktree, so no work is lost. When the branch is merged:

```
git -C <repo> worktree list
git -C <repo> worktree remove <repo>/.claude/worktrees/<name>
git -C <repo> branch -d worktree-<name>
```
