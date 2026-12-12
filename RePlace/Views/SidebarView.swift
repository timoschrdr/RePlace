import SwiftUI

/// The floating glass panel: device, mode, search, the settings of the chosen mode and favorites.
/// The main buttons float below the scrolling content, which fades out softly before it reaches
/// them, so they are always visible and there is no hard edge.
struct SidebarView: View {
    let model: AppModel
    /// How high the parts are in which the content fades out at the top and above the buttons.
    private static let topFade: CGFloat = 16
    private static let bottomFade: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        DeviceSection(model: model)
                        ModeSwitch(model: model)
                        SearchSection(model: model)
                        Group {
                            if model.mode == .point {
                                PointSection(model: model)
                            } else {
                                RouteSection(model: model)
                            }
                        }
                        .transition(.opacity)
                        FavoritesSection(model: model) { id in
                            // Brings the name field into view; it may be below the visible part.
                            withAnimation(.calm) { scroller.scrollTo(id) }
                        }
                    }
                    .padding(20)
                    .padding(.bottom, Self.bottomFade - 20)  // the end of the content can be scrolled clear of the fade
                    .animation(.calm, value: model.mode)
                }
                .scrollIndicators(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.topFade)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.bottomFade)
                    }
                }
            }

            ActionRow(model: model)
                .padding(.horizontal, 20)
            HelpButton()
        }
    }
}
