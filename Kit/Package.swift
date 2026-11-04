// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MurmurKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "MurmurKit", targets: ["MurmurKit"])],
    targets: [
        .target(name: "MurmurKit"),
        .testTarget(name: "MurmurKitTests", dependencies: ["MurmurKit"]),
    ]
)
