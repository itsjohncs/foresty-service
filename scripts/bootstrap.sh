#!/bin/bash
# Bootstrap foresty-service infrastructure on a fresh machine.
#
# Installs: Go, xcaddy, builds custom Caddy with hash-router module,
# sets up launchd service, installs the `dev` script.
#
# Safe to re-run — skips steps already done.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
FORESTY_CONFIG_DIR="${HOME}/.config/foresty"
CADDY_BIN="${HOME}/.local/bin/caddy"
LAUNCHD_PLIST="${HOME}/Library/LaunchAgents/com.foresty.caddy.plist"

info() { printf '\033[1;34m==> %s\033[0m\n' "$1"; }
warn() { printf '\033[1;33m==> %s\033[0m\n' "$1"; }

# --- Prerequisites ---
info "Checking prerequisites..."

if ! command -v go &> /dev/null; then
    info "Installing Go..."
    brew install go
fi
echo "  Go: $(go version)"

if ! brew list dnsmasq &>/dev/null; then
    info "Installing dnsmasq..."
    brew install dnsmasq
fi
echo "  dnsmasq: installed"

# --- dnsmasq for *.localhost (Safari doesn't resolve it natively) ---
info "Configuring dnsmasq for *.localhost..."
DNSMASQ_CONF="$(brew --prefix)/etc/dnsmasq.conf"
DNSMASQ_ENTRY="address=/localhost/127.0.0.1"
if ! grep -qF "$DNSMASQ_ENTRY" "$DNSMASQ_CONF" 2>/dev/null; then
    echo "$DNSMASQ_ENTRY" >> "$DNSMASQ_CONF"
    echo "  Added *.localhost wildcard to dnsmasq"
else
    echo "  *.localhost wildcard already configured"
fi

RESOLVER_FILE="/etc/resolver/localhost"
if [ ! -f "$RESOLVER_FILE" ]; then
    info "Creating macOS resolver for .localhost (requires sudo)..."
    sudo mkdir -p /etc/resolver
    echo "nameserver 127.0.0.1" | sudo tee "$RESOLVER_FILE" > /dev/null
fi
echo "  Resolver: $RESOLVER_FILE"

sudo brew services restart dnsmasq

if ! command -v xcaddy &> /dev/null; then
    info "Installing xcaddy..."
    go install github.com/caddyserver/xcaddy/cmd/xcaddy@latest
fi
echo "  xcaddy: installed"

if ! command -v node &> /dev/null; then
    warn "Node.js not found. Install it (needed for djb2.sh and config parsing)."
    exit 1
fi
echo "  Node: $(node --version)"

# --- Build custom Caddy ---
info "Building Caddy with hash-router module..."

mkdir -p "$(dirname "$CADDY_BIN")"

xcaddy build \
    --with github.com/johnsullivan/caddy-hash-router="$REPO_DIR/caddy-hash-router" \
    --output "$CADDY_BIN"

echo "  Built: $CADDY_BIN"
"$CADDY_BIN" version

# --- Config directories ---
info "Setting up config directories..."
mkdir -p "$FORESTY_CONFIG_DIR"
mkdir -p "${HOME}/.config/caddy"

if [[ ! -f "${FORESTY_CONFIG_DIR}/projects.toml" ]]; then
    echo 'projects = []' > "${FORESTY_CONFIG_DIR}/projects.toml"
    echo "  Created empty projects.toml"
else
    echo "  projects.toml already exists"
fi

# --- Generate Caddy config ---
info "Generating Caddy config..."
"$SCRIPT_DIR/generate-caddyfile.sh"

# --- Install launchd service ---
info "Installing launchd service..."

mkdir -p "$(dirname "$LAUNCHD_PLIST")"
cat > "$LAUNCHD_PLIST" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.foresty.caddy</string>
    <key>ProgramArguments</key>
    <array>
        <string>${CADDY_BIN}</string>
        <string>run</string>
        <string>--config</string>
        <string>${FORESTY_CONFIG_DIR}/caddy.json</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${FORESTY_CONFIG_DIR}/caddy.log</string>
    <key>StandardErrorPath</key>
    <string>${FORESTY_CONFIG_DIR}/caddy.err</string>
</dict>
</plist>
EOF

# Load the service
launchctl unload "$LAUNCHD_PLIST" 2>/dev/null || true
launchctl load "$LAUNCHD_PLIST"
echo "  Caddy service installed and started"

# --- Install dev script ---
info "Installing dev script..."

DEV_BIN="${HOME}/.local/bin/dev"
mkdir -p "$(dirname "$DEV_BIN")"
ln -sf "$SCRIPT_DIR/dev" "$DEV_BIN"
echo "  Linked: $DEV_BIN -> $SCRIPT_DIR/dev"

# Check if ~/.local/bin is in PATH
if ! echo "$PATH" | grep -q "${HOME}/.local/bin"; then
    warn "~/.local/bin is not in your PATH. Add it:"
    echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
fi

# --- Verify ---
info "Verifying..."

echo -n "  Caddy running: "
if pgrep -x caddy > /dev/null 2>&1; then
    echo "yes"
else
    warn "no — check: launchctl list | grep foresty"
fi

echo -n "  dev script: "
if command -v dev > /dev/null 2>&1; then
    echo "yes"
else
    echo "not in PATH (use full path: $DEV_BIN)"
fi

echo ""
info "Bootstrap complete!"
echo ""
echo "  Next steps:"
echo "    1. Register your projects:  dev add ~/personal/shmeppy"
echo "    2. Check status:            dev status"
echo "    3. Open in browser:          http://shmeppy.localhost"
