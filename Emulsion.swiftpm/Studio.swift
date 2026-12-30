import Foundation
import CoreGraphics

// A missing stock ID decodes to the original Studio model for old recipes.
struct Grade: Equatable, Codable {
    var contrast = 0.0
    var saturation = 0.0
    var x = 0.0
    var y = 0.0

    // Optional storage preserves 0.4 Codable recipes, including their output.
    var protection: Double?
    var grain: Double?
    var halation: Double?
    var stock: FilmStock?
    var printMode: PrintMode?

    // Relative corrections on developed RGB. Missing values preserve old edits.
    var temperature: Double?
    var tint: Double?

    // Build 14 stock recipes have no print mode. Leave their pixels unchanged.
    var printBalance: PrintMode { printMode ?? (stock == nil ? .proof : .classic) }

    var gains: [Double] {
        [x, -0.5*x + 0.866*y, -0.5*x - 0.866*y].map { exp2(0.65 * $0) }
    }
}

// Relative white balance in linear sRGB before the film response. Preserve
// neutral luminance and fold the gains into the per-channel decode tables.
private struct LinearInput {
    let red: [Double]
    let green: [Double]
    let blue: [Double]

    init(_ decode: [Double], _ grade: Grade) {
        let t = (grade.temperature ?? 0) / 100
        let m = (grade.tint ?? 0) / 100
        guard grade.stock != .hp5 && (t != 0 || m != 0) else {
            red = decode
            green = decode
            blue = decode
            return
        }
        let r = exp2(0.55 * t + 0.25 * m)
        let g = exp2(-0.25 * m)
        let b = exp2(-0.55 * t + 0.25 * m)
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        red = decode.map { $0 * (r / y) }
        green = decode.map { $0 * (g / y) }
        blue = decode.map { $0 * (b / y) }
    }
}

// A bounded, image-relative bright-pass field. No full-frame Float buffers.
private struct GlowField {
    let width: Int
    let height: Int
    let scale: Int
    let samples: [Float]

    init?(_ pixels: UnsafeMutablePointer<UInt8>, _ w: Int, _ h: Int, _ linear: LinearInput, ev: Double) {
        let step = max(1, (max(w,h) + 511) / 512)
        let cols = (w + step - 1) / step, rows = (h + step - 1) / step
        var a = [Float](repeating: 0, count: cols * rows)
        let gain = exp2(ev)
        for y in 0..<h {
            if Task.isCancelled { return nil }
            let offset = y / step * cols
            for x in 0..<w {
                let i = (y*w+x)*4
                let l = 0.2126 * linear.red[Int(pixels[i])] + 0.7152 * linear.green[Int(pixels[i+1])]
                    + 0.0722 * linear.blue[Int(pixels[i+2])]
                a[offset + x/step] += Float(min(1, max(0, (l*gain - 0.58)/0.42)))
            }
        }
        for y in 0..<rows {
            for x in 0..<cols {
                a[y*cols+x] /= Float(min(step,w-x*step) * min(step,h-y*step))
            }
        }
        // Three separable boxes approximate a Gaussian. Clamp at image edges.
        let radius = max(1, max(cols,rows) / 105)
        var b = a
        for _ in 0..<3 {
            for horizontal in [true,false] {
                let count = horizontal ? cols : rows
                let stride = horizontal ? 1 : cols
                for line in 0..<(horizontal ? rows : cols) {
                    if Task.isCancelled { return nil }
                    let base = horizontal ? line * cols : line
                    func at(_ n: Int) -> Float { a[base + min(count-1,max(0,n))*stride] }
                    var sum: Float = 0
                    for k in -radius...radius { sum += at(k) }
                    for n in 0..<count {
                        b[base+n*stride] = sum / Float(2*radius+1)
                        sum += at(n+radius+1) - at(n-radius)
                    }
                }
                swap(&a,&b)
            }
        }
        width = cols
        height = rows
        scale = step
        samples = a
    }

