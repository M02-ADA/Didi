//
//  SedactiveApp.swift
//  Sedactive
//
//  Created by Edward Geraldo Kristian on 18/10/26.
//

import OSLog
import SwiftUI
import UIKit

@main
struct SedactiveApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            GameWindowContent()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Camera play and the tutorial can run for minutes without a touch.
            UIApplication.shared.isIdleTimerDisabled = phase != .background
        }
    }
}

private struct GameWindowContent: View {
    @State private var displayQuarterTurns = 0

    var body: some View {
        GeometryReader { viewport in
            let swapsAxes = !displayQuarterTurns.isMultiple(of: 2)
            ContentView()
                .frame(width: swapsAxes ? viewport.size.height : nil,
                       height: swapsAxes ? viewport.size.width : nil)
                .rotationEffect(.degrees(Double(displayQuarterTurns) * 90))
                .frame(width: viewport.size.width, height: viewport.size.height)
        }
        .ignoresSafeArea(edges: displayQuarterTurns == 0 ? [] : .all)
        .background { GameWindowPreferences(displayQuarterTurns: $displayQuarterTurns) }
    }
}

/// Targets the window SwiftUI actually mounted, including scenes on external displays.
private struct GameWindowPreferences: UIViewRepresentable {
    @Environment(\.scenePhase) private var scenePhase
    @Binding var displayQuarterTurns: Int

    func makeUIView(context: Context) -> SceneView {
        let view = SceneView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SceneView, context: Context) {
        let rotation = $displayQuarterTurns
        view.reportDisplayRotation = { turns in
            if rotation.wrappedValue != turns { rotation.wrappedValue = turns }
        }
        view.isSceneActive = scenePhase == .active
        view.updateDisplayRotation()
    }

    final class SceneView: UIView {
        private struct LandscapeRequest: Equatable {
            let scene: ObjectIdentifier
            let screen: ObjectIdentifier
            let orientation: UIInterfaceOrientation
        }

        private var lastLandscapeRequest: LandscapeRequest?
        private var displayRotationUpdate: Task<Void, Never>?
        var reportDisplayRotation: ((Int) -> Void)?

        var isSceneActive = false {
            didSet {
                guard isSceneActive != oldValue else { return }
                lastLandscapeRequest = nil
                if isSceneActive { requestLandscape() }
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            lastLandscapeRequest = nil
            updateDisplayRotation()
            if traitCollection.userInterfaceIdiom == .pad {
                // Keep the game above 70% of its design size where the window manager allows it.
                let artboard = LaserHeistDesign.artboard
                window?.windowScene?.sizeRestrictions?.minimumSize = CGSize(
                    width: (artboard.width * 0.7).rounded(.up),
                    height: (artboard.height * 0.7).rounded(.up))
            }
            if isSceneActive { requestLandscape() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Moving an existing window to another display can lay it out
            // again without changing its SwiftUI scene phase.
            updateDisplayRotation()
            if isSceneActive { requestLandscape() }
        }

        func updateDisplayRotation() {
            displayRotationUpdate?.cancel()
            // Read the transform after UIKit completes this layout pass, and
            // publish outside UIViewRepresentable.updateUIView.
            displayRotationUpdate = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                reportDisplayRotation?(displayCorrection())
            }
        }

        private func displayCorrection() -> Int {
            guard let window, let screen = window.windowScene?.screen,
                  screen.nativeBounds.width > screen.nativeBounds.height else { return 0 }
            let display = screen.fixedCoordinateSpace
            let origin = display.convert(CGPoint.zero, from: self)
            let right = display.convert(CGPoint(x: 1, y: 0), from: self)
            let dx = right.x - origin.x
            let dy = right.y - origin.y
            // Undo the window's measured rotation in the monitor's native axes.
            if abs(dy) > abs(dx) { return dy > 0 ? -1 : 1 }
            return dx < 0 ? 2 : 0
        }

        private func requestLandscape() {
            guard let scene = window?.windowScene else { return }
            // An extended monitor can be landscape in its fixed coordinates
            // even when UIKit reports portrait for the scene. Requesting a
            // device rotation there can turn an already-wide window sideways.
            let screen = scene.screen
            let nativeBounds = screen.nativeBounds
            let orientation = scene.effectiveGeometry.interfaceOrientation
            guard nativeBounds.width <= nativeBounds.height, !orientation.isLandscape else {
                lastLandscapeRequest = nil
                return
            }
            let request = LandscapeRequest(scene: ObjectIdentifier(scene), screen: ObjectIdentifier(screen),
                                           orientation: orientation)
            guard lastLandscapeRequest != request else { return }
            lastLandscapeRequest = request
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
                Logger(subsystem: "com.Edward-Kristian.Sedactive", category: "Orientation")
                    .notice("Landscape request declined: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
