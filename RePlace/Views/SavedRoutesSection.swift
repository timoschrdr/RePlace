import SwiftUI

/// Routes the user saved, and the GPX import and export.
struct SavedRoutesSection: View {
    let model: AppModel

    var body: some View {
        Collapsible("Saved routes") {
            HStack(spacing: 8) {
                Menu {
                    Button("Import GPX…") { GPXFiles.chooseAndImport(into: model) }
                        .disabled(model.isRouteActive)
                    Button("Export Route as GPX…") { GPXFiles.exportCurrentRoute(from: model) }
                        .disabled(model.waypoints.count < 2)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.circle)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("GPX import and export")
                Button {
                    withAnimation(.calm) { model.saveRoute() }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.circle)
                .disabled(model.waypoints.count < 2)
                .help("Save this route")
                .accessibilityLabel("Save this route")
            }
        } content: {
            if model.savedRoutes.isEmpty {
                Text("Save a route with + to use it again later. You can also import GPX files, or drop one on the window.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .card()
            } else {
                VStack(spacing: 4) {
                    ForEach(model.savedRoutes) { route in
                        Button {
                            withAnimation(.calm) { model.load(route) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                    .foregroundStyle(LinearGradient.brand)
                                Text(route.name).lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .background(Color.primary.opacity(0.06), in: .capsule)
                        .disabled(model.isRouteActive)
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                withAnimation(.calm) { model.removeSavedRoute(route) }
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
            }
        }
    }
}
