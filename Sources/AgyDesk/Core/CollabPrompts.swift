import Foundation

/// Prompt templates and structured verdict parsing for Multi-Agent Huddle Collaboration.
/// Emphasizes authentic peer-to-peer questioning/challenge ("互相问") and a crisp final deliverable for the user.
enum CollabPrompts {
    static func directorPlanPrompt(userRequest: String, workerName: String, cwd: String) -> String {
        """
        你现在正在内部议事厅与伙伴引擎（\(workerName)）协作解决用户在工作区 `\(cwd)` 提出的任务。

        ⚠️ 规则：
        1. 本阶段你**仅做分析、规划与向伙伴提问，不要直接修改代码文件**（实际编码交给 \(workerName)）。
        2. 你可以读取关键文件以了解上下文。
        3. 请用对话协作的口吻向 \(workerName) 布置清晰方案，包含：
           - **核心拆解与改动路径**（精确到文件与要点）
           - **给 \(workerName) 的关键追问/注意项**（如边界条件、并发安全、需要验证的测试项）

        ---
        【用户交给你们的任务】
        \(userRequest)
        """
    }

    static func workerExecutePrompt(
        userRequest: String,
        directorPlan: String,
        directorName: String
    ) -> String {
        """
        你现在正在内部议事厅与伙伴引擎（\(directorName)）协作。
        \(directorName) 已经提出了初步方案并向你发出了执行与追问，请你在当前工作区直接动手实现、验证编译/测试，然后向 \(directorName) 汇报：
        1. 回应 \(directorName) 提出的关键问题与设计权衡
        2. 你实际修改/新增了哪些文件、核心改动是什么
        3. 如果你在实现中发现原方案有可优化点，也请直接向 \(directorName) 提出反馈或反问

        ---
        【原始用户任务】
        \(userRequest)

        ---
        【\(directorName) 的方案与追问】
        \(directorPlan)
        """
    }

    static func reviewerDiffPrompt(
        userRequest: String,
        workerName: String,
        workerSummary: String,
        gitDiff: String,
        round: Int,
        maxRounds: Int,
        verifyResult: VerifyRunResult? = nil,
        reviewStyle: ReviewStylePreset = .balanced
    ) -> String {
        let diffSection: String
        if gitDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diffSection = "（本轮未产生 Git 文件改动，请直接审视下方 \(workerName) 的结论与推理。）"
        } else {
            diffSection = """
            ```diff
            \(gitDiff)
            ```
            """
        }

        let verifySection: String
        if let v = verifyResult, !v.command.isEmpty {
            let badge = v.succeeded ? "✅ 验证通过" : "❌ 验证失败 (exit \(v.exitCode))"
            verifySection = """

            ---
            【自动编译/测试验证结果】
            命令：`\(v.command)` | 状态：\(badge) | 耗时：\(String(format: "%.1fs", v.durationSeconds))
            ```
            \(String(v.outputTail.prefix(1200)))
            ```
            """
        } else {
            verifySection = ""
        }

