import SwiftUI
import ImageIO
import CoreImage
import UniformTypeIdentifiers

struct PhotoFile: FileDocument {
    static var readableContentTypes: [UTType] { [.jpeg, .png] }
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw PhotoError.decode }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum PhotoError: LocalizedError {
    case decode, size, render, encode, raw
    var errorDescription: String? {
        switch self {
        case .decode: return "Could not read this photo. Try a local JPEG, HEIC or PNG."
        case .size: return "Full-size export supports up to 50 megapixels. You can still share the preview."
        case .render: return "Not enough memory to render this photo."
        case .raw: return "This RAW file could not be developed on this version of iPadOS."
        case .encode: return "Could not encode the image."
        }
    }
}

// ImageIO can decode an ARW but omit its TIFF dictionary. Inspect only the
// first directory in the bounded little-endian header used by Sony. No
// MakerNotes, recursive directories or image data are needed for this check.
private enum CameraHeader {
    case other, dng, sony7CII

    static func read(_ bytes: Data) -> CameraHeader {
        guard bytes.count >= 10, bytes.starts(with: [0x49, 0x49, 42, 0]) else { return .other }
        let head = Array(bytes.prefix(64 * 1024))
        func u16(_ i: Int) -> Int { Int(head[i]) | (Int(head[i+1]) << 8) }
        func u32(_ i: Int) -> Int { u16(i) | (u16(i+2) << 16) }
        let start = u32(4)
        guard start >= 8, start <= head.count - 2 else { return .other }
        let count = u16(start)
        guard count <= 512, count <= (head.count - start - 2) / 12 else { return .other }
        var make = false, model = false, sensor = false
        for index in 0..<count {
            let entry = start + 2 + 12 * index
            let tag = u16(entry), type = u16(entry+2)
            let length = u32(entry+4), offset = u32(entry+8)
            if tag == 50706, type == 1, length == 4 { return .dng } // DNGVersion
            if tag == 330, type == 4, length == 1 {
                sensor = offset >= 8 && offset <= bytes.count - 2
            }
            guard (tag == 271 || tag == 272), type == 2, (5...64).contains(length),
                  offset >= 8, offset <= head.count - length, head[offset + length - 1] == 0 else { continue }
            let text = String(decoding: head[offset..<(offset + length - 1)], as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if tag == 271 { make = text == "SONY" }
            if tag == 272 { model = text == "ILCE-7CM2" }
        }
        return make && model && sensor ? .sony7CII : .other
    }
}

struct PhotoSource {
    let data: Data
    let width: Int
    let height: Int
    let isRAW: Bool
    let lensDefault: Bool?
    let isARW: Bool
    let alpha7CII: Bool
    private let typeHint: String?
    static let arwType = UTType(filenameExtension: "arw", conformingTo: .rawImage) ?? .rawImage

    // Use the actual content type whenever possible. Only Files supplies a
    // trustworthy extension hint. A RAW request must never use its embedded JPEG.
    init(_ bytes: Data, rawHint: Bool = false, arwHint: Bool = false) throws {
        let source = CGImageSourceCreateWithData(bytes as CFData, nil)
        let kind = source.flatMap { CGImageSourceGetType($0) }.flatMap { UTType($0 as String) }
        let info = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        let tiff = info?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let camera = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let header = CameraHeader.read(bytes)
        let detectedSony = header == .sony7CII || camera?.uppercased() == "ILCE-7CM2"
        let dng = header == .dng || kind?.preferredFilenameExtension?.lowercased() == "dng"
        guard !(arwHint && dng) else { throw PhotoError.raw }
        // A rendered companion (including JPEGs from a RAW + JPEG pair) is
        // never labeled ARW just because it was shot with the same camera.
        let arw = !dng && (header == .sony7CII || arwHint || kind?.preferredFilenameExtension?.lowercased() == "arw" ||
            (detectedSony && kind?.conforms(to: .rawImage) == true && info?[kCGImagePropertyDNGDictionary] == nil))
        let raw = arw || rawHint || dng || kind?.conforms(to: .rawImage) == true || info?[kCGImagePropertyDNGDictionary] != nil
        let hint = arw && Self.arwType != .rawImage && !Self.arwType.isDynamic ? Self.arwType.identifier : nil
        if raw {
            guard bytes.count >= 16, kind != .jpeg, kind != .heic, kind != .png,
                  let filter = Self.makeFilter(bytes, hint: hint),
                  let image = filter.outputImage else { throw PhotoError.raw }
            lensDefault = filter.isLensCorrectionSupported ? filter.isLensCorrectionEnabled : nil
            let extent = image.extent.integral
            guard !extent.isEmpty, !extent.isInfinite, !extent.isNull,
                  extent.width <= 150_000, extent.height <= 150_000 else { throw PhotoError.raw }
            width = Int(extent.width)
            height = Int(extent.height)
        } else {
            lensDefault = nil
            guard let info, let w = info[kCGImagePropertyPixelWidth] as? Int,
                  let h = info[kCGImagePropertyPixelHeight] as? Int,
                  min(w,h) > 0, max(w,h) <= 150_000 else { throw PhotoError.decode }
            let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            width = rotated ? h : w
            height = rotated ? w : h
        }
        isRAW = raw
        isARW = arw
        typeHint = hint
        alpha7CII = arw && detectedSony
        data = bytes
    }

