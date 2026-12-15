import SwiftUI

/// The current simulated speed, shown next to the status pill while a route is under way, in
/// the same glass capsule and on the same line.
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
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: "\(kmh)")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.calm, value: kmh)
                    Text(verbatim: "km/h")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .frame(height: Layout.mapPillHeight)
                .glassEffect(.regular, in: .capsule)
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
