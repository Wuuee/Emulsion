import UniformTypeIdentifiers
import SwiftUI
import PhotosUI
import ImageIO
import UIKit

@main
struct EmulsionApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

private struct Settings: Equatable, Codable {
    var shift = 0.0
    var green = 0.0
    var blue = 0.0
    var ev = 0.0
    var grade = Grade()
    var revision = 0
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
        return abs(shift) <= 50 && abs(green) <= 30 && abs(blue) <= 50 && abs(ev) <= 2
            && abs(grade.contrast) <= 0.5 && abs(grade.saturation) <= 1
            && hypot(grade.x,grade.y) <= 1.000001
            && channels.allSatisfy { (0.0...1.0).contains($0 ?? 0) }
    }
    func matches(_ other: Settings) -> Bool {
        var copy = other
        copy.revision = revision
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
        precondition(initial.grade.stock == .portra && initial.grade.printBalance == .proof)
        let legacy = Data(#"{"contrast":0,"saturation":0,"x":0,"y":0,"stock":"kodak_portra_400"}"#.utf8)
        let old = try! JSONDecoder().decode(Grade.self, from: legacy)
        precondition(old.printBalance == .classic)
        precondition(Settings(grade: old).comparison.choosing(.ektar).grade.printBalance == .classic)
        precondition(Settings().comparison.choosing(.ektar).grade.printBalance == .proof)
        h.apply(initial.printing(.neutral))
        precondition(h.current.grade.printBalance == .neutral)
        h.undo()
        precondition(h.current == initial)
        h.redo()
        precondition(h.current == initial.printing(.neutral))
        h = EditHistory()
        var test = initial
        test.ev = -0.67
        test.grade = Grade(contrast: 0.11, saturation: 0.23, x: -0.35, y: 0.1,
                           protection: 0.3, grain: 0.29, halation: 0.45, stock: .ektar, printMode: .neutral)
        h.apply(test)
        h.apply(test.choosing(.hp5))
        let mono = h.current
        precondition(mono.choosing(.ektar) == test)
        let json = try! JSONEncoder().encode(mono)
        let decoded = try! JSONDecoder().decode(Settings.self, from: json)
        precondition(decoded == mono && decoded.valid)
        let bytesMono = mono.render(image)!.dataProvider!.data! as Data
        for i in stride(from: 0, to: bytesMono.count, by: 4) {
            precondition(bytesMono[i] == bytesMono[i+1] && bytesMono[i] == bytesMono[i+2])
        }
        h.undo()
        precondition(h.current == test)
        h.redo()
        precondition(h.current == mono)
        h = EditHistory()
        let look = Settings(shift: 25, ev: 0.25, revision: 99)
        h.apply(look)
        let first = h.current
        precondition(first.revision == 0 && first.matches(look))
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
        precondition(output != bytes(first))
        h.undo()
        precondition(h.current == first && h.canRedo)
        h.undo()
        precondition(h.current == initial && !h.canUndo)
        h.redo()
        h.editing(true)
        h.update(initial)
        h.update(first)
        h.editing(false)
        h.apply(first)
        precondition(h.canRedo)
        h.redo()
        precondition(h.current == edited && bytes(h.current) == output)
        h.undo()
        h.apply(initial)
        precondition(!h.canRedo)
        for i in 1...60 { h.apply(Settings(ev: Double(i) / 100)) }
        for _ in 0..<51 { h.undo() }
        precondition(!h.canUndo && h.current.ev == 0.1)
        h.changePhoto()
        precondition(!h.canRedo && !h.canUndo && h.current.revision == 1)
    }
    #endif
}

