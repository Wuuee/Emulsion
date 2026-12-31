// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Emulsion",
    defaultLocalization: "en",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "Emulsion",
            targets: ["AppModule"],
            bundleIdentifier: "com.wuuee.emulsion.prototype",
            teamIdentifier: "",
            displayVersion: "1.4",
            bundleVersion: "21",
            appIcon: .placeholder(icon: .camera),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown]
        )
    ],
    targets: [.executableTarget(name: "AppModule", path: ".", exclude: ["en.lproj","zh-Hans.lproj"], resources: [.copy("FilmData"), .copy("PrivacyInfo.xcprivacy")])]
)
