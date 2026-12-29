import Foundation
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

struct PhotoProject: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    let width: Int
    let height: Int
    let raw: Bool
    var arw: Bool? = nil
    var alpha7CII: Bool? = nil
    var modified: Date
    var settings: Settings
}

struct OpenProject: Identifiable {
    let record: PhotoProject
    var id: UUID { record.id }
    let original: PhotoSource
    let frame: CGImage
    let draft: CGImage

    init(record: PhotoProject, original: PhotoSource, frame: CGImage) throws {
        self.record = record
        self.original = original
        self.frame = frame
        self.draft = try PhotoSource.reduced(frame, edge: 512)
    }
}

enum ProjectError: Error { case corrupt, save }

// An immutable original, a small ungraded thumbnail, and one replaceable
// JSON file. Import publishes a complete directory in a single rename.
struct ProjectDisk: Sendable {
    let root: URL
    static let local = ProjectDisk(root: URL.applicationSupportDirectory.appending(path: "Projects", directoryHint: .isDirectory))
    private var manager: FileManager { .default }

    func prepare() throws {
        var directory = root
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }

    func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    func read(_ id: UUID) throws -> PhotoProject {
        let data = try Data(contentsOf: folder(id).appendingPathComponent("project.json"))
        let item = try JSONDecoder().decode(PhotoProject.self, from: data)
        guard item.id == id, item.width > 0, item.height > 0, item.settings.valid,
              manager.fileExists(atPath: folder(id).appendingPathComponent("original").path)
        else { throw ProjectError.corrupt }
        return item
    }

    func list() throws -> ([PhotoProject], Int) {
        try prepare()
        let dirs = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var projects: [PhotoProject] = []
        var unavailable = 0
        for dir in dirs {
            guard let id = UUID(uuidString: dir.lastPathComponent) else { continue }
            do { projects.append(try read(id)) } catch { unavailable += 1 }
        }
        return (projects.sorted { $0.modified > $1.modified }, unavailable)
    }

    func create(_ input: Data, name: String? = nil, raw: Bool = false, arw: Bool = false) throws -> OpenProject {
        let source = try PhotoSource(input, rawHint: raw, arwHint: arw)
        let frame = try source.decode(preview: true)
        try Task.checkCancellation()
        let thumbnail = try PhotoSource.reduced(frame, edge: 420)
        let thumb = try PhotoSource.encode(thumbnail, type: .jpeg)
        let id = UUID()
        let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let record = PhotoProject(id: id, title: String(clean.prefix(80)), width: source.width,
                                  height: source.height, raw: source.isRAW, arw: source.isARW,
                                  alpha7CII: source.alpha7CII, modified: Date(), settings: .initial)
        let result = try OpenProject(record: record, original: source, frame: frame)
        try prepare()
        let stage = root.appending(path: ".\(id.uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        do {
            try input.write(to: stage.appendingPathComponent("original"), options: .completeFileProtectionUntilFirstUserAuthentication)
            try thumb.write(to: stage.appendingPathComponent("thumb.jpg"), options: .completeFileProtectionUntilFirstUserAuthentication)
            try write(record, to: stage)
            try Task.checkCancellation()
            try manager.moveItem(at: stage, to: folder(id))
        } catch {
            try? manager.removeItem(at: stage)
            throw error
        }
        return result
    }

