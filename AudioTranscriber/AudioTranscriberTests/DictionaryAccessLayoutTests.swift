import SwiftUI
import UIKit
import XCTest
@testable import AudioTranscriber

@MainActor
final class DictionaryAccessLayoutTests: XCTestCase {
    func testDictionaryButtonDoesNotOverlapBottomAction() throws {
        let framesCaptured = expectation(description: "SwiftUI layout frames captured")
        var capturedFrames: [String: CGRect] = [:]
        var didCapture = false
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIHostingController(
            rootView: ReplyCoachFullScreenCoverProbe { frames in
                guard frames["dictionary-access-button"] != nil,
                      frames["bottom-action-button"] != nil else { return }
                capturedFrames = frames
                if !didCapture {
                    didCapture = true
                    framesCaptured.fulfill()
                }
            }
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        wait(for: [framesCaptured], timeout: 1)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        let dictionaryFrame = try XCTUnwrap(
            capturedFrames["dictionary-access-button"],
            "Expected the shared dictionary access button frame"
        )
        let bottomActionFrame = try XCTUnwrap(
            capturedFrames["bottom-action-button"],
            "Expected the bottom action button frame"
        )

        XCTAssertFalse(
            dictionaryFrame.intersects(bottomActionFrame),
            "Dictionary button \(dictionaryFrame) overlaps bottom action \(bottomActionFrame)"
        )
        XCTAssertLessThanOrEqual(
            dictionaryFrame.maxY,
            UIScreen.main.bounds.maxY - DictionaryAccessLayout.minimumBottomClearance,
            "Dictionary button \(dictionaryFrame) is too close to the screen's rounded bottom edge"
        )

        window.isHidden = true
    }
}

private struct ReplyCoachFullScreenCoverProbe: View {
    let onFramesChanged: ([String: CGRect]) -> Void
    @State private var isPresented = true

    var body: some View {
        Color.clear
            .fullScreenCover(isPresented: $isPresented) {
                ReplyCoachSheetView(
                    messages: [
                        ReplyCoachMessage(
                            speaker: .them,
                            japanese: "ないよ。",
                            translation: "We don't have it."
                        )
                    ],
                    isActive: true,
                    isLoading: false,
                    errorMessage: nil,
                    nextSpeaker: .me,
                    canRequestSuggestion: true,
                    canClearThread: true,
                    colorScheme: .dark,
                    onAppear: {},
                    onClose: {},
                    onClear: {},
                    onGenerate: {}
                )
                .onPreferenceChange(
                    DictionaryAccessLayoutFrameKey.self,
                    perform: onFramesChanged
                )
            }
    }
}