struct ContentView: View {
    private let accent = Color(red: 0.22, green: 0.63, blue: 1.0)
    @AppStorage("studio.recipe") private var recipe = ""
    @State private var layer = 0
    @State private var history = EditHistory()
    private var settings: Settings {
        get { history.current }
        nonmutating set { history.update(newValue) }
    }
    private var controls: Binding<Settings> {
        Binding(get: { settings }, set: { settings = $0 })
    }
    private func editing(_ active: Bool) { history.editing(active) }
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
    // Native preview, independent numerical checks and a four-stock sample for review.
    private static func verifyPreview(_ first: CGImage) -> Bool {
        guard let source = sample() else { return false }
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
            (.pro400h, [172, 55, 26]), (.hp5, [109, 109, 109])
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
        let size = CGSize(width: 1596, height: 1034)
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.065, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for i in frames.indices {
                let film = stocks[i].0
                let x = CGFloat(20 + 788*(i%2)), y = CGFloat(20 + 507*(i/2))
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
    @GestureState private var holding = false
    @State private var zoomed = false
    #if targetEnvironment(simulator)
    @State private var smokeStep = 0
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
            let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("film-ready")
            try! "Stock selection, preserved edits and undo verified. Proof, neutral comparison, cancel and preview replay matched.".write(to: marker, atomically: true, encoding: .utf8)
            smokeStep = 6
        default: break
        }
    }
    #endif
    @State private var inspectWideLayout = false

