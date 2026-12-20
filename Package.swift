// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BrewShelf",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BrewShelf"),
        .testTarget(name: "BrewShelfTests", dependencies: ["BrewShelf"])
    ]
)
