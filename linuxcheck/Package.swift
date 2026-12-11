// swift-tools-version:5.9
// Linux check only: compiles the Foundation-only app core (TendonAR/Core, symlinked) and runs the DXF/Project
// unit tests with `swift test`. The real app is built by Xcode from project.yml.
import PackageDescription

let package = Package(
    name: "TendonCore",
    targets: [
        .target(name: "TendonCore", path: "Sources/TendonCore"),
        .testTarget(name: "TendonCoreTests", dependencies: ["TendonCore"], path: "Tests/TendonCoreTests")
    ]
)
