// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Copete",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CopeteCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Copete", dependencies: ["CopeteCore"]),
        .target(name: "CopeteCLI", dependencies: ["CopeteCore"]),
        // Not "copete": it would clash with "Copete" on disks that ignore case.
        .executableTarget(name: "copete-cli", dependencies: ["CopeteCLI"]),
        .testTarget(name: "CopeteTests", dependencies: ["Copete"]),
        .testTarget(name: "CopeteCLITests", dependencies: ["CopeteCLI"]),
        .testTarget(name: "CopeteCoreTests", dependencies: ["CopeteCore"]),
    ]
)
