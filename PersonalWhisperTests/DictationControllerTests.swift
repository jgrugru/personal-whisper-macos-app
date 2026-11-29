import Foundation
import XCTest
@testable import PersonalWhisper

@MainActor final class DictationControllerTests: XCTestCase {
    private let speech = [Float](repeating: 0.5, count: 16_000)
    private let tap = [Float](repeating: 0.5, count: 1_600)
    private let silence = [Float](repeating: 0, count: 16_000)
    private let failure = CocoaError(.featureUnsupported)
    private var recorder = FakeRecorder()
    private var inserter = FakeInserter()
    private var pid: pid_t = 1
    private var states: [DictationState] = []
    private var previews: [String] = []
    private var saved: [String] = []
    private var savedBeforeHandOff: [Bool] = []

    // Previews are effectively off (10 s) unless a test passes a short previewInterval.
    private func makeController(_ transcriber: FakeTranscriber, postRoll: Double = 0.01, maxSeconds: Double = 10, previewInterval: Double = 10) -> DictationController {
        DictationController(
            recorder: recorder,
            transcriber: transcriber,
            inserter: inserter,
            frontmostPid: { [unowned self] in self.pid },
            isSilent: isSilent,
            postRollSeconds: postRoll,
            maxRecordingSeconds: maxSeconds,
            previewIntervalSeconds: previewInterval,
            onPreview: { [unowned self] text in self.previews.append(text) },
            onTranscript: { [unowned self] text in
                self.saved.append(text)
                self.savedBeforeHandOff.append(self.inserter.inserted.isEmpty && self.inserter.copied.isEmpty)
            },
            onStateChange: { [unowned self] state, _ in self.states.append(state) }
        )
    }

    private func booted(_ transcriber: FakeTranscriber, postRoll: Double = 0.01, maxSeconds: Double = 10, previewInterval: Double = 10) async -> DictationController {
        let controller = makeController(transcriber, postRoll: postRoll, maxSeconds: maxSeconds, previewInterval: previewInterval)
        await controller.boot()
        XCTAssertEqual(controller.state, .idle)
        return controller
    }

