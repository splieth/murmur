// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DictatorKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "DictatorKit", targets: ["DictatorKit"])],
    targets: [
        .target(name: "DictatorKit"),
        .testTarget(name: "DictatorKitTests", dependencies: ["DictatorKit"]),
    ]
)
