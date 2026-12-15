import Foundation

/// What a status message means. Each kind has its own symbol, so an error never looks like
/// success, even though all symbols share the color of the app.
enum StatusKind: Equatable {
    case info, ready, running, paused, success, warning, error

    /// SF Symbol shown before the message; nil shows a small neutral dot.
    var symbol: String? {
        switch self {
        case .info: nil
        case .ready, .success: "checkmark.circle.fill"
        case .running: "location.circle.fill"
        case .paused: "pause.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.circle.fill"
        }
    }
}
