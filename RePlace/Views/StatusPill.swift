import SwiftUI

/// The glass pill at the bottom of the map with the current status message or the next step.
/// During a route a thin bar along its lower edge shows the progress.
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
        .frame(minHeight: Layout.mapPillHeight)
        .overlay(alignment: .bottom) { progressBar }
        .glassEffect(.regular, in: .capsule)
        .animation(.calm, value: model.statusText)
    }

    /// Only while a route runs or is paused.
    @ViewBuilder private var progressBar: some View {
        if model.mode == .route, model.isRouteActive {
            GeometryReader { proxy in
                let inset = 20.0, width = proxy.size.width - 2 * inset
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(LinearGradient.brand)
                        .frame(width: max(3, width * min(max(model.progress, 0), 1)))
                        .animation(.linear(duration: 0.9), value: model.progress)
                }
                .frame(width: width, height: 3)
                .position(x: proxy.size.width / 2, y: proxy.size.height - 4)
            }
            .accessibilityHidden(true)  // the text says the percentage
            .transition(.opacity)
        }
    }

    /// Every symbol in the gradient of the app; the symbol itself tells the kinds apart. Only the neutral dot stays grey.
    private var color: AnyShapeStyle {
        model.statusStyle == .info ? AnyShapeStyle(Color.secondary.opacity(0.5)) : AnyShapeStyle(LinearGradient.brand)
    }
}
