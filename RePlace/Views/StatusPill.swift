import SwiftUI

/// The glass pill at the bottom of the map with the current status message or the next step.
struct StatusPill: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let symbol = model.statusStyle.symbol {
                    Image(systemName: symbol)
                        .font(.callout.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    Circle()
                        .frame(width: 9, height: 9)
                }
            }
            .foregroundStyle(color)
            .frame(width: 16)
            .accessibilityHidden(true)  // the text says the same
            .animation(.calm, value: model.statusStyle)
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

    /// Every symbol in the gradient of the app; the symbol itself tells the kinds apart. Only the neutral dot stays grey.
    private var color: AnyShapeStyle {
        model.statusStyle == .info ? AnyShapeStyle(Color.secondary.opacity(0.5)) : AnyShapeStyle(LinearGradient.brand)
    }
}