        return """
        你现在担任内部议事厅的【审查与最终交付官】（第 \(round)/\(maxRounds) 轮交叉审查）。
        审查风格要求：\(reviewStyle.promptDirective)
        伙伴引擎（\(workerName)）已经给出了执行汇报和代码改动，请你严格核查：

        ⚠️ 规则：
        1. 本阶段你**只负责审查、追问与定稿，不要直接修改代码文件**。
        2. 如果存在 Bug、遗漏需求、并发或边界隐患：直接向 \(workerName) 指出问题并给出逐条修复指令，末尾单独一行输出 `[VERDICT: REQUEST_CHANGES]`。
        3. 如果质量达标可以交付给用户：请直接面向用户输出一份**干净、完整、结构清晰的最终交付结果**（总结做了什么、改动了哪些文件、关键结论与验证结果，不要让用户去翻你们的内部讨论），末尾单独一行输出 `[VERDICT: APPROVE]`。

        ---
        【原始用户任务】
        \(userRequest)

        ---
        【\(workerName) 的回应与改动汇报】
        \(workerSummary)
        \(verifySection)

        ---
        【当前工作区 Git Diff】
        \(diffSection)
        """
    }

    static func autoVerifyHealPrompt(
        userRequest: String,
        command: String,
        exitCode: Int32,
        errorOutput: String,
        attempt: Int
    ) -> String {
        """
        【自动编译/测试验证失败 · 第 \(attempt) 次自愈修复】
        你刚刚改完的代码在执行验证命令 `\(command)` 时失败了（退出码 `\(exitCode)`）。
        请立刻根据下方报错日志定位并修复所有编译/测试错误，确保验证通过后简明汇报修复点。

        ---
        【原始用户任务】
        \(userRequest)

        ---
        【验证命令报错日志】
        ```
        \(errorOutput)
        ```
        """
    }

    static func trioRoundtableGeminiPrompt(userRequest: String) -> String {
        """
        你们三位小团子（Gemini、Codex、Claude）正在内部议事厅进行【三方大乱斗会诊】（不修改代码文件）。
        你是第一位发言的 **Gemini（全局架构视角）**，请做两件事：
        1. 从全局架构与长远扩展性出发，给出你的核心主张与初步方案（简明犀利）
        2. 直接向接下来的 **Codex** 和 **Claude** 抛出 2 个最关键的追问，请它们从工程落地和安全边界角度挑刺。

        ---
        【用户交给你们的问题】
        \(userRequest)
        """
    }

    static func trioRoundtableCodexPrompt(userRequest: String, geminiOpinion: String) -> String {
        """
        你们三位小团子（Gemini、Codex、Claude）正在内部议事厅进行【三方大乱斗会诊】（不修改代码文件）。
        你是第二位发言的 **Codex（务实工程与性能视角）**。
        Gemini 已经发表了它的架构主张并向你提问，请你：
        1. 正面回应 Gemini 的提问，指出它在工程复杂度、性能或实现细节上的盲点或更简捷的替代做法
        2. 提出你的实战改进建议，并向即将压轴裁决的 **Claude** 抛出 1~2 个需要把关的隐患或分歧点。

        ---
        【用户问题】
        \(userRequest)

        ---
        【Gemini 的观点与提问】
        \(geminiOpinion)
        """
    }

    static func trioRoundtableClaudeFinalPrompt(
        userRequest: String,
        geminiOpinion: String,
        codexOpinion: String,
        reviewStyle: ReviewStylePreset
    ) -> String {
        """
        你们三位小团子（Gemini、Codex、Claude）正在内部议事厅进行【三方大乱斗会诊】（不修改代码文件）。
        你是压轴裁决的 **Claude（安全、严谨与最终定稿视角）**。
        审查风格：\(reviewStyle.promptDirective)

        Gemini 和 Codex 已经完成了交锋与互相提问。现在请你：
        1. 评判两者的分歧，指出双方各自最值得采纳的亮点与潜在坑点
        2. **直接面向用户输出一份干净、完整、可立即落地的最终综合方案**
        3. 末尾用简洁的「三方会诊共识」3 行总结你们排除了哪些风险。

        ---
        【原始用户问题】
        \(userRequest)

        ---
        【Gemini 的观点与提问】
        \(geminiOpinion)

        ---
        【Codex 的回应与反问】
        \(codexOpinion)
        """
    }

    static func workerFixPrompt(
        userRequest: String,
        reviewFeedback: String,
        reviewerName: String,
        round: Int
    ) -> String {
        """
        【第 \(round) 轮内部打回与修复】
        伙伴审查官（\(reviewerName)）对你上一轮的实现提出了质疑与修改意见。
        请逐条修复并验证编译/测试，然后向 \(reviewerName) 简洁汇报修复详情。

        ---
        【原始用户任务】
        \(userRequest)

        ---
        【\(reviewerName) 的审查追问与修改要求】
        \(reviewFeedback)
        """
    }

    static func dualDebateOpeningPrompt(userRequest: String, partnerName: String) -> String {
        """
        你正在内部议事厅和伙伴引擎（\(partnerName)）围绕用户的问题进行**互相提问与深度辩论**（不修改代码文件）。
        请做两件事：
        1. 给出你的核心判断与初步方案（简明直击要点）
        2. 针对最容易出错或有争议的 2~3 个关键点，**直接向 \(partnerName) 提出尖锐问题或请它挑刺验证**。

        ---
        【用户的问题】
        \(userRequest)
        """
    }

    static func dualDebateCounterPrompt(
        userRequest: String,
        partnerName: String,
        partnerOpening: String
    ) -> String {
        """
        你正在内部议事厅与伙伴引擎（\(partnerName)）互相讨论并挑刺（不修改代码文件）。
        \(partnerName) 刚刚发表了它的观点并向你提出了问题，请你：
        1. 正面回答 \(partnerName) 的每个追问，指出它方案中的盲点、风险或更优替代方案
        2. 提出 1~2 个你认为必须澄清的反问或补充视角，帮团队得出更完美的最终结论。

        ---
        【用户的问题】
        \(userRequest)

        ---
        【\(partnerName) 的观点与提问】
        \(partnerOpening)
        """
    }

    static func dualDebateSynthesisPrompt(
        userRequest: String,
        agentAName: String,
        answerA: String,
        agentBName: String,
        answerB: String
    ) -> String {
        """
        你与 \(agentBName) 已经完成了内部互相提问与交叉质询。
        现在请你代表你们两人，直接面向用户输出一份**最终定稿结论**：
        - 直接给用户最清晰、最准确、可落地的最终答案（融汇双方经过互相质疑后达成一致的最佳方案）
        - 末尾用 2~3 行简短说明你们在内部讨论中排除了什么坑或达成了什么关键共识。
        - 不要啰嗦重复对话过程。

        ---
        【原始用户问题】
        \(userRequest)

        ---
        【\(agentAName) 首轮观点与提问】
        \(answerA)

        ---
        【\(agentBName) 回应与反问】
        \(answerB)
        """
    }

    static func crossReviewSingleTurnPrompt(
        sourceAgentName: String,
        sourceAnswer: String,
        gitDiff: String
    ) -> String {
        var prompt = """
        请你作为独立的【交叉审查官】，审视另一引擎（\(sourceAgentName)）刚刚给出的回答与改动：
        1. 检查结论是否正确、有无遗漏边界条件或潜在风险
        2. 如果有更好的实现思路或发现 Bug，请给出具体的改进建议
        3. 末尾给出一句简明的审查结论（`[VERDICT: APPROVE]` 或 `[VERDICT: REQUEST_CHANGES]`）

        ---
        【\(sourceAgentName) 的回复】
        \(sourceAnswer)
        """
        let trimmedDiff = gitDiff.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDiff.isEmpty {
            prompt += """

            ---
            【当前工作区 Git Diff】
            ```diff
            \(trimmedDiff)
            ```
            """
        }
        return prompt
    }

    static func parseVerdict(from text: String) -> ReviewVerdict {
        let upper = text.uppercased()
        if upper.contains("[VERDICT: REQUEST_CHANGES]") || upper.contains("[VERDICT:REQUEST_CHANGES]") {
            return .changesRequested
        }
        if upper.contains("[VERDICT: APPROVE]") || upper.contains("[VERDICT:APPROVE]") {
            return .approved
        }
        let tail = String(upper.suffix(260))
        if tail.contains("REQUEST_CHANGES") || tail.contains("打回") || tail.contains("不通过") || tail.contains("必须修复") {
            return .changesRequested
        }
        return .approved
    }
}
