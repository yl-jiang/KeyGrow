import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PracticeController
    @ObservedObject var llmSettings: LLMSettingsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("defaultDuration") private var defaultDuration = 60
    @AppStorage("showLiveMetrics") private var showLiveMetrics = true
    @AppStorage("typingSoundEnabled") private var typingSoundEnabled = false
    @AppStorage("errorSoundEnabled") private var errorSoundEnabled = true
    @AppStorage("typingSound") private var typingSound: TypingSound = .typewriter
    @AppStorage("errorSound") private var errorSound: ErrorSound = .bell
    @AppStorage("allowCapitals") private var allowCapitals = false
    @AppStorage("allowNumbers") private var allowNumbers = false
    @AppStorage("allowSymbols") private var allowSymbols = false
    @State private var soundPlayer = SoundEffectPlayer()
    @State private var confirmClear = false
    @State private var clearError: String?
    @State private var baseURLDraft = ""
    @State private var modelNameDraft = ""
    @State private var apiKeyDraft = ""
    @State private var isTesting = false
    @State private var testTask: Task<Void, Never>?
    @State private var llmFeedback: LLMFeedback?

    private enum LLMFeedback: Equatable {
        case saved
        case success(String)
        case failure(String)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                settingsSection("练习") {
                    DurationPicker(value: $defaultDuration)
                        .onChange(of: defaultDuration) { _, value in
                            controller.setDuration(value)
                        }
                    Toggle("显示实时指标", isOn: $showLiveMetrics)
                }
                settingsSection("字符类型") {
                    Toggle("包含大小写", isOn: $allowCapitals)
                    Toggle("包含数字", isOn: $allowNumbers)
                    Toggle("包含符号、标点与括号", isOn: $allowSymbols)
                    Text("切换后练习会使用新文本；智能训练仍会继续分析这些字符。")
                        .font(.callout)
                        .foregroundColor(Theme.textSecondary)
                }
                settingsSection("智能练习") {
                    HStack(spacing: 2) {
                        ForEach(SmartPracticeSource.allCases, id: \.self) { source in
                            soundButton(title: source.title, isSelected: llmSettings.smartSource == source) {
                                selectSmartSource(source)
                            }
                        }
                    }
                    .padding(2)
                    .background(Theme.textSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    Text(smartSourceDescription)
                        .font(.callout)
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if llmSettings.smartSource == .llm {
                        llmConfiguration
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: llmSettings.smartSource)
                settingsSection("音效") {
                    Toggle("打字音效", isOn: $typingSoundEnabled)
                        .onChange(of: typingSoundEnabled) { _, enabled in
                            if enabled { soundPlayer.play(typingSound) }
                        }
                    HStack(spacing: 2) {
                        ForEach(TypingSound.allCases) { sound in
                            soundButton(title: sound.title, isSelected: typingSound == sound) {
                                typingSound = sound
                                soundPlayer.play(sound)
                            }
                        }
                    }
                    .padding(2)
                    .background(Theme.textSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    Text("\(typingSound.detail)。点击即可试听；关闭后练习不播放。")
                        .font(.callout)
                        .foregroundColor(Theme.textSecondary)
                    Toggle("错误提示音", isOn: $errorSoundEnabled)
                        .disabled(!typingSoundEnabled)
                    HStack(spacing: 2) {
                        ForEach(ErrorSound.allCases) { sound in
                            soundButton(title: sound.title, isSelected: errorSound == sound) {
                                errorSound = sound
                                soundPlayer.playError(sound)
                            }
                        }
                    }
                    .padding(2)
                    .background(Theme.textSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    Text("点击即可试听；打错时播放所选音效。")
                        .font(.callout)
                        .foregroundColor(Theme.textSecondary)
                }
                settingsSection("数据") {
                    Button("清空所有练习数据", role: .destructive) {
                        confirmClear = true
                    }
                    .confirmationDialog(
                        "清空后所有练习记录与统计将被删除，且无法恢复。",
                        isPresented: $confirmClear,
                        titleVisibility: .visible
                    ) {
                        Button("清空", role: .destructive) { clearAll() }
                        Button("取消", role: .cancel) {}
                    }
                    if let clearError {
                        Text(clearError).foregroundColor(Theme.error)
                    }
                }
                settingsSection("隐私") {
                    Text("算法模式完全在本地运行，不上传任何数据。选择 LLM 后，生成短文和测试连通性会联网调用你配置的服务，并发送聚合练习统计（最近表现、本次 WPM/Raw/准确率/稳定性、逐键汇总和训练计划），不会上传原始击键流或历史练习正文。API Key 保存在 macOS 钥匙串，练习数据仅保存在本机 SwiftData 数据库。应用不请求辅助功能等全局输入权限，输入内容只在本窗口内生效。")
                        .font(.callout)
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)
            .padding(28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear {
            baseURLDraft = llmSettings.configuration.baseURL
            modelNameDraft = llmSettings.configuration.modelName
            apiKeyDraft = llmSettings.configuration.apiKey
        }
        .onDisappear {
            testTask?.cancel()
            testTask = nil
            isTesting = false
        }
    }

    private var smartSourceDescription: String {
        switch llmSettings.smartSource {
        case .algorithm:
            return "本地分析近期表现并生成练习，无需联网。"
        case .llm:
            return "根据训练目标生成连贯英文短文；仅向所配置服务发送聚合练习指标。"
        }
    }

    private var llmConfiguration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Base URL")
                TextField("https://api.openai.com/v1", text: $baseURLDraft)
                    .font(Theme.mono(13))
                    .disabled(isTesting)
                    .accessibilityLabel("Base URL")
                    .onChange(of: baseURLDraft) { _, _ in llmFeedback = nil }
                Text("支持 OpenAI 兼容 API 根或完整 /chat/completions 地址")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Model Name")
                TextField("gpt-4o-mini", text: $modelNameDraft)
                    .font(Theme.mono(13))
                    .disabled(isTesting)
                    .accessibilityLabel("Model Name")
                    .onChange(of: modelNameDraft) { _, _ in llmFeedback = nil }
            }
            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("API Key")
                SecureField("本地服务可留空", text: $apiKeyDraft)
                    .disabled(isTesting)
                    .accessibilityLabel("API Key")
                    .onChange(of: apiKeyDraft) { _, _ in llmFeedback = nil }
                Label("仅保存在 macOS 钥匙串", systemImage: "key.fill")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }
            if baseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http://") {
                Label("HTTP 将明文传输 API Key 和练习统计；远程服务请使用 HTTPS。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(Theme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button("保存配置") { saveLLMConfiguration() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.accentForeground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 6))
                    .disabled(isTesting)
                Button {
                    startLLMTest()
                } label: {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text("测试连通性")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.textSecondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .disabled(isTesting)
            }
            if let llmFeedback {
                feedbackView(llmFeedback)
            }
        }
        .padding(.top, 4)
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Theme.textPrimary)
    }

    private func selectSmartSource(_ source: SmartPracticeSource) {
        guard source != llmSettings.smartSource else { return }
        if source == .algorithm {
            testTask?.cancel()
            testTask = nil
            isTesting = false
            llmFeedback = nil
        }
        llmSettings.setSmartSource(source)
    }

    private func soundButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(isSelected ? Theme.textPrimary : Theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(
                    isSelected ? Theme.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 16) {
                content()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func feedbackView(_ feedback: LLMFeedback) -> some View {
        let text: String
        let color: Color
        let icon: String
        switch feedback {
        case .saved:
            (text, color, icon) = ("配置已保存", Theme.accent, "checkmark.circle.fill")
        case .success(let message):
            (text, color, icon) = (message, Theme.accent, "checkmark.circle.fill")
        case .failure(let message):
            (text, color, icon) = (message, Theme.error, "exclamationmark.triangle.fill")
        }
        return Label(text, systemImage: icon)
            .font(.callout)
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func saveLLMConfiguration() {
        do {
            try llmSettings.saveConfiguration(
                baseURL: baseURLDraft,
                modelName: modelNameDraft,
                apiKey: apiKeyDraft
            )
            llmFeedback = .saved
        } catch {
            llmFeedback = .failure(error.localizedDescription)
        }
    }

    private func startLLMTest() {
        testTask?.cancel()
        isTesting = true
        llmFeedback = nil
        testTask = Task {
            do {
                let elapsed = try await llmSettings.testConnection(
                    baseURL: baseURLDraft,
                    modelName: modelNameDraft,
                    apiKey: apiKeyDraft
                )
                guard !Task.isCancelled else { return }
                llmFeedback = .success(String(format: "连接成功 · %.1f 秒", elapsed))
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                llmFeedback = .failure(error.localizedDescription)
            }
            isTesting = false
        }
    }

    private func clearAll() {
        do {
            try store.clearAll()
            clearError = nil
            controller.resetAfterClear()
        } catch {
            clearError = "清空失败：\(error.localizedDescription)"
        }
    }
}
