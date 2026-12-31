import UniformTypeIdentifiers
import SwiftUI
import ImageIO
import UIKit

@main
struct EmulsionApp: App {
    var body: some Scene { WindowGroup { Workspace() } }
}

struct Settings: Equatable, Codable {
    var shift = 0.0
    var green = 0.0
    var blue = 0.0
    var ev = 0.0
    var grade = Grade()
    var revision = 0
    var framing: Framing?
    var geometry: Framing { framing ?? Framing() }

    func framed(_ value: Framing) -> Settings {
        var result = self
        result.framing = value == Framing() ? nil : value
        return result
    }
    static let initial = Settings(grade: Grade(stock: .portra, printMode: .proof))

    func printing(_ mode: PrintMode) -> Settings {
        var copy = self
        copy.grade.printMode = mode
        return copy
    }

    func choosing(_ film: FilmStock?) -> Settings {
        var copy = self
        if grade.stock == nil || film == nil { copy.grade.printMode = grade.printBalance }
        copy.grade.stock = film
        return copy
    }

    // Every tile uses the same finish and input as the preview, with only the stock varied.
    var comparison: Settings {
        var value = choosing(nil)
        value.shift = 0
        value.green = 0
        value.blue = 0
        return value
    }

    var valid: Bool {
        let channels = [grade.grain, grade.protection, grade.halation]
        let whiteBalance = [grade.temperature, grade.tint]
        return whiteBalance.allSatisfy { (-100.0...100.0).contains($0 ?? 0) }
            && geometry.valid && abs(shift) <= 50 && abs(green) <= 30 && abs(blue) <= 50 && abs(ev) <= 2
            && abs(grade.contrast) <= 0.5 && abs(grade.saturation) <= 1
            && hypot(grade.x,grade.y) <= 1.000001
            && channels.allSatisfy { (0.0...1.0).contains($0 ?? 0) }
    }
    // Colour and finish travel between photos. Lens and crop stay local.
    var colourRecipe: Settings {
        var copy = framed(Framing())
        copy.revision = 0
        return copy
    }

    func matches(_ other: Settings) -> Bool {
        var copy = other
        copy.revision = revision
        copy.framing = framing
        return copy == self
    }
    func render(_ image: CGImage) -> CGImage? {
        Studio.render(image, shift: shift, ev: ev, green: green, blue: blue, grade: grade)
    }
}

// Keep only parameters, never imported pixels. One continuous edit is one step.
private struct EditHistory {
    private(set) var current = Settings.initial
    private var past: [Settings] = []
    private var future: [Settings] = []
    private var start: Settings?
    init(_ value: Settings = .initial) { current = value }
    var canUndo: Bool { start == nil && !past.isEmpty }
    var canRedo: Bool { start == nil && !future.isEmpty }

    mutating func editing(_ active: Bool) {
        if active {
            if start == nil { start = current }
        } else if let before = start {
            start = nil
            record(before)
        }
    }

    private mutating func record(_ before: Settings) {
        guard before != current else { return }
        past.append(before)
        if past.count > 50 { past.removeFirst() }
        future.removeAll(keepingCapacity: true)
    }

    mutating func update(_ value: Settings) {
        let before = current
        current = value
        current.revision = before.revision
        if start == nil { record(before) }
    }

    mutating func apply(_ value: Settings) {
        editing(false)
        update(value)
    }

    mutating func undo() {
        guard canUndo, let last = past.popLast() else { return }
        future.append(current)
        current = last
    }

    mutating func redo() {
        guard canRedo, let next = future.popLast() else { return }
        past.append(current)
        current = next
    }

    mutating func changePhoto() {
        start = nil
        past.removeAll()
        future.removeAll()
        current.revision += 1
    }

    #if targetEnvironment(simulator)
    static func verify(_ image: CGImage) {
        var h = EditHistory()
        let initial = h.current
        smokeStage("framing")
        Framing.verify()
        smokeStage("recipe and edit history")
        var crop = Framing()
        crop.turn(true)
        crop.fit(ratio: 1, imageAspect: 0.75)
        let geometric = initial.framed(crop)
        h.apply(geometric)
        checkFixture(h.current.choosing(.gold).geometry == crop)
        h.undo()
        checkFixture(h.current == initial && !h.canUndo)
        h.redo()
        checkFixture(h.current == geometric)
        h = EditHistory()
        let oldSettings = try! JSONEncoder().encode(initial)
        checkFixture(!String(decoding: oldSettings, as: UTF8.self).contains("framing"))
        let migrated = try! JSONDecoder().decode(Settings.self, from: oldSettings)
        checkFixture(migrated == initial && migrated.geometry == Framing())
        checkFixture(initial.grade.stock == .portra && initial.grade.printBalance == .proof)
        let legacy = Data(#"{"contrast":0,"saturation":0,"x":0,"y":0,"stock":"kodak_portra_400"}"#.utf8)
        let old = try! JSONDecoder().decode(Grade.self, from: legacy)
        checkFixture(old.printBalance == .classic)
        checkFixture(Settings(grade: old).comparison.choosing(.ektar).grade.printBalance == .classic)
        checkFixture(Settings().comparison.choosing(.ektar).grade.printBalance == .proof)
        h.apply(initial.printing(.neutral))
        checkFixture(h.current.grade.printBalance == .neutral)
        h.undo()
        checkFixture(h.current == initial)
        h.redo()
        checkFixture(h.current == initial.printing(.neutral))
        h = EditHistory()
        var test = initial
        test.ev = -0.67
        test.grade = Grade(contrast: 0.11, saturation: 0.23, x: -0.35, y: 0.1,
                           protection: 0.3, grain: 0.29, halation: 0.45, stock: .ektar, printMode: .neutral)
        h.apply(test)
        h.apply(test.choosing(.hp5))
        let mono = h.current
        checkFixture(mono.choosing(.ektar) == test)
        var balanced = test
        balanced.grade.temperature = 27
        balanced.grade.tint = -18
        checkFixture(balanced.valid && balanced.choosing(.hp5).choosing(.ektar) == balanced)
        var bad = balanced
        bad.grade.tint = 101
        checkFixture(!bad.valid)
        let recipe = try! JSONEncoder().encode(balanced.framed(crop).colourRecipe)
        let decodedRecipe = try! JSONDecoder().decode(Settings.self, from: recipe)
        checkFixture(decodedRecipe == balanced && decodedRecipe.geometry == Framing())
        let json = try! JSONEncoder().encode(mono)
        let decoded = try! JSONDecoder().decode(Settings.self, from: json)
        checkFixture(decoded == mono && decoded.valid)
        let bytesMono = mono.render(image)!.dataProvider!.data! as Data
        for i in stride(from: 0, to: bytesMono.count, by: 4) {
            checkFixture(bytesMono[i] == bytesMono[i+1] && bytesMono[i] == bytesMono[i+2])
        }
        h.undo()
        checkFixture(h.current == test)
        h.redo()
        checkFixture(h.current == mono)
        h = EditHistory()
        let look = Settings(shift: 25, ev: 0.25, revision: 99)
        h.apply(look)
        let first = h.current
        checkFixture(first.revision == 0 && first.matches(look))
        h.editing(true)
        for i in 1...100 {
            var v = h.current
            v.ev = Double(i) / 100
            v.grade.x = -0.2
            v.blue = 25
            v.grade.grain = 0.4
            v.grade.halation = 0.5
            v.grade.protection = 0.75
            h.update(v)
        }
        h.editing(false)
        let edited = h.current
        func bytes(_ value: Settings) -> Data {
            guard let pixels = value.render(image)?.dataProvider?.data else { fatalError("Missing pixels") }
            return pixels as Data
        }
        let output = bytes(edited)
        checkFixture(output != bytes(first))
        h.undo()
        checkFixture(h.current == first && h.canRedo)
        h.undo()
        checkFixture(h.current == initial && !h.canUndo)
        h.redo()
        h.editing(true)
        h.update(initial)
        h.update(first)
        h.editing(false)
        h.apply(first)
        checkFixture(h.canRedo)
        h.redo()
        checkFixture(h.current == edited && bytes(h.current) == output)
        h.undo()
        h.apply(initial)
        checkFixture(!h.canRedo)
        for i in 1...60 { h.apply(Settings(ev: Double(i) / 100)) }
        for _ in 0..<51 { h.undo() }
        checkFixture(!h.canUndo && h.current.ev == 0.1)
        h.changePhoto()
        checkFixture(!h.canRedo && !h.canUndo && h.current.revision == 1)
    }
    #endif
}

struct ContentView: View {
    private let accent = Color(red: 0.22, green: 0.63, blue: 1.0)
    @AppStorage("studio.recipe") private var recipe = ""
    @State private var layer = 0
    @Environment(\.appLanguage) private var lang
    @Environment(\.scenePhase) private var scenePhase
    let project: OpenProject
    let persist: (Settings) -> Bool
    let back: () -> Void
    let preferences: () -> Void
    let photos: () -> Void
    let files: () -> Void
    @State private var history: EditHistory
    @State private var adjusting = false
    @State private var splitView = false
    @State private var showCrop = false
    @State private var prepared: FramedInput
    @State private var prepareError = false
    @State private var lensTab = false
    @State private var lensBefore = false
    @State private var lensGrid = true
    @State private var recipeNotice = ""
    @State private var replaceRecipe = false
    private struct LensSample {
        let params: Settings
        let source: CGImage
        let result: CGImage
    }
    @State private var lensSample: LensSample?

