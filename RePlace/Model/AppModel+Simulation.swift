import Foundation

/// Sending positions to the iPhone: a single location and the walk along a route.
extension AppModel {
    // MARK: Single location

    func markLocationSet(at date: Date = .now) {
        lastSetAt = date
        defaults.set(date, forKey: Key.lastSet)
    }

    func clearLocationSet() {
        lastSetAt = nil
        defaults.removeObject(forKey: Key.lastSet)
    }

    func apply() async {
        guard let device = selectedDeviceID else { return }
        // Read the text field first: if it is not a valid coordinate, nothing is sent.
        guard let spot = Spot(parsing: coordText) else {
            report(String(localized: "Invalid coordinates. Format: 52.516275, 13.377704"), .error)
            play(.bump)
            return
        }
        if spot != self.spot {
            spotName = nil
            self.spot = spot
        }
        await pauseRoute()
        isBusy = true
        defer { isBusy = false }
        let result = await DeviceCtl.retrying {
            await DeviceCtl.setLocation(device: device, latitude: spot.latitude, longitude: spot.longitude)
        }
        if result.ok {
            isSimulating = true
            simulatedSpot = spot
            noteSimulating(on: device)
            // A paused route ends here: its position and progress no longer describe the iPhone.
            discardRouteProgress()
            routeStartedAt = nil
            routeFinishedAt = nil
            markLocationSet()
            report(String(localized: "Location set: \(spot.text)"), .success)
            play(.locationSet)
        } else {
            report(DeviceError.message(for: result.output), .error)
            play(.bump)
        }
    }

    func reset() async {
        guard let device = selectedDeviceID else { return }
        await pauseRoute()
        isBusy = true
        defer { isBusy = false }
        let result = await DeviceCtl.retrying { await DeviceCtl.clearLocation(device: device) }
        if result.ok {
            isSimulating = false
            simulatedDeviceID = nil
            connectionWatch.clearObservation()
            discardRouteProgress()
            routeStartedAt = nil
            routeFinishedAt = nil
            clearLocationSet()
            simulatedSpot = nil
            report(String(localized: "Simulation stopped. Your iPhone uses its real location again."), .success)
            play(.reset)
            // Only for the map: the iPhone was told to stop simulating and gets no position.
            Task { await showCurrentLocation(announce: true) }
        } else {
            report(DeviceError.message(for: result.output), .error)
            play(.bump)
        }
    }

    // MARK: Route

    /// Forgets how far a route got; the next start begins at its first point.
    func discardRouteProgress() {
        isPaused = false
        travelled = 0
        progress = 0
        movingPosition = nil
        schedulePaceEstimate()
    }

    /// Starts the route from the beginning, or continues it after a pause.
    func startRoute() {
        guard let device = selectedDeviceID, waypoints.count >= 2, !isMoving else { return }
        let resuming = isPaused
        isPaused = false
        isMoving = true  // set right away so the UI cannot start a second run
        routeTask = Task { await runRoute(device: device, resuming: resuming) }
    }

    /// Pauses moving. The device stays at its current simulated position and the route can
    /// be continued from there.
    func pauseRoute() async {
        routeTask?.cancel()
        await routeTask?.value
        routeTask = nil
        isMoving = false
        await standStillTask?.value
    }

    /// Ends the movement on the device after a pause; otherwise apps would still see the last speed.
    func standStill() async {
        guard isPaused, standStillTask == nil, let device = simulatedDeviceID, let spot = simulatedSpot else { return }
        let task = Task { _ = await send(.standing(at: spot), to: device) }
        standStillTask = task
        await task.value
        standStillTask = nil
    }

    /// Sends a step with its speed, or only the position if the device does not accept a speed.
    private func send(_ movement: Movement, to device: String) async -> DeviceCtl.Result {
        if acceptsSpeed[device] != false {
            let result = await sendMovement(device, movement)
            if result.ok { acceptsSpeed[device] = true }
            // Other errors (locked, no connection) have nothing to do with the kind of command.
            guard !result.ok, acceptsSpeed[device] == nil, DeviceError.kind(for: result.output) == .other else { return result }
        }
        let result = await sendPosition(device, movement.spot)
        if result.ok { acceptsSpeed[device] = false }
        return result
    }

