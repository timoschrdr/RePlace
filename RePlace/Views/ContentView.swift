import AppKit
import MapKit
import SwiftUI

/// The window: the map fills it, the floating sidebar, the map buttons and the status pill lie on top.
struct ContentView: View {
    let model: AppModel
    @State private var visibleRegion: MKCoordinateRegion?
    /// Where the map looks from; needed to zoom in steps.
    @State private var camera: MapCamera?
    /// Whether the map moves along with a running route. Ends when the user moves the map.
    @State private var isFollowing = true
    /// Height of the visible part of the map in degrees while following.
    @State private var followSpan = Self.defaultFollowSpan
    private static let defaultFollowSpan = 0.008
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
                .overlay(alignment: .top) { titleFade }

            SidebarView(model: model)
                .frame(width: Layout.sidebarWidth)
                .frame(maxHeight: .infinity)
                .glassEffect(.regular.tint(Color.brand.opacity(0.07)), in: .rect(cornerRadius: 28, style: .continuous))
                .padding(12)
        }
        .overlay(alignment: .topTrailing) { mapButtons }
        .overlay(alignment: .bottomTrailing) { zoomButtons }
        .overlay(alignment: .bottom) { bottomRow }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle("RePlace.")
        .tint(.brand)
        .environment(\.playSound, PlaySound(model: model))
        .task {
            // The unit tests run inside the app; they must not ask for the location of the Mac.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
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
        .alert("Use a cable for the best connection", isPresented: wifiHint) {
            Button("Start Anyway") { model.performPrimaryAction() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your iPhone is connected over Wi-Fi. During a route the connection can stall, and the simulated position then stands still for a few seconds. Connect your iPhone to this Mac with a cable to avoid this.")
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension.lowercased() == "gpx" }) else { return false }
            GPXFiles.importFile(at: url, into: model)
            return true
        }
        .onChange(of: model.movingPosition) { _, new in
            // Nobody sees a hidden or covered window, and moving the map is most of the work.
            guard let new, isFollowing, NSApp.occlusionState.contains(.visible) else { return }
            withAnimation(.linear(duration: 0.9)) { position = Self.region(around: new, span: followSpan) }
        }
        .onChange(of: model.isMoving) { _, moving in
            if moving { isFollowing = true }
        }
        .onChange(of: position.positionedByUser) { _, byUser in
            if byUser, model.isMoving { isFollowing = false }
        }
        .onChange(of: model.spot) { _, new in
            guard let new else { return }
            withAnimation(.calm) { position = Self.region(around: new, span: 0.02) }
        }
        .onChange(of: model.focusRequest) {
            guard let spot = model.currentSpot else { return }
            if model.isMoving {
                isFollowing = true
                followSpan = Self.defaultFollowSpan
            }
            withAnimation(.calm) { position = Self.region(around: spot, span: model.isMoving ? followSpan : 0.02) }
        }
        .onChange(of: model.isCalculatingRoute) { _, calculating in
            if !calculating { showRoute(onlyIfHidden: true) }
        }
    }

    /// The status and, during a route, the speed: two glass capsules of the same height on one line.
    private var bottomRow: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                StatusPill(model: model)
                SpeedBadge(model: model)
            }
        }
        .padding(.bottom, 20)
        .padding(.leading, Layout.mapInset)
    }

    /// A soft band behind the title and the window buttons, so map labels do not run under them.
    private var titleFade: some View {
        LinearGradient(
            colors: [Color(nsColor: .windowBackgroundColor).opacity(0.7), Color(nsColor: .windowBackgroundColor).opacity(0)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 64)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    private var wifiHint: Binding<Bool> {
        Binding(get: { model.isWiFiHintShown }, set: { model.isWiFiHintShown = $0 })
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
                    buttonIcon(model.isMoving && isFollowing ? "location.fill" : "location")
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
                isFollowing = false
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

    /// The same in degrees while the map follows a route.
    private static let followRange = 0.001...60.0

    private func zoom(by factor: Double) {
        if model.isMoving, isFollowing, let spot = model.movingPosition {
            let span = min(max(followSpan * factor, Self.followRange.lowerBound), Self.followRange.upperBound)
            guard span != followSpan else {
                model.play(.bump)
                return
            }
            model.play(factor < 1 ? .zoomIn : .zoomOut)
            followSpan = span
            withAnimation(.calm) { position = Self.region(around: spot, span: span) }
            return
        }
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