    private static func makeFilter(_ bytes: Data, hint: String?) -> CIRAWFilter? {
        if let hint, let filter = CIRAWFilter(imageData: bytes, identifierHint: hint) { return filter }
        return CIRAWFilter(imageData: bytes, identifierHint: nil)
    }

    private static let rawContext = CIContext(options: [.cacheIntermediates: false])
    func develop(edge: Int, lens: Bool? = nil) throws -> CGImage {
        guard let filter = Self.makeFilter(data, hint: typeHint),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw PhotoError.raw }
        // Never silently simulate profile support with a generic warp.
        if let lens {
            guard filter.isLensCorrectionSupported else { throw PhotoError.raw }
            filter.isLensCorrectionEnabled = lens
            guard filter.isLensCorrectionEnabled == lens else { throw PhotoError.raw }
        }
        // CIRAWFilter supplies the oriented image and native camera defaults.
        let scale = min(1, CGFloat(edge) / CGFloat(max(width, height)))
        if scale < 1 { filter.scaleFactor = Float(scale) }
        guard let image = filter.outputImage else { throw PhotoError.raw }
        let bounds = image.extent.integral
        guard !bounds.isInfinite, !bounds.isEmpty, !bounds.isNull,
              max(bounds.width, bounds.height) <= CGFloat(edge) + 8,
              let result = Self.rawContext.createCGImage(image, from: bounds, format: .RGBA8, colorSpace: space)
        else { throw PhotoError.raw }
        return result
    }

    func decode(preview: Bool, lens: Bool? = nil) throws -> CGImage {
        if !preview && width > 50_000_000 / height { throw PhotoError.size }
        let edge = max(width,height)
        let limit = preview ? min(2048,edge) : edge
        if isRAW {
            let image = try develop(edge: limit, lens: lens)
            guard preview || (image.width == width && image.height == height) else { throw PhotoError.raw }
            return image
        }
        guard lens == nil else { throw PhotoError.raw }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ]
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
              preview || (image.width == width && image.height == height) else { throw PhotoError.decode }
        return image
    }

    static func reduced(_ source: CGImage, edge: Int) throws -> CGImage {
        let ratio = Double(edge) / Double(max(source.width,source.height))
        if ratio >= 1 { return source }
        let w = max(1, Int((Double(source.width) * ratio).rounded()))
        let h = max(1, Int((Double(source.height) * ratio).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PhotoError.render }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let result = context.makeImage() else { throw PhotoError.render }
        return result
    }

    static func encode(_ image: CGImage, type: UTType) throws -> Data {
        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
        else { throw PhotoError.encode }
        // Write only the newly rendered pixels. Never copy the input metadata dictionary.
        let options: [CFString: Any] = type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.95] : [:]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw PhotoError.encode }
        return buffer as Data
    }

    func export(shift: Double, ev: Double, type: UTType, green: Double = 0, blue: Double = 0, grade: Grade = Grade(), framing: Framing = Framing()) throws -> Data {
        try Task.checkCancellation()
        let result: CGImage = try autoreleasepool {
            let prepared: CGImage = try autoreleasepool {
                let original = try decode(preview: false, lens: framing.lens)
                try Task.checkCancellation()
                guard let framed = framing.image(original) else {
                    try Task.checkCancellation()
                    throw PhotoError.render
                }
                return framed
            }
            guard let image = Studio.render(prepared, shift: shift, ev: ev, green: green, blue: blue, grade: grade) else {
                try Task.checkCancellation()
                throw PhotoError.render
            }
            return image
        }
        try Task.checkCancellation()
        return try Self.encode(result, type: type)
    }
}

