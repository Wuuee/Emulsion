import SwiftUI
import PhotosUI
import ImageIO
import UIKit

@main
struct EmulsionApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

private struct Settings: Equatable {
    var shift = 0.0
    var ev = 0.0
    var revision = 0
}

struct ContentView: View {
    @State private var settings = Settings()
    @State private var input: CGImage? = sample()
    @State private var output: CGImage?
    @State private var selection: PhotosPickerItem?
    @State private var original = false
    @State private var message = ""

    private static func sample() -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 768, height: 432)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let g = ctx.cgContext
            func paint(_ hex: Int, _ rect: CGRect, circle: Bool = false) {
                let color = UIColor(red: CGFloat(hex >> 16)/255,
                                    green: CGFloat((hex >> 8) & 255)/255,
                                    blue: CGFloat(hex & 255)/255, alpha: 1)
                g.setFillColor(color.cgColor)
                if circle { g.fillEllipse(in: rect) } else { g.fill(rect) }
            }
            paint(0xA5B7BD, CGRect(origin: .zero, size: size))
            paint(0xFFCD72, CGRect(x: 464, y: 46, width: 180, height: 180), circle: true)
            paint(0x265458, CGRect(x: 0, y: 205, width: 768, height: 227))
            for i in 0..<18 {
                let span = CGFloat(175 - 8*i)
                paint(0xECA660, CGRect(x: 554 - span/2, y: CGFloat(211 + 10*i), width: span, height: 4))
            }
            paint(0xB64022, CGRect(x: 0, y: 87, width: 258, height: 345))
            paint(0xF3D6A8, CGRect(x: 258, y: 87, width: 67, height: 345))
            paint(0x202632, CGRect(x: 65, y: 202, width: 121, height: 230))
            paint(0x202632, CGRect(x: 65, y: 142, width: 121, height: 121), circle: true)
            for i in 0..<16 {
                paint(i*0x111111, CGRect(x: 48*i, y: 410, width: 48, height: 22))
            }
        }.cgImage
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Emulsion").font(.largeTitle.bold())
                Spacer()
                PhotosPicker(selection: $selection, matching: .images) { Text("Open photo") }
                Button("Reset") { settings.shift = 0; settings.ev = 0; original = false }
            }
            if let frame = original ? input : (output ?? input) {
                Image(decorative: frame, scale: 1).resizable().scaledToFit()
                    .accessibilityLabel("Film preview")
            }
            HStack {
                Text("Studio 01  /  Synthetic film").foregroundStyle(.secondary)
                Spacer()
                Toggle("Original", isOn: $original).fixedSize()
            }
            if !message.isEmpty { Text(message).foregroundStyle(.orange) }
            Text("Red layer peak   \(Int(620 + settings.shift)) nm")
            Slider(value: $settings.shift, in: -50...50, step: 1).accessibilityLabel("Red peak shift")
            Text(String(format: "Exposure   %+.1f EV", settings.ev))
            Slider(value: $settings.ev, in: -2...2, step: 0.1).accessibilityLabel("Exposure")
        }
        .monospacedDigit().padding(24).tint(.orange).preferredColorScheme(.dark)
        .task(id: settings) {
            guard let source = input else { return }
            let params = settings
            do { try await Task.sleep(nanoseconds: 80_000_000) } catch { return }
            let job = Task.detached(priority: .userInitiated) {
                Studio.render(source, shift: params.shift, ev: params.ev)
            }
            let result = await withTaskCancellationHandler(operation: { await job.value },
                                                           onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            output = result
            #if targetEnvironment(simulator)
            if let result, ProcessInfo.processInfo.arguments.contains("--smoke-test") {
                let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("preview-ready")
                try? "Rendered: \(result.width)x\(result.height)".write(to: marker, atomically: true, encoding: .utf8)
            }
            #endif
            if result == nil { message = "Preview unavailable." }
        }
        .task(id: selection) {
            guard let item = selection else { return }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024
            ]
            guard let bytes = try? await item.loadTransferable(type: Data.self),
                  let src = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let frame = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
            else {
                if !Task.isCancelled { message = "Choose a locally available photo." }
                return
            }
            guard !Task.isCancelled else { return }
            message = ""; input = frame; output = nil; original = false
            settings.revision += 1
        }
    }
}
