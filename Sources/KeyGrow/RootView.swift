import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var store = SessionStore()
    @StateObject private var controller = PracticeController()
    @StateObject private var llmSettings = LLMSettingsStore()
    @State private var selection: NavItem = .practice
    @AppStorage("sidebarVisible") private var showsSidebar = false
    @State private var hoveredItem: NavItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum NavItem: String, Hashable {
        case practice
        case stats
        case settings
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                VStack(alignment: .leading, spacing: 4) {
                    sidebarItem(.practice, title: "练习", systemImage: "keyboard")
                    sidebarItem(.stats, title: "统计", systemImage: "chart.line.uptrend.xyaxis")
                    sidebarItem(.settings, title: "设置", systemImage: "gearshape")
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.top, 16)
                .frame(width: 144)
                .frame(maxHeight: .infinity)
                .background(Theme.sidebar)
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Group {
                switch selection {
                case .practice:
                    PracticeView(controller: controller, store: store, llmSettings: llmSettings)
                case .stats:
                    StatsView { selection = .practice }
                case .settings:
                    SettingsView(store: store, controller: controller, llmSettings: llmSettings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 600)
        .background(Theme.background)
        .toolbarBackground(Theme.background, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    showsSidebar.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(showsSidebar ? "隐藏边栏（Ctrl+Cmd+S）" : "显示边栏（Ctrl+Cmd+S）")
                .accessibilityLabel(showsSidebar ? "隐藏边栏" : "显示边栏")
                .keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
        .tint(Theme.accent)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showsSidebar)
        .onReceive(NotificationCenter.default.publisher(for: .keyGrowOpenSettings)) { _ in
            selection = .settings
        }
        .onAppear {
            store.attach(modelContext)
            controller.attach(store, llmSettings: llmSettings)
        }
    }

    private func sidebarItem(_ item: NavItem, title: String, systemImage: String) -> some View {
        let isSelected = selection == item
        let background: Color
        if isSelected {
            background = Theme.accent.opacity(0.12)
        } else if hoveredItem == item {
            background = Theme.textPrimary.opacity(0.05)
        } else {
            background = .clear
        }

        return Button {
            selection = item
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Theme.accent : Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(background, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            if isHovering {
                hoveredItem = item
            } else if hoveredItem == item {
                hoveredItem = nil
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
