import ApplicationServices

enum CheckInserter {
    @MainActor static func run() async throws {
        Log.line("CheckInserter: accessibility trusted \(AXIsProcessTrusted()), pasting in \(Settings.checkInserterCountdownSeconds) s")
        try await Task.sleep(for: .seconds(Settings.checkInserterCountdownSeconds))
        await TextInserter().insert(Settings.checkInserterText)
        Log.line("CheckInserter: done")
    }
}
