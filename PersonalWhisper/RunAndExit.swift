import Foundation

func runAndExit(_ body: @escaping @Sendable () async throws -> Void) -> Never {
    Task.detached {
        do {
            try await body()
            exit(0)
        } catch {
            Log.line("failed: \(error)")
            exit(1)
        }
    }
    dispatchMain()
}
