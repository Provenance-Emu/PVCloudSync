// swift-tools-version:5.9
import Foundation
import PackageDescription

// A version tag resolves to the prebuilt XCFrameworks from that tag's GitHub release;
// `main` always builds from source. The release workflow fills this in on the tagged
// commit only, so it stays `nil` on every branch.
// Set PV_BUILD_FROM_SOURCE=1 to build a tagged version from source instead.
let binaryRelease: (version: String, checksums: [String: String])? = ("1.2.0", ["PVCloudSync": "daf4aadbe811e91a40a66b8234dbaf3a284a257addb4d2e61985d57f6d7b96c9", "PVLibraryMetadata": "8e9adb7469dc31e27295bc17745fdfdd5955a4e9d64481d62b2a6bf0b84c6439", "PVSignedCloudEntitlements": "6d41e7f11b7b7748262616758bd74e373f16b160d165020439cff7e18a1ba717"])

let environment = ProcessInfo.processInfo.environment
let buildFromSource = binaryRelease == nil || environment["PV_BUILD_FROM_SOURCE"] != nil
// The release workflow builds the frameworks it publishes from dynamic products, one
// module at a time, and names the ones already built so later modules link them
// instead of compiling them in again.
let buildingRelease = environment["PV_XCFRAMEWORK_BUILD"] != nil
let libraryType: Product.Library.LibraryType? = buildingRelease ? .dynamic : nil
let prebuilt = Set((environment["PV_XCFRAMEWORK_PREBUILT"] ?? "").split(separator: " ").map(String.init))

let module: (Target) -> Target = { source in
    prebuilt.contains(source.name)
        ? .binaryTarget(name: source.name, path: ".xcframework-build/\(source.name).xcframework")
        : source
}
// A product made only of a prebuilt framework cannot ask for a linkage type.
let libraryTypeFor: (String) -> Product.Library.LibraryType? = { module in
    prebuilt.contains(module) ? nil : libraryType
}

let syncRules: Target.Dependency = .product(name: "PVSyncRules", package: "PVSyncRules")

let sourceTargets: [Target] = [
    module(.target(name: "PVLibraryMetadata")),
    module(.target(name: "PVSignedCloudEntitlements", resources: [.copy("Resources/COPYING.txt")])),
    module(.target(name: "PVCloudSync", dependencies: [syncRules]))
] + (buildingRelease ? [] : [
    .testTarget(name: "PVSignedCloudEntitlementsTests", dependencies: ["PVSignedCloudEntitlements"]),
    .testTarget(name: "PVLibraryMetadataTests", dependencies: ["PVLibraryMetadata"], resources: [.copy("Fixtures")]),
    .testTarget(name: "PVCloudSyncTests", dependencies: ["PVCloudSync", syncRules])
])

let binaryTargets: [Target] = binaryRelease.map { release in
    release.checksums.sorted { $0.key < $1.key }.map { module, checksum in
        .binaryTarget(
            name: module,
            url: "https://github.com/Provenance-Emu/PVCloudSync/releases/download/\(release.version)/\(module).xcframework.zip",
            checksum: checksum
        )
    } + [
        // What the prebuilt frameworks link against.
        .target(name: "PVCloudSyncDependencies", dependencies: [syncRules], path: "Sources/BinaryDependencies")
    ]
} ?? []

let package = Package(
    name: "PVCloudSync",
    platforms: [.iOS(.v17), .tvOS(.v17), .macOS(.v14), .visionOS(.v1), .watchOS(.v10)],
    // Product names are the same in both modes, so consumers never change.
    products: buildFromSource ? [
        .library(name: "PVSignedCloudEntitlements", type: libraryTypeFor("PVSignedCloudEntitlements"), targets: ["PVSignedCloudEntitlements"]),
        .library(name: "PVCloudSync", type: libraryTypeFor("PVCloudSync"), targets: ["PVCloudSync"]),
        .library(name: "PVLibraryMetadata", type: libraryTypeFor("PVLibraryMetadata"), targets: ["PVLibraryMetadata"])
    ] : [
        .library(name: "PVSignedCloudEntitlements", targets: ["PVSignedCloudEntitlements"]),
        .library(name: "PVCloudSync", targets: ["PVCloudSync", "PVCloudSyncDependencies"]),
        .library(name: "PVLibraryMetadata", targets: ["PVLibraryMetadata"])
    ],
    dependencies: [
        // 1.0.6 includes the watchOS and visionOS binary slices used here.
        .package(url: "https://github.com/Provenance-Emu/PVSyncRules.git", .upToNextMajor(from: "1.0.6"))
    ],
    targets: buildFromSource ? sourceTargets : binaryTargets
)
