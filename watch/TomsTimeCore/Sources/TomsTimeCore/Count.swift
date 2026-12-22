import Foundation

public enum EventKind: String, Codable, Sendable {
    case sunrise, sunset, high, low

    public var name: String {
        switch self {
        case .sunrise: return "Sunrise"
        case .sunset: return "Sunset"
        case .high: return "High tide"
        case .low: return "Low tide"
        }
    }
}

/// A sunrise, sunset, high tide or low tide. `height` is metres from mean sea level, tides only.
public struct ClockEvent: Codable, Equatable, Sendable {
    public var date: Date
    public var kind: EventKind
    public var height: Double?

    public init(date: Date, kind: EventKind, height: Double? = nil) {
        self.date = date
        self.kind = kind
        self.height = height
    }
}

/// Where the count stands between two events: up from the last one until the midpoint, then down to the next.
public struct Count: Equatable, Sendable {
    public let previous: ClockEvent
    public let next: ClockEvent
    /// 0 at the previous event, 1 at the next.
    public let progress: Double
    /// Seconds shown on the counter.
    public let value: TimeInterval
    public let isCountingUp: Bool

    public var midpoint: Date {
        previous.date.addingTimeInterval(next.date.timeIntervalSince(previous.date) / 2)
    }

    /// `events` must be sorted by date. Nil when `now` is not between two different kinds of event.
    public init?(at now: Date, events: [ClockEvent]) {
        guard let i = events.firstIndex(where: { $0.date > now }), i > 0,
              events[i - 1].kind != events[i].kind else { return nil }
        previous = events[i - 1]
        next = events[i]
        let gone = now.timeIntervalSince(previous.date)
        let left = next.date.timeIntervalSince(now)
        isCountingUp = gone < left
        value = isCountingUp ? gone : left
        progress = gone / (gone + left)
    }

    /// "5:03:09", or "5:03" without seconds.
    public func text(seconds: Bool = true) -> String {
        let s = Int(value)
        let hm = String(format: "%d:%02d", s / 3600, s % 3600 / 60)
        return seconds ? hm + String(format: ":%02d", s % 60) : hm
    }

    public var caption: String {
        isCountingUp ? "since \(previous.kind.name.lowercased())" : "to \(next.kind.name.lowercased())"
    }
}

extension Count {
    /// For a tide count: is the water coming in?
    public var isRising: Bool { next.kind == .high }

    /// For a tide count: 0 at low water, 1 at high. Tides move roughly as a cosine between turning points.
    public var waterLevel: Double {
        let part = (1 - cos(.pi * progress)) / 2
        return isRising ? part : 1 - part
    }

    public var highTide: ClockEvent { isRising ? next : previous }
    public var lowTide: ClockEvent { isRising ? previous : next }
}
