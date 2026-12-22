set -e
sed -e 's/^@main//' -e '/^#Preview/d' watch/Widgets/TomsTimeWidgets.swift > watch/App/W.swift
cat > watch/App/G.swift <<'S'
import SwiftUI
import WidgetKit
import TomsTimeCore
struct Gallery: View {
    @Environment(Model.self) private var model
    let page = ProcessInfo.processInfo.environment["TT_PAGE"] ?? ""
    var body: some View {
        let s = Snapshot(at: .now, place: model.place, tides: model.tides), x = Snapshot.sample()
        if page == "tide" { TidePage(snapshot: s, tides: model.tides) }
        else if page == "about" { AboutPage() }
        else if page == "widgets" {
            VStack(spacing: 6) {
                ForEach([0, 1], id: \.self) { i in
                    DialWidgetView(snapshot: i == 0 ? s : x).padding(6).frame(width: 191, height: 81).background(.white.opacity(0.1), in: .rect(cornerRadius: 14))
                }
                HStack {
                    SmallView(count: s.sun, level: s.sun?.progress ?? 0, color: Palette.sky(s.sun), symbol: "sun.max.fill").frame(width: 50, height: 50)
                    SmallView(count: x.tide, level: x.tide?.waterLevel ?? 0, color: Palette.tide, symbol: "water.waves.and.arrow.up").frame(width: 50, height: 50)
                }
            }
        } else if page == "formats", let c = s.sun {
            let r = c.previous.date..<c.next.date, d = TimeDataSource<Date>.currentDate
            VStack(alignment: .leading) {
                Text(d, format: .timer(countingDownIn: r, showsHours: true, maxFieldCount: 2))
                Text(d, format: .timer(countingDownIn: r, showsHours: true, maxFieldCount: 2, maxPrecision: .seconds(1)))
                Text(d, format: .timer(countingDownIn: r, showsHours: true, maxFieldCount: 3, maxPrecision: .seconds(60)))
                Text(d, format: .offset(to: c.next.date, allowedFields: [.hour, .minute], maxFieldCount: 2, sign: .never))
                Text(timerInterval: r.lowerBound...r.upperBound, countsDown: true)
                Gauge(value: 0.4) { Image(systemName: "sun.max.fill") } currentValueLabel: {
                    Text(timerInterval: r.lowerBound...r.upperBound, countsDown: true).monospacedDigit().minimumScaleFactor(0.3).lineLimit(1)
                }.gaugeStyle(.accessoryCircular)
            }.font(.footnote)
        } else { RootView() }
    }
}
S
sed -i '' 's/RootView()/Gallery()/' watch/App/TomsTimeApp.swift
xcodebuild -project watch/TomsTime.xcodeproj -scheme TomsTimeWatch -destination "generic/platform=watchOS Simulator" -derivedDataPath build CODE_SIGNING_ALLOWED=NO build > g.log || { grep error: g.log; exit 1; }
id=$(xcrun simctl list devices available | grep -m1 "Ultra" | grep -oE '[0-9A-F-]{36}')
xcrun simctl bootstatus $id -b > /dev/null
xcrun simctl install $id build/Build/Products/Debug-watchsimulator/TomsTimeWatch.app
b=app.vercel.tomstime.watchkitapp
for pg in main tide widgets formats; do
  SIMCTL_CHILD_TT_PAGE=$pg SIMCTL_CHILD_TT_PLACE="-28.15,153.50,Coolangatta" xcrun simctl launch --terminate-running-process $id $b
  sleep 8
  xcrun simctl io $id screenshot $pg.png
  echo "IMG $pg"; base64 -b 3000 -i $pg.png | sed 's/^/B64 /'; echo "END $pg"
done