    func light(_ x: Int, _ y: Int) -> Double {
        let u = max(0, (Double(x)+0.5)/Double(scale)-0.5)
        let v = max(0, (Double(y)+0.5)/Double(scale)-0.5)
        let i = Int(u), j = Int(v), f = Float(u-Double(i)), g = Float(v-Double(j))
        func row(_ n: Int) -> Float {
            let start = n*width
            return samples[start+i]*(1-f) + samples[start+min(i+1,width-1)]*f
        }
        return max(0,Double(row(j)*(1-g) + row(min(j+1,height-1))*g))
    }
}

enum Studio {
    // Stateless, repeatable monochrome texture at the output pixel scale.
    static func noise(_ index: Int) -> Double {
        var z = UInt32(truncatingIfNeeded: index) &+ 0x9E3779B9
        z = (z ^ (z >> 16)) &* 0x7feb352d
        z = (z ^ (z >> 15)) &* 0x846ca68b
        z ^= z >> 16
        return (Double(z & 65535) + Double(z >> 16)) / 65535 - 1
    }

    static func projection(_ shift: Double, green: Double = 0, blue: Double = 0) -> [[Double]] {
        var rows = Array(repeating: [Double](repeating: 0, count: 3), count: 3)
        for k in 0...80 {
            let wavelength = 380.0 + 5.0 * Double(k)
            func bell(_ center: Double, _ width: Double) -> Double {
                let z = (wavelength - center) / width
                return exp(-0.5 * z * z)
            }
            let basis = [620.0, 535, 450].map { bell($0, 42) }
            let sum = basis.reduce(0, +)
            for (i, center) in [620 + shift, 535 + green, 450 + blue].enumerated() {
                let weight = bell(center, 29) * ((k == 0 || k == 80) ? 0.5 : 1)
                for j in 0..<3 { rows[i][j] += weight * basis[j] / sum }
            }
        }
        return rows.map { row in
            let sum = row.reduce(0, +)
            return row.map { $0 / sum }
        }
    }

    static func table(_ ev: Double, extended: Bool = false) -> [Double] {
        let gain = pow(2.0, ev)
        return (0...(extended ? 2048 : 1024)).map { i -> Double in
            let u = Double(i) / 1024.0
            let x = log10(max(u * u * gain, 1e-8) / 0.18)
            let density = 2.0 / (1.0 + exp(-1.6 * x))
            let mapped = 0.18 * pow(10.0, 1.3 * (density - 1))
            let v = extended ? mapped : min(1, mapped)
            if v <= 0.0031308 { return 12.92 * v }
            return 1.055 * pow(v, 1.0 / 2.4) - 0.055
        }
    }

    // Shoulder in display space after contrast. Unit slope at the knee.
    static func shoulder(_ value: Double, amount: Double) -> Double {
        let width = 0.35 * amount
        let knee = 1 - width
        guard width > 0, value > knee else { return value }
        return 1 - width * width / (width + value - knee)
    }

