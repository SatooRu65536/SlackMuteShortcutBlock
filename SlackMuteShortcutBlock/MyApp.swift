import SwiftUI

@main struct MyApp: App {
    @State private var blocker = ShortcutBlocker()

    var body: some Scene {
        // ハドル中だけ表示する。ただしタップが動いていない (権限不足など) 間は設定できるよう常に表示する。
        MenuBarExtra(
            "SlackMuteShortcutBlock",
            systemImage: blocker.isRunning ? "shield.fill" : "shield.slash",
            isInserted: Binding(get: { blocker.inHuddle || !blocker.isRunning }, set: { _ in })
        ) {
            ContentView(blocker: blocker)
        }
        .menuBarExtraStyle(.menu)
    }
}
