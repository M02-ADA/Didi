//
//  HomeView.swift
//  Sedactive
//
//  Created by Edward Geraldo Kristian on 25/10/26.
//

import SwiftUI

/// Home (Sketch "Hi-Fi Revisi 6 NOV" › Home Screen, artboard "Home Copy 27"):
/// the vault frame, the DIDI logo, START MISSION! and the high score.
struct HomeView: View {
    let highScore: Int
    let onStart: () -> Void
    var onReplayTutorial: (() -> Void)? = nil
    var requiresTraining = false
    @Environment(\.ftueStartMissionSpotlight) private var missionSpotlight
    #if DEBUG
    static let showsDebugTools = ProcessInfo.processInfo.arguments.contains("-showHomeDebugTools")
    @State private var showsSFXReplayLab = false
    @Environment(\.developerTools) private var developerTools
    #endif

    var body: some View {
        let missionIsHighlighted = missionSpotlight.wrappedValue && !requiresTraining
        let hasSpotlight = requiresTraining || missionIsHighlighted
        SketchArtboard {
            VaultFrameBackdrop()
        } content: { k, viewport in
            // Match the backdrop's vertical anchors across iPad ratios while
            // keeping each control, logo and callout scaled uniformly.
            let designHeight = LaserHeistDesign.artboard.height
            let extraHeight = viewport.height - designHeight * k
            let verticalAdjustment: (CGFloat) -> CGFloat = { y in
                viewport.minY + extraHeight * (y / designHeight)
            }
            let helpOffset = verticalAdjustment(34)
            let missionOffset = verticalAdjustment(482)
            if let onReplayTutorial {
                HomeTutorialHelpButton(k: k, action: onReplayTutorial)
                    .sketchFrame(x: 1071, y: 34, width: 78, height: 78, k: k)
                    .offset(y: helpOffset)
                    .disabled(missionIsHighlighted)
                    .allowsHitTesting(!missionIsHighlighted)
                    .accessibilityHidden(missionIsHighlighted)
                    .accessibilityLabel(requiresTraining ? "Start training" : "Replay tutorial")
                    .accessibilityHint(requiresTraining ? "Opens training." : "")
                    .shadow(color: LaserHeistDesign.orangeTop.opacity(requiresTraining ? 0.95 : 0), radius: 16 * k)
                    .zIndex(requiresTraining ? 1 : 0)
            }
            Image("LaserHeistUI/didi-logo")
                .resizable()
                .shadow(color: .black.opacity(0.23), radius: 4.5 * k, x: 8 * k, y: 4 * k)
                .sketchFrame(x: 336, y: 184, width: 539, height: 260, k: k)
                .offset(y: verticalAdjustment(184))
                .accessibilityLabel("DIDI")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("homeLogo")
                #if DEBUG
                .onLongPressGesture(minimumDuration: 3) { developerTools.toggleEnabled() }
                .accessibilityAction(named: "Toggle Developer Mode") { developerTools.toggleEnabled() }
                #endif
                .accessibilityHidden(hasSpotlight)

            Button(action: onStart) {
                Text("START MISSION!")
                    .font(.system(size: 67 * k, weight: .heavy))
                    .foregroundStyle(LaserHeistDesign.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 40 * k)
            }
            .buttonStyle(StartMissionButtonStyle(k: k))
            .sketchFrame(x: 197.6, y: 482, width: 816.3, height: 121.7, k: k)
            .offset(y: missionOffset)
            .accessibilityIdentifier("startMission")
            .disabled(requiresTraining)
            .allowsHitTesting(!requiresTraining)
            .accessibilityHidden(requiresTraining)
            .shadow(color: LaserHeistDesign.orangeTop.opacity(missionIsHighlighted ? 0.95 : 0), radius: 16 * k)
            .zIndex(missionIsHighlighted ? 1 : 0)

            Text("HIGH SCORE: \(highScore, format: .number.grouping(.never))")
                .font(.system(size: 24.4 * k, weight: .medium, design: .monospaced))
                .tracking(8.78 * k)
                .foregroundStyle(LaserHeistDesign.cream)
                .lineLimit(1)
                .fixedSize()
                .frame(width: LaserHeistDesign.artboard.width * k)
                .offset(y: 621 * k + verticalAdjustment(621))
                .accessibilityIdentifier("homeHighScore")
                .accessibilityHidden(hasSpotlight)

            if hasSpotlight {
                Color.black.opacity(0.66)
                    .frame(width: viewport.width, height: viewport.height)
                    .offset(x: viewport.minX, y: viewport.minY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if requiresTraining {
                    welcomeTrainingHint(k)
                        .offset(y: helpOffset)
                        .zIndex(2)
                } else {
                    startMissionHint(k)
                        .offset(y: missionOffset)
                        .zIndex(2)
                }
            }
        }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if Self.showsDebugTools, !missionIsHighlighted {
                Button("SFX Replay Lab", systemImage: "waveform") {
                    AudioService.shared.play(.uiTap)
                    showsSFXReplayLab = true
                }
                .buttonStyle(.bordered)
                .tint(LaserHeistDesign.cream)
                .padding()
                .accessibilityIdentifier("openSFXReplayLab")
            }
        }
        .fullScreenCover(isPresented: $showsSFXReplayLab) { SFXReplayLabView() }
        #endif
    }

