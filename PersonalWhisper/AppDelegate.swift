import AppKit
@preconcurrency import ApplicationServices
import AVFoundation
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let inserter = TextInserter()
    private let history = TranscriptHistory()
    private let recentMenu = NSMenu(title: Settings.menuRecent)
    private let recentTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
    private let statusLine = NSMenuItem(title: Settings.statusLoading, action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: Settings.menuStartAtLogin, action: nil, keyEquivalent: "")
    private var controller: DictationController?
    private var previewPanel: PreviewPanel?
    private var hotkeyListener: HotkeyListener?
    private var accessibilityTimer: Timer?
    private var accessibilityMissing = false
    private var micDenied = false
    private var lastState = DictationState.loading
    private var lastStatus = Settings.statusLoading

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.line("launched")
        buildStatusItem()
        previewPanel = PreviewPanel()

        let controller = DictationController(
            recorder: Recorder(),
            transcriber: Transcriber(modelFolder: Settings.modelFolder, tokenizerFolder: Settings.tokenizerFolder),
            inserter: inserter,
            frontmostPid: frontmostPid,
            isSilent: isSilent,
            onPreview: { [weak self] text in self?.previewPanel?.show(text) },
            onTranscript: { [weak self] text in self?.history.add(text) },
            onStateChange: { [weak self] state, status in
                self?.show(state, status)
                self?.updatePreview(state)
            }
        )
        self.controller = controller
        startHotkeyListener()

        Task {
            // Ask at launch: a capture opened while the prompt is pending stays silent.
            var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            if micStatus == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            }
            Log.line("microphone authorization \(micStatus.rawValue)")
            micDenied = micStatus != .authorized
            show(lastState, lastStatus)
            await controller.boot()
        }
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        recentMenu.autoenablesItems = false
        recentMenu.delegate = self
        let recentItem = NSMenuItem(title: Settings.menuRecent, action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        menu.addItem(recentItem)
        menu.addItem(menuItem(Settings.menuOpenHistory, #selector(openHistory)))
        menu.addItem(.separator())
        loginItem.target = self
        loginItem.action = #selector(toggleStartAtLogin)
        menu.addItem(loginItem)
        menu.addItem(menuItem(Settings.menuOpenLog, #selector(openLog)))
        menu.addItem(menuItem(Settings.menuQuit, #selector(quit)))
        item.menu = menu
        statusItem = item
        updateLoginCheckmark()
        show(lastState, lastStatus)
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func startHotkeyListener() {
        let listener = HotkeyListener(
            onPress: { [weak self] in Task { await self?.controller?.handlePress() } },
            onRelease: {},   // toggle mode: releasing the chord does nothing; the next press stops
            onCancel: { [weak self] in self?.controller?.handleCancel() }
        )
        hotkeyListener = listener
        guard !listener.start() else { return }

        accessibilityMissing = true
        show(lastState, lastStatus)
        let timer = Timer(timeInterval: Settings.accessibilityPollSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAccessibility() }
        }
        RunLoop.main.add(timer, forMode: .common)
        accessibilityTimer = timer
    }

    private func checkAccessibility() {
        guard AXIsProcessTrusted() else { return }
        Log.line("accessibility granted, restarting hotkey listener")
        accessibilityTimer?.invalidate()
        accessibilityTimer = nil
        hotkeyListener?.stop()
        _ = hotkeyListener?.start()
        accessibilityMissing = false
        show(lastState, lastStatus)
    }

    // A missing permission replaces "Ready" so the owner sees why nothing happens.
    private func show(_ state: DictationState, _ status: String) {
        lastState = state
        lastStatus = status
        let missing = accessibilityMissing ? Settings.statusAccessibility : (micDenied ? Settings.statusMicDenied : nil)
        statusItem?.button?.title = Settings.stateTitles[state] ?? ""
        statusLine.title = status == Settings.statusReady || state == .loading ? (missing ?? status) : status
    }

    // The box stays up through stopping and transcribing; it hides on idle (paste done, cancel) or error.
    private func updatePreview(_ state: DictationState) {
        switch state {
        case .recording: previewPanel?.show(Settings.previewListening)
        case .stopping, .transcribing: break
        case .loading, .idle, .error: previewPanel?.hide()
        }
    }

    private func updateLoginCheckmark() {
        let status = SMAppService.mainApp.status
        loginItem.state = status == .enabled || status == .requiresApproval ? .on : .off
    }

    @objc private func toggleStartAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            Log.line("Start at Login toggle failed: \(error)")
        }
        Log.line("SMAppService.mainApp.status \(service.status.rawValue)")
        updateLoginCheckmark()
        if service.status == .requiresApproval { statusLine.title = Settings.statusLoginApproval }
    }

    // Rebuilt each time the Recent submenu opens: newest first, time plus the start of the text.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard !history.entries.isEmpty else {
            let empty = NSMenuItem(title: Settings.menuNoRecordings, action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for entry in history.entries {
            let preview = entry.text.count > Settings.historyMenuPreviewChars
                ? String(entry.text.prefix(Settings.historyMenuPreviewChars)) + Settings.historyMenuEllipsis
                : entry.text
            let item = menuItem("\(recentTimeFormatter.string(from: entry.date))  \(preview)", #selector(copyRecent(_:)))
            item.representedObject = entry.text
            menu.addItem(item)
        }
    }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        inserter.copyOnly(text)
        Log.line("copied a history entry (\(text.count) chars) to the clipboard")
    }

    @objc private func openHistory() {
        if !NSWorkspace.shared.open(Settings.historyFile) { Log.line("could not open \(Settings.historyFile.path)") }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(Settings.logFolder.appendingPathComponent(Settings.logFileName))
    }

    @objc private func quit() {
        hotkeyListener?.stop()
        NSApp.terminate(nil)
    }
}
