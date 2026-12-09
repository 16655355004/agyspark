import SwiftUI

struct TopControlBar: View {
    @ObservedObject var state: AppState

    @State private var showModelPopover = false
    @State private var showEffortPopover = false
    @State private var showModePopover = false

    var body: some View {
        HStack(spacing: 8) {
            modelPickerButton
            effortPickerButton
            modePickerButton
            sandboxToggleButton

            Spacer(minLength: 8)

            contextWindowIndicator
            quotaBadgeButton
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .background(
            ZStack {
                DeskTheme.elevatedSurface.opacity(0.72)
                TopBarDoubleClickDragView()
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)
            }
        )
    }

    @ViewBuilder
    private var modelPickerButton: some View {
        if let modelOpt = state.modelOption {
            Button {
                showModelPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    BrandLogoView(brand: state.currentBrand, size: 15)
                    Text(state.currentModelDisplayName)
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .deskGlassCard(
                    cornerRadius: 8,
                    tint: state.currentBrand.accentColor,
                    borderTint: state.currentBrand.accentColor
                )
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming || state.connectionState != .ready)
            .help("切换当前会话模型")
            .popover(isPresented: $showModelPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("选择模型")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                    ForEach(modelOpt.options) { choice in
                        let choiceBrand = AIBrand.resolve(modelName: choice.value)
                        PopoverOptionRow(
                            title: choice.name,
                            isSelected: choice.value == modelOpt.currentValue,
                            accentColor: choiceBrand.accentColor
                        ) {
                            BrandLogoView(brand: choiceBrand, size: 15)
                        } action: {
                            showModelPopover = false
                            state.updateConfigOption(configId: modelOpt.id, value: choice.value)
                        }
                    }
                }
                .padding(8)
                .frame(width: 248)
                .background(DeskTheme.popoverSurface)
            }
        }
    }

    @ViewBuilder
    private var effortPickerButton: some View {
        if let effortOpt = state.thoughtLevelOption {
            Button {
                showEffortPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(state.currentBrand.accentColor.opacity(0.92))
                    Text(localizedEffortShort(effortOpt.currentValue))
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .deskGlassCard(cornerRadius: 8)
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming || state.connectionState != .ready)
            .help("思考深度 (--effort)")
            .popover(isPresented: $showEffortPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("思考深度")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                    ForEach(effortOpt.options) { choice in
                        PopoverOptionRow(
                            title: localizedEffortTitle(choice.value, fallback: choice.name),
                            subtitle: localizedEffortSubtitle(choice.value),
                            isSelected: choice.value == effortOpt.currentValue,
                            accentColor: state.currentBrand.accentColor
                        ) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11))
                                .foregroundStyle(state.currentBrand.accentColor)
                                .frame(width: 15)
                        } action: {
                            showEffortPopover = false
                            state.updateConfigOption(configId: effortOpt.id, value: choice.value)
                        }
                    }
                }
                .padding(8)
                .frame(width: 230)
                .background(DeskTheme.popoverSurface)
            }
        }
    }

    @ViewBuilder
    private var modePickerButton: some View {
        if let modeOpt = state.modeOption {
            Button {
                showModePopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: modeIcon(modeOpt.currentValue))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(modeTint(modeOpt.currentValue))
                    Text(localizedModeShort(modeOpt.currentValue))
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(DeskTheme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .deskGlassCard(cornerRadius: 8)
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming || state.connectionState != .ready)
            .help("执行模式 (--mode)")
            .popover(isPresented: $showModePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("执行模式")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                    ForEach(modeOpt.options) { choice in
                        PopoverOptionRow(
                            title: localizedModeShort(choice.value),
                            subtitle: localizedModeDesc(choice.value, fallback: choice.description),
                            isSelected: choice.value == modeOpt.currentValue,
                            accentColor: modeTint(choice.value)
                        ) {
                            Image(systemName: modeIcon(choice.value))
                                .font(.system(size: 11.5))
                                .foregroundStyle(modeTint(choice.value))
                                .frame(width: 15)
                        } action: {
                            showModePopover = false
                            state.updateConfigOption(configId: modeOpt.id, value: choice.value)
                        }
                    }
                }
                .padding(8)
                .frame(width: 268)
                .background(DeskTheme.popoverSurface)
            }
        }
    }

    private var sandboxToggleButton: some View {
        Button {
            state.toggleSandbox(!state.sandboxEnabled)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: state.sandboxEnabled ? "checkmark.shield.fill" : "shield.slash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(state.sandboxEnabled ? DeskTheme.green : DeskTheme.amber)
                Text(state.sandboxEnabled ? "沙箱保护" : "标准终端")
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(state.sandboxEnabled ? DeskTheme.textPrimary : DeskTheme.amber)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .deskGlassCard(
                cornerRadius: 8,
                tint: state.sandboxEnabled ? DeskTheme.green : DeskTheme.amber,
                borderTint: state.sandboxEnabled ? DeskTheme.green : DeskTheme.amber
            )
        }
        .buttonStyle(.plain)
        .disabled(state.isStreaming || state.connectionState == .connecting)
        .help(state.sandboxEnabled ? "当前已启用 --sandbox 终端安全沙箱（点击切换并重载会话）" : "当前未启用 --sandbox（点击开启终端安全沙箱）")
    }

    @ViewBuilder
    private var contextWindowIndicator: some View {
        if let ctx = state.contextUsage, ctx.size > 0 {
            HStack(spacing: 5) {
                Circle()
                    .trim(from: 0, to: max(0.06, ctx.ratio))
                    .stroke(
                        ctx.ratio > 0.75 ? DeskTheme.amber : state.currentBrand.accentColor,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 11, height: 11)
                    .background(
                        Circle().stroke(Color.white.opacity(0.12), lineWidth: 2)
                    )
                Text("\(DeskTheme.formatTokenCount(ctx.used)) / \(DeskTheme.formatTokenCount(ctx.size))")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.textSecondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.05)))
            .help("当前会话上下文窗口占用")
        }
    }

    @ViewBuilder
    private var quotaBadgeButton: some View {
        let activeGroup = state.usageReport?.groups.first(where: {
            state.currentBrand == .gemini ? $0.isGemini : !$0.isGemini
        }) ?? state.usageReport?.groups.first
        let fiveHour = activeGroup?.fiveHourBucket
        let pct = fiveHour?.remainingPercent
        let color: Color = {
            guard let pct else { return DeskTheme.textSecondary }
            return pct >= 50 ? DeskTheme.green : (pct >= 20 ? DeskTheme.amber : DeskTheme.red)
        }()

        Button {
            state.showUsagePopover.toggle()
            if state.showUsagePopover {
                state.refreshUsageInBackground()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "gauge.medium")
                    .font(.system(size: 10.5))
                    .foregroundStyle(color)
                Text(pct.map { "5h \($0)%" } ?? "额度")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeskTheme.textSecondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(DeskTheme.textTertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.055))
                    .overlay(Capsule().stroke(color.opacity(pct != nil ? 0.28 : 0.12), lineWidth: 0.7))
            )
        }
        .buttonStyle(.plain)
        .help("点击查看官方详细额度与重置时间（0 Token 消耗）")
        .popover(isPresented: $state.showUsagePopover, arrowEdge: .bottom) {
            QuotaDetailPopoverView(state: state)
        }
    }

    private func localizedEffortShort(_ value: String) -> String {
        switch value.lowercased() {
        case "low": return "轻量"
        case "medium": return "均衡"
        case "high": return "深度"
        case "xhigh": return "极深"
        case "max": return "极限"
        default: return value
        }
    }

    private func localizedEffortTitle(_ value: String, fallback: String) -> String {
        switch value.lowercased() {
        case "low": return "Low · 轻量极速"
        case "medium": return "Medium · 均衡思考"
        case "high": return "High · 深度推理"
        case "xhigh": return "XHigh · 极深推理"
        case "max": return "Max · 极限推理"
        default: return fallback
        }
    }

    private func localizedEffortSubtitle(_ value: String) -> String {
        switch value.lowercased() {
        case "low": return "响应最快，适合简单问答"
        case "medium": return "速度与推理质量平衡"
        case "high": return "推荐用于编码与复杂分析"
        case "xhigh", "max": return "深度多步推演与架构设计"
        default: return ""
        }
    }

    private func localizedModeShort(_ value: String) -> String {
        switch value.lowercased() {
        case "plan": return "规划 Plan"
        case "accept-edits": return "自动编辑"
        case "auto": return "智能 Auto"
        default: return "默认审批"
        }
    }

    private func localizedModeDesc(_ value: String, fallback: String) -> String {
        switch value.lowercased() {
        case "plan": return "仅分析与规划，不直接改动文件"
        case "accept-edits": return "自动批准工作区内文件修改"
        case "auto": return "自动批准安全操作，高危仍询问"
        case "default": return "修改文件与执行命令前逐项询问"
        default: return fallback
        }
    }

    private func modeIcon(_ value: String) -> String {
        switch value.lowercased() {
        case "plan": return "map"
        case "accept-edits": return "pencil.and.outline"
        case "auto": return "bolt.fill"
        default: return "hand.raised"
        }
    }

    private func modeTint(_ value: String) -> Color {
        switch value.lowercased() {
        case "plan": return DeskTheme.blue
        case "accept-edits": return DeskTheme.green
        case "auto": return DeskTheme.indigo
        default: return DeskTheme.amber
        }
    }
}

