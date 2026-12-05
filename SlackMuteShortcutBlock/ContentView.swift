import SwiftUI

struct ContentView: View {
    @Bindable var blocker: ShortcutBlocker

    var body: some View {
        Toggle("Slackハドル中は ⌘⇧Space を無効化", isOn: $blocker.isEnabled)
        Text(blocker.inHuddle ? "ハドル検出: 中 (\(blocker.huddleReason))" : "ハドル検出: なし")
        Text("タップ: \(blocker.isRunning ? "動作中" : "停止") / 検知 \(blocker.seenCount) / 破棄 \(blocker.blockedCount)")
        Text("Slackウィンドウ: " + (blocker.slackTitles.isEmpty ? "(なし)" : blocker.slackTitles.map { $0.isEmpty ? "(無題)" : $0 }.joined(separator: " | ")))
        Toggle("代わりに Raycast を起動", isOn: $blocker.forwardToRaycast)

        if !blocker.hasPermission || !blocker.hasInputMonitoring || !blocker.tapError.isEmpty {
            Divider()
            Text("アクセシビリティ: " + (blocker.hasPermission ? "OK" : "未許可"))
            Text("入力監視: " + (blocker.hasInputMonitoring ? "OK" : "未許可"))
            if !blocker.tapError.isEmpty { Text(blocker.tapError) }
            Button("アクセシビリティ設定を開く") { blocker.openSettings() }
            Button("入力監視設定を開く") { blocker.openInputMonitoringSettings() }
        }

        Divider()
        Button("終了") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
