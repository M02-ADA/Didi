import Foundation
import RealityKit
import Testing
@testable import Sedactive

/// Heart pickups by avatar contact (1 December 2026). Two causes of hearts that "were touched but
/// not collected": a co-op heart accepted only its own lane's avatar although some of a lane's
/// placements lie between the two mascots (see `LaserLiveRoundDirectorTests`), and contact was
/// sampled once a frame while the heart travels 5.2 m/s, so a glancing touch could fall between two
/// frames. Diamonds already sweep their travel; hearts now do too.
@MainActor
struct HeartCollectionContactTests {
    typealias Capsule = AvatarDiamondContactCapsule

    /// A glancing touch at the moving heart's side, inside one long frame (33 ms): neither frame's
    /// sphere overlaps the hand, the heart's swept travel does.
    @Test func aGlancingTouchBetweenTwoFramesIsCaught() {
        let hand = Capsule(start: [0, 1, 0], end: [0, 1, 0], radius: 0.103)
        let radius: Float = 0.168, lateral: Float = 0.26 // within reach (0.271) but only just
        let step = 5.2 * Float(1.0 / 30)
        let before = SIMD3<Float>(lateral, 1, -step / 2 - 0.02), after = SIMD3<Float>(lateral, 1, step / 2 + 0.02)
        #expect(!hand.overlaps(center: before, radius: radius) && !hand.overlaps(center: after, radius: radius))
        let swept = Capsule.sweep(from: (before, 10), to: (after, radius), at: 10 + 1.0 / 30, entry: 9)
        #expect(hand.overlaps(swept))
        // Out of reach stays out of reach: the sweep adds travel, not size.
        let far = Capsule.sweep(from: (before + [0.05, 0, 0], 10), to: (after + [0.05, 0, 0], radius), at: 10 + 1.0 / 30, entry: 9)
        #expect(!hand.overlaps(far))
    }

    /// The sweep never reaches back before the pickup window opens, and ignores a stale or
    /// out-of-order sample (the sphere alone, as before).
    @Test func theSweepStartsAtThePickupWindowAndIgnoresStaleSamples() {
        let a = SIMD3<Float>(0, 1, -0.2), b = SIMD3<Float>(0, 1, 0)
        let clipped = Capsule.sweep(from: (a, 10), to: (b, 0.1), at: 10.04, entry: 10.03)
        #expect(simd_distance(clipped.start, a + 0.75 * (b - a)) < 1e-5 && clipped.end == b)
        for previous in [(a, 10.0 - LiveAvatarPresenter.maximumPoseAge - 0.01), (a, 10.05)] {
            let alone = Capsule.sweep(from: (previous.0, previous.1), to: (b, 0.1), at: 10.04, entry: 9)
            #expect(alone.start == b && alone.end == b)
        }
        let first = Capsule.sweep(from: nil, to: (b, 0.1), at: 10.04, entry: 9)
        #expect(first.start == b && first.radius == 0.1)
    }

    /// Why co-op hearts are shared: placed exactly as live play places them, some of Lemon's hearts
    /// lie between the mascots, out of a standing Lemon's reach, and Tangerine's mascot touches
    /// them after a short slide toward the middle (and the reverse).
    @Test func thePartnersMascotCanTouchTheOtherLanesMiddleHearts() async throws {
        let scene = LaserScene()
        let input = try LaserReplayScript.load().input.configuration
        let layout = input.playerPlaneLayout
        let avatars = RobotAvatarLayer(scene: scene, calibrations: input.calibrations,
            layout: layout, templates: try await RobotAvatarLayer.loadTemplates())
        scene.robotAvatars = avatars
        let heart = try await HeartArt.load().makeHeart(generation: input.sessionGeneration)
        let display = LaserReplayPresentation.diamondDisplay(scene: scene, layout: layout)
        for owner in PlayerID.allCases {
            let partner: PlayerID = owner == .player1 ? .player2 : .player1
            let robot = try #require(avatars.robots[partner])
            let towardOwner: Float = owner == .player1 ? -1 : 1
            let h = LaserLiveRoundGeometryV1.standingHeight(try #require(input.calibrations[owner]), layout: layout)
            var touchedByPartner = 0
            for placement in try LaserLiveRoundGeometryV1.passagePlacements(player: owner, lane: layout.centerX(for: owner), height: h) {
                let shown = display(owner, placement.position)
                var position = scene.mapping.playerPosition(owner, heightAboveFloor: shown.height)
                position.x += shown.offsetX * scene.mapping.metersPerGameUnit
                heart.root.position = position
                let sphere = heart.bodyContactSphere
                let original = robot.container.position
                robot.container.position.x += towardOwner * 0.6
                if avatars.diamondContactBody(partner).contains(where: { $0.overlaps(center: sphere.center, radius: sphere.radius) }) {
                    touchedByPartner += 1
                }
                robot.container.position = original
            }
            #expect(touchedByPartner >= 2, "\(partner) reaches \(owner)'s middle hearts after a 0.6 m slide")
        }
    }
}
