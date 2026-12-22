import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The saved answer for one spot. `events` is empty when the spot has no tides.
public struct TideRecord: Codable, Equatable, Sendable {
    public var spot: String
    public var fetched: Date
    public var events: [ClockEvent]
    public var provider: String
    public var station: String
    /// True for the coarse backup model, which can be an hour or so out.
    public var isApproximate: Bool

    public init(spot: String, fetched: Date, events: [ClockEvent], provider: String, station: String = "", isApproximate: Bool = false) {
        self.spot = spot
        self.fetched = fetched
        self.events = events
        self.provider = provider
        self.station = station
        self.isApproximate = isApproximate
    }

    public var hasTides: Bool { !events.isEmpty }

    func covers(_ date: Date) -> Bool { (events.last?.date ?? .distantPast) > date }

    /// The TidesAtlas plan allows 25 requests a day for all users together, so a good answer is kept
    /// until it covers less than three days ahead, and then retried at most hourly.
    public func needsRefresh(for place: Place, at now: Date) -> Bool {
        if spot != place.gridQuery { return true }
        let age = now.timeIntervalSince(fetched)
        if !hasTides { return age > 86400 }
        if isApproximate { return age > 3 * 3600 }
        return !covers(now.addingTimeInterval(3 * 86400)) && age > 3600
    }
}

public struct TideClient: Sendable {
    public typealias Loader = @Sendable (URL) async throws -> (data: Data, status: Int)
    struct Failure: Error {}

    let site: String
    let load: Loader

    public init(site: String = "https://tomstime.vercel.app", load: @escaping Loader = TideClient.network) {
        self.site = site
        self.load = load
    }

    public static let network: Loader = { url in
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Our own server first, then a still-useful saved answer, then the Open-Meteo backup model.
    /// Throws only when nothing could be reached.
    public func tides(for place: Place, saved: TideRecord?, now: Date = Date()) async throws -> TideRecord {
        let saved = saved?.spot == place.gridQuery ? saved : nil
        if let saved, !saved.needsRefresh(for: place, at: now) { return saved }

        if let fresh = try? await fromServer(place, now: now), fresh.covers(now) { return fresh }
        if var saved, !saved.isApproximate, saved.covers(now.addingTimeInterval(6 * 3600)) {
            saved.fetched = now // wait an hour before asking again
            return saved
        }
        return try await fromBackup(place, now: now)
    }

    func fromServer(_ place: Place, now: Date) async throws -> TideRecord {
        struct Answer: Decodable {
            struct Station: Decodable { var name: String? }
            struct Extreme: Decodable { var t: Double; var h: Double; var type: String }
            var kind: String?
            var provider: String?
            var station: Station?
            var extremes: [Extreme]
        }
        guard let url = URL(string: "\(site)/api/tides?v=3&\(place.gridQuery)") else { throw Failure() }
        let (data, status) = try await load(url)
        guard status == 200 else { throw Failure() }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let events = answer.extremes.compactMap { e in
            EventKind(rawValue: e.type).map { ClockEvent(date: Date(timeIntervalSince1970: e.t / 1000), kind: $0, height: e.h) }
        }
        guard events.count >= 2 else { throw Failure() }
        return TideRecord(spot: place.gridQuery, fetched: now, events: events, provider: answer.provider ?? "",
                          station: answer.kind == "station" ? answer.station?.name ?? "" : "")
    }

    func fromBackup(_ place: Place, now: Date) async throws -> TideRecord {
        struct Answer: Decodable {
            struct Hourly: Decodable { var time: [Double]; var sea_level_height_msl: [Double?] }
            var hourly: Hourly?
        }
        let spot = String(format: "latitude=%.4f&longitude=%.4f", place.latitude, place.longitude)
        guard let url = URL(string: "https://marine-api.open-meteo.com/v1/marine?\(spot)&hourly=sea_level_height_msl&timeformat=unixtime&past_days=2&forecast_days=8")
        else { throw Failure() }
        let (data, status) = try await load(url)
        // 400 is how Open-Meteo says it has nothing for this spot; anything else is a real failure.
        guard status == 200 || status == 400 else { throw Failure() }
        let hourly = status == 200 ? try JSONDecoder().decode(Answer.self, from: data).hourly : nil
        let events = Self.extremes(times: hourly?.time ?? [], heights: hourly?.sea_level_height_msl ?? [])
        return TideRecord(spot: place.gridQuery, fetched: now, events: events.count >= 2 ? events : [],
                          provider: "Open-Meteo", isApproximate: true)
    }

    /// High and low tides from an hourly series: turning points, refined between samples with a parabola.
    /// `times` are seconds since 1970.
    static func extremes(times: [Double], heights: [Double?]) -> [ClockEvent] {
        var out: [ClockEvent] = []
        let count = min(times.count, heights.count)
        guard count > 2 else { return [] }
        for i in 1..<(count - 1) {
            guard let a = heights[i - 1], let b = heights[i], let c = heights[i + 1] else { continue }
            let kind: EventKind
            if b >= a && b > c { kind = .high } else if b <= a && b < c { kind = .low } else { continue }
            let den = a - 2 * b + c
            let offset = den == 0 ? 0 : 0.5 * (a - c) / den
            let height = b - 0.25 * (a - c) * offset
            let event = ClockEvent(date: Date(timeIntervalSince1970: times[i] + offset * (times[i + 1] - times[i])),
                                   kind: kind, height: height)
            if let last = out.last, last.kind == kind {
                if (kind == .high) == (height > last.height ?? 0) { out[out.count - 1] = event }
            } else {
                out.append(event)
            }
        }
        return out
    }
}
