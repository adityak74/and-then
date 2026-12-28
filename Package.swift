// swift-tools-version:5.10
import PackageDescription
let package = Package(
  name: "AndThen",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "AndThen", targets: ["AndThen"]), .executable(name: "andthen-mcp", targets: ["andthen-mcp"])],
  targets: [
    .target(name: "ATCore"),
    .target(name: "ATStore", dependencies: ["ATCore"]),
    .target(name: "ATStudio", dependencies: ["ATCore"]),
    .target(name: "ATBridge", dependencies: ["ATCore"]),
    .target(name: "ATStory", dependencies: ["ATCore", "ATStudio"]),
    .executableTarget(name: "AndThen", dependencies: ["ATCore", "ATStore", "ATStudio", "ATBridge", "ATStory"]),
    .executableTarget(name: "andthen-mcp", dependencies: ["ATCore", "ATBridge"]),
    .testTarget(name: "ATCoreTests", dependencies: ["ATCore"]),
    .testTarget(name: "ATStoreTests", dependencies: ["ATStore"]),
    .testTarget(name: "ATStudioTests", dependencies: ["ATStudio"], exclude: ["Fixtures"]),
    .testTarget(name: "ATStoryTests", dependencies: ["ATStory"]),
    .testTarget(name: "ATBridgeTests", dependencies: ["ATBridge"]),
    .testTarget(name: "AndThenTests", dependencies: ["AndThen"]),
  ]
)
