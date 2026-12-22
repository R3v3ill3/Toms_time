import Foundation
import TomsTimeCore

/// Files shared by the app and its complications through the app group.
/// The app writes the place; either side may fetch and write the tides.
enum Store {
    private static let folder: URL = {
        let group = Bundle.main.object(forInfoDictionaryKey: "TTAppGroup") as? String ?? ""
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) ?? .cachesDirectory
    }()

    static var place: Place? {
        get { read("place.json") }
        set { write(newValue, "place.json") }
    }

    static var tides: TideRecord? {
        get { read("tides.json") }
        set { write(newValue, "tides.json") }
    }

    /// Brings the saved tides up to date for the saved place. Returns false if nothing could be reached.
    @discardableResult
    static func refreshTides() async -> Bool {
        guard let place else { return true }
        let saved = tides
        guard let fresh = try? await TideClient().tides(for: place, saved: saved) else { return false }
        if fresh != saved { tides = fresh }
        return true
    }

    private static func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: folder.appending(path: name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        // Readable while the watch is locked, so complications keep working.
        try? data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