// MARK: - Quota Detail Popover (点击额度显示详细)

private struct QuotaDetailPopoverView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.currentBrand.accentColor)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("官方额度详情")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DeskTheme.textPrimary)
                    if let fetched = state.usageReport?.fetchedAt {
                        Text("更新于 \(formattedClock(fetched)) · 0 Token 消耗")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    } else {
                        Text("通过 agy usage --json 实时读取")
                            .font(.system(size: 10))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
                Spacer()
                Button {
                    state.refreshUsageInBackground()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.textSecondary)
                        .rotationEffect(.degrees(state.isRefreshingUsage ? 360 : 0))
                        .animation(
                            state.isRefreshingUsage ? .linear(duration: 0.75).repeatForever(autoreverses: false) : .default,
                            value: state.isRefreshingUsage
                        )
                        .padding(6)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("立即刷新额度")
            }

            Rectangle()
                .fill(DeskTheme.hairline)
                .frame(height: 0.7)

            if let report = state.usageReport, !report.groups.isEmpty {
                VStack(spacing: 10) {
                    ForEach(report.groups) { group in
                        quotaGroupCard(group)
                    }
                }
            } else if state.isRefreshingUsage {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在拉取官方额度数据…")
                        .font(.system(size: 12))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 18)
            } else {
                VStack(spacing: 8) {
                    Text("暂未获取到额度数据")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DeskTheme.textSecondary)
                    Button("重新拉取") {
                        state.refreshUsageInBackground()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }

            if let ctx = state.contextUsage, ctx.size > 0 {
                Rectangle()
                    .fill(DeskTheme.hairline)
                    .frame(height: 0.7)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("当前会话上下文")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Text("\(DeskTheme.formatTokenCount(ctx.used)) / \(DeskTheme.formatTokenCount(ctx.size)) (\(Int((ctx.ratio * 100).rounded()))%)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(ctx.ratio > 0.75 ? DeskTheme.amber : state.currentBrand.accentColor)
                                .frame(width: max(4, geo.size.width * ctx.ratio))
                        }
                    }
                    .frame(height: 5)
                }
            }
        }
        .padding(14)
        .frame(width: 316)
        .background(DeskTheme.popoverSurface)
    }

    private func quotaGroupCard(_ group: AgyQuotaGroup) -> some View {
        let brand: AIBrand = group.isGemini ? .gemini : .claude
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                BrandLogoView(brand: brand, size: 15)
                Text(group.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                if let tier = state.tierName, !tier.isEmpty {
                    Text(tier)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(brand.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(brand.accentColor.opacity(0.14)))
                }
            }

            ForEach(group.buckets) { bucket in
                let pct = bucket.remainingPercent
                let barColor: Color = pct >= 50 ? DeskTheme.green : (pct >= 20 ? DeskTheme.amber : DeskTheme.red)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(localizedWindowName(bucket.window, fallback: bucket.name))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DeskTheme.textSecondary)
                        Spacer()
                        Text("剩余 \(pct)%")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(barColor)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(4, geo.size.width * min(max(bucket.remainingFraction, 0), 1)))
                        }
                    }
                    .frame(height: 5.5)

                    if let reset = bucket.resetDate {
                        Text("重置：\(resetCountdownText(reset))（\(formattedClock(reset))）")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DeskTheme.textTertiary)
                    }
                }
            }
        }
        .padding(10)
        .deskGlassCard(cornerRadius: 10, tint: brand.accentColor, borderTint: brand.accentColor)
    }

    private func localizedWindowName(_ window: String, fallback: String) -> String {
        switch window.lowercased() {
        case "5h": return "5 小时滑动窗口"
        case "weekly", "7d", "1w": return "每周总额度"
        case "daily", "24h", "1d": return "每日额度"
        default: return fallback
        }
    }

    private func formattedClock(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "MM/dd HH:mm"
        return fmt.string(from: date)
    }

    private func resetCountdownText(_ date: Date) -> String {
        let secs = Int(date.timeIntervalSinceNow)
        if secs <= 0 { return "即将重置" }
        let days = secs / 86_400
        let hours = (secs % 86_400) / 3600
        let mins = (secs % 3600) / 60
        if days > 0 { return "\(days)天\(hours)小时后" }
        if hours > 0 { return "\(hours)小时\(mins)分钟后" }
        return "\(max(1, mins))分钟后"
    }
}
