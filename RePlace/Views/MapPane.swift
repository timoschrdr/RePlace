import MapKit
import SwiftUI

/// The map with the target, the route and the current position. A click sets the target or
/// adds a waypoint, depending on the mode; waypoints can be dragged.
struct MapPane: View {
    let model: AppModel
    @Binding var position: MapCameraPosition
    /// The part of the world that is currently visible.
    @Binding var visibleRegion: MKCoordinateRegion?
    @Binding var camera: MapCamera?
    @State private var draggedWaypoint: Int?
    @AppStorage(MapStyleChoice.storageKey) private var mapStyleRaw = MapStyleChoice.standard.rawValue

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                // Once the iPhone is there, the dot alone marks the place; a pin on top would hide it.
                if model.mode == .point, let spot = model.spot, !(model.isSimulating && model.currentSpot == spot) {
                    Marker("Target", systemImage: "mappin", coordinate: spot.coordinate)
                        .tint(Color.brand)
                }
                // The route and its pins only show in route mode; switching back to "Point" hides
                // them, and they return when "Route" is chosen again.
                if model.mode == .route {
                    if model.routePath.count > 1 {
                        // A light casing under the colored line keeps it readable on every map color.
                        MapPolyline(model.routeLine)
                            .stroke(.white.opacity(0.55), lineWidth: 9)
                        MapPolyline(model.routeLine)
                            .stroke(Color.brand, lineWidth: 5)
                    }
                    ForEach(Array(model.waypoints.enumerated()), id: \.offset) { index, waypoint in
                        Annotation("", coordinate: waypoint.coordinate) {
                            WaypointPin(number: index + 1, isLifted: draggedWaypoint == index)
                                .gesture(drag(index, proxy: proxy), isEnabled: !model.isRouteActive)
                                .accessibilityLabel("Waypoint \(index + 1)")
                        }
                    }
                }
                // Where the iPhone is: the simulated position, or the real one after a reset.
                if let current = model.currentSpot {
                    Annotation(model.isSimulating ? "Simulated location" : "Real location", coordinate: current.coordinate) {
                        LocationDot(color: model.isSimulating ? .brand : .blue)
                    }
                }
            }
            .mapStyle((MapStyleChoice(rawValue: mapStyleRaw) ?? .standard).style)
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleRegion = context.region
                camera = context.camera
            }
            .onTapGesture(coordinateSpace: .local) { point in
                if let coordinate = proxy.convert(point, from: .local) {
                    model.mapTapped(Spot(latitude: coordinate.latitude, longitude: coordinate.longitude))
                }
            }
        }
    }

    /// Dragging a pin moves the waypoint; the whole drag is one undo step.
    private func drag(_ index: Int, proxy: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                if draggedWaypoint != index {
                    draggedWaypoint = index
                    model.beginMovingWaypoint()
                }
                if let coordinate = proxy.convert(value.location, from: .global) {
                    model.moveWaypoint(at: index, to: Spot(latitude: coordinate.latitude, longitude: coordinate.longitude))
                }
            }
            .onEnded { _ in draggedWaypoint = nil }
    }
}

/// The current position: a dot with a soft halo, red while simulated and blue when real.
private struct LocationDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(radius: 2)
            .padding(9)
            .background(color.opacity(0.22), in: .circle)
            .allowsHitTesting(false)
    }
}

/// A numbered pin. It lifts a little while it is dragged.
private struct WaypointPin: View {
    let number: Int
    let isLifted: Bool

    var body: some View {
        Text("\(number)")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(LinearGradient.brand, in: .circle)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .shadow(color: .black.opacity(isLifted ? 0.4 : 0.25), radius: isLifted ? 8 : 3, y: isLifted ? 6 : 2)
            .scaleEffect(isLifted ? 1.18 : 1)
            .animation(.calmSpring, value: isLifted)
    }
}
