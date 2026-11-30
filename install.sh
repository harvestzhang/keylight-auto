#!/bin/bash
# Builds keylight-auto and installs it as a LaunchAgent for the current user.
# Re-run after pulling changes. Override settings at install time, e.g.:
#   KEYLIGHT_HOST=10.0.0.50 KEYLIGHT_CAMERAS="C920,Brio" ./install.sh
set -euo pipefail

cd "$(dirname "$0")"
host="${KEYLIGHT_HOST:-10.7.7.33}"
cameras="${KEYLIGHT_CAMERAS:-C920}"
app="$HOME/Library/Application Support/KeylightAuto"
plist="$HOME/Library/LaunchAgents/local.keylight-auto.plist"
label="gui/$(id -u)/local.keylight-auto"

mkdir -p "$app" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
[ "$PWD" -ef "$app" ] || cp keylight-auto.swift "$app/"  # skip when run from the install dir itself
swiftc -O "$app/keylight-auto.swift" -o "$app/keylight-auto"

sed -e "s#__HOME__#$HOME#g" \
    -e "s#__KEYLIGHT_HOST__#$host#g" \
    -e "s#__KEYLIGHT_CAMERAS__#$cameras#g" \
    local.keylight-auto.plist > "$plist"
plutil -lint -s "$plist"

launchctl bootout "$label" 2>/dev/null || true
# bootout returns before the job is gone; bootstrap fails until it is.
for _ in $(seq 20); do launchctl print "$label" >/dev/null 2>&1 || break; sleep 0.25; done
launchctl bootstrap "gui/$(id -u)" "$plist"

echo "installed: light=$host cameras=$cameras"
"$app/keylight-auto" --status
