# ThreadOK

[English](README.md)

**Codex 说做完了，你验过了吗？** ThreadOK 在 macOS 的 Codex 侧栏里，给每条本地对话加上一个 **「待验／已验」** 标签。

![演示：示例聊天标题旁的待验和已验标签](docs/images/sidebar-zh.png)

## 为什么做这个

一个任务经常要来回几轮。Codex 有时会说已经做完，自己点开一试，才发现还有功能没更新。并行开了几个对话之后，也很容易忘记哪些改动已经亲手验过。等问题重新冒出来，就得翻旧对话、找之前的分支，甚至再开一个对话重做一遍，白花时间和 token。

新对话出现在侧栏时会自动显示 **「待验」**。你亲自确认结果后，点一下就变成 **「已验」**。需要再检查时，点一下就能切回去。侧栏顶部的齿轮可以切换中文、英文或跟随 Codex，也能更换标签颜色。

## 安装

需要 **macOS 13 或更新版本**、带 Codex 的 [ChatGPT 桌面版](https://openai.com/chatgpt/desktop/)、**Node.js 22.13 或更新版本**和 **Xcode Command Line Tools**。使用 [Orbit 0.5.4](https://github.com/c0sc0s/CodexOrbit) 从源码安装。

在仓库根目录执行以下命令。已经装好 Orbit 0.5.4 的话，从 `npm ci` 那一行开始。

```sh
npm install --global @c0sc0s/orbit@0.5.4
orbit install
npm ci --prefix orbit-plugin
npm run build --prefix orbit-plugin
orbit plugin add ./orbit-plugin
bash scripts/build-orbit-launcher.sh --install
```

如果 Orbit 用的 Node 不在终端的 PATH 里，构建启动器时通过 `CODEX_ACCEPTANCE_ORBIT_NODE` 传入对应 Node 的绝对路径。启动器会签名供本机使用。

### 启动和验证

1. 从用户的「应用程序」文件夹打开 **ThreadOK Launcher**。把它拖进 Dock，以后点一下就能启动。
2. 如果 ChatGPT 已经打开，等手上的任务结束后点 **「重新打开」**。启动器会通过 macOS 打开 ChatGPT，再自动连接 Orbit。
3. 打开 Codex 侧栏，建一条本地测试对话。对话出现时应显示 **「待验」**。等 Codex 保存会话后，试着点 **「待验 → 已验 → 待验」**。

![演示：标签语言和颜色设置](docs/images/settings-zh.png)

如果没看到标签，先用 `orbit status` 看连接状态，再从 **ThreadOK Launcher** 打开 ChatGPT。新会话在 Codex 保存后即可点击标签。如果显示「重试」，等标题保存好再点一次。

### 交给 AI 帮你安装

在 AI 编程助手中打开克隆好的仓库，然后发送：

> 请按 README 的「安装」章节在这台 Mac 上安装 ThreadOK。先检查 macOS、ChatGPT、Node.js 和 Xcode Command Line Tools。如果已安装 Orbit 0.5.4，就复用现有安装。构建并注册插件，安装 ThreadOK Launcher，然后运行插件测试。保留正在运行的 ChatGPT 会话，并告诉我在哪里打开启动器。

## 工作原理

插件在本机读取 Codex 保存的新会话编号映射，并通过 Codex App Server 的标准输入输出，把验收状态写成聊天标题前缀。插件不会发起模型请求。标题的同步由 Codex 本身处理。

侧栏集成依赖桌面端的界面结构，ChatGPT 更新后可能需要适配。运行 `orbit plugin disable codex-acceptance` 可隐藏按钮，已经写入标题的验收状态仍可见。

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
