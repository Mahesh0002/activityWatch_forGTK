#!/usr/bin/env bash
# Cleanly restart Quickshell ii.
# Uses pgrep -x (exact process name) so it never matches its own shell command.
set -e

pkill -x qs 2>/dev/null || true
sleep 2

# Force kill if any survived
pgrep -x qs > /dev/null 2>&1 && { pkill -9 -x qs 2>/dev/null || true; sleep 1; }

# Launch from home so shell-spawned apps (file manager, terminals) inherit
# $HOME instead of this project directory.
cd "$HOME"

setsid qs -c ii > /tmp/quickshell.log 2>&1 < /dev/null &
sleep 3

COUNT=$(pgrep -xc qs 2>/dev/null || echo 0)
echo "Quickshell instances: $COUNT"
pgrep -ax qs 2>/dev/null || true
