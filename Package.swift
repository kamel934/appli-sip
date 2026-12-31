// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Coeur",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "Coeur", targets: ["Coeur"])],
    targets: [
        .target(name: "Coeur"),
        .testTarget(name: "CoeurTests", dependencies: ["Coeur"]),
    ]
)
