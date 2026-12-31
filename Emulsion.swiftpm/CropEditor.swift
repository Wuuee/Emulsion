import SwiftUI
import UIKit
import CoreGraphics

/// A temporary edit session. Only Done writes to EditHistory.
struct CropEditor: View {
    @Environment(\.appLanguage) private var lang
    let project: OpenProject
    let settings: Settings
    let commit: (Framing) -> Void
    let cancel: () -> Void
    @State private var edit: Framing
    @State private var scrubbing = false
    @State private var preview: CGImage?
    @State private var previewTurns = 0
    @State private var rendered: Framing?
    @State private var alternate: CGImage?
    @State private var failed = false
    private let accent = Color(red: 0.32, green: 0.69, blue: 1)

    init(project: OpenProject, settings: Settings, commit: @escaping (Framing) -> Void,
         cancel: @escaping () -> Void) {
        self.project = project
        self.settings = settings
        self.commit = commit
        self.cancel = cancel
        _edit = State(initialValue: settings.geometry)
    }

    private var aspect: CGFloat {
        let d = edit.dimensions(project.original.width, project.original.height)
        return d.width / d.height
    }
    private var outputSize: String {
        let rect = edit.pixels(project.original.width, project.original.height)
        return "\(Int(rect.width)) × \(Int(rect.height))"
    }
    private var target: Framing { edit.uncut }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { proxy in
                let wide = proxy.size.width >= 790 && proxy.size.width > proxy.size.height
                if wide {
                    HStack(spacing: 0) {
                        canvas
                        inspector.frame(width: min(340, proxy.size.width * 0.39))
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas
                        inspector.frame(height: min(342, proxy.size.height * 0.45))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .background(Color(white: 0.052).ignoresSafeArea())
        .statusBarHidden(true).tint(accent)
        .interactiveDismissDisabled()
        .task(id: scrubbing) {
            guard scrubbing else { return }
            var previous: Framing?
            while scrubbing && !Task.isCancelled {
                let current = target
                if previous != current {
                    await redraw(current, fast: true)
                    previous = current
                }
                do { try await Task.sleep(nanoseconds: 20_000_000) } catch { return }
            }
        }
        .task(id: scrubbing ? nil : target) {
            guard !scrubbing else { return }
            await redraw(target, fast: false)
        }
    }

    private func redraw(_ key: Framing, fast: Bool) async {
        failed = false
        let item = project, existing = alternate, colour = settings
        let job = Task.detached(priority: .userInitiated) { () throws -> (CGImage, CGImage?) in
            let source: CGImage
            let replacement: CGImage?
            if let lens = key.lens, lens != item.original.lensDefault {
                if let existing {
                    source = existing
                } else {
                    source = try item.source(lens: lens)
                }
                replacement = source
            } else {
                source = fast ? item.draft : item.frame
                replacement = nil
            }
            try Task.checkCancellation()
            let scaled = try PhotoSource.reduced(source, edge: fast ? 512 : 1400)
            guard let aligned = key.image(scaled),
                  let result = colour.render(aligned) else { throw PhotoError.render }
            return (result, replacement)
        }
        do {
            let pair = try await withTaskCancellationHandler(operation: { try await job.value },
                                                              onCancel: { job.cancel() })
            guard !Task.isCancelled, fast == scrubbing, fast || target == key else { return }
            if let other = pair.1 { alternate = other }
            preview = pair.0
            previewTurns = key.turns
            rendered = fast ? nil : key
        } catch {
            if !Task.isCancelled && key == target { failed = true }
        }
    }

    private var header: some View {
        HStack {
            Button(lang("Cancel", "取消"), action: cancel)
                .frame(minWidth: 54, minHeight: 44).keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("crop.cancel")
            Spacer()
            VStack(spacing: 2) {
                Text(lang("Crop & Rotate", "裁切与旋转")).font(.headline)
                Text(outputSize).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("crop.size")
            }
            Spacer()
            Button(lang("Done", "完成")) { commit(edit) }
                .font(.body.weight(.semibold)).buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("crop.done")
                .disabled(!edit.valid || scrubbing || failed || rendered != target)
        }.padding(.horizontal, 14).frame(height: 62)
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let room = proxy.size
            let w = max(1, min(room.width - 48, (room.height-48)*aspect))
            let h = w/aspect
            ZStack {
                if let preview, previewTurns == edit.turns {
                    Image(decorative: preview, scale: 1).resizable().frame(width: w, height: h)
                    CropGuides(crop: $edit.crop, ratio: edit.lockedRatio.map { CGFloat($0) / aspect },
                               dense: scrubbing)
                        .frame(width: w, height: h)
                        .id(edit.turns)
                } else if !failed { ProgressView() }
                if failed {
                    Text(lang("Cannot render. Reset the corrections or cancel.", "无法预览，请重置校正或取消。"))
                        .padding().background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .frame(width: room.width, height: room.height)
        }
    }

    private var inspector: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Label(lang("Framing", "构图"), systemImage: "crop")
                    .font(.subheadline.bold())
                Spacer()
                Button(lang("Reset", "重置")) {
                    edit.crop = Framing.full
                    edit.lockedRatio = nil
                    edit.turns = 0
                    edit.angle = 0
                }.frame(minHeight: 44).accessibilityIdentifier("crop.reset")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    cropPanel
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 18).padding(.top, 10)
        .background(Color(white: 0.115))
    }

    private func aspectButton(_ title: String, _ id: String, _ ratio: CGFloat?) -> some View {
        let selected = ratio == nil ? edit.lockedRatio == nil :
            abs((edit.lockedRatio ?? 0) - Double(ratio ?? 0)) < 0.00001
        return Button {
            edit.lockedRatio = ratio.map { Double($0) }
            if let ratio { edit.fit(ratio: ratio, imageAspect: aspect) }
        } label: {
            Text(title).font(.subheadline.weight(.medium)).padding(.horizontal, 12)
                .frame(minHeight: 40).background(selected ? accent.opacity(0.23) : Color.white.opacity(0.07),
                                                 in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).foregroundStyle(selected ? accent : Color.primary)
            .accessibilityIdentifier("crop.ratio." + id)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var cropPanel: some View {
        HStack(spacing: 14) {
            Button { edit.turn(false) } label: { Image(systemName: "rotate.left").frame(width: 44, height: 44) }
                .accessibilityLabel(lang("Rotate left", "向左旋转")).accessibilityIdentifier("crop.ccw")
            Button { edit.turn(true) } label: { Image(systemName: "rotate.right").frame(width: 44, height: 44) }
                .accessibilityLabel(lang("Rotate right", "向右旋转")).accessibilityIdentifier("crop.cw")
            Spacer()
            Button(lang("Full frame", "完整画面")) { edit.crop = Framing.full; edit.lockedRatio = nil }
                .font(.subheadline).frame(minHeight: 44).accessibilityIdentifier("crop.full")
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                aspectButton(lang("Free", "自由"), "free", nil)
                aspectButton("1:1", "square", 1)
                aspectButton("3:2", "32", 3/2)
                aspectButton("4:3", "43", 4/3)
                aspectButton("4:5", "45", 4/5)
                aspectButton("16:9", "169", 16/9)
                aspectButton("2:3", "23", 2/3)
                aspectButton("3:4", "34", 3/4)
                aspectButton("9:16", "916", 9/16)
            }
        }
        AdjustmentRow(title: lang("Straighten", "校平"), id: "crop.angle", value: $edit.angle,
                      range: -45...45, step: 0.1, format: "%+.1f°", editing: { scrubbing = $0 })
        Text(lang("Drag a corner to crop. Drag inside to move. Tap a value to zero it.",
                  "拖动四角裁切，拖动框内移动。点按数值可归零。"))
            .font(.footnote).foregroundStyle(.secondary)
    }
}

/// One hit surface avoids overlapping handle gestures on small iPad windows.
private struct CropGuides: View {
    @Environment(\.appLanguage) private var lang
    @Binding var crop: CGRect
    let ratio: CGFloat?
    let dense: Bool
    @State private var start: CGRect?
    @GestureState private var dragging = false

    private func display(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: box.minY * size.height,
               width: box.width * size.width, height: box.height * size.height)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let rect = display(crop, in: size)
        var mask = Path(CGRect(origin: .zero, size: size))
        mask.addRect(rect)
        context.fill(mask, with: .color(.black.opacity(0.65)), style: FillStyle(eoFill: true))
        var grid = Path()
        let count = dense ? 8 : 3
        for n in 1..<count {
            let f = CGFloat(n)/CGFloat(count)
            let x = rect.minX + rect.width*f, y = rect.minY + rect.height*f
            grid.move(to: CGPoint(x: x, y: rect.minY))
            grid.addLine(to: CGPoint(x: x, y: rect.maxY))
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        context.stroke(grid, with: .color(.black.opacity(0.25)), lineWidth: 1.5)
        context.stroke(grid, with: .color(.white.opacity(0.68)), lineWidth: 0.65)
        context.stroke(Path(rect), with: .color(.white.opacity(0.88)), lineWidth: 1.2)
        let length = min(22, min(rect.width,rect.height)*0.32)
        var grips = Path()
        for x in [rect.minX,rect.maxX] {
            for y in [rect.minY,rect.maxY] {
                grips.move(to: CGPoint(x: x+(x == rect.minX ? length : -length), y: y))
                grips.addLine(to: CGPoint(x: x, y: y))
                grips.addLine(to: CGPoint(x: x, y: y+(y == rect.minY ? length : -length)))
            }
        }
        context.stroke(grips, with: .color(.black.opacity(0.5)), lineWidth: 6)
        context.stroke(grips, with: .color(.white), lineWidth: 4)
    }

    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { event in
                guard size.width > 0, size.height > 0 else { return }
                let box = start ?? crop
                if start == nil { start = box }
                let frame = display(box, in: size)
                let p = event.startLocation
                let left = p.x < frame.midX, top = p.y < frame.midY
                let dx = abs(p.x - (left ? frame.minX : frame.maxX))
                let dy = abs(p.y - (top ? frame.minY : frame.maxY))
                let delta = CGSize(width: event.translation.width/size.width,
                                   height: event.translation.height/size.height)
                if dx < min(34, frame.width * 0.35) && dy < min(34, frame.height * 0.35) {
                    crop = Framing.resized(box, by: delta, left: left, top: top, normalizedRatio: ratio)
                } else if frame.insetBy(dx: -12, dy: -12).contains(p) {
                    crop = Framing.moved(box, by: delta)
                }
            }
            .onEnded { _ in start = nil }
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in draw(&context, size: size) }
                .contentShape(Rectangle().inset(by: -17))
                .gesture(gesture(proxy.size))
                .onChange(of: dragging) { _, moving in if !moving { start = nil } }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("crop.guides")
                .accessibilityLabel(lang("Crop rectangle", "裁切框"))
                .accessibilityValue(String(format: "%.2f %.2f %.2f %.2f", Double(crop.minX), Double(crop.minY),
                                           Double(crop.width), Double(crop.height)))
        }
    }
}

