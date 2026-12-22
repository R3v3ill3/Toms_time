import XCTest
@testable import TomsTimeCore

/// `web-reference.json` holds answers from the web page's own JavaScript, so the two stay in step.
struct Reference: Decodable {
    struct State: Decodable { var prev: Double; var prevType: String; var next: Double; var up: Bool; var value: Double; var progress: Double }
    struct SunCase: Decodable { var lat: Double; var lng: Double; var now: Double; var state: State? }
    struct Extreme: Decodable { var t: Double; var h: Double; var type: String }
    struct Series: Decodable { var t: [Double]; var h: [Double?]; var extremes: [Extreme] }
    var sun: [SunCase]
    var series: Series

    static func load() throws -> Reference {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "web-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }
}

/// Answers from a table and remembers which addresses were asked for.
final class FakeNetwork: @unchecked Sendable {
    var asked: [String] = []
    let answers: [(match: String, status: Int, body: String)]
    init(_ answers: [(match: String, status: Int, body: String)]) { self.answers = answers }
    var client: TideClient {
        TideClient(site: "https://site") { url in
            self.asked.append(url.absoluteString)
            guard let a = self.answers.first(where: { url.absoluteString.contains($0.match) }) else { throw URLError(.notConnectedToInternet) }
            return (Data(a.body.utf8), a.status)
        }
    }
}

final class CoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_900_000)
    let place = Place(latitude: -28.1512, longitude: 153.4988, name: "Coolangatta")

    func record(days: Double, age: TimeInterval = 7200, approximate: Bool = false) -> TideRecord {
        let events = stride(from: -6.2, to: days * 24, by: 6.2).enumerated().map { i, h in
            ClockEvent(date: now.addingTimeInterval(h * 3600), kind: i % 2 == 0 ? .low : .high, height: i % 2 == 0 ? -0.5 : 0.8)
        }
        return TideRecord(spot: place.gridQuery, fetched: now.addingTimeInterval(-age), events: events, provider: "TidesAtlas", isApproximate: approximate)
    }

    func serverBody(days: Int = 13) -> String {
        let items = (0..<(days * 4)).map { i in
            "{\"t\":\((now.timeIntervalSince1970 - 3600 + Double(i) * 22320) * 1000),\"h\":0.\(i % 9),\"type\":\"\(i % 2 == 0 ? "high" : "low")\"}"
        }
        return "{\"kind\":\"point\",\"provider\":\"TidesAtlas\",\"station\":{\"name\":\"\",\"distance\":null},\"extremes\":[\(items.joined(separator: ","))]}"
    }

    // MARK: Same answers as the web page

    func testSunMatchesWebPage() throws {
        for c in try Reference.load().sun {
            let at = Date(timeIntervalSince1970: c.now / 1000)
            let count = Count(at: at, events: Sun.events(around: at, latitude: c.lat, longitude: c.lng))
            guard let want = c.state else { XCTAssertNil(count, "\(c.lat)"); continue }
            let got = try XCTUnwrap(count, "\(c.lat)")
            XCTAssertEqual(got.previous.date.timeIntervalSince1970, want.prev / 1000, accuracy: 0.01)
            XCTAssertEqual(got.next.date.timeIntervalSince1970, want.next / 1000, accuracy: 0.01)
            XCTAssertEqual(got.previous.kind.rawValue, want.prevType)
            XCTAssertEqual(got.isCountingUp, want.up)
            XCTAssertEqual(got.value, want.value / 1000, accuracy: 0.01)
            XCTAssertEqual(got.progress, want.progress, accuracy: 1e-6)
        }
    }

    func testBackupTideExtremesMatchWebPage() throws {
        let series = try Reference.load().series
        let got = TideClient.extremes(times: series.t.map { $0 / 1000 }, heights: series.h)
        XCTAssertEqual(got.count, series.extremes.count)
        for (g, w) in zip(got, series.extremes) {
            XCTAssertEqual(g.date.timeIntervalSince1970, w.t / 1000, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(g.height), w.h, accuracy: 1e-9)
            XCTAssertEqual(g.kind.name.lowercased(), w.type)
        }
    }

    func testGridMatchesWebPage() {
        XCTAssertEqual(place.gridQuery, "lat=-28.15&lng=153.50")
        XCTAssertEqual(Place(latitude: -0.01, longitude: 0.01).gridQuery, "lat=0.00&lng=0.00")
        XCTAssertEqual(Place(latitude: -28.125, longitude: 153.125).gridQuery, "lat=-28.10&lng=153.15")
    }

    // MARK: Counting

    func testCountsUpThenDown() throws {
        let events = [ClockEvent(date: now, kind: .low, height: -0.5), ClockEvent(date: now.addingTimeInterval(21600), kind: .high, height: 0.8)]
        let start = try XCTUnwrap(Count(at: now, events: events))
        XCTAssertEqual(start.text(), "0:00:00")
        XCTAssertEqual(start.waterLevel, 0, accuracy: 1e-9)
        let early = try XCTUnwrap(Count(at: now.addingTimeInterval(3661), events: events))
        XCTAssertEqual(early.text(), "1:01:01")
        XCTAssertEqual(early.caption, "since low tide")
        let middle = try XCTUnwrap(Count(at: early.midpoint, events: events))
        XCTAssertFalse(middle.isCountingUp)
        XCTAssertEqual(middle.waterLevel, 0.5, accuracy: 1e-9)
        let late = try XCTUnwrap(Count(at: now.addingTimeInterval(21600 - 125), events: events))
        XCTAssertEqual(late.text(seconds: false), "0:02")
        XCTAssertEqual(late.caption, "to high tide")
        XCTAssertNil(Count(at: now.addingTimeInterval(21600), events: events))
        XCTAssertNil(Count(at: now.addingTimeInterval(-1), events: events))
    }

    func testTimelineTurnsOnTime() throws {
        let tides = record(days: 5)
        let line = Snapshot.timeline(from: now, place: place, tides: tides)
        XCTAssertEqual(line.map(\.date), line.map(\.date).sorted())
        XCTAssertEqual(line.first?.date, now)
        XCTAssertLessThan(line.count, 125)
        for s in line { XCTAssertNotNil(s.sun); XCTAssertNotNil(s.tide) }
        // Direction and target hold from each entry right up to the next, so the ticking text is never wrong between them.
        for (a, b) in zip(line, line.dropFirst()) {
            let justBefore = Snapshot(at: b.date.addingTimeInterval(-0.01), place: place, tides: tides)
            XCTAssertEqual(a.sun?.isCountingUp, justBefore.sun?.isCountingUp)
            XCTAssertEqual(a.sun?.next, justBefore.sun?.next)
            XCTAssertEqual(a.tide?.isCountingUp, justBefore.tide?.isCountingUp)
            XCTAssertEqual(a.tide?.next, justBefore.tide?.next)
        }
    }

    func testSnapshotIgnoresTidesFromAnotherSpot() {
        XCTAssertNil(Snapshot(at: now, place: Place(latitude: -33.87, longitude: 151.21), tides: record(days: 5)).tide)
        XCTAssertNil(Snapshot(at: now, place: nil, tides: nil).sun)
    }

    // MARK: Fetching tides

    func testGoodSavedAnswerAsksNobody() async throws {
        let net = FakeNetwork([])
        let saved = record(days: 5)
        let got = try await net.client.tides(for: place, saved: saved, now: now)
        XCTAssertEqual(got, saved)
        XCTAssertEqual(net.asked, [])
    }

    func testServerAnswerIsUsed() async throws {
        let net = FakeNetwork([("site/api/tides", 200, serverBody())])
        let got = try await net.client.tides(for: place, saved: record(days: 2), now: now)
        XCTAssertEqual(net.asked, ["https://site/api/tides?v=3&lat=-28.15&lng=153.50"])
        XCTAssertEqual(got.provider, "TidesAtlas")
        XCTAssertFalse(got.isApproximate)
        XCTAssertFalse(got.needsRefresh(for: place, at: now))
        XCTAssertNotNil(Snapshot(at: now, place: place, tides: got).tide)
    }

    func testSavedAnswerBeatsBackupAndWaitsAnHour() async throws {
        let net = FakeNetwork([("site/api/tides", 200, "{\"unavailable\":true,\"extremes\":[]}")])
        let saved = record(days: 1)
        let got = try await net.client.tides(for: place, saved: saved, now: now)
        XCTAssertEqual(got.events, saved.events)
        XCTAssertFalse(got.needsRefresh(for: place, at: now.addingTimeInterval(1800)))
        XCTAssertTrue(got.needsRefresh(for: place, at: now.addingTimeInterval(3700)))
        XCTAssertEqual(net.asked.count, 1)
    }

    func testBackupModelAndNoTides() async throws {
        let series = try Reference.load().series
        let heights = series.h.map { $0.map { String($0) } ?? "null" }.joined(separator: ",")
        let times = series.t.map { String(Int($0 / 1000)) }.joined(separator: ",")
        let backup = FakeNetwork([("site/api/tides", 404, "{}"), ("open-meteo", 200, "{\"hourly\":{\"time\":[\(times)],\"sea_level_height_msl\":[\(heights)]}}")])
        let got = try await backup.client.tides(for: place, saved: nil, now: now)
        XCTAssertTrue(got.isApproximate)
        XCTAssertEqual(got.events.count, series.extremes.count)

        let inland = FakeNetwork([("site/api/tides", 404, "{}"), ("open-meteo", 400, "{\"error\":true}")])
        let none = try await inland.client.tides(for: place, saved: nil, now: now)
        XCTAssertFalse(none.hasTides)
        XCTAssertFalse(none.needsRefresh(for: place, at: now.addingTimeInterval(3600)))
    }

    func testOfflineThrows() async {
        do {
            _ = try await FakeNetwork([]).client.tides(for: place, saved: nil, now: now)
            XCTFail("should throw")
        } catch {}
    }
}
