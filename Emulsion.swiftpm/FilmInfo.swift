import SwiftUI

struct FilmInfo: View {
    @Environment(\.appLanguage) private var lang
    let film: FilmStock
    let mode: PrintMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(film.maker) · ISO \(film.iso) · \(film.mono ? lang("Black & white negative", "黑白负片") : lang("Color negative", "彩色负片"))")
                        .font(.headline)
                    if let profile = film.profile {
                        ProfilePlot(title: lang("Relative sensitivity", "相对感光度"), lines: profile.sensitivity,
                                    left: "380 nm", middle: "580 nm", right: "780 nm", maximum: 1)
                        ProfilePlot(title: lang("Negative density", "负片密度"), lines: profile.density,
                                    left: "−3 log H", middle: "+0.5", right: "+4 log H", maximum: 2.5)
                        Text(film.mono ? lang("One panchromatic layer. Color controls are held until you return to color film.", "单层全色感光。切回彩色胶片后，原有的色彩调整会恢复。")
                             : lang("Red, green and blue layers. Sensitivity is normalized to each layer’s peak.", "红、绿、蓝三层响应，每条曲线都以该层峰值为基准归一化。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Label(lang("Profile missing or invalid. Reinstall the complete app.", "配置缺失或无效，请重新安装完整应用。"), systemImage: "exclamationmark.triangle")
                    }
                    Divider()
                    Text(lang("How this positive is made", "如何得到这张正像")).font(.headline)
                    if film.mono || mode == .classic {
                        Text(lang("The fitted negative curve shapes exposure. A common display conversion sets middle gray near 18%.", "根据拟合的负片曲线处理曝光，再通过统一的显示转换，将中灰设在约 18%。"))
                    } else {
                        Text(mode.heading(lang)).font(.subheadline.bold())
                        Text(mode.explanation(lang))
                        Text(lang("A precomputed color table models spectral exposure, coupled dye layers, filtered enlarger light, Kodak Portra Endura paper and a virtual scan. All stocks share one SDR tone mapping.", "预计算的色彩表用于模拟光谱曝光、染料层耦合、放大机滤色、Kodak Portra Endura 相纸和虚拟扫描。各胶片采用相同的 SDR 色调映射。"))
                        Text(lang("Neutral uses the reference filter settings for each film. Proof moves each magenta and yellow filter 25% toward the fixed Portra 400, Ektar 100 and Pro 400H mean. That creative printing choice changes the cast, including gray areas.", "中性模式逐卷使用参考滤色参数。试印模式让各胶片的品红和黄色滤色量向 Portra 400、Ektar 100 和 Pro 400H 的固定平均值靠近 25%，这会改变偏色，灰色区域也会受到影响。"))
                    }
                    Text(lang("ISO identifies the stock. All previews use your chosen EV.", "ISO 用于标识胶片。所有预览都使用你设置的 EV。"))
                    Text(lang("The scan, grain and halation are approximations. The original scene spectrum and clipped detail cannot be recovered from an SDR photo.", "扫描、颗粒和光晕均为近似模拟。无法从 SDR 照片恢复原始场景的光谱或已丢失的细节。"))
                    Divider()
                    if film.mono {
                        Text(lang("HP5 Plus · fitted model", "HP5 Plus · 拟合模型")).font(.headline)
                        Text(lang("Approximate fit to the 2850 K wedge spectrogram and the characteristic curve for ILFOTEC HC 1+31, 6½ minutes at 20 °C. Spectrogram heights are used as relative weights.", "依据 2850 K 楔形光谱图及 ILFOTEC HC 1+31 在 20 °C 下显影 6 分 30 秒的特性曲线进行近似拟合，以光谱图高度作为相对权重。"))
                        Link(lang("ILFORD HP5 PLUS technical sheet · pp. 1, 5", "ILFORD HP5 PLUS 技术资料 · 第 1、5 页"),
                             destination: URL(string: "https://www.ilfordphoto.com/amfile/file/download/file/1903/product/691/")!)
                    } else {
                        Text(lang("Community profile · v0.3.2", "社区配置 · v0.3.2")).font(.headline)
                        Text(lang("Derived from spektrafilm by Andrea Volpato, © 2026. Codex reduced the chart data and generated print tables from the full profiles using spektrafilm 0.3.4. The profiles and tables are CC BY-SA 4.0.", "改编自 Andrea Volpato 的 spektrafilm（© 2026）。Codex 精简了图表数据，并使用 spektrafilm 0.3.4 和完整配置生成了印相表。配置与表格采用 CC BY-SA 4.0 许可。"))
                        Link("spektrafilm · Andrea Volpato", destination: URL(string: "https://github.com/andreavolpato/spektrafilm")!)
                        Link(lang("CC BY-SA 4.0 · license", "CC BY-SA 4.0 · 许可协议"), destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                    }
                    Text(lang("Independent approximation. Film names identify the products modeled.", "独立制作的近似模拟。胶片名称仅用于说明模拟对象。")).font(.footnote).foregroundStyle(.secondary)
                }.padding(24)
            }
            .navigationTitle(film.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(lang("Done", "完成")) { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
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