// Use UIKit's thumb, tracking and accessibility, with a single, stationary
// gradient behind it. Only these sliders get transparent system tracks.
private struct GradientSlider: UIViewRepresentable {
    static let height: CGFloat = 44
    let title: String
    let id: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let editing: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider(frame: .zero)
        slider.minimumTrackTintColor = .clear
        slider.maximumTrackTintColor = .clear
        slider.isContinuous = true
        let target = context.coordinator
        slider.addTarget(target, action: #selector(Coordinator.begin), for: .touchDown)
        slider.addTarget(target, action: #selector(Coordinator.change(_:)), for: .valueChanged)
        slider.addTarget(target, action: #selector(Coordinator.end(_:)),
                         for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return slider
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISlider, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: Self.height)
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.owner = self
        slider.isEnabled = context.environment.isEnabled
        slider.accessibilityLabel = title
        slider.accessibilityIdentifier = id
        guard !slider.isTracking else { return }
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        slider.value = Float(value)
    }

    @MainActor final class Coordinator: NSObject {
        var owner: GradientSlider
        init(_ owner: GradientSlider) { self.owner = owner }

        @objc func begin() { owner.editing(true) }

        @objc func change(_ slider: UISlider) {
            let low = owner.range.lowerBound
            let tick = ((Double(slider.value) - low) / owner.step).rounded()
            let next = min(owner.range.upperBound, max(low, low + tick * owner.step))
            if owner.value != next { owner.value = next }
        }

        @objc func end(_ slider: UISlider) {
            slider.value = Float(owner.value)
            owner.editing(false)
        }
    }
}

struct AdjustmentRow: View {
    @Environment(\.appLanguage) private var lang
    let title: String
    let id: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.01
    var format: String = "%+.2f"
    var neutral: Double = 0
    var gradient: [Color] = []
    var pairedWithBalance = false
    let editing: (Bool) -> Void

