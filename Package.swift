// swift-tools-version: 5.10
import Foundation
import PackageDescription

// Apple Command Line Tools (without Xcode.app) with Swift 6.4's swiftbuild
// omits the host testing macro plugin directory when compiling Swift Testing targets.
private let cltTestingPluginPath = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
private let useCLTTestingPluginFallback: Bool = {
    let env = ProcessInfo.processInfo.environment
    if let developerDir = env["DEVELOPER_DIR"],
       developerDir.contains(".app") {
        return false
    }
    if let sdkRoot = env["SDKROOT"],
       sdkRoot.contains(".app") {
        return false
    }
    return FileManager.default.fileExists(atPath: cltTestingPluginPath)
}()

private let testSwiftSettings: [SwiftSetting] = useCLTTestingPluginFallback
    ? [.unsafeFlags(["-plugin-path", cltTestingPluginPath])]
    : []

let package = Package(
    name: "JustHighlights",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AppLocalization",
            targets: ["AppLocalization"]
        ),
        .library(
            name: "CoreModel",
            targets: ["CoreModel"]
        ),
        .library(
            name: "Storage",
            targets: ["Storage"]
        ),
        .library(
            name: "CaptureEngine",
            targets: ["CaptureEngine"]
        ),
        .library(
            name: "CaptureCoordinator",
            targets: ["CaptureCoordinator"]
        ),
        .library(
            name: "JustHighlightsUI",
            targets: ["JustHighlightsUI"]
        ),
        .executable(
            name: "JustHighlightsApp",
            targets: ["JustHighlightsApp"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.3"),
        .package(path: "Packages/KeyboardShortcuts")
    ],
    targets: [
        .target(
            name: "AppLocalization",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "AppLocalizationTests",
            dependencies: ["AppLocalization"],
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "CoreModel"
        ),
        .testTarget(
            name: "CoreModelTests",
            dependencies: ["CoreModel"],
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "Storage",
            dependencies: [
                "AppLocalization",
                "CoreModel",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "StorageTests",
            dependencies: ["Storage", "CoreModel", "AppLocalization"],
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "CaptureEngine",
            dependencies: [
                "CoreModel",
                "KeyboardShortcuts"
            ]
        ),
        .testTarget(
            name: "CaptureEngineTests",
            dependencies: [
                "CaptureEngine",
                "CoreModel",
                "KeyboardShortcuts"
            ],
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "CaptureCoordinator",
            dependencies: [
                "AppLocalization",
                "CoreModel",
                "Storage",
                "CaptureEngine"
            ]
        ),
        .testTarget(
            name: "CaptureCoordinatorTests",
            dependencies: [
                "CaptureCoordinator",
                "AppLocalization",
                "CoreModel",
                "Storage",
                "CaptureEngine",
                "KeyboardShortcuts"
            ],
            swiftSettings: testSwiftSettings
        ),
        .target(
            name: "JustHighlightsUI",
            dependencies: [
                "AppLocalization",
                "CoreModel",
                "Storage",
                "CaptureEngine",
                "CaptureCoordinator",
                "KeyboardShortcuts"
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "JustHighlightsUITests",
            dependencies: [
                "JustHighlightsUI",
                "AppLocalization",
                "CoreModel",
                "Storage",
                "CaptureEngine",
                "CaptureCoordinator"
            ],
            swiftSettings: testSwiftSettings
        ),
        .executableTarget(
            name: "JustHighlightsApp",
            dependencies: [
                "JustHighlightsUI",
                "AppLocalization",
                "CoreModel",
                "Storage",
                "CaptureEngine",
                "CaptureCoordinator"
            ]
        )
    ]
)
