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
    }
}
