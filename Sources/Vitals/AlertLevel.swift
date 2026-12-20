import Foundation

enum AlertLevel: Int, Comparable, Sendable {
    case normal, warm, hot

    static let warmDegrees = 40.0
    static let hotDegrees = 45.0
    private static let hysteresis = 1.0

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    static func battery(temperature: Double?, previous: Self) -> Self {
        guard let temperature, temperature.isFinite else { return .normal }
        if temperature >= hotDegrees || (previous == .hot && temperature > hotDegrees - hysteresis) {
            return .hot
        }
        if temperature >= warmDegrees || (previous >= .warm && temperature > warmDegrees - hysteresis) {
            return .warm
        }
        return .normal
    }

    static func evaluate(battery: Self, thermalState: ProcessInfo.ThermalState) -> Self {
        switch thermalState {
        case .critical: return .hot
        case .serious: return max(.warm, battery)
        default: return battery
        }
    }
}

struct BatteryAlert {
    private(set) var level: AlertLevel = .normal
    private var consecutiveMisses = 0
    private static let toleratedMisses = 3

    mutating func update(temperature: Double?) -> AlertLevel {
        if let temperature, temperature.isFinite {
            consecutiveMisses = 0
            level = AlertLevel.battery(temperature: temperature, previous: level)
        } else if consecutiveMisses < Self.toleratedMisses {
            consecutiveMisses += 1
        } else {
            level = .normal
        }
        return level
    }
}

/// Decides when a heat alert should become a notification: only when the level rises, and never twice
/// for the same level within `cooldown`, so a temperature hovering around a threshold cannot spam.
struct HeatNotificationPolicy {
    static let cooldown: TimeInterval = 30 * 60

    private var previous: AlertLevel = .normal
    private var lastSent: [AlertLevel: Date] = [:]

    mutating func level(after level: AlertLevel, at date: Date) -> AlertLevel? {
        defer { previous = level }
        guard level > previous, level > .normal else { return nil }
        if let sent = lastSent[level], date.timeIntervalSince(sent) < Self.cooldown { return nil }
        lastSent[level] = date
        return level
    }
}
