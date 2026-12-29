import Foundation
import CoreGraphics

// Synthetic, equal-energy illumination. No vendor profiles or assets.
struct Grade: Equatable, Codable {
    var contrast = 0.0
    var saturation = 0.0
    var x = 0.0
    var y = 0.0

    // Optional storage preserves 0.4 Codable recipes, including their output.
    var protection: Double?
    var grain: Double?
    var halation: Double?

    var gains: [Double] {
        [x, -0.5*x + 0.866*y, -0.5*x - 0.866*y].map { exp2(0.65 * $0) }
    }
}

enum Studio {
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
        let m = projection(shift, green: green, blue: blue)
        let protection = grade.protection ?? 0
        let lut = table(ev, extended: protection > 0)
        let maxLinear = protection > 0 ? 4.0 : 1.0
        let decode = (0...255).map { n -> Double in
            let v = Double(n) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let gains = grade.gains
        let contributions = (0..<3).map { channel -> [SIMD3<Double>] in
            let coeff = SIMD3(m[0][channel], m[1][channel], m[2][channel])
            return decode.map { coeff * $0 }
        }
        let reds = contributions[0], greens = contributions[1], blues = contributions[2]
        let balance = SIMD3(gains[0], gains[1], gains[2])
        let contrast = 1.0 + grade.contrast
        let sat = 1.0 + grade.saturation
        func encode(_ value: Double) -> UInt8 {
            let t = sqrt(max(0, min(maxLinear, value))) * 1024
            let i = min(lut.count - 2, Int(t))
            let v = lut[i] + (t - Double(i)) * (lut[i+1] - lut[i])
            let adjusted = 0.46 + contrast * (v - 0.46)
            let mapped = shoulder(adjusted, amount: protection)
            return UInt8(clamping: Int((mapped * 255).rounded()))
        }
        for y in 0..<h {
            if Task.isCancelled { return nil }
            for x in 0..<w {
                let p = 4 * (y*w + x)
                let red = reds[Int(pixels[p])]
                let green = greens[Int(pixels[p+1])]
                let blue = blues[Int(pixels[p+2])]
                let rgb = (red + green + blue) * balance
                let gray = 0.2126*rgb.x + 0.7152*rgb.y + 0.0722*rgb.z
                let v = SIMD3<Double>(repeating: gray)
                let color = v + (rgb - v) * sat
                pixels[p] = encode(color.x)
                pixels[p+1] = encode(color.y)
                pixels[p+2] = encode(color.z)
            }
        }
        return context.makeImage()
    }
}
