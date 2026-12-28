// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ShadowPlayCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [.library(name: "ShadowPlayCore", targets: ["ShadowPlayCore"])],
    dependencies: [.package(url: "https://github.com/misramayank/gamecore", branch: "main")],
    targets: [
        .target(name: "ShadowPlayCore", dependencies: [.product(name: "GameCore", package: "gamecore")]),
        .testTarget(name: "ShadowPlayCoreTests", dependencies: ["ShadowPlayCore"])
    ]
)