    /// Keeps the Mac from going to sleep while a route runs; a sleeping Mac would stop it.
    private func preventSleep() {
        guard sleepActivity == nil else { return }
        sleepActivity = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated],
            reason: "Simulating a route"
        )
    }

    private func allowSleep() {
        guard let activity = sleepActivity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        sleepActivity = nil
    }

    private func runRoute(device: String, resuming: Bool) async {
        preventSleep()
        movingSpeedKmh = 0
        defer {
            isMoving = false
            allowSleep()
        }
        refreshTask?.cancel()
        paceTask?.cancel()
        await standStillTask?.value  // so it does not arrive after the first step
        if !resuming {
            progress = 0
            travelled = 0
            movingPosition = nil  // so a Pause before the first step is not "continuable"
            routeStartedAt = .now
            routeFinishedAt = nil
        }

        if !resuming, followRoads, routePath.count <= waypoints.count {
            report(String(localized: "Calculating route…"), .info)
            usePath(await plannedRoute())
        }
        guard !Task.isCancelled else { return }

        // After a pause only the rest of the path is walked, so the speed may have changed.
        let total = routeDistance
        let base = travelled
        let varies = !pace.isConstant
        var stops: [RouteMath.Stop]
        if varies {
            stops = await paceStops(from: base)
            if !resuming { paceDuration = Double(stops.count - 1) * Self.tick }
        } else {
            stops = RouteMath.stops(
                along: RouteMath.remainder(of: routePath, after: base),
                every: max(speedKmh / 3.6 * Self.tick, 0.5)
            )
        }
        if resuming, !stops.isEmpty { stops.removeFirst() }  // the device is already there

        // The pace follows the clock, not the number of steps sent. A new position is due every
        // `tick` seconds. If sending one takes longer (devicectl is sometimes slow), the next
        // one skips ahead to where the device should be by now, so the average speed and the
        // estimated end time stay correct, also after the connection was gone for a while. The last
        // point is never skipped.
        let clock = ContinuousClock()
        var started = clock.now
        let offset = resuming ? 1 : 0  // after a pause the first stop is one tick away
        var index = 0
        var interruptedAt: ContinuousClock.Instant?
        // Like a real receiver, the noise goes on while the device stands still. The last point is exact.
        var noise = gpsNoise ? GPSNoise() : nil
        var noiseTime = clock.now
        var lastMovement: Movement?

        if resuming { try? await clock.sleep(until: started + .seconds(Self.tick)) }
        while index < stops.count {
            if Task.isCancelled {
                isPaused = movingPosition != nil
                report(String(localized: "Route paused. Your iPhone stays at the last position."), .paused)
                return
            }
            var due = Int(started.duration(to: clock.now) / .seconds(Self.tick)) - offset
            if due - index > Self.maxCatchUpTicks {
                started += .seconds(Double(due - index - Self.maxCatchUpTicks) * Self.tick)
                due = index + Self.maxCatchUpTicks
            }
            index = min(max(index, due), stops.count - 1)
            let stop = stops[index]

            let speed = varies ? stop.speed : speedKmh / 3.6
            var movement = Movement.standing(at: stop.spot)
            if index < stops.count - 1 {
                var spot = stop.spot, next = stops[index + 1].spot
                if noise != nil {
                    let now = clock.now
                    spot = noise?.shift(spot, after: noiseTime.duration(to: now) / .seconds(1)) ?? spot
                    next = noise?.shift(next, after: 0) ?? next  // the same error, so the direction stays right
                    noiseTime = now
                }
                movement = Movement(spot: spot, next: speed > 0 && stops[index + 1].spot != stop.spot ? next : nil, speed: speed)
            }

            // While the device stands still it keeps its position, so there is nothing to send.
            let result = movement == lastMovement
                ? DeviceCtl.Result(ok: true, output: "")
                : await send(movement, to: device)
            if !result.ok, !Task.isCancelled, movingPosition != nil, DeviceError.mayRecover(result.output) {
                // The connection dropped. Keep trying; the clock goes on, so the device then
                // jumps to where it should be.
                let since = interruptedAt ?? clock.now
                interruptedAt = since
                if since.duration(to: clock.now) < Self.reconnectPatience {
                    movingSpeedKmh = 0
                    report(String(localized: "Connection interrupted. The route continues automatically …"), .warning)
                    try? await clock.sleep(for: .seconds(Self.tick))
                    continue
                }
            }
            interruptedAt = nil
            guard result.ok else {
                // A step that fails because the user pressed Pause is not an error. Other
                // failures also leave the route paused so it can be continued.
                isPaused = movingPosition != nil
                if Task.isCancelled {
                    report(String(localized: "Route paused. Your iPhone stays at the last position."), .paused)
                } else {
                    report(DeviceError.message(for: result.output), .error)
                }
                if !Task.isCancelled {
                    play(.bump)
                    if DeviceError.isConnectionLoss(result.output) { connectionInterrupted() }
                }
                return
            }
            isSimulating = true
            if simulatedDeviceID != device { noteSimulating(on: device) }
            movingPosition = stop.spot
            movingSpeedKmh = speed * 3.6
            lastMovement = movement
            simulatedSpot = movement.spot
            travelled = base + stop.distance
            progress = total > 0 ? min(travelled / total, 1) : 1
            if varies { paceRemaining = Double(stops.count - 1 - index) * Self.tick }
            let percent = "\(Int(progress * 100)) %"
            report(String(localized: "Moving along the route: \(percent)"), .running)

            index += 1
            if index < stops.count {
                try? await clock.sleep(until: started + .seconds(Double(index + offset) * Self.tick))
            }
        }

        travelled = 0
        progress = 1  // avoid a floating-point leftover such as 0.99999999
        isPaused = false
        paceRemaining = paceDuration
        paceSeed = .random(in: .min ... .max)  // the next trip has other stops
        routeFinishedAt = .now
        markLocationSet()
        report(String(localized: "Route finished. Your iPhone stays at the end point."), .success)
        play(.arrived)
    }
}
