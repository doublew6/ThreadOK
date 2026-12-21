# ThreadOK

[English](README.md)

**Codex 说做完了，你验过了吗？** ThreadOK 在 macOS 的 Codex 侧栏里，给每条本地对话加上一个 **「待验／已验」** 标签。

![演示：新对话显示待验，点击后切换成已验](docs/images/demo-zh.gif)

[播放 9 秒演示（GIF）](docs/images/demo-zh.gif?raw=true) · [静态截图](docs/images/sidebar-zh.png)

## 为什么做这个

一个任务经常要来回几轮。Codex 有时会说已经做完，自己点开一试，才发现还有功能没更新。并行开了几个对话之后，也很容易忘记哪些改动已经亲手验过。等问题重新冒出来，就得翻旧对话、找之前的分支，甚至再开一个对话重做一遍，白花时间和 token。

新对话出现在侧栏时会自动显示 **「待验」**。你亲自确认结果后，点一下就变成 **「已验」**。需要再检查时，点一下就能切回去。侧栏顶部的齿轮可以切换中文、英文或跟随 Codex，也能更换标签颜色。

## 安装

需要 **macOS 14 或更新版本**、带 Codex 的 ChatGPT 桌面版、**Node.js 22.13 或更新版本**和 **Xcode Command Line Tools**。ThreadOK 目前实测的是 **Apple Silicon**。 [ChatGPT 桌面版系统要求](https://help.openai.com/en/articles/9275200-downloading-the-chatgpt-macos-app)

如果你用的是其他平台，可以把这个仓库发给 AI 编程助手，借它快速做一个同样的验收功能。具体集成方式取决于该平台的 Codex 客户端支持哪些接口。

克隆仓库后，运行安装脚本。

```sh
git clone https://github.com/doublew6/ThreadOK.git
cd ThreadOK
bash scripts/install.sh
```

脚本会复用已有的 Orbit 0.5.4，或为当前用户安装这个版本，然后注册插件、构建启动器并签名供本机使用。如果 Node 不在终端的 PATH 里，运行脚本时通过 `CODEX_ACCEPTANCE_ORBIT_NODE` 传入对应 Node 的绝对路径。 [Orbit 0.5.4](https://github.com/c0sc0s/CodexOrbit)

### 启动和验证

1. 从用户的「应用程序」文件夹打开 **ThreadOK Launcher**。把它拖进 Dock，以后点一下就能启动。
2. 如果 ChatGPT 已经打开，等手上的任务结束后点 **「重新打开」**。启动器会通过 macOS 打开 ChatGPT，再自动连接 Orbit。
3. 打开 Codex 侧栏，建一条本地测试对话。对话出现时应显示 **「待验」**。等 Codex 保存会话后，试着点 **「待验 → 已验 → 待验」**。

![演示：标签语言和颜色设置](docs/images/settings-zh.png)

如果没看到标签，先从 **ThreadOK Launcher** 打开 ChatGPT，再用 `npm exec --yes --package=@c0sc0s/orbit@0.5.4 -- orbit status` 查看连接状态。新会话在 Codex 保存后即可点击标签。如果显示「重试」，等标题保存好再点一次。

### 启动后自动恢复标签

安装启动器后，可在仓库里运行 `bash scripts/auto-reopen.sh enable`，让 Codex 更新后的首次启动自动接回 ThreadOK。希望手动重启同一版本也恢复标签时，运行 `bash scripts/auto-reopen.sh always`。从 Codex 图标打开时，窗口会短暂关闭，再带着标签自动打开。macOS 会在登录时自动启动监听器，包括电脑重启后的首次登录。`always` 模式还会补查电脑重启后先于监听器打开的 Codex，允许最多五分钟的启动间隔。运行 `bash scripts/auto-reopen.sh disable` 可关闭。

### 交给 AI 帮你安装

在 AI 编程助手中打开克隆好的仓库，然后发送：

> 请从这个仓库安装 ThreadOK。先检查 README「安装」章节的系统和工具要求，然后运行 `bash scripts/install.sh`。保留正在运行的 ChatGPT 会话，并告诉我在哪里打开 ThreadOK Launcher。

## 工作原理

插件在本机读取 Codex 保存的新会话编号映射，并通过 Codex App Server 的标准输入输出，把验收状态写成聊天标题前缀。插件不会发起模型请求。标题的同步由 Codex 本身处理。

侧栏集成依赖桌面端的界面结构，ChatGPT 更新后可能需要适配。运行 `npm exec --yes --package=@c0sc0s/orbit@0.5.4 -- orbit plugin disable codex-acceptance` 可隐藏按钮，已经写入标题的验收状态仍可见。

### 本机调试端口

ThreadOK Launcher 启动 ChatGPT 时会开启调试端口 `127.0.0.1:9341`，供 Orbit 添加侧栏标签。端口只在这台 Mac 上监听。端口开启期间，同一台 Mac 上的其他进程无需认证即可连接，可能读取应用界面内容或操作应用。请在可信的 Mac 上使用启动器，并保持端口仅绑定本机。

按 **⌘Q** 退出 ChatGPT 即可关闭端口。要恢复普通启动，从「应用程序」直接打开 ChatGPT。

## 开发和测试

```sh
npm test --prefix orbit-plugin
CODEX_ACCEPTANCE_TEST_CLI="/absolute/path/to/codex" npm test --prefix orbit-plugin
```

第二条命令可选，用真实 Codex CLI 在临时目录验证标题更新。测试覆盖新建对话、正式编号映射、点击切换状态、同名对话、跳过远端对话和双语设置。

- [Orbit 扩展](orbit-plugin/)和 [macOS 启动器构建脚本](scripts/build-orbit-launcher.sh)
- [早期菜单栏版本](docs/legacy-companion.md)

ThreadOK 是独立项目。[MIT 许可证](LICENSE)。
