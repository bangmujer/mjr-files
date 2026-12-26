#!/bin/sh
# MJR Files desktop agent — macOS installer.
#
# What it does:
#   1. Copies mjr_agent.py to ~/.mjr-agent/
#   2. Writes ~/.mjr-agent/config.json (asks relay URL + agent token
#      unless a config already exists or env vars are set)
#   3. Installs a launchd LaunchAgent so the agent starts at login
#      and restarts if it crashes.
#
# Usage:
#   sh install-macos.sh
#   MJR_AGENT_RELAY=wss://relay.example.com/agent \
#   MJR_AGENT_TOKEN=<agent-token> MJR_AGENT_NAME="MacBook" \
#       sh install-macos.sh
#
# The token is passed to the agent via the environment, never as a
# command-line argument, and is stored only in config.json (chmod 600).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
AGENT_DIR="$HOME/.mjr-agent"
PLIST_SRC="$SCRIPT_DIR/com.bangmujer.mjr-agent.plist"
PLIST_DST="$HOME/Library/LaunchAgents/com.bangmujer.mjr-agent.plist"
LABEL="com.bangmujer.mjr-agent"

PYTHON=$(command -v python3 || true)
if [ -z "$PYTHON" ]; then
    echo "python3 not found. Install it first (xcode-select --install" >&2
    echo "or https://www.python.org/downloads/macos/), then re-run." >&2
    exit 1
fi

mkdir -p "$AGENT_DIR"
cp "$SCRIPT_DIR/mjr_agent.py" "$AGENT_DIR/mjr_agent.py"
chmod 700 "$AGENT_DIR"

if [ -f "$AGENT_DIR/config.json" ] && [ -z "${MJR_AGENT_TOKEN:-}" ]; then
    echo "Existing config kept: $AGENT_DIR/config.json"
    echo "(set MJR_AGENT_RELAY + MJR_AGENT_TOKEN to overwrite it)"
else
    RELAY=${MJR_AGENT_RELAY:-}
    if [ -z "$RELAY" ]; then
        printf 'Relay URL (wss://host/agent): '
        read -r RELAY
    fi
    TOKEN=${MJR_AGENT_TOKEN:-}
    if [ -z "$TOKEN" ]; then
        printf 'Agent token (input hidden): '
        stty -echo 2>/dev/null || true
        read -r TOKEN
        stty echo 2>/dev/null || true
        printf '\n'
    fi
    NAME=${MJR_AGENT_NAME:-$(hostname -s)}
    MJR_AGENT_RELAY="$RELAY" MJR_AGENT_TOKEN="$TOKEN" \
        MJR_AGENT_NAME="$NAME" \
        "$PYTHON" "$AGENT_DIR/mjr_agent.py" --init
    unset TOKEN
fi

# Install the LaunchAgent with this machine's paths baked in.
mkdir -p "$HOME/Library/LaunchAgents"
sed -e "s|__HOME__|$HOME|g" -e "s|__PYTHON__|$PYTHON|g" \
    "$PLIST_SRC" > "$PLIST_DST"

# (Re)load it: bootout first so re-running the installer upgrades.
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
if launchctl bootstrap "gui/$(id -u)" "$PLIST_DST" 2>/dev/null; then
    launchctl kickstart -k "gui/$(id -u)/$LABEL" 2>/dev/null || true
else
    # Older macOS fallback.
    launchctl unload "$PLIST_DST" 2>/dev/null || true
    launchctl load "$PLIST_DST"
fi

echo
echo "Installed. Agent log:  $AGENT_DIR/agent.log"
echo "Audit log:             $AGENT_DIR/audit.log"
echo "Check device info:     $PYTHON $AGENT_DIR/mjr_agent.py --check"
echo "Stop:                  launchctl bootout gui/$(id -u)/$LABEL"
echo "Uninstall:             launchctl bootout gui/$(id -u)/$LABEL &&"
echo "                       rm $PLIST_DST && rm -rf $AGENT_DIR"
echo
echo "Next: open MJR Files, add the relay URL + APP token (not the"
echo "agent token), and this Mac should appear under Devices."
