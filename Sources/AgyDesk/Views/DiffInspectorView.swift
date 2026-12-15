import AppKit
import SwiftUI

/// Antigravity-style Right Side Pane hosting 3 tabs:
/// - Changes (Unified Git Diff + AI Code Review + Single-file revert)
/// - Files (Quick searchable workspace file explorer with open & `@` insert)
/// - Snapshots (Non-destructive Git Checkpoints with one-click rollback)
struct DiffInspectorView: View {
    @ObservedObject var state: AppState
    @State private var activeSection: Section = .diff
    @State private var fileFilterText: String = ""
    @State private var confirmRevertFile: String?
    @State private var confirmRestoreCheckpoint: GitCheckpoint?
    @State private var copiedDiff = false
    @State private var verifyCmdDraft: String = ""
    @State private var selectedRulePath: String? = nil
    @State private var ruleEditorText: String = ""
    @State private var ruleSavedBanner: Bool = false

    enum Section: String, CaseIterable {
        case diff = "Changes"
        case files = "Files"
        case checkpoints = "Snapshots"
        case rules = "Rules"
    }

    private var filteredWorkspaceFiles: [WorkspaceFileEntry] {
        let q = fileFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return state.workspaceFiles }
        return state.workspaceFiles.filter {
            $0.fileName.localizedCaseInsensitiveContains(q)
                || $0.relativePath.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.8)

            sectionSwitcher
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

