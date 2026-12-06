// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SirisKit",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "SirisKit", targets: ["SirisKit"])],
    targets: [
        .target(name: "SirisKit"),
        .testTarget(name: "SirisKitTests", dependencies: ["SirisKit"]),
    ]
)
