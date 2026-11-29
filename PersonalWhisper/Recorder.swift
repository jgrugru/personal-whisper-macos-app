import AVFoundation
import os

// start(), stop() and the configuration-change handler all run on the main thread;
// only the tap closure runs on the audio thread, and it touches only `samples`.
final class Recorder: Recording, @unchecked Sendable {
    private let samples = OSAllocatedUnfairLock(initialState: [Float]())
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var isRecording = false

    init() {}

    func start() throws {
        guard !isRecording else {
            Log.line("Recorder: start() while already recording, ignored")
            return
        }
        samples.withLock { $0.removeAll() }
        try openEngine()
        isRecording = true
    }

    func stop() -> [Float] {
        guard isRecording else {
            Log.line("Recorder: stop() without start(), ignored")
            return []
        }
        isRecording = false
        closeEngine()
        let captured = samples.withLock { buffer in
            defer { buffer.removeAll() }
            return buffer
        }
        Log.line("Recorder: stopped, \(captured.count) samples")
        return captured
    }

    func snapshot() -> [Float] {
        samples.withLock { $0 }
    }

    private func openEngine() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let device = AVCaptureDevice.default(for: .audio)?.localizedName ?? "unknown"
        Log.line("Recorder: input device \(device), format \(format)")
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInputDevice }
        guard
            let monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
            let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Settings.sampleRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: monoFormat, to: outFormat)
        else { throw RecorderError.engineStartFailed("cannot convert from \(format)") }

        nonisolated(unsafe) var firstBufferLogged = false
        let openedAt = ContinuousClock.now
        let ratio = Settings.sampleRate / format.sampleRate
        input.installTap(onBus: 0, bufferSize: 0, format: format) { [samples] buffer, _ in
            if !firstBufferLogged {
                firstBufferLogged = true
                Log.line("Recorder: first buffer \(ContinuousClock.now - openedAt) after engine start")
            }
            guard
                let source = buffer.floatChannelData,
                let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: buffer.frameLength),
                let monoData = mono.floatChannelData
            else { return }
            // Channel 0 only; stride is 1 for non-interleaved and channelCount for interleaved.
            let stride = buffer.stride
            for frame in 0..<Int(buffer.frameLength) { monoData[0][frame] = source[0][frame * stride] }
            mono.frameLength = buffer.frameLength

            let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
            // The converter calls this block synchronously inside convert(), on this thread.
            nonisolated(unsafe) var fed = false
            nonisolated(unsafe) let monoInput = mono
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return monoInput
            }
            guard error == nil, let outData = out.floatChannelData else { return }
            let converted = Array(UnsafeBufferPointer(start: outData[0], count: Int(out.frameLength)))
            samples.withLock { $0.append(contentsOf: converted) }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw RecorderError.engineStartFailed(error.localizedDescription)
        }
        self.engine = engine
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.handleConfigurationChange()
        }
    }

    private func closeEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    // AirPods switch to headset mode right after the mic opens, which fires this.
    private func handleConfigurationChange() {
        guard isRecording else { return }
        Log.line("Recorder: audio configuration changed, restarting engine")
        closeEngine()
        do {
            try openEngine()
        } catch {
            Log.line("Recorder: restart failed (\(error)), keeping \(samples.withLock { $0.count }) samples")
        }
    }
}
