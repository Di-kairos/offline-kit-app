// swift-tools-version: 6.0
// KitCore — ядро без UI. Владелец файла — ведущий (docs/PLAN.md §1).
import PackageDescription

let package = Package(
    name: "KitCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "KitCore", targets: ["KitCore"])],
    targets: [
        .target(name: "KitCore"),
        .testTarget(name: "KitCoreTests", dependencies: ["KitCore"], resources: [.copy("Fixtures")]),
    ]
)