    private var inspectingLens: Bool { panel && lensTab && lensBefore }
    private var draggingLens: Bool { panel && lensTab && adjusting }
    private var displayGeometry: Framing {
        inspectingLens ? settings.geometry.uncorrected(defaultOn: project.original.lensDefault) : settings.geometry
    }
    private var preparation: Framing? { draggingLens ? nil : displayGeometry }
    private var ready: Bool { prepared.geometry == displayGeometry }
    private var readySettings: Settings? { ready ? settled?.framed(displayGeometry) : nil }

    init(project: OpenProject, persist: @escaping (Settings) -> Bool, back: @escaping () -> Void,
         preferences: @escaping () -> Void, photos: @escaping () -> Void, files: @escaping () -> Void) {
        self.project = project
        self.persist = persist
        self.back = back
        self.preferences = preferences
        self.photos = photos
        self.files = files
        _history = State(initialValue: EditHistory(project.record.settings))
        _prepared = State(initialValue: FramedInput(project))
    }

    private var settings: Settings {
        get { history.current }
        nonmutating set { history.update(newValue) }
    }
    private var controls: Binding<Settings> {
        Binding(get: { settings }, set: { settings = $0 })
    }

    private func editing(_ active: Bool) {
        guard adjusting != active else { return }
        history.editing(active)
        adjusting = active
    }

    private var settled: Settings? { adjusting ? nil : settings }
    @State private var output: CGImage?
    @State private var completed: Settings?
    @State private var saving: Task<Void, Never>?
    @State private var document: PhotoFile?
    @State private var showSave = false
    @State private var format = UTType.jpeg
    @State private var message = ""

