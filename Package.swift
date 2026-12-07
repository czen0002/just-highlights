// swift-tools-version: 5.10
import Foundation
import PackageDescription

// Apple Command Line Tools (without Xcode.app) with Swift 6.4's swiftbuild
// omits the host testing macro plugin directory when compiling Swift Testing targets.
private let cltTestingPluginPath = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
private let useCLTTestingPluginFallback: Bool = {
    if let developerDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"],
       developerDir.contains(".app/") {
        return false
    }
    return FileManager.default.fileExists(atPath: cltTestingPluginPath)
}()

private let testSwiftSettings: [SwiftSetting] = useCLTTestingPluginFallback
    ? [.unsafeFlags(["-plugin-path", cltTestingPluginPath])]
    : []

let package = Package(
    name: "JustHighlights",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CoreModel",
            targets: ["CoreModel"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CoreModel"
        ),
        .testTarget(
            name: "CoreModelTests",
            dependencies: ["CoreModel"],
            swiftSettings: testSwiftSettings
        )
    ]
)
