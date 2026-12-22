import Foundation

/// Everything a screen or complication needs to draw one moment.
public struct Snapshot: Sendable {
    public let date: Date
    public let place: Place?
    /// Nil when there is no place yet, or the sun does not rise and set there today.
    public let sun: Count?
    public let tide: Count?

    public init(at date: Date, place: Place?, tides: TideRecord?) {
        self.date = date
        self.place = place
        sun = place.flatMap { Count(at: date, events: Sun.events(around: date, latitude: $0.latitude, longitude: $0.longitude)) }
        tide = tides.flatMap { $0.spot == place?.gridQuery ? Count(at: date, events: $0.events) : nil }
    }

    /// Moments to hand to watchOS in advance: a regular step so the arc and water move,
    /// plus every turn of the sun and tide so the counters change direction on time.
    public static func timeline(from start: Date, hours: Double = 24, step: TimeInterval = 900,
                                place: Place?, tides: TideRecord?) -> [Snapshot] {
        let end = start.addingTimeInterval(hours * 3600)
        var dates = Set(stride(from: 0, to: hours * 3600, by: step).map { start.addingTimeInterval($0) })
        var series = [tides?.events ?? []]
        if let place {
            series.append(Sun.events(around: start, latitude: place.latitude, longitude: place.longitude, days: Int(hours / 24) + 1))
        }
        for events in series {
            for (a, b) in zip(events, events.dropFirst()) {
                dates.insert(a.date.addingTimeInterval(b.date.timeIntervalSince(a.date) / 2))
            }
            dates.formUnion(events.map(\.date))
        }
        return dates.filter { $0 >= start && $0 < end }.sorted().map { Snapshot(at: $0, place: place, tides: tides) }
    }

    /// Made-up but plausible data for the complication gallery and previews.
    public static func sample(at now: Date = Date()) -> Snapshot {
        let place = Place(latitude: -28.15, longitude: 153.5, name: "Coolangatta")
        let tides = TideRecord(spot: place.gridQuery, fetched: now, events: [
            ClockEvent(date: now.addingTimeInterval(-4 * 3600), kind: .low, height: -0.6),
            ClockEvent(date: now.addingTimeInterval(2.2 * 3600), kind: .high, height: 0.7),
        ], provider: "Sample")
        return Snapshot(at: now, place: place, tides: tides)
    }
}
