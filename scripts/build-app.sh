#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"

swift build -c release >&2
binary_dir="$(swift build -c release --show-bin-path)"
app="$project_dir/dist/Codex Acceptance.app"

mkdir -p "$app/Contents/MacOS"
install -m 0755 "$binary_dir/CodexAcceptance" "$app/Contents/MacOS/CodexAcceptance"
install -m 0644 "$project_dir/packaging/Info.plist" "$app/Contents/Info.plist"
codesign --force --sign - "$app" >&2
printf '%s\n' "$app"
