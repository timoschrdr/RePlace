import SwiftUI

/// The glass pill at the bottom of the map with the current status message or the next step.
struct StatusPill: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .animation(.calm, value: color)
            Text(model.statusText)
                .font(.callout)
                .lineLimit(2)
                .monospacedDigit()
                // While a route runs only the percentage changes: its digits roll like those of the speed.
                .contentTransition(model.isMoving ? .numericText() : .opacity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 20)
        .padding(.leading, Layout.mapInset)
        .animation(.calm, value: model.statusText)
    }

    private var color: Color {
        if model.isPaused { return .orange }
        if model.isReady, !model.isSimulating { return .green }
        return model.isSimulating ? Color.brand : Color.secondary.opacity(0.5)
    }
}