#if targetEnvironment(simulator)
extension PhotoSource {
    static func verifyHeader() {
        // Deliberately tiny, synthetic IFD0. A model name alone, an invalid
        // offset or a DNG conversion must never trigger an ARW badge.
        var header: [UInt8] = [
            73,73,42,0, 8,0,0,0, 3,0,
            15,1, 2,0, 5,0,0,0, 50,0,0,0,
            16,1, 2,0, 10,0,0,0, 56,0,0,0,
            74,1, 4,0, 1,0,0,0, 66,0,0,0,
            0,0,0,0
        ]
        header += Array("SONY\0\0ILCE-7CM2\0".utf8) + [0,0]
        precondition(CameraHeader.read(Data(header)) == .sony7CII)
        for n in 0..<header.count { precondition(CameraHeader.read(Data(header.prefix(n))) == .other) }
        for offset in [4, 8, 14, 18, 26, 30, 42, 50, 56] {
            var invalid = header
            invalid.replaceSubrange(offset..<(offset+4), with: [255,255,255,255])
            precondition(CameraHeader.read(Data(invalid)) == .other)
        }
        header.replaceSubrange(34..<42, with: [18,198,1,0,4,0,0,0])
        precondition(CameraHeader.read(Data(header)) == .dng)
    }

    static func verifyExport() throws {
        verifyHeader()
        do {
            _ = try PhotoSource(Data([0,1,2,3]))
            fatalError("Invalid input accepted")
        } catch PhotoError.decode {}
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: 1200, height: 600, bitsPerComponent: 8,
                                  bytesPerRow: 4800, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PhotoError.render }
        ctx.setFillColor(red: 182/255.0, green: 64/255.0, blue: 34/255.0, alpha: 1)
        ctx.fill(CGRect(x: 0,y: 0,width: 1200,height: 600))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 600,y: 0,width: 600,height: 600))
        let bytes = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil),
              let image = ctx.makeImage() else { throw PhotoError.encode }
        let metadata: [CFString: Any] = [kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N"]]
        CGImageDestinationAddImage(dst, image, metadata as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw PhotoError.encode }
        let src = try PhotoSource(bytes as Data)
        guard try src.decode(preview: true).height == 1200 else { throw PhotoError.decode }
        let finish = Grade(contrast: 0.2, protection: 0.8, grain: 0.4, halation: 0.6)
        let preview = try src.decode(preview: true)
        guard let graded = Studio.render(preview, shift: 0, ev: 0, grade: finish) else { throw PhotoError.render }
        let saved = try PhotoSource.encode(graded, type: .png)
        let reopened = try PhotoSource(saved).decode(preview: false)
        guard reopened.width == graded.width, reopened.height == graded.height else { throw PhotoError.size }
        let expected: [(FilmStock?, [Int])] = [
            (nil, [173, 134, 69]), (.portra, [172, 81, 36]), (.ektar, [185, 79, 36]),
            (.pro400h, [169, 83, 34]), (.gold, [173, 79, 34]), (.hp5, [109, 109, 109])
        ]
        let prints: [(FilmStock?, PrintMode?, [Int])] = [
            (.portra, .proof, [181, 51, 26]), (.ektar, .proof, [183, 46, 25]),
            (.pro400h, .proof, [172, 55, 26]), (.portra, .neutral, [180, 50, 26]),
            (.ektar, .neutral, [180, 47, 25]), (.pro400h, .neutral, [177, 54, 26]),
            (.gold, .proof, [188, 52, 27]), (.gold, .neutral, [186, 51, 27])
        ]
        let legacy: [(FilmStock?, PrintMode?, [Int])] = expected.map { ($0.0, nil, $0.1) }
        for (stock, mode, values) in legacy + prints {
            for type in [UTType.jpeg, .png] {
                let encoded = try src.export(shift: -20, ev: stock == nil ? 0.3 : 0, type: type,
                                             green: 25, blue: 45, grade: Grade(stock: stock, printMode: mode))
                let back = try PhotoSource(encoded).decode(preview: false)
                guard back.width == 600, back.height == 1200,
                      let file = CGImageSourceCreateWithData(encoded as CFData, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(file, 0, nil) as? [CFString: Any],
                      properties[kCGImagePropertyGPSDictionary] == nil,
                      let pixel = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                      let patch = back.cropping(to: CGRect(x: 100,y: 100,width: 1,height: 1))
                else { throw PhotoError.decode }
                pixel.draw(patch, in: CGRect(x: 0,y: 0,width: 1,height: 1))
                let rgb = pixel.data!.assumingMemoryBound(to: UInt8.self)
                for (i,v) in values.enumerated() where abs(Int(rgb[i])-v) > 6 { throw PhotoError.render }
            }
        }
    }
}
#endif
