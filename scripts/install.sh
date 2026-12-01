#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
orbit_version="0.5.4"
orbit_home="$HOME/Library/Application Support/Orbit"

fail() {
  printf 'ThreadOK: %s\n' "$1" >&2
  exit 1
}

[[ "$(uname -s)" == Darwin ]] || fail "This installer requires macOS."
macos_version="$(/usr/bin/sw_vers -productVersion)"
[[ "${macos_version%%.*}" -ge 14 ]] || fail "Install macOS 14 or later to use ChatGPT with Codex."
/usr/bin/xcode-select -p >/dev/null 2>&1 &&
  /usr/bin/xcrun --find swiftc >/dev/null 2>&1 ||
  fail "Install Xcode Command Line Tools with xcode-select --install, then rerun this script."

chatgpt_installed=false
for app in /Applications/Codex.app "$HOME/Applications/Codex.app" /Applications/ChatGPT.app; do
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)"
  if [[ "$bundle_id" == com.openai.codex ]]; then
    chatgpt_installed=true
    break
  fi
done
[[ "$chatgpt_installed" == true ]] ||
  fail "Install the ChatGPT desktop app with Codex in /Applications first."

orbit_node="${CODEX_ACCEPTANCE_ORBIT_NODE:-$(command -v node || true)}"
if [[ "$orbit_node" != /* || ! -x "$orbit_node" ]] || ! "$orbit_node" -e '
const [major, minor] = process.versions.node.split(".").map(Number);
process.exit(major > 22 || (major === 22 && minor >= 13) ? 0 : 1);
'; then
  fail "Use Node.js 22.13 or later with npm on PATH, or set CODEX_ACCEPTANCE_ORBIT_NODE to its absolute path."
fi
export PATH="$(dirname "$orbit_node"):$PATH"
command -v npm >/dev/null || fail "Install npm alongside Node.js, then rerun this script."
if [[ -n "${ORBIT_HOME:-}" && "$ORBIT_HOME" != "$orbit_home" ]]; then
  fail "ThreadOK Launcher uses the standard Orbit location. Run the installer with ORBIT_HOME unset."
fi
if [[ "${ORBIT_CDP_PORT:-9341}" != 9341 ]]; then
  fail "ThreadOK Launcher uses Orbit's standard port 9341. Run the installer with ORBIT_CDP_PORT unset."
fi

orbit() {
  ORBIT_HOME="$orbit_home" ORBIT_CDP_PORT=9341 npm exec --yes --package="@c0sc0s/orbit@$orbit_version" -- orbit "$@"
}

installed_plugin_state() {
  orbit plugin list --json | "$orbit_node" -p '
const plugins = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
const current = plugins.find((plugin) => plugin.id === "codex-acceptance");
current?.version === process.argv[1] ? (current.enabled ? "ready" : "disabled") : "install"
' "$plugin_version"
}

cd "$project_dir"
printf 'Checking Orbit %s…\n' "$orbit_version"
orbit_status="$(orbit status --json)"
active_version="$("$orbit_node" -p '
const state = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
state.installed ? state.runtime.version : "missing"
' <<< "$orbit_status")"
case "$active_version" in
  missing) orbit install --json ;;
  "$orbit_version") printf 'Using existing Orbit %s.\n' "$orbit_version" ;;
  *) fail "Orbit $active_version is installed. ThreadOK currently requires Orbit $orbit_version." ;;
esac

plugin_version="$("$orbit_node" -p 'require("./orbit-plugin/orbit-plugin.json").version')"
plugin_state="$(installed_plugin_state)"
if [[ "$plugin_state" == install ]]; then
  npm ci --prefix orbit-plugin --no-audit --no-fund
  npm run build --prefix orbit-plugin
  orbit plugin add ./orbit-plugin --json
  plugin_state="$(installed_plugin_state)"
fi
case "$plugin_state" in
  ready) printf 'ThreadOK %s is enabled.\n' "$plugin_version" ;;
  disabled) orbit plugin enable codex-acceptance --json ;;
  *) fail "Orbit did not register ThreadOK $plugin_version." ;;
esac

CODEX_ACCEPTANCE_ORBIT_NODE="$orbit_node" bash scripts/build-orbit-launcher.sh --install
printf 'Open ThreadOK Launcher from your Applications folder.\n'
