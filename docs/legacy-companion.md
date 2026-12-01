# Legacy menu bar companion

A small macOS menu bar app for marking existing Codex chats as pending review or accepted.

Click the switch beside a chat title to change its prefix in Codex. The rest of the title stays intact. Click the chat name to open its original conversation.

## Install and run

You need macOS 13 or later, a recent ChatGPT desktop app with Codex, and Swift 5.9 or later to build from source.

```sh
./scripts/build-app.sh
open "dist/Codex Acceptance.app"
```

Look for the circled checkmark in the Mac menu bar. The window lists up to 40 recent local Codex chats. The **中文 / English** picker sets the label language for your next change. An unmarked chat starts with the switch off. Switching an accepted chat off writes the pending-review prefix.

With Codex in the foreground, the latest new local chat gets a small panel next to the Codex window after it has a saved title. This usually follows the first message. The switch applies to the chat named in the panel, even if you have navigated to another conversation. The panel uses the macOS light or dark appearance and leaves keyboard focus in Codex.

To keep it in Applications, quit the app, move the built bundle into Applications in Finder, then open that copy. For an update, quit the installed copy before replacing it with the newly built bundle.

The app uses the Codex CLI bundled with ChatGPT when available and can also use an installed standalone CLI. Opening a chat from the list requires the desktop app. If Codex only has a conversation preview and has yet to save a title, name the chat in Codex to enable its switch. Set `CODEX_ACCEPTANCE_CODEX_PATH` in the app process environment to use a different executable. Compatibility was verified on Apple Silicon with ChatGPT 26.1120.50957 and its bundled Codex CLI.

The menu bar window is separate from the Codex sidebar. The title prefix appears in Codex itself. Rename and list requests use the [Codex App Server](https://learn.chatgpt.com/docs/app-server) over local standard input and output. The app requests no model turns, sends no analytics, and stores the selected interface language locally. Titles are stored by Codex. Any sync of those titles is handled by Codex.

The build script signs the app for local use. This build is available as source and a local app bundle. It has yet to be notarized for public distribution.

## Tests

```sh
swift test
CODEX_ACCEPTANCE_TEST_CLI="$(command -v codex)" swift test
```

The second command also verifies title updates against the actual CLI in a temporary Codex home. The fixture does not start a model turn.

## 中文

Codex 验收是一个 macOS 菜单栏小工具。菜单栏里找到圆圈勾号，每条聊天标题左边有一个合并的验收开关。点击开关或状态文字，Codex 里的原标题会加上或更新 `【待验收】`、`【已验收】` 前缀。点任务标题可回到原对话。

运行上面的构建命令即可在本机使用。弹窗底部可切换中文和英文，下一次操作会用所选语言写入前缀。尚未标记的聊天默认显示为关闭，点击后标为已验收，再点一次写入待验收。

Codex 在前台时，最近新建的聊天保存标题后会自动出现一个小浮层。通常要在发出第一条消息之后才有标题。开关更新浮层里显示的聊天，配色跟随 macOS 明暗模式，键盘焦点留在 Codex。
