// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "QuickFocus",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "QuickFocus", targets: ["QuickFocus"])],
    targets: [
        .target(name: "FocusCore"),
        .executableTarget(name: "QuickFocus", dependencies: ["FocusCore"]),
        .testTarget(name: "FocusCoreTests", dependencies: ["FocusCore"])
    ]
)
