//
//  ContentView.swift
//  Sedactive
//
//  Created by Edward Geraldo Kristian on 18/10/26.
//

import SwiftUI

struct ContentView: View {
  private let dependencies = AppDependencies.shared
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var homeExit: FTUEHomeExit?
  @State private var showsStartMissionSpotlight = false
  @State private var heldPlacementIllustration: Bool?

  private enum FTUEHomeExit: Equatable {
    case celebrating(UUID)
    case covering(UUID)
    case covered(UUID)
    case revealing(UUID)

    var opacity: Double {
      switch self {
      case .celebrating, .revealing: 0
      case .covering, .covered: 1
      }
    }

    var hidesOutgoingScene: Bool {
      switch self {
      case .celebrating, .covering: false
      case .covered, .revealing: true
      }
    }

    var completionOpacity: Double {
      if case .revealing = self { return 0 }
      return 1
    }
  }
  #if DEBUG
  @Environment(\.developerTools) private var developerTools
  @State private var showingSoloAvatarPreview = false
  @State private var showingLiveWrist = InGameCameraPreviewView.wristRequested(ProcessInfo.processInfo.arguments)
  @State private var showingGameCamera = InGameCameraPreviewView.requested(ProcessInfo.processInfo.arguments)
  #endif
  var body: some View {
    let flow = dependencies.inputFlow
    Group {
      #if DEBUG
      if showingSoloAvatarPreview {
        SoloAvatarPreviewView(flow: flow, bodyInput: dependencies.bodyInput, bridge: dependencies.visionPoseBridge,
                             onExit: { showingSoloAvatarPreview = false })
      } else if ProcessInfo.processInfo.arguments.contains("-setupStagePreview") {
        SetupStagePreview()
      } else if LiveAvatarSmokeModel.requested(ProcessInfo.processInfo.arguments) {
        LiveAvatarSmokeView(flow:flow,service:dependencies.bodyInput,bridge:dependencies.visionPoseBridge)
      } else if showingGameCamera || showingLiveWrist {
        InGameCameraPreviewView(flow: flow, service: dependencies.bodyInput,
          bridge: dependencies.visionPoseBridge, offersWristSetup:showingLiveWrist,
          onContinueToGame:{ showingLiveWrist = false;showingGameCamera = false },
          onExit: { showingGameCamera = false;showingLiveWrist = false })
      } else { routedContent(flow:flow) }
      #else
      routedContent(flow:flow)
      #endif
    }
    .environment(dependencies.highScore)
    .allowsHitTesting(homeExit == nil)
    .accessibilityHidden(homeExit != nil)
    .overlay {
      LaserHeistDesign.night
        .ignoresSafeArea()
        .opacity(homeExit?.opacity ?? 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      if let homeExit {
        FTUETrainingCompletionView()
          .opacity(homeExit.completionOpacity)
          .accessibilityHidden(homeExit.completionOpacity == 0)
          .allowsHitTesting(false)
      }
    }
    .task(id: homeExit) {
      guard case let .celebrating(generation) = homeExit else { return }
      do { try await Task.sleep(for: .seconds(2)) }
      catch { return }
      guard homeExit == .celebrating(generation), !Task.isCancelled else { return }
      coverHome(generation, flow: flow)
    }
    #if DEBUG
    .onChange(of: flow.route) { _, _ in developerTools.closeRoundPanel() }
    // Device checks: `-startCameraSetup` opens Camera Setup at launch (same flow as the button).
    .task {
      let arguments = ProcessInfo.processInfo.arguments
      if arguments.contains("-startSoloTest"), flow.canStartSolo {
        await flow.startLiveSetup(solo: true)
      } else if arguments.contains("-startCameraSetup"), flow.canStartLive {
        await flow.startLiveSetup()
      }
    }
    #endif
    .onChange(of: flow.route) { _, route in
      if route != .liveSetup { heldPlacementIllustration = nil }
      if route != .selection, homeExit == nil { showsStartMissionSpotlight = false }
    }
    .onChange(of: flow.message) { _, message in
      if message != nil { heldPlacementIllustration = nil }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background {
        if case let .celebrating(generation) = homeExit {
          homeExit = .covering(generation)
          finishCover(generation, flow: flow)
        } else if case let .covering(generation) = homeExit {
          // A backgrounded app cannot rely on an animation completion to release camera input.
          finishCover(generation, flow: flow)
        } else if case .revealing = homeExit {
          homeExit = nil
        }
        Task { await flow.handleBackground() }
      }
    }
  }
  @ViewBuilder private func routedContent(flow: LaserInputFlow) -> some View {
      if homeExit?.hidesOutgoingScene == true, flow.route != .selection {
        LaserHeistDesign.night.ignoresSafeArea()
      } else {
        routeView(flow: flow)
      }
  }

  @ViewBuilder private func routeView(flow: LaserInputFlow) -> some View {
      switch flow.route {
      case .selection:
        // Sketch Home and Set Up (Kevin): presentation over the same flow. In
        // DEBUG, Home also offers PR #31's real-camera game scene preview.
        Group {
          #if DEBUG
          LaserHeistIntroView(flow: flow, onInGameCamera: { showingGameCamera = true },
                             onCalibrationEntrance: holdPlacementInstructions,
                             onSoloAvatarPreview: { showingSoloAvatarPreview = true })
          #else
          LaserHeistIntroView(flow: flow, onCalibrationEntrance: holdPlacementInstructions)
          #endif
        }
        .environment(\.ftueStartMissionSpotlight, $showsStartMissionSpotlight)
        .task { revealHome() }
      case .replay:
        replayView(flow: flow)
      case .liveSetup:
        liveSetup(flow: flow)
      case .diagnostics:
        #if DEBUG
        LiveInputDiagnosticsView(model: dependencies.cameraDiagnostics)
          .safeAreaInset(edge: .bottom) {
            Button("Close camera diagnostics") { Task { await flow.closeDiagnostics() } }
              .buttonStyle(.borderedProminent).controlSize(.large).disabled(flow.isClosing).padding()
          }
        #else
        LaserInputSelectionView(flow: flow)
        #endif
      }
  }
  /// Camera setup, then the live round over it (co-op, or a DEBUG Solo Test).
  @ViewBuilder private func liveSetup(flow: LaserInputFlow) -> some View {
        // Automatic setup mounts the game scene from the start (hidden behind the camera screen),
        // so its first load does not stall tracking right after calibration (iPad, 11 November).
        ZStack {
          let tutorialWarning = flow.session.flatMap {
            LaserTrackingWarning(tutorial: flow.leanTutorial, session: $0)
          }
          let stageShown = Self.showsSetupStage(flow.session) && !flow.leanTutorial.isActive
            && !(flow.leanTutorial.stage == .completed && (flow.session?.preRoundTutorialPending == true || flow.session?.canStartLiveRound == true))
          if let session = flow.session, session.hasLiveRoundPlan || session.automaticSetup {
            PlayView(avatarSource: { try VisionK03MailboxPump(bridge: dependencies.visionPoseBridge, mailbox: $0) },
                     onExit: { Task { await flow.closeLiveSetup() } }, liveSession: session,
                     onLiveRetry: { Task { await flow.retryLiveSetup() } }, leanTutorial: flow.leanTutorial,
                     onTutorialDiamondTimeFinished: { beginHomeExit($0, firstTraining: $1, flow: flow) })
              .blur(radius: (flow.leanTutorial.stage == .introduction || flow.leanTutorial.stage == .jumpDuckIntroduction) && !flow.leanTutorial.isSuspended ? 5 : 0)
              .onChange(of: session.summary, initial: true) { _, summary in
                guard let summary, flow.route == .liveSetup, flow.session === session,
                      summary.sessionGeneration == session.inputConfiguration.sessionGeneration,
                      !session.isReplay, !session.preRoundTutorialPending, !flow.leanTutorial.isActive else { return }
                #if DEBUG
                guard session.debugSkips.isEmpty, session.debugGateSkips.isEmpty else { return }
                #endif
                dependencies.highScore.record(summary, isNormalGameplay: true)
              }
              .id(ObjectIdentifier(session)) // a new session (Retry) gets a fresh scene
              .allowsHitTesting(!stageShown && tutorialWarning == nil)
              .accessibilityHidden(stageShown || tutorialWarning != nil)
          }
          // The setup stage, with its camera preview, stays MOUNTED for the whole visit and is only
          // hidden over the game: attaching or detaching the preview layer reconfigures the running
          // capture session and stalls frames 220–500 ms (iPad, 11 November 2026), which aborted
          // every countdown and, repeated, lost the player and restarted setup.
          liveSetupStage(flow, preview: cameraPreview)
            .allowsHitTesting(heldPlacementIllustration == nil)
            .accessibilityHidden(heldPlacementIllustration != nil)
            .opacity(stageShown ? 1 : 0)
            .allowsHitTesting(stageShown)
            .accessibilityHidden(!stageShown)
          // A started round holds on the standing-position warning. Recalibrate opens a fresh setup.
          if !stageShown, let session = flow.session, session.hasLiveRoundPlan {
            LaserTrackingWarningOverlay(flow: flow, session: session).id(ObjectIdentifier(session))
          }
          // The countdown shows only the session's own remaining time (no second clock).
          if let session = flow.session, session.phase == .countdown,
             let remaining = session.liveReadiness?.countdownRemaining {
            RoundCountdownOverlay(value: Int(remaining.rounded(.up)))
          }
          if let tutorialWarning {
            LaserTrackingWarningScreen(warning: tutorialWarning, busy: flow.isStarting || flow.isClosing,
              recalibrate: { Task { await flow.retryLiveSetup() } },
              leave: { Task { await flow.closeLiveSetup() } })
          } else if !stageShown, flow.leanTutorial.isActive, !flow.leanTutorial.isSuspended {
            LeanTutorialOverlay(tutorial: flow.leanTutorial, solo: flow.isSolo)
          }
          if stageShown, flow.message == nil, let heldPlacementIllustration {
            SetupInstructionView(onBack: {
              Task { await flow.closeLiveSetup(returnToPlacement: true) }
            }, heldIllustration: heldPlacementIllustration, onNext: { _ in })
              .transition(.opacity)
              .zIndex(1)
          }
          #if DEBUG
          if !stageShown, tutorialWarning == nil, let session = flow.session, session.hasLiveRoundPlan,
             session.state != nil, session.summary == nil,
             !LaserTrackingWarning.Input(session: session).isTrackingPause {
            if developerTools.isEnabled, developerTools.showsRoundPanel {
              DebugRoundControls(session: session, onClose: { developerTools.closeRoundPanel() })
            } else if DebugRoundControls.gameplayToolsRequested, !developerTools.isEnabled {
              DebugRoundControls(session: session)
            }
          }
          #endif
        }
        .onChange(of: flow.session?.canStartLiveRound, initial: true) { _, _ in
          flow.presentLeanTutorialIfReady()
        }
  }

  private func beginHomeExit(_ generation: UUID, firstTraining: Bool, flow: LaserInputFlow) {
    guard homeExit == nil, !flow.isClosing else { return }
    if flow.route == .liveSetup {
      guard flow.session?.inputConfiguration.sessionGeneration == generation,
            flow.leanTutorial.generation == generation, flow.leanTutorial.stage == .completed else { return }
    } else {
      guard flow.route == .replay else { return }
    }

    showsStartMissionSpotlight = firstTraining
    homeExit = .celebrating(generation)
  }

  private func coverHome(_ generation: UUID, flow: LaserInputFlow) {
    if reduceMotion {
      homeExit = .covering(generation)
      finishCover(generation, flow: flow)
    } else {
      withAnimation(.easeInOut(duration: 0.18), completionCriteria: .removed) {
        homeExit = .covering(generation)
      } completion: {
        finishCover(generation, flow: flow)
      }
    }
  }

  private func finishCover(_ generation: UUID, flow: LaserInputFlow) {
    guard homeExit == .covering(generation) else { return }
    if flow.route == .liveSetup,
       flow.session?.inputConfiguration.sessionGeneration != generation {
      showsStartMissionSpotlight = false
      homeExit = nil
      return
    }
    // Remove the old scene only after purple is opaque. This also retires its renderer.
    homeExit = .covered(generation)
    switch flow.route {
    case .liveSetup:
      Task {
        await flow.closeCompletedLeanTutorial(generation: generation)
        // A replacement session owns its own route. Do not leave it hidden.
        if homeExit == .covered(generation), flow.route == .liveSetup, !flow.isClosing {
          showsStartMissionSpotlight = false
          homeExit = nil
        }
      }
    case .replay:
      flow.leaveReplay()
    case .selection:
      revealHome()
    case .diagnostics:
      showsStartMissionSpotlight = false
      homeExit = nil
    }
  }

  private func revealHome() {
    guard case let .covered(generation) = homeExit else { return }
    if reduceMotion || scenePhase != .active {
      homeExit = nil
    } else {
      withAnimation(.easeInOut(duration: showsStartMissionSpotlight ? 0.5 : 0.22), completionCriteria: .removed) {
        homeExit = .revealing(generation)
      } completion: {
        if homeExit == .revealing(generation) { homeExit = nil }
      }
    }
  }
  /// Whether the camera setup stage is in front: always until a live round's game scene is
  /// mounted, then except while counting down, playing or showing results.
  static func showsSetupStage(_ session: GameSessionCoordinator?) -> Bool {
    guard let session, session.hasLiveRoundPlan || session.automaticSetup else { return true }
    // Keep the camera stage behind an active round, including during tracking recovery.
    if session.state != nil && session.summary == nil { return false }
    return session.phase != .countdown && session.phase != .running && session.summary == nil
  }
  private func holdPlacementInstructions(_ showsMascot: Bool) {
    if cameraPreview != nil { heldPlacementIllustration = showsMascot }
  }

  private func revealCalibrationPreview() {
    guard heldPlacementIllustration != nil else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.275)) {
      heldPlacementIllustration = nil
    }
  }

  /// The live camera image for the setup stage: the pipeline's one retained
  /// session, display only. Nil in the Simulator (no camera).
  private var cameraPreview: AnyView? {
    #if targetEnvironment(simulator)
    nil
    #else
    dependencies.camera.previewSession.map { AnyView(CalibrationCameraPreview(session: $0, onPreviewReady: revealCalibrationPreview)) }
    #endif
  }
  @ViewBuilder private func replayView(flow: LaserInputFlow) -> some View {
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("--synthetic-gameplay-preview") {
      PlayView(avatarSource: { try SyntheticGameplayAvatarPump(mailbox: $0) },
        onExit: { flow.leaveReplay() })
        .overlay(alignment: .bottomLeading) {
          Text("SEEDED SYNTHETIC / REPLAY · no camera or live calibration")
            .font(.caption2.monospaced()).padding(6).background(.black.opacity(0.7))
            .foregroundStyle(.white).allowsHitTesting(false)
        }
    } else {
      PlayView(onExit: { flow.leaveReplay() },
               onTutorialDiamondTimeFinished: FTUEOnboardingPreview.isRequested
                 ? { beginHomeExit($0, firstTraining: $1, flow: flow) } : nil)
    }
    #else
    PlayView(onExit: { flow.leaveReplay() })
    #endif
  }

}

