import SwiftUI
import SwiftData

@main
struct KeyGrowApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 920, minHeight: 600)
        }
        .defaultSize(width: 1000, height: 640)
        .windowStyle(.hiddenTitleBar)
        .modelContainer(for: [PracticeSession.self, SessionKeyStat.self, SpeedSample.self])
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    NotificationCenter.default.post(name: .keyGrowOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

extension Notification.Name {
    static let keyGrowOpenSettings = Notification.Name("KeyGrow.openSettings")
}
