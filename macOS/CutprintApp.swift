import AppKit
import SwiftUI

@main
struct CutprintApp: App {
    @StateObject private var model = CutprintModel()

    var body: some Scene {
        Window("Cutprint", id: "main") {
            CutprintWindow(model: model)
                .onOpenURL { model.selectVideo($0) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Video…", action: model.pickVideo)
                    .keyboardShortcut("o")
                    .disabled(model.busy)
            }
        }
    }
}

private enum Ink {
    static let background = Color(red: 0.055, green: 0.059, blue: 0.066)
    static let panel = Color(red: 0.086, green: 0.091, blue: 0.103)
    static let inset = Color(red: 0.069, green: 0.074, blue: 0.084)
    static let line = Color.white.opacity(0.10)
    static let text = Color(red: 0.97, green: 0.96, blue: 0.94)
    static let secondary = Color(red: 0.66, green: 0.68, blue: 0.72)
    static let accent = Color(red: 1, green: 0.40, blue: 0.31)
    static let darkAccent = Color(red: 0.16, green: 0.035, blue: 0.022)
    static let success = Color(red: 0.49, green: 0.83, blue: 0.65)
}

struct CutprintWindow: View {
    @ObservedObject var model: CutprintModel

    var body: some View {
        VStack(spacing: 23) {
            header
            HStack(alignment: .top, spacing: 19) {
                ScrollView {
                    VStack(spacing: 16) {
                        videoCard
                        guideCard
                    }
                    .padding(1)
                }
                .scrollIndicators(.hidden)

                ScrollView {
                    controls
                        .padding(1)
                }
                .scrollIndicators(.hidden)
                .frame(width: 303)
            }
        }
        .padding(.horizontal, 25)
        .padding(.top, 42)
        .padding(.bottom, 17)
        .frame(minWidth: 850, minHeight: 620)
        .background(Ink.background)
        .foregroundStyle(Ink.text)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showGuide) {
            if let files = model.result {
                GuideSheet(files: files, model: model)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image(systemName: "film.stack")
                .font(.system(size: 20, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .frame(width: 47, height: 47)
                .foregroundStyle(Ink.darkAccent)
                .background(Ink.accent, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Cutprint")
                    .font(.system(size: 27, weight: .bold))
                Text("Video style analyzer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Ink.secondary)
            }
            Spacer()
            Label("Offline analysis", systemImage: "wifi.slash")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Ink.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Ink.panel, in: Capsule())
                .overlay(Capsule().strokeBorder(Ink.line))
                .help("Video processing runs inside a Docker container with its network disabled.")
        }
    }

    private var videoCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Reference video").font(.system(size: 16, weight: .semibold))
                Spacer()
                if model.video != nil {
                    Button("Remove", action: model.clearVideo)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Ink.secondary)
                        .disabled(model.busy)
                }
            }

