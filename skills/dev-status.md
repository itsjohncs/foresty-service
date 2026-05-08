---
name: dev-status
description: Show the status of all worktree dev servers across registered projects
user_invocable: true
---

# Dev Status

Show what worktree dev servers are running across all registered projects.

## Instructions

1. Run `dev status` to see all worktrees and their services.
2. If there are STALE entries (processes on ports with no corresponding worktree), suggest running `dev cleanup`.
3. If `dev` is not found, it may need to be added to PATH. The script lives at `~/personal/foresty-service/scripts/dev`.

## Reading the output

Each project shows its worktrees with port status:
- `:PORT check` = service running on that port
- `:PORT cross` = no process on that port
- `STALE` = process running but no git worktree owns that port

## Cleanup

`dev cleanup` kills stale processes. `dev cleanup --dry-run` previews without acting.
