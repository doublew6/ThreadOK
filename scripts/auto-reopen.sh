#!/bin/bash
set -euo pipefail

label=app.codexacceptance.update-monitor
domain="gui/$(id -u)"
service="$domain/$label"
agent="$HOME/Library/LaunchAgents/$label.plist"
app="$HOME/Applications/ThreadOK Launcher.app"
launcher="$app/Contents/MacOS/OrbitLauncher"

mode="${1:-status}"
case "$mode" in
  enable|always)
    watch=--watch-updates
    minimum_build=3
    minimum_version=0.1.2
    if [[ "$mode" == always ]]; then
      watch=--watch-launches
      minimum_build=6
      minimum_version=0.1.5
    fi
    version=$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" 2>/dev/null || true)
    if [[ ! -x "$launcher" || ! "$version" =~ ^[0-9]+$ || "$version" -lt "$minimum_build" ]]; then
      echo "Install ThreadOK Launcher $minimum_version or later first." >&2
      exit 1
    fi
    "$launcher" --check
    mkdir -p "$(dirname "$agent")"
    temp=$(mktemp "$agent.XXXXXXXX")
    trap 'rm -f "$temp"' EXIT
    /usr/bin/plutil -create xml1 "$temp"
    /usr/bin/plutil -insert Label -string "$label" "$temp"
    /usr/bin/plutil -insert ProgramArguments -array "$temp"
    /usr/bin/plutil -insert ProgramArguments.0 -string "$launcher" "$temp"
    /usr/bin/plutil -insert ProgramArguments.1 -string "$watch" "$temp"
    /usr/bin/plutil -insert RunAtLoad -bool true "$temp"
    /usr/bin/plutil -insert KeepAlive -bool true "$temp"
    /usr/bin/plutil -insert LimitLoadToSessionType -string Aqua "$temp"
    /usr/bin/plutil -lint -s "$temp"
    /bin/launchctl enable "$service"
    if /bin/launchctl print "$service" >/dev/null 2>&1; then
      if cmp -s "$temp" "$agent"; then
        /bin/launchctl kickstart -k "$service"
        echo "ThreadOK automatic reopen enabled ($mode)."
        exit 0
      fi
      /bin/launchctl bootout "$service"
    fi
    mv "$temp" "$agent"
    for attempt in 1 2 3; do
      if /bin/launchctl bootstrap "$domain" "$agent"; then
        echo "ThreadOK automatic reopen enabled ($mode)."
        exit 0
      fi
      if [[ "$attempt" != 3 ]]; then sleep 1; fi
    done
    exit 1
    ;;
  disable)
    if /bin/launchctl print "$service" >/dev/null 2>&1; then
      /bin/launchctl bootout "$service"
    fi
    rm -f "$agent"
    echo "ThreadOK automatic reopen disabled."
    ;;
  status)
    /bin/launchctl print "$service"
    ;;
  *)
    echo "Usage: bash scripts/auto-reopen.sh [enable|always|disable|status]" >&2
    exit 2
    ;;
esac