    private func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<300 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("timed out")
    }

    func testShortTapIsDiscarded() async {
        let transcriber = FakeTranscriber(text: "hello")
        let controller = await booted(transcriber)
        recorder.samples = tap
        await controller.handlePress()
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 0)
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testSilentAudioIsDiscarded() async {
        let transcriber = FakeTranscriber(text: "hello")
        let controller = await booted(transcriber)
        recorder.samples = silence
        await controller.handlePress()
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 0)
    }

    func testNormalFlowInserts() async {
        let transcriber = FakeTranscriber(text: "mopping supplies")
        let controller = await booted(transcriber)
        recorder.samples = speech
        await controller.handlePress()
        XCTAssertEqual(controller.state, .recording)
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(inserter.inserted, ["mopping supplies"])
        XCTAssertTrue(inserter.copied.isEmpty)
        XCTAssertEqual(states, [.idle, .recording, .stopping, .transcribing, .idle])
    }

    func testPressWhileTranscribingIsIgnored() async {
        let transcriber = FakeTranscriber(text: "hello", transcribeSeconds: 0.3)
        let controller = await booted(transcriber)
        recorder.samples = speech
        await controller.handlePress()
        let stop = Task { await controller.handlePress() }
        await waitUntil { controller.state == .transcribing }
        await controller.handlePress()
        XCTAssertEqual(controller.state, .transcribing)
        XCTAssertEqual(recorder.startCount, 1)
        await stop.value
        XCTAssertEqual(inserter.inserted, ["hello"])
    }

    func testPressWhileLoadingIsIgnored() async {
        let controller = makeController(FakeTranscriber(text: "hello"))
        await controller.handlePress()
        XCTAssertEqual(controller.state, .loading)
        XCTAssertEqual(recorder.startCount, 0)
    }

    func testBootFailureIsTerminal() async {
        let controller = makeController(FakeTranscriber(loadError: failure))
        await controller.boot()
        XCTAssertEqual(controller.state, .error)
        await controller.handlePress()
        XCTAssertEqual(controller.state, .error)
        XCTAssertEqual(recorder.startCount, 0)
    }

    func testRecorderStartFailureReturnsToIdle() async {
        let controller = await booted(FakeTranscriber(text: "hello"))
        recorder.startError = failure
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
    }

    func testTranscriberFailureReturnsToIdle() async {
        let controller = await booted(FakeTranscriber(transcribeError: failure))
        recorder.samples = speech
        await controller.handlePress()
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testAppChangedAfterStopCopiesOnly() async {
        let controller = await booted(FakeTranscriber(text: "hello", transcribeSeconds: 0.2))
        recorder.samples = speech
        await controller.handlePress()
        let stop = Task { await controller.handlePress() }
        await waitUntil { controller.state == .transcribing }
        pid = 2
        await stop.value
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(inserter.copied, ["hello"])
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testSwitchingAppBeforeStopPressStillInserts() async {
        let controller = await booted(FakeTranscriber(text: "hello"))
        recorder.samples = speech
        await controller.handlePress()
        pid = 2
        await controller.handlePress()
        XCTAssertEqual(inserter.inserted, ["hello"])
        XCTAssertTrue(inserter.copied.isEmpty)
    }

    func testRecordingContinuesUntilSecondPress() async {
        let controller = await booted(FakeTranscriber(text: "hello"))
        recorder.samples = speech
        await controller.handlePress()
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(controller.state, .recording)
        XCTAssertEqual(recorder.stopCount, 0)
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(recorder.startCount, 1)
        XCTAssertEqual(recorder.stopCount, 1)
        XCTAssertEqual(inserter.inserted, ["hello"])
    }

    func testCancelDiscards() async {
        let transcriber = FakeTranscriber(text: "hello")
        let controller = await booted(transcriber)
        recorder.samples = speech
        await controller.handlePress()
        controller.handleCancel()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(recorder.stopCount, 1)
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 0)
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testCancelWhileIdleOrTranscribingIsIgnored() async {
        let transcriber = FakeTranscriber(text: "hello", transcribeSeconds: 0.2)
        let controller = await booted(transcriber)
        recorder.samples = speech
        controller.handleCancel()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(recorder.stopCount, 0)
        await controller.handlePress()
        let stop = Task { await controller.handlePress() }
        await waitUntil { controller.state == .transcribing }
        controller.handleCancel()
        await stop.value
        XCTAssertEqual(inserter.inserted, ["hello"])
    }

    func testCancelDuringStoppingIsIgnored() async {
        let transcriber = FakeTranscriber(text: "hello")
        let controller = await booted(transcriber, postRoll: 0.2)
        recorder.samples = speech
        await controller.handlePress()
        let stop = Task { await controller.handlePress() }
        await waitUntil { controller.state == .stopping }
        controller.handleCancel()
        await stop.value
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 1)
        XCTAssertEqual(inserter.inserted, ["hello"])
    }

    func testAutoStopAtMaxLengthTranscribesOnce() async {
        let transcriber = FakeTranscriber(text: "hello")
        let controller = await booted(transcriber, maxSeconds: 0.05)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { await transcriber.transcribeCount == 1 && controller.state == .idle }
        try? await Task.sleep(for: .milliseconds(100))
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 1)
        XCTAssertEqual(recorder.stopCount, 1)
        XCTAssertEqual(inserter.inserted, ["hello"])
        // After an auto-stop the next press starts a new recording.
        await controller.handlePress()
        XCTAssertEqual(controller.state, .recording)
        XCTAssertEqual(recorder.startCount, 2)
        controller.handleCancel()
    }

    func testPreviewReportedWhileRecording() async {
        let controller = await booted(FakeTranscriber(text: "mopping"), previewInterval: 0.02)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { !self.previews.isEmpty }
        XCTAssertEqual(previews.first, "mopping")
        XCTAssertEqual(controller.state, .recording)
        controller.handleCancel()
    }

    func testPreviewNeverInsertsOrCopies() async {
        let controller = await booted(FakeTranscriber(text: "mopping"), previewInterval: 0.02)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { self.previews.count >= 3 }
        XCTAssertTrue(inserter.inserted.isEmpty)
        XCTAssertTrue(inserter.copied.isEmpty)
        controller.handleCancel()
    }

    func testCancelStopsPreviewsAndDropsLateResult() async {
        let transcriber = FakeTranscriber(text: "mopping", transcribeSeconds: 0.1)
        let controller = await booted(transcriber, previewInterval: 0.02)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { await transcriber.transcribeCount == 1 }
        controller.handleCancel()
        try? await Task.sleep(for: .milliseconds(200))
        let count = await transcriber.transcribeCount
        XCTAssertEqual(count, 1)
        XCTAssertTrue(previews.isEmpty)
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testNormalFlowWithPreviewsInsertsOnce() async {
        let transcriber = FakeTranscriber(text: "mopping supplies")
        let controller = await booted(transcriber, previewInterval: 0.02)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { self.previews.count >= 2 }
        await controller.handlePress()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(inserter.inserted, ["mopping supplies"])
        XCTAssertTrue(inserter.copied.isEmpty)
        let previewCount = previews.count
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(previews.count, previewCount)
    }

    func testTranscriptSavedBeforeInsert() async {
        let controller = await booted(FakeTranscriber(text: "mopping supplies"))
        recorder.samples = speech
        await controller.handlePress()
        await controller.handlePress()
        XCTAssertEqual(saved, ["mopping supplies"])
        XCTAssertEqual(savedBeforeHandOff, [true])
        XCTAssertEqual(inserter.inserted, ["mopping supplies"])
    }

    func testTranscriptSavedBeforeCopyOnlyWhenAppChanged() async {
        let controller = await booted(FakeTranscriber(text: "hello", transcribeSeconds: 0.2))
        recorder.samples = speech
        await controller.handlePress()
        let stop = Task { await controller.handlePress() }
        await waitUntil { controller.state == .transcribing }
        pid = 2
        await stop.value
        XCTAssertEqual(saved, ["hello"])
        XCTAssertEqual(savedBeforeHandOff, [true])
        XCTAssertEqual(inserter.copied, ["hello"])
    }

    func testNothingSavedForEmptySilentOrCancelled() async {
        let controller = await booted(FakeTranscriber(text: ""))
        recorder.samples = speech
        await controller.handlePress()
        await controller.handlePress()
        recorder.samples = silence
        await controller.handlePress()
        await controller.handlePress()
        recorder.samples = speech
        await controller.handlePress()
        controller.handleCancel()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertTrue(saved.isEmpty)
    }

    func testPreviewsAreNotSaved() async {
        let controller = await booted(FakeTranscriber(text: "mopping"), previewInterval: 0.02)
        recorder.samples = speech
        await controller.handlePress()
        await waitUntil { self.previews.count >= 2 }
        controller.handleCancel()
        XCTAssertTrue(saved.isEmpty)
    }
}