    static func render(_ source: CGImage, shift: Double, ev: Double, green: Double = 0, blue: Double = 0, grade: Grade = Grade()) -> CGImage? {
        let w = source.width, h = source.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h,
                  bitsPerComponent: 8, bytesPerRow: 4*w, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = context.data else { return nil }
        let box = CGRect(x: 0, y: 0, width: w, height: h)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(box)
        context.draw(source, in: box)
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let profile = grade.stock?.profile
        if grade.stock != nil && profile == nil { return nil }
        let mono = profile?.mono ?? false
        let optical: OpticalPrint?
        if let film = grade.stock, !film.mono, grade.printBalance != .classic {
            guard let calibrated = OpticalPrint.load(film, grade.printBalance) else { return nil }
            optical = calibrated
        } else {
            optical = nil
        }
        let m = profile?.projection ?? projection(shift, green: green, blue: blue)
        let amount = grade.protection ?? 0
        // Optical outputs already contain the common paper-white roll-off.
        let protection = profile == nil || optical != nil ? amount : (0.09 + 0.26 * amount) / 0.35
        let tables: [[Double]] = optical != nil ? [[], [], []] :
            (profile?.tables(ev: ev) ?? Array(repeating: table(ev, extended: amount > 0), count: 3))
        let redCurve = tables[0], greenCurve = tables[1], blueCurve = tables[2]
        let maxLinear = protection > 0 ? 4.0 : 1.0
        let decode = (0...255).map { n -> Double in
            let v = Double(n) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let input = LinearInput(decode, grade)
        let strength = grade.halation ?? 0
        let grain = grade.grain ?? 0
        let glow = strength > 0 ? GlowField(pixels, w, h, input, ev: ev) : nil
        if strength > 0 && glow == nil { return nil }
        let gains = mono ? [1.0, 1.0, 1.0] : grade.gains
        let contributions = (0..<3).map { channel -> [SIMD3<Double>] in
            if optical != nil { return [] }
            let coeff = SIMD3(m[0][channel], m[1][channel], m[2][channel])
            let values = [input.red, input.green, input.blue][channel]
            return values.map { coeff * $0 }
        }
        let reds = contributions[0], greens = contributions[1], blues = contributions[2]
        let balance = SIMD3(gains[0], gains[1], gains[2])
        let gainEV = exp2(ev)
        let contrast = 1.0 + grade.contrast
        let sat = 1.0 + grade.saturation
        func finish(_ v: Double, _ texture: Double) -> UInt8 {
            let adjusted = 0.46 + contrast * (v - 0.46)
            let mapped = shoulder(adjusted, amount: protection)
            return UInt8(clamping: Int((mapped * 255 + texture).rounded()))
        }
        func encode(_ value: Double, _ texture: Double, _ lut: [Double]) -> UInt8 {
            let t = sqrt(max(0, min(maxLinear, value))) * 1024
            let i = min(lut.count - 2, Int(t))
            let v = lut[i] + (t - Double(i)) * (lut[i+1] - lut[i])
            return finish(v, texture)
        }
        for y in 0..<h {
            if Task.isCancelled { return nil }
            for x in 0..<w {
                let p = 4 * (y*w + x)
                let r = Int(pixels[p]), g = Int(pixels[p+1]), b = Int(pixels[p+2])
                var rgb: SIMD3<Double>
                if let optical {
                    rgb = optical.scene(SIMD3(input.red[r], input.green[g], input.blue[b])) * balance
                } else {
                    rgb = (reds[r] + greens[g] + blues[b]) * balance
                }
                if let glow {
                    let l = 0.2126*rgb.x + 0.7152*rgb.y + 0.0722*rgb.z
                    let spill = max(0,glow.light(x,y) - l * gainEV) * strength
                    let tint = mono ? SIMD3<Double>(repeating: 0.10) : SIMD3<Double>(0.28,0.055,0.012)
                    rgb += tint * spill
                }
                let gray = 0.2126*rgb.x + 0.7152*rgb.y + 0.0722*rgb.z
                let v = SIMD3<Double>(repeating: gray)
                let color = v + (rgb - v) * sat
                var texture = 0.0
                if grain > 0 {
                    let mid = min(1, sqrt(max(0, gray * gainEV)))
                    texture = noise(y*w+x) * grain * (4 + 80*mid*(1-mid))
                }
                if let optical {
                    let result = optical.sample(color * gainEV)
                    pixels[p] = finish(Double(result.x), texture)
                    pixels[p+1] = finish(Double(result.y), texture)
                    pixels[p+2] = finish(Double(result.z), texture)
                    continue
                }
                let first = encode(mono ? rgb.x : color.x, texture, redCurve)
                pixels[p] = first
                pixels[p+1] = mono ? first : encode(color.y, texture, greenCurve)
                pixels[p+2] = mono ? first : encode(color.z, texture, blueCurve)
            }
        }
        return context.makeImage()
    }
}

#if targetEnvironment(simulator)
// Optimized preconditions lack source locations in a simulator console.
// Preserve a specific failure marker even when the process exits abruptly.
func checkFixture(_ passed: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "",
                  file: StaticString = #fileID, line: UInt = #line) {
    if !passed() {
        let reason = "Fixture failed at \(file):\(line) \(detail())"
        smokeStage(reason)
        fatalError(reason)
    }
}

extension Studio {
    // One row removes orientation ambiguity. The CI oracle evaluates the actual bytes
    // independently without the projected matrix or square-root lookup.
    static func exportFilmChecks(to url: URL) throws {
        let levels: [UInt8] = [0, 22, 47, 82, 119, 164, 213, 255]
        let width = 256 + 512
        let context = CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 4 * width,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        let buffer = context.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<width {
            let n = max(0, i - 256)
            let rgb = i < 256 ? [UInt8](repeating: UInt8(i), count: 3)
                : [levels[n/64], levels[n/8%8], levels[n%8]]
            for c in 0..<3 { buffer[4*i+c] = rgb[c] }
            buffer[4*i+3] = 255
        }
        let source = context.makeImage()!
        var result = Data()
        for film in FilmStock.allCases {
            precondition(film.profile != nil)
            for stop in -2...2 {
                let out = render(source, shift: 35, ev: Double(stop), green: 20, blue: 15, grade: Grade(stock: film))!
                let bytes = out.dataProvider!.data! as Data
                for i in 0..<width {
                    for c in 0..<3 {
                        if i > 0 && i < 256 { precondition(bytes[i*4+c] >= bytes[(i-1)*4+c]) }
                        if film.mono { precondition(bytes[i*4+c] == bytes[i*4]) }
                        result.append(bytes[i*4+c])
                    }
                }
            }
        }
        try result.write(to: url, options: .atomic)
        var prints = Data()
        precondition(!OpticalPrint.valid(Data(count: 16388), named: "sdr", count: 16388))
        precondition(!OpticalPrint.valid(Data(count: 8), named: "sdr", count: 16388))
        for mode in [PrintMode.proof, .neutral] {
            for film in FilmStock.allCases where !film.mono {
                let grade = Grade(stock: film, printMode: mode)
                for stop in -2...2 {
                    let out = render(source, shift: 35, ev: Double(stop), green: 20, blue: 15, grade: grade)!
                    let bytes = out.dataProvider!.data! as Data
                    for i in 0..<width {
                        for c in 0..<3 {
                            if stop == 0 && i > 0 && i < 256 {
                                precondition(bytes[i*4+c] >= bytes[(i-1)*4+c])
                            }
                            prints.append(bytes[i*4+c])
                        }
                    }
                }
            }
        }
        let printURL = url.deletingLastPathComponent().appendingPathComponent("print.rgb")
        try prints.write(to: printURL, options: .atomic)
        precondition(StockProfile(data: Data("{}".utf8), film: .portra) == nil)
    }

