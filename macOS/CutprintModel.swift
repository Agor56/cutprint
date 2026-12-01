import AppKit
import Darwin
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum CaptionLanguage: String, CaseIterable, Identifiable {
    case english = "eng", spanish = "spa", hebrew = "heb", russian = "rus"

    var id: Self { self }
    var title: String {
        switch self {
        case .english: "English"
        case .spanish: "Spanish"
        case .hebrew: "Hebrew"
        case .russian: "Russian"
        }
    }
}

struct Guide: Decodable {
    struct Pacing: Decodable {
        let detectedCuts: Int
        let medianShotSeconds: Double
    }

    struct Framing: Decodable {
        let shotSizeEstimate: String?
    }

    struct ColorProfile: Decodable {
        struct Sample: Decodable {
            let hex: String
            let sharePercent: Double
        }

        let palette: [Sample]
    }

    let pacing: Pacing
    let framing: Framing
    let color: ColorProfile

    static func read(from url: URL) throws -> Guide {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Guide.self, from: Data(contentsOf: url))
    }
}

struct GuideFiles {
    let folder: URL
    let guide: Guide

    var markdown: URL { folder.appendingPathComponent("style-guide.md") }
    var json: URL { folder.appendingPathComponent("style-guide.json") }
}

struct RunIssue {
    enum Action {
        case docker, build
    }

    let message: String
    var action: Action?
    var details: String?
}

enum RunStatus {
    case idle, building, analyzing, stopping, ready, stopped
    case issue(RunIssue)
}

@MainActor
final class CutprintModel: ObservableObject {
    private static let extensions = ["mp4", "mov", "mkv", "webm"]
    private let root = Bundle.main.bundleURL.deletingLastPathComponent()

    @Published private(set) var video: URL?
    @Published private(set) var destination: URL
    @Published private(set) var status: RunStatus = .idle
    @Published private(set) var result: GuideFiles?
    @Published var seconds = 60
    @Published var readCaptions = true
    @Published var language: CaptionLanguage = .english
    @Published var showGuide = false
    @Published var dropHighlighted = false
    @Published private(set) var guideCopied = false

    private var running: Process?
    private var stopped = false

    init() {
        if let saved = UserDefaults.standard.string(forKey: "guideDestination") {
            destination = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            destination = root.appendingPathComponent("Guides", isDirectory: true)
        }
    }

    var busy: Bool { running != nil }

    var analyzeLabel: String {
        switch status {
        case .building: "Building image…"
        case .analyzing: "Analyzing…"
        case .stopping: "Stopping…"
        default: "Analyze video"
        }
    }

