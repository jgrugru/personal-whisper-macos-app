import Foundation

// The last historyCount final transcripts, newest first, saved as JSON. Text only; never audio.
@MainActor final class TranscriptHistory {
    private let fileURL: URL
    private(set) var entries: [TranscriptEntry] = []

    init(fileURL: URL = Settings.historyFile) {
        self.fileURL = fileURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([TranscriptEntry].self, from: Data(contentsOf: fileURL))
            Log.line("TranscriptHistory: loaded \(entries.count) entries")
        } catch {
            Log.line("TranscriptHistory: load failed, starting empty: \(error)")
        }
    }

    func add(_ text: String, date: Date = Date()) {
        entries = Array(([TranscriptEntry(date: date, text: text)] + entries).prefix(Settings.historyCount))
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            // .atomic writes a temp file and renames it, so a crash never leaves a half-written history.
            try encoder.encode(entries).write(to: fileURL, options: .atomic)
            Log.line("TranscriptHistory: saved \(text.count) chars, \(entries.count) entries")
        } catch {
            Log.line("TranscriptHistory: save failed: \(error)")
        }
    }
}
