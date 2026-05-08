---
name: setup-worktree-dev
description: Add worktree dev server support to the current project
user_invocable: true
---

# Setup Worktree Dev Servers

Add foresty-service worktree dev server support to the current project.

## Instructions

You are setting up a project to work with foresty-service — a system that gives each
git worktree a named localhost URL (e.g., `http://cool-feature.projectname.localhost`)
with stateless routing via Caddy.

### Step 1: Understand the project

Before creating config, understand:
- What dev servers does this project run? (web server, API, storybook, etc.)
- What ports do they use in development?
- Does the project use a database? If so, what kind and how is it configured?
- Does the dev server use HTTPS internally (self-signed certs)?

### Step 2: Create .worktree-dev.toml

Create `.worktree-dev.toml` in the project root. Use the template at
`~/personal/foresty-service/templates/worktree-dev.toml` as a starting point.

Key decisions:
- **domain**: Choose `projectname.localhost` (e.g., `myapp.localhost`)
- **services**: One entry per service that needs its own port. Use `step` if multiple
  services share a port range (e.g., step=2 gives service A port N and service B port N+1).
  Use separate ranges if services are independent.
- **backend_tls**: Set to `true` only if the dev server creates its own HTTPS server
  (Caddy will proxy to it with TLS skip-verify)
- **prefix**: For additional services, use a prefix like `vt-` or `api-` so they get
  subdomains like `vt-branchname.projectname.localhost`

### Step 3: Create or update worktree-env.sh

If the project already has a `scripts/worktree-env.sh`, update it:
- Remove any nginx config generation/reload code
- Remove any mkcert/certificate code
- Switch port allocation to use foresty's djb2 hash (source `~/personal/foresty-service/scripts/djb2.sh`)
- Keep database management, dependency installation, process start/stop

If the project doesn't have one, create it from the template at
`~/personal/foresty-service/templates/worktree-env.sh`.

### Step 4: Set up Claude hooks

Create `.claude/hooks/create-worktree.sh` and `.claude/hooks/remove-worktree.sh`
from the templates at `~/personal/foresty-service/templates/claude-hooks/`.

Add hook configuration to `.claude/settings.local.json`:
```json
{
  "hooks": {
    "WorktreeCreate": [{
      "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/create-worktree.sh", "timeout": 30}]
    }],
    "WorktreeRemove": [{
      "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/remove-worktree.sh", "timeout": 30}]
    }]
  }
}
```

### Step 5: Register the project

Run `dev add .` (or `~/personal/foresty-service/scripts/dev add .`) from the project root.
This adds it to `~/.config/foresty/projects.toml` and regenerates the Caddy config.

### Step 6: Verify

1. Start the main dev server: `scripts/worktree-env.sh start`
2. Open `http://projectname.localhost` in a browser
3. Create a test worktree and verify its URL works
