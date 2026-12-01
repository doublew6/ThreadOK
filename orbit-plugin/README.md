# ThreadOK for Orbit

A bilingual switch next to each local chat title in the original Codex sidebar. Click the control to alternate between pending review and accepted. Status is saved through the Codex App Server as a title prefix. The extension does not start any model turns.

Build with Node.js 22.13 or later, then install using Orbit 0.5.4.

```sh
npm ci
npm run build
orbit plugin add .
```

Open Codex with ThreadOK Launcher. The [English guide](../README.md) and [中文指南](../README.zh-CN.md) cover launcher setup, settings, and verification.