    var videoSize: String? {
        guard let video, let size = try? video.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    func pickVideo() {
        guard !busy else { return }
        let dialog = NSOpenPanel()
        dialog.title = "Choose a reference video"
        dialog.prompt = "Choose Video"
        dialog.allowsMultipleSelection = false
        dialog.allowedContentTypes = Self.extensions.compactMap { UTType(filenameExtension: $0) }
        if dialog.runModal() == .OK, let url = dialog.url {
            selectVideo(url)
        }
    }

    func selectVideo(_ url: URL) {
        guard !busy else { return }
        let accepted = url.standardizedFileURL.resolvingSymlinksInPath()
        guard accepted.isFileURL,
              Self.extensions.contains(accepted.pathExtension.lowercased()),
              (try? accepted.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            status = .issue(RunIssue(message: "Choose an MP4, MOV, MKV, or WebM file."))
            return
        }
        video = accepted
        result = nil
        status = .idle
    }

    func clearVideo() {
        guard !busy else { return }
        video = nil
        result = nil
        status = .idle
    }

    func pickDestination() {
        guard !busy else { return }
        let dialog = NSOpenPanel()
        dialog.title = "Choose where to save your guides"
        dialog.prompt = "Choose Folder"
        dialog.canChooseFiles = false
        dialog.canChooseDirectories = true
        dialog.canCreateDirectories = true
        dialog.directoryURL = destination.deletingLastPathComponent()
        if dialog.runModal() == .OK, let url = dialog.url {
            destination = url.standardizedFileURL
            UserDefaults.standard.set(destination.path, forKey: "guideDestination")
        }
    }

    func analyze() {
        guard let video, !busy else { return }
        result = nil
        do {
            let folder = try makeGuideFolder(for: video)
            let ocrLanguage = readCaptions ? language.rawValue : "off"
            launch(
                [video.path, folder.path, "--seconds", String(seconds), "--ocr-lang", ocrLanguage],
                job: .analysis(folder)
            )
        } catch {
            status = .issue(RunIssue(message: "Cutprint could not create a guide folder.", details: error.localizedDescription))
        }
    }

    func stop() {
        guard let running, running.isRunning, !stopped else { return }
        stopped = true
        status = .stopping
        running.terminate()
    }

    func buildImage() {
        guard !busy else { return }
        launch(["--build"], job: .build)
    }

    func openDocker() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.docker.docker") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
        } else {
            status = .issue(RunIssue(message: "Docker Desktop could not be found in Applications."))
        }
    }

    func revealGuide() {
        guard let result else { return }
        NSWorkspace.shared.activateFileViewerSelecting([result.markdown, result.json])
    }

    func viewGuide() {
        guideCopied = false
        showGuide = true
    }

    func copyGuide(_ markdown: String) {
        guard !markdown.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guideCopied = pasteboard.setString(markdown, forType: .string)
    }

    private enum Job: Sendable {
        case analysis(URL), build

        var folder: URL? {
            if case .analysis(let folder) = self { return folder }
            return nil
        }
    }

    private func makeGuideFolder(for file: URL) throws -> URL {
        let suffix = UUID().uuidString.prefix(8).lowercased()
        let stem = file.deletingPathExtension().lastPathComponent
        let parts = stem.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let slug = String(parts.joined(separator: "-").prefix(32))
        let folder = destination.appendingPathComponent(
            "\(slug.isEmpty ? "video" : slug)-\(suffix)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func launch(_ arguments: [String], job: Job) {
        let launcher = root.appendingPathComponent("cutprint")
        guard FileManager.default.isExecutableFile(atPath: launcher.path) else {
            discardEmptyFolder(job.folder)
            status = .issue(RunIssue(message: "Keep Cutprint.app in the Cutprint folder with its launcher."))
            return
        }
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [launcher.path] + arguments
        process.currentDirectoryURL = root
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        var environment = ProcessInfo.processInfo.environment
        let homeDocker = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".docker/bin").path
        environment["PATH"] = [
            "/usr/local/bin", "/opt/homebrew/bin", "/Applications/Docker.app/Contents/Resources/bin",
            homeDocker, environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin",
        ].joined(separator: ":")
        process.environment = environment
        stopped = false

        do {
            try process.run()
        } catch {
            discardEmptyFolder(job.folder)
            status = .issue(RunIssue(message: "Cutprint could not start.", details: error.localizedDescription))
            return
        }

        running = process
        status = job.folder == nil ? .building : .analyzing
        let reader = pipe.fileHandleForReading
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                var tail = Data()
                while let chunk = try? reader.read(upToCount: 4096), !chunk.isEmpty {
                    tail.append(chunk)
                    if tail.count > 16_384 { tail.removeFirst(tail.count - 16_384) }
                }
                process.waitUntilExit()
                return (process.terminationStatus, String(decoding: tail, as: UTF8.self))
            }.value
            finish(job, exitCode: outcome.0, log: outcome.1)
        }
    }

    private func finish(_ job: Job, exitCode: Int32, log: String) {
        running = nil
        if stopped {
            discardEmptyFolder(job.folder)
            status = .stopped
            return
        }
        guard exitCode == 0 else {
            discardEmptyFolder(job.folder)
            status = .issue(issue(for: log))
            return
        }
        guard let folder = job.folder else {
            status = .ready
            return
        }
        do {
            let json = folder.appendingPathComponent("style-guide.json")
            result = GuideFiles(folder: folder, guide: try Guide.read(from: json))
            status = .ready
        } catch {
            status = .issue(RunIssue(message: "The guide was saved, but its preview could not load.", details: folder.path))
        }
    }

    private func issue(for log: String) -> RunIssue {
        let lower = log.lowercased()
        if lower.contains("needs docker") || lower.contains("docker daemon") ||
           lower.contains("docker.sock") || lower.contains("error during connect") {
            return RunIssue(message: "Start Docker Desktop and retry once it’s running.", action: .docker)
        }
        if lower.contains("no such image") || lower.contains("no such object") ||
           lower.contains("run ./cutprint --build") {
            return RunIssue(message: "Cutprint needs its analysis image before the first run.", action: .build)
        }
        if let message = log.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("Cutprint could not finish.") }) {
            return RunIssue(message: String(message.dropFirst("Cutprint could not finish. ".count)))
        }
        let detail = log.trimmingCharacters(in: .whitespacesAndNewlines)
        return RunIssue(message: "Cutprint couldn’t complete this run.", details: detail.isEmpty ? nil : detail)
    }

    private func discardEmptyFolder(_ path: URL?) {
        guard let path else { return }
        path.withUnsafeFileSystemRepresentation { name in
            if let name { _ = rmdir(name) }
        }
    }
}