            VStack(spacing: 10) {
                Image(systemName: model.video == nil ? "film" : "film.fill")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(Ink.accent)
                    .frame(width: 53, height: 53)
                    .background(Ink.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                if let file = model.video {
                    Text(file.lastPathComponent)
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .help(file.path)
                    Text(model.videoSize.map { "\(file.pathExtension.uppercased()) · \($0)" } ?? file.pathExtension.uppercased())
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.secondary)
                } else {
                    Text("Drop a video here")
                        .font(.system(size: 23, weight: .semibold))
                    Text("MP4, MOV, MKV, or WebM")
                        .font(.system(size: 12))
                        .foregroundStyle(Ink.secondary)
                }
                Button(action: model.pickVideo) {
                    Label(model.video == nil ? "Choose video" : "Replace video", systemImage: "folder")
                }
                .buttonStyle(ControlStyle())
                .disabled(model.busy)
                .padding(.top, 5)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 218)
            .background {
                RoundedRectangle(cornerRadius: 15)
                    .fill(model.dropHighlighted ? Ink.accent.opacity(0.085) : Ink.inset)
                DropGrid()
                    .clipShape(RoundedRectangle(cornerRadius: 15))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(
                        model.dropHighlighted ? Ink.accent : Ink.line,
                        style: StrokeStyle(lineWidth: 1, dash: model.video == nil ? [5, 5] : [])
                    )
                    .allowsHitTesting(false)
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard !model.busy, let video = urls.first else { return false }
                model.selectVideo(video)
                return true
            } isTargeted: { hovering in
                withAnimation(.easeOut(duration: 0.12)) { model.dropHighlighted = hovering && !model.busy }
            }
        }
        .padding(17)
        .panel()
    }

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Style guide").font(.system(size: 16, weight: .semibold))
                Spacer()
                if let result = model.result {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Ink.success)
                        .help(result.folder.path)
                }
            }

            if let result = model.result {
                let guide = result.guide
                HStack(spacing: 8) {
                    metric("Cut count", String(guide.pacing.detectedCuts))
                    metric("Typical shot", "\(guide.pacing.medianShotSeconds.formatted(.number.precision(.fractionLength(0...2))))s")
                    metric("Framing", guide.framing.shotSizeEstimate?.capitalized ?? "No face found")
                }
                HStack(spacing: 9) {
                    Text("Palette")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Ink.secondary)
                    ForEach(Array(guide.color.palette.enumerated()), id: \.offset) { _, sample in
                        if let color = Color(swatch: sample.hex) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(color)
                                .frame(width: 23, height: 19)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))
                                .accessibilityLabel("\(sample.hex), \(sample.sharePercent.formatted()) percent")
                                .help("\(sample.hex) · \(sample.sharePercent.formatted())%")
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button(action: model.viewGuide) {
                        Label("View guide", systemImage: "doc.text")
                    }
                    .buttonStyle(ControlStyle())
                    Button(action: model.revealGuide) {
                        Label("Show files", systemImage: "folder")
                    }
                    .buttonStyle(ControlStyle())
                }
            } else {
                Text("Your guide will appear here when analysis finishes.")
                    .font(.system(size: 13))
                    .foregroundStyle(Ink.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { guideTopics }
                    VStack(alignment: .leading, spacing: 6) { guideTopics }
                }
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private var guideTopics: some View {
        ForEach(["Cuts", "Captions", "Framing", "Color", "Motion"], id: \.self) { topic in
            Text(topic)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Ink.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Ink.inset, in: Capsule())
                .overlay(Capsule().strokeBorder(Ink.line))
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Ink.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.inset, in: RoundedRectangle(cornerRadius: 8))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Analysis").font(.system(size: 16, weight: .semibold))
            VStack(alignment: .leading, spacing: 7) {
                Text("Analyze up to").foregroundStyle(Ink.secondary)
                Picker("Analyze up to", selection: $model.seconds) {
                    ForEach([15, 30, 45, 60], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.busy)

            VStack(alignment: .leading, spacing: 7) {
                Toggle("Read captions", isOn: $model.readCaptions)
                Text("Caption language").foregroundStyle(Ink.secondary)
                Picker("Caption language", selection: $model.language) {
                    ForEach(CaptionLanguage.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(!model.readCaptions)
            }
            .disabled(model.busy)

            Rectangle().fill(Ink.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 7) {
                Text("Save guides to").foregroundStyle(Ink.secondary)
                Button(action: model.pickDestination) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                        Text(model.destination.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 5)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8))
                            .foregroundStyle(Ink.secondary)
                    }
                }
                .buttonStyle(ControlStyle())
                .accessibilityLabel("Save guides to \(model.destination.lastPathComponent)")
                .help(model.destination.path)
                .disabled(model.busy)
            }

            VStack(spacing: 9) {
                Button(action: model.analyze) {
                    HStack(spacing: 8) {
                        if model.busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 10, weight: .semibold))
                        }
                        Text(model.analyzeLabel)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ControlStyle(primary: true))
                .disabled(model.video == nil || model.busy)

                if model.busy {
                    Button("Stop", action: model.stop)
                        .buttonStyle(ControlStyle())
                }
            }
            statusLine
        }
        .font(.system(size: 12))
        .padding(17)
        .panel()
    }

    @ViewBuilder private var statusLine: some View {
        switch model.status {
        case .idle, .stopping:
            EmptyView()
        case .building:
            Text("Preparing the Docker image. The first build downloads dependencies.")
                .foregroundStyle(Ink.secondary)
        case .analyzing:
            Text("Measuring cuts, captions, framing, color, and motion.")
                .foregroundStyle(Ink.secondary)
        case .ready where model.result == nil:
            Text("Analysis image ready. You can analyze your video now.")
                .foregroundStyle(Ink.success)
        case .ready:
            Label("Analysis complete", systemImage: "checkmark.circle")
                .foregroundStyle(Ink.success)
        case .stopped:
            Text("Analysis stopped.").foregroundStyle(Ink.secondary)
        case .issue(let problem):
            VStack(alignment: .leading, spacing: 8) {
                Label(problem.message, systemImage: "exclamationmark.circle")
                    .foregroundStyle(Ink.accent)
                    .fixedSize(horizontal: false, vertical: true)
                if problem.action == .docker {
                    Button("Open Docker", action: model.openDocker).buttonStyle(ControlStyle())
                } else if problem.action == .build {
                    Button("Build analysis image", action: model.buildImage).buttonStyle(ControlStyle())
                }
                if let details = problem.details {
                    DisclosureGroup("Details") {
                        Text(details)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Ink.secondary)
                            .textSelection(.enabled)
                            .lineLimit(12)
                    }
                }
            }
        }
    }
}