    private func apply(_ value: Settings) {
        history.apply(value)
        original = false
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
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.1)
                if let frame = (original || holding) ? input : (output ?? input) {
                    Image(decorative: frame, scale: 1).resizable()
                        .aspectRatio(contentMode: zoomed ? .fill : .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped().accessibilityLabel("Photograph")
                }
                if holding || original {
                    Text("Original").font(.caption.bold()).padding(8).background(.thinMaterial, in: Capsule())
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { zoomed.toggle() }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.18).sequenced(before: DragGesture(minimumDistance: 0))
                .updating($holding) { state, hold, _ in
                    if case .second(true, _) = state { hold = true }
                })
        }.clipped()
    }

    private func chooseFilm(_ film: FilmStock, mode: PrintMode? = nil) {
        guard film.profile != nil else {
            message = "The \(film.name) profile is missing or invalid. Reinstall the complete app."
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
        .accessibilityLabel("\(film.maker) \(film.name), ISO \(film.iso), \(film.mono ? "black and white" : "color")")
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
        .frame(maxWidth: 532).frame(height: 122)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .task(id: settings.comparison) {
            let params = settings.comparison
            guard let source = input else { return }
            do { try await Task.sleep(nanoseconds: 130_000_000) } catch { return }
            let ratio = 240 / CGFloat(max(source.width, source.height))
            let size = CGSize(width: max(1, CGFloat(source.width)*ratio), height: max(1, CGFloat(source.height)*ratio))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIImage(cgImage: source).draw(in: CGRect(origin: .zero, size: size))
            }
            guard let image = small.cgImage else { return }
            let frames = await Self.renderStocks(image, params)
            if !Task.isCancelled, settings.comparison == params { thumbs = frames }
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
        guard input != nil, !comparing else { return }
        comparisons.removeAll()
        compared = false
        compareMode = settings.grade.printBalance
        original = false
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
                              frames: comparisons, loaded: compared,
                              select: { closeComparison($0) }, cancel: { closeComparison() })
            .task(id: snapshot) {
                guard let source = input else { return }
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
                Button("Switch to Studio · keep adjustments") { apply(settings.choosing(nil)) }
            }
            Section("Synthetic looks · replace adjustments") {
                ForEach(Self.looks.indices, id: \.self) { i in
                    let look = Self.looks[i]
                    Button { apply(look.1) } label: {
                        if settings.matches(look.1) { Label(look.0, systemImage: "checkmark") }
                        else { Text(look.0) }
                    }
                }
            }
        } label: {
            Label("Studio looks", systemImage: "slider.horizontal.3").font(.caption.weight(.medium))
        }
    }

    private func control(_ title: String, _ binding: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%+.2f", binding.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }.font(.caption)
            Slider(value: binding, in: range, step: 0.01, onEditingChanged: editing).accessibilityLabel(title)
        }
    }

    private func effect(_ key: WritableKeyPath<Grade, Double?>) -> Binding<Double> {
        Binding(get: { settings.grade[keyPath: key] ?? 0 }, set: { amount in
            settings.grade[keyPath: key] = amount == 0 ? nil : amount
        })
    }

    private func tools(split: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    if let film = settings.grade.stock {
                        Button { inspectStock = film } label: {
                            HStack(spacing: 6) {
                                Text(film.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                Image(systemName: "info.circle")
                            }.frame(minHeight: 32)
                        }.accessibilityLabel("View \(film.name) curves and source")
                    } else {
                        Text("Studio · synthetic").font(.subheadline.bold())
                    }
                    Spacer()
                    Button("Reset") {
                        apply(Settings(grade: Grade(stock: settings.grade.stock, printMode: settings.grade.printMode)))
                    }.font(.caption)
                }
                if let film = settings.grade.stock, !film.mono {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(settings.grade.printBalance == .classic ? "Legacy positive" : "Endura · Print balance")
                            .font(.footnote.bold())
                        PrintSelector(mode: Binding(get: { settings.grade.printBalance },
                                                    set: { apply(settings.printing($0)) }))
                        Text(settings.grade.printBalance.detail).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                let layout = split ? AnyLayout(HStackLayout(alignment: .top, spacing: 25)) : AnyLayout(VStackLayout(spacing: 15))
                layout {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Light", systemImage: "sun.max").font(.footnote.bold())
                        control("Exposure · EV", controls.ev, range: -2...2)
                        control("Contrast", controls.grade.contrast, range: -0.5...0.5)
                        if settings.grade.stock != .hp5 {
                            control("Saturation", controls.grade.saturation, range: -1...1)
                        }
                    }
                    if settings.grade.stock == .hp5 {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Black & white", systemImage: "circle.lefthalf.filled").font(.footnote.bold())
                            Text("ILFOTEC HC 1+31 · 6½ min · 20 °C").font(.caption2)
                            Text("Color adjustments are kept for color film.").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Color Balance", systemImage: "circle.hexagongrid").font(.footnote.bold())
                                Spacer()
                                Button { var value = settings; value.grade.x = 0; value.grade.y = 0; apply(value) } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                }.accessibilityLabel("Reset balance")
                            }
                            BalanceWheel(grade: controls.grade, editing: editing).frame(height: 132)
                        }
                    }
                }
                Divider()
                Label("Film finish", systemImage: "camera.filters").font(.footnote.bold())
                control("Highlight roll-off", effect(\.protection), range: 0...1)
                control("Grain", effect(\.grain), range: 0...1)
                control("Halation", effect(\.halation), range: 0...1)
                Text("Simulated finish · SDR / sRGB").font(.caption2).foregroundStyle(.secondary)
                Divider()
                if let film = settings.grade.stock {
                    Button { inspectStock = film } label: {
                        Label("Film curves & source", systemImage: "waveform.path").font(.footnote.bold())
                    }.frame(minHeight: 32)
                } else {
                    DisclosureGroup(isExpanded: $showSpectrum) {
                        Picker("Layer", selection: $layer) {
                            Text("Red").tag(0)
                            Text("Green").tag(1)
                            Text("Blue").tag(2)
                        }.pickerStyle(.segmented)
                        Spectrum(peaks: peaks, layer: layer, value: peak, editing: editing).frame(height: 84)
                        Text("Peak · \(Int(peak.wrappedValue)) nm").font(.caption.monospacedDigit())
                        Slider(value: peak, in: peakRange, step: 1, onEditingChanged: editing).accessibilityLabel("Peak wavelength")
                    } label: {
                        Label("Studio Sensitivity", systemImage: "waveform.path").font(.footnote.bold())
                    }
                }
                Button(action: openComparison) {
                    Label("Compare four films", systemImage: "square.grid.2x2").font(.footnote.bold())
                }.frame(minHeight: 34).disabled(input == nil)
                studioMenu.frame(minHeight: 32)
                Divider()
                HStack {
                    Button("Save recipe") {
                        if let bytes = try? JSONEncoder().encode(settings) { recipe = String(decoding: bytes, as: UTF8.self) }
                    }
                    Spacer()
                    Button("Apply saved") { if let s = saved { apply(s) } }.disabled(saved == nil)
                }.font(.caption).buttonStyle(.bordered)
                Button("Load sample") {
                    selection = nil; sourcePhoto = nil; input = Self.sample(); output = nil
                    original = false; message = ""; history.changePhoto()
                }.font(.caption)
            }.padding(16)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.1)))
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
            original = false
        })
    }

    private func save(_ frame: CGImage, as type: UTType, previewOnly: Bool = false) {
        guard saving == nil, output != nil, completed == settings else { return }
        let photo = previewOnly ? nil : sourcePhoto, params = settings
        format = type
        message = ""
        saving = Task {
            defer { saving = nil }
            let worker = Task.detached(priority: .userInitiated) {
                if let photo { return try photo.export(shift: params.shift, ev: params.ev, type: type, green: params.green, blue: params.blue, grade: params.grade) }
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

    private func toolbar(width: CGFloat) -> some View {
        HStack(spacing: width < 540 ? 0 : 8) {
            PhotosPicker(selection: $selection, matching: .images) {
                Label("Open", systemImage: "photo.on.rectangle").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            Button { history.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.disabled(!history.canUndo).accessibilityLabel("Undo")
                .keyboardShortcut("z", modifiers: .command)
            Button { history.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.disabled(!history.canRedo).accessibilityLabel("Redo")
                .keyboardShortcut("z", modifiers: [.command, .shift])
            Spacer()
            if completed != settings && width >= 540 { ProgressView().controlSize(.small) }
            Button { original.toggle() } label: {
                Image(systemName: "rectangle.lefthalf.inset.filled").foregroundStyle(original ? accent : .white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Compare original")
            if width >= 470 {
                Button(action: openComparison) {
                    Image(systemName: "square.grid.2x2")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.disabled(input == nil).accessibilityLabel("Compare four films")
            }
            Button { strip.toggle() } label: {
                Image(systemName: "film").foregroundStyle(strip ? accent : .white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Show or hide film stocks")
            Button { panel.toggle() } label: {
                Image(systemName: "slider.horizontal.3").foregroundStyle(panel ? accent : .white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Show or hide adjustments")
            Menu {
                if let result = output {
                    let w = sourcePhoto?.width ?? result.width
                    let h = sourcePhoto?.height ?? result.height
                    if sourcePhoto != nil {
                        Button("Save preview PNG · \(result.width) × \(result.height)") {
                            save(result, as: .png, previewOnly: true)
                        }
                    }
                    Section("Full size · \(w) × \(h) · sRGB") {
                        Button("Save JPEG") { save(result, as: .jpeg) }
                        Button("Save PNG") { save(result, as: .png) }
                    }
                    .disabled(w > 50_000_000 / h)
                    if w > 50_000_000 / h { Text("Over 50 MP · preview only") }
                    let image = Image(decorative: result, scale: 1)
                    ShareLink(item: image, preview: SharePreview("Emulsion", image: image)) { Text("Share preview") }
                }
            } label: {
                Text("Save").font(.subheadline.bold()).padding(.horizontal, width < 540 ? 6 : 14).padding(.vertical, 6)
                    .background(accent, in: Capsule())
            }.disabled(original || completed != settings || output == nil)
        }
        .labelStyle(.iconOnly).foregroundStyle(.white)
        .padding(.horizontal, width < 540 ? 2 : 16).frame(height: 46)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                toolbar(width: geo.size.width).overlay {
                    if geo.size.width > 740 {
                        Text("Emulsion").font(.subheadline.weight(.semibold)).allowsHitTesting(false)
                    }
                }
            }.frame(height: 46)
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
        .onChange(of: settings) { _, _ in original = false }
        .onChange(of: settings.revision) { _, _ in zoomed = false; thumbs = [:] }
        .sheet(item: $inspectStock) { film in FilmInfo(film: film, mode: settings.grade.printBalance) }
        .alert("Emulsion", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("OK") { message = "" }
        } message: { Text(message) }
        .disabled(saving != nil || importing)
        .overlay {
            if saving != nil || importing {
                VStack(spacing: 12) {
                    ProgressView(importing ? "Opening photo…" : "Preparing export…")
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
                Studio.render(source, shift: params.shift, ev: params.ev, green: params.green, blue: params.blue, grade: params.grade)
            }
            let result = await withTaskCancellationHandler(operation: { await job.value },
                                                           onCancel: { job.cancel() })
            guard !Task.isCancelled, settings == params else { return }
            output = result; completed = params
            #if targetEnvironment(simulator)
            if let result, smokeStep > 0 { await exerciseEditor(result); return }
            if let result, params == .initial, ProcessInfo.processInfo.arguments.contains("--smoke-test") {
                guard Self.verifyPreview(result) else {
                    message = "Preview failed reference check."
                    return
                }
                let ramp = (0...255).map { Studio.shoulder(Double($0) / 128, amount: 1) }
                precondition(zip(ramp, ramp.dropFirst()).allSatisfy { $0.0 < $0.1 })
                precondition(ramp[64] == 0.5 && ramp[255] < 1)
                let old = Data(#"{"contrast":0,"saturation":0,"x":0,"y":0}"#.utf8)
                precondition((try? JSONDecoder().decode(Grade.self, from: old)) == Grade())
                let stats = Studio.verifyFinish()
                EditHistory.verify(source)
                do { try PhotoSource.verifyExport() } catch { fatalError("Export test failed: \(error)") }
                let marker = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("preview-ready")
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
                inspectStock = .portra
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                captureEditor("curves.png", wide: false)
                inspectStock = nil
                try? await Task.sleep(nanoseconds: 700_000_000)
                inspectWideLayout = true
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                captureEditor("wide.png", wide: true)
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
                precondition(compared && comparisons.count == 4 && settings == .initial)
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
                    message = "Film or print data unavailable. Choose a different mode or reinstall the complete app."
                } else {
                    message = "Preview unavailable. Try a smaller photo or reset the adjustments."
                }
            }
        }
        .task(id: selection) {
            guard let item = selection else { return }
            importing = true
            defer { importing = false; if selection == item { selection = nil } }
            do {
                guard let bytes = try await item.loadTransferable(type: Data.self) else { throw PhotoError.decode }
                try Task.checkCancellation()
                let (photo, frame) = try await Task.detached(priority: .userInitiated) {
                    let source = try PhotoSource(bytes)
                    return (source, try source.decode(preview: true))
                }.value
                try Task.checkCancellation()
                sourcePhoto = photo
                message = ""; input = frame; output = nil; original = false
                history.changePhoto()
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}

private struct PrintSelector: View {
    @Binding var mode: PrintMode
    var body: some View {
        Picker("Color print balance", selection: $mode) {
            ForEach(PrintMode.allCases, id: \.self) { item in
                Text(item.label).tag(item).accessibilityLabel(item.title)
            }
        }.pickerStyle(.segmented)
    }
}

private struct FilmComparison: View {
    let active: FilmStock?
    let exposure: Double
    @Binding var mode: PrintMode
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
                        Label("Unavailable", systemImage: "exclamationmark.triangle").font(.caption)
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
        .accessibilityLabel("Use \(film.maker) \(film.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = geo.size.width >= 600 ? 14 : 7
            let width = max(1, (geo.size.width - 3 * gap) / 2)
            let height = max(60, (geo.size.height - 104 - 3 * gap) / 2)
            VStack(spacing: gap) {
                HStack(spacing: 10) {
                    if geo.size.width >= 575 { Text("Compare films").font(.headline) }
                    Spacer(minLength: 0)
                    PrintSelector(mode: $mode).frame(maxWidth: 314)
                    Spacer(minLength: 0)
                    if geo.size.width >= 680 {
                        Text(String(format: "%+.2f EV", exposure)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Button("Cancel", action: cancel).frame(minHeight: 44).keyboardShortcut(.cancelAction)
                }.frame(height: 48)
                HStack(spacing: gap) {
                    tile(.portra, width: width, height: height)
                    tile(.ektar, width: width, height: height)
                }
                HStack(spacing: gap) {
                    tile(.pro400h, width: width, height: height)
                    tile(.hp5, width: width, height: height)
                }
                Text(mode.detail + " Tap a film to apply.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(height: 44)
            }.padding(.horizontal, gap)
        }
        .background(Color(white: 0.055).ignoresSafeArea())
        .accessibilityAction(.escape) { cancel() }
    }
}

private struct Spectrum: View {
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
        }.accessibilityLabel("Layer sensitivities from 380 to 780 nanometers")
        .onChange(of: dragging) { _, active in if !active { editing(false) } }
        .onDisappear { if dragging { editing(false) } }
    }
}

private struct BalanceWheel: View {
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
        }.accessibilityLabel("Color balance")
        .onChange(of: dragging) { _, active in if !active { editing(false) } }
        .onDisappear { if dragging { editing(false) } }
    }
}