    #if targetEnvironment(simulator)
    static func fixture() -> CGImage? {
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

    // Native preview, independent numerical checks and a five-stock sample for review.
    private static func verifyPreview(_ first: CGImage) -> Bool {
        guard let source = fixture() else { return false }
        let cases: [(Double, Double, [Int])] = [
            (0, 0, [169, 95, 48]), (-50, 0, [132, 95, 48]), (50, 1, [235, 133, 62])
        ]
        for (shift, ev, expected) in cases {
            let candidate = Studio.render(source, shift: shift, ev: ev)
            guard let frame = candidate, frame.width == 768, frame.height == 432,
                  let data = frame.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
            let offset = 160 * frame.bytesPerRow + 30 * 4
            for c in 0..<3 where abs(Int(bytes[offset+c]) - expected[c]) > 1 { return false }
        }
        let stocks: [(FilmStock, [Int])] = [
            (.portra, [181, 51, 26]), (.ektar, [183, 46, 25]),
            (.pro400h, [172, 55, 26]), (.gold, [188, 52, 27]), (.hp5, [109, 109, 109])
        ]
        var frames = [CGImage]()
        for (stock, rgb) in stocks {
            let candidate = stock == .portra ? first : Settings.initial.choosing(stock).render(source)
            guard let frame = candidate, let raw = frame.dataProvider?.data,
                  let bytes = CFDataGetBytePtr(raw) else { return false }
            let offset = 160 * frame.bytesPerRow + 30 * 4
            for c in 0..<3 where abs(Int(bytes[offset+c]) - rgb[c]) > 1 { return false }
            frames.append(frame)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 2384, height: 1034)
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.065, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: source).draw(in: CGRect(x: 20, y: 20, width: 768, height: 432))
            "Original   ·   sRGB".draw(at: CGPoint(x: 22, y: 462), withAttributes: [
                .font: UIFont.systemFont(ofSize: 23, weight: .medium), .foregroundColor: UIColor.white])
            for i in frames.indices {
                let film = stocks[i].0
                let x = CGFloat(20 + 788*((i+1)%3)), y = CGFloat(20 + 507*((i+1)/3))
                UIImage(cgImage: frames[i]).draw(in: CGRect(x: x, y: y, width: 768, height: 432))
                let name = "\(film.maker) \(film.name)   ·   ISO \(film.iso)   ·   0 EV" + (film.mono ? "" : "   ·   Endura Proof 25%")
                name.draw(at: CGPoint(x: x+2, y: y+442), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 23, weight: .medium), .foregroundColor: UIColor.white])
            }
        }
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        do {
            try sheet.pngData()!.write(to: tmp.appendingPathComponent("stocks.png"), options: .atomic)
            try Studio.exportFilmChecks(to: tmp.appendingPathComponent("film.rgb"))
        } catch { return false }
        return true
    }
    #endif

    private static let looks: [(String, Settings)] = [
        ("Studio", Settings()),
        ("Dune", Settings(shift: 25, ev: 0.25, grade: Grade(contrast: -0.08, saturation: -0.25, x: 0.44, y: 0.28))),
        ("Fjord", Settings(green: -12, blue: -18, grade: Grade(contrast: 0.16, x: -0.45, y: -0.19))),
        ("Ember", Settings(shift: 38, ev: -0.25, grade: Grade(contrast: 0.24, saturation: 0.16, x: 0.78, y: 0.16))),
        ("Silver", Settings(grade: Grade(contrast: 0.18, saturation: -1))),
        ("Moss", Settings(shift: -22, green: 20, grade: Grade(saturation: -0.16, x: -0.23, y: 0.46))),
        ("Dusk", Settings(blue: 32, ev: -0.55, grade: Grade(contrast: 0.1, x: 0.12, y: -0.58))),
        ("Chalk", Settings(ev: 0.6, grade: Grade(contrast: -0.17, saturation: -0.56)))
    ]

    @State private var panel = true
    @State private var strip = true
    @State private var showSpectrum = false
    @State private var thumbs: [FilmStock: CGImage] = [:]
    @State private var inspectStock: FilmStock?
    @State private var comparing = false
    @State private var compareMode: PrintMode = .proof
    @State private var comparisons: [FilmStock: CGImage] = [:]
    @State private var compared = false
    #if targetEnvironment(simulator)
    @State private var smokeStep = 0
    @State private var draftCount = 0
    @State private var smokePixels = Data()

    private func captureEditor(_ name: String, wide: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) else { fatalError("No editor window") }
        let safe = window.safeAreaLayoutGuide.layoutFrame
        let box = wide ? CGRect(x: safe.midX-490, y: safe.midY-350, width: 980, height: 700) : window.bounds
        let image = UIGraphicsImageRenderer(size: box.size).image { ctx in
            ctx.cgContext.translateBy(x: -box.minX, y: -box.minY)
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try! image.pngData()!.write(to: file, options: .atomic)
    }

    private func exerciseEditor(_ frame: CGImage) async {
        let pixels = frame.dataProvider!.data! as Data
        smokeStage("editor replay step \(smokeStep)")
        switch smokeStep {
        case 1:
            precondition(history.canUndo && settings.grade.grain != nil)
            smokePixels = pixels
            smokeStep = 2
            history.undo()
        case 2:
            precondition(settings == .initial && pixels != smokePixels && history.canRedo)
            smokeStep = 3
            history.redo()
        case 3:
            precondition(pixels == smokePixels)
            let destination = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("finish.png")
            do {
                let data = try PhotoSource.encode(frame, type: .png)
                try data.write(to: destination, options: .atomic)
            } catch { fatalError("Replay PNG failed: \(error)") }
            smokeStep = 4
            openComparison()
        case 4:
            precondition(settings.grade.stock == .hp5 && settings.ev == 0.5 && pixels != smokePixels)
            for p in stride(from: 0, to: pixels.count, by: 4) {
                precondition(pixels[p] == pixels[p+1] && pixels[p] == pixels[p+2])
            }
            smokeStep = 5
            try? await Task.sleep(nanoseconds: 800_000_000)
            captureEditor("mono.png", wide: true)
            history.undo()
        case 5:
            precondition(settings.grade.stock == .ektar && pixels == smokePixels)
            smokeStep = 6
            // Exercise the same hooks as Slider, without waiting for each frame.
            Task { @MainActor in
                let base = draftCount
                smokeStage("slider drafts")
                editing(true)
                for i in 1...80 {
                    var value = settings
                    value.ev = Double(i) / 100
                    settings = value
                    try? await Task.sleep(nanoseconds: 14_000_000)
                }
                precondition(draftCount - base >= 2 && completed == nil)
                precondition(output?.width == project.draft.width)
                editing(false)
            }
        case 6:
            precondition(!adjusting && completed == settings && settings.ev == 0.8)
            precondition(frame.width == project.frame.width)
            let exact = settings.render(project.frame)!.dataProvider!.data! as Data
            precondition(exact == pixels)
            smokeStep = 7
            history.undo()
        case 7:
            precondition(settings.ev == 0.5 && pixels == smokePixels && history.canRedo)
            let marker = URL.temporaryDirectory.appendingPathComponent("film-ready")
            let checks = "Stock selection, preserved edits and undo verified. Geometry, Gold, project cover, cropped JPEG and lossless PNG replay verified. Proof, neutral comparison, cancel and preview replay matched. Project reopen, isolation, delete, zoom, split alignment and \(draftCount) draft frames with exact settle verified."
            try! checks.write(to: marker, atomically: true, encoding: .utf8)
            smokeStep = 8
        default: break
        }
    }
    #endif
    @State private var inspectWideLayout = false

    private func apply(_ value: Settings) {
        // Applying a film, colour preset or recipe never moves the crop.
        history.apply(value.framed(settings.geometry))
    }

    private func changeFrame(_ geometry: Framing) {
        guard geometry.valid else { return }
        history.apply(settings.framed(geometry))
        showCrop = false
    }

    private func prepareFrame(_ value: Framing) async {
        prepareError = false
        guard prepared.geometry != value else { return }
        completed = nil
        output = nil
        thumbs.removeAll()
        let item = project, alternate = prepared.alternate
        let job = Task.detached(priority: .userInitiated) {
            try FramedInput(item, applying: value, cachedAlternate: alternate)
        }
        do {
            let input = try await withTaskCancellationHandler(operation: { try await job.value },
                                                               onCancel: { job.cancel() })
            guard !Task.isCancelled, preparation == value else { return }
            prepared = input
        } catch {
            guard !Task.isCancelled, preparation == value else { return }
            prepareError = true
            message = lang.explain(error)
        }
    }

    private var saved: Settings? {
        if let data = recipe.data(using: .utf8), let saved = try? JSONDecoder().decode(Settings.self, from: data) {
            return saved.valid ? saved : nil
        }
        let parts = recipe.split(separator: ",", omittingEmptySubsequences: false)
        let v = parts.compactMap { Double($0) }
        guard [2,4].contains(v.count), v.count == parts.count else { return nil }
        let old = Settings(shift: v[0], green: v.count == 4 ? v[2] : 0, blue: v.count == 4 ? v[3] : 0, ev: v[1])
        return old.valid ? old : nil
    }

    private var preview: some View {
        let sample = !inspectingLens && !prepareError && (draggingLens || lensSample?.params == settings)
            ? lensSample : nil
        let main = sample?.source ?? prepared.frame
        let detail = sample?.result ?? (ready || draggingLens ? output : nil)
        return PhotoCanvas(source: main, edited: detail, split: splitView,
                           lensGrid: panel && lensTab && lensGrid,
                           layoutSize: CGSize(width: prepared.frame.width, height: prepared.frame.height))
            .overlay(alignment: .bottom) {
                if inspectingLens {
                    Text(lang("Lens corrections off", "校正前"))
                        .font(.caption.bold()).padding(8).background(.black.opacity(0.7), in: Capsule())
                        .padding(12).allowsHitTesting(false)
                }
            }
            .overlay {
                if !ready && !draggingLens && sample == nil {
                    ZStack {
                        Color.black.opacity(0.65)
                        if prepareError {
                            VStack(spacing: 10) {
                                if inspectingLens {
                                    Button(lang("Show corrections", "查看校正后")) { lensBefore = false }
                                        .buttonStyle(.bordered)
                                } else {
                                    Button(lang("Reset lens", "重置镜头")) { changeFrame(settings.geometry.withoutLens) }
                                        .buttonStyle(.bordered)
                                    Button(lang("Reset crop and lens", "重置裁切与镜头校正")) { changeFrame(Framing()) }
                                        .buttonStyle(.bordered)
                                }
                            }
                        } else { ProgressView() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
    }

    private func chooseFilm(_ film: FilmStock, mode: PrintMode? = nil) {
        guard film.profile != nil else {
            message = lang("The \(film.name) profile is missing or invalid. Reinstall the complete app.", "\(film.name) 配置缺失或已损坏，请重新安装完整应用。")
            return
        }
        let candidate = settings.choosing(film)
        apply(mode.map { candidate.printing($0) } ?? candidate)
    }

    private func stockTile(_ film: FilmStock) -> some View {
        let selected = settings.grade.stock == film
        return Button { chooseFilm(film) } label: {
            VStack(spacing: 4) {
                ZStack {
                    Color.gray.opacity(0.16)
                    if let frame = thumbs[film] {
                        Image(decorative: frame, scale: 1).resizable().scaledToFill()
                    } else if film.profile == nil {
                        Image(systemName: "exclamationmark.triangle")
                    }
                }.frame(width: 118, height: 62).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? accent : .clear, lineWidth: 2.5))
                Text(film.name).font(.subheadline.weight(.semibold)).foregroundStyle(selected ? accent : .white)
                Text("\(film.maker) · ISO \(film.iso)").font(.caption2).foregroundStyle(.secondary)
            }.frame(width: 118).lineLimit(1).minimumScaleFactor(0.72)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(film.maker) \(film.name), ISO \(film.iso), \(film.mono ? lang("black and white", "黑白") : lang("color", "彩色"))")
        .accessibilityIdentifier("stock." + film.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var filmstrip: some View {
        GeometryReader { proxy in
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(FilmStock.allCases) { film in stockTile(film).id(film) }
                    }.padding(.horizontal, 12)
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .onChange(of: settings.grade.stock, initial: true) { _, value in
                    if let value { reader.scrollTo(value, anchor: .center) }
                }
            }
        }
        .frame(maxWidth: 662).frame(height: 122)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .task(id: readySettings?.comparison) {
            guard let params = readySettings?.comparison else { return }
            do { try await Task.sleep(nanoseconds: 130_000_000) } catch { return }
            guard let image = try? PhotoSource.reduced(prepared.draft, edge: 240) else { return }
            let frames = await Self.renderStocks(image, params)
            if !Task.isCancelled, readySettings?.comparison == params { thumbs = frames }
        }
    }

    private static func renderStocks(_ image: CGImage, _ params: Settings) async -> [FilmStock: CGImage] {
        let job = Task.detached(priority: .userInitiated) {
            var frames: [FilmStock: CGImage] = [:]
            for film in FilmStock.allCases {
                if Task.isCancelled { break }
                frames[film] = params.choosing(film).render(image)
            }
            return frames
        }
        return await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
    }

    private func openComparison() {
        guard ready, !comparing else { return }
        editing(false)
        comparisons.removeAll()
        compared = false
        compareMode = settings.grade.printBalance
        comparing = true
    }

    // A comparison is a draft. Switching the print balance here never
    // commits a history step until the user chooses a stock.
    private func changeProof(_ value: PrintMode) {
        guard value != compareMode else { return }
        comparisons.removeAll()
        compared = false
        compareMode = value
    }

    private func closeComparison(_ film: FilmStock? = nil) {
        comparing = false
        comparisons.removeAll()
        compared = false
        if let film { chooseFilm(film, mode: compareMode) }
    }

    private var comparisonOverlay: some View {
        let snapshot = settings.comparison.printing(compareMode)
        let active = compareMode == settings.grade.printBalance || settings.grade.stock == .hp5
            ? settings.grade.stock : nil
        return FilmComparison(active: active, exposure: settings.ev,
                              mode: Binding(get: { compareMode }, set: changeProof),
                              original: prepared.frame, frames: comparisons, loaded: compared,
                              select: { closeComparison($0) }, cancel: { closeComparison() })
            .task(id: snapshot) {
                guard let source = try? PhotoSource.reduced(prepared.frame, edge: 1024) else { return }
                let frames = await Self.renderStocks(source, snapshot)
                guard !Task.isCancelled, comparing, settings.comparison.printing(compareMode) == snapshot else { return }
                comparisons = frames
                compared = true
                #if targetEnvironment(simulator)
                if smokeStep == 4 {
                    precondition(frames.count == FilmStock.allCases.count)
                    let restored = frames[.ektar]!.dataProvider!.data! as Data
                    precondition(restored == smokePixels)
                    closeComparison(.hp5)
                }
                #endif
            }
    }

    private var studioMenu: some View {
        Menu {
            if settings.grade.stock != nil {
                Button(lang("Switch to Studio · keep adjustments", "切换到工作室 · 保留调整")) { apply(settings.choosing(nil)) }
            }
            Section(lang("Synthetic looks · replace adjustments", "合成风格 · 替换当前调整")) {
                ForEach(Self.looks.indices, id: \.self) { i in
                    let look = Self.looks[i]
                    let name = lang(look.0, ["工作室","沙丘","峡湾","余烬","银影","青苔","暮色","白垩"][i])
                    Button { apply(look.1) } label: {
                        if settings.matches(look.1) { Label(name, systemImage: "checkmark") }
                        else { Text(name) }
                    }
                }
            }
        } label: {
            Label(lang("Studio looks", "工作室风格"), systemImage: "slider.horizontal.3").font(.caption.weight(.medium))
        }
    }

    private func control(_ title: String, _ id: String, _ binding: Binding<Double>,
                         range: ClosedRange<Double>, paired: Bool = false) -> some View {
        AdjustmentRow(title: title, id: "editor." + id, value: binding, range: range,
                      pairedWithBalance: paired, editing: editing)
    }

    private let balanceSpacing: CGFloat = 2

    private var whiteBalance: some View {
        VStack(alignment: .leading, spacing: balanceSpacing) {
            Label(lang("White balance", "白平衡"), systemImage: "thermometer.medium").font(.footnote.bold())
            AdjustmentRow(title: lang("Temperature", "色温"), id: "editor.temperature",
                          value: effect(\.temperature), range: -100...100, step: 1, format: "%+.0f",
                          gradient: [.blue, .gray, .orange], editing: editing)
            AdjustmentRow(title: lang("Tint", "色调"), id: "editor.tint",
                          value: effect(\.tint), range: -100...100, step: 1, format: "%+.0f",
                          gradient: [.green, .gray, Color(red: 0.98, green: 0.28, blue: 0.81)], editing: editing)
            Text(lang("Zero keeps the imported white balance.", "零点沿用导入时的白平衡。"))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.whiteBalance")
    }

    private func effect(_ key: WritableKeyPath<Grade, Double?>) -> Binding<Double> {
        Binding(get: { settings.grade[keyPath: key] ?? 0 }, set: { amount in
            settings.grade[keyPath: key] = amount == 0 ? nil : amount
        })
    }

    private func tab(_ isLens: Bool) -> some View {
        let selected = lensTab == isLens
        let title = isLens ? lang("Lens", "镜头校正") : lang("Adjust", "调色")
        return Button {
            editing(false)
            lensBefore = false
            lensTab = isLens
        } label: {
            Label(title, systemImage: isLens ? "camera.aperture" : "slider.horizontal.3")
                .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(selected ? Color.white.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(isLens ? "editor.lens" : "editor.tone")
    }

    private func tools(split: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) { tab(false); tab(true) }
                .padding(3).background(.black.opacity(0.23), in: RoundedRectangle(cornerRadius: 13))
                .padding(.horizontal, 10).padding(.top, 10)
            ScrollView {
                if lensTab {
                    LensPanel(base: project.original.lensDefault, isRAW: project.original.isRAW,
                              edit: Binding(get: { settings.geometry }, set: { settings = settings.framed($0) }),
                              before: $lensBefore, grid: $lensGrid, editing: editing)
                        .padding(16)
                } else {
                    adjustments(split: split)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(lensTab)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.1)))
    }

    private func adjustments(split: Bool) -> some View {
        // In the two-column iPad inspector, keep both gradients visible on first
        // opening without taking space from the photo or shrinking hit targets.
        VStack(alignment: .leading, spacing: split ? 5 : 11) {
            HStack {
                if let film = settings.grade.stock {
                    Button { inspectStock = film } label: {
                        HStack(spacing: 6) {
                            Text(film.name).font(.subheadline.bold()).foregroundStyle(.primary)
                            Image(systemName: "info.circle")
                        }.frame(minHeight: 32)
                    }.accessibilityLabel(lang("View \(film.name) curves and source", "查看 \(film.name) 曲线与来源"))
                } else {
                    Text(lang("Studio · synthetic", "工作室 · 合成风格")).font(.subheadline.bold())
                }
                Spacer()
                Button(lang("Reset", "重置")) {
                    apply(Settings(grade: Grade(stock: settings.grade.stock, printMode: settings.grade.printMode)))
                }.font(.caption)
            }
            if let film = settings.grade.stock, !film.mono {
                VStack(alignment: .leading, spacing: 5) {
                    Text(settings.grade.printBalance == .classic ? lang("Legacy positive", "旧版转正") : lang("Endura · Print balance", "Endura · 印相平衡"))
                        .font(.footnote.bold())
                    PrintSelector(mode: Binding(get: { settings.grade.printBalance },
                                                set: { apply(settings.printing($0)) }))
                    Text(settings.grade.printBalance.explanation(lang)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            let layout = split ? AnyLayout(HStackLayout(alignment: .top, spacing: 25)) : AnyLayout(VStackLayout(spacing: 15))
            layout {
                VStack(alignment: .leading, spacing: split ? balanceSpacing : 8) {
                    Label(lang("Light", "光线"), systemImage: "sun.max").font(.footnote.bold())
                    control(lang("Exposure · EV", "曝光 · EV"), "exposure", controls.ev, range: -2...2, paired: split)
                    control(lang("Contrast", "对比度"), "contrast", controls.grade.contrast, range: -0.5...0.5, paired: split)
                    if settings.grade.stock != .hp5 {
                        control(lang("Saturation", "饱和度"), "saturation", controls.grade.saturation, range: -1...1, paired: split)
                    }
                }
                if settings.grade.stock == .hp5 {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(lang("Black & white", "黑白"), systemImage: "circle.lefthalf.filled").font(.footnote.bold())
                        Text("ILFOTEC HC 1+31 · 6½ min · 20 °C").font(.caption2)
                        Text(lang("Color adjustments are kept for color film.", "切回彩色胶片时会恢复色彩调整。")).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    whiteBalance
                }
            }
            if settings.grade.stock != .hp5 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(lang("Color Balance", "色彩平衡"), systemImage: "circle.hexagongrid").font(.footnote.bold())
                        Spacer()
                        Button { var value = settings; value.grade.x = 0; value.grade.y = 0; apply(value) } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }.accessibilityLabel(lang("Reset balance", "重置色彩平衡"))
                    }
                    BalanceWheel(grade: controls.grade, editing: editing).frame(height: 132)
                }
            }
            Divider()
            Label(lang("Film finish", "胶片质感"), systemImage: "camera.filters").font(.footnote.bold())
            control(lang("Highlight roll-off", "高光过渡"), "rolloff", effect(\.protection), range: 0...1)
            control(lang("Grain", "颗粒"), "grain", effect(\.grain), range: 0...1)
            control(lang("Halation", "光晕"), "halation", effect(\.halation), range: 0...1)
            Text(lang("Simulated finish · SDR / sRGB", "模拟质感 · SDR / sRGB")).font(.caption2).foregroundStyle(.secondary)
            Divider()
            if settings.grade.stock == nil {
                DisclosureGroup(isExpanded: $showSpectrum) {
                    Picker(lang("Layer", "感光层"), selection: $layer) {
                        Text(lang("Red", "红")).tag(0)
                        Text(lang("Green", "绿")).tag(1)
                        Text(lang("Blue", "蓝")).tag(2)
                    }.pickerStyle(.segmented)
                    Spectrum(peaks: peaks, layer: layer, value: peak, editing: editing).frame(height: 84)
                    AdjustmentRow(title: lang("Peak wavelength", "峰值波长"), id: "editor.peak",
                                  value: peak, range: peakRange, step: 1, format: "%.0f nm",
                                  neutral: [620.0, 535, 450][layer], editing: editing)
                } label: {
                    Label(lang("Studio Sensitivity", "工作室感光曲线"), systemImage: "waveform.path").font(.footnote.bold())
                }
            }
            studioMenu.frame(minHeight: 32)
            Divider()
            recipePanel
        }
        .padding(.horizontal, 16)
        .padding(.vertical, split ? 8 : 16)
    }

    private func saveRecipe() {
        guard let bytes = try? JSONEncoder().encode(settings.colourRecipe) else {
            message = lang("Unable to save the recipe.", "未能保存配方。")
            return
        }
        recipe = String(decoding: bytes, as: UTF8.self)
        recipeNotice = lang("Recipe saved", "配方已保存")
    }

    private var recipePanel: some View {
        let stored = saved
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(lang("Recipe", "配方"), systemImage: "square.on.square").font(.footnote.bold())
                Spacer()
                if let stored {
                    Text(stored.grade.stock?.name ?? lang("Studio", "工作室"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(lang("Reuse film and colour on another photo. Crop and lens stay with each project.",
                      "把胶片和调色套用到另一张照片。裁切和镜头校正保留各自的设置。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(lang("Save recipe", "保存配方")) {
                    if let stored, stored.colourRecipe != settings.colourRecipe { replaceRecipe = true }
                    else { saveRecipe() }
                }.accessibilityIdentifier("recipe.save")
                Spacer()
                Button(lang("Apply saved", "应用配方")) {
                    if let stored {
                        apply(stored)
                        recipeNotice = lang("Recipe applied", "已应用配方")
                    }
                }.disabled(stored == nil).accessibilityIdentifier("recipe.apply")
            }.font(.caption).buttonStyle(.bordered)
            Text(recipeNotice.isEmpty ? lang("One recipe on this iPad", "本机可保存一份配方") : recipeNotice)
                .font(.caption2).foregroundStyle(recipeNotice.isEmpty ? Color.secondary : accent)
                .accessibilityIdentifier("recipe.status")
                .task(id: recipeNotice) {
                    guard !recipeNotice.isEmpty else { return }
                    do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
                    recipeNotice = ""
                }
        }
        .alert(lang("Replace saved recipe?", "覆盖已保存的配方？"), isPresented: $replaceRecipe) {
            Button(lang("Cancel", "取消"), role: .cancel) {}
            Button(lang("Replace", "覆盖"), role: .destructive) { saveRecipe() }
        } message: {
            Text(lang("Only one recipe is stored. Existing projects keep their edits.",
                      "本机仅保存一份配方，已编辑的项目不会改变。"))
        }
    }

    private var peaks: [Double] { [620 + settings.shift, 535 + settings.green, 450 + settings.blue] }
    private var peakRange: ClosedRange<Double> { [570.0...670.0, 505.0...565.0, 400.0...500.0][layer] }
    private var peak: Binding<Double> {
        Binding(get: { peaks[layer] }, set: { newValue in
            let value = max(peakRange.lowerBound, min(peakRange.upperBound, newValue.rounded()))
            switch layer {
            case 0: settings.shift = value - 620
            case 1: settings.green = value - 535
            default: settings.blue = value - 450
            }
        })
    }

    private func save(_ frame: CGImage, as type: UTType, previewOnly: Bool = false) {
        guard !inspectingLens, !adjusting, saving == nil, output != nil, completed == settings else { return }
        let photo = previewOnly ? nil : project.original, params = settings
        format = type
        message = ""
        saving = Task {
            defer { saving = nil }
            let worker = Task.detached(priority: .userInitiated) {
                if let photo {
                    return try photo.export(shift: params.shift, ev: params.ev, type: type,
                                            green: params.green, blue: params.blue, grade: params.grade,
                                            framing: params.geometry)
                }
                return try PhotoSource.encode(frame, type: type)
            }
            do {
                let data = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                 onCancel: { worker.cancel() })
                try Task.checkCancellation()
                document = PhotoFile(data)
                showSave = true
            } catch {
                if !Task.isCancelled { message = lang.explain(error) }
            }
        }
    }

    private func completeEdit(_ action: () -> Void) {
        editing(false)
        if persist(settings) { action() }
    }

    private func tool(_ label: String, _ icon: String, _ id: String,
                      lit: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).foregroundStyle(lit ? accent : Color.primary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(label).accessibilityIdentifier(id)
    }

    @ViewBuilder private var importActions: some View {
        Button { completeEdit(photos) } label: { Label(lang("Photos", "照片"), systemImage: "photo") }
        Button { completeEdit(files) } label: { Label(lang("Files · RAW", "文件 · RAW"), systemImage: "folder") }
    }

    private var adjustmentsButton: some View {
        tool(lang("Show or hide adjustments", "显示或隐藏调整面板"), "slider.horizontal.3",
             "editor.panel", lit: panel) { panel.toggle() }
    }
    private var gridButton: some View {
        tool(lang("Compare films", "胶片对比"), "square.grid.2x2", "editor.grid", action: openComparison)
    }
    private var compareButton: some View {
        tool(lang("Before and after", "前后对比"), "rectangle.lefthalf.inset.filled",
             "editor.split", lit: splitView) { splitView.toggle() }
    }

    private func cropTools() {
        lensBefore = false
        editing(false)
        showCrop = true
    }

    private func toolbar(width: CGFloat) -> some View {
        let wide = width >= 660
        let compact = width < 460
        return HStack(spacing: wide ? 6 : 0) {
            tool(lang("Projects", "返回项目"), "chevron.left", "editor.back") {
                completeEdit(back)
            }.keyboardShortcut(.cancelAction)
            if wide {
                Menu { importActions } label: {
                    Image(systemName: "photo.on.rectangle").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(lang("Open", "导入照片")).accessibilityIdentifier("editor.import")
            }
            if !compact {
                tool(lang("Undo", "撤销"), "arrow.uturn.backward", "editor.undo") { history.undo() }
                    .disabled(!history.canUndo).keyboardShortcut("z", modifiers: .command)
                tool(lang("Redo", "重做"), "arrow.uturn.forward", "editor.redo") { history.redo() }
                    .disabled(!history.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
            }
            Spacer(minLength: 0)
            if wide && !adjusting && (!ready || completed != readySettings) { ProgressView().controlSize(.small) }
            if width >= 360 {
                tool(lang("Crop and rotate", "裁切与旋转"), "crop.rotate",
                     "editor.crop", lit: settings.geometry.withoutLens != Framing(), action: cropTools)
                    .accessibilityValue(settings.geometry.withoutLens == Framing() ? "0" : "1")
            }
            compareButton
            gridButton.disabled(!ready || inspectingLens || adjusting)
            if wide {
                tool(lang("Show or hide film stocks", "显示或隐藏胶片栏"), "film", "editor.films",
                     lit: strip) { strip.toggle() }
                adjustmentsButton
                tool(lang("Settings", "设置"), "gearshape", "editor.settings", action: preferences)
            } else {
                adjustmentsButton
                Menu {
                    if width < 360 {
                        Button(lang("Crop and rotate", "裁切与旋转"), action: cropTools)
                            .accessibilityIdentifier("editor.crop")
                    }
                    if compact {
                        Button(lang("Undo", "撤销")) { history.undo() }.disabled(!history.canUndo)
                        Button(lang("Redo", "重做")) { history.redo() }.disabled(!history.canRedo)
                    }
                    Button(lang("Show or hide film stocks", "显示或隐藏胶片栏")) { strip.toggle() }
                    Button(lang("Settings", "设置"), action: preferences)
                    Divider()
                    importActions
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }.accessibilityLabel(lang("More", "更多"))
            }
            exportMenu(wide: wide)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, wide ? 16 : 4).frame(height: 50)
    }

    private func exportMenu(wide: Bool) -> some View {
        Menu {
            if let result = output {
                let size = settings.geometry.pixels(project.original.width, project.original.height)
                let w = Int(size.width)
                let h = Int(size.height)
                let tooLarge = project.original.width > 50_000_000 / project.original.height
                if project.original.isARW { Text(project.original.alpha7CII ? "Sony α7C II · ARW" : "Sony ARW") }
                Button(lang("Save preview PNG", "保存预览 PNG") + " · \(result.width) × \(result.height)") {
                    save(result, as: .png, previewOnly: true)
                }
                Section(lang("Full resolution", "全分辨率") + " · \(w) × \(h) · sRGB") {
                    Button(lang("Save JPEG", "保存 JPEG")) { save(result, as: .jpeg) }
                    Button(lang("Save PNG", "保存 PNG")) { save(result, as: .png) }
                }
                .disabled(tooLarge)
                if tooLarge { Text(lang("Over 50 MP · preview only", "超出 5000 万像素，仅可保存预览")) }
                let image = Image(decorative: result, scale: 1)
                ShareLink(item: image, preview: SharePreview("Emulsion", image: image)) { Text(lang("Share preview", "分享预览图")) }
            }
        } label: {
            Text(lang("Save", "导出")).font(.subheadline.bold()).padding(.horizontal, wide ? 15 : 9).padding(.vertical, 7)
                .background(accent, in: Capsule()).foregroundStyle(.black).frame(minHeight: 44)
        }
        .accessibilityIdentifier("editor.export")
        .disabled(inspectingLens || !ready || adjusting || completed != settings || output == nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                toolbar(width: geo.size.width)
            }.frame(height: 50)
            GeometryReader { geo in
                let wide = geo.size.width >= 760 && geo.size.width > geo.size.height
                let rail: CGFloat = wide && panel ? 266 : 0
                let bottom: CGFloat = !wide && panel ? min(370, geo.size.height * 0.41) : 0
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 8) {
                        preview
                        if strip { filmstrip }
                    }
                    .padding(.trailing, rail)
                    .padding(.bottom, bottom)
                    if panel {
                        if wide { tools(split: false).frame(width: rail - 10) }
                        else { tools(split: geo.size.width > 570).frame(height: bottom - 10).frame(maxHeight: .infinity, alignment: .bottom) }
                    }
                }.padding([.horizontal, .bottom], 10)
            }
        }
        .frame(width: inspectWideLayout ? 980 : nil, height: inspectWideLayout ? 700 : nil)
        .background(Color(white: 0.055)).preferredColorScheme(.dark)
        .tint(accent)
        .disabled(comparing)
        .accessibilityHidden(comparing)
        .overlay {
            if comparing { comparisonOverlay }
        }
        .onChange(of: settled) { _, value in
            if let value { _ = persist(value) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { editing(false); _ = persist(settings) }
        }
        .onChange(of: panel) { _, showing in
            if !showing { editing(false); lensBefore = false }
        }
        .onChange(of: settings) { _, _ in
            if inspectingLens { lensBefore = false }
            if !draggingLens && lensSample?.params != settings { lensSample = nil }
        }
        .fullScreenCover(isPresented: $showCrop) {
            CropEditor(project: project, settings: settings, commit: changeFrame, cancel: { showCrop = false })
                .environment(\.appLanguage, lang)
        }
        .sheet(item: $inspectStock) { film in FilmInfo(film: film, mode: settings.grade.printBalance) }
        .statusBarHidden(true)
        .alert("Emulsion", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button(lang("OK", "好")) { message = "" }
        } message: { Text(message) }
        .disabled(saving != nil)
        .overlay {
            if saving != nil {
                VStack(spacing: 12) {
                    ProgressView(lang("Preparing export…", "正在准备导出…"))
                    if saving != nil { Button(lang("Cancel", "取消")) { saving?.cancel() } }
                }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .fileExporter(isPresented: $showSave, document: document, contentType: format,
                      defaultFilename: "Emulsion") { result in
            if case .failure(let error) = result { message = lang.explain(error) }
        }
        .onChange(of: showSave) { _, active in if !active { document = nil } }
        .onDisappear { saving?.cancel() }
        .task(id: preparation) {
            if let target = preparation { await prepareFrame(target) }
        }
        .task(id: adjusting && (ready || draggingLens)) {
            if adjusting && (ready || draggingLens) { await streamDrafts() }
        }
        .task(id: readySettings) {
            guard let params = readySettings else { return }
            await finishPreview(params)
        }
    }

    // One draft worker at a time. A long drag may replace pending states but
    // never cancels a frame just because another slider tick arrived.
    private func streamDrafts() async {
        var previous: Settings?
        let lens = draggingLens
        // Geometry must always be calculated from the uncropped input.
        let source = lens ? prepared.lensDraft : prepared.draft
        if lens && prepared.geometry.lens != settings.geometry.lens { return }
        while adjusting && !Task.isCancelled {
            let params = settings
            if previous == params {
                do { try await Task.sleep(nanoseconds: 8_000_000) } catch { return }
                continue
            }
            let start = ContinuousClock.now
            let job = Task.detached(priority: .userInitiated) { () -> (CGImage, CGImage)? in
                let base: CGImage
                if lens {
                    guard let mapped = params.geometry.image(source) else { return nil }
                    base = mapped
                } else {
                    base = source
                }
                guard let frame = params.render(base) else { return nil }
                return (base, frame)
            }
            let result = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard adjusting, lens == draggingLens, !Task.isCancelled else { return }
            if let result {
                if lens {
                    lensSample = LensSample(params: params, source: result.0, result: result.1)
                } else {
                    output = result.1
                }
                completed = nil
                #if targetEnvironment(simulator)
                draftCount += 1
                #endif
            }
            previous = params
            do { try await Task.sleep(until: start.advanced(by: .milliseconds(24)), clock: .continuous) }
            catch { return }
        }
    }

    private func finishPreview(_ params: Settings) async {
            let source = prepared.frame
            let job = Task.detached(priority: .userInitiated) { params.render(source) }
            let result = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled, readySettings == params else { return }
            lensSample = nil
            output = result
            completed = result == nil ? nil : params
            #if targetEnvironment(simulator)
            if let result, smokeStep > 0 { await exerciseEditor(result); return }
            if let result, params == .initial, ProcessInfo.processInfo.arguments.contains("--smoke-test"),
               !ProcessInfo.processInfo.arguments.contains("--interaction-test") {
                smokeStage("preview pixel checks")
                guard Self.verifyPreview(result) else {
                    message = "Preview failed reference check."
                    return
                }
                let ramp = (0...255).map { Studio.shoulder(Double($0) / 128, amount: 1) }
                precondition(zip(ramp, ramp.dropFirst()).allSatisfy { $0.0 < $0.1 })
                precondition(ramp[64] == 0.5 && ramp[255] < 1)
                let old = Data(#"{"contrast":0,"saturation":0,"x":0,"y":0}"#.utf8)
                precondition((try? JSONDecoder().decode(Grade.self, from: old)) == Grade())
                smokeStage("finish, history and export checks")
                let stats = Studio.verifyFinish()
                EditHistory.verify(source)
                smokeStage("export round trip")
                do { try PhotoSource.verifyExport() } catch { fatalError("Export test failed: \(error)") }
                let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("preview-ready")
                smokeStage("wait for strip")
                for _ in 0..<150 {
                    if thumbs.count == FilmStock.allCases.count { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                precondition(thumbs.count == FilmStock.allCases.count)
                try? "History + pixel replay + JPEG + PNG verified. \(stats) Rendered: \(result.width)x\(result.height)".write(to: marker, atomically: true, encoding: .utf8)
                let captured = marker.deletingLastPathComponent().appendingPathComponent("portrait-ready")
                // A busy simulator can take over 30 seconds to return its first screenshot.
                for _ in 0..<1500 {
                    if FileManager.default.fileExists(atPath: captured.path) { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                precondition(FileManager.default.fileExists(atPath: captured.path))
                smokeStage("film detail")
                inspectStock = .portra
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                captureEditor("curves.png", wide: false)
                inspectStock = nil
                try? await Task.sleep(nanoseconds: 700_000_000)
                inspectWideLayout = true
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                captureEditor("wide.png", wide: true)
                smokeStage("divider interactions")
                splitView = true
                try? await Task.sleep(nanoseconds: 600_000_000)
                captureEditor("split.png", wide: true)
                func canvas(in view: UIView) -> PhotoViewport? {
                    if let v = view as? PhotoViewport { return v }
                    for child in view.subviews { if let v = canvas(in: child) { return v } }
                    return nil
                }
                let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first!
                let view = canvas(in: scene.windows.first(where: { $0.isKeyWindow })!)!
                view.verifyInteraction()
                smokeStage("five-film comparison")
                splitView = false
                openComparison()
                for _ in 0..<240 {
                    if compared { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                precondition(compared && comparisons.count == FilmStock.allCases.count)
                let originalFrame = result.dataProvider!.data! as Data
                let tile = comparisons[.portra]!.dataProvider!.data! as Data
                precondition(originalFrame == tile)
                try? await Task.sleep(nanoseconds: 500_000_000)
                captureEditor("comparison.png", wide: true)
                changeProof(.neutral)
                for _ in 0..<240 {
                    if compared { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                precondition(compared && comparisons.count == FilmStock.allCases.count && settings == .initial)
                let neutral = comparisons[.portra]!.dataProvider!.data! as Data
                precondition(neutral != tile)
                let reference = Settings.initial.printing(.neutral).render(source)!.dataProvider!.data! as Data
                precondition(neutral == reference)
                try? await Task.sleep(nanoseconds: 500_000_000)
                captureEditor("neutral.png", wide: true)
                closeComparison()
                precondition(!history.canUndo && !comparing && comparisons.isEmpty)
                try? await Task.sleep(nanoseconds: 200_000_000)
                smokeStep = 1
                apply(Settings(ev: 0.5, grade: Grade(contrast: 0.2, protection: 0.85, grain: 0.55, halation: 0.75, stock: .ektar, printMode: .neutral)))
            }
            #endif
            if result == nil {
                if let film = settings.grade.stock, film.profile == nil || (!film.mono && settings.grade.printBalance != .classic && OpticalPrint.load(film, settings.grade.printBalance) == nil) {
                    message = lang("Film or print data unavailable. Choose a different mode or reinstall the complete app.", "胶片或印相数据不可用，请尝试其他模式或重新安装完整应用。")
                } else {
                    message = lang("Preview unavailable. Try a smaller photo or reset the adjustments.", "无法生成预览。请重置调整或尝试尺寸较小的照片。")
                }
            }
    }
}

private struct PrintSelector: View {
    @Environment(\.appLanguage) private var lang
    @Binding var mode: PrintMode
    var body: some View {
        Picker(lang("Color print balance", "彩色印相平衡"), selection: $mode) {
            ForEach(PrintMode.allCases, id: \.self) { item in
                Text(item.short(lang)).tag(item).accessibilityLabel(item.heading(lang))
            }
        }.pickerStyle(.segmented)
    }
}

private struct FilmComparison: View {
    @Environment(\.appLanguage) private var lang
    let active: FilmStock?
    let exposure: Double
    @Binding var mode: PrintMode
    let original: CGImage
    let frames: [FilmStock: CGImage]
    let loaded: Bool
    let select: (FilmStock) -> Void
    let cancel: () -> Void

    private func tile(_ film: FilmStock, width: CGFloat, height: CGFloat) -> some View {
        let selected = film == active
        return Button { select(film) } label: {
            VStack(spacing: 0) {
                ZStack {
                    Color.black.opacity(0.42)
                    if let frame = frames[film] {
                        Image(decorative: frame, scale: 1).resizable().scaledToFit()
                    } else if loaded {
                        Label(lang("Unavailable", "暂不可用"), systemImage: "exclamationmark.triangle").font(.caption)
                    } else {
                        ProgressView()
                    }
                }.frame(width: width, height: max(1, height-44))
                HStack(spacing: 6) {
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                    ViewThatFits(in: .horizontal) {
                        Text("\(film.maker) \(film.name)").fixedSize()
                        Text(film.name).lineLimit(1).minimumScaleFactor(0.72)
                    }.font(.subheadline.bold())
                    Spacer(minLength: 0)
                    if width > 315 {
                        Text("ISO \(film.iso)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 12).frame(width: width, height: 44)
            }
            .frame(width: width, height: height)
            .background(Color(white: 0.125))
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(frames[film] == nil)
        .accessibilityIdentifier("compare." + film.rawValue)
        .accessibilityLabel(lang("Use ", "应用") + "\(film.maker) \(film.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = geo.size.width >= 600 ? 14 : 7
            let columns = geo.size.width > geo.size.height && geo.size.width > 600 ? 3 : 2
            let rows = (FilmStock.allCases.count + columns) / columns
            let width = max(1, (geo.size.width - CGFloat(columns + 1) * gap) / CGFloat(columns))
            let height = max(64, (geo.size.height - 98 - CGFloat(rows + 1) * gap) / CGFloat(rows))
            VStack(spacing: gap) {
                HStack(spacing: 10) {
                    if geo.size.width >= 575 { Text(lang("Compare films", "对比胶片")).font(.headline) }
                    Spacer(minLength: 0)
                    PrintSelector(mode: $mode).frame(maxWidth: 314)
                    Spacer(minLength: 0)
                    if geo.size.width >= 680 {
                        Text(String(format: "%+.2f EV", exposure)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Button(lang("Cancel", "取消"), action: cancel).frame(minHeight: 44).keyboardShortcut(.cancelAction)
                }.frame(height: 48)
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: gap), count: columns), spacing: gap) {
                        VStack(spacing: 0) {
                            Image(decorative: original, scale: 1).resizable().scaledToFit()
                                .frame(width: width, height: max(1, height - 44))
                                .background(Color.black.opacity(0.42))
                            Text(lang("Original", "原图")).font(.subheadline.bold())
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                                .frame(height: 44)
                        }
                        .background(Color(white: 0.125)).clipShape(RoundedRectangle(cornerRadius: 13))
                        ForEach(FilmStock.allCases) { film in
                            tile(film, width: width, height: height)
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
                Text(mode.explanation(lang) + lang(" Tap a film to apply.", "点按任意胶片即可应用。"))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(height: 44)
            }.padding(.horizontal, gap)
        }
        .background(Color(white: 0.055).ignoresSafeArea())
        .accessibilityAction(.escape) { cancel() }
    }
}

private struct Spectrum: View {
    @Environment(\.appLanguage) private var lang
    let peaks: [Double]
    let layer: Int
    @Binding var value: Double
    let editing: (Bool) -> Void
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                let colors: [Color] = [.orange, .mint, .cyan]
                for i in [0,1,2] {
                    let center = peaks[i]
                    var path = Path()
                    for k in 0...80 {
                        let x = CGFloat(k) * size.width / 80
                        let z = (380 + 5 * Double(k) - center) / 29
                        let y = size.height - 14 - (size.height - 26) * CGFloat(exp(-0.5 * z * z))
                        let point = CGPoint(x: x, y: y)
                        if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(colors[i].opacity(layer == i ? 1 : 0.55)), lineWidth: layer == i ? 3 : 1.5)
                }
                let x = CGFloat((peaks[layer] - 380) / 400) * size.width
                context.fill(Path(ellipseIn: CGRect(x: x-6, y: 6, width: 12, height: 12)), with: .color(colors[layer]))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).updating($dragging) { _, active, _ in active = true }.onChanged { event in
                editing(true)
                value = 380 + 400 * Double(event.location.x / max(1,geo.size.width))
            }.onEnded { _ in editing(false) })
        }.accessibilityLabel(lang("Layer sensitivities from 380 to 780 nanometers", "380 至 780 纳米的感光层响应曲线"))
        .onChange(of: dragging) { _, active in if !active { editing(false) } }
        .onDisappear { if dragging { editing(false) } }
    }
}

private struct BalanceWheel: View {
    @Environment(\.appLanguage) private var lang
    @Binding var grade: Grade
    let editing: (Bool) -> Void
    @GestureState private var dragging = false
    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) * 0.47
            let colors = (0...12).map { Color(hue: Double($0)/12, saturation: 0.8, brightness: 0.94) }
            ZStack {
                Circle().fill(AngularGradient(colors: colors, center: .center))
                Circle().fill(RadialGradient(colors: [.gray, .gray.opacity(0.85), .clear],
                                             center: .center, startRadius: 0, endRadius: radius))
                Circle().stroke(.white.opacity(0.6), lineWidth: 1)
                Circle().stroke(.white, lineWidth: 2).frame(width: 12, height: 12).shadow(radius: 2)
                    .offset(x: CGFloat(grade.x)*radius, y: CGFloat(grade.y)*radius)
            }
            .frame(width: 2*radius, height: 2*radius)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($dragging) { _, active, _ in active = true }.onChanged { event in
                editing(true)
                let x = Double(event.location.x / radius - 1)
                let y = Double(event.location.y / radius - 1)
                let scale = max(1.0, hypot(x,y))
                grade.x = x/scale
                grade.y = y/scale
            }.onEnded { _ in editing(false) })
            .position(x: geo.size.width/2, y: geo.size.height/2)
        }.accessibilityLabel(lang("Color balance", "色彩平衡"))
        .onChange(of: dragging) { _, active in if !active { editing(false) } }
        .onDisappear { if dragging { editing(false) } }
    }
}
