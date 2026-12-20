// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "NovaLogic",
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        .target(name: "NovaLogic", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
        .testTarget(name: "NovaLogicTests", dependencies: ["NovaLogic"])
    ]
)
