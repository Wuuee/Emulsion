import Foundation
import CoreGraphics

// Synthetic, equal-energy illumination. No vendor profiles or assets.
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

    static func table(_ ev: Double) -> [Double] {
        let gain = pow(2.0, ev)
        return (0...1024).map { i -> Double in
            let u = Double(i) / 1024.0
            let x = log10(max(u * u * gain, 1e-8) / 0.18)
            let density = 2.0 / (1.0 + exp(-1.6 * x))
            let v = min(1.0, 0.18 * pow(10.0, 1.3 * (density - 1)))
            if v <= 0.0031308 { return 12.92 * v }
            return 1.055 * pow(v, 1.0 / 2.4) - 0.055
        }
    }

    static func render(_ source: CGImage, shift: Double, ev: Double, green: Double = 0, blue: Double = 0) -> CGImage? {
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
        let m = projection(shift, green: green, blue: blue), lut = table(ev)
        let decode = (0...255).map { n -> Double in
            let v = Double(n) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        for y in 0..<h {
            if Task.isCancelled { return nil }
            for x in 0..<w {
                let p = 4 * (y*w + x)
                let r = decode[Int(pixels[p])]
                let g = decode[Int(pixels[p+1])]
                let b = decode[Int(pixels[p+2])]
                for c in 0..<3 {
                    let a = m[c]
                    let t = sqrt(min(1, a[0]*r + a[1]*g + a[2]*b)) * 1024
                    let i = min(1023, Int(t))
                    let v = lut[i] + (t - Double(i)) * (lut[i+1] - lut[i])
                    pixels[p+c] = UInt8(clamping: Int((v * 255).rounded()))
                }
            }
        }
        return context.makeImage()
    }
}
