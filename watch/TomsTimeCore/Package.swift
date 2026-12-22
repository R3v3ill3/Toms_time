// swift-tools-version:5.9
import PackageDescription

// Sun and tide logic with no UI, so it can be tested on any machine with `swift test`.
let package = Package(
    name: "TomsTimeCore",
    platforms: [.watchOS(.v10), .macOS(.v13)],
    products: [.library(name: "TomsTimeCore", targets: ["TomsTimeCore"])],
    targets: [
        .target(name: "TomsTimeCore"),
        .testTarget(name: "TomsTimeCoreTests", dependencies: ["TomsTimeCore"], resources: [.copy("Fixtures")]),
    ]
)
