import SwiftUI

/// The current simulated speed, shown above the zoom buttons while a route is under way.
/// A view of its own, so a new speed does not redraw the rest of the window.
struct SpeedBadge: View {
    /// The setting that shows it. Off unless the user turned it on.
    static let enabledKey = "showSpeed"

    let model: AppModel
    @AppStorage(SpeedBadge.enabledKey) private var isEnabled = false

    var body: some View {
        ZStack {
            if isEnabled, model.mode == .route, let speed = model.currentSpeedKmh {
                let kmh = Int(speed.rounded())
                VStack(spacing: 0) {
                    Text(verbatim: "\(kmh)")
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.calm, value: kmh)
                    Text(verbatim: "km/h")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 38, height: 44)
                .glassEffect(.regular, in: .rect(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Current speed")
                .accessibilityValue("\(kmh) km/h")
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.calm, value: model.currentSpeedKmh == nil)
        .animation(.calm, value: isEnabled)
    }
}
