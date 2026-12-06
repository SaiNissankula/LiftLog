// swift-tools-version: 6.2
// LiftLogKit: the data model shared by the iPhone app (which compiles these files directly)
// and the Mac routine builder (which uses this package). One copy keeps iCloud data compatible.
import PackageDescription

let package = Package(
    name: "LiftLogKit",
    platforms: [.iOS("27.1"), .macOS("27.0"), .watchOS("27.0")],
    products: [
        .library(name: "LiftLogKit", targets: ["LiftLogKit"]),
    ],
    targets: [
        .target(
            name: "LiftLogKit",
            path: "LiftLogKit/Sources/LiftLogKit",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "LiftLogKitTests",
            dependencies: ["LiftLogKit"],
            path: "LiftLogKit/Tests/LiftLogKitTests",
            // StoreSafetyTests reads and can update these fixtures in the source tree.
            exclude: ["Fixtures"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
