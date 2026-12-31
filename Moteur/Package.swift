// swift-tools-version: 6.2
import PackageDescription

// PJSIP 2.18, fabriqué par `pjsip.sh` : la recette de ses auteurs, plus l’IPv6.
let package = Package(
    name: "Moteur",
    platforms: [.iOS(.v26)],
    products: [.library(name: "Moteur", targets: ["Moteur"])],
    dependencies: [.package(name: "Coeur", path: "..")],
    targets: [
        .binaryTarget(name: "PJSIPBinary", path: "PJSIP.xcframework"),
        .target(name: "Moteur", dependencies: ["PJSIPBinary", .product(name: "Coeur", package: "Coeur")], linkerSettings: [
            .linkedLibrary("c++"), .linkedFramework("AVFoundation"), .linkedFramework("AudioToolbox"), .linkedFramework("CoreGraphics"), .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"), .linkedFramework("Foundation"), .linkedFramework("Metal"), .linkedFramework("MetalKit"), .linkedFramework("Network"), .linkedFramework("OpenGLES"), .linkedFramework("QuartzCore"), .linkedFramework("Security"), .linkedFramework("UIKit"), .linkedFramework("VideoToolbox"),
        ]),
        // Contre le faux opérateur de `faux-operateur/`, qui doit tourner à côté.
        .testTarget(name: "MoteurTests", dependencies: ["Moteur", .product(name: "Coeur", package: "Coeur")]),
    ]
)
