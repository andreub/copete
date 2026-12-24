// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Copete",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CopeteCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Copete", dependencies: ["CopeteCore"]),
        .testTarget(name: "CopeteCoreTests", dependencies: ["CopeteCore"]),
    ]
)
