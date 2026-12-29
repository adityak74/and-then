// swift-tools-version:5.10
import PackageDescription

// Windows builds the shared modules into AndThenCore.dll for the app in windows/, and leaves the Mac app out.
#if os(Windows)
let system: [Target.Dependency] = ["CWin"]
let products: [Product] = [.library(name: "AndThenCore", type: .dynamic, targets: ["ATWindows"]), .executable(name: "andthen-mcp", targets: ["andthen-mcp"])]
let platform: [Target] = [
  .target(name: "CWin", path: "windows/CWin", linkerSettings: ["winsqlite3", "icu", "bcrypt", "advapi32", "ws2_32", "dispatch"].map { .linkedLibrary($0) }),
  .target(name: "ATWindows", dependencies: ["ATCore", "ATStore", "ATStudio", "ATBridge", "ATStory", "CWin"], path: "windows/Core"),
  .testTarget(name: "ATWindowsTests", dependencies: ["ATWindows"], path: "windows/CoreTests"),
]
#else
let system: [Target.Dependency] = []
let products: [Product] = [.executable(name: "AndThen", targets: ["AndThen"]), .executable(name: "andthen-mcp", targets: ["andthen-mcp"])]
/// The Windows app's side of the core has little in it that needs Windows, so with this set it can be worked on from a Mac.
let windowsCore: [Target] = Context.environment["ANDTHEN_WINDOWS_CORE"] == nil ? [] : [
  .target(name: "CWin", path: "windows/CWin"),
  .target(name: "ATWindows", dependencies: ["ATCore", "ATStore", "ATStudio", "ATBridge", "ATStory", "CWin"], path: "windows/Core"),
  .testTarget(name: "ATWindowsTests", dependencies: ["ATWindows"], path: "windows/CoreTests"),
]
let platform: [Target] = windowsCore + [
  .executableTarget(name: "AndThen", dependencies: ["ATCore", "ATStore", "ATStudio", "ATBridge", "ATStory"]),
  .testTarget(name: "AndThenTests", dependencies: ["AndThen"]),
]
#endif

let package = Package(
  name: "AndThen",
  platforms: [.macOS(.v14)],
  products: products,
  targets: [
    .target(name: "ATCore", dependencies: system),
    .target(name: "ATStore", dependencies: ["ATCore"] + system),
    .target(name: "ATStudio", dependencies: ["ATCore"]),
    .target(name: "ATBridge", dependencies: ["ATCore"] + system),
    .target(name: "ATStory", dependencies: ["ATCore", "ATStudio"]),
    .executableTarget(name: "andthen-mcp", dependencies: ["ATCore", "ATBridge"] + system),
    .testTarget(name: "ATCoreTests", dependencies: ["ATCore"]),
    .testTarget(name: "ATStoreTests", dependencies: ["ATStore"]),
    .testTarget(name: "ATStudioTests", dependencies: ["ATStudio"] + system, exclude: ["Fixtures"]),
    .testTarget(name: "ATStoryTests", dependencies: ["ATStory"]),
    .testTarget(name: "ATBridgeTests", dependencies: ["ATBridge"] + system),
  ] + platform
)
