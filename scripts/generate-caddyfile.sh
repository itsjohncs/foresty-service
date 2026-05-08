#!/bin/bash
# Generate Caddy JSON config from registered projects' .worktree-dev.toml files.
#
# Reads ~/.config/foresty/projects.toml for the project list, then reads each
# project's .worktree-dev.toml to build routing config for the hash_router module.
#
# Usage:
#   scripts/generate-caddyfile.sh           # generate + reload
#   scripts/generate-caddyfile.sh --dry-run # print to stdout, don't write

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
FORESTY_CONFIG_DIR="${HOME}/.config/foresty"
CADDY_CONFIG="${FORESTY_CONFIG_DIR}/caddy.json"
PROJECTS_FILE="${FORESTY_CONFIG_DIR}/projects.toml"

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
fi

if [[ ! -f "$PROJECTS_FILE" ]]; then
    echo "No projects registered. Run: dev add <project-path>" >&2
    exit 1
fi

# Parse project paths from projects.toml.
# Format: projects = ["~/personal/shmeppy", "~/personal/plonkle"]
get_project_paths() {
    node -e "
const fs = require('fs');
const content = fs.readFileSync(process.argv[1], 'utf8');
const match = content.match(/projects\s*=\s*\[([\s\S]*?)\]/);
if (!match) process.exit(0);
const paths = match[1].match(/\"([^\"]+)\"/g) || [];
paths.forEach(p => console.log(p.replace(/\"/g, '').replace(/^~/, process.env.HOME)));
" "$PROJECTS_FILE"
}

# Parse a .worktree-dev.toml file and output JSON for the hash_router config.
parse_project_config() {
    local config_file="$1"
    node -e "
const fs = require('fs');
const content = fs.readFileSync(process.argv[1], 'utf8');

// Simple TOML parser for our specific format
function parseTOML(text) {
    const result = { services: [] };
    let currentService = null;

    for (const line of text.split('\n')) {
        const trimmed = line.trim();
        if (!trimmed || trimmed.startsWith('#')) continue;

        if (trimmed === '[[services]]') {
            currentService = {};
            result.services.push(currentService);
            continue;
        }

        const match = trimmed.match(/^(\w+)\s*=\s*(.+)$/);
        if (!match) continue;

        let [, key, value] = match;
        // Parse value
        if (value === 'true') value = true;
        else if (value === 'false') value = false;
        else if (value.startsWith('\"')) value = value.replace(/^\"|\"$/g, '');
        else if (value.startsWith('[')) {
            value = JSON.parse(value);
        } else if (!isNaN(value)) value = Number(value);

        if (currentService) {
            currentService[key] = value;
        } else {
            result[key] = value;
        }
    }
    return result;
}

const config = parseTOML(content);
console.log(JSON.stringify(config));
" "$config_file"
}

# Build the full Caddy JSON config
build_caddy_config() {
    local routes="[]"

    while IFS= read -r project_path; do
        [[ -z "$project_path" ]] && continue
        local config_file="${project_path}/.worktree-dev.toml"

        if [[ ! -f "$config_file" ]]; then
            echo "  Warning: $config_file not found, skipping" >&2
            continue
        fi

        local project_json
        project_json=$(parse_project_config "$config_file")

        local domain
        domain=$(echo "$project_json" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));process.stdout.write(d.domain||'')")

        if [[ -z "$domain" ]]; then
            echo "  Warning: no domain in $config_file, skipping" >&2
            continue
        fi

        echo "  Adding routes for $domain" >&2

        # Build a route for this project
        routes=$(node -e "
const routes = JSON.parse(process.argv[1]);
const project = JSON.parse(process.argv[2]);
const domain = project.domain;

// Build hash_router handler config
const handler = {
    handler: 'hash_router',
    domain: domain,
    default_port: 0,
    services: []
};

for (const svc of project.services || []) {
    const s = {
        name: svc.name,
        range_min: Array.isArray(svc.range) ? svc.range[0] : svc.range_min,
        range_max: Array.isArray(svc.range) ? svc.range[1] : svc.range_max,
    };
    if (svc.prefix) s.prefix = svc.prefix;
    if (svc.step) s.step = svc.step;
    if (svc.offset) s.offset = svc.offset;
    if (svc.backend_tls) s.backend_tls = true;
    if (svc.main_port && !handler.default_port) handler.default_port = svc.main_port;
    handler.services.push(s);
}

// Route matching *.domain and domain
routes.push({
    match: [{ host: ['*.' + domain, domain] }],
    handle: [handler]
});

console.log(JSON.stringify(routes));
" "$routes" "$project_json")

    done < <(get_project_paths)

    # Add static routes from static-routes.toml
    local static_routes_file="${FORESTY_CONFIG_DIR}/static-routes.toml"
    if [[ -f "$static_routes_file" ]]; then
        routes=$(node -e "
const fs = require('fs');
const routes = JSON.parse(process.argv[1]);
const content = fs.readFileSync(process.argv[2], 'utf8');

let current = null;
for (const line of content.split('\n')) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    if (trimmed === '[[routes]]') { current = {}; continue; }
    const match = trimmed.match(/^(\w+)\s*=\s*\"(.+)\"$/);
    if (!match || !current) continue;
    current[match[1]] = match[2];
    if (current.domain && current.target) {
        const handle = [{
            handler: 'reverse_proxy',
            upstreams: [{ dial: current.target }]
        }];
        if (current.path_prefix) {
            handle.unshift({
                handler: 'rewrite',
                uri: current.path_prefix + '{http.request.uri}'
            });
        }
        routes.push({
            match: [{ host: [current.domain] }],
            handle: [{
                handler: 'subroute',
                routes: [{ handle: handle }]
            }]
        });
        console.error('  Adding static route: ' + current.domain + ' -> ' + current.target + (current.path_prefix || ''));
        current = null;
    }
}
console.log(JSON.stringify(routes));
" "$routes" "$static_routes_file")
    fi

    # Assemble full Caddy config with HTTPS (internal CA for *.localhost)
    node -e "
const routes = JSON.parse(process.argv[1]);
const config = {
    apps: {
        tls: {
            automation: {
                policies: [{
                    issuers: [{
                        module: 'internal'
                    }]
                }]
            }
        },
        http: {
            servers: {
                foresty: {
                    listen: [':443'],
                    protocols: ['h1'],
                    routes: routes
                },
                redirect: {
                    listen: [':80'],
                    routes: [{
                        handle: [{
                            handler: 'static_response',
                            headers: {
                                Location: ['https://{http.request.host}{http.request.uri}']
                            },
                            status_code: 301
                        }]
                    }]
                }
            }
        }
    }
};
console.log(JSON.stringify(config, null, 2));
" "$routes"
}

echo "Generating Caddy config from registered projects..." >&2
config_json=$(build_caddy_config)

if [[ "$DRY_RUN" == true ]]; then
    echo "$config_json"
    exit 0
fi

mkdir -p "$FORESTY_CONFIG_DIR"
echo "$config_json" > "$CADDY_CONFIG"
echo "Wrote $CADDY_CONFIG" >&2

# Reload Caddy if running
if pgrep -x caddy > /dev/null 2>&1; then
    caddy reload --config "$CADDY_CONFIG" 2>&1 && echo "Caddy reloaded" >&2 || echo "Warning: Caddy reload failed" >&2
else
    echo "Caddy not running. Start with: caddy run --config $CADDY_CONFIG" >&2
fi
