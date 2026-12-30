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
                Section {
                    NavigationLink {
                        LocalPrivacy(language: language)
                    } label: {
                        Label(language("Privacy and local files", "隐私与本机文件"), systemImage: "hand.raised")
                    }.accessibilityIdentifier("settings.privacy")
                }
                Section(language("About Emulsion", "关于 Emulsion")) {
                    LabeledContent(language("Version", "版本"), value: version)
                    Text(language("A personal film darkroom for iPad. Choose a negative, compare prints and fine-tune a non-destructive edit.",
                                  "一间个人使用的 iPad 胶片暗房。选择负片、对比印相效果，随时调整，不改变原图。"))
                    Text(language("Color film data and print tables are adapted from spektrafilm by Andrea Volpato (CC BY-SA 4.0). HP5 Plus uses an independent fit. Tap the film name for curves and sources.",
                                  "彩色胶片数据和印相表改编自 Andrea Volpato 的 spektrafilm（CC BY-SA 4.0）。HP5 Plus 采用独立拟合。点按胶片名称可查看曲线与来源。"))
                    Text(language("Independent simulations.", "模拟效果仅供参考。"))
                        .foregroundStyle(.secondary)
                }
                Section(language("On this iPad", "本机存储")) {
                    Text(language("Each project stores a local copy of the selected file, a thumbnail and the latest adjustments. No cloud sync or backup. Export your work before deleting the app. Removing a project leaves Photos and Files untouched.",
                                  "项目保存所选文件的本地副本、缩略图和最近的调整参数。不进行云同步或备份，卸载前请先导出作品。删除项目不会影响「照片」或「文件」中的原件。"))
                    Text(language("Import Sony α7C II originals (.ARW) via Files. The system develops the original for an SDR preview and sRGB export. Camera support varies with iPadOS.",
                                  "索尼 α7C II 请通过「文件」选择 .ARW 原片，导入后核对项目卡片的 ARW 标记。系统解码后进行 SDR 预览和 sRGB 导出，支持的机型随 iPadOS 版本而异。"))
                }
                Section(language("Gestures", "操作手势")) {
                    Text(language("Open Lens in the adjustment panel to correct distortion. Tap a slider value to reset just that control. Save a recipe to reuse film and colour on another project. Crops and lens corrections stay with the photo.",
                                  "打开调整面板中的「镜头校正」修正畸变。点按滑块旁的数值可单独还原。保存配方后，可以在另一张照片上应用相同胶片和调色。裁切和镜头校正只属于当前照片。"))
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

// Kept entirely offline, including when there is no network connection.
private struct LocalPrivacy: View {
    let language: AppLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section(language("Photo access", "照片访问")) {
                Text(language("Emulsion processes photos on this iPad. It does not send your photos, edits or usage data to the developer. No account, ads, analytics or tracking.",
                              "Emulsion 在这台 iPad 上处理照片，不向开发者发送照片、编辑内容或使用数据。无需账号，未接入广告、统计或跟踪服务。"))
                    .accessibilityIdentifier("privacy.summary")
                Text(language("The system picker provides the photo or file you choose. Your storage provider may download a cloud item to make it available.",
                              "系统选择器只交给应用你选择的照片或文件。选择云端项目时，存储服务可能先将它下载到设备。"))
            }
            Section(language("What stays on this device", "本机保留的内容")) {
                Text(language("A project keeps a copy of the imported file, including any embedded metadata such as location, plus thumbnails, a title and edit settings. Projects are excluded from system backup.",
                              "项目保存导入文件的副本，包括文件可能带有的地点等元数据，还会保存缩略图、标题和调整参数。项目目录已排除在系统备份之外。"))
                Text(language("Language and the recipe you save are app preferences. A recipe has no photo or crop. Saving a new one replaces the previous one.",
                              "界面语言和手动保存的配方写入本应用的偏好设置。配方不含照片或构图，新配方会覆盖旧配方。"))
            }
            Section(language("Deletion and sharing", "删除与分享")) {
                Text(language("Delete a project from the library to remove its local copies. This leaves the source in Photos or Files, your saved recipe and previous exports untouched. Export important work before removing the app.",
                              "在项目库删除项目可移除该项目的本地文件。原来保存在「照片」或「文件」中的原件、已保存的配方和之前导出的图片会保留。卸载前请导出重要作品。"))
                Text(language("Export and Share send the rendered image to the destination you choose. Emulsion does not copy GPS tags into the rendered JPEG or PNG. Other apps and services handle shared files under their own policies.",
                              "导出或分享会将处理后的图片交给你所选的位置或应用。Emulsion 不把原图的 GPS 标签复制到导出的 JPEG 或 PNG。接收方按其各自的隐私政策处理文件。"))
                Text(language("Film references open external websites only when tapped. The linked sites follow their own privacy policies.",
                              "点按胶片资料里的外部链接时会打开相应网站，这些网站适用各自的隐私政策。"))
            }
        }
        .navigationTitle(language("Privacy", "隐私说明"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    Label(language("Back to settings", "返回设置"), systemImage: "chevron.backward")
                }.accessibilityIdentifier("privacy.back")
            }
        }
    }
}
