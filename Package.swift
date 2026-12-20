// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Vitals",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Vitals", targets: ["Vitals"])],
    targets: [
        .executableTarget(name: "Vitals"),
        .testTarget(name: "VitalsTests", dependencies: ["Vitals"]),
    ]
)
