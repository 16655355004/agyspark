import Foundation

/// Prompt templates and structured verdict parsing for Multi-Agent Collaboration
/// (Director/Reviewer <-> Worker/Coder loops and Dual-Agent Debate).
enum CollabPrompts {
    static func directorPlanPrompt(userRequest: String, workerName: String, cwd: String) -> String {
        """
        你现在担任【架构总监 / 任务指挥官】角色，负责指导执行引擎（\(workerName)）在工作区 `\(cwd)` 完成用户的需求。

        ⚠️ 重要规则：
        1. 本阶段你**仅做分析、调研与规划，不要直接修改代码文件**（把实际编码改动交给 \(workerName)）。
        2. 你可以读取相关文件以充分理解代码上下文。
        3. 请输出一份清晰、可执行的技术任务书，包含：
           - **核心目标**：简明拆解用户需求
           - **涉及文件与具体改动**：精确到文件路径和关键逻辑
           - **边界条件与验收标准**：执行方完成后应如何自检（如编译/测试命令）

        ---
        【用户需求】
        \(userRequest)
        """
    }

    static func workerExecutePrompt(
        userRequest: String,
        directorPlan: String,
        directorName: String
    ) -> String {
        """
        你现在担任【主力开发 / 执行工程师】角色。
        架构总监（\(directorName)）已为你制定了如下实现方案，请你在当前工作区直接落地代码改动，并在力所能及的范围内运行编译或测试进行自检。

        完成后请简明总结：
        1. 修改/新增了哪些文件及关键实现点
        2. 编译/自检结果（如有）

        ---
        【原始用户需求】
        \(userRequest)

        ---
        【\(directorName) 制定的技术方案】
        \(directorPlan)
        """
    }

    static func reviewerDiffPrompt(
        userRequest: String,
        workerName: String,
        workerSummary: String,
        gitDiff: String,
        round: Int,
        maxRounds: Int
    ) -> String {
        let diffSection: String
        if gitDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diffSection = "（未检测到 Git 工作区改动，请直接审查下方 \(workerName) 的执行汇报与方案内容。）"
        } else {
            diffSection = """
            ```diff
            \(gitDiff)
            ```
            """
        }

        return """
        你现在担任【首席代码审查官（Code Reviewer）】角色（第 \(round)/\(maxRounds) 轮审查）。
        执行引擎（\(workerName)）刚完成了一轮实现，请你严格审查它的改动。

        ⚠️ 重要规则：
        1. 本阶段你**只负责审查与裁决，不要直接修改代码文件**。
        2. 请重点检查：功能是否完整覆盖用户需求、是否存在 Bug / 并发风险 / 边界漏判 / 安全隐患 / 代码质量问题。
        3. 在回复的最末尾，**必须单独一行**输出以下两个裁决标记之一：
           - 如果改动质量达标、可以交付，输出：`[VERDICT: APPROVE]`
           - 如果存在必须修复的问题、需要打回给 \(workerName) 返工，输出：`[VERDICT: REQUEST_CHANGES]`，并在上方列出清晰、可执行的逐条修改指令（尽量精确到文件与位置）。

        ---
        【原始用户需求】
        \(userRequest)

        ---
        【\(workerName) 执行汇报】
        \(workerSummary)

        ---
        【当前工作区 Git Diff】
        \(diffSection)
        """
    }

    static func workerFixPrompt(
        userRequest: String,
        reviewFeedback: String,
        reviewerName: String,
        round: Int
    ) -> String {
        """
        【第 \(round) 轮返工修复指令】
        代码审查官（\(reviewerName)）对你上一轮的改动提出了修改意见（REQUEST_CHANGES）。
        请逐条修复以下问题，并验证编译/测试通过后简明汇报修复情况。

        ---
        【原始用户需求】
        \(userRequest)

        ---
        【\(reviewerName) 审查意见】
        \(reviewFeedback)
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
        你现在担任【双模型会诊裁决官】角色。
        针对同一问题，\(agentAName) 与 \(agentBName) 各自给出了独立分析。请你交叉比对两份回答：
        1. 指出双方共识点与关键分歧点
        2. 指出各自方案的优缺点或潜在遗漏
        3. 融合双方精华，输出一份**最终推荐方案**

        ---
        【原始问题】
        \(userRequest)

        ---
        【\(agentAName) 的观点】
        \(answerA)

        ---
        【\(agentBName) 的观点】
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
        // Fallback heuristics on the tail of the review
        let tail = String(upper.suffix(260))
        if tail.contains("REQUEST_CHANGES") || tail.contains("打回") || tail.contains("不通过") || tail.contains("必须修复") {
            return .changesRequested
        }
        return .approved
    }
}
