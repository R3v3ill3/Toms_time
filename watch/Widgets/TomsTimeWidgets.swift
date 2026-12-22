import SwiftUI
import TomsTimeCore
import WidgetKit

@main
struct TomsTimeWidgets: WidgetBundle {
    var body: some Widget {
        DialWidget()
        SunWidget()
        TideWidget()
    }
}

// MARK: Timeline

struct Entry: TimelineEntry {
    let snapshot: Snapshot
    var date: Date { snapshot.date }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(snapshot: .sample()) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let place = Store.place
        let real = Snapshot(at: Date(), place: place, tides: Store.tides)
        completion(Entry(snapshot: context.isPreview && place == nil ? .sample() : real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let reached = await Store.refreshTides()
            let now = Date()
            let line = Snapshot.timeline(from: now, place: Store.place, tides: Store.tides)
            // 24 hours are handed over at once; ask again well before they run out, or soon after a failed fetch.
            let again = now.addingTimeInterval(reached ? 12 * 3600 : 1800)
            completion(Timeline(entries: line.map(Entry.init), policy: .after(again)))
        }
    }
}

// MARK: Pieces

/// A counter that ticks by itself between timeline entries, as "5:03:09".
/// `short` drops the seconds while there are hours to show.
func ticker(_ count: Count, short: Bool = false) -> Text {
    let range = count.previous.date..<count.next.date
    // Leave maxPrecision alone: at a minute watchOS switches to words ("1 hour") that do not fit.
    let fields = short ? 2 : 3
    let text = count.isCountingUp
        ? Text(TimeDataSource<Date>.currentDate, format: .timer(countingUpIn: range, showsHours: true, maxFieldCount: fields))
        : Text(TimeDataSource<Date>.currentDate, format: .timer(countingDownIn: range, showsHours: true, maxFieldCount: fields))
    return text.monospacedDigit()
}

struct Arrow: View {
    let up: Bool
    var body: some View { Image(systemName: up ? "arrow.up" : "arrow.down") }
}

/// The round, corner and inline shapes, shared by the sun and tide complications.
struct SmallView: View {
    @Environment(\.widgetFamily) private var family
    let count: Count?
    let level: Double
    let color: Color
    let symbol: String

    var body: some View {
        if let count {
            switch family {
            case .accessoryInline:
                Label { ticker(count, short: true) + Text(" \(count.caption)") } icon: { Image(systemName: symbol) }
            case .accessoryCorner:
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(color)
                    .widgetAccentable()
                    .widgetLabel {
                        Gauge(value: level) { Text(count.caption) } currentValueLabel: { ticker(count, short: true) }
                            .tint(color)
                    }
            default:
                Gauge(value: level) {
                    Image(systemName: symbol)
                } currentValueLabel: {
                    ticker(count, short: true).minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircular)
                .tint(color)
                .widgetAccentable()
            }
        } else {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }
}

// MARK: Complications

/// The large one for the middle of Modular Ultra.
struct DialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dial", provider: Provider()) { entry in
            DialWidgetView(snapshot: entry.snapshot).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Tom’s Time")
        .description("The sun counter with the sun and tide dial.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct DialWidgetView: View {
    let snapshot: Snapshot

    var body: some View {
        if snapshot.place == nil {
            Text("Open Tom’s Time to set your location").font(.footnote)
        } else {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    if let sun = snapshot.sun {
                        ticker(sun)
                            .lineLimit(1)
                            .font(.system(size: 23, weight: .semibold, design: .rounded))
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(Palette.sky(sun))
                            .widgetAccentable()
                        Text(sun.caption).font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("No sunrise or sunset today").font(.caption2)
                    }
                    if let tide = snapshot.tide {
                        HStack(spacing: 3) {
                            Arrow(up: tide.isRising)
                            Text("\(tide.next.kind == .high ? "High" : "Low") \(tide.next.date.clock)")
                                .minimumScaleFactor(0.7)
                        }
                        .font(.caption2)
                        .foregroundStyle(Palette.tide)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                Dial(snapshot: snapshot, line: 5).frame(maxWidth: 76)
            }
        }
    }
}

struct SunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "sun", provider: Provider()) { entry in
            let sun = entry.snapshot.sun
            SmallView(count: sun, level: sun?.progress ?? 0, color: Palette.sky(sun),
                      symbol: sun?.previous.kind == .sunset ? "moon.fill" : "sun.max.fill")
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Sun counter")
        .description("Time since or until sunrise or sunset.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tide", provider: Provider()) { entry in
            let tide = entry.snapshot.tide
            SmallView(count: tide, level: tide?.waterLevel ?? 0, color: Palette.tide,
                      symbol: tide.map { $0.isRising ? "water.waves.and.arrow.up" : "water.waves.and.arrow.down" } ?? "water.waves")
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Tide counter")
        .description("Water level, and time since or until high or low tide.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

#Preview("Dial", as: .accessoryRectangular) { DialWidget() } timeline: { Entry(snapshot: .sample()) }
#Preview("Sun", as: .accessoryCircular) { SunWidget() } timeline: { Entry(snapshot: .sample()) }
#Preview("Tide", as: .accessoryCorner) { TideWidget() } timeline: { Entry(snapshot: .sample()) }
