import AppKit
@preconcurrency import ApplicationServices

@MainActor final class HotkeyListener {
    private let onPress: () -> Void
    private let onRelease: () -> Void
    private let onCancel: () -> Void
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var confirmTask: Task<Void, Never>?
    private var chordHeld = false
    private var pressed = false

    init(onPress: @escaping () -> Void, onRelease: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.onPress = onPress
        self.onRelease = onRelease
        self.onCancel = onCancel
    }

    func start() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        Log.line("HotkeyListener: accessibility trusted = \(trusted)")

        // Global monitor handlers are delivered on the main thread.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            let type = event.type
            let flags = event.modifierFlags
            MainActor.assumeIsolated { self?.handle(type: type, flags: flags) }
        }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.interrupt() }
            })
        }
        return trusted
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        reset()
    }

    private func isHeld(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == Settings.hotkeyModifiers
    }

    private func handle(type: NSEvent.EventType, flags: NSEvent.ModifierFlags) {
        if type == .keyDown {
            keyDown()
            return
        }
        let held = isHeld(flags)
        if held && !chordHeld { chordDown() }
        if !held && chordHeld { chordUp() }
    }

    private func chordDown() {
        chordHeld = true
        // Poll while held: global monitors miss the release during secure input.
        let timer = Timer(timeInterval: Settings.pollSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        confirmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Settings.pressConfirmSeconds))
            guard !Task.isCancelled, let self, self.chordHeld else { return }
            self.confirmTask = nil
            self.pressed = true
            self.onPress()
        }
    }

    private func chordUp() {
        let wasPressed = pressed
        reset()
        if wasPressed { onRelease() }
    }

    private func keyDown() {
        guard chordHeld else { return }
        confirmTask?.cancel()
        confirmTask = nil
        if pressed {
            pressed = false
            onCancel()
        }
    }

    private func poll() {
        if !isHeld(NSEvent.modifierFlags) { chordUp() }
    }

    private func interrupt() {
        let wasPressed = pressed
        reset()
        if wasPressed { onCancel() }
    }

    private func reset() {
        confirmTask?.cancel()
        confirmTask = nil
        pollTimer?.invalidate()
        pollTimer = nil
        chordHeld = false
        pressed = false
    }
}
