#!/bin/bash
# Manage a dev environment for the current worktree.
#
# Usage:
#   scripts/worktree-env.sh start   — Start services, create DB
#   scripts/worktree-env.sh stop    — Stop processes
#   scripts/worktree-env.sh status  — Show current state
#   scripts/worktree-env.sh url     — Print the URL for this worktree
#
# Routing is handled by foresty-service's Caddy hash-router (stateless).
# This script only manages processes and databases.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAIN_REPO="$(command git -C "$REPO_ROOT" worktree list --porcelain | head -1 | sed 's/^worktree //')"

if [ "$REPO_ROOT" = "$MAIN_REPO" ]; then
    WORKTREE_NAME="main"
else
    WORKTREE_NAME="$(basename "$REPO_ROOT")"
fi

STATE_DIR="$REPO_ROOT/.worktree-env"

# --- Source foresty djb2 for port computation ---
# Adjust this path to where foresty-service is installed
FORESTY_DIR="${FORESTY_DIR:-$HOME/personal/foresty-service}"
source "$FORESTY_DIR/scripts/djb2.sh"

# --- Port allocation ---
# These must match the ranges in .worktree-dev.toml
allocate_ports() {
    if [ "$WORKTREE_NAME" = "main" ]; then
        APP_PORT=3000  # Update to match your main_port
    else
        APP_PORT=$(djb2_port "$WORKTREE_NAME" 10000 27999 2 0)
    fi
    # Add more ports as needed:
    # VITE_PORT=$(djb2_port "$WORKTREE_NAME" 10000 27999 2 1)
}

# --- Process management ---
start_server() {
    mkdir -p "$STATE_DIR"
    allocate_ports

    echo "Starting dev server on port $APP_PORT..."
    # Replace with your actual start command:
    # (cd "$REPO_ROOT" && npm run dev -- --port "$APP_PORT" > "$STATE_DIR/server.log" 2>&1) &
    # echo $! > "$STATE_DIR/server.pid"

    echo "TODO: Add your start command here"
}

stop_processes() {
    if [ ! -d "$STATE_DIR" ]; then
        echo "No state directory — nothing to stop."
        return
    fi

    for pidfile in "$STATE_DIR"/*.pid; do
        [ -f "$pidfile" ] || continue
        local pid
        pid=$(cat "$pidfile")
        if kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            echo "  Stopped $(basename "$pidfile" .pid) (PID $pid)"
        fi
        rm "$pidfile"
    done
}

cmd_start() {
    allocate_ports
    echo "Starting dev environment for '$WORKTREE_NAME':"
    echo "  URL: http://${WORKTREE_NAME}.PROJECTNAME.localhost"
    echo "  Port: $APP_PORT"
    start_server
}

cmd_stop() {
    echo "Stopping dev environment for '$WORKTREE_NAME'..."
    stop_processes
    echo "Done."
}

cmd_status() {
    allocate_ports
    echo "Worktree: $WORKTREE_NAME"
    echo "URL:      http://${WORKTREE_NAME}.PROJECTNAME.localhost"
    echo "Port:     $APP_PORT"
    echo ""
    echo "Processes:"
    for pidfile in "$STATE_DIR"/*.pid; do
        [ -f "$pidfile" ] || { echo "  none"; break; }
        local name pid
        name=$(basename "$pidfile" .pid)
        pid=$(cat "$pidfile")
        if kill -0 "$pid" 2>/dev/null; then
            echo "  $name: running (PID $pid)"
        else
            echo "  $name: dead (stale PID $pid)"
        fi
    done
}

cmd_url() {
    allocate_ports
    if [ "$WORKTREE_NAME" = "main" ]; then
        echo "http://PROJECTNAME.localhost"
    else
        echo "http://${WORKTREE_NAME}.PROJECTNAME.localhost"
    fi
}

case "${1:-}" in
    start)  cmd_start ;;
    stop)   cmd_stop ;;
    status) cmd_status ;;
    url)    cmd_url ;;
    *)
        echo "Usage: scripts/worktree-env.sh {start|stop|status|url}"
        exit 1
        ;;
esac
