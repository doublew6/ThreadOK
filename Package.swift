// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CodexAcceptance",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CodexAcceptance", targets: ["CodexAcceptance"])
    ],
    targets: [
        .target(name: "AcceptanceCore"),
        .executableTarget(name: "CodexAcceptance", dependencies: ["AcceptanceCore"]),
        .executableTarget(
            name: "OrbitLauncher",
            path: "packaging",
            exclude: ["Acceptance.png", "Info.plist", "OrbitLauncher.plist"]
        ),
        .testTarget(name: "AcceptanceCoreTests", dependencies: ["AcceptanceCore"]),
        .testTarget(name: "OrbitLauncherTests", dependencies: ["OrbitLauncher"])
    ]
)