    private func welcomeTrainingHint(_ k: CGFloat) -> some View {
        let callout = Color(sketch: 0x2E254B)
        let edge = LaserHeistDesign.startTop
        let panel = RoundedRectangle(cornerRadius: 12 * k)
        return VStack(alignment: .leading, spacing: 6 * k) {
            Text("Welcome, agents!")
                .font(.system(size: 38 * k, weight: .heavy, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            Text("Let’s get you ready for the mission.")
                .font(.system(size: 26 * k, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(LaserHeistDesign.cream)
        .padding(.horizontal, 22 * k)
        .padding(.vertical, 13 * k)
        .frame(width: 555 * k, alignment: .leading)
        .background(callout, in: panel)
        .overlay(panel.strokeBorder(edge, lineWidth: 2 * k))
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(callout)
                .frame(width: 14 * k, height: 14 * k)
                .rotationEffect(.degrees(45))
                .offset(x: -33 * k, y: -6 * k)
                .accessibilityHidden(true)
        }
        .offset(x: 594 * k, y: 124 * k)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ftueWelcomeHint")
        .allowsHitTesting(false)
    }

    private func startMissionHint(_ k: CGFloat) -> some View {
        let callout = Color(sketch: 0x2E254B)
        let edge = LaserHeistDesign.startTop
        let panel = RoundedRectangle(cornerRadius: 12 * k)
        return Text("Tap **START MISSION** to begin.")
            .font(.system(size: 42 * k, weight: .medium))
            .foregroundStyle(LaserHeistDesign.cream)
            .lineLimit(1)
            .padding(.horizontal, 24 * k)
            .padding(.vertical, 9 * k)
            .background(callout, in: panel)
            .overlay(panel.strokeBorder(edge, lineWidth: 2 * k))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(callout)
                    .frame(width: 14 * k, height: 14 * k)
                    .rotationEffect(.degrees(45))
                    .offset(y: 6 * k)
                    .accessibilityHidden(true)
            }
            .sketchFrame(x: 0, y: 400, width: 1210, height: 72, k: k)
            .accessibilityIdentifier("ftueStartMissionHint")
            .allowsHitTesting(false)
    }

}

/// START MISSION! (Sketch "Frame 1"): an angled-corner orange plate with a
/// light-to-orange inside edge, on a dark plate 8 pt lower.
struct StartMissionButtonStyle: ButtonStyle {
    let k: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let plate = ChamferedRectangle(chamfer: 25.2 * k)
        let pressed = configuration.isPressed
        return ZStack(alignment: .top) {
            plate.fill(LaserHeistDesign.startBase)
                .frame(height: 113.7 * k)
                .offset(y: 8 * k)
            configuration.label
                .frame(maxWidth: .infinity)
                .frame(height: 113.6 * k)
                .background(LinearGradient(stops: [.init(color: LaserHeistDesign.startTop, location: 0),
                                                   .init(color: LaserHeistDesign.startBottom, location: 0.98)],
                                           startPoint: .top, endPoint: .bottom), in: plate)
                .overlay(plate.strokeBorder(LinearGradient(colors: [LaserHeistDesign.startEdgeTop, LaserHeistDesign.startEdgeBottom],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 5 * k))
                .brightness(pressed ? -0.05 : 0)
                .offset(y: pressed && !reduceMotion ? 5 * k : 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(plate)
        .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

#Preview(traits: .landscapeLeft) {
    HomeView(highScore: 0, onStart: {}, onReplayTutorial: {})
}
