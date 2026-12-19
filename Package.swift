// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "route-lens",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "IPInfo", targets: ["IPInfo"])],
    targets: [
        .target(name: "IPInfoCore"),
        .executableTarget(name: "IPInfo", dependencies: ["IPInfoCore"]),
        .testTarget(name: "IPInfoCoreTests", dependencies: ["IPInfoCore", "IPInfo"], path: "Tests", exclude: ["Fixtures"])
    ],
    swiftLanguageModes: [.v5]
)