private struct DropGrid: View {
    var body: some View {
        Canvas { context, size in
            let step = 21.0
            var dots = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                for y in stride(from: step / 2, to: size.height, by: step) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            context.fill(dots, with: .color(.white.opacity(0.085)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct GuideSheet: View {
    let files: GuideFiles
    @ObservedObject var model: CutprintModel
    @Environment(\.dismiss) private var dismiss

    private var markdown: String {
        (try? String(contentsOf: files.markdown, encoding: .utf8)) ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Style guide").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button(model.guideCopied ? "Copied" : "Copy guide") {
                    model.copyGuide(markdown)
                }
                .buttonStyle(ControlStyle())
                .disabled(markdown.isEmpty)
                Button("Done") { dismiss() }
                    .buttonStyle(ControlStyle(primary: true))
            }
            .padding(20)
            Divider().overlay(Ink.line)

            ScrollView {
                if markdown.isEmpty {
                    Text("Cutprint could not read the saved guide.")
                        .foregroundStyle(Ink.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(22)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                            if line.hasPrefix("## ") {
                                Text(line.dropFirst(3)).font(.headline).padding(.top, 7)
                            } else if !line.hasPrefix("# "), !line.isEmpty {
                                Text(attributed(line))
                                    .font(.system(size: 13))
                                    .foregroundStyle(Ink.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
                }
            }
        }
        .frame(width: 620, height: 535)
        .foregroundStyle(Ink.text)
        .background(Ink.panel)
    }

    private func attributed(_ line: String) -> AttributedString {
        let text = line.replacingOccurrences(of: #"^(\s*)- "#, with: "$1• ", options: .regularExpression)
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

private struct ControlStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: primary ? 13 : 12, weight: .semibold))
            .foregroundStyle(primary && enabled ? Ink.darkAccent : enabled ? Ink.text : Ink.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, primary ? 12 : 8)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(primary && enabled ? Ink.accent : Ink.line)
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(primary ? .clear : Ink.line))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private extension View {
    func panel() -> some View {
        background(Ink.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Ink.line).allowsHitTesting(false))
    }
}

private extension Color {
    init?(swatch: String) {
        guard swatch.count == 7, swatch.hasPrefix("#"),
              let value = UInt32(swatch.dropFirst(), radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255
        )
    }
}
