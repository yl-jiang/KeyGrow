import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PracticeController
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
                    Text("所有练习数据仅保存在本机 SwiftData 数据库中，不会上传网络，也不收集任何个人信息。应用不请求辅助功能等全局输入权限，输入内容只在本窗口内生效。")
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
