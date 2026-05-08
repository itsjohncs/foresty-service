#!/bin/bash
# djb2 hash function — matches the Go implementation in caddy-hash-router and
# the JavaScript implementation: let h=5381;for(const c of s)h=((h<<5)+h+c.charCodeAt(0))>>>0;
#
# Usage:
#   source scripts/djb2.sh
#   hash=$(djb2 "worktree-name")
#
# Or for port computation:
#   port=$(djb2_port "worktree-name" 10000 27999 3 0)
#                                     min   max  step offset

djb2() {
    node -e "let h=5381;for(const c of process.argv[1])h=((h<<5)+h+c.charCodeAt(0))>>>0;process.stdout.write(String(h))" "$1"
}

# djb2_port <name> <range_min> <range_max> [step] [offset]
# Computes a deterministic port from a name, matching the Caddy hash-router module.
djb2_port() {
    local name="$1"
    local range_min="$2"
    local range_max="$3"
    local step="${4:-0}"
    local offset="${5:-0}"
    local hash
    hash=$(djb2 "$name")

    if [ "$step" -gt 0 ] 2>/dev/null; then
        local slots=$(( (range_max - range_min + 1) / step ))
        local base=$(( range_min + (hash % slots) * step ))
        echo $(( base + offset ))
    else
        local port_range=$(( range_max - range_min + 1 ))
        echo $(( range_min + (hash % port_range) ))
    fi
}
