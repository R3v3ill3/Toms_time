import SwiftUI
import TomsTimeCore

struct RootView: View {
    @Environment(Model.self) private var model

    var body: some View {
        if model.place == nil {
            WelcomeView()
        } else {
            // One clock drives every page. With the wrist down watchOS slows it to once a minute.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let snapshot = Snapshot(at: context.date, place: model.place, tides: model.tides)
                TabView {
                    DialPage(snapshot: snapshot, tides: model.tides, seconds: context.cadence <= .seconds)
                    TidePage(snapshot: snapshot, tides: model.tides)
                    AboutPage()
                }
                .tabViewStyle(.verticalPage)
            }
        }
    }
}

struct WelcomeView: View {
    @Environment(Model.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text("Tom’s Time").font(.headline)
                Text(model.message ?? "Counts from the sun and the tide where you are.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                if model.isLocating {
                    ProgressView()
                } else {
                    Button("Use my location") { model.locate() }.tint(Palette.day)
                }
            }
        }
    }
}

/// The main screen: sun counter on top, the dial, then the tide counter.
struct DialPage: View {
    let snapshot: Snapshot
    let tides: TideRecord?
    let seconds: Bool

    var body: some View {
        VStack(spacing: 4) {
            if let sun = snapshot.sun {
                Counter(count: sun, seconds: seconds, size: 42, color: Palette.sky(sun))
            } else {
                Text("The sun does not rise and set here today.").font(.footnote).multilineTextAlignment(.center)
            }
            Dial(snapshot: snapshot, line: 8)
            if let sun = snapshot.sun {
                HStack {
                    Text(sun.previous.date.clock)
                    Spacer()
                    Text(sun.next.date.clock)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            if let tide = snapshot.tide {
                HStack(spacing: 5) {
                    Image(systemName: tide.isRising ? "arrow.up" : "arrow.down")
                    Text(tide.text(seconds: false)).monospacedDigit().bold()
                    Text(tide.caption)
                }
                .font(.footnote)
                .foregroundStyle(Palette.tide)
                .accessibilityElement(children: .combine)
            } else {
                Text(tideMessage(tides)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 14)
        .ignoresSafeArea(edges: .bottom)
    }
}

struct TidePage: View {
    let snapshot: Snapshot
    let tides: TideRecord?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let tide = snapshot.tide, let tides {
                    Text(tide.isRising ? "Tide is rising" : "Tide is falling")
                        .font(.headline)
                        .foregroundStyle(Palette.tide)
                    ForEach(tides.events.filter { $0.date > snapshot.date }.prefix(8), id: \.date) { event in
                        HStack {
                            Image(systemName: event.kind == .high ? "water.waves.and.arrow.up" : "water.waves.and.arrow.down")
                                .foregroundStyle(Palette.tide)
                            VStack(alignment: .leading) {
                                Text(event.kind.name)
                                Text(event.date, format: .dateTime.weekday().hour().minute())
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let height = event.height { Text(height.metres).monospacedDigit() }
                        }
                        .font(.footnote)
                        .accessibilityElement(children: .combine)
                    }
                    if tides.isApproximate {
                        Text("Approximate tides from a backup model. Times can be an hour or so out.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(tideMessage(tides)).font(.footnote)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }
}

struct AboutPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let place = model.place {
                    Text(place.name.isEmpty ? "Your location" : place.name).font(.headline)
                    Text(String(format: "%.2f, %.2f", place.latitude, place.longitude)).font(.caption2).foregroundStyle(.secondary)
                }
                Button(model.isLocating ? "Finding you" : "Update location") { model.locate() }
                    .disabled(model.isLocating)
                if let message = model.message { Text(message).font(.caption2) }
                if let tides = model.tides, tides.hasTides {
                    Text("Tide data: \(tides.provider)" + (tides.station.isEmpty ? "" : ", \(tides.station.capitalized)")).font(.caption2)
                }
                Text("Heights are in metres from mean sea level. Not for navigation.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }
}

struct Counter: View {
    let count: Count
    let seconds: Bool
    let size: CGFloat
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: count.isCountingUp ? "arrow.up" : "arrow.down").font(.system(size: size * 0.4, weight: .bold))
                Text(count.text(seconds: seconds))
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .foregroundStyle(color)
            Text(count.caption).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private func tideMessage(_ tides: TideRecord?) -> String {
    tides?.hasTides == false ? "No tides near here" : "No tide data yet"
}
