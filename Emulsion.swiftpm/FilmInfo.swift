import SwiftUI

struct FilmInfo: View {
    let film: FilmStock
    let mode: PrintMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(film.maker) · ISO \(film.iso) · \(film.mono ? "Black & white negative" : "Color negative")")
                        .font(.headline)
                    if let profile = film.profile {
                        ProfilePlot(title: "Relative sensitivity", lines: profile.sensitivity,
                                    left: "380 nm", middle: "580 nm", right: "780 nm", maximum: 1)
                        ProfilePlot(title: "Negative density", lines: profile.density,
                                    left: "−3 log H", middle: "+0.5", right: "+4 log H", maximum: 2.5)
                        Text(film.mono ? "One panchromatic layer. Color controls are held until you return to color film."
                             : "Red, green and blue layers. Sensitivity is normalized to each layer’s peak.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Label("Profile missing or invalid. Reinstall the complete app.", systemImage: "exclamationmark.triangle")
                    }
                    Divider()
                    Text("How this positive is made").font(.headline)
                    if film.mono || mode == .classic {
                        Text("The fitted negative curve shapes exposure. A common display conversion sets middle gray near 18%.")
                    } else {
                        Text(mode.title).font(.subheadline.bold())
                        Text(mode.detail)
                        Text("A precomputed color table models spectral exposure, coupled dye layers, filtered enlarger light, Kodak Portra Endura paper and a virtual scan. All stocks share one SDR tone mapping.")
                        Text("Neutral uses the reference filter settings for each film. Proof moves each magenta and yellow filter 25% toward the three-stock mean. That creative printing choice changes the cast, including gray areas.")
                    }
                    Text("ISO identifies the stock. All previews use your chosen EV.")
                    Text("The scan, grain and halation are approximations. The original scene spectrum and clipped detail cannot be recovered from an SDR photo.")
                    Divider()
                    if film.mono {
                        Text("HP5 Plus · fitted model").font(.headline)
                        Text("Approximate fit to the 2850 K wedge spectrogram and the characteristic curve for ILFOTEC HC 1+31, 6½ minutes at 20 °C. Spectrogram heights are used as relative weights.")
                        Link("ILFORD HP5 PLUS technical sheet · pp. 1, 5",
                             destination: URL(string: "https://www.ilfordphoto.com/amfile/file/download/file/1903/product/691/")!)
                    } else {
                        Text("Community profile · v0.3.2").font(.headline)
                        Text("Derived from spektrafilm by Andrea Volpato, © 2026. Codex reduced the chart data and generated print tables from the full profiles using spektrafilm 0.3.4. The profiles and tables are CC BY-SA 4.0.")
                        Link("spektrafilm · Andrea Volpato", destination: URL(string: "https://github.com/andreavolpato/spektrafilm")!)
                        Link("CC BY-SA 4.0 · license", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                    }
                    Text("Independent approximation. Film names identify the products modeled.").font(.footnote).foregroundStyle(.secondary)
                }.padding(24)
            }
            .navigationTitle(film.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

private struct ProfilePlot: View {
    let title: String
    let lines: [[Double]]
    let left: String
    let middle: String
    let right: String
    let maximum: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(String(format: "0 – %.1f", maximum)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Canvas { ctx, size in
                let colors: [Color] = lines.count == 1 ? [.white] : [.red, .green, .cyan]
                for k in 0...4 {
                    let y = size.height * CGFloat(k) / 4
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(grid, with: .color(.white.opacity(0.12)), lineWidth: 1)
                }
                for (c, line) in lines.enumerated() {
                    var path = Path()
                    for (i, v) in line.enumerated() {
                        let x = CGFloat(i) / CGFloat(line.count-1) * size.width
                        let y = size.height * CGFloat(1 - min(1, max(0, v / maximum)))
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    ctx.stroke(path, with: .color(colors[c]), lineWidth: 2)
                }
            }.frame(height: 116).padding(8)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Text(left)
                Spacer()
                Text(middle)
                Spacer()
                Text(right)
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}
