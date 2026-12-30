import SwiftUI
import CoreGraphics

/// A temporary edit session. Only Done writes to EditHistory.
struct CropEditor: View {
    @Environment(\.appLanguage) private var lang
    let project: OpenProject
    let settings: Settings
    let commit: (Framing) -> Void
    let cancel: () -> Void
    @State private var edit: Framing
    @State private var optics = false
    @State private var before = false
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
    private var target: Framing {
        var key = edit.uncut
        if before {
            key.distortion = 0
            key.falloff = 0
            key.lens = project.original.lensDefault == true ? false : nil
        }
        return key
    }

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
                Text(lang("Crop & Lens", "裁切与镜头")).font(.headline)
                Text(outputSize).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("crop.size")
            }
            Spacer()
            Button(lang("Done", "完成")) { commit(edit) }
                .font(.body.weight(.semibold)).buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("crop.done")
                .disabled(!edit.valid || scrubbing || failed || before || rendered != target)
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
                               dense: optics || scrubbing, isLocked: optics)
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
                Picker(lang("Tools", "工具"), selection: $optics) {
                    Text(lang("Crop", "裁切")).tag(false)
                    Text(lang("Lens", "镜头")).tag(true)
                }.pickerStyle(.segmented)
                Button(lang("Reset", "重置")) {
                    before = false
                    if optics { edit.lens = nil; edit.distortion = 0; edit.falloff = 0 }
                    else { edit.crop = Framing.full; edit.lockedRatio = nil; edit.turns = 0; edit.angle = 0 }
                }.frame(minHeight: 44).accessibilityIdentifier("crop.reset")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    if optics { lensPanel } else { cropPanel }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 18).padding(.top, 10)
        .background(Color(white: 0.115))
        .onChange(of: optics) { _, _ in before = false; scrubbing = false }
    }

    private func adjust(_ name: String, _ id: String, _ value: Binding<Double>,
                        _ range: ClosedRange<Double>, step: Double, format: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(name).font(.subheadline.weight(.medium))
                Spacer()
                Button(String(format: format, value.wrappedValue)) { value.wrappedValue = 0 }
                    .font(.subheadline.monospacedDigit()).frame(minHeight: 30)
                    .accessibilityLabel(lang("Reset ", "还原") + name)
            }
            Slider(value: value, in: range, step: step, onEditingChanged: { scrubbing = $0 })
                .accessibilityLabel(name).accessibilityIdentifier(id)
        }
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
        adjust(lang("Straighten", "校平"), "crop.angle", $edit.angle, -45...45, step: 0.1, format: "%+.1f°")
        Text(lang("Drag a corner to crop. Drag inside to move. Tap a value to zero it.",
                  "拖动四角裁切，拖动框内移动。点按数值可归零。"))
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private var lensPanel: some View {
        if let base = project.original.lensDefault {
            Toggle(lang("RAW lens correction", "RAW 自动镜头校正"), isOn: Binding(
                get: { edit.lens ?? base },
                set: { edit.lens = $0 == base ? nil : $0 }
            )).accessibilityIdentifier("lens.auto").disabled(before)
        } else {
            Text(project.original.isRAW
                 ? lang("No system correction for this RAW. Adjust manually.", "系统未提供此 RAW 的镜头校正，可手动调整。")
                 : lang("Manual correction for a developed photo.", "这张照片已经显影，可手动校正。"))
                .font(.caption).foregroundStyle(.secondary)
        }
        Group {
            adjust(lang("Distortion", "畸变"), "lens.distortion", $edit.distortion, -100...100, step: 1, format: "%+.0f")
            adjust(lang("Corner brightness", "暗角补偿"), "lens.falloff", $edit.falloff, -2...2, step: 0.05, format: "%+.2f EV")
        }.disabled(before)
        Button { before.toggle() } label: {
            Label(before ? lang("Show corrections", "查看校正后") : lang("Show uncorrected", "查看校正前"),
                  systemImage: "eye").font(.subheadline).frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered).accessibilityIdentifier("lens.before")
        Text(lang("Use the grid to straighten lines. Move left for barrel distortion or right for pincushion. Adjust the corners in EV.",
                  "对齐网格观察直线。畸变滑块向左修正桶形，向右修正枕形。暗角补偿按曝光档调整。"))
            .font(.footnote).foregroundStyle(.secondary)
    }
}

/// One hit surface avoids overlapping handle gestures on small iPad windows.
private struct CropGuides: View {
    @Environment(\.appLanguage) private var lang
    @Binding var crop: CGRect
    let ratio: CGFloat?
    let dense: Bool
    let isLocked: Bool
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
        if !isLocked {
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
    }

    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { event in
                guard !isLocked, size.width > 0, size.height > 0 else { return }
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
