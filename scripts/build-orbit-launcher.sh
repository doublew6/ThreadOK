#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
app_name="ThreadOK Launcher.app"
app="$project_dir/dist/$app_name"
orbit_node="${CODEX_ACCEPTANCE_ORBIT_NODE:-$(command -v node || true)}"
if [[ "$orbit_node" != /* || ! -x "$orbit_node" ]] || ! "$orbit_node" -e '
const [major, minor] = process.versions.node.split(".").map(Number);
process.exit(major > 22 || (major === 22 && minor >= 13) ? 0 : 1);
'; then
  echo "Set CODEX_ACCEPTANCE_ORBIT_NODE to the absolute path to your Orbit Node.js (22.13 or later)." >&2
  exit 1
fi

destination="$HOME/Applications/$app_name"
if [[ ${1-} == --install && -e "$destination" ]] &&
   [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null || true)" != app.codexacceptance.launcher ]]; then
  echo "An unrelated application occupies $destination." >&2
  exit 1
fi

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
target="$(uname -m)-apple-macos13.0"
xcrun swiftc -sdk "$sdk" -target "$target" -parse-as-library -O \
  "$project_dir/packaging/OrbitLauncher.swift" "$project_dir/packaging/CodexUpdateMonitor.swift" \
  -o "$app/Contents/MacOS/OrbitLauncher"
install -m 0644 "$project_dir/packaging/OrbitLauncher.plist" "$app/Contents/Info.plist"
icon_workdir="$(mktemp -d "${TMPDIR:-/tmp}/threadok-icon.XXXXXXXX")"
trap 'rm -r "$icon_workdir"' EXIT
iconset="$icon_workdir/Acceptance.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  /usr/bin/sips -z "$size" "$size" "$project_dir/packaging/Acceptance.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  /usr/bin/sips -z "$((size * 2))" "$((size * 2))" "$project_dir/packaging/Acceptance.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$app/Contents/Resources/Acceptance.icns"
printf '%s\n' "$orbit_node" > "$app/Contents/Resources/orbit-node.txt"
/usr/bin/codesign --force --sign - "$app" >&2
/usr/bin/codesign --verify --strict "$app"

if [[ ${1-} == --install ]]; then
  "$app/Contents/MacOS/OrbitLauncher" --check >&2
  mkdir -p "$HOME/Applications"
  /usr/bin/ditto "$app" "$destination"
  /usr/bin/codesign --verify --strict "$destination"
  app="$destination"
fi
printf '%s\n' "$app"
