# ThreadOK

[简体中文](README.zh-CN.md)

**Mark which Codex chats you’ve personally verified.** ThreadOK adds a **Review / OK** badge next to each local chat in the Codex sidebar on macOS.

![Demo: a new chat shows Review, then switches to OK after a click](docs/images/demo-en.gif)

[Watch the 9-second demo (GIF)](docs/images/demo-en.gif?raw=true) · [Static screenshot](docs/images/sidebar-en.png)

## Why ThreadOK

Codex can report a task complete while the result still needs another pass. With several chats open, it’s easy to forget which changes you actually tried. When something turns out to be unfinished, you’re back to searching old chats, locating the right branch, or spending time and tokens doing the work again.

A new chat shows **Review** as soon as it appears in the sidebar. After checking the result yourself, click the badge to mark it **OK**. Click it again to put it back into **Review**. The gear at the top of the sidebar lets you choose English, Chinese, or the Codex language, and change the badge color.

## Install

You need **macOS 14+**, ChatGPT desktop with Codex, **Node.js 22.13+**, and the **Xcode Command Line Tools**. ThreadOK has been tested on **Apple Silicon**. [ChatGPT desktop requirements](https://help.openai.com/en/articles/9275200-downloading-the-chatgpt-macos-app)

On another platform, share this repository with your AI coding assistant to quickly prototype the same review workflow. The integration depends on what your platform’s Codex client supports.

Clone the repository, then run the installer.

```sh
git clone https://github.com/doublew6/ThreadOK.git
cd ThreadOK
bash scripts/install.sh
```

The script reuses an existing Orbit 0.5.4 installation or installs it for your account. It then registers the plugin and builds a launcher signed for local use. If Node is outside your PATH, set `CODEX_ACCEPTANCE_ORBIT_NODE` to the executable’s absolute path when running the installer. [Orbit 0.5.4](https://github.com/c0sc0s/CodexOrbit)

### Open and verify

1. Open **ThreadOK Launcher** from your user Applications folder. Drag it to the Dock for future launches.
2. If ChatGPT is already open, finish any active work before confirming **Reopen**. The launcher opens ChatGPT through macOS and connects Orbit automatically.
3. In Codex, open the sidebar. Try a local test chat. Its badge should show **Review** when the chat appears. Once Codex saves the conversation, click **Review → OK → Review**.

![Demo: language and color settings](docs/images/settings-en.png)

If the badges are missing, open ChatGPT from **ThreadOK Launcher** and check Orbit with `npm exec --yes --package=@c0sc0s/orbit@0.5.4 -- orbit status`. For a new chat, the badge becomes clickable once Codex has saved the conversation. If a rename returns **Retry**, wait for the title to finish saving and try again.

### Restore labels automatically when Codex launches

After installing the launcher, run `bash scripts/auto-reopen.sh enable` from the repository to restore labels after updates. Run `bash scripts/auto-reopen.sh always` to restore labels after manual restarts of the same build too. When you open Codex from its icon, the window briefly closes and opens again with ThreadOK. macOS starts the monitor automatically at login, including after a computer restart. In `always` mode, the monitor also checks for Codex windows restored before it started, allowing up to five minutes for the delayed startup after a reboot. Use `bash scripts/auto-reopen.sh disable` to turn this off.

### Install with a coding agent

Open the cloned repository in your agent and paste:

> Install ThreadOK from this checkout. Check the prerequisites in the Install section, then run `bash scripts/install.sh`. Leave any active ChatGPT session open and tell me where to find ThreadOK Launcher.

## How it works

ThreadOK’s badge is attached to a local Codex chat. The plugin reads new-chat ID mappings from Codex’s local settings database and saves the review status as a prefix through the local Codex App Server over standard input/output. The plugin starts no model turns. Codex handles any title synchronization.

The sidebar integration relies on UI details that can change with a desktop update. To remove the badges, run `npm exec --yes --package=@c0sc0s/orbit@0.5.4 -- orbit plugin disable codex-acceptance`. Saved review prefixes stay in the chat titles.

### Local debug port

ThreadOK Launcher starts ChatGPT with a debug port at `127.0.0.1:9341` so Orbit can add the sidebar badges. The port is bound to this Mac. Other processes on the same Mac can connect without authenticating and may be able to inspect or interact with the app while the port is open. Use the launcher on a trusted Mac and keep the port bound to loopback.

To close the port, quit ChatGPT with **⌘Q**. To resume a standard session, open the ChatGPT app directly from Applications.

## Development

```sh
npm test --prefix orbit-plugin
CODEX_ACCEPTANCE_TEST_CLI="/absolute/path/to/codex" npm test --prefix orbit-plugin
```

The optional second command exercises title updates through a real Codex CLI in a temporary Codex home. The tests cover new chat badges, saved ID mapping, clicking Review/OK, same-title chats, remote exclusions, and Chinese/English settings.

- [Orbit extension](orbit-plugin/) and [macOS launcher build](scripts/build-orbit-launcher.sh)
- [Legacy menu bar companion](docs/legacy-companion.md)

ThreadOK is an independent project. [MIT license](LICENSE).
