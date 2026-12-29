import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

#if targetEnvironment(simulator)
func smokeStage(_ stage: String) {
    if ProcessInfo.processInfo.arguments.contains("--smoke-test") {
        print("Smoke: \(stage)")
        try? stage.write(to: URL.temporaryDirectory.appendingPathComponent("smoke-stage"), atomically: true, encoding: .utf8)
    }
}
#endif

struct Workspace: View {
    @AppStorage(AppLanguage.key) private var lang = AppLanguage.system
    @State private var projects: [PhotoProject] = []
    @State private var unavailable = 0
    @State private var opened: OpenProject?
    @State private var loading = true
    @State private var ready = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showSettings = false
    @State private var picked: PhotosPickerItem?
    @State private var issue = ""
    @State private var removing: PhotoProject?
    @State private var renaming: PhotoProject?
    @State private var title = ""
    private let disk: ProjectDisk
    private let accent = Color(red: 0.22, green: 0.63, blue: 1)
    private let background = Color(white: 0.055)

    init() {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--smoke-test") {
            disk = ProjectDisk(root: URL.temporaryDirectory.appending(path: "EmulsionSmoke", directoryHint: .isDirectory))
            return
        }
        #endif
        disk = .local
    }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            Group {
                if let opened {
                    ContentView(project: opened, persist: { record($0, for: opened.id) },
                                back: { self.opened = nil }, preferences: { showSettings = true },
                                photos: { showPhotos = true }, files: { showFiles = true })
                        .id(opened.id)
                } else if ready {
                    library
                }
            }
            .disabled(loading || showPhotos)
            .accessibilityHidden(loading || showPhotos)
            if showPhotos { photoPage }
            if loading {
                ProgressView().controlSize(.large).tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(background.opacity(0.83).ignoresSafeArea())
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .statusBarHidden(true)
        .sheet(isPresented: $showSettings) { PreferencesView() }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image, .rawImage, PhotoSource.arwType]) { result in
            switch result {
            case .success(let url): open { try disk.importFile(url) }
            case .failure(let error): if !error.isCancelledFileAccess { issue = lang.explain(error) }
            }
        }
        .alert(lang("Emulsion", "提示"), isPresented: Binding(get: { !issue.isEmpty }, set: { if !$0 { issue = "" } })) {
            Button(lang("OK", "好")) { issue = "" }
        } message: { Text(issue) }
        .environment(\.appLanguage, lang)
        .environment(\.locale, lang.locale)
        .task { if !ready { await start() } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            showPhotos = false
            picked = nil
            guard !loading else { return }
            loading = true
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoError.decode }
                    let project = try await Task.detached(priority: .userInitiated) { [disk] in
                        try disk.create(data)
                    }.value
                    enter(project)
                } catch { issue = lang.explain(error) }
                loading = false
            }
        }
    }

    private func start() async {
        loading = true
        do {
            #if targetEnvironment(simulator)
            let smoke = ProcessInfo.processInfo.arguments.contains("--smoke-test")
            if smoke && !ProcessInfo.processInfo.arguments.contains("--reopen-test") { try? FileManager.default.removeItem(at: disk.root) }
            #endif
            let loaded = try await Task.detached { [disk] in try disk.list() }.value
            projects = loaded.0
            unavailable = loaded.1
        } catch { issue = lang.explain(error) }
        loading = false
        ready = true
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--smoke-test") {
            let flags = ProcessInfo.processInfo.arguments
            if !flags.contains("--empty-test") && !flags.contains("--reopen-test") { await smokeLibrary() }
        }
        #endif
    }

    private func open(_ work: @escaping @Sendable () throws -> OpenProject) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do { enter(try await Task.detached(priority: .userInitiated, operation: work).value) }
            catch { issue = lang.explain(error) }
        }
    }

    private func enter(_ project: OpenProject) {
        upsert(project.record)
        opened = project
    }

    private func upsert(_ record: PhotoProject) {
        projects.removeAll { $0.id == record.id }
        projects.append(record)
        projects.sort { $0.modified > $1.modified }
    }

    // One small atomic write per settled change, never once per slider tick.
    @discardableResult
    private func record(_ settings: Settings, for id: UUID) -> Bool {
        guard var item = projects.first(where: { $0.id == id }) else { return false }
        guard item.settings != settings else { return true }
        item.settings = settings
        item.modified = Date()
        do {
            try disk.save(item)
            upsert(item)
            return true
        } catch {
            issue = lang.explain(ProjectError.save)
            return false
        }
    }

    private var photoPage: some View {
        VStack(spacing: 0) {
            HStack {
                Button { showPhotos = false; picked = nil } label: {
                    Text(lang("Cancel", "取消")).frame(minWidth: 54, minHeight: 48).contentShape(Rectangle())
                }.accessibilityIdentifier("photos.cancel")
                Spacer()
                Button { showPhotos = false; showFiles = true } label: {
                    Label(lang("Files", "文件"), systemImage: "folder").frame(minHeight: 48).contentShape(Rectangle())
                }
            }
            .overlay { Text(lang("Choose a photo", "选择照片")).font(.headline).allowsHitTesting(false) }
            .padding(.horizontal, 16)
            Divider()
            PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .current) {
                Text(lang("Photos", "照片"))
            }
            .photosPickerStyle(.inline)
            .photosPickerDisabledCapabilities(.selectionActions)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(background.ignoresSafeArea())
        .accessibilityAction(.escape) { showPhotos = false }
    }

    private var library: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(lang("Projects", "项目")).font(.largeTitle.bold())
                    .accessibilityIdentifier("projects.title")
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3.weight(.medium))
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .foregroundStyle(.primary)
                .accessibilityLabel(lang("Settings", "设置"))
                .accessibilityIdentifier("projects.settings")
                if !projects.isEmpty {
                    Menu {
                        Button { showPhotos = true } label: { Label(lang("Photos", "照片"), systemImage: "photo") }
                        Button { showFiles = true } label: { Label(lang("Files · RAW", "文件 · RAW"), systemImage: "folder") }
                    } label: {
                        Label(lang("Import", "导入"), systemImage: "plus")
                            .font(.headline).padding(.horizontal, 16).frame(height: 42)
                            .background(accent, in: Capsule()).foregroundStyle(.black)
                    }.accessibilityIdentifier("projects.add")
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            if unavailable > 0 {
                Text(lang("\(unavailable) projects could not be read. Files were preserved.",
                          "有 \(unavailable) 个项目暂时无法读取，文件已保留。"))
                    .font(.callout).foregroundStyle(.secondary).padding(.horizontal)
            }
            if projects.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 52, weight: .light)).foregroundStyle(accent).padding(.bottom, 8)
                    Text(lang("Start with a photo", "从一张照片开始")).font(.title2.bold())
                    Text(lang("Your photos and edits stay on this iPad.", "照片副本和调整参数仅保存在这台 iPad 上。"))
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button { showPhotos = true } label: {
                        Label(lang("Choose from Photos", "从照片选择"), systemImage: "photo")
                            .font(.headline).foregroundStyle(.black).frame(minWidth: 188, minHeight: 48)
                            .padding(.horizontal, 14).background(accent, in: Capsule())
                    }.padding(.top, 10).accessibilityIdentifier("projects.photos")
                    Button { showFiles = true } label: {
                        Label(lang("Import from Files · RAW", "从文件导入 · RAW"), systemImage: "folder")
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("projects.files")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 50)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 224, maximum: 420), spacing: 18)], spacing: 22) {
                        ForEach(projects) { item in
                            projectCard(item)
                        }
                    }.padding(.horizontal, 24).padding(.bottom, 24)
                }
            }
        }
        .alert(lang("Rename project", "重命名项目"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { item in
            TextField(lang("Project name", "项目名称"), text: $title)
            Button(lang("Save", "保存")) {
                var edited = item
                edited.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                do { try disk.save(edited); upsert(edited) } catch { issue = lang.explain(error) }
            }
            Button(lang("Cancel", "取消"), role: .cancel) {}
        }
        .alert(lang("Delete this project?", "删除此项目？"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { item in
            Button(lang("Delete project", "删除项目"), role: .destructive) {
                do { try disk.remove(item.id); projects.removeAll { $0.id == item.id } }
                catch { issue = lang.explain(error) }
            }
            Button(lang("Cancel", "取消"), role: .cancel) {}
        } message: { _ in
            Text(lang("The local copy and edits will be removed. The original in Photos or Files is unaffected.",
                      "将移除本机副本和调整记录，「照片」或「文件」中的原件不受影响。"))
        }
    }

    private func projectCard(_ item: PhotoProject) -> some View {
        let film = item.settings.grade.stock?.name ?? lang("Studio", "工作室")
        let caption = item.title.isEmpty ? film : item.title
        return VStack(spacing: 6) {
            Button { open { [disk] in try disk.open(item.id) } } label: {
                ProjectCover(disk: disk, item: item)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lang("Edit ", "编辑") + caption)
            .accessibilityIdentifier("project.open")
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption).font(.headline).lineLimit(1)
                    HStack(spacing: 5) {
                        if item.raw { Text(item.arw == true ? "ARW" : "RAW").bold().fixedSize() }
                        if item.alpha7CII == true { Text("α7C II").fixedSize() }
                        if !item.title.isEmpty && item.alpha7CII != true { Text(film).lineLimit(1) }
                        Text(item.modified, format: .dateTime.month().day().hour().minute()).lineLimit(1)
                    }.font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Menu {
                    Button { title = item.title; renaming = item } label: {
                        Label(lang("Rename", "重命名"), systemImage: "pencil")
                    }
                    Button(role: .destructive) { removing = item } label: {
                        Label(lang("Delete project", "删除项目"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }.foregroundStyle(.secondary).accessibilityLabel(lang("Project actions", "项目操作"))
            }
        }
    }

    #if targetEnvironment(simulator)
    private func smokeLibrary() async {
        do {
            smokeStage("empty project library")
            let uiTest = ProcessInfo.processInfo.arguments.contains("--interaction-test")
            if !uiTest {
                try await Task.sleep(nanoseconds: 600_000_000)
                try captureWorkspace("empty.png")
            }
            let data = try PhotoSource.encode(ContentView.fixture()!, type: .png)
            smokeStage("test project files")
            if !uiTest {
                try ProjectDisk.verify(data)
                smokeStage("synthetic RAW probe")
                try ProjectDisk.probeRAW()
                try await Task.detached(priority: .userInitiated) { try ProjectDisk.probeSony() }.value
            }
            smokeStage("insert fixture")
            let item = try disk.create(data)
            upsert(item.record)
            if uiTest { return }
            try await Task.sleep(nanoseconds: 1_000_000_000)
            try captureWorkspace("projects.png")
            showSettings = true
            try await Task.sleep(nanoseconds: 1_000_000_000)
            try captureWorkspace("settings.png")
            showSettings = false
            try await Task.sleep(nanoseconds: 650_000_000)
            smokeStage("load the editor")
            open { [disk] in try disk.open(item.id) }
        } catch { fatalError("Library test failed: \(error)") }
    }

    private func captureWorkspace(_ name: String) throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) else { throw ProjectError.corrupt }
        let shot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try shot.pngData()!.write(to: URL.temporaryDirectory.appendingPathComponent(name), options: .atomic)
    }
    #endif
}

private extension Error {
    var isCancelledFileAccess: Bool {
        (self as? CocoaError)?.code == .userCancelled || self is CancellationError
    }
}

private struct ProjectCover: View {
    let disk: ProjectDisk
    let item: PhotoProject
    @State private var frame: CGImage?
    @State private var failed = false

    var body: some View {
        Color(white: 0.11).aspectRatio(1.5, contentMode: .fit)
            .overlay {
                if let frame {
                    Image(decorative: frame, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                } else { ProgressView() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
            .task(id: item.settings) {
                let job = Task.detached(priority: .utility) { [disk,item] in try? disk.cover(item) }
                let image = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
                guard !Task.isCancelled else { return }
                frame = image
                failed = image == nil
            }
    }
}
