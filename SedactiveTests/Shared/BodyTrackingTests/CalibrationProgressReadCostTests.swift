import Foundation
import Testing
@testable import Sedactive

/// Calibration freeze (1 December 2026): main-actor code reads the calibration `progress` about
/// 700 times a second while calibrating (measured through the live composition), each read under
/// the tracking gate's lock the camera worker also needs. Each read used to rerun the agreement
/// search for both players: about 1 ms with full, noisy 40-sample windows (Simulator, Debug), so
/// reads alone could take most of the main thread exactly when calibration was struggling. The
/// count is now kept with each window. Its value is unchanged.
nonisolated struct CalibrationProgressReadCostTests {
    typealias T = SpanMajorityCalibrationTests

    /// Fills both players' windows with jittery estimates (the iPad's head-top jumps and sub-row
    /// noise, never quite agreeing), without ever completing.
    static func noisySession(distinct: Bool) throws -> CalibrationSession {
        let (f, initial, stamp) = try LiveVisionFixtures.sessionFixture(); var session = initial
        var seed: UInt64 = 0x5EED
        func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
        func jitter() -> Double {
            let rows = Double(Int(next() * 7) - 3)
            return (distinct ? rows + (next() - 0.5) * 0.98 : rows) * T.row
        }
        for i in 0..<60 {
            let p1 = T.Reading(crown: T.crown + 3 * jitter(), leftSole: T.sole + jitter(), rightSole: T.sole + jitter())
            let p2 = T.Reading(crown: T.crown + 3 * jitter(), leftSole: T.sole + jitter(), rightSole: T.sole + jitter())
            try T.sample(i, p1, p2: p2, session: &session, f: f, stamp: stamp)
            if session.phase == .candidateReady { break }
        }
        return session
    }

    @Test(arguments: [false, true])
    func readingProgressIsCheapAndShowsTheSameCount(distinct: Bool) throws {
        let session = try Self.noisySession(distinct: distinct)
        let progress = session.progress
        // The shown count is the pair's slowest player: the same agreeing count the sample path
        // records for each player.
        let perPlayer = PlayerID.allCases.map { progress.players[$0]?.samples ?? 0 }
        #expect(progress.sampleCount == perPlayer.min())
        // Reading is constant-time: 2000 reads (about three seconds of setup) in well under a frame
        // budget each; before, one read alone cost about 1 ms here with distinct values.
        let clock = ContinuousClock()
        var total = 0
        let elapsed = clock.measure { for _ in 0..<2000 { total += session.progress.sampleCount } }
        #expect(total == 2000 * progress.sampleCount)
        #expect(elapsed < .milliseconds(100), "\(elapsed) for 2000 reads")
    }
}
