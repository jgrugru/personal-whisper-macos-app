import Foundation

@MainActor final class DictationController {
    private let recorder: Recording
    private let transcriber: Transcribing
    private let inserter: Inserting
    private let frontmostPid: () -> pid_t
    private let isSilent: ([Float]) -> Bool
    private let postRollSeconds: Double
    private let maxRecordingSeconds: Double
    private let previewIntervalSeconds: Double
    private let onPreview: (String) -> Void
    private let onTranscript: (String) -> Void
    private let onStateChange: (DictationState, String) -> Void
    private(set) var state: DictationState = .loading
    private var status = Settings.statusLoading
    private var stopPid: pid_t = 0
    private var pressCount = 0
    private var previewTask: Task<Void, Never>?
    private var previewInFlight = false

    init(
        recorder: Recording,
        transcriber: Transcribing,
        inserter: Inserting,
        frontmostPid: @escaping () -> pid_t,
        isSilent: @escaping ([Float]) -> Bool,
        postRollSeconds: Double = Settings.postRollSeconds,
        maxRecordingSeconds: Double = Settings.maxRecordingSeconds,
        previewIntervalSeconds: Double = Settings.previewIntervalSeconds,
        onPreview: @escaping (String) -> Void,
        onTranscript: @escaping (String) -> Void,
        onStateChange: @escaping (DictationState, String) -> Void
    ) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.inserter = inserter
        self.frontmostPid = frontmostPid
        self.isSilent = isSilent
        self.postRollSeconds = postRollSeconds
        self.maxRecordingSeconds = maxRecordingSeconds
        self.previewIntervalSeconds = previewIntervalSeconds
        self.onPreview = onPreview
        self.onTranscript = onTranscript
        self.onStateChange = onStateChange
    }

    func boot() async {
        do {
            try await transcriber.load()
            move(to: .idle)
        } catch {
            // Terminal until relaunch.
            Log.line("DictationController: boot failed: \(error)")
            move(to: .error, status: error.localizedDescription)
        }
    }

    // Toggle: a press in .idle starts recording, a press in .recording stops and transcribes.
    func handlePress() async {
        if state == .recording {
            await stopAndTranscribe()
            return
        }
        guard state == .idle else {
            Log.line("DictationController: press ignored in \(state)")
            return
        }
        do {
            try recorder.start()
        } catch {
            Log.line("DictationController: recorder start failed: \(error)")
            move(to: .idle, status: error.localizedDescription)
            return
        }
        move(to: .recording)
        startPreviews()
        pressCount += 1
        let press = pressCount
        let maxSeconds = maxRecordingSeconds
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(maxSeconds))
            guard let self, self.pressCount == press, self.state == .recording else { return }
            Log.line("DictationController: max length reached, auto-stop")
            await self.stopAndTranscribe()
        }
    }

    private func stopAndTranscribe() async {
        guard state == .recording else {
            Log.line("DictationController: stop ignored in \(state)")
            return
        }
        // Set before the post-roll so a second press, auto-stop or cancel is ignored.
        move(to: .stopping)
        // Toggle mode: the owner may switch to the target app after starting, so compare against the app at stop.
        stopPid = frontmostPid()
        stopPreviews()
        try? await Task.sleep(for: .seconds(postRollSeconds))
        let samples = recorder.stop()
        if Double(samples.count) / Settings.sampleRate < Settings.minRecordingSeconds || isSilent(samples) {
            Log.line("DictationController: discarded \(samples.count) samples (short or silent)")
            move(to: .idle)
            return
        }

        move(to: .transcribing)
        let text: String
        do {
            text = try await transcriber.transcribe(samples)
        } catch {
            Log.line("DictationController: transcribe failed: \(error)")
            move(to: .idle, status: error.localizedDescription)
            return
        }
        guard !text.isEmpty else {
            Log.line("DictationController: empty transcript")
            move(to: .idle)
            return
        }

        // Back up before the hand-off, so the text survives a paste that goes wrong.
        onTranscript(text)

        // The only hand-off point for transcribed text (voice commands hook in here later).
        if frontmostPid() != stopPid {
            Log.line("DictationController: frontmost app changed, copying only")
            inserter.copyOnly(text)
            move(to: .idle, status: Settings.statusAppChanged)
            return
        }
        // Stay .transcribing until the clipboard restore finishes.
        await inserter.insert(text)
        move(to: .idle)
    }

    func handleCancel() {
        guard state == .recording else {
            Log.line("DictationController: cancel ignored in \(state)")
            return
        }
        stopPreviews()
        _ = recorder.stop()
        Log.line("DictationController: cancelled")
        move(to: .idle)
    }

    // One pass at a time: the loop awaits each preview before sleeping again.
    private func startPreviews() {
        let interval = previewIntervalSeconds
        previewTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard let self, !Task.isCancelled, self.state == .recording else { return }
                await self.runPreview()
            }
        }
    }

    private func stopPreviews() {
        if previewInFlight { Log.line("DictationController: preview in flight at stop, final pass may wait for it") }
        previewTask?.cancel()
        previewTask = nil
    }

    private func runPreview() async {
        let samples = Array(recorder.snapshot().suffix(Int(Settings.previewMaxSeconds * Settings.sampleRate)))
        guard Double(samples.count) / Settings.sampleRate >= Settings.minRecordingSeconds, !isSilent(samples) else { return }
        previewInFlight = true
        defer { previewInFlight = false }
        let text: String
        do {
            text = try await transcriber.transcribe(samples)
        } catch {
            Log.line("DictationController: preview failed: \(error)")
            return
        }
        // Previews only feed the panel; stopAndTranscribe stays the only hand-off.
        guard state == .recording, !Task.isCancelled, !text.isEmpty else { return }
        onPreview(text)
    }

    // Idle without an explicit status shows statusReady; other states keep the last status line.
    private func move(to newState: DictationState, status newStatus: String? = nil) {
        state = newState
        status = newStatus ?? (newState == .idle ? Settings.statusReady : status)
        Log.line("DictationController: \(newState), \(status)")
        onStateChange(state, status)
    }
}
