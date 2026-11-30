import SwiftUI

extension EnvironmentValues {
    @Entry var ftueStartMissionSpotlight: Binding<Bool> = .constant(false)
}

/// A brief send-off over the last rendered training frame.
struct FTUETrainingCompletionView: View {
    var body: some View {
        SketchArtboard(opaque: false) {
            Color.black.opacity(0.54)
        } content: { k in
            VStack(spacing: 18 * k) {
                Image(systemName: "sparkle")
                    .font(.system(size: 90 * k, weight: .semibold))
                    .foregroundStyle(LaserHeistDesign.startTop)
                    .shadow(color: LaserHeistDesign.startTop.opacity(0.5), radius: 20 * k)
                    .accessibilityHidden(true)

                Text("Nice work, agents!")
                    .font(.system(size: 78 * k, weight: .black, design: .rounded))
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: 5 * k) {
                    Text("You’ve completed your training.")
                    Text("You’re ready for the mission!")
                }
                .font(.system(size: 51 * k, weight: .semibold))
            }
            .foregroundStyle(LaserHeistDesign.cream)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.8), radius: 5 * k, y: 3 * k)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("ftueTrainingCompletion")
            .sketchFrame(x: 80, y: 0, width: 1050, height: 834, k: k)
        }
    }
}
