// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AudioParaMP3",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AudioParaMP3", targets: ["AudioParaMP3"]),
        .library(name: "AudioConverterCore", targets: ["AudioConverterCore"]),
    ],
    targets: [
        // LAME 4.0 (libmp3lame), só o encoder. Fonte original: https://lame.sourceforge.io (LGPL).
        .target(
            name: "CLame",
            path: "Sources/CLame",
            exclude: ["COPYING", "LICENSE"],
            cSettings: [
                .define("HAVE_CONFIG_H"),
                .define("NDEBUG"), // sem asserts internos do LAME
                .headerSearchPath("."),
                // -UDEBUG: o build de debug do SwiftPM define DEBUG, que liga os logs do LAME.
                // -w: código de terceiros, silencia os avisos.
                .unsafeFlags(["-UDEBUG", "-w"]),
            ]
        ),
        // Decodificação (Core Audio + leitores próprios de WebM/Ogg Opus) e codificação MP3.
        .target(
            name: "AudioConverterCore",
            dependencies: ["CLame"],
            path: "Sources/AudioConverterCore"
        ),
        // O app SwiftUI.
        .executableTarget(
            name: "AudioParaMP3",
            dependencies: ["AudioConverterCore"],
            path: "Sources/AudioParaMP3"
        ),
        .testTarget(
            name: "AudioConverterCoreTests",
            dependencies: ["AudioConverterCore"],
            path: "Tests/AudioConverterCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
