import AppKit

let arguments = CommandLine.arguments
if arguments.contains(Settings.argSelfTest) { runAndExit { try await SelfTest.run() } }
if arguments.contains(Settings.argCheckRecorder) { runAndExit { try await CheckRecorder.run() } }
if arguments.contains(Settings.argCheckInserter) { runAndExit { try await CheckInserter.run() } }

let app = NSApplication.shared
if arguments.contains(Settings.argCheckHotkey) {
    // Global monitors and Timers need the NSApplication run loop, which runAndExit's dispatchMain() does not run.
    app.setActivationPolicy(.accessory)
    CheckHotkey.run()
    app.run()
} else if ProcessInfo.processInfo.environment[Settings.xcTestEnvironmentKey] != nil {
    // Hosted unit tests: no delegate, so no model load, prompts or monitors.
    app.run()
} else {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
