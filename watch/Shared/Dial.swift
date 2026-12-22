import SwiftUI
import TomsTimeCore
import WidgetKit

/// The web page's Classic colours, set on black as watch screens are.
enum Palette {
    static let day = Color(red: 1.0, green: 0.70, blue: 0.28)
    static let night = Color(red: 0.73, green: 0.78, blue: 1.0)
    static let tide = Color(red: 0.37, green: 0.83, blue: 0.88)

    static func sky(_ sun: Count?) -> Color { sun?.previous.kind == .sunset ? night : day }
}

extension Double {
    /// "+0.8 m", as on the web page.
    var metres: String { (self < 0 ? "−" : "+") + String(format: "%.1f m", abs(self)) }
}

extension Date {
    var clock: String { formatted(date: .omitted, time: .shortened) }
}

/// A half circle sitting on the bottom edge, drawn left to right.
struct SkyArc: Shape {
    var progress: Double = 1
    var inset: CGFloat = 0

    static func radius(in rect: CGRect, inset: CGFloat) -> CGFloat { min(rect.width / 2, rect.height) - inset }

    static func point(_ progress: Double, in rect: CGRect, inset: CGFloat) -> CGPoint {
        let r = radius(in: rect, inset: inset), a = Double.pi * progress
        return CGPoint(x: rect.midX - r * cos(a), y: rect.maxY - r * sin(a))
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.addArc(center: CGPoint(x: rect.midX, y: rect.maxY), radius: Self.radius(in: rect, inset: inset),
                     startAngle: .degrees(180), endAngle: .degrees(180 + 180 * progress), clockwise: false)
        }
    }
}

/// The sun's arc with the tide as a water level beneath it.
struct Dial: View {
    let snapshot: Snapshot
    var line: CGFloat = 6

    var body: some View {
        let sky = Palette.sky(snapshot.sun)
        let inset = line * 1.3
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            ZStack {
                if let tide = snapshot.tide {
                    water(tide, in: rect, inset: inset + line * 1.8)
                }
                SkyArc(inset: inset)
                    .stroke(sky.opacity(0.28), style: StrokeStyle(lineWidth: line, lineCap: .round))
                if let sun = snapshot.sun {
                    SkyArc(progress: sun.progress, inset: inset)
                        .stroke(sky, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .widgetAccentable()
                    Circle()
                        .fill(sky)
                        .stroke(.black, lineWidth: line * 0.3)
                        .frame(width: line * 2.4, height: line * 2.4)
                        .position(SkyArc.point(sun.progress, in: rect, inset: inset))
                        .widgetAccentable()
                }
            }
        }
        .aspectRatio(2, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func water(_ tide: Count, in rect: CGRect, inset: CGFloat) -> some View {
        let r = SkyArc.radius(in: rect, inset: inset)
        // Never quite empty or full, so low and high water both still read as water.
        let top = rect.maxY - r * (0.12 + 0.72 * tide.waterLevel)
        return Rectangle()
            .fill(Palette.tide.opacity(0.4))
            .overlay(alignment: .top) { Rectangle().fill(Palette.tide).frame(height: max(1.5, line / 3)) }
            .frame(height: rect.maxY - top)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .clipShape(SkyArc(inset: inset))
    }
}
