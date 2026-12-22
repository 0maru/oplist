// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Oplist",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Oplist", targets: ["Oplist"])],
    targets: [
        .target(name: "OplistCore"),
        .executableTarget(name: "Oplist", dependencies: ["OplistCore"]),
        .testTarget(name: "OplistCoreTests", dependencies: ["OplistCore"])
    ]
)
