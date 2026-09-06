import XCTest
@testable import AudioTranscriber

final class RecordingStartPolicyTests: XCTestCase {
    func testRepeatedDragUpdatesStartOnlyOneRecordingAttempt() {
        var policy = RecordingStartPolicy()

        let admittedStarts = (0..<8).compactMap { _ in
            policy.begin(isRecording: false)
        }

        XCTAssertEqual(admittedStarts.count, 1)
    }

    func testCancelledAttemptCannotFinishStartingAfterFingerIsReleased() throws {
        var policy = RecordingStartPolicy()
        let attempt = try XCTUnwrap(policy.begin(isRecording: false))

        policy.cancel()

        XCTAssertFalse(policy.allowsContinuation(for: attempt))
    }

    func testFinishingOldAttemptDoesNotClearNewAttempt() throws {
        var policy = RecordingStartPolicy()
        let oldAttempt = try XCTUnwrap(policy.begin(isRecording: false))
        policy.cancel()
        let newAttempt = try XCTUnwrap(policy.begin(isRecording: false))

        policy.finish(oldAttempt)

        XCTAssertTrue(policy.allowsContinuation(for: newAttempt))
    }
}

final class HoldToRecordGestureStateTests: XCTestCase {
    func testQuickTapDiscardsCaptureAndShowsHoldHint() {
        var state = HoldToRecordGestureState()

        XCTAssertTrue(state.pressBegan())
        XCTAssertFalse(state.audioCaptureStarted())

        XCTAssertEqual(state.release(), .showHoldHint)
        XCTAssertEqual(state.phase, .idle)
    }

    func testRecordingStartsOnlyAfterThresholdAndAudioAreReady() {
        var state = HoldToRecordGestureState()

        XCTAssertTrue(state.pressBegan())
        XCTAssertFalse(state.audioCaptureStarted())
        XCTAssertEqual(state.phase, .arming)

        XCTAssertTrue(state.holdThresholdReached())
        XCTAssertEqual(state.phase, .recording)
        XCTAssertEqual(state.release(), .finish)
    }

    func testThresholdCanBeReachedBeforeAudioStartupFinishes() {
        var state = HoldToRecordGestureState()

        XCTAssertTrue(state.pressBegan())
        XCTAssertFalse(state.holdThresholdReached())
        XCTAssertEqual(state.phase, .arming)

        XCTAssertTrue(state.audioCaptureStarted())
        XCTAssertEqual(state.phase, .recording)
    }

    func testReleaseWhileStartupIsPendingPreventsLateRecording() {
        var state = HoldToRecordGestureState()

        XCTAssertTrue(state.pressBegan())
        XCTAssertFalse(state.holdThresholdReached())
        XCTAssertEqual(state.release(), .cancel)

        XCTAssertFalse(state.audioCaptureStarted())
        XCTAssertEqual(state.phase, .idle)
    }

    func testSlideAwayCancelsDuringArming() {
        var state = HoldToRecordGestureState()

        XCTAssertTrue(state.pressBegan())

        XCTAssertEqual(state.cancel(), .cancel)
        XCTAssertEqual(state.phase, .idle)
    }
}
