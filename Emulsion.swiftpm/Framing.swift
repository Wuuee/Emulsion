import Foundation
import CoreGraphics

// Normalized edges refer to the full oriented frame after quarter turns.
// These edits belong to the photograph, never to a shared colour recipe.
struct Framing: Codable, Equatable, Sendable {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)
    var crop = full
    var lockedRatio: Double?
    var turns = 0
    var angle = 0.0
    var distortion = 0.0
    var falloff = 0.0
    // nil retains the stock decoder's behaviour, including for old projects.
    var lens: Bool?

    var valid: Bool {
        let v = [crop.origin.x, crop.origin.y, crop.size.width, crop.size.height]
        return v.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1.0000001 }
            && crop.size.width > 0 && crop.size.height > 0
            && crop.maxX <= 1.0000001 && crop.maxY <= 1.0000001
            && (lockedRatio.map { (0.05...20.0).contains($0) } ?? true)
            && (0...3).contains(turns) && abs(angle) <= 45
            && abs(distortion) <= 100 && abs(falloff) <= 2
    }

    var withoutLens: Framing {
        var copy = self
        copy.distortion = 0
        copy.falloff = 0
        copy.lens = nil
        return copy
    }

    // Showing the uncorrected photo temporarily overrides a default-on RAW
    // decoder. Reset, in contrast, restores the decoder default.
    func uncorrected(defaultOn: Bool?) -> Framing {
        var copy = withoutLens
        if defaultOn == true { copy.lens = false }
        return copy
    }

    var uncut: Framing {
        var copy = self
        copy.crop = Self.full
        copy.lockedRatio = nil
        return copy
    }

    mutating func turn(_ clockwise: Bool) {
        if let ratio = lockedRatio { lockedRatio = 1 / ratio }
        turns = (turns + (clockwise ? 1 : 3)) % 4
        let x = clockwise ? max(0, 1 - crop.maxY) : crop.minY
        let y = clockwise ? crop.minX : max(0, 1 - crop.maxX)
        crop = CGRect(x: x, y: y, width: crop.height, height: crop.width)
    }

    func dimensions(_ width: Int, _ height: Int) -> CGSize {
        turns.isMultiple(of: 2) ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
    }

    func pixels(_ width: Int, _ height: Int) -> CGRect {
        let size = dimensions(width, height)
        let w = min(size.width, max(1, (crop.width * size.width).rounded()))
        let h = min(size.height, max(1, (crop.height * size.height).rounded()))
        let x = min(size.width - w, max(0, (crop.minX * size.width).rounded()))
        let y = min(size.height - h, max(0, (crop.minY * size.height).rounded()))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    mutating func fit(ratio: CGFloat, imageAspect: CGFloat) {
        guard ratio > 0, imageAspect > 0 else { return }
        let aspect = ratio / imageAspect
        let w = min(1, aspect), h = min(1, 1/aspect)
        crop = CGRect(x: min(1-w, max(0, crop.midX-w/2)), y: min(1-h, max(0, crop.midY-h/2)),
                      width: w, height: h)
    }

    static func moved(_ rect: CGRect, by delta: CGSize) -> CGRect {
        CGRect(x: max(0, min(1-rect.width, rect.minX + delta.width)),
               y: max(0, min(1-rect.height, rect.minY + delta.height)),
               width: rect.width, height: rect.height)
    }

    // The opposite corner remains anchored while a handle is dragged.
    static func resized(_ rect: CGRect, by delta: CGSize, left: Bool, top: Bool,
                        normalizedRatio: CGFloat?) -> CGRect {
        let x = left ? rect.maxX : rect.minX, y = top ? rect.maxY : rect.minY
        let maxW = left ? x : 1-x, maxH = top ? y : 1-y
        var w = rect.width + (left ? -delta.width : delta.width)
        var h = rect.height + (top ? -delta.height : delta.height)
        if let r = normalizedRatio, r > 0 {
            let desired = (w*r + h) / (r*r+1)
            h = min(maxH, maxW/r, max(max(0.06, 0.06/r), desired))
            w = h*r
        } else {
            w = min(maxW, max(0.06, w))
            h = min(maxH, max(0.06, h))
        }
        return CGRect(x: max(0, left ? x-w : x), y: max(0, top ? y-h : y), width: w, height: h)
    }

    private static let decode: [Double] = (0...255).map {
        let v = Double($0) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    private static let encode: [UInt8] = (0...65535).map {
        let v = Double($0) / 65535
        let s = v <= 0.0031308 ? 12.92*v : 1.055*pow(v, 1.0/2.4)-0.055
        return UInt8(clamping: Int((255*s).rounded()))
    }

    // One inverse map per output pixel. Quarter turns are exact byte copies.
    // Cropping alone does not require an intermediate full-size bitmap.
    func image(_ source: CGImage) -> CGImage? {
        guard valid, !Task.isCancelled else { return nil }
        let w = source.width, h = source.height
        let region = pixels(w,h)
        if turns == 0 && angle == 0 && distortion == 0 && falloff == 0 {
            return crop == Self.full ? source : source.cropping(to: region)
        }
        let ow = Int(region.width), oh = Int(region.height)
        let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let input = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: 4*w, space: space, bitmapInfo: flags),
              let output = CGContext(data: nil, width: ow, height: oh, bitsPerComponent: 8,
                                     bytesPerRow: 4*ow, space: space, bitmapInfo: flags),
              let bytes = input.data, let dest = output.data else { return nil }
        input.setFillColor(gray: 0, alpha: 1)
        input.fill(CGRect(x: 0, y: 0, width: w, height: h))
        input.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        let src = bytes.assumingMemoryBound(to: UInt8.self)
        let dst = dest.assumingMemoryBound(to: UInt8.self)
        let ox = Int(region.minX), oy = Int(region.minY)
        defer { withExtendedLifetime(input) {} }

        if angle == 0 && distortion == 0 && falloff == 0 {
            for j in 0..<oh {
                if Task.isCancelled { return nil }
                let y = j+oy
                for i in 0..<ow {
                    let x = i+ox
                    let index: Int
                    switch turns {
                    case 1: index = (h-1-x)*w+y
                    case 2: index = (h-1-y)*w+w-1-x
                    default: index = x*w+w-1-y
                    }
                    let a = 4*index, b = 4*(j*ow+i)
                    dst[b] = src[a]; dst[b+1] = src[a+1]; dst[b+2] = src[a+2]; dst[b+3] = 255
                }
            }
            return output.makeImage()
        }

        // Scale around the centre to keep all samples in bounds after leveling.
        // |k| <= 0.22 keeps the radial derivative positive even at the corners.
        let dw = Double(w), dh = Double(h)
        let dims = dimensions(w,h)
        let u0 = Double(region.minX) - (Double(dims.width)-1)*0.5
        let v0 = Double(region.minY) - (Double(dims.height)-1)*0.5
        let cx = (dw-1)*0.5, cy = (dh-1)*0.5
        let radius2 = max(1, cx*cx+cy*cy)
        let theta = angle * .pi/180
        let scale = 1 / (cos(theta) + abs(sin(theta))*max(dw/dh, dh/dw))
        let phi = theta + Double(turns) * .pi/2
        let c = cos(phi)*scale, s = sin(phi)*scale
        let k = distortion * 0.0022, norm = 1 / (1+max(0,k))
        let gains = (0...4096).map { exp2(falloff * Double($0)/4096) }
        let lin = Self.decode, gamma = Self.encode
        for j in 0..<oh {
            if Task.isCancelled { return nil }
            let v = Double(j) + v0
            let ax = c*u0 + s*v, ay = c*v - s*u0
            for i in 0..<ow {
                let dx = ax + c*Double(i), dy = ay - s*Double(i)
                let r2 = min(1, (dx*dx+dy*dy)/radius2)
                let radial = (1+k*r2)*norm
                let x = min(dw-1, max(0, dx*radial+cx))
                let y = min(dh-1, max(0, dy*radial+cy))
                let x0 = Int(x), y0 = Int(y)
                let fx = x - Double(x0), fy = y - Double(y0)
                let a = 4*(y0*w+x0), b = x0+1 < w ? a+4 : a
                let row = y0+1 < h ? 4*w : 0
                let out = 4*(j*ow+i)
                let gain = gains[min(4096, Int(4096*r2*radial*radial+0.5))]
                for channel in 0..<3 {
                    let p = a+channel, q = b+channel
                    let above = lin[Int(src[p])] * (1-fx) + lin[Int(src[q])] * fx
                    let below = lin[Int(src[p+row])] * (1-fx) + lin[Int(src[q+row])] * fx
                    let light = (above*(1-fy) + below*fy) * gain
                    dst[out+channel] = gamma[min(65535, Int(light*65535+0.5))]
                }
                dst[out+3] = 255
            }
        }
        return output.makeImage()
    }
}

