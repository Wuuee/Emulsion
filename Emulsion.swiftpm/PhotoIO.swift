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

struct PhotoSource {
    let data: Data
    let width: Int
    let height: Int
    let isRAW: Bool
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
        let detectedSony = camera?.uppercased() == "ILCE-7CM2"
        // A rendered companion (including JPEGs from a RAW + JPEG pair) is
        // never labeled ARW just because it was shot with the same camera.
        let arw = arwHint || kind?.preferredFilenameExtension?.lowercased() == "arw" ||
            (detectedSony && kind?.conforms(to: .rawImage) == true && info?[kCGImagePropertyDNGDictionary] == nil)
        let raw = arw || rawHint || kind?.conforms(to: .rawImage) == true || info?[kCGImagePropertyDNGDictionary] != nil
        let hint = arw && Self.arwType != .rawImage && !Self.arwType.isDynamic ? Self.arwType.identifier : nil
        if raw {
            guard bytes.count >= 16, kind != .jpeg, kind != .heic, kind != .png,
                  let filter = Self.makeFilter(bytes, hint: hint),
                  let image = filter.outputImage else { throw PhotoError.raw }
            let extent = image.extent.integral
            guard !extent.isEmpty, !extent.isInfinite, !extent.isNull,
                  extent.width <= 150_000, extent.height <= 150_000 else { throw PhotoError.raw }
            width = Int(extent.width)
            height = Int(extent.height)
        } else {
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
        alpha7CII = detectedSony
        data = bytes
    }

    private static func makeFilter(_ bytes: Data, hint: String?) -> CIRAWFilter? {
        if let hint, let filter = CIRAWFilter(imageData: bytes, identifierHint: hint) { return filter }
        return CIRAWFilter(imageData: bytes, identifierHint: nil)
    }

    private static let rawContext = CIContext(options: [.cacheIntermediates: false])
    private func develop(edge: Int) throws -> CGImage {
        guard let filter = Self.makeFilter(data, hint: typeHint),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw PhotoError.raw }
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

    func decode(preview: Bool) throws -> CGImage {
        if !preview && width > 50_000_000 / height { throw PhotoError.size }
        let edge = max(width,height)
        let limit = preview ? min(2048,edge) : edge
        if isRAW {
            let image = try develop(edge: limit)
            guard preview || (image.width == width && image.height == height) else { throw PhotoError.raw }
            return image
        }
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

    func export(shift: Double, ev: Double, type: UTType, green: Double = 0, blue: Double = 0, grade: Grade = Grade()) throws -> Data {
        try Task.checkCancellation()
        let result: CGImage = try autoreleasepool {
            let source = try decode(preview: false)
            guard let image = Studio.render(source, shift: shift, ev: ev, green: green, blue: blue, grade: grade) else {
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
    static func verifyExport() throws {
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
            (.pro400h, [169, 83, 34]), (.hp5, [109, 109, 109])
        ]
        let prints: [(FilmStock?, PrintMode?, [Int])] = [
            (.portra, .proof, [181, 51, 26]), (.ektar, .proof, [183, 46, 25]),
            (.pro400h, .proof, [172, 55, 26]), (.portra, .neutral, [180, 50, 26]),
            (.ektar, .neutral, [180, 47, 25]), (.pro400h, .neutral, [177, 54, 26])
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
