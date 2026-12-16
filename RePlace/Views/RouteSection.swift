import SwiftUI

/// Everything about a route: waypoints, speed, a summary with times, and the options.
/// Rarely needed details are folded away.
struct RouteSection: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            waypoints
            SpeedCard(model: model)
            if model.waypoints.count >= 2 {
                SummaryCard(model: model)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
            SavedRoutesSection(model: model)
            Collapsible("Options") {
                VStack(alignment: .leading, spacing: 14) {
                    SwitchRow("Follow roads", isOn: $model.followRoads)
                    if model.followRoads, model.isDriving {
                        motorwayChoice
                            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                        if model.motorways != .avoid {
                            motorwayTempo
                                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SwitchRow("Natural pace", isOn: $model.naturalPace)
                        Hint("Varies the speed and stops briefly now and then, for example at crossings. The speed you set is the maximum.")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        SwitchRow("GPS inaccuracy", isOn: $model.gpsNoise)
                        Hint("Shifts the position by a few meters during a route, like a real GPS receiver. The end point stays exact.")
                    }
                }
                .disabled(model.isRouteActive)
                .card()
                .animation(.calm, value: model.followRoads)
                .animation(.calm, value: model.isDriving)
                .animation(.calm, value: model.motorwayTempo)
                .animation(.calm, value: model.motorways)
            }
        }
        .animation(.calm, value: model.waypoints.count >= 2)
    }

    private var motorwayChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Motorways")
            HStack(spacing: 6) {
                ForEach(MotorwayPreference.allCases, id: \.self) { choice in
                    Button {
                        model.play(.pick)
                        withAnimation(.calm) { model.motorways = choice }
                    } label: {
                        Text(choice.title)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(ChipButtonStyle(isSelected: model.motorways == choice))
                    .accessibilityAddTraits(model.motorways == choice ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Motorways")
    }

    /// The switch for a separate motorway speed; its slider sits in the speed card.
    private var motorwayTempo: some View {
        VStack(alignment: .leading, spacing: 6) {
            SwitchRow("Motorway speed", isOn: $model.motorwayTempo)
            Hint("Sets a separate speed for motorways, with its own slider under Speed. On all other roads the limit is 70 km/h.")
        }
    }

    @ViewBuilder
    private var waypoints: some View {
        if model.waypoints.isEmpty {
            Hint("Click the map or pick a place to add waypoints. The iPhone moves along them in order and stops at the last one.")
                .card()
        } else {
            Collapsible("Waypoints") {
                HStack(spacing: 8) {
                    Text("\(model.waypoints.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Color.brand.opacity(0.18), in: .capsule)
                    Button {
                        withAnimation(.calm) { model.undoWaypoints() }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.circle)
                    .disabled(!model.canUndoWaypoints)
                    .help("Undo last waypoint (⌥⌘Z)")
                    .accessibilityLabel("Undo last waypoint")
                    Button {
                        withAnimation(.calm) { model.reverseWaypoints() }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }
                    .buttonStyle(.circle)
                    .disabled(!model.canReverseWaypoints)
                    .help("Reverse route (⌥⌘R)")
                    .accessibilityLabel("Reverse route")
                    Button {
                        withAnimation(.calm) { model.clearWaypoints() }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.circle)
                    .disabled(model.isRouteActive)
                    .help("Remove all waypoints")
                    .accessibilityLabel("Remove all waypoints")
                }
            } content: {
                VStack(spacing: 6) {
                    ForEach(Array(model.waypoints.enumerated()), id: \.offset) { index, waypoint in
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(LinearGradient.brand, in: .circle)
                            Text(waypoint.text)
                                .font(.system(.callout, design: .monospaced))
                            Spacer()
                            Button {
                                withAnimation(.calm) { model.removeWaypoint(at: index) }
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.circle)
                            .disabled(model.isRouteActive)
                            .help("Remove waypoint")
                            .accessibilityLabel("Remove waypoint \(index + 1)")
                        }
                        .padding(.leading, 10)
                        .padding(.trailing, 6)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: .capsule)
                    }
                }
            }
        }
    }
}

private extension MotorwayPreference {
    var title: LocalizedStringKey {
        switch self {
        case .prefer: "Prefer"
        case .fastest: "Fastest"
        case .avoid: "Avoid"
        }
    }
}

/// The speed slider, its value and presets for walking, cycling, driving and the motorway.
/// With a separate motorway speed a second slider follows. Both can be changed during a pause.
private struct SpeedCard: View {
    @Bindable var model: AppModel

    private let presets: [(symbol: String, kmh: Double, name: LocalizedStringKey)] = [
        ("figure.walk", 5, "Walking"), ("bicycle", 15, "Cycling"), ("car.fill", 50, "Driving"), ("speedometer", 120, "Motorway"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.usesMotorwaySpeed ? "Speed off motorways" : "Speed")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(model.speedKmh)) km/h")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.calm, value: model.speedKmh)
            }
            Slider(value: sliderPosition, in: 0...SpeedScale.position(of: model.speedLimitKmh))
                .disabled(model.isMoving)
                .accessibilityLabel("Speed")
                .accessibilityValue("\(Int(model.speedKmh)) km/h")
            HStack(spacing: 6) {
                ForEach(presets.filter { $0.kmh <= model.speedLimitKmh }, id: \.kmh) { preset in
                    Button {
                        model.play(.pick)
                        withAnimation(.calm) { model.speedKmh = preset.kmh }
                    } label: {
                        Label("\(Int(preset.kmh))", systemImage: preset.symbol)
                    }
                    .buttonStyle(ChipButtonStyle(isSelected: model.speedKmh == preset.kmh))
                    .disabled(model.isMoving)
                    .help("\(Int(preset.kmh)) km/h")
                    .accessibilityLabel(Text(preset.name))
                    .accessibilityValue("\(Int(preset.kmh)) km/h")
                }
            }
            if model.usesMotorwaySpeed {
                motorwaySlider
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .card()
        .animation(.calm, value: model.usesMotorwaySpeed)
    }

    private var motorwaySlider: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text("Motorway")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(model.motorwayKmh)) km/h")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.calm, value: model.motorwayKmh)
            }
            Slider(value: motorwayPosition, in: AppModel.motorwayRange)
                .disabled(model.isMoving)
                .accessibilityLabel("Motorway speed")
                .accessibilityValue("\(Int(model.motorwayKmh)) km/h")
        }
    }

    /// The motorway speed in steps of 5 km/h, without tick marks, so it looks like the slider above.
    private var motorwayPosition: Binding<Double> {
        Binding(
            get: { model.motorwayKmh },
            set: { model.motorwayKmh = ($0 / 5).rounded() * 5 }
        )
    }

    /// The slider position of the current speed, on the non-linear scale.
    private var sliderPosition: Binding<Double> {
        Binding(
            get: { SpeedScale.position(of: model.speedKmh) },
            set: { model.speedKmh = SpeedScale.speed(at: $0) }
        )
    }
}

