import SwiftUI
import KeyGrowCore

struct ResultView: View {
    let result: SessionResult
    @ObservedObject var controller: PracticeController
    @State private var pendingAction: PendingAction?

    private enum PendingAction {
        case next
        case retry

        var title: String {
            switch self {
            case .next: "开始下一场智能练习？"
            case .retry: "使用相同文本重新练习？"
            }
        }

        var confirmTitle: String {
            switch self {
            case .next: "下一场"
            case .retry: "重新练习"
            }
        }

        var message: String {
            switch self {
            case .next: "将根据最近练习表现生成新的练习内容。"
            case .retry: "将使用与刚才完全相同的文本重新练习。"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack(spacing: 48) {
                    metricItem(title: "WPM", value: String(format: "%.0f", result.metrics.wpm), emphasized: true)
                    metricItem(title: "Raw", value: String(format: "%.0f", result.metrics.rawWPM))
                    metricItem(title: "准确率", value: String(format: "%.1f%%", result.metrics.accuracy * 100))
                    metricItem(title: "稳定性", value: String(format: "%.0f", result.metrics.consistency))
                }
                .padding(.top, 36)

                Text(String(
                    format: "正确 %d · 错误 %d · 修正 %d · 有效时间 %.1f 秒",
                    result.metrics.correctCharacters,
                    result.metrics.errorKeystrokes,
                    result.metrics.correctedErrors,
                    PracticeSession.seconds(result.metrics.elapsed)
                ))
                .font(Theme.mono(14))
                .foregroundColor(Theme.textSecondary)

                SpeedChartView(samples: result.samples, finalWPM: result.metrics.wpm)

                weakKeysSection
                planSection

                HStack(spacing: 16) {
                    Button("继续智能练习") { pendingAction = .next }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .foregroundColor(Theme.accentForeground)
                        .controlSize(.large)
                        .keyboardShortcut("n", modifiers: [])
                        .help("下一场练习（N）")
                    Button("同文重试") { pendingAction = .retry }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                        .controlSize(.large)
                        .keyboardShortcut("r", modifiers: [])
                        .help("同文重试（R）")
                }
                .padding(.bottom, 24)
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .alert(
            pendingAction?.title ?? "",
            isPresented: Binding(
                get: { pendingAction != nil },
                set: { if !$0 { pendingAction = nil } }
            ),
            presenting: pendingAction
        ) { action in
            Button("取消", role: .cancel) {}
                .keyboardShortcut(.cancelAction)
            Button(action.confirmTitle) {
                switch action {
                case .next: controller.continueSmart()
                case .retry: controller.retrySameText()
                }
            }
            .keyboardShortcut(.defaultAction)
        } message: { action in
            Text(action.message)
        }
    }

    private func metricItem(title: String, value: String, emphasized: Bool = false) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(Theme.mono(emphasized ? 44 : 28, weight: emphasized ? .bold : .medium))
                .foregroundColor(emphasized ? Theme.accent : Theme.textPrimary)
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
        }
    }

    /// 慢速判定：本场所有 median interval 的中位数 × TrainingPlanner.slowThreshold，
    /// 与自适应口径一致；错误始终优先排序。
    private var weakKeyStats: [KeyStatSummary] {
        let intervals = result.keyStats.compactMap(\.medianInterval).sorted()
        guard !intervals.isEmpty else {
            return result.keyStats.filter { $0.errors > 0 }.sorted { $0.errors > $1.errors }
        }
        let median = PracticeSession.seconds(intervals[intervals.count / 2])
        let slowThreshold = median * TrainingPlanner.slowThreshold
        return result.keyStats
            .filter {
                $0.errors > 0
                || ($0.medianInterval.map { PracticeSession.seconds($0) > slowThreshold } ?? false)
            }
            .sorted {
                let lhsInterval = $0.medianInterval.map(PracticeSession.seconds) ?? 0
                let rhsInterval = $1.medianInterval.map(PracticeSession.seconds) ?? 0
                if $0.errors != $1.errors { return $0.errors > $1.errors }
                return lhsInterval > rhsInterval
            }
            .prefix(6)
            .map { $0 }
    }

    private var weakKeysSection: some View {
        let weakKeys = weakKeyStats
        return Group {
            if !weakKeys.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("最需改进的字符")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Theme.textPrimary)
                        Spacer()
                        Text("\(weakKeys.count) 个")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(weakKeys, id: \.character) { stat in
                            HStack(spacing: 12) {
                                keyCap(stat.character, tint: Theme.error)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("错误 \(stat.errors) / \(stat.attempts)")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(Theme.textPrimary)
                                    if let interval = stat.medianInterval {
                                        Text(String(format: "间隔 %.0f ms", PracticeSession.seconds(interval) * 1000))
                                            .font(.caption)
                                            .foregroundColor(Theme.textSecondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("下一轮建议", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                if let plan = controller.nextPlan {
                    Text(SessionDetailView.levelTitle(plan.level))
                        .font(.caption)
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent.opacity(0.10), in: Capsule())
                }
            }
            if let plan = controller.nextPlan {
                if plan.targetCharacters.isEmpty {
                    Text(plan.explanation)
                        .font(.callout)
                        .foregroundColor(Theme.textPrimary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 12) {
                        ForEach(plan.targetCharacters, id: \.self) { character in
                            keyCap(character, tint: Theme.accent)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("目标词占比 \(Int(plan.targetRatio * 100))%")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Theme.textPrimary)
                            Text(planDetail(plan))
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                        }
                        Spacer()
                    }
                }
            }
            if let current = controller.sessionPlan, !current.targetCharacters.isEmpty {
                Divider()
                Text("本场目标：\(current.targetCharacters.joined(separator: " ")) · 目标词占比 \(Int(current.targetRatio * 100))%")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            } else if controller.nextPlan == nil {
                Text("本场为综合练习，无针对目标")
                    .font(.callout)
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .help(controller.nextPlan?.explanation ?? "")
    }

    private func keyCap(_ character: String, tint: Color) -> some View {
        Text(SessionDetailView.characterDisplayName(character))
            .font(Theme.mono(18, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 44, height: 40)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }

    private func planDetail(_ plan: TrainingPlan) -> String {
        let streak = plan.streaks.values.max() ?? 1
        if streak > 1 {
            return "连续第 \(streak) 轮针对练习，目标词占比循序渐进"
        }
        return "根据最近练习表现，自动加入下一轮"
    }
}
