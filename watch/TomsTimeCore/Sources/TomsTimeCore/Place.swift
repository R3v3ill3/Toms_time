import Foundation

public struct Place: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var name: String
    public var updated: Date

    public init(latitude: Double, longitude: Double, name: String = "", updated: Date = Date()) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
        self.updated = updated
    }

    /// Snapped to a 0.05 degree grid (about 5 km), written exactly as the web page writes it,
    /// so watches and browsers share the same cached answer from the server.
    public var gridQuery: String {
        func snap(_ x: Double) -> String {
            let v = (x * 20 + 0.5).rounded(.down) / 20 // JavaScript's Math.round
            return String(format: "%.2f", v == 0 ? 0 : v)
        }
        return "lat=\(snap(latitude))&lng=\(snap(longitude))"
    }
}
