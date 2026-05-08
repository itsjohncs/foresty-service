# foresty-service

Worktree dev server infrastructure. Gives each git worktree a named localhost URL
(e.g., `http://cool-feature.shmeppy.localhost`) with stateless routing via a custom
Caddy module.

## Components

- `caddy-hash-router/` — Go module for Caddy. Computes port from subdomain via djb2 hash. No per-worktree config needed.
- `scripts/dev` — Cross-project observability: `dev status`, `dev cleanup`, `dev add`, `dev remove`
- `scripts/generate-caddyfile.sh` — Reads `.worktree-dev.toml` from each registered project, outputs a Caddyfile
- `scripts/bootstrap.sh` — Sets up the full infrastructure on a fresh machine
- `scripts/djb2.sh` — Shared djb2 hash function (sourced by other scripts)
- `skills/` — Claude skills for `/dev-status` and `/setup-worktree-dev`
- `templates/` — Starting-point files for adding worktree dev support to a new project

## Per-project contract

Each project declares its setup in `.worktree-dev.toml` at the project root. This is the
single source of truth — Caddy routing and `dev status` both read from it.

## Key design properties

- **Stateless routing.** Caddy computes ports from subdomain hashes. Nothing to provision or deprovision.
- **Stateless cleanup.** Ports are deterministic from worktree names. `dev cleanup` can always find and kill orphaned processes.
- **`*.localhost` domains.** RFC 6761 — resolves to 127.0.0.1 natively in modern browsers. Zero DNS config.

## Development

Build custom Caddy: `xcaddy build --with github.com/johnsullivan/caddy-hash-router=./caddy-hash-router`

Run hash-router tests: `cd caddy-hash-router && go test ./...`

Regenerate Caddyfile after config changes: `scripts/generate-caddyfile.sh`
