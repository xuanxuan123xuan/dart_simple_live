@testable import SimpleLiveTVOS
import Foundation
import XCTest

final class PlaybackRecoveryTests: XCTestCase {
    func testPlaybackProgressIgnoresBriefClockGapsAndDetectsSustainedStalls() throws {
        let start = ContinuousClock.now
        func time(_ ms: Int) -> ContinuousClock.Instant { start.advanced(by: .milliseconds(ms)) }
        var progress = PlaybackProgress(now: start)

        XCTAssertNil(try progress.observe(position: .nan, now: time(350)))
        XCTAssertNil(try progress.observe(position: 60, now: time(700)))
        XCTAssertFalse(progress.hasStarted)
        XCTAssertEqual(try progress.observe(position: 60.35, now: time(1_050)), .playing)
        XCTAssertNil(try progress.observe(position: 60.35, now: time(1_400)))
        XCTAssertNil(try progress.observe(position: 60.35, now: time(1_750)))
        XCTAssertEqual(try progress.observe(position: 60.35, now: time(2_100)), .buffering)
        XCTAssertEqual(try progress.observe(position: 60.70, now: time(2_450)), .playing)
        XCTAssertThrowsError(try progress.observe(position: 60.70, now: time(17_500)))
    }

    @MainActor
    func testMissingStreamOnlyMeansOfflineWithExplicitPresence() async {
        let offline = await PlaybackIssue.classify(LiveProviderError.noPlayback) { false }
        let live = await PlaybackIssue.classify(LiveProviderError.noPlayback) { true }
        let unknown = await PlaybackIssue.classify(LiveProviderError.noPlayback) { nil }
        let networkFailure = await PlaybackIssue.classify(LiveProviderError.noPlayback) { throw URLError(.timedOut) }
        XCTAssertEqual(offline, .offline)
        for issue in [live, unknown, networkFailure] {
            XCTAssertEqual(issue, .failed(LiveProviderError.noPlayback.localizedDescription))
        }
        let explicitOffline = await PlaybackIssue.classify(LiveProviderError.offline) {
            XCTFail("Explicit provider state should not trigger a second request")
            return nil
        }
        XCTAssertEqual(explicitOffline, .offline)
    }

    func testCountdownRoundsUpAndStopsAtZero() {
        let now = Date(timeIntervalSince1970: 5_000)
        XCTAssertEqual(SleepTimerDisplay.remaining(until: now.addingTimeInterval(60.2), now: now), "1:01")
        XCTAssertEqual(SleepTimerDisplay.remaining(until: now.addingTimeInterval(0.01), now: now), "0:01")
        XCTAssertEqual(SleepTimerDisplay.remaining(until: now.addingTimeInterval(-90), now: now), "0:00")
    }
}
