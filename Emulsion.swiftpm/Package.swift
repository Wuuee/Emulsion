// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Emulsion",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "Emulsion",
            targets: ["AppModule"],
            bundleIdentifier: "com.wuuee.emulsion.prototype",
            teamIdentifier: "",
            displayVersion: "1.2",
            bundleVersion: "15",
            appIcon: .placeholder(icon: .camera),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown]
        )
    ],
    targets: [.executableTarget(name: "AppModule", path: ".", resources: [.copy("FilmData")])]
)