    static func verifyFinish() -> String {
        let w = 256, h = 32
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        let raw = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(w*h) {
            let level = UInt8(i % w)
            for c in 0..<3 { raw[i*4+c] = level }
            raw[i*4+3] = 255
        }
        func frame(_ grade: Grade) -> [UInt8] {
            let image = render(ctx.makeImage()!, shift: 0, ev: 0, grade: grade)!
            return [UInt8](image.dataProvider!.data! as Data)
        }
        smokeStage("white balance gray ramp")
        let warm = frame(Grade(temperature: 60))
        let cool = frame(Grade(temperature: -60))
        let pink = frame(Grade(tint: 60))
        let green = frame(Grade(tint: -60))
        // After layer mixing and the characteristic curve, absolute green
        // need not fall when a gray becomes magenta. Test the opponent axes.
        let neutral = frame(Grade())
        for level in [64, 96, 128, 160, 192] {
            let i = level * 4
            func tintAxis(_ pixels: [UInt8]) -> Int {
                Int(pixels[i]) + Int(pixels[i+2]) - 2 * Int(pixels[i+1])
            }
            checkFixture(tintAxis(neutral) == 0, "neutral at \(level)")
            checkFixture(warm[i] > warm[i+2] && cool[i] < cool[i+2],
                         "temperature at \(level): \(warm[i...i+2]) \(cool[i...i+2])")
            checkFixture(tintAxis(pink) > 0 && tintAxis(green) < 0,
                         "tint at \(level): \(pink[i...i+2]) \(green[i...i+2])")
        }
        // The linear gains themselves must also move in the intended direction.
        let magentaGain = LinearInput([1], Grade(tint: 60))
        let greenGain = LinearInput([1], Grade(tint: -60))
        checkFixture(magentaGain.green[0] < 1 && greenGain.green[0] > 1)
        checkFixture(magentaGain.red[0] > 1 && magentaGain.blue[0] > 1)
        checkFixture(greenGain.red[0] < 1 && greenGain.blue[0] < 1)
        for stock in FilmStock.allCases {
            for mode in [PrintMode.proof, .neutral, .classic] {
                let base = Grade(stock: stock, printMode: mode)
                var changed = base
                changed.temperature = 0
                changed.tint = 0
                let reference = frame(base)
                checkFixture(reference == frame(changed))
                changed.temperature = 47
                changed.tint = -28
                checkFixture((reference == frame(changed)) == stock.mono, "\(stock) \(mode)")
            }
        }
        for temperature in [-100.0, 0, 100] {
            for tint in [-100.0, 0, 100] {
                let p = LinearInput([0.0, 1.0], Grade(temperature: temperature, tint: tint))
                let luma = 0.2126*p.red[1] + 0.7152*p.green[1] + 0.0722*p.blue[1]
                checkFixture(abs(luma-1) < 1e-12 && p.red[0]+p.green[0]+p.blue[0] == 0)
            }
        }
        print("White balance verified: direction, legacy identity, gray luminance, stocks and print modes.")
        smokeStage("texture and highlight response")
        let legacy = frame(Grade(stock: .portra))
        checkFixture(legacy == frame(Grade(stock: .portra, printMode: .classic)))
        let proof = frame(Grade(stock: .portra, printMode: .proof))
        checkFixture(proof != legacy && proof != frame(Grade(stock: .portra, printMode: .neutral)))
        checkFixture(proof != frame(Grade(x: 0.3, stock: .portra, printMode: .proof)))
        checkFixture(proof != frame(Grade(protection: 1, stock: .portra, printMode: .proof)))
        checkFixture(proof != frame(Grade(grain: 1, stock: .portra, printMode: .proof)))
        checkFixture(frame(Grade(stock: .hp5)) == frame(Grade(stock: .hp5, printMode: .proof)))
        let hard = frame(Grade(contrast: 0.5))
        let soft = frame(Grade(contrast: 0.5, protection: 1))
        let values = (0..<256).map { soft[$0*4] }
        checkFixture(zip(values, values.dropFirst()).allSatisfy { $0.0 <= $0.1 })
        for i in 0..<256 {
            let p = i * 4
            checkFixture(soft[p] == soft[p+1])
            checkFixture(soft[p] == soft[p+2])
        }
        let clipped = (0..<256).filter { hard[$0*4] == 255 }
        checkFixture(clipped.count > 10 && Set(clipped.map { soft[$0*4] }).count >= 4)
        let plain = frame(Grade())
        let textured = frame(Grade(grain: 1))
        checkFixture(textured != plain && textured == frame(Grade(grain: 1)))
        for i in 0..<(w*h) {
            let delta = Int(textured[4*i]) - Int(plain[4*i])
            checkFixture(abs(delta) <= 25 && textured[4*i] == textured[4*i+1])
        }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0,y: 0,width: 256,height: 32))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 128,y: 0,width: 128,height: 32))
        let base = frame(Grade()), halo = frame(Grade(halation: 1))
        checkFixture(halo[127*4] > base[127*4] && halo[127*4] > halo[127*4+1])
        checkFixture(halo[4] == base[4] && halo[240*4] == base[240*4])
        let printBase = frame(Grade(stock: .ektar, printMode: .proof))
        let printHalo = frame(Grade(halation: 1, stock: .ektar, printMode: .proof))
        checkFixture(printHalo[127*4] > printBase[127*4] && printHalo[4] == printBase[4])
        let steps = Set(clipped.map { soft[$0*4] }).count
        return "White balance at 5 gray levels, linear gains, neutral luminance and all stock modes verified. Clipped gray inputs: \(clipped.count), distinct protected outputs: \(steps)."
    }
}
#endif
