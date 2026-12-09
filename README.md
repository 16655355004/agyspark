# AgyDesk

面向 macOS 14+ 的 **Google Antigravity 官方 `agy` CLI 原生桌面客户端**（Swift 6 + SwiftUI + AppKit，零第三方依赖）。

## 合规与安全边界

- **100% 仅通过官方公开 `agy` CLI 接口交互**：
  - 核心对话引擎：`agy acp`（Agent Client Protocol stdio JSON-RPC 2.0，默认启用 `--sandbox`）
  - 辅助只读/管理命令：`agy --version`、`agy usage --json`、`agy conversations clean`
- **严禁越权**：绝不读取 Antigravity 私有凭据/Token，不探测未公开本地端口，不传 `--dangerously-skip-permissions`，始终支持交互式权限审批并尊重安全沙箱。

## 已实现功能（P0 MVP）

- **左侧工作区 & 历史会话**：最近目录切换（`NSOpenPanel`）、新建对话（`⌘N`）、基于 ACP `session/list` 与 `session/load` 完整回放历史对话（含独立 Thinking 与正文）、搜索与删除会话。
- **顶部可视化参数栏**：动态切换模型（展示官方 Gemini / Claude Logo 与品牌主题色）、动态思考深度（`thought_level` / `--effort`）、执行模式（`default` / `plan` / `accept-edits` / `auto`）、安全沙箱开关（`--sandbox`）、上下文窗口占用与只读 5h 额度状态。
- **流式主对话区**：20ms 合批流式 Markdown 渲染（支持标题、列表、表格、语法高亮代码块与一键复制，内置有界 `NSCache`）、独立可折叠 Thinking 卡片、紧凑工具调用胶囊、本轮改动文件清单（一键打开/Finder 定位）、合规权限审批条。
- **原生输入体验**：IME-safe `NSTextView`（中文输入法候选词回车不误发送、`Enter` 发送、`Shift+Enter` 换行、`⌘V` 直接粘贴剪贴板图片、拖拽文件/图片附带预览缩略图、`Esc` 或点击停止按钮通过 `session/cancel` 优雅中断）。
- **NotchIsland L1 联动**：通过 `flock` 文件锁 + 原子替换同步会话状态到 `~/Library/Application Support/NotchIsland/agy_status.json`，对话时自动联动顶部刘海流光与提醒胶囊；同时注册 `agydesk://` URL Scheme。

## 编译与运行

```bash
cd /Users/dwh/jisoo/AgyDesk
./build_app.sh
open AgyDesk.app
```
