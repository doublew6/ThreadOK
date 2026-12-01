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
        .testTarget(name: "AcceptanceCoreTests", dependencies: ["AcceptanceCore"])
    ]
)
