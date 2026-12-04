import Combine
import SwiftUI
import KeyGrowCore

struct PracticeView: View {
    @ObservedObject var controller: PracticeController
    @ObservedObject var store: SessionStore
    @ObservedObject var llmSettings: LLMSettingsStore
    @AppStorage("defaultDuration") private var defaultDuration = 60
    @AppStorage("showLiveMetrics") private var showLiveMetrics = true
    @AppStorage("typingSoundEnabled") private var typingSoundEnabled = false
    @AppStorage("errorSoundEnabled") private var errorSoundEnabled = true
    @AppStorage("typingSound") private var typingSound: TypingSound = .typewriter
    @AppStorage("errorSound") private var errorSound: ErrorSound = .bell
    @AppStorage("allowCapitals") private var allowCapitals = false
    @AppStorage("allowNumbers") private var allowNumbers = false
    @AppStorage("allowSymbols") private var allowSymbols = false
    @State private var showsDurationPicker = false
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if controller.textGenerationState == .loading {
                generatingView
            } else if controller.phase == .result, let result = controller.result {
                ResultView(result: result, controller: controller)
            } else if case .failed(let message) = controller.textGenerationState {
                generationFailedView(message)
            } else {
                typingView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear {
            defaultDuration = max(60, defaultDuration)
            controller.setPracticeVisible(true)
            syncSettings()
        }
        .onDisappear { controller.setPracticeVisible(false) }
        .onChange(of: defaultDuration) { _, value in controller.setDuration(value) }
        .onChange(of: showLiveMetrics) { _, _ in syncSettings() }
        .onChange(of: typingSoundEnabled) { _, _ in syncSettings() }
        .onChange(of: errorSoundEnabled) { _, _ in syncSettings() }
        .onChange(of: errorSound) { _, _ in syncSettings() }
        .onChange(of: typingSound) { _, _ in syncSettings() }
        .onChange(of: allowCapitals) { _, _ in syncSettings() }
        .onChange(of: allowNumbers) { _, _ in syncSettings() }
        .onChange(of: allowSymbols) { _, _ in syncSettings() }
        .onReceive(llmSettings.$smartSource) { _ in syncSettings() }
        .onReceive(llmSettings.$configuration) { _ in syncSettings() }
        .onReceive(timer) { _ in controller.tick() }
        .alert("提示", isPresented: Binding(
            get: { controller.errorMessage != nil },
            set: { if !$0 { controller.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(controller.errorMessage ?? "")
        }
    }

    private func syncSettings() {
        controller.syncSettings(
            defaultDuration: defaultDuration,
            showLiveMetrics: showLiveMetrics,
            typingSoundEnabled: typingSoundEnabled,
            typingSound: typingSound,
            errorSoundEnabled: errorSoundEnabled,
            errorSound: errorSound,
            wordOptions: WordOptions(
                allowCapitals: allowCapitals,
                allowNumbers: allowNumbers,
                allowSymbols: allowSymbols
            )
        )
    }

    private var typingView: some View {
        VStack(spacing: 12) {
            ZStack {
                HStack(spacing: 18) {
                    optionButton(title: modeTitle, label: "练习模式") {
                        controller.setMode(controller.mode == .smart ? .free : .smart)
                    }
                    optionButton(
                        title: DurationPicker.title(for: controller.duration),
                        label: "练习时长",
                        hint: "点击设置"
                    ) {
                        showsDurationPicker = true
                    }
                    .popover(isPresented: $showsDurationPicker, arrowEdge: .top) {
                        DurationPicker(value: $defaultDuration)
                            .padding(20)
                            .frame(width: 360)
                    }
                    HStack(spacing: 12) {
                        modifierButton("Aa", isOn: $allowCapitals, label: "包含大小写")
                        modifierButton("123", isOn: $allowNumbers, label: "包含数字")
                        modifierButton("#", isOn: $allowSymbols, label: "包含符号")
                    }
                    .padding(.leading, 4)
                }

                HStack(spacing: 12) {
                    Spacer()
                    if controller.engineState == .paused {
                        Text("已暂停，输入继续")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.accent)
                    } else if controller.showLiveMetrics {
                        Text(String(format: "WPM %.0f · 准确率 %.0f%%", controller.liveWPM, controller.liveAccuracy * 100))
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                    }
                    Text(DurationPicker.title(for: Int(controller.remainingSeconds.rounded())))
                        .font(Theme.mono(18, weight: .semibold))
                        .foregroundColor(Theme.accent)
                        .monospacedDigit()
                    Button(action: { controller.restart() }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("重开（Cmd+R）")
                    .accessibilityLabel("重新开始")
                }

                // Cmd+R 重开
                Button(action: { controller.restart() }) { EmptyView() }
                    .keyboardShortcut("r", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .allowsHitTesting(false)
            }
            .frame(minHeight: 28)
            .padding(.horizontal, 32)
            .padding(.top, 16)

            GeometryReader { geometry in
                let contentWidth = min(geometry.size.width - 80, 1080)
                VStack {
                    Spacer(minLength: 0)
                    Text(attributedPage)
                        .font(Theme.mono(28))
                        .lineSpacing(12)
                        .multilineTextAlignment(.leading)
                        .frame(width: contentWidth, alignment: .leading)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: -geometry.size.height * 0.06)
                .contentShape(Rectangle())
                .onTapGesture { controller.requestFocus() }
            }

            InputCapture(controller: controller)
                .frame(width: 2, height: 2)
                .allowsHitTesting(false)
                .padding(.bottom, 8)
        }
    }

    private var modeTitle: String {
        guard controller.mode == .smart else { return "自由" }
        return llmSettings.smartSource == .llm ? "智能·LLM" : "智能"
    }

    private var generatingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text("正在生成针对性短文…")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Theme.textPrimary)
            Text("模型：\(llmSettings.configuration.modelName)")
                .font(.callout)
                .foregroundColor(Theme.textSecondary)
            Button("取消") { controller.cancelTextGeneration() }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.textSecondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func generationFailedView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text("短文生成失败")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
            Text(message)
                .font(.callout)
                .foregroundColor(Theme.error)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 12) {
                Button("重试") { controller.restart() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.accentForeground)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 6))
                Button("改用算法") { llmSettings.setSmartSource(.algorithm) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.textSecondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func optionButton(title: String, label: String, hint: String = "点击切换", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("\(label)：\(title)，\(hint)")
        .accessibilityLabel(label)
        .accessibilityValue(title)
    }

    private func modifierButton(_ title: String, isOn: Binding<Bool>, label: String) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(Theme.mono(13, weight: .medium))
                .foregroundStyle(isOn.wrappedValue ? Theme.accent : Theme.textSecondary)
                .frame(minWidth: 24, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(isOn.wrappedValue ? "开启" : "关闭")
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private var attributedPage: AttributedString {
        var attributed = AttributedString()
        for (index, character) in controller.pageText.enumerated() {
            let global = controller.pageOffset + index
            let actual = controller.actualCharacter(at: global)
            var fragment = AttributedString(String(actual ?? character))
            fragment.font = Theme.mono(28)
            if global < controller.cursor {
                if controller.errorCount(at: global) > 0 {
                    fragment.foregroundColor = Theme.error
                    fragment.underlineStyle = .single
                    fragment.underlineColor = Theme.nsError
                } else {
                    fragment.foregroundColor = Theme.textPrimary
                }
            } else if global == controller.cursor {
                fragment.foregroundColor = Theme.accentForeground
                fragment.backgroundColor = Theme.accent
            } else {
                fragment.foregroundColor = Theme.textPending
            }
            attributed.append(fragment)
        }
        return attributed
    }
}
