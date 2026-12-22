import Foundation

/// Sunrise and sunset from latitude and longitude. Same method as the web page (and the SunCalc library).
public enum Sun {
    /// Times for the solar day nearest `date`. Nil when the sun stays up or down all day.
    static func times(near date: Date, latitude: Double, longitude: Double) -> (rise: Date, set: Date)? {
        let rad = Double.pi / 180, j1970 = 2440588.0, j2000 = 2451545.0, j0 = 0.0009
        let tilt = rad * 23.4397
        let lw = rad * -longitude, phi = rad * latitude
        let d = date.timeIntervalSince1970 / 86400 - 0.5 + j1970 - j2000
        let n = (d - j0 - lw / (2 * .pi)).rounded()
        let ds = j0 + lw / (2 * .pi) + n
        let m = rad * (357.5291 + 0.98560028 * ds)
        let c = rad * (1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m))
        let l = m + c + rad * 102.9372 + .pi
        let declination = asin(sin(l) * sin(tilt))
        func transit(_ x: Double) -> Double { j2000 + x + 0.0053 * sin(m) - 0.0069 * sin(2 * l) }

        let cosine = (sin(-0.833 * rad) - sin(phi) * sin(declination)) / (cos(phi) * cos(declination))
        guard abs(cosine) <= 1 else { return nil }
        let w = acos(cosine)
        let noon = transit(ds)
        let set = transit(j0 + (w + lw) / (2 * .pi) + n)
        let rise = noon - (set - noon)
        func toDate(_ j: Double) -> Date { Date(timeIntervalSince1970: (j + 0.5 - j1970) * 86400) }
        return (toDate(rise), toDate(set))
    }

    /// Sunrises and sunsets around `date`, covering at least the ones either side of it, plus `days` more days.
    public static func events(around date: Date, latitude: Double, longitude: Double, days: Int = 1) -> [ClockEvent] {
        (-1...max(1, days)).flatMap { k -> [ClockEvent] in
            guard let t = times(near: date.addingTimeInterval(Double(k) * 86400), latitude: latitude, longitude: longitude)
            else { return [] }
            return [ClockEvent(date: t.rise, kind: .sunrise), ClockEvent(date: t.set, kind: .sunset)]
        }.sorted { $0.date < $1.date }
    }
}
