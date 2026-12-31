// swift-tools-version: 6.2
import PackageDescription

// PJSIP 2.18, tel que ses auteurs le livrent pour l’iPhone. Pris directement dans leur version, car passer par leur dépôt ferait télécharger tout son historique.
let package = Package(
    name: "Moteur",
    platforms: [.iOS(.v26)],
    products: [.library(name: "Moteur", targets: ["Moteur"])],
    dependencies: [.package(name: "Coeur", path: "..")],
    targets: [
        .binaryTarget(name: "PJSIPBinary", url: "https://github.com/pjsip/pjproject/releases/download/2.18/PJSIP.xcframework.zip", checksum: "1ac59fcb2ab7dcc62cd167fdc28bef4422a77bd44e4892eb016cbd04bd7dd221"),
        .target(name: "Moteur", dependencies: ["PJSIPBinary", .product(name: "Coeur", package: "Coeur")], linkerSettings: [
            .linkedLibrary("c++"), .linkedFramework("AVFoundation"), .linkedFramework("AudioToolbox"), .linkedFramework("CoreGraphics"), .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"), .linkedFramework("Foundation"), .linkedFramework("Metal"), .linkedFramework("MetalKit"), .linkedFramework("Network"), .linkedFramework("OpenGLES"), .linkedFramework("QuartzCore"), .linkedFramework("Security"), .linkedFramework("UIKit"), .linkedFramework("VideoToolbox"),
        ]),
        // Contre le faux opérateur de `faux-operateur/`, qui doit tourner à côté.
        .testTarget(name: "MoteurTests", dependencies: ["Moteur", .product(name: "Coeur", package: "Coeur")]),
    ]
)
