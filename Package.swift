// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "frappe",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "FrappeKit", targets: ["FrappeKit"]),
        .executable(name: "Frappe", targets: ["Frappe"]),
    ],
    targets: [
        .target(name: "FrappeKit"),
        .executableTarget(name: "Frappe", dependencies: ["FrappeKit"]),
        .testTarget(name: "FrappeKitTests", dependencies: ["FrappeKit"]),
    ]
)
