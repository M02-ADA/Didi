//
//  LaserHeistIntroView.swift
//  Sedactive
//

import SwiftUI

/// Presents Home, the intro video and the iPad placement instructions.
/// The placement check button asks LaserInputFlow to start camera setup.
struct LaserHeistIntroView: View {
    let flow: LaserInputFlow
    @Environment(GameplayHighScore.self) private var highScore
    @Environment(\.ftueStartMissionSpotlight) private var missionSpotlight
    /// DEBUG: opens the real-camera game scene preview (Edo's PR #31 route,
    /// owned by `ContentView`); `nil` hides the entry.
    var onInGameCamera: (() -> Void)? = nil
    var onCalibrationEntrance: (Bool) -> Void = { _ in }
    var onSoloAvatarPreview: (() -> Void)? = nil
    @State private var screen: Screen = .home
    #if DEBUG
    @Environment(\.developerTools) private var developerTools
    #endif

    enum Screen: Equatable {
        case home
        case introVideo
        case setup
    }

    var body: some View {
        ZStack {
            switch screen {
            case .home:
                HomeView(highScore: highScore.highScore, onStart: {
                    guard !requiresFixtureTraining else { return }
                    missionSpotlight.wrappedValue = false
                    flow.cancelLeanTutorialReplay()
                    show(.introVideo)
                }, onReplayTutorial: {
                    // The staging QA fixture still exercises first-time onboarding. The
                    // developer branch's normal Home enters FTUE only on this explicit request.
                    if !requiresFixtureTraining {
                        guard flow.requestLeanTutorialReplay() else { return }
                    }
                    // The actual corridor/FTUE needs accepted setup. Help skips the story detour,
                    // not mode selection, camera binding, calibration or readiness.
                    show(.setup)
                }, requiresTraining: requiresFixtureTraining)
                    .overlay(alignment: .bottom) {
                        if !missionSpotlight.wrappedValue { homeOptions }
                    }
                    #if DEBUG
                    .overlay(alignment: .topLeading) {
                        if developerTools.isEnabled, !missionSpotlight.wrappedValue, let onSoloAvatarPreview {
                            Button(action: onSoloAvatarPreview) {
                                Image(systemName: "person.crop.rectangle")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(LaserHeistDesign.cream)
                                    .frame(width: 44, height: 44)
                                    .background(LaserHeistDesign.panel, in: Circle())
                                    .overlay { Circle().strokeBorder(GameplayHUD.rim, lineWidth: 1.5) }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Avatar Preview")
                            .padding()
                            .disabled(!flow.canStartSolo)
                            .accessibilityIdentifier("openSoloAvatarPreview")
                        }
                    }
                    #endif
                    .transition(.opacity)
            case .introVideo:
                // The video has its own sound: menu music pauses for it and resumes after.
                IntroVideoView {
                    AudioService.shared.setMusic(.menu)
                    screen = .setup
                }
                .onAppear { AudioService.shared.setMusic(nil) }
                .transition(.opacity)
            case .setup:
                SetupInstructionView(onBack: backFromSetup, onNext: startCalibration)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: screen)
        .background(LaserHeistDesign.night)
        .preferredColorScheme(.dark)
        .onAppear {
            AudioService.shared.setMusic(.menu)
            if flow.consumePlacementReturn() { screen = .setup }
        }
        .onChange(of: flow.tutorialReplayRequested) { _, pending in
            if !pending, flow.route == .selection { screen = .home }
        }
        #if DEBUG
        .onChange(of: developerTools.isEnabled) { _, enabled in
            if !enabled, !HomeView.showsDebugTools { flow.selectPlayerMode(soloPractice: false) }
        }
        #endif
        .onDisappear { flow.cancelLeanTutorialReplay() }
    }

    private var requiresFixtureTraining: Bool {
        #if DEBUG
        FTUEOnboardingPreview.isRequested && !flow.leanTutorial.isCompleted
        #else
        false
        #endif
    }

    private func show(_ next: Screen) {
        AudioService.shared.play(.uiTap)
        screen = next
    }

    private func backFromSetup() {
        flow.cancelLeanTutorialReplay()
        show(.home)
    }

    private func startCalibration(showsMascot: Bool) {
        guard flow.canStartLive else { return }
        AudioService.shared.play(.uiTap)
        #if DEBUG
        // Explicit Simulator visual QA only. Reuse the existing synthetic FTUE fixture;
        // production always follows the real setup path below.
        if (FTUEOnboardingPreview.isRequested && !flow.leanTutorial.isCompleted) ||
            (ProcessInfo.processInfo.arguments.contains("-homeHelpFTUEPreview") && flow.tutorialReplayRequested) {
            if flow.tutorialReplayRequested { LeanFTUEPreviewLaunch.requestManualReplay() }
            flow.showReplay()
            return
        }
        #endif
        #if DEBUG
        if !developerTools.isEnabled, !HomeView.showsDebugTools {
            flow.selectPlayerMode(soloPractice: false)
        }
        #endif
        // In the mode chosen on Home (TEMPORARY selector; always co-op in Release).
        onCalibrationEntrance(showsMascot)
        Task { await flow.startSelectedSetup() }
    }

    /// The flow's other choices and its messages (e.g. a camera that could not
    /// start), kept small under the Sketch layout rather than redesigning it.
    private var homeOptions: some View {
        VStack(spacing: 10) {
            if let message = flow.message {
                Label(message, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(LaserHeistDesign.cream)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 640)
                    .accessibilityIdentifier("inputFlowMessage")
            }
            #if DEBUG
            if developerTools.isEnabled || HomeView.showsDebugTools {
                // TEMPORARY player-mode selector for testing (remove with `LaserInputFlow`'s selector
                // section). Chosen here before starting; the setup and round keep it.
                if flow.canSelectPlayerMode || flow.selectsSoloPractice {
                    Picker("Players", selection: Binding(get: { flow.selectsSoloPractice },
                                                         set: { flow.selectPlayerMode(soloPractice: $0) })) {
                        Text("2 Players").tag(false)
                        Text("1 Player").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 420)
                    .disabled(!flow.canSelectPlayerMode)
                    .accessibilityIdentifier("playerModeSelector")
                    .accessibilityHint("Temporary testing option. Start begins camera setup in this mode.")
                }
            }
            if HomeView.showsDebugTools {
                HStack(spacing: 24) {
                    Button {
                        AudioService.shared.play(.uiTap)
                        flow.showReplay()
                    } label: {
                        Label("Replay demo", systemImage: "play.rectangle")
                    }
                    .accessibilityIdentifier("chooseReplay")
                    .accessibilityHint("A sample round with no camera.")
                    Button("Reset Lean tutorial") { flow.leanTutorial.resetForNextPlay() }
                        .accessibilityIdentifier("resetLeanTutorial")
                    Button("Camera diagnostics") { flow.showDiagnostics() }
                        .accessibilityIdentifier("cameraDiagnostics")
                    if let onInGameCamera {
                        Button("Real camera · game scene preview", action: onInGameCamera)
                            .accessibilityIdentifier("chooseInGameCamera")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(LaserHeistDesign.cream.opacity(0.85))
                .disabled(!flow.canStartLive)
            }
            #endif
        }
        .padding(.bottom, homeOptionsBottomInset)
    }

    private var homeOptionsBottomInset: CGFloat {
        #if DEBUG
        if developerTools.isEnabled, !HomeView.showsDebugTools,
           flow.canSelectPlayerMode || flow.selectsSoloPractice {
            return 16
        }
        #endif
        return 28
    }
}