/// Length, roads, start and end of the route, the current position and the progress.
private struct SummaryCard: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isCalculatingRoute {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Calculating route…")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            } else {
                ValueRow("Route", "\(distanceText) · \(durationText)")
                if !model.routeRoads.isEmpty {
                    ValueRow("Via", model.routeRoads.prefix(2).joined(separator: ", "))
                }
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 8) {
                    if let started = model.routeStartedAt {
                        ValueRow("Start", started.stamp)
                    } else {
                        ValueRow("Start (now)", context.date.stamp)
                    }
                    if let finished = model.routeFinishedAt {
                        ValueRow("End", finished.stamp)
                    } else {
                        ValueRow("End (estimated)", model.estimatedArrival(startingAt: context.date).stamp)
                    }
                }
            }

            if model.isRouteActive, model.movingPosition != nil, let position = model.simulatedSpot {
                ValueRow("Position", position.text)
            }
            if model.isPaused {
                Hint("Paused. The end time is for continuing right now.", color: .orange)
            }
            if model.isRouteActive || model.progress > 0 {
                ProgressView(value: model.progress)
                    .tint(.brand)
                    .animation(.calm, value: model.progress)
            }
        }
        .card()
        .animation(.calm, value: model.isCalculatingRoute)
        .animation(.calm, value: model.isRouteActive)
    }

    private var distanceText: String {
        Measurement(value: model.routeDistance, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private var durationText: String {
        Duration.seconds(Int(model.routeDuration))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }
}
