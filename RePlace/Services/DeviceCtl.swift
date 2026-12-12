import Foundation

/// An iPhone (or other iOS device) known to CoreDevice.
nonisolated struct Device: Identifiable, Hashable {
    /// How the device is connected. `devicectl` only tells "wired" and "localNetwork" (Wi-Fi
    /// or another network); it does not report Bluetooth.
    enum Transport: Hashable {
        case wired
        case network
        case unknown

        /// `connectionProperties.transportType` of the `devicectl` JSON.
        init(devicectlValue: String?) {
            switch devicectlValue {
            case "wired": self = .wired
            case "localNetwork": self = .network
            default: self = .unknown
            }
        }

        /// The SF Symbol for the connection, or nil if it is not known.
        var symbol: String? {
            switch self {
            case .wired: "cable.connector"
            case .network: "wifi"
            case .unknown: nil
            }
        }

        var explanation: String? {
            switch self {
            case .wired: String(localized: "Connected with a cable")
            case .network: String(localized: "Connected over the network (Wi-Fi)")
            case .unknown: nil
            }
        }
    }

    let id: String
    let name: String
    let model: String
    let connected: Bool
    var transport: Transport = .unknown
    /// A simulator on this Mac instead of a real iPhone.
    var isSimulator = false

    var label: String { "\(name) (\(model))" }

    /// Connected devices first, and real iPhones before simulators, so that the first one is the
    /// best choice.
    static func isListedBefore(_ a: Device, _ b: Device) -> Bool {
        (a.connected ? 0 : 1, a.isSimulator ? 1 : 0, a.name) < (b.connected ? 0 : 1, b.isSimulator ? 1 : 0, b.name)
    }
}

/// One step of a route: where the device is, where it is heading and how fast.
nonisolated struct Movement: Equatable {
    var spot: Spot
    /// The next position, which gives the direction; nil while the device stands still.
    var next: Spot?
    /// Meters per second.
    var speed: Double

    /// A movement without a speed or a direction is standing still.
    init(spot: Spot, next: Spot?, speed: Double) {
        let moves = speed > 0 && next != nil && next != spot
        self.spot = spot
        self.next = moves ? next : nil
        self.speed = moves ? speed : 0
    }

    static func standing(at spot: Spot) -> Movement { Movement(spot: spot, next: nil, speed: 0) }
}

/// A thin wrapper around `xcrun devicectl`, the command line tool that ships with Xcode.
enum DeviceCtl {
    struct Result {
        let ok: Bool
        let output: String
    }

    nonisolated static func run(_ args: [String]) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
                process.arguments = ["devicectl"] + args
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: Result(ok: false, output: error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: Result(ok: process.terminationStatus == 0, output: text))
            }
        }
    }

    nonisolated static func listDevices() async -> [Device] {
        let jsonURL = FileManager.default.temporaryDirectory.appendingPathComponent("replace-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: jsonURL) }
        let result = await run(["list", "devices", "--json-output", jsonURL.path, "--quiet"])
        guard result.ok,
              let data = try? Data(contentsOf: jsonURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devices = (root["result"] as? [String: Any])?["devices"] as? [[String: Any]]
        else { return [] }

        return devices.compactMap { entry in
            let hardware = entry["hardwareProperties"] as? [String: Any]
            guard hardware?["platform"] as? String == "iOS",
                  let id = entry["identifier"] as? String
            else { return nil }
            let properties = entry["deviceProperties"] as? [String: Any]
            let connection = entry["connectionProperties"] as? [String: Any]
            let state = connection?["tunnelState"] as? String
            return Device(
                id: id,
                name: properties?["name"] as? String ?? "iPhone",
                model: hardware?["marketingName"] as? String ?? "iOS",
                connected: state != nil && state != "unavailable",
                transport: Device.Transport(devicectlValue: connection?["transportType"] as? String),
                isSimulator: hardware?["reality"] as? String == "simulated"
            )
        }
        .sorted(by: Device.isListedBefore)
    }

    /// `devicectl` sometimes fails once with a transient XPC error ("remoteService was
    /// unavailable"). Retrying a couple of times makes long routes robust.
    nonisolated static func retrying(
        attempts: Int = 3,
        _ operation: () async -> Result
    ) async -> Result {
        var result = await operation()
        var remaining = attempts - 1
        while !result.ok, remaining > 0, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(700))
            result = await operation()
            remaining -= 1
        }
        return result
    }

    nonisolated static func setLocation(device: String, latitude: Double, longitude: Double) async -> Result {
        await run([
            "device", "simulate", "location", "coordinate",
            "--device", device,
            "--latitude", String(latitude),
            "--longitude", String(longitude),
        ])
    }

    /// Sets a position together with the speed and the direction that apps on the device see; a
    /// plain `coordinate` leaves both unknown. The command is meant for whole routes. Here it gets
    /// only the way to the next position, because the next step replaces it.
    nonisolated static func move(device: String, _ movement: Movement) async -> Result {
        await run(["device", "simulate", "location", "route", "--device", device] + routeArguments(for: movement))
    }

    /// Standing still must be a single point: with two points and speed 0 the device would report
    /// thousands of meters per second.
    nonisolated static func routeArguments(for movement: Movement) -> [String] {
        func text(_ spot: Spot) -> String {
            String(format: "%.7f,%.7f", locale: Locale(identifier: "en_US_POSIX"), spot.latitude, spot.longitude)
        }
        // Longer than a step takes, so the device does not go ahead of the schedule by itself.
        return ["--mode", "interval", "--interval", "2", "--speed",
                String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), movement.speed),
                "--waypoints=" + text(movement.spot)] + (movement.next.map { [text($0)] } ?? [])
    }

    nonisolated static func clearLocation(device: String) async -> Result {
        await run(["device", "simulate", "location", "clear", "--device", device])
    }
}
