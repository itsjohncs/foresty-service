#!/bin/bash
set -e

INPUT=$(cat)
WORKTREE_PATH=$(echo "$INPUT" | jq -r '.worktree_path // empty')

if [ -z "$WORKTREE_PATH" ]; then
    BASE_PATH=$(echo "$INPUT" | jq -r '.cwd // empty')
    WORKTREE_NAME=$(echo "$INPUT" | jq -r '.name // empty')
    if [ -n "$BASE_PATH" ] && [ -n "$WORKTREE_NAME" ]; then
        WORKTREE_PATH="${BASE_PATH}/.claude/worktrees/${WORKTREE_NAME}"
    fi
fi

if [ -z "$WORKTREE_PATH" ] || [ ! -d "$WORKTREE_PATH" ]; then
    exit 0
fi

# Stop any running dev environment
if [ -x "$WORKTREE_PATH/scripts/worktree-env.sh" ]; then
    "$WORKTREE_PATH/scripts/worktree-env.sh" stop >/dev/null 2>&1 || true
fi
