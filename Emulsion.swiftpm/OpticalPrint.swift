import Foundation
import CryptoKit

enum PrintMode: String, CaseIterable, Codable, Sendable {
    case proof, neutral, classic
    var label: String {
        switch self {
        case .proof: return "Proof 25%"
        case .neutral: return "Neutral"
        case .classic: return "1.1"
        }
    }
    var title: String {
        self == .classic ? "Legacy positive · 1.1" : "Endura · " + label
    }
    var detail: String {
        switch self {
        case .proof: return "25% shared filtration leaves a print color cast."
        case .neutral: return "Individual filtration balances each negative."
        case .classic: return "Uses the legacy negative conversion; no paper-print simulation."
        }
    }
}

// Generic offline lookup. See FilmData/CHANGELOG.txt and PRINT.md for the
// external model, CC BY-SA assets and the common SDR adaptation.
struct OpticalPrint: Sendable {
    private struct Spec: Decodable {
        let edge: Int
        let logK: Int
        let limit: Int
        let paper: String
        let sha256: [String: String]
    }

    private static let edge = 49
    private static let multiplier = 48.0 / log(1025.0)
    private static let samples = 4096
    private let tone: [Double]
    private let cube: [SIMD3<Float>]

    private static func file(_ name: String, _ ext: String) -> Data? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let path = bundle.url(forResource: name, withExtension: ext, subdirectory: "FilmData") else { return nil }
        return try? Data(contentsOf: path, options: .mappedIfSafe)
    }

    private static let spec: Spec? = {
        guard let data = file("print", "json"),
              let value = try? JSONDecoder().decode(Spec.self, from: data),
              value.edge == edge, value.logK == 64, value.limit == 16,
              value.paper == "kodak_portra_endura" else { return nil }
        return value
    }()

    static func valid(_ data: Data, named name: String, count: Int) -> Bool {
        guard data.count == count, let expected = spec?.sha256[name + ".bin"] else { return false }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return digest == expected
    }

    private static let sharedTone: [Double]? = {
        guard let data = file("sdr", "bin"), valid(data, named: "sdr", count: 4 * (samples+1)) else { return nil }
        let values: [Double] = data.withUnsafeBytes { raw in
            (0...samples).map { i in
                let bits = raw.loadUnaligned(fromByteOffset: 4*i, as: UInt32.self)
                return Double(Float(bitPattern: UInt32(littleEndian: bits)))
            }
        }
        guard values.first == 0, values.last == 1,
              zip(values, values.dropFirst()).allSatisfy({ $0.0 <= $0.1 }) else { return nil }
        return values
    }()

    private init?(film: FilmStock, mode: PrintMode) {
        let name = film.rawValue + "_" + mode.rawValue
        let count = Self.edge * Self.edge * Self.edge
        guard let curve = Self.sharedTone, let data = Self.file(name, "bin"),
              Self.valid(data, named: name, count: 6 * count) else { return nil }
        tone = curve
        cube = data.withUnsafeBytes { raw -> [SIMD3<Float>] in
            func value(_ position: Int) -> Float {
                let n = raw.loadUnaligned(fromByteOffset: position, as: UInt16.self)
                return Float(UInt16(littleEndian: n)) / 65535
            }
            var values = [SIMD3<Float>]()
            values.reserveCapacity(count)
            for i in stride(from: 0, to: data.count, by: 6) {
                values.append(SIMD3(value(i), value(i+2), value(i+4)))
            }
            return values
        }
    }

    // Immutable, once per mode. The comparison sheet and the main editor
    // use these same arrays. An invalid stock fails independently.
    private static func tables(_ mode: PrintMode) -> [FilmStock: OpticalPrint] {
        var values: [FilmStock: OpticalPrint] = [:]
        for film in FilmStock.allCases where !film.mono {
            values[film] = OpticalPrint(film: film, mode: mode)
        }
        return values
    }

    private static let proof = tables(.proof)
    private static let neutral = tables(.neutral)

    static func load(_ film: FilmStock, _ mode: PrintMode) -> OpticalPrint? {
        switch mode {
        case .proof: return proof[film]
        case .neutral: return neutral[film]
        case .classic: return nil
        }
    }

    @inline(__always)
    func scene(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let y = 0.2126*rgb.x + 0.7152*rgb.y + 0.0722*rgb.z
        guard y > 0 else { return .zero }
        let position = sqrt(min(1, y)) * Double(Self.samples)
        let i = min(Int(position), Self.samples-1)
        let value = tone[i] + (tone[i+1]-tone[i]) * (position-Double(i))
        let t = min(1, max(rgb.x, rgb.y, rgb.z) * (255 * 12.92 / 8))
        let mix = t*t*(3-2*t)
        let gray = SIMD3<Double>(repeating: y)
        return (gray + (rgb-gray)*mix) * (value/y)
    }

    @inline(__always)
    private func coordinate(_ x: Double) -> Double {
        min(48, log1p(64 * max(0, min(16, x))) * Self.multiplier)
    }

    @inline(__always)
    func sample(_ rgb: SIMD3<Double>) -> SIMD3<Float> {
        // Blue runs fastest. Walk the tetrahedron in descending fractional
        // order, so a neutral stays on the diagonal instead of mixing edges.
        let r = coordinate(rgb.x), g = coordinate(rgb.y), b = coordinate(rgb.z)
        let i = min(47, Int(r)), j = min(47, Int(g)), k = min(47, Int(b))
        var u = Float(r-Double(i)), v = Float(g-Double(j)), w = Float(b-Double(k))
        var du = Self.edge*Self.edge, dv = Self.edge, dw = 1
        let lo = i*du + j*dv + k
        let hi = lo + du + dv + dw
        if v > u { swap(&u, &v); swap(&du, &dv) }
        if w > v { swap(&v, &w); swap(&dv, &dw) }
        if v > u { swap(&u, &v); swap(&du, &dv) }
        let lower = cube[lo]*(1-u) + cube[lo+du]*(u-v)
        let upper = cube[hi-dw]*(v-w) + cube[hi]*w
        return lower + upper
    }
}
