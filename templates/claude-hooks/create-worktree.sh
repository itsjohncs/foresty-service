#!/bin/bash
set -e

INPUT=$(cat)
BASE_PATH=$(echo "$INPUT" | jq -r '.cwd')
WORKTREE_NAME=$(echo "$INPUT" | jq -r '.name')

WORKTREE_PATH="${BASE_PATH}/.claude/worktrees/${WORKTREE_NAME}"

cd "$BASE_PATH" || exit 1

# Skip LFS smudge during worktree creation to avoid hangs
export GIT_LFS_SKIP_SMUDGE=1

command git worktree add "$WORKTREE_PATH" >/dev/null 2>&1

printf '%s\n' "$WORKTREE_PATH"
