# AGYSpark (AgyDesk)

面向 macOS 14+ 的 **多引擎 AI 编程与协同审查原生桌面客户端**（Swift 6 + SwiftUI + AppKit，零第三方依赖），严格通过各家官方 CLI 协议驱动 **Gemini / Claude / OpenAI Codex**，支持单引擎对话与多引擎互相指挥、执行与代码审查闭环。

## 合规与安全边界

- **100% 仅通过官方公开 CLI 接口交互**：
  - Antigravity 引擎：`agy acp`（Agent Client Protocol stdio JSON-RPC 2.0，默认 `--sandbox`），以及只读命令 `agy --version`、`agy usage --json`、`agy conversations clean`
  - OpenAI Codex 引擎：`codex exec --json` / `codex exec resume --json`（支持 `read-only` / `workspace-write` 沙箱隔离）
  - Anthropic Claude Code 引擎：`claude -p --output-format stream-json --verbose`（支持 `--resume` 与 `--permission-mode`）
- **严禁越权**：绝不读取私有凭据/Token，不探测未公开本地端口，不传 `--dangerously-skip-permissions` 或 `--dangerously-bypass-approvals-and-sandbox`，始终尊重安全沙箱与交互式审批。

## 核心功能（v0.3.1）

- **Grok 风格「小团子议事厅」多引擎协同（`⇧⌘L` / `/collab`）**：
  - 开启多引擎联动后自动切换为动态三团子舞台（暖橘蛋 Claude · 翠绿云 Codex · 紫蓝球 Gemini），会自然呼吸眨眼、眼神实时追踪发言者、头顶弹出动态聊天气泡、达成一致后变成 `^ ^` 开心笑眼庆祝。
  - 彻底告别传统一问一答刷屏墙：小团子们在内部自动完成**互相提问挑刺 / 分工编码 / Diff 交叉审查**，完成后内部讨论自动折叠，只把干净完整的**「最终交付结果」卡片**与合并改动文件交给你。

- **多引擎原生接入与统一切换**：
  - 顶部统一引擎/模型选择器，支持在 **Antigravity (Gemini / Claude)**、**OpenAI Codex CLI** 与 **Claude Code CLI** 之间一键切换，自动适配 NVM / Homebrew 路径并在侧边栏底部实时展示本机各 CLI 就绪状态。
- **多引擎协同编排与互相审查闭环（`⇧⌘L` / `/collab`）**：
  - 支持三种协同模式：**「指挥 → 执行 → 审查闭环」**、**「直接执行 → 交叉审查」**、**「双引擎平行会诊」**。
  - 自由指定**主控/审查官**与**主力开发/执行方**（如 Gemini 控 Codex、Codex 审 Gemini、Gemini ⇄ Claude 等），支持 **`⇧⌘X` / `/swap` 一键互换角色**。
  - 执行完成后自动提取工作区 `git diff` 送审，依据结构化裁决（`APPROVE` / `REQUEST_CHANGES`）自动打回返工（支持最大轮次熔断 1~4 轮），并在执行前自动创建非破坏性 Git 快照。
  - 任意单条助手回复底部均支持一键 **「交叉审查」**，由另一可用引擎独立复核结论与改动。
- **内联 Git Diff 审阅与快照回滚（`⇧⌘D` / `/diff`）**：
  - 侧滑式 Git Diff 面板：展示分支名、增删行统计、彩色 Unified Diff、单文件撤销、非破坏性 Git 快照（Checkpoints）一键回滚，以及 **一键送审当前 Diff（`/review`）**。
- **多标签页会话（`⌘T` / `⌘W`）**：
  - 支持在窗口内并行维护多个标签页，各自保留独立引擎、工作区、草稿、联动配置与对话上下文。
- **增强型流式对话与原生输入体验**：
  - 20ms 合批流式 Markdown 渲染、可折叠 Thinking 卡片、**可点击展开参数与输出的工具调用胶囊**、联动交接卡片（Handoff Card）、改动文件清单。
  - IME-safe `NSTextView`：支持 `/` 动态斜杠命令面板（自动合并内置命令与 ACP 服务端命令）、**`@` 工作区文件模糊补全与 `@git-diff` 上下文注入**、`⌘V` 粘贴图片、文件拖拽与 `Esc` 一键优雅中断所有子进程。
- **NotchIsland L1 联动与原生自动更新**：
  - 通过 `flock` 文件锁 + 原子替换同步单引擎及多引擎联动阶段状态到 `~/Library/Application Support/NotchIsland/agy_status.json`，同时注册 `agyspark://` 与 `agydesk://` URL Scheme。
  - 内置零依赖原生自更新引擎（复用 NotchIsland 同源架构）：自动查询 GitHub Releases、后台无隔离属性下载、强制 CryptoKit SHA-256 + `codesign` 证书签名双重校验，支持一键原子替换并重启。

## 编译与打包

```bash
cd /Users/dwh/jisoo/AgyDesk
./build_app.sh          # 编译签名并自动同步覆盖 /Applications/AGYSpark.app
./package_release.sh    # 生成 DMG / ZIP / SHA-256 安装包
open /Applications/AGYSpark.app
```
