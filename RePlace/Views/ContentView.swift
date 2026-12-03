import AppKit
import MapKit
import SwiftUI

/// The window: the map fills it, the floating sidebar, the map buttons and the status pill lie on top.
struct ContentView: View {
    let model: AppModel
    @State private var visibleRegion: MKCoordinateRegion?
    /// Where the map looks from; needed to zoom in steps.
    @State private var camera: MapCamera?
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.5163, longitude: 13.3777),
            span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
        )
    )
    @AppStorage(MapStyleChoice.storageKey) private var mapStyleRaw = MapStyleChoice.standard.rawValue
    @AppStorage(SoundEffect.enabledKey) private var soundsEnabled = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            MapPane(model: model, position: $position, visibleRegion: $visibleRegion, camera: $camera)
                // Reserve the sidebar's width so Apple's Maps logo and legal link
                // (bottom-left) stay visible instead of being covered by the panel.
                .safeAreaInset(edge: .leading, spacing: 0) {
                    Color.clear.frame(width: Layout.mapInset)
                }
                .ignoresSafeArea(.container, edges: [.top, .trailing, .bottom])

            SidebarView(model: model)
                .frame(width: Layout.sidebarWidth)
                .frame(maxHeight: .infinity)
                .glassEffect(.regular.tint(Color.brand.opacity(0.07)), in: .rect(cornerRadius: 28, style: .continuous))
                .padding(12)
        }
        .overlay(alignment: .topTrailing) { mapButtons }
        .overlay(alignment: .bottomTrailing) { zoomButtons }
        .overlay(alignment: .bottom) { StatusPill(model: model) }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle("RePlace.")
        .tint(.brand)
        .environment(\.playSound) { model.play($0) }
        .task {
            await model.refreshDevices()
            await model.showCurrentLocation(announce: false)
            // Notice an iPhone being plugged in or removed without pressing reload.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                // In the background there is only something to watch while a simulation is active;
                // otherwise starting devicectl every few seconds would just cost energy.
                guard NSApp.isActive || model.isSimulating else { continue }
                await model.refreshDevices(announce: false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension.lowercased() == "gpx" }) else { return false }
            GPXFiles.importFile(at: url, into: model)
            return true
        }
        .onChange(of: model.movingPosition) { _, new in
            guard let new else { return }
            withAnimation(.linear(duration: 0.9)) { position = Self.region(around: new, span: 0.008) }
        }
        .onChange(of: model.spot) { _, new in
            guard let new else { return }
            withAnimation(.calm) { position = Self.region(around: new, span: 0.02) }
        }
        .onChange(of: model.focusRequest) {
            guard let spot = model.currentSpot else { return }
            withAnimation(.calm) { position = Self.region(around: spot, span: 0.02) }
        }
        .onChange(of: model.isCalculatingRoute) { _, calculating in
            if !calculating { showRoute(onlyIfHidden: true) }
        }
    }

    // MARK: Map buttons

    /// Glass buttons in the corner of the map: map or satellite, "show current
    /// location" and sounds share one pill, "show the whole route" sits below it.
    private var mapButtons: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                Button {
                    model.play(mapStyleRaw == MapStyleChoice.standard.rawValue ? .toRoute : .toPoint)
                    withAnimation(.calm) {
                        mapStyleRaw = (mapStyleRaw == MapStyleChoice.standard.rawValue ? MapStyleChoice.satellite : .standard).rawValue
                    }
                } label: {
                    buttonIcon(mapStyleRaw == MapStyleChoice.standard.rawValue ? "globe.europe.africa" : "map")
                }
                .buttonStyle(.plain)
                .help("Map style")
                .accessibilityLabel("Map style")
                .accessibilityValue(Text((MapStyleChoice(rawValue: mapStyleRaw) ?? .standard).title))

                Divider()
                    .frame(width: 20)

                Button {
                    model.play(.pick)
                    Task { await model.showCurrentLocation(announce: true) }
                } label: {
                    buttonIcon("location")
                }
                .buttonStyle(.plain)
                .help("Show current location")
                .accessibilityLabel("Show current location")

                Divider()
                    .frame(width: 20)

                Button {
                    soundsEnabled.toggle()
                    if soundsEnabled { model.play(.locationSet) }  // let them hear what they turned on
                } label: {
                    buttonIcon(soundsEnabled ? "speaker.wave.2" : "speaker.slash")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .help(soundsEnabled ? "Mute sounds" : "Turn sounds on")
                .accessibilityLabel(soundsEnabled ? "Mute sounds" : "Turn sounds on")
            }
            .padding(.vertical, 3)
            .glassEffect(.regular, in: .capsule)

            Button {
                model.play(.pick)
                showRoute(onlyIfHidden: false)
            } label: {
                buttonIcon("scope")
                    .glassEffect(.regular, in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(!canShowRoute)
            .opacity(canShowRoute ? 1 : 0.4)
            .help("Show the whole route")
            .accessibilityLabel("Show the whole route")
        }
        .padding(.top, 14)
        .padding(.trailing, 14)
    }

    /// Zooming sits in the bottom corner, above the compass.
    private var zoomButtons: some View {
        VStack(spacing: 0) {
            zoomButton("plus", "Zoom in", factor: 0.5)
            Divider()
                .frame(width: 20)
            zoomButton("minus", "Zoom out", factor: 2)
        }
        .padding(.vertical, 3)
        .glassEffect(.regular, in: .capsule)
        .padding(.trailing, 12)
        .padding(.bottom, 70)
    }

    private func zoomButton(_ symbol: String, _ title: LocalizedStringKey, factor: Double) -> some View {
        Button {
            zoom(by: factor)
        } label: {
            buttonIcon(symbol)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    /// Distances of the camera in meters between which the buttons zoom.
    private static let zoomRange = 150.0...40_000_000.0

    private func zoom(by factor: Double) {
        guard var next = camera else { return }
        let distance = min(max(next.distance * factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        guard abs(distance - next.distance) > 1 else {
            model.play(.bump)
            return
        }
        model.play(factor < 1 ? .zoomIn : .zoomOut)
        next.distance = distance
        camera = next  // so that quick clicks add up before the map reports back
        withAnimation(.calm) { position = .camera(next) }
    }

    private var canShowRoute: Bool { model.mode == .route && model.routePath.count >= 2 }

    private func buttonIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 38, height: 38)
            .contentShape(.rect)
    }

    // MARK: Camera

    /// Moves the map to the planned route; with `onlyIfHidden` only if part of it is out of view.
    private func showRoute(onlyIfHidden: Bool) {
        let path = model.routePath
        guard model.mode == .route, !model.isRouteActive || !onlyIfHidden, path.count > 1 else { return }
        if onlyIfHidden, let visibleRegion, path.allSatisfy(visibleRegion.contains) { return }
        withAnimation(.calm) { position = Self.region(fitting: path) }
    }

    /// A region that shows the whole path with some room around it.
    private static func region(fitting path: [Spot]) -> MapCameraPosition {
        let latitudes = path.map(\.latitude), longitudes = path.map(\.longitude)
        guard let minLat = latitudes.min(), let maxLat = latitudes.max(),
              let minLon = longitudes.min(), let maxLon = longitudes.max() else { return .automatic }
        return .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.5, 0.005),
                longitudeDelta: max((maxLon - minLon) * 1.5, 0.005)
            )
        ))
    }

    private static func region(around spot: Spot, span: Double) -> MapCameraPosition {
        .region(MKCoordinateRegion(
            center: spot.coordinate,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        ))
    }
}

private extension MKCoordinateRegion {
    func contains(_ spot: Spot) -> Bool {
        abs(spot.latitude - center.latitude) <= span.latitudeDelta / 2
            && abs(spot.longitude - center.longitude) <= span.longitudeDelta / 2
    }
}
