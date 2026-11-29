@MainActor enum CheckHotkey {
    private static var listener: HotkeyListener?

    // Needs the NSApplication run loop (see main.swift) for monitor events and the poll timer; runs until killed.
    static func run() {
        let listener = HotkeyListener(
            onPress: { Log.line("CheckHotkey: press") },
            onRelease: { Log.line("CheckHotkey: release") },
            onCancel: { Log.line("CheckHotkey: cancel") }
        )
        let trusted = listener.start()
        Log.line("CheckHotkey: listening (trusted = \(trusted)); hold ⌃⌥ to test")
        self.listener = listener
    }
}
