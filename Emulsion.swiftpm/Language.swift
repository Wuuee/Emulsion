import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, simplified, english
    static let key = "preferences.interfaceLanguage"
    var id: String { rawValue }
    var chinese: Bool {
        switch self {
        case .simplified: return true
        case .english: return false
        case .system: return Locale.preferredLanguages.first?.hasPrefix("zh") == true
        }
    }
    var locale: Locale {
        switch self {
        case .system: return .autoupdatingCurrent
        case .simplified: return Locale(identifier: "zh-Hans")
        case .english: return Locale(identifier: "en")
        }
    }
    func callAsFunction(_ en: String, _ zh: String) -> String { chinese ? zh : en }
    func explain(_ error: Error) -> String {
        if let photo = error as? PhotoError {
            switch photo {
            case .decode: return self("Could not read this image. Try a local JPEG, HEIC or PNG.", "无法读取这张照片。请尝试本机的 JPEG、HEIC 或 PNG 文件。")
            case .size: return self("Full-size export supports up to 50 MP. You can still share the preview.", "原尺寸导出支持最多 5000 万像素。你仍可以分享预览图。")
            case .render: return self("Insufficient memory to render the photo.", "内存不足，无法处理这张照片。")
            case .encode: return self("Could not encode the image.", "无法编码图像。")
            case .raw: return self("The system RAW decoder could not open this file. Check the camera model or try a JPEG.", "系统无法解码此 RAW 文件。请检查相机型号支持情况，或改用 JPEG。")
            }
        }
        if let issue = error as? ProjectError {
            switch issue {
            case .corrupt: return self("The project cannot be opened. Its files have been left in place.", "无法打开这个项目，原有文件已保留。")
            case .save: return self("Could not save the project. Check free space and try again.", "无法保存项目，请检查可用空间后重试。")
            }
        }
        return error.localizedDescription
    }
}

private struct LanguageKey: EnvironmentKey {
    static let defaultValue = AppLanguage.system
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[LanguageKey.self] }
        set { self[LanguageKey.self] = newValue }
    }
}

extension PrintMode {
    func short(_ language: AppLanguage) -> String {
        switch self {
        case .proof: return language(label, "试印 25%")
        case .neutral: return language(label, "中性")
        case .classic: return language(label, "经典")
        }
    }
    func heading(_ language: AppLanguage) -> String {
        self == .classic ? language(title, "旧版正像 · 1.1") : "Endura · " + short(language)
    }
    func explanation(_ language: AppLanguage) -> String {
        switch self {
        case .proof: return language(detail, "共用 25% 的滤色设定，保留部分印相偏色。")
        case .neutral: return language(detail, "根据每款负片分别校正印相色彩。")
        case .classic: return language(detail, "沿用第 14 版的转正方式，不模拟相纸。")
        }
    }
}

struct PreferencesView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    private var version: String {
        let info = Bundle.main.infoDictionary
        let number = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(number) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(language("Language", "语言")) {
                    Picker(language("App language", "界面语言"), selection: $language) {
                        Text(language("System", "跟随系统")).tag(AppLanguage.system)
                        Text("简体中文").tag(AppLanguage.simplified)
                        Text("English").tag(AppLanguage.english)
                    }.pickerStyle(.segmented).accessibilityIdentifier("settings.language")
                }
                Section(language("About Emulsion", "关于 Emulsion")) {
                    LabeledContent(language("Version", "版本"), value: version)
                    Text(language("A personal film darkroom for iPad. Choose a negative, compare prints and fine-tune a non-destructive edit.",
                                  "一间个人使用的 iPad 胶片暗房。选择负片、对比印相效果，随时调整，不改变原图。"))
                    Text(language("Color film data and print tables are adapted from spektrafilm by Andrea Volpato (CC BY-SA 4.0). HP5 Plus uses an independent fit. Tap the film name for curves and sources.",
                                  "彩色胶片数据和印相表改编自 Andrea Volpato 的 spektrafilm（CC BY-SA 4.0）。HP5 Plus 采用独立拟合。点按胶片名称可查看曲线与来源。"))
                    Text(language("Independent simulations. Built with assistance from Codex.", "模拟效果仅供参考。项目由 Codex 辅助开发。"))
                        .foregroundStyle(.secondary)
                }
                Section(language("On this iPad", "本机存储")) {
                    Text(language("Each project stores a local copy of the selected file, a thumbnail and the latest adjustments. No cloud sync or backup. Export your work before deleting the app. Removing a project leaves Photos and Files untouched.",
                                  "项目保存所选文件的本地副本、缩略图和最近的调整参数。不进行云同步或备份，卸载前请先导出作品。删除项目不会影响「照片」或「文件」中的原件。"))
                    Text(language("Import Sony α7C II originals (.ARW) via Files. The system develops the original for an SDR preview and sRGB export. Camera support varies with iPadOS.",
                                  "索尼 α7C II 请通过「文件」选择 .ARW 原片，导入后核对项目卡片的 ARW 标记。系统解码后进行 SDR 预览和 sRGB 导出，支持的机型随 iPadOS 版本而异。"))
                }
                Section(language("Gestures", "操作手势")) {
                    Text(language("Pinch to zoom, drag to pan and double-tap to zoom or fit. Press and hold for the original. In split view, move the divider to compare before and after.",
                                  "双指缩放，放大后拖动查看细节，双击放大或复位。长按查看原图。开启前后对比后，拖动中线查看左侧原图与右侧调整效果。"))
                }
            }
            .navigationTitle(language("Settings", "设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language("Done", "完成")) { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.locale, language.locale)
        .statusBarHidden()
    }
}