#if targetEnvironment(simulator)
extension Framing {
    static func verify() {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(data: nil, width: 9, height: 7, bitsPerComponent: 8,
                            bytesPerRow: 36, space: space, bitmapInfo: flags)!
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<7 {
            for x in 0..<9 {
                let index = 4*(9*y+x)
                p[index] = UInt8(20+x*22); p[index+1] = UInt8(24+y*25)
                p[index+2] = 80; p[index+3] = 255
            }
        }
        let original = ctx.makeImage()!
        func bytes(_ frame: CGImage) -> [UInt8] {
            let dst = CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8,
                                bytesPerRow: 4*frame.width, space: space, bitmapInfo: flags)!
            dst.draw(frame, in: CGRect(x: 0,y: 0,width: frame.width,height: frame.height))
            return Array(UnsafeBufferPointer(start: dst.data!.assumingMemoryBound(to: UInt8.self),
                                             count: 4*frame.width*frame.height))
        }
        let raw = bytes(original)
        var a = Framing()
        precondition(a.image(original) === original)
        a.turn(true)
        let cw = a.image(original)!
        precondition(cw.width == 7 && cw.height == 9)
        let rotated = bytes(cw)
        for y in 0..<7 {
            for x in 0..<9 {
                let i = (9*y+x)*4, j = (7*x+6-y)*4
                precondition(rotated[j..<(j+4)].elementsEqual(raw[i..<(i+4)]))
            }
        }
        var b = Framing()
        b.turn(false)
        precondition(bytes(b.image(cw)!) == raw)
        b.turn(true)
        b.crop = CGRect(x: 2.0/9, y: 1.0/7, width: 4.0/9, height: 3.0/7)
        let part = b.image(original)!
        precondition(part.width == 4 && part.height == 3)
        precondition(bytes(part).prefix(4).elementsEqual(raw[44..<48]))
        b.turn(true)
        precondition(bytes(a.image(part)!) == bytes(b.image(original)!))
        var manual = Framing()
        manual.falloff = 1
        let light = bytes(manual.image(original)!)
        let mid = 4*(3*9+4)
        precondition(light[2] > raw[2] && light[mid+2] == raw[mid+2])
        manual.falloff = -1
        precondition(bytes(manual.image(original)!)[2] < raw[2])
        manual.falloff = 0
        for k in [-100.0,100.0] {
            manual.distortion = k
            let corrected = bytes(manual.image(original)!)
            precondition(corrected != raw && corrected[mid] == raw[mid])
            for angle in [-45.0, -1.5, 0.5, 45.0] {
                manual.angle = angle
                for _ in 0..<4 {
                    manual.turn(true)
                    let out = bytes(manual.image(original)!)
                    precondition(out.count == raw.count)
                    for n in stride(from: 0, to: out.count, by: 4) {
                        precondition(out[n] >= 19 && out[n+1] >= 23 && out[n+2] == 80 && out[n+3] == 255)
                    }
                }
            }
            manual.angle = 0
        }
        manual.crop = CGRect(x: -1, y: 0, width: 1, height: 1)
        precondition(!manual.valid && manual.image(original) == nil)
        for r: CGFloat in [1, 2.0/3, 1.5, 16.0/9, 4.0/5, 9.0/16] {
            var f = Framing()
            f.fit(ratio: r, imageAspect: 1.5)
            for delta: CGFloat in [-4, -0.15, 0.2, 4] {
                let move = CGSize(width: delta, height: -delta*0.75)
                f.crop = moved(f.crop, by: move)
                f.crop = resized(f.crop, by: move, left: delta < 0, top: true, normalizedRatio: r/1.5)
                precondition(f.valid && abs(f.crop.width*1.5/f.crop.height - r) < 1e-6)
            }
        }
    }
}
#endif