            switch activeSection {
            case .diff:
                if !state.gitStatus.isGitRepo {
                    nonGitEmptyView
                } else {
                    diffContentView
                }
            case .files:
                filesBrowserView
            case .checkpoints:
                checkpointsView
            case .rules:
                rulesAndVerifyView
            }
        }
        .frame(width: 392)
        .onAppear {
            verifyCmdDraft = state.verifyCommand
            loadInitialRuleSelection()
        }
        .onChange(of: state.verifyCommand) { _, newCmd in
            verifyCmdDraft = newCmd
        }
        .onChange(of: state.projectRuleFiles) { _, _ in
            // Sync selection whenever workspace rules finish loading asynchronously
            if let current = selectedRulePath,
               state.projectRuleFiles.contains(where: { $0.fullPath == current }) {
                return
            }
            loadInitialRuleSelection()
        }
        .background(DeskTheme.sidebarBackground)
        .overlay(alignment: .leading) {
            Rectangle().fill(DeskTheme.hairline).frame(width: 0.8)
        }
        .confirmationDialog(
            "确认撤销该文件的未提交改动？",
            isPresented: Binding(
                get: { confirmRevertFile != nil },
                set: { if !$0 { confirmRevertFile = nil } }
            ),
            presenting: confirmRevertFile
        ) { path in
            Button("确认撤销 \(URL(fileURLWithPath: path).lastPathComponent)", role: .destructive) {
                state.revertGitFile(path)
            }
            Button("取消", role: .cancel) {}
        } message: { path in
            Text("将恢复 \(path) 至 HEAD 状态（未跟踪的新文件将被删除）。")
        }
        .confirmationDialog(
            "确认回滚工作区至历史快照？",
            isPresented: Binding(
                get: { confirmRestoreCheckpoint != nil },
                set: { if !$0 { confirmRestoreCheckpoint = nil } }
            ),
            presenting: confirmRestoreCheckpoint
        ) { cp in
            Button("回滚至「\(cp.label)」", role: .destructive) {
                state.restoreCheckpoint(cp)
            }
            Button("取消", role: .cancel) {}
        } message: { cp in
            Text("将通过 `git checkout \(cp.commitOrStashRef) -- .` 恢复所有受跟踪文件。")
        }
    }

    private var headerBar: some View {
        ZStack {
            TopBarDoubleClickDragView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                Text("工作区检查器")
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                    .allowsHitTesting(false)

                if state.gitStatus.isGitRepo {
                    Text(state.gitStatus.branchName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(DeskTheme.pillFill))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                Spacer()

                if state.gitStatus.isGitRepo && !state.gitStatus.changes.isEmpty {
                    Button {
                        state.reviewCurrentGitDiff()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 10, weight: .semibold))
                            Text("送审")
                                .font(.system(size: 10.8, weight: .semibold))
                        }
                        .foregroundStyle(DeskTheme.invertedText)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.textPrimary))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isStreaming)
                    .help("把当前 Git Diff 直接交给审查引擎做 Code Review")
                }

                Button {
                    Task { await state.refreshGitAndFiles() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .rotationEffect(.degrees(state.isRefreshingGit ? 360 : 0))
                        .animation(
                            state.isRefreshingGit ? .linear(duration: 0.7).repeatForever(autoreverses: false) : .default,
                            value: state.isRefreshingGit
                        )
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("刷新 Git 状态与文件列表")

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        state.showDiffInspector = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 38)
    }

    private var sectionSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(Section.allCases, id: \.self) { sec in
                let isSelected = activeSection == sec
                let count: Int = {
                    switch sec {
                    case .diff: return state.gitStatus.changes.count
                    case .files: return state.workspaceFiles.count
                    case .checkpoints: return state.checkpoints.count
                    case .rules: return state.projectRuleFiles.filter(\.exists).count
                    }
                }()
                Button {
                    activeSection = sec
                } label: {
                    HStack(spacing: 4) {
                        Text(sec.rawValue)
                            .font(.system(size: 11.2, weight: isSelected ? .semibold : .regular))
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(isSelected ? DeskTheme.textPrimary : DeskTheme.textTertiary)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.07)))
                        }
                    }
                    .foregroundStyle(isSelected ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? DeskTheme.surfaceSelected : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if state.gitStatus.isGitRepo {
                Button {
                    state.createManualCheckpoint()
                } label: {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.04)))
                }
                .buttonStyle(.plain)
                .help("创建非破坏性 Git 快照，随时可一键回滚")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    // MARK: - Tab 1: Git Changes & Unified Diff

    private var diffContentView: some View {
        VStack(spacing: 0) {
            if state.gitStatus.changes.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 24))
                        .foregroundStyle(DeskTheme.green.opacity(0.8))
                    Text("工作区干净")
                        .font(.system(size: 12.8, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Text("当前分支没有未提交的代码改动")
                        .font(.system(size: 11.2))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 2) {
                        fileRow(
                            title: "全部改动 (\(state.gitStatus.changes.count))",
                            subtitle: nil,
                            statusCode: nil,
                            additions: state.gitStatus.changes.reduce(0) { $0 + $1.additions },
                            deletions: state.gitStatus.changes.reduce(0) { $0 + $1.deletions },
                            isSelected: state.selectedDiffFilePath == nil,
                            onSelect: { state.selectDiffFile(nil) },
                            onRevert: nil
                        )

                        ForEach(state.gitStatus.changes) { ch in
                            fileRow(
                                title: ch.fileName,
                                subtitle: ch.path,
                                statusCode: ch.statusCode,
                                additions: ch.additions,
                                deletions: ch.deletions,
                                isSelected: state.selectedDiffFilePath == ch.path,
                                onSelect: { state.selectDiffFile(ch.path) },
                                onRevert: { confirmRevertFile = ch.path }
                            )
                        }
                    }
                    .padding(7)
                }
                .frame(maxHeight: 185)

                Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)

                // Diff Toolbar
                HStack(spacing: 8) {
                    Text(state.selectedDiffFilePath ?? "Unified Diff")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(state.gitDiffText, forType: .string)
                        copiedDiff = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.4))
                            copiedDiff = false
                        }
                    } label: {
                        Label(copiedDiff ? "已复制" : "复制", systemImage: copiedDiff ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundStyle(copiedDiff ? DeskTheme.green : DeskTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(DeskTheme.elevatedSurface.opacity(0.6))

                Rectangle().fill(DeskTheme.hairline).frame(height: 0.6)

                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        let lines = state.gitDiffText.components(separatedBy: .newlines)
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(diffLineTextColor(line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 1.2)
                                .background(diffLineBackground(line))
                        }
                    }
                    .padding(.vertical, 6)
                    .textSelection(.enabled)
                }
                .background(DeskTheme.codeBackground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Tab 2: Quick Workspace File Explorer (Antigravity Side Pane)

    private var filesBrowserView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DeskTheme.textTertiary)
                TextField("搜索工作区文件…", text: $fileFilterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.8))
                    .foregroundStyle(DeskTheme.textPrimary)
                if !fileFilterText.isEmpty {
                    Button {
                        fileFilterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(DeskTheme.windowBackground)
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(DeskTheme.hairline, lineWidth: 0.7))
            )
            .padding(9)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredWorkspaceFiles) { entry in
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10.5))
                                .foregroundStyle(DeskTheme.textTertiary)
                                .frame(width: 14)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.fileName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(DeskTheme.textPrimary)
                                    .lineLimit(1)
                                if !entry.directoryHint.isEmpty {
                                    Text(entry.directoryHint)
                                        .font(.system(size: 9.8, design: .monospaced))
                                        .foregroundStyle(DeskTheme.textTertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }

                            Spacer(minLength: 4)

                            Button("@") {
                                let url = URL(fileURLWithPath: entry.fullPath)
                                state.addAttachments(urls: [url])
                                if state.draftText.isEmpty {
                                    state.draftText = "\(entry.relativePath) "
                                } else {
                                    state.draftText += " \(entry.relativePath) "
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DeskTheme.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: 4.5).fill(DeskTheme.blue.opacity(0.12)))
                            .help("引用此文件到输入框")

                            Button("打开") {
                                NSWorkspace.shared.open(URL(fileURLWithPath: entry.fullPath))
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: 4.5).fill(Color.white.opacity(0.05)))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 3: Snapshots / Rollback Checkpoints

    private var checkpointsView: some View {
        ScrollView {
            VStack(spacing: 7) {
                if state.checkpoints.isEmpty {
                    VStack(spacing: 9) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 24))
                            .foregroundStyle(DeskTheme.textTertiary)
                        Text("暂无快照记录")
                            .font(.system(size: 12.8, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Text("多引擎联动执行前会自动打快照，也可点击右上角相机图标手动保存。")
                            .font(.system(size: 11.2))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 280)
                    }
                    .padding(.top, 56)
                } else {
                    ForEach(state.checkpoints) { cp in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(cp.label)
                                    .font(.system(size: 11.8, weight: .medium))
                                    .foregroundStyle(DeskTheme.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 5) {
                                    Text(cp.branchName)
                                        .foregroundStyle(DeskTheme.blue)
                                    Text("·")
                                    Text(String(cp.commitOrStashRef.prefix(8)))
                                    Text("·")
                                    Text(formattedTime(cp.createdAt))
                                }
                                .font(.system(size: 9.8, design: .monospaced))
                                .foregroundStyle(DeskTheme.textTertiary)
                            }
                            Spacer()
                            Button("回滚") {
                                confirmRestoreCheckpoint = cp
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(DeskTheme.amber)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.amber.opacity(0.14)))
                        }
                        .padding(10)
                        .deskGlassCard(cornerRadius: 8)
                    }
                }
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Tab 4: Auto-Verify Gate, Project Rules (`AGENTS.md` / `CLAUDE.md`) & Prompt Snippets

    private var rulesAndVerifyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Auto-Verify Build / Test Command Gate
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label("自动编译/测试验证", systemImage: "checkmark.circle")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Spacer()
                        Button {
                            state.saveVerifyCommand(verifyCmdDraft)
                            state.runManualVerify()
                        } label: {
                            HStack(spacing: 4) {
                                if state.isRunningVerify {
                                    ProgressView().controlSize(.mini).scaleEffect(0.55)
                                } else {
                                    Image(systemName: "play.fill").font(.system(size: 8.5))
                                }
                                Text(state.isRunningVerify ? "验证中…" : "立即验证")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(DeskTheme.invertedText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.textPrimary))
                        }
                        .buttonStyle(.plain)
                        .disabled(state.isRunningVerify || verifyCmdDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 6) {
                        TextField("如 swift build / npm run build / pytest", text: $verifyCmdDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.2, design: .monospaced))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(DeskTheme.windowBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DeskTheme.hairline, lineWidth: 0.7))
                            )
                            .onSubmit {
                                state.saveVerifyCommand(verifyCmdDraft)
                            }

                        Button("保存") {
                            state.saveVerifyCommand(verifyCmdDraft)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DeskTheme.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.12)))
                    }

                    if let res = state.lastVerifyResult {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(res.succeeded ? "✅ 验证通过" : "❌ 验证失败 (exit \(res.exitCode))")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(res.succeeded ? DeskTheme.green : DeskTheme.red)
                                Spacer()
                                Text(String(format: "%.1fs", res.durationSeconds))
                                    .font(.system(size: 9.8, design: .monospaced))
                                    .foregroundStyle(DeskTheme.textTertiary)
                            }
                            if !res.outputTail.isEmpty {
                                ScrollView {
                                    Text(res.outputTail)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(DeskTheme.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 96)
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.codeBackground))
                            }
                        }
                    }
                }
                .padding(10)
                .deskGlassCard(cornerRadius: 9)

                // 2. Project Rules (`AGENTS.md` / `CLAUDE.md` / `GEMINI.md`)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label("项目规则文件", systemImage: "doc.badge.gearshape")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.textPrimary)
                        Spacer()
                        if ruleSavedBanner {
                            Text("已保存")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DeskTheme.green)
                        }
                        if let path = selectedRulePath {
                            Button("保存文件") {
                                let contentToSave = ruleEditorText
                                Task {
                                    if await WorkspaceVerifyService.saveRuleFileAsync(contentToSave, to: path) {
                                        state.refreshVerifyAndRulesForCurrentWorkspace()
                                        ruleSavedBanner = true
                                        try? await Task.sleep(for: .seconds(1.5))
                                        ruleSavedBanner = false
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DeskTheme.blue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.blue.opacity(0.12)))
                        }
                    }

                    HStack(spacing: 4) {
                        ForEach(state.projectRuleFiles) { rf in
                            let sel = selectedRulePath == rf.fullPath
                            Button {
                                selectedRulePath = rf.fullPath
                                let targetPath = rf.fullPath
                                Task {
                                    let text = await WorkspaceVerifyService.readRuleFileAsync(at: targetPath)
                                    if selectedRulePath == targetPath {
                                        ruleEditorText = text
                                    }
                                }
                            } label: {
                                HStack(spacing: 3.5) {
                                    Circle()
                                        .fill(rf.exists ? DeskTheme.green : DeskTheme.textTertiary.opacity(0.3))
                                        .frame(width: 5, height: 5)
                                    Text(rf.fileName)
                                        .font(.system(size: 9.8, weight: sel ? .semibold : .regular, design: .monospaced))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(sel ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(sel ? DeskTheme.surfaceSelected : Color.white.opacity(0.035))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if selectedRulePath != nil {
                        TextEditor(text: $ruleEditorText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(DeskTheme.textPrimary)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(height: 150)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(DeskTheme.codeBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DeskTheme.hairline, lineWidth: 0.7))
                            )
                    }
                }
                .padding(10)
                .deskGlassCard(cornerRadius: 9)

                // 3. Curated Engineering Prompt Snippets
                VStack(alignment: .leading, spacing: 7) {
                    Label("常用工程指令模板", systemImage: "text.badge.star")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)

                    let templates: [(title: String, prompt: String)] = [
                        ("安全与权限漏洞审计", "请对当前项目核心模块进行安全审计，重点检查命令注入、路径穿越、凭据泄露与权限边界问题，并给出具体修复代码。"),
                        ("并发与内存泄漏体检", "扫描当前代码中的异步任务、Actor 隔离、闭包捕获与生命周期管理，指出潜在竞态条件或内存泄漏。"),
                        ("补全核心单元测试", "分析当前工作区最核心的业务逻辑模块，补充高价值边界单元测试并运行验证通过。"),
                        ("架构重构与解耦对比", "评估当前项目架构的可维护性，给出 2 套具体的重构方案并对比优缺点与迁移风险。")
                    ]

                    ForEach(templates, id: \.title) { item in
                        Button {
                            state.draftText = item.prompt
                            state.focusSlashTrigger += 1
                        } label: {
                            HStack {
                                Text(item.title)
                                    .font(.system(size: 11.4, weight: .medium))
                                    .foregroundStyle(DeskTheme.textPrimary)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(DeskTheme.textTertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(DeskTheme.windowBackground.opacity(0.65))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DeskTheme.hairline, lineWidth: 0.6))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .deskGlassCard(cornerRadius: 9)
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadInitialRuleSelection() {
        let hit = state.projectRuleFiles.first(where: \.exists) ?? state.projectRuleFiles.first
        selectedRulePath = hit?.fullPath
        if let p = hit?.fullPath {
            Task {
                let text = await WorkspaceVerifyService.readRuleFileAsync(at: p)
                if selectedRulePath == p {
                    ruleEditorText = text
                }
            }
        } else {
            ruleEditorText = ""
        }
    }

    private var nonGitEmptyView: some View {
        VStack(spacing: 9) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 24))
                .foregroundStyle(DeskTheme.textTertiary)
            Text("当前目录不是 Git 仓库")
                .font(.system(size: 12.8, weight: .semibold))
                .foregroundStyle(DeskTheme.textPrimary)
            Text(state.workingDirectory.path)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(DeskTheme.textTertiary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fileRow(
        title: String,
        subtitle: String?,
        statusCode: String?,
        additions: Int,
        deletions: Int,
        isSelected: Bool,
        onSelect: @escaping () -> Void,
        onRevert: (() -> Void)?
    ) -> some View {
        HStack(spacing: 7) {
            if let code = statusCode {
                Text(code)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(statusColor(code))
                    .frame(width: 16)
            } else {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 10))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .frame(width: 16)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.4, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(DeskTheme.textPrimary)
                    .lineLimit(1)
                if let subtitle, subtitle != title {
                    Text(subtitle)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 4)

            if additions > 0 {
                Text("+\(additions)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.green)
            }
            if deletions > 0 {
                Text("-\(deletions)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.red)
            }

            if let onRevert {
                Button(action: onRevert) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .help("撤销此文件的未提交改动")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? DeskTheme.surfaceSelected : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    private func statusColor(_ code: String) -> Color {
        switch code {
        case "A", "??": return DeskTheme.green
        case "D": return DeskTheme.red
        case "R": return DeskTheme.blue
        default: return DeskTheme.amber
        }
    }

    private func diffLineTextColor(_ line: String) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff --git") {
            return DeskTheme.textPrimary
        }
        if line.hasPrefix("@@") { return DeskTheme.blue }
        if line.hasPrefix("+") { return DeskTheme.green }
        if line.hasPrefix("-") { return DeskTheme.red }
        return DeskTheme.textSecondary
    }

    private func diffLineBackground(_ line: String) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") { return DeskTheme.subtleFill }
        if line.hasPrefix("@@") { return DeskTheme.blue.opacity(0.10) }
        if line.hasPrefix("+") { return DeskTheme.green.opacity(0.10) }
        if line.hasPrefix("-") { return DeskTheme.red.opacity(0.11) }
        return Color.clear
    }

    private static let timeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt
    }()

    private func formattedTime(_ date: Date) -> String {
        Self.timeFormatter.string(from: date)
    }
}