/// Jevon's setup controls on the Sketch "stand here" stage (Kevin's presentation).
@MainActor
private func liveSetupStage(_ flow: LaserInputFlow, preview: AnyView?) -> some View {
  CalibrationStageView(cameraPreview: preview,
    cameraAspect: AppDependencies.shared.camera.negotiated.map {
      CGFloat($0.outputWidth) / CGFloat(max(1, $0.outputHeight)) } ?? 16 / 9,
    playerStatus: flow.session?.presence.players ?? [:],
    solo: flow.session?.isSoloPractice == true,
    showsCameraUnavailableLabel: false,
    onBack: { Task { await flow.closeLiveSetup(returnToPlacement: true) } }) {
    PlayerSetupView(flow: flow, isOverlay: true)
  }
  #if DEBUG
  // DEBUG only, for testing without an iPad: ends camera setup (nothing is
  // calibrated or marked ready) and opens the seeded synthetic replay through
  // the same flow. Never compiled into Release.
  .overlay(alignment: .bottomLeading) {
    if ProcessInfo.processInfo.arguments.contains("-enableCalibrationReplaySkip") {
      Button("DEBUG · Skip camera & play synthetic replay") {
        Task {
          await flow.closeLiveSetup()
          flow.showReplay()
        }
      }
      .font(.system(size: 15, weight: .heavy, design: .monospaced))
      .padding(.horizontal, 14).padding(.vertical, 8)
      .background(Color(sketch: 0xFFC83A), in: Capsule())
      .foregroundStyle(Color(sketch: 0x16123A))
      .buttonStyle(.plain)
      .disabled(flow.isClosing)
      .padding([.leading, .bottom], 16)
      .accessibilityIdentifier("debugSkipToReplay")
    }
  }
  #endif
  .onAppear { AudioService.shared.setMusic(.menu) }
}

#Preview {
  ContentView()
}
