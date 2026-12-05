import AppKit
import CoreAudio
import ApplicationServices
import Observation

/// Slack のハドル中のみ、前面かどうかに関わらず、⌘⇧Space をイベントタップで握りつぶす。
@Observable
final class ShortcutBlocker {
    static let slackBundleID = "com.tinyspeck.slackmacgap"
    static let raycastBundleID = "com.raycast.macos"
    private static let spaceKeyCode: Int64 = 49

    var isEnabled: Bool = UserDefaults.standard.object(forKey: "isEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "isEnabled") }
    }
    /// 握りつぶしたあと Raycast を前面化する (Raycast のホットキーもタップで止まってしまうため)
    var forwardToRaycast: Bool = UserDefaults.standard.object(forKey: "forwardToRaycast") as? Bool ?? true {
        didSet { UserDefaults.standard.set(forwardToRaycast, forKey: "forwardToRaycast") }
    }
    private(set) var isRunning = false
    /// ⌘⇧Space を検知した回数 / 破棄した回数 (デバッグ用)
    private(set) var seenCount = 0
    private(set) var blockedCount = 0
    /// Slack のハドルウィンドウが存在するか (1 秒ごとに更新)
    private(set) var inHuddle = false
    /// 検出の根拠 (メニュー表示用)
    private(set) var huddleReason = ""
    /// 直近に見えた Slack のウィンドウタイトル (デバッグ用)
    private(set) var slackTitles: [String] = []
    private(set) var hasPermission = AXIsProcessTrusted()
    /// 入力監視の許可 (キーボードのイベントタップに必要)
    private(set) var hasInputMonitoring = CGPreflightListenEventAccess()
    private(set) var tapError = ""

    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var retryTimer: Timer?

    init() {
        trackFrontmost()
        start()
        // 権限が付与されるまで再試行
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.start() }
        }
        huddleTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHuddle() }
        }
    }

    @ObservationIgnored private var huddleTimer: Timer?
    /// Raycast を開く直前に最前面だったアプリ
    @ObservationIgnored private var previousApp: NSRunningApplication?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    private func trackFrontmost() {
        previousApp = NSWorkspace.shared.frontmostApplication
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Self.raycastBundleID,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated { self?.previousApp = app }
        }
    }

    /// Slack のウィンドウタイトルに「Huddle / ハドル」を含むものがあればハドル中とみなす。
    private func updateHuddle() {
        var found = false
        var reason = ""
        var titles: [String] = []
        if Self.slackIsUsingAudio() { found = true; reason = "音声" }
        if AXIsProcessTrusted(),
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.slackBundleID).first {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.2)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
               let windows = value as? [AXUIElement] {
                for w in windows {
                    var t: CFTypeRef?
                    if AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) == .success,
                       let title = t as? String {
                        titles.append(title)
                        if title.localizedCaseInsensitiveContains("huddle") || title.contains("ハドル") {
                            found = true
                            reason = reason.isEmpty ? "ウィンドウ" : reason
                        }
                    }
                }
            }
        }
        if inHuddle != found { inHuddle = found }
        if huddleReason != reason { huddleReason = reason }
        if slackTitles != titles { slackTitles = titles }
    }

    /// Slack (ヘルパー含む) の音声入出力が動作中か。ハドル中は通話音声で true になる。
    private static func slackIsUsingAudio() -> Bool {
        func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        var listAddr = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size, &ids) == noErr else { return false }

        for id in ids {
            var bidAddr = address(kAudioProcessPropertyBundleID)
            var bid: CFString = "" as CFString
            var bidSize = UInt32(MemoryLayout<CFString>.size)
            guard AudioObjectGetPropertyData(id, &bidAddr, 0, nil, &bidSize, &bid) == noErr,
                  (bid as String).hasPrefix(slackBundleID) else { continue }
            var runAddr = address(kAudioProcessPropertyIsRunning)
            var running: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &runAddr, 0, nil, &runSize, &running) == noErr, running != 0 { return true }
        }
        return false
    }

    func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    func openInputMonitoringSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        NSWorkspace.shared.open(url)
    }

    private var requestedInput = false

    private func start() {
        guard tap == nil else { return }
        hasInputMonitoring = CGPreflightListenEventAccess()
        if !hasInputMonitoring && !requestedInput {
            requestedInput = true
            _ = CGRequestListenEventAccess()
        }
        if !AXIsProcessTrusted() {
            hasPermission = false
            if retryTimer == nil || !promptedOnce {
                promptedOnce = true
                let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            }
            return
        }
        hasPermission = true

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let blocker = Unmanaged<ShortcutBlocker>.fromOpaque(refcon).takeUnretainedValue()
            return blocker.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            tapError = "イベントタップを作成できません"
            return
        }
        tapError = ""

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        retryTimer?.invalidate()
        retryTimer = nil
    }

    private var promptedOnce = false

    /// Raycast が最前面なら、直前に使っていたアプリへ戻して閉じる (Raycast はフォーカスを失うと閉じる)。
    /// そうでなければ Raycast を前面化する。
    private func toggleRaycast() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier == Self.raycastBundleID {
            if let prev = previousApp, !prev.isTerminated {
                prev.activate()
            } else {
                // 戻り先が不明なら Esc を送る
                for down in [true, false] {
                    CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?
                        .postToPid(front!.processIdentifier)
                }
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.raycastBundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            MainActor.assumeIsolated { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }
            return pass
        }
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.keyboardEventKeycode) == Self.spaceKeyCode
        else { return pass }

        let relevant: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        guard event.flags.intersection(relevant) == [.maskCommand, .maskShift] else { return pass }

        return MainActor.assumeIsolated {
            if type == .keyDown { seenCount += 1 }
            guard isEnabled, inHuddle
            else { return pass }

            if type == .keyDown { blockedCount += 1 }
            if type == .keyDown, forwardToRaycast,
               event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                toggleRaycast()
            }
            return nil
        }
    }
}
