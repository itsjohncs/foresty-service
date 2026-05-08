---
name: manage-foresty
description: Add routes, register projects, or modify the foresty local dev server infrastructure
user_invocable: true
---

# Manage Foresty

Modify the foresty-service local dev infrastructure — add routes to Caddy, register
projects, or change configuration. The foresty-service repo lives at
`~/personal/foresty-service`.

## Architecture (read this first)

foresty-service gives each git worktree a named `*.localhost` URL via a custom Caddy
module that computes ports from subdomain hashes. No per-worktree config needed.

**Key files:**
- `~/.config/foresty/projects.toml` — registered projects (paths)
- `~/.config/foresty/static-routes.toml` — static (non-hash) routes
- `~/.config/foresty/caddy.json` — generated Caddy config (don't edit directly)
- `<project>/.worktree-dev.toml` — per-project port/domain config

**Commands:**
- `dev status` — show all worktrees and services
- `dev cleanup` — kill stale processes
- `dev add <path>` — register a project
- `dev remove <path>` — unregister a project
- `dev regenerate` — rebuild Caddy config and reload

## Adding a static route

For services that aren't worktree-based (analytics dashboards, tunnels, etc.),
add an entry to `~/.config/foresty/static-routes.toml`:

```toml
[[routes]]
domain = "analytics.localhost"
target = "localhost:3100"
path_prefix = "/_umami/"
```

Then run `dev regenerate` to rebuild and reload Caddy.

- `domain` — the `*.localhost` hostname to route
- `target` — the `host:port` to proxy to
- `path_prefix` (optional) — prepended to the request URI before proxying

## Registering a new project for worktree routing

See the `/setup-worktree-dev` skill for the full walkthrough. Short version:

1. Create `.worktree-dev.toml` in the project root
2. Run `dev add <project-path>`

## Modifying the hash-router module

The Caddy module source is at `~/personal/foresty-service/caddy-hash-router/`.
After changes:

```bash
cd ~/personal/foresty-service
go test ./caddy-hash-router/...
xcaddy build --with github.com/johnsullivan/caddy-hash-router=./caddy-hash-router --output ~/.local/bin/caddy
dev regenerate
```

## Troubleshooting

- **Route not working:** Run `dev regenerate` to rebuild Caddy config
- **Safari not resolving:** Ensure dnsmasq is running: `sudo brew services restart dnsmasq`
- **Cert not trusted:** Run `~/.local/bin/caddy trust`
- **Caddy not running:** Check `launchctl list | grep foresty`
