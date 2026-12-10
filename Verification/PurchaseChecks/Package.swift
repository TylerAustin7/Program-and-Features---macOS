// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PurchaseChecks",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "PurchaseLogic"),
        .testTarget(name: "PurchaseLogicTests", dependencies: ["PurchaseLogic"])
    ]
)
