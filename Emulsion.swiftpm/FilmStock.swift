import Foundation

enum FilmStock: String, CaseIterable, Codable, Identifiable, Sendable {
    case portra = "kodak_portra_400"
    case ektar = "kodak_ektar_100"
    case pro400h = "fujifilm_pro_400h"
    case gold = "kodak_gold_200"
    case hp5 = "ilford_hp5_plus_400"

    var id: String { rawValue }
    var maker: String {
        switch self {
        case .portra, .ektar, .gold: return "Kodak"
        case .pro400h: return "Fujifilm"
        case .hp5: return "ILFORD"
        }
    }
    var name: String {
        switch self {
        case .portra: return "Portra 400"
        case .ektar: return "Ektar 100"
        case .pro400h: return "Pro 400H"
        case .gold: return "Gold 200"
        case .hp5: return "HP5 Plus"
        }
    }
    var mono: Bool { self == .hp5 }
    var iso: Int { self == .ektar ? 100 : (self == .gold ? 200 : 400) }
    var profile: StockProfile? { Self.profiles[self] }

    // Only installed models can render. Never silently substitute a synthetic look.
    private static let profiles: [FilmStock: StockProfile] = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        var result: [FilmStock: StockProfile] = [:]
        for film in allCases {
            guard let url = bundle.url(forResource: film.rawValue, withExtension: "json", subdirectory: "FilmData"),
                  let data = try? Data(contentsOf: url) else { continue }
            result[film] = StockProfile(data: data, film: film)
        }
        return result
    }()
}

// The four color data files are derived from spektrafilm by Andrea Volpato.
// https://github.com/andreavolpato/spektrafilm • CC BY-SA 4.0
// Reduced for Emulsion by Codex. See FilmData/CHANGELOG.txt and SPEKTRAFILM_LICENSE.txt.
// The independent HP5 fit uses the ILFORD HP5 PLUS Nov 2018 technical sheet.
struct StockProfile: Sendable {
    private struct Payload: Decodable {
        let stock: String
        let nm: [Int]
        let logH: [Int]
        let logSensitivity: [[Double]]?
        let sensitivity: [[Double]]?
        let density: [[Double]]
    }

    let mono: Bool
    let sensitivity: [[Double]]   // channel-major, normalized to peak, 380...780 nm
    let density: [[Double]]       // channel-major, relative log H from -3 to +4
    let projection: [[Double]]    // output layer by input primary, flat-spectrum normalized

    init?(data: Data, film: FilmStock) {
        guard let file = try? JSONDecoder().decode(Payload.self, from: data),
              file.stock == film.rawValue, file.nm == [380, 780, 81], file.logH == [-3, 4, 256],
              let s = film.mono ? file.sensitivity : file.logSensitivity,
              s.count == 81, file.density.count == 256 else { return nil }
        let count = film.mono ? 1 : 3
        guard s.allSatisfy({ row in
            row.count == count && row.allSatisfy { (film.mono ? 0.0...1.0 : -40.0...10.0).contains($0) }
        }), file.density.allSatisfy({ row in
            row.count == count && row.allSatisfy { (-1.0...6.0).contains($0) }
        }) else { return nil }

        var weights = [[Double]](), curves = [[Double]]()
        for c in 0..<count {
            let response = s.map { film.mono ? $0[c] : pow(10.0, $0[c]) }
            guard let peak = response.max(), peak > 0 else { return nil }
            weights.append(response.map { $0 / peak })
            var curve = file.density.map { $0[c] }
            // Tiny reversals occur at the tails of the reconstructed color profiles.
            for i in 1..<curve.count { curve[i] = max(curve[i], curve[i-1]) }
            guard curve[109] - curve[0] > 0.1, curve[200] > curve[110] else { return nil }
            curves.append(curve)
        }
        mono = film.mono
        sensitivity = weights
        density = curves
        // Nonnegative RGB basis, constant for neutral input. Equal-energy trapezoid.
        var rows = Array(repeating: [Double](repeating: 0, count: 3), count: count)
        for i in 0..<81 {
            let wavelength = Double(380 + 5*i)
            let basis = [620.0, 535.0, 430.0].map { center -> Double in
                let z = (wavelength - center) / 26.0
                return exp(-0.5 * z * z)
            }
            let total = basis.reduce(0, +)
            for c in 0..<count {
                let k = weights[c][i] * ((i == 0 || i == 80) ? 0.5 : 1.0) / total
                for j in 0..<3 { rows[c][j] += k * basis[j] }
            }
        }
        for c in 0..<count {
            let sum = rows[c].reduce(0, +)
            rows[c] = rows[c].map { $0 / sum }
        }
        projection = film.mono ? Array(repeating: rows[0], count: 3) : rows
    }

    // A shared negative-to-positive mapping for all color stocks.
    // These slopes and the .003 print black are display choices, not stock data.
    func tables(ev: Double) -> [[Double]] {
        let power = mono ? [1.54] : [1.76, 1.87, 1.57]
        let gain = exp2(ev)
        let positions = (0...2048).map { i -> Double in
            let u = Double(i) / 1024.0
            let x = log10(max(u * u * gain, 1e-8) / 0.18)
            return min(255, max(0, (x + 3) * 255 / 7))
        }
        var tables = [[Double]]()
        for c in density.indices {
            let curve = density[c]
            func response(_ t: Double) -> Double {
                let k = min(254, Int(t))
                let d = curve[k] + (t - Double(k)) * (curve[k+1] - curve[k])
                return expm1(log(10.0) * power[c] * (d - curve[0]))
            }
            let mid = response(3.0 * 255 / 7)
            tables.append(positions.map { position -> Double in
                let linear = 0.003 + 0.177 * response(position) / mid
                if linear <= 0.0031308 { return 12.92 * linear }
                return 1.055 * pow(linear, 1.0/2.4) - 0.055
            })
        }
        return mono ? Array(repeating: tables[0], count: 3) : tables
    }
}
