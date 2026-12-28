import UniformTypeIdentifiers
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
    @AppStorage("studio.recipe") private var recipe = ""
    @State private var settings = Settings()
    @State private var input: CGImage? = sample()
    @State private var output: CGImage?
    @State private var selection: PhotosPickerItem?
    @State private var original = false
    @State private var completed: Settings?
    @State private var sourcePhoto: PhotoSource?
    @State private var saving: Task<Void, Never>?
    @State private var document: PhotoFile?
    @State private var showSave = false
    @State private var format = UTType.jpeg
    @State private var importing = false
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

    #if targetEnvironment(simulator)
    // Values sampled at the red wall in preview.py using the synthetic model.
    private static func verifyPreview(_ first: CGImage) -> Bool {
        guard let source = sample() else { return false }
        let cases: [(Double, Double, [Int])] = [
            (0, 0, [169, 95, 48]), (-50, 0, [132, 95, 48]), (50, 1, [235, 133, 62])
        ]
        for (shift, ev, expected) in cases {
            let candidate = shift == 0 ? first : Studio.render(source, shift: shift, ev: ev)
            guard let frame = candidate, frame.width == 768, frame.height == 432,
                  let data = frame.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
            let offset = 160 * frame.bytesPerRow + 30 * 4
            for c in 0..<3 where abs(Int(bytes[offset+c]) - expected[c]) > 1 { return false }
        }
        return true
    }
    #endif

    private var preview: some View {
        ZStack {
            Color.black.opacity(0.36)
            if let frame = original ? input : (output ?? input) {
                Image(decorative: frame, scale: 1)
                    .resizable().scaledToFit().accessibilityLabel("Film preview")
            }
            if completed != settings && !original && message.isEmpty {
                ProgressView().padding().background(.thinMaterial, in: Circle())
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var tools: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("STUDIO 01").font(.caption.bold()).tracking(2)
                Text("Synthetic film").font(.title2.bold())
                Text("Move the red peak toward green. Watch the red wall darken while the gray strip stays neutral.")
                    .font(.callout).foregroundStyle(.secondary)
                Spectrum(shift: settings.shift).frame(height: 100)
                HStack {
                    Text("Red peak")
                    Spacer()
                    Text("\(Int(620 + settings.shift)) nm").monospacedDigit()
                }
                Slider(value: $settings.shift, in: -50...50, step: 1)
                    .accessibilityLabel("Red peak")
                    .accessibilityValue("\(Int(620 + settings.shift)) nanometers")
                HStack {
                    Text("Exposure")
                    Spacer()
                    Text(String(format: "%+.1f EV", settings.ev)).monospacedDigit()
                }
                Slider(value: $settings.ev, in: -2...2, step: 0.1).accessibilityLabel("Exposure")
                Divider()
                Toggle("Original", isOn: $original)
                HStack {
                    Button("Save recipe") {
                        recipe = String(settings.shift) + "," + String(settings.ev)
                    }
                    Spacer()
                    Button("Apply saved") {
                        let parts = recipe.split(separator: ",")
                        guard parts.count == 2, let peak = Double(parts[0]), let gain = Double(parts[1]),
                              (-50...50).contains(peak), (-2...2).contains(gain) else { return }
                        settings.shift = peak; settings.ev = gain; original = false
                    }.disabled(recipe.isEmpty)
                }.buttonStyle(.bordered)
                Button("Reset adjustments") {
                    settings.shift = 0; settings.ev = 0; original = false
                }
                Button("Load sample") {
                    selection = nil; sourcePhoto = nil; input = Self.sample(); output = nil
                    original = false; message = ""; settings.revision += 1
                }
                if let result = output, completed == settings, !original {
                    Divider()
                    Text("EXPORT").font(.caption.bold()).tracking(2)
                    Picker("Image format", selection: $format) {
                        Text("JPEG").tag(UTType.jpeg)
                        Text("PNG").tag(UTType.png)
                    }.pickerStyle(.segmented)
                    Button {
                        save(result)
                    } label: {
                        Label("Save full size", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Text("\(sourcePhoto?.width ?? result.width) × \(sourcePhoto?.height ?? result.height) px · sRGB")
                        .font(.caption).foregroundStyle(.secondary)
                    let image = Image(decorative: result, scale: 1)
                    ShareLink(item: image, preview: SharePreview("Emulsion", image: image)) {
                        Label("Share preview", systemImage: "square.and.arrow.up")
                    }
                    Text("\(result.width) x \(result.height) px").font(.caption).foregroundStyle(.secondary)
                }
                if !message.isEmpty { Text(message).foregroundStyle(.orange) }
            }.padding(18)
        }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private func save(_ frame: CGImage) {
        let photo = sourcePhoto, params = settings, type = format
        message = ""
        saving = Task {
            defer { saving = nil }
            let worker = Task.detached(priority: .userInitiated) {
                if let photo { return try photo.export(shift: params.shift, ev: params.ev, type: type) }
                return try PhotoSource.encode(frame, type: type)
            }
            do {
                let data = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                 onCancel: { worker.cancel() })
                try Task.checkCancellation()
                document = PhotoFile(data)
                showSave = true
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Emulsion").font(.title.bold())
                Spacer()
                PhotosPicker(selection: $selection, matching: .images) {
                    Label("Open", systemImage: "photo")
                }.buttonStyle(.bordered)
            }
            GeometryReader { geo in
                if geo.size.width > 790 && geo.size.width > geo.size.height {
                    HStack(spacing: 16) { preview; tools.frame(width: 306) }
                } else {
                    VStack(spacing: 12) { preview.frame(height: geo.size.height * 0.47); tools }
                }
            }
        }
        .padding(18).tint(Color(red: 0.95, green: 0.73, blue: 0.47))
        .background(Color(white: 0.085)).preferredColorScheme(.dark)
        .disabled(saving != nil || importing)
        .overlay {
            if saving != nil || importing {
                VStack(spacing: 12) {
                    ProgressView(importing ? "Opening photo…" : "Rendering full size…")
                    if saving != nil { Button("Cancel") { saving?.cancel() } }
                }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .fileExporter(isPresented: $showSave, document: document, contentType: format,
                      defaultFilename: "Emulsion") { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .onChange(of: showSave) { _, active in if !active { document = nil } }
        .onDisappear { saving?.cancel() }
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
            output = result; completed = params
            #if targetEnvironment(simulator)
            if let result, params == Settings(), ProcessInfo.processInfo.arguments.contains("--smoke-test") {
                guard Self.verifyPreview(result) else {
                    message = "Preview failed reference check."
                    return
                }
                do { try PhotoSource.verifyExport() } catch { fatalError("Export test failed: \(error)") }
                let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("preview-ready")
                try? "JPEG + PNG verified. Rendered: \(result.width)x\(result.height)".write(to: marker, atomically: true, encoding: .utf8)
            }
            #endif
            if result == nil { message = "Preview unavailable." }
        }
        .task(id: selection) {
            guard let item = selection else { return }
            importing = true
            defer { importing = false }
            do {
                guard let bytes = try await item.loadTransferable(type: Data.self) else { throw PhotoError.decode }
                let (photo, frame) = try await Task.detached(priority: .userInitiated) {
                    let source = try PhotoSource(bytes)
                    return (source, try source.decode(preview: true))
                }.value
                try Task.checkCancellation()
                sourcePhoto = photo
                message = ""; input = frame; output = nil; original = false
                settings.revision += 1
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}

private struct Spectrum: View {
    var shift: Double
    var body: some View {
        Canvas { context, size in
            for (center, color) in [(450.0, Color.cyan), (535.0, Color.mint), (620 + shift, Color.orange)] {
                var path = Path()
                for i in 0...80 {
                    let x = CGFloat(i) * size.width / 80
                    let z = (380 + 5 * Double(i) - center) / 29
                    let y = size.height * CGFloat(1 - 0.95 * exp(-0.5 * z * z))
                    let point = CGPoint(x: x, y: y)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(color), lineWidth: 2)
            }
        }.accessibilityLabel("Layer sensitivities from 380 to 780 nanometers")
    }
}