    private var reading: String {
        String(format: format, abs(value) < step * 0.5 ? 0.0 : value)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(title).font(.caption.weight(.medium))
                Spacer(minLength: 2)
                Button { value = neutral } label: {
                    Text(reading).font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(value == neutral ? Color.secondary : Color.accentColor)
                        .frame(minWidth: 52, minHeight: 32, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lang("Reset ", "还原") + title)
                .accessibilityValue(reading)
                .accessibilityIdentifier(id + ".reset")
            }
            if gradient.isEmpty {
                Slider(value: $value, in: range, step: step, onEditingChanged: editing)
                    .frame(minHeight: pairedWithBalance ? GradientSlider.height : nil)
                    .accessibilityLabel(title).accessibilityIdentifier(id)
            } else {
                GradientSlider(title: title, id: id, value: $value, range: range, step: step, editing: editing)
                    .background {
                        LinearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing)
                            .frame(height: 8).clipShape(Capsule())
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
            }
        }
    }
}

struct LensPanel: View {
    @Environment(\.appLanguage) private var lang
    let base: Bool?
    let isRAW: Bool
    @Binding var edit: Framing
    @Binding var before: Bool
    @Binding var grid: Bool
    let editing: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { grid.toggle() } label: {
                    Label(lang("Grid", "网格"), systemImage: "grid")
                        .foregroundStyle(grid ? Color.accentColor : Color.secondary)
                        .frame(minHeight: 36)
                }
                .accessibilityValue(grid ? lang("On", "开") : lang("Off", "关"))
                .accessibilityIdentifier("lens.grid")
                Spacer()
                Button(lang("Reset lens", "重置镜头")) {
                    before = false
                    edit = edit.withoutLens
                }.accessibilityIdentifier("lens.reset").disabled(before)
            }.font(.subheadline)
            if let base {
                Toggle(lang("RAW lens correction", "RAW 自动镜头校正"), isOn: Binding(
                    get: { edit.lens ?? base },
                    set: { edit.lens = $0 == base ? nil : $0 }
                )).font(.subheadline).accessibilityIdentifier("lens.auto").disabled(before)
            } else {
                Text(isRAW
                     ? lang("System correction unavailable for this RAW.", "此 RAW 不支持系统校正，可手动调整。")
                     : lang("Manual correction for a developed photo.", "已显影照片支持手动校正。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Group {
                AdjustmentRow(title: lang("Distortion", "畸变"), id: "lens.distortion",
                              value: $edit.distortion, range: -100...100, step: 1,
                              format: "%+.0f", editing: editing)
                AdjustmentRow(title: lang("Corner brightness", "暗角补偿"), id: "lens.falloff",
                              value: $edit.falloff, range: -2...2, step: 0.05,
                              format: "%+.2f EV", editing: editing)
            }.disabled(before)
            Button { before.toggle() } label: {
                Label(before ? lang("Show corrections", "查看校正后") : lang("Show uncorrected", "查看校正前"),
                      systemImage: before ? "eye.slash" : "eye")
                    .font(.subheadline).frame(maxWidth: .infinity, minHeight: 36)
            }.buttonStyle(.bordered).accessibilityIdentifier("lens.before")
            Text(lang("Move left to correct barrel distortion or right for pincushion. Tap a value to reset it.",
                      "向左修正桶形畸变，向右修正枕形畸变。轻点数值可单独还原。"))
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
