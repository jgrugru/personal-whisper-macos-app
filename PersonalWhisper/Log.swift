import Foundation

enum Log {
    private static let lock = NSLock()
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = Settings.logTimestampFormat
        return formatter
    }()

    static func line(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let text = "\(formatter.string(from: Date())) \(message)\n"
        FileHandle.standardError.write(Data(text.utf8))
        append(text)
    }

    private static func append(_ text: String) {
        let manager = FileManager.default
        let file = Settings.logFolder.appendingPathComponent(Settings.logFileName)
        try? manager.createDirectory(at: Settings.logFolder, withIntermediateDirectories: true)
        if let size = (try? manager.attributesOfItem(atPath: file.path))?[.size] as? Int, size > Settings.logRotateBytes {
            let rotated = Settings.logFolder.appendingPathComponent(Settings.logRotatedFileName)
            try? manager.removeItem(at: rotated)
            try? manager.moveItem(at: file, to: rotated)
        }
        if !manager.fileExists(atPath: file.path) {
            manager.createFile(atPath: file.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(text.utf8))
    }
}