    private func write(_ project: PhotoProject, to directory: URL) throws {
        guard project.settings.valid else { throw ProjectError.save }
        try JSONEncoder().encode(project).write(to: directory.appendingPathComponent("project.json"),
                                               options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func save(_ project: PhotoProject) throws { try write(project, to: folder(project.id)) }

    func remove(_ id: UUID) throws { try manager.removeItem(at: folder(id)) }

    func open(_ id: UUID) throws -> OpenProject {
        var record = try read(id)
        let bytes = try Data(contentsOf: folder(id).appendingPathComponent("original"), options: .mappedIfSafe)
        let source = try PhotoSource(bytes, rawHint: record.raw, arwHint: record.arw == true)
        let frame = try source.decode(preview: true)
        // Repair the missing camera badge on a previously imported Build 16
        // ARW without changing its timestamp, recipe or original file.
        if record.raw && source.isARW && source.alpha7CII && record.alpha7CII != true {
            record.arw = true
            record.alpha7CII = true
            try? save(record)
        }
        return try OpenProject(record: record, original: source, frame: frame)
    }

    func cover(_ record: PhotoProject) throws -> CGImage {
        let data = try Data(contentsOf: folder(record.id).appendingPathComponent("thumb.jpg"))
        let cover = try PhotoSource(data).decode(preview: true)
        return record.settings.render(cover) ?? cover
    }

    func importFile(_ url: URL) throws -> OpenProject {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let suffix = url.pathExtension.lowercased()
        let raw = UTType(filenameExtension: suffix)?.conforms(to: .rawImage) == true ||
            ["dng","arw","cr2","cr3","orf","nef","raf","rw2","pef","nrw","srw","iiq"].contains(suffix)
        // Finish reading within the security scope and retain our own copy.
        let bytes = try Data(contentsOf: url)
        return try create(bytes, name: url.deletingPathExtension().lastPathComponent, raw: raw, arw: suffix == "arw")
    }
}

#if targetEnvironment(simulator)
extension ProjectDisk {
    // Executed only by the explicit smoke-test launch. Never touch a normal library.
    static func probeRAW() throws {
        let tmp = URL.temporaryDirectory
        let probe = tmp.appendingPathComponent("synthetic.dng")
        let report = tmp.appendingPathComponent("raw-check.txt")
        let samples = try Data(contentsOf: probe)
        precondition(samples.count > 640 * 480 * 2)
        do {
            _ = try PhotoSource(samples, rawHint: true, arwHint: true)
            fatalError("DNG was accepted as an ARW")
        } catch PhotoError.raw {}
        do {
            _ = try PhotoSource(Data([1,2,3]), rawHint: true)
            fatalError("Truncated camera file was accepted")
        } catch PhotoError.raw {}
        let disk = ProjectDisk(root: tmp.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        do {
            let item = try disk.importFile(probe)
            let photo = try disk.open(item.id)
            precondition(photo.original.isRAW && photo.original.data == samples)
            let frame = photo.frame
            guard frame.width >= 512 && frame.height >= 384 else { throw PhotoError.size }
            let png = try photo.original.export(shift: 0, ev: 0, type: .png, grade: Settings.initial.grade)
            let image = try PhotoSource(png).decode(preview: false)
            precondition(image.width == photo.record.width && image.height == photo.record.height)
            let data = try PhotoSource.reduced(frame, edge: 64)
            let bytes = data.dataProvider!.data! as Data
            let middle = data.height / 2 * data.bytesPerRow
            let delta = (0..<4).map { channel in
                abs(Int(bytes[middle + 32 + channel]) - Int(bytes[middle + 224 + channel]))
            }
            precondition((delta.max() ?? 0) > 16)
            try "Synthetic RGGB DNG decoded and reopened. SDR ramp and full-size PNG verified at \(image.width)x\(image.height).\n".write(to: report, atomically: true, encoding: .utf8)
        } catch PhotoError.raw {
            // Apple does not enable all RAW camera decoders in every simulator runtime.
            let projects = try disk.list()
            guard projects.0.isEmpty else { throw PhotoError.raw }
            try "Synthetic DNG not supported in this runtime. Decoder rejection and clean rollback verified. Camera RAW is unverified.\n".write(to: report, atomically: true, encoding: .utf8)
        }
    }

    static func probeSony() throws {
        let tmp = URL.temporaryDirectory
        var lines = [String]()
        for number in [9001,9002,6868,6865,6867] {
            let example = tmp.appendingPathComponent("sony-\(number).ARW")
            guard FileManager.default.fileExists(atPath: example.path) else { continue }
            defer { try? FileManager.default.removeItem(at: example) }
            smokeStage("ILCE-7CM2 ARW \(number)")
            let report = try autoreleasepool { () throws -> String in
                let disk = ProjectDisk(root: tmp.appending(path: UUID().uuidString, directoryHint: .isDirectory))
                defer { try? FileManager.default.removeItem(at: disk.root) }
                let opened: OpenProject
                do { opened = try disk.importFile(example) }
                catch PhotoError.raw {
                    let remaining = try disk.list()
                    precondition(remaining.0.isEmpty && remaining.1 == 0)
                    return "ILCE-7CM2 \(number) system decoder rejected the public ARW. Import rolled back."
                }
                let record = opened.record
                let original = opened.original
                smokeStage("ILCE-7CM2 \(number) raw=\(record.raw) arw=\(record.arw == true) camera=\(record.alpha7CII == true) size=\(original.width)x\(original.height)")
                guard record.raw, record.arw == true, record.alpha7CII == true,
                      original.data.count > 17_000_000, max(original.width,original.height) >= 4600,
                      max(opened.frame.width,opened.frame.height) <= 2056 else { throw ProjectError.corrupt }
                if number == 9001 || number == 9002 {
                    precondition(original.width >= 7000 && original.height >= 4600)
                    precondition(opened.frame.width >= 2000 && opened.frame.height >= 1300)
                }
                var legacy = record
                legacy.alpha7CII = false
                try disk.save(legacy)
                let replay = try disk.open(record.id)
                let repaired = try disk.read(record.id)
                precondition(repaired == record)
                precondition(replay.record == record && replay.original.data == original.data)
                let input = replay.draft
                let changed = Settings.initial.render(input)!
                let pixels = changed.dataProvider!.data! as Data
                precondition(Set(pixels.prefix(256 * 1024)).count > 16 && pixels != (input.dataProvider!.data! as Data))
                smokeStage("ILCE-7CM2 \(number) full-size export")
                let exported = try replay.original.export(shift: 0, ev: 0, type: .jpeg, grade: Settings.initial.grade)
                let checked = try PhotoSource(exported)
                precondition(checked.width == original.width && checked.height == original.height && !checked.isRAW)
                let result = try checked.decode(preview: true)
                let sample = try PhotoSource.reduced(result, edge: 128)
                precondition(Set(sample.dataProvider!.data! as Data).count > 16)
                return "ILCE-7CM2 \(number) ARW \(original.width)x\(original.height) preview \(opened.frame.width)x\(opened.frame.height), reopen, film, full JPEG verified."
            }
            lines.append(report)
        }
        if lines.isEmpty { lines.append("No public Sony fixtures supplied. ARW camera checks not run.") }
        try (lines.joined(separator: "\n") + "\n").write(to: tmp.appendingPathComponent("sony-check.txt"), atomically: true, encoding: .utf8)
    }

    static func verify(_ data: Data) throws {
        let disk = ProjectDisk(root: URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        defer { try? FileManager.default.removeItem(at: disk.root) }
        let empty = try disk.list()
        precondition(empty.0.isEmpty && empty.1 == 0)
        do {
            _ = try disk.create(Data([1,2,3]))
            fatalError("Bad photo accepted")
        } catch PhotoError.decode {}
        // Renaming a processed photograph must not pass as camera data.
        let rendered = try PhotoSource(data).decode(preview: true)
        let disguised = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ARW")
        defer { try? FileManager.default.removeItem(at: disguised) }
        try PhotoSource.encode(rendered, type: .jpeg).write(to: disguised)
        do {
            _ = try disk.importFile(disguised)
            fatalError("JPEG was accepted as an ARW")
        } catch PhotoError.raw {}
        let afterFailure = try disk.list()
        precondition(afterFailure.0.isEmpty && afterFailure.1 == 0)
        let imported = try disk.create(data)
        var first = imported.record
        let second = try disk.create(data).record
        first.settings.ev = 0.6
        first.settings.grade.stock = .ektar
        first.title = "试印"
        try disk.save(first)
        let reopened = try disk.open(first.id)
        precondition(reopened.original.data == data && reopened.record == first)
        precondition(reopened.draft.width <= 512 && reopened.frame.width == 768)
        let thumb = try disk.cover(first)
        precondition(thumb.width == 420)
        let untouched = try disk.read(second.id)
        precondition(untouched.settings == .initial)
        try Data([0]).write(to: disk.folder(second.id).appendingPathComponent("project.json"))
        let partial = try disk.list()
        precondition(partial.0 == [first] && partial.1 == 1)
        try disk.remove(second.id)
        try disk.remove(first.id)
        let final = try disk.list()
        precondition(final.0.isEmpty && final.1 == 0)
    }
}
#endif
