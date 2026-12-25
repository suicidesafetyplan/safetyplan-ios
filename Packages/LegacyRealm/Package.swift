// swift-tools-version: 5.9
import PackageDescription

// Realm 10.48.1, only to read plans saved by Safety Plan 1.5 and 1.6 (Core/LegacyImport).
// This is Realm's own prebuilt Objective-C framework. Realm publishes no checksum for it; this one was
// computed from the file on 2026-12-24, so a changed download stops the build.
let package = Package(
    name: "LegacyRealm",
    platforms: [.iOS(.v17)],
    products: [.library(name: "Realm", targets: ["Realm"])],
    targets: [
        .binaryTarget(
            name: "Realm",
            url: "https://github.com/realm/realm-swift/releases/download/v10.48.1/Realm.spm.zip",
            checksum: "9df06aa37e11a366d58b819d12e02ab25e456944c6eb67609538f3175fe57d8c"
        )
    ]
)
