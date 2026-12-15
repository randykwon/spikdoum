import Foundation
import AppKit
import UniformTypeIdentifiers

struct ImportedPPTSlide: Equatable, Sendable {
    var number: Int
    var title: String
    var bullets: [String]
    var speakerNotes: [String]
    var hasExplicitTitle: Bool = false
}

enum PPTXSlideImporter {
    enum ImportError: LocalizedError {
        case invalidArchive(String)
        case noSlidesFound

        var errorDescription: String? {
            switch self {
            case .invalidArchive(let detail): return "PPTX 파일을 읽지 못했습니다: \(detail)"
            case .noSlidesFound: return "PPTX 파일에서 슬라이드를 찾지 못했습니다."
            }
        }
    }

    @MainActor
    static func pickPPTXFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "PowerPoint(.pptx) 발표 파일 불러오기"
        panel.prompt = "불러오기"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let pptxType = UTType(filenameExtension: "pptx") {
            panel.allowedContentTypes = [pptxType]
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func importPPTX(from url: URL) throws -> [ImportedPPTSlide] {
        let entries = try listZipEntries(at: url)
        let entrySet = Set(entries)

        let presentationXML = entrySet.contains("ppt/presentation.xml")
            ? (try? readZipEntry("ppt/presentation.xml", from: url))
            : nil
        let presentationRelsXML = entrySet.contains("ppt/_rels/presentation.xml.rels")
            ? (try? readZipEntry("ppt/_rels/presentation.xml.rels", from: url))
            : nil

        let orderedSlidePaths = orderedSlideEntries(
            from: entries,
            presentationXML: presentationXML,
            presentationRelsXML: presentationRelsXML
        )
        guard !orderedSlidePaths.isEmpty else { throw ImportError.noSlidesFound }

        var imported: [ImportedPPTSlide] = []
        for (idx, slideEntry) in orderedSlidePaths.enumerated() {
            let displayNumber = idx + 1
            let slideData = try readZipEntry(slideEntry, from: url)
            let extracted = parseSlideTitleAndBullets(slideData, slideNumber: displayNumber)

            let title = extracted.title ?? "슬라이드 \(displayNumber)"
            let bullets = extracted.bullets

            let slideFilename = URL(fileURLWithPath: slideEntry).lastPathComponent
            let relsEntry = "ppt/slides/_rels/\(slideFilename).rels"
            var notes: [String] = []
            var resolvedNoteEntry: String? = nil
            if entrySet.contains(relsEntry), let relsData = try? readZipEntry(relsEntry, from: url) {
                resolvedNoteEntry = parseNotesTarget(fromRels: relsData)
            }
            if resolvedNoteEntry == nil {
                let rawPartNum = slideFilename
                    .replacingOccurrences(of: "slide", with: "")
                    .replacingOccurrences(of: ".xml", with: "")
                let fallback = "ppt/notesSlides/notesSlide\(rawPartNum).xml"
                if entrySet.contains(fallback) { resolvedNoteEntry = fallback }
            }
            if let noteEntry = resolvedNoteEntry, let noteData = try? readZipEntry(noteEntry, from: url) {
                notes = parseDrawingMLParagraphs(noteData)
                    .filter { !isStandaloneSlideNumber($0, slideNumber: displayNumber) }
            }

            imported.append(ImportedPPTSlide(
                number: displayNumber,
                title: String(title.prefix(80)),
                bullets: bullets,
                speakerNotes: notes,
                hasExplicitTitle: extracted.hasExplicitTitle
            ))
        }
        return imported
    }

    /// Resolves the true PowerPoint slide order from `ppt/presentation.xml` (`<p:sldIdLst>`)
    /// and `ppt/_rels/presentation.xml.rels`, because internal `slideN.xml` filenames do not
    /// reflect display order after slides are moved, inserted, or deleted.
    static func orderedSlideEntries(
        from entries: [String],
        presentationXML: Data?,
        presentationRelsXML: Data?
    ) -> [String] {
        let entrySet = Set(entries)

        if let presData = presentationXML, let relsData = presentationRelsXML {
            let relMap = parsePresentationRelationships(relsData)
            let relIDs = parsePresentationSlideRelIDs(presData)
            var resolved: [String] = []
            var seen = Set<String>()
            for rid in relIDs {
                if let path = relMap[rid], entrySet.contains(path), !seen.contains(path) {
                    resolved.append(path)
                    seen.insert(path)
                }
            }
            if !resolved.isEmpty {
                return resolved
            }
        }

        // Fallback to numeric `ppt/slides/slideN.xml` ordering if presentation.xml is unavailable.
        let numbered: [(Int, String)] = entries.compactMap { entry in
            guard entry.hasPrefix("ppt/slides/slide"), entry.hasSuffix(".xml") else { return nil }
            let middle = entry.dropFirst("ppt/slides/slide".count).dropLast(".xml".count)
            guard let num = Int(middle) else { return nil }
            return (num, entry)
        }.sorted { $0.0 < $1.0 }
        return numbered.map(\.1)
    }

    static func parsePresentationRelationships(_ xmlData: Data) -> [String: String] {
        final class PresRelsDelegate: NSObject, XMLParserDelegate {
            var map: [String: String] = [:]
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                guard local == "Relationship",
                      let id = attributeDict["Id"],
                      let rawTarget = attributeDict["Target"] else { return }
                let trimmed = rawTarget.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let normalized: String
                if trimmed.hasPrefix("ppt/") {
                    normalized = trimmed
                } else if trimmed.hasPrefix("../") {
                    normalized = "ppt/" + trimmed.dropFirst(3)
                } else {
                    normalized = "ppt/\(trimmed)"
                }
                map[id] = normalized
            }
        }
        let delegate = PresRelsDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.map
    }

    static func parsePresentationSlideRelIDs(_ xmlData: Data) -> [String] {
        final class SlideListDelegate: NSObject, XMLParserDelegate {
            var relIDs: [String] = []
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                guard local == "sldId" else { return }
                if let rid = attributeDict["r:id"] ?? attributeDict.first(where: { $0.key.hasSuffix(":id") })?.value,
                   !rid.isEmpty {
                    relIDs.append(rid)
                }
            }
        }
        let delegate = SlideListDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.relIDs
    }

    /// Structurally parses OOXML `<p:sp>` shapes to extract the actual slide title
    /// (prioritizing `<p:ph type="title"/>` / `ctrTitle`, then largest-font heading shape,
    /// while ignoring slide numbers, footers, dates, and tiny labels) and remaining bullets.
    static func parseSlideTitleAndBullets(
        _ xmlData: Data,
        slideNumber: Int
    ) -> (title: String?, bullets: [String], hasExplicitTitle: Bool) {
        struct ParsedShape {
            var placeholderType: String? = nil
            var maxFontSize: Int = 0
            var yOffset: Int64 = Int64.max
            var paragraphs: [String] = []
        }

        final class ShapeXMLDelegate: NSObject, XMLParserDelegate {
            var shapes: [ParsedShape] = []
            private var currentShape: ParsedShape? = nil
            private var currentParagraph = ""
            private var insideParagraph = false
            private var insideTextRun = false
            private var insideTransform = false

            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                if local == "sp" {
                    currentShape = ParsedShape()
                } else if local == "ph", currentShape != nil {
                    // OOXML omits `type` on some title/body placeholders; capture explicit type when present.
                    if let phType = attributeDict["type"] {
                        currentShape?.placeholderType = phType.lowercased()
                    } else if attributeDict["idx"] == nil {
                        // A `<p:ph/>` with neither `type` nor `idx` in PowerPoint is the primary title placeholder.
                        currentShape?.placeholderType = "title"
                    }
                } else if local == "xfrm", currentShape != nil {
                    insideTransform = true
                } else if local == "off", insideTransform, currentShape != nil {
                    if let yStr = attributeDict["y"], let y = Int64(yStr) {
                        let prev = currentShape?.yOffset ?? Int64.max
                        currentShape?.yOffset = min(prev, y)
                    }
                } else if (local == "rPr" || local == "defRPr" || local == "endParaRPr"), currentShape != nil {
                    if let szStr = attributeDict["sz"], let sz = Int(szStr) {
                        let prev = currentShape?.maxFontSize ?? 0
                        currentShape?.maxFontSize = max(prev, sz)
                    }
                } else if local == "p" {
                    insideParagraph = true
                    currentParagraph = ""
                } else if local == "t" && insideParagraph {
                    insideTextRun = true
                } else if local == "br" && insideParagraph {
                    currentParagraph += " "
                }
            }

            func parser(_ parser: XMLParser, foundCharacters string: String) {
                if insideTextRun {
                    currentParagraph += string
                }
            }

            func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                if local == "t" {
                    insideTextRun = false
                } else if local == "p" {
                    let cleaned = currentParagraph
                        .components(separatedBy: .whitespacesAndNewlines)
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    if !cleaned.isEmpty {
                        if currentShape != nil {
                            currentShape?.paragraphs.append(cleaned)
                        } else {
                            // Fallback for text outside `<p:sp>` (e.g., table cells `<a:tc>`).
                            var loose = ParsedShape()
                            loose.paragraphs = [cleaned]
                            shapes.append(loose)
                        }
                    }
                    insideParagraph = false
                    currentParagraph = ""
                } else if local == "xfrm" {
                    insideTransform = false
                } else if local == "sp" {
                    if let finished = currentShape, !finished.paragraphs.isEmpty {
                        shapes.append(finished)
                    }
                    currentShape = nil
                }
            }
        }

        let delegate = ShapeXMLDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()

        let ignoredTypes: Set<String> = ["sldnum", "ftr", "dt", "hdr"]
        let titleTypes: Set<String> = ["title", "ctrtitle"]

        let usableShapes = delegate.shapes.compactMap { shape -> ParsedShape? in
            if let ph = shape.placeholderType, ignoredTypes.contains(ph) { return nil }
            let filtered = shape.paragraphs.filter { !isStandaloneSlideNumber($0, slideNumber: slideNumber) }
            guard !filtered.isEmpty else { return nil }
            var copy = shape
            copy.paragraphs = filtered
            return copy
        }

        guard !usableShapes.isEmpty else { return (nil, [], false) }

        var chosenIdx: Int? = nil
        var hasExplicit = false

        // 1. Explicit PowerPoint title / center-title placeholder wins unconditionally.
        if let idx = usableShapes.firstIndex(where: { shape in
            guard let ph = shape.placeholderType else { return false }
            return titleTypes.contains(ph)
        }) {
            chosenIdx = idx
            hasExplicit = true
        }

        // 2. For custom-textbox slides (no `<p:ph type="title"/>`), pick the largest-font shape
        //    (breaking ties by top-most vertical position on the slide), avoiding body/subtitle lists if a clear header exists.
        if chosenIdx == nil {
            let candidates = usableShapes.enumerated().filter { $0.element.placeholderType != "subtitle" }
            let pool = candidates.isEmpty ? Array(usableShapes.enumerated()) : candidates
            if let best = pool.max(by: { lhs, rhs in
                if lhs.element.maxFontSize != rhs.element.maxFontSize {
                    return lhs.element.maxFontSize < rhs.element.maxFontSize
                }
                if lhs.element.yOffset != rhs.element.yOffset {
                    return lhs.element.yOffset > rhs.element.yOffset
                }
                return lhs.offset > rhs.offset
            }) {
                chosenIdx = best.offset
            }
        }

        let titleIndex = chosenIdx ?? 0
        let titleShape = usableShapes[titleIndex]
        let titleText = titleShape.paragraphs.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        var bullets: [String] = []
        for (idx, shape) in usableShapes.enumerated() where idx != titleIndex {
            bullets.append(contentsOf: shape.paragraphs)
        }
        return (titleText.isEmpty ? nil : titleText, bullets, hasExplicit)
    }

    /// Formats imported PowerPoint slides and speaker notes into SpikDoum cue-card Markdown (`# Slide [N분]`).
    static func formatAsCueCardMarkdown(slides: [ImportedPPTSlide], totalMinutes: Int) -> String {
        guard !slides.isEmpty else { return "" }
        let perSlide = max(0.5, Double(max(1, totalMinutes)) / Double(slides.count))
        let defaultDurationTag: String = {
            if perSlide < 1.0 { return "[\(Int((perSlide * 60).rounded()))s]" }
            if abs(perSlide.rounded() - perSlide) < 0.15 { return "[\(Int(perSlide.rounded()))분]" }
            return String(format: "[%.1f분]", perSlide)
        }()

        return slides.map { slide in
            let durationTag = extractExplicitDurationTag(from: slide.speakerNotes) ?? defaultDurationTag
            var lines: [String] = ["# \(slide.number). \(slide.title) \(durationTag)"]
            if !slide.speakerNotes.isEmpty {
                // Preserve full speaker notes (e.g. bilingual Korean + English presenter scripts) without truncating.
                for note in slide.speakerNotes {
                    lines.append("- \(note)")
                }
                if !slide.bullets.isEmpty {
                    lines.append("> 슬라이드 화면: \(slide.bullets.prefix(3).joined(separator: " · "))")
                }
            } else if !slide.bullets.isEmpty {
                for bullet in slide.bullets.prefix(8) {
                    lines.append("- \(bullet)")
                }
            } else {
                lines.append("- (발표 메모를 추가하세요)")
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// Detects an explicit per-slide time allocation written inside speaker notes
    /// (e.g. `예상 배분 시간: 0:45 (누적 0:45)` or `배분 시간: 1:30` or `Time: 2:00`).
    static func extractExplicitDurationTag(from notes: [String]) -> String? {
        guard let timeRegex = try? NSRegularExpression(pattern: #"(?:^|[\s:\(])(\d{1,2}):(\d{2})(?:\b|\s|\)|$)"#) else {
            return nil
        }
        for line in notes.prefix(3) {
            let lower = line.lowercased()
            guard lower.contains("시간") || lower.contains("배분") || lower.contains("time") || lower.contains("duration") else {
                continue
            }
            if let match = timeRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let mRange = Range(match.range(at: 1), in: line),
               let sRange = Range(match.range(at: 2), in: line),
               let mins = Int(line[mRange]),
               let secs = Int(line[sRange]),
               secs < 60, (mins > 0 || secs > 0) {
                return String(format: "[%d:%02d]", mins, secs)
            }
        }
        return nil
    }

    /// Parses OOXML `<a:p>` paragraphs (`<a:t>` text runs) cleanly without external dependencies.
    static func parseDrawingMLParagraphs(_ xmlData: Data) -> [String] {
        final class ParagraphXMLDelegate: NSObject, XMLParserDelegate {
            var paragraphs: [String] = []
            private var currentParagraph = ""
            private var insideParagraph = false
            private var insideTextRun = false

            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                if local == "p" {
                    insideParagraph = true
                    currentParagraph = ""
                } else if local == "t" && insideParagraph {
                    insideTextRun = true
                } else if local == "br" && insideParagraph {
                    currentParagraph += " "
                }
            }

            func parser(_ parser: XMLParser, foundCharacters string: String) {
                if insideTextRun {
                    currentParagraph += string
                }
            }

            func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                if local == "t" {
                    insideTextRun = false
                } else if local == "p" {
                    let cleaned = currentParagraph
                        .components(separatedBy: .whitespacesAndNewlines)
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    if !cleaned.isEmpty {
                        paragraphs.append(cleaned)
                    }
                    insideParagraph = false
                    currentParagraph = ""
                }
            }
        }

        let delegate = ParagraphXMLDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.paragraphs
    }

    static func parseNotesTarget(fromRels xmlData: Data) -> String? {
        final class RelsDelegate: NSObject, XMLParserDelegate {
            var target: String?
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
                guard local == "Relationship",
                      let type = attributeDict["Type"], type.contains("notesSlide"),
                      let rawTarget = attributeDict["Target"] else { return }
                let cleaned = rawTarget
                    .replacingOccurrences(of: "../", with: "ppt/")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                target = cleaned.hasPrefix("ppt/") ? cleaned : "ppt/notesSlides/\(URL(fileURLWithPath: cleaned).lastPathComponent)"
            }
        }
        let delegate = RelsDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.target
    }

    private static func isStandaloneSlideNumber(_ text: String, slideNumber: Int) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == String(slideNumber)
    }

    private static func listZipEntries(at url: URL) throws -> [String] {
        let output = try runUnzip(arguments: ["-Z1", url.path])
        return String(decoding: output, as: UTF8.self)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func readZipEntry(_ entry: String, from url: URL) throws -> Data {
        try runUnzip(arguments: ["-p", url.path, entry])
    }

    private static func runUnzip(arguments: [String], timeoutSeconds: TimeInterval = 5.0) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        do {
            try process.run()
        } catch {
            throw ImportError.invalidArchive(error.localizedDescription)
        }
        let readGroup = DispatchGroup()
        var data = Data()
        var errData = Data()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            data = stdout.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = stderr.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        if done.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            if process.isRunning { process.terminate() }
            _ = done.wait(timeout: .now() + 0.3)
            if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            throw ImportError.invalidArchive("PPTX 파일 읽기 시간 초과")
        }
        _ = readGroup.wait(timeout: .now() + 1.0)
        guard process.terminationStatus == 0 else {
            let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ImportError.invalidArchive(msg.isEmpty ? "압축 해제 실패 (코드 \(process.terminationStatus))" : msg)
        }
        return data
    }
}

enum PPTScreenMode: String, Equatable, Sendable {
    case normal
    case black
    case white
    case paused

    var label: String {
        switch self {
        case .normal: return "정상 화면"
        case .black: return "블랙 화면"
        case .white: return "화이트 화면"
        case .paused: return "일시정지"
        }
    }
}

struct PPTSlideSnapshot: Equatable, Sendable {
    var appName: String
    var presentationName: String
    var currentSlide: Int
    var totalSlides: Int
    var isSlideShowRunning: Bool
    var screenMode: PPTScreenMode
    var presentationPath: String = ""
    var pointerVisible: Bool? = nil
}

enum PPTSlideShowMode: String, CaseIterable, Equatable, Sendable {
    case windowed
    case fullScreen

    static let storageKey = "pptSlideShowModeV1"

    var label: String {
        switch self {
        case .windowed: return "창 모드"
        case .fullScreen: return "전체 화면"
        }
    }

    var appleScriptType: String {
        switch self {
        case .windowed: return "slide show type window"
        case .fullScreen: return "slide show type speaker"
        }
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let raw = defaults.string(forKey: storageKey),
              let value = Self(rawValue: raw) else {
            return .windowed
        }
        return value
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

enum PPTControlAction: Equatable, Sendable {
    case startShowFromBeginning(PPTSlideShowMode)
    case startShowFromCurrent(PPTSlideShowMode)
    case endShow
    case nextSlide
    case previousSlide
    case firstSlide
    case lastSlide
    case goToSlide(Int)
    case togglePointer
    case restorePointer
    case toggleBlackScreen
    case toggleWhiteScreen
    case bringToFront
}

enum PPTProviderApp: String, Equatable, Sendable {
    case powerPoint = "PowerPoint"
    case keynote = "Keynote"

    var bundleIdentifier: String {
        switch self {
        case .powerPoint: return "com.microsoft.Powerpoint"
        case .keynote: return "com.apple.iWork.Keynote"
        }
    }

    var applicationName: String {
        switch self {
        case .powerPoint: return "Microsoft PowerPoint"
        case .keynote: return "Keynote"
        }
    }
}

/// Deadlock-free compiled AppleScript runner using `osacompile` + `/usr/bin/osascript` with a hard timeout.
/// Unlike in-process `NSAppleScript` on a background queue (which deadlocks in HIToolbox `WNEInternal` on `delay`),
/// each `/usr/bin/osascript` process runs on its own main thread, skips dictionary recompilation via cached `.scpt` files,
/// and never blocks SpikDoum's UI thread.
private final class AppleScriptExecutor: @unchecked Sendable {
    static let shared = AppleScriptExecutor()
    private let queue = DispatchQueue(label: "SpikDoum.PPT.AppleScript", qos: .userInitiated)
    private let cacheDir: URL
    private var compiledPaths: [String: URL] = [:]

    private init() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SpikDoum-PPT-Scripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheDir = dir
    }

    func run(_ source: String, arguments: [String] = [], timeoutSeconds: TimeInterval = 8.0) async -> Result<String, CloudFailure> {
        await withCheckedContinuation { continuation in
            queue.async {
                let result = self.runSync(source, arguments: arguments, timeoutSeconds: timeoutSeconds)
                continuation.resume(returning: result)
            }
        }
    }

    private func runSync(_ source: String, arguments: [String], timeoutSeconds: TimeInterval) -> Result<String, CloudFailure> {
        let scriptURL: URL?
        if let existing = compiledPaths[source], FileManager.default.fileExists(atPath: existing.path) {
            scriptURL = existing
        } else {
            let fileURL = cacheDir.appendingPathComponent("ppt-\(Self.stableHash(source)).scpt")
            let compileResult = Self.runProcess(
                executable: "/usr/bin/osacompile",
                arguments: ["-o", fileURL.path, "-e", source],
                timeoutSeconds: 6.0
            )
            if case .success = compileResult, FileManager.default.fileExists(atPath: fileURL.path) {
                if compiledPaths.count > 32 { compiledPaths.removeAll() }
                compiledPaths[source] = fileURL
                scriptURL = fileURL
            } else {
                scriptURL = nil
            }
        }

        let baseArgs = scriptURL.map { [$0.path] } ?? ["-e", source]
        return Self.runProcess(executable: "/usr/bin/osascript", arguments: baseArgs + arguments, timeoutSeconds: timeoutSeconds)
    }

    private static func runProcess(executable: String, arguments: [String], timeoutSeconds: TimeInterval) -> Result<String, CloudFailure> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
        } catch {
            return .failure(CloudFailure(message: error.localizedDescription))
        }

        // Drain stdout & stderr concurrently while the process runs so >64KB outputs
        // (such as full speaker notes across 20+ slides) never deadlock on the OS pipe buffer.
        let readGroup = DispatchGroup()
        var outData = Data()
        var errData = Data()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = out.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        let waitResult = done.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            if process.isRunning { process.terminate() }
            _ = done.wait(timeout: .now() + 0.5)
            if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            return .failure(CloudFailure(message: "PowerPoint 응답 시간이 초과되었습니다. PowerPoint에 열려 있는 팝업 창이 없는지 확인해주세요."))
        }

        _ = readGroup.wait(timeout: .now() + 1.0)
        if process.terminationStatus == 0 {
            return .success(String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let errText = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(CloudFailure(message: errText.isEmpty ? "osascript 종료 코드 \(process.terminationStatus)" : errText))
    }

    private static func stableHash(_ text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}

/// Polls and controls Microsoft PowerPoint (and Apple Keynote) via macOS AppleScript
/// so presenters can run slide shows, advance/jump slides, toggle blackout screens, and keep
/// SpikDoum's cue cards & floating Presenter HUD bi-directionally synchronized.
@MainActor
final class PPTSlideSyncMonitor: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var connectedApp: String? = nil
    @Published private(set) var presentationName: String? = nil
    @Published private(set) var presentationPath: String? = nil
    @Published private(set) var currentSlideNumber: Int? = nil
    @Published private(set) var totalSlides: Int? = nil
    @Published private(set) var pointerVisible: Bool?
    @Published private(set) var isSlideShowRunning = false
    @Published private(set) var screenMode: PPTScreenMode = .normal
    @Published private(set) var statusLabel = "PPT 연동 꺼짐"
    @Published private(set) var isSendingCommand = false
    @Published var isImportingNotes = false
    @Published var isExportingNotes = false
    @Published var lastNotesPushAt: Date? = nil
    @Published var lastNotesPushSummary: String? = nil
    @Published var lastControlError: String? = nil
    @Published var autoSyncCueCardsToPPT = true
    @Published var autoImportNotes: Bool = (UserDefaults.standard.object(forKey: "pptAutoImportNotesV1") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoImportNotes, forKey: "pptAutoImportNotesV1") }
    }
    @Published var autoPushNotesToPPT: Bool = (UserDefaults.standard.object(forKey: "pptAutoPushNotesV1") as? Bool) ?? false {
        didSet { UserDefaults.standard.set(autoPushNotesToPPT, forKey: "pptAutoPushNotesV1") }
    }
    @Published var slideShowMode: PPTSlideShowMode = PPTSlideShowMode.load() {
        didSet { slideShowMode.save() }
    }

    var onSlideChange: ((Int) -> Void)?
    var onDeckSnapshot: ((PPTSlideSnapshot, Bool, Bool) -> Void)?
    private var pollTask: Task<Void, Never>?
    private var commandRevision = 0
    private var lastDeckSignature: String? = nil
    private var wasSlideShowRunning = false

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if enabled {
            statusLabel = "PowerPoint · Keynote 감지 대기…"
            startPolling()
        } else {
            pollTask?.cancel()
            pollTask = nil
            statusLabel = connectedApp != nil ? "\(connectedApp!) 연결됨 (자동 추적 꺼짐)" : "PPT 연동 꺼짐"
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        isEnabled = false
        connectedApp = nil
        presentationName = nil
        presentationPath = nil
        currentSlideNumber = nil
        totalSlides = nil
        isSlideShowRunning = false
        pointerVisible = nil
        screenMode = .normal
        lastDeckSignature = nil
        wasSlideShowRunning = false
        statusLabel = "PPT 연동 꺼짐"
    }

    /// Performs a single lightweight status refresh (without forcing continuous polling).
    func refreshNow() {
        guard !isSendingCommand else { return }
        let revision = commandRevision
        Task { [weak self] in
            let snapshot = await Self.queryActiveSnapshot()
            guard let self, revision == self.commandRevision, !self.isSendingCommand else { return }
            self.applySnapshot(snapshot, notifySlideChange: self.isEnabled)
        }
    }

    /// Queries the active PowerPoint/Keynote snapshot synchronously from an async context.
    func fetchCurrentSnapshot() async -> PPTSlideSnapshot? {
        let revision = commandRevision
        let snapshot = await Self.queryActiveSnapshot()
        if revision == commandRevision && !isSendingCommand {
            applySnapshot(snapshot, notifySlideChange: isEnabled)
        }
        return snapshot
    }

    /// Executes a PowerPoint (or Keynote) presentation remote command off the MainActor
    /// and immediately reflects the updated slide state.
    func perform(_ action: PPTControlAction) {
        guard !isSendingCommand else { return }
        commandRevision += 1
        isSendingCommand = true
        lastControlError = nil
        Task { [weak self] in
            let outcome = await Self.executeControlAction(action)
            guard let self else { return }
            self.isSendingCommand = false
            switch outcome {
            case .success(let snapshot):
                if action == .restorePointer {
                    // A pointer adjustment must not change the current slide or import notes.
                    self.pointerVisible = snapshot?.pointerVisible
                } else if case .goToSlide(let requested) = action {
                    guard let snapshot else {
                        self.lastControlError = "이동한 페이지를 확인하지 못했습니다. PPT 연결을 확인하세요."
                        return
                    }
                    self.applySnapshot(snapshot, notifySlideChange: true, forceSlideChange: true)
                    if snapshot.currentSlide != requested {
                        self.lastControlError = "요청한 \(requested)페이지 대신 PPT가 \(snapshot.currentSlide)페이지에 있습니다."
                    }
                } else {
                    self.applySnapshot(snapshot, notifySlideChange: true)
                }
            case .failure(let error):
                self.lastControlError = error.localizedDescription
            }
        }
    }

    private func applySnapshot(_ snapshot: PPTSlideSnapshot?, notifySlideChange: Bool, forceSlideChange: Bool = false) {
        if let snapshot {
            let deckKey = "\(snapshot.appName)|\(snapshot.presentationPath.isEmpty ? snapshot.presentationName : snapshot.presentationPath)|\(snapshot.totalSlides)"
            let deckChanged = (lastDeckSignature != deckKey) && (!snapshot.presentationName.isEmpty || snapshot.totalSlides > 0)
            let becameSlideShow = !wasSlideShowRunning && snapshot.isSlideShowRunning
            lastDeckSignature = deckKey
            wasSlideShowRunning = snapshot.isSlideShowRunning

            let nextPresentationName = snapshot.presentationName.isEmpty ? nil : snapshot.presentationName
            let nextPresentationPath = snapshot.presentationPath.isEmpty ? nil : snapshot.presentationPath
            let nextTotalSlides = snapshot.totalSlides > 0 ? snapshot.totalSlides : nil
            let totalSuffix = snapshot.totalSlides > 0 ? "/\(snapshot.totalSlides)" : ""
            let showBadge = snapshot.isSlideShowRunning ? " · 쇼 진행 중" : ""
            let nextStatusLabel = "\(snapshot.appName) #\(snapshot.currentSlide)\(totalSuffix)\(showBadge)"

            if connectedApp != snapshot.appName { connectedApp = snapshot.appName }
            if presentationName != nextPresentationName { presentationName = nextPresentationName }
            if presentationPath != nextPresentationPath { presentationPath = nextPresentationPath }
            if totalSlides != nextTotalSlides { totalSlides = nextTotalSlides }
            if isSlideShowRunning != snapshot.isSlideShowRunning { isSlideShowRunning = snapshot.isSlideShowRunning }
            if pointerVisible != snapshot.pointerVisible { pointerVisible = snapshot.pointerVisible }
            if screenMode != snapshot.screenMode { screenMode = snapshot.screenMode }
            if statusLabel != nextStatusLabel { statusLabel = nextStatusLabel }
            let changed = currentSlideNumber != snapshot.currentSlide
            if changed { currentSlideNumber = snapshot.currentSlide }
            if notifySlideChange && (changed || forceSlideChange) {
                onSlideChange?(snapshot.currentSlide)
            }
            if deckChanged || becameSlideShow {
                onDeckSnapshot?(snapshot, becameSlideShow, deckChanged)
            }
        } else {
            let nextStatusLabel = isEnabled ? "PowerPoint · Keynote 창 대기 중" : "PPT 연동 꺼짐"
            if connectedApp != nil { connectedApp = nil }
            if presentationName != nil { presentationName = nil }
            if presentationPath != nil { presentationPath = nil }
            if currentSlideNumber != nil { currentSlideNumber = nil }
            if totalSlides != nil { totalSlides = nil }
            if isSlideShowRunning != false { isSlideShowRunning = false }
            if pointerVisible != nil { pointerVisible = nil }
            if screenMode != .normal { screenMode = .normal }
            lastDeckSignature = nil
            wasSlideShowRunning = false
            if statusLabel != nextStatusLabel { statusLabel = nextStatusLabel }
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let revision = self?.commandRevision else { return }
                if self?.isSendingCommand == false {
                    let snapshot = await Self.queryActiveSnapshot()
                    guard !Task.isCancelled, let self, self.isEnabled else { return }
                    if revision == self.commandRevision && !self.isSendingCommand {
                        self.applySnapshot(snapshot, notifySlideChange: true)
                    }
                }
                try? await Task.sleep(for: .milliseconds(1200))
            }
        }
    }

    // MARK: - Pure AppleScript Parsing & Generation (Unit-Testable)

    nonisolated static func parseSnapshot(_ raw: String) -> PPTSlideSnapshot? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        let mainPart: String
        let pathPart: String
        if let tabIdx = line.firstIndex(of: "\t") {
            mainPart = String(line[..<tabIdx])
            pathPart = String(line[line.index(after: tabIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            mainPart = line
            pathPart = ""
        }
        let parts = mainPart.components(separatedBy: "|")
        guard parts.count >= 2, let slideNum = Int(parts[1].trimmingCharacters(in: .whitespaces)), slideNum >= 1 else {
            return nil
        }
        let appName = parts[0].trimmingCharacters(in: .whitespaces)
        guard !appName.isEmpty else { return nil }
        let total = parts.count >= 3 ? (Int(parts[2].trimmingCharacters(in: .whitespaces)) ?? 0) : 0
        let running = parts.count >= 4 ? (parts[3].trimmingCharacters(in: .whitespaces) == "1") : false
        let modeRaw = parts.count >= 5 ? parts[4].trimmingCharacters(in: .whitespaces).lowercased() : "normal"
        let mode: PPTScreenMode
        if modeRaw.contains("black") { mode = .black }
        else if modeRaw.contains("white") { mode = .white }
        else if modeRaw.contains("pause") { mode = .paused }
        else { mode = .normal }
        let deckName = parts.count >= 6 ? parts[5...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return PPTSlideSnapshot(
            appName: appName,
            presentationName: deckName,
            currentSlide: slideNum,
            totalSlides: max(0, total),
            isSlideShowRunning: running,
            screenMode: mode,
            presentationPath: pathPart,
            pointerVisible: modeRaw.hasSuffix(":pointer-on") ? true : (modeRaw.hasSuffix(":pointer-off") ? false : nil)
        )
    }

    private nonisolated static let powerPointStatusSnippet: String = """
        on pptStatus()
            tell application "Microsoft PowerPoint"
                set totalCnt to 0
                set deckName to ""
                set deckPath to ""
                try
                    set totalCnt to count of slides of active presentation
                end try
                try
                    set deckName to name of active presentation as string
                end try
                try
                    set deckPath to full name of active presentation as string
                end try
                if (count of slide show windows) > 0 then
                    set ssv to slide show view of slide show window 1
                    set curIdx to 1
                    try
                        set curIdx to slide index of slide of ssv
                    on error
                        try
                            set curIdx to current show position of ssv
                        end try
                    end try
                    set stText to "normal"
                    try
                        set stVal to slide state of ssv
                        if stVal is slide show state black screen then
                            set stText to "black"
                        else if stVal is slide show state white screen then
                            set stText to "white"
                        else if stVal is slide show state paused then
                            set stText to "paused"
                        end if
                    end try
                    try
                        set pointerMode to pointer type of ssv
                        if pointerMode is slide show pointer arrow or pointerMode is slide show pointer pen then
                            set stText to stText & ":pointer-on"
                        else
                            set stText to stText & ":pointer-off"
                        end if
                    end try
                    return "PowerPoint|" & (curIdx as string) & "|" & (totalCnt as string) & "|1|" & stText & "|" & deckName & tab & deckPath
                else if (count of document windows) > 0 then
                    set curIdx to 1
                    try
                        set curIdx to slide index of slide of view of active window
                    end try
                    return "PowerPoint|" & (curIdx as string) & "|" & (totalCnt as string) & "|0|normal|" & deckName & tab & deckPath
                end if
            end tell
            return ""
        end pptStatus
    """

    private nonisolated static let keynoteStatusSnippet: String = """
        on keynoteStatus()
            tell application "Keynote"
                if (count of documents) > 0 then
                    set doc to front document
                    set curIdx to slide number of current slide of doc
                    set totalCnt to count of slides of doc
                    set isPlaying to "0"
                    try
                        if playing then set isPlaying to "1"
                    end try
                    set deckName to ""
                    try
                        set deckName to name of doc as string
                    end try
                    set deckPath to ""
                    try
                        set deckPath to POSIX path of (file of doc as alias)
                    end try
                    return "Keynote|" & (curIdx as string) & "|" & (totalCnt as string) & "|" & isPlaying & "|normal|" & deckName & tab & deckPath
                end if
            end tell
            return ""
        end keynoteStatus
    """

    nonisolated static func runningPresentationApps() -> [PPTProviderApp] {
        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var found: [PPTProviderApp] = []
        if runningBundleIDs.contains(PPTProviderApp.powerPoint.bundleIdentifier) {
            found.append(.powerPoint)
        }
        if runningBundleIDs.contains(PPTProviderApp.keynote.bundleIdentifier) {
            found.append(.keynote)
        }
        return found
    }

    nonisolated static func buildQueryScript(for app: PPTProviderApp = .powerPoint) -> String {
        switch app {
        case .powerPoint:
            return """
            \(powerPointStatusSnippet)
            return my pptStatus()
            """
        case .keynote:
            return """
            \(keynoteStatusSnippet)
            return my keynoteStatus()
            """
        }
    }

    nonisolated static func buildControlScript(for action: PPTControlAction, app: PPTProviderApp = .powerPoint) -> String {
        let pptActionBlock: String
        let keynoteActionBlock: String

        switch action {
        case .startShowFromBeginning(let mode):
            pptActionBlock = """
                if (count of presentations) = 0 then error "NO_DECK"
                if (count of slide show windows) = 0 then
                    activate
                    set totalCnt to count of slides of active presentation
                    set sss to slide show settings of active presentation
                    try
                        set show type of sss to \(mode.appleScriptType)
                    end try
                    try
                        set range type of sss to slide show range show all
                        set starting slide of sss to 1
                        set ending slide of sss to totalCnt
                    end try
                    run slide show sss
                    repeat 15 times
                        if (count of slide show windows) > 0 then exit repeat
                        delay 0.1
                    end repeat
                else
                    go to first slide (slide show view of slide show window 1)
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                tell front document to start from slide 1
            """

        case .startShowFromCurrent(let mode):
            pptActionBlock = """
                if (count of presentations) = 0 then error "NO_DECK"
                if (count of slide show windows) = 0 then
                    set curIdx to 1
                    try
                        set curIdx to slide index of slide of view of active window
                    end try
                    activate
                    set totalCnt to count of slides of active presentation
                    set sss to slide show settings of active presentation
                    try
                        set show type of sss to \(mode.appleScriptType)
                    end try
                    try
                        set range type of sss to slide show range show all
                        set starting slide of sss to 1
                        set ending slide of sss to totalCnt
                    end try
                    run slide show sss
                    repeat 15 times
                        if (count of slide show windows) > 0 then exit repeat
                        delay 0.1
                    end repeat
                    if (count of slide show windows) > 0 and curIdx > 1 then
                        set ssv to slide show view of slide show window 1
                        set actualIdx to 1
                        try
                            set actualIdx to slide index of slide of ssv
                        end try
                        if curIdx > actualIdx then
                            repeat (curIdx - actualIdx) times
                                go to next slide ssv
                            end repeat
                        end if
                    end if
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                tell front document to start from current slide
            """

        case .endShow:
            pptActionBlock = """
                if (count of slide show windows) > 0 then
                    exit slide show (slide show view of slide show window 1)
                end if
            """
            keynoteActionBlock = """
                if (count of documents) > 0 then
                    try
                        stop front document
                    end try
                end if
            """

        case .nextSlide:
            pptActionBlock = """
                if (count of slide show windows) > 0 then
                    go to next slide (slide show view of slide show window 1)
                else if (count of document windows) > 0 then
                    set curIdx to slide index of slide of view of active window
                    set totalCnt to count of slides of active presentation
                    if curIdx < totalCnt then
                        go to slide (view of active window) number (curIdx + 1)
                    end if
                else
                    error "NO_DECK"
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                if playing then
                    show next
                else
                    tell front document
                        set curIdx to slide number of current slide
                        set totalCnt to count of slides
                        if curIdx < totalCnt then set current slide to slide (curIdx + 1)
                    end tell
                end if
            """

        case .previousSlide:
            pptActionBlock = """
                if (count of slide show windows) > 0 then
                    go to previous slide (slide show view of slide show window 1)
                else if (count of document windows) > 0 then
                    set curIdx to slide index of slide of view of active window
                    if curIdx > 1 then
                        go to slide (view of active window) number (curIdx - 1)
                    end if
                else
                    error "NO_DECK"
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                if playing then
                    show previous
                else
                    tell front document
                        set curIdx to slide number of current slide
                        if curIdx > 1 then set current slide to slide (curIdx - 1)
                    end tell
                end if
            """

        case .firstSlide:
            pptActionBlock = """
                if (count of slide show windows) > 0 then
                    go to first slide (slide show view of slide show window 1)
                else if (count of document windows) > 0 then
                    go to slide (view of active window) number 1
                else
                    error "NO_DECK"
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                tell front document to set current slide to slide 1
            """

        case .lastSlide:
            pptActionBlock = """
                if (count of slide show windows) > 0 then
                    go to last slide (slide show view of slide show window 1)
                else if (count of document windows) > 0 then
                    set totalCnt to count of slides of active presentation
                    if totalCnt >= 1 then go to slide (view of active window) number totalCnt
                else
                    error "NO_DECK"
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                tell front document
                    set totalCnt to count of slides
                    if totalCnt >= 1 then set current slide to slide totalCnt
                end tell
            """

        case .goToSlide(let rawTarget):
            let target = max(1, rawTarget)
            pptActionBlock = """
                if (count of presentations) = 0 then error "NO_DECK"
                set totalCnt to count of slides of active presentation
                set targetIdx to \(target)
                if targetIdx > totalCnt then set targetIdx to totalCnt
                if targetIdx < 1 then set targetIdx to 1
                if (count of slide show windows) > 0 then
                    set ssv to slide show view of slide show window 1
                    if targetIdx = 1 then
                        go to first slide ssv
                    else if targetIdx = totalCnt then
                        go to last slide ssv
                    else
                        set curIdx to slide index of slide of ssv
                        set forwardMove to targetIdx > curIdx
                        set stalls to 0
                        repeat (totalCnt + 12) times
                            if curIdx = targetIdx then exit repeat
                            if forwardMove then
                                if curIdx > targetIdx then exit repeat
                                go to next slide ssv
                            else
                                if curIdx < targetIdx then exit repeat
                                go to previous slide ssv
                            end if
                            set newIdx to slide index of slide of ssv
                            if newIdx = curIdx then
                                delay 0.08
                                set newIdx to slide index of slide of ssv
                            end if
                            if newIdx = curIdx then
                                set stalls to stalls + 1
                                if stalls ≥ 6 then exit repeat
                            else
                                set stalls to 0
                            end if
                            set curIdx to newIdx
                        end repeat
                    end if
                else if (count of document windows) > 0 then
                    go to slide (view of active window) number targetIdx
                end if
            """
            keynoteActionBlock = """
                if (count of documents) = 0 then error "NO_DECK"
                tell front document
                    set totalCnt to count of slides
                    set targetIdx to \(target)
                    if targetIdx > totalCnt then set targetIdx to totalCnt
                    if targetIdx < 1 then set targetIdx to 1
                    set current slide to slide targetIdx
                end tell
            """

        case .restorePointer:
            pptActionBlock = """
                if (count of slide show windows) = 0 then return ""
                set ssv to slide show view of slide show window 1
                set pointerMode to pointer type of ssv
                if pointerMode is slide show pointer always hidden or pointerMode is slide show pointer none then
                    set pointer type of ssv to slide show pointer arrow
                end if
            """
            keynoteActionBlock = "error \"POINTER_PPT_ONLY\""

        case .togglePointer:
            pptActionBlock = """
                if (count of slide show windows) = 0 then error "SHOW_NOT_RUNNING"
                set ssv to slide show view of slide show window 1
                set pointerMode to pointer type of ssv
                if pointerMode is slide show pointer arrow or pointerMode is slide show pointer pen then
                    set pointer type of ssv to slide show pointer always hidden
                else
                    set pointer type of ssv to slide show pointer arrow
                end if
            """
            keynoteActionBlock = "error \"POINTER_PPT_ONLY\""

        case .toggleBlackScreen:
            pptActionBlock = """
                if (count of slide show windows) = 0 then error "SHOW_NOT_RUNNING"
                set ssv to slide show view of slide show window 1
                if (slide state of ssv) is slide show state black screen then
                    set slide state of ssv to slide show state running
                else
                    set slide state of ssv to slide show state black screen
                end if
            """
            keynoteActionBlock = """
                error "SHOW_BLACKOUT_PPT_ONLY"
            """

        case .toggleWhiteScreen:
            pptActionBlock = """
                if (count of slide show windows) = 0 then error "SHOW_NOT_RUNNING"
                set ssv to slide show view of slide show window 1
                if (slide state of ssv) is slide show state white screen then
                    set slide state of ssv to slide show state running
                else
                    set slide state of ssv to slide show state white screen
                end if
            """
            keynoteActionBlock = """
                error "SHOW_BLACKOUT_PPT_ONLY"
            """

        case .bringToFront:
            pptActionBlock = """
                activate
            """
            keynoteActionBlock = """
                activate
            """
        }

        switch app {
        case .powerPoint:
            return """
            \(powerPointStatusSnippet)
            tell application "Microsoft PowerPoint"
                \(pptActionBlock)
            end tell
            return my pptStatus()
            """
        case .keynote:
            return """
            \(keynoteStatusSnippet)
            tell application "Keynote"
                \(keynoteActionBlock)
            end tell
            return my keynoteStatus()
            """
        }
    }

    /// Never launches PowerPoint/Keynote — detects running apps directly via `NSWorkspace` (zero System Events permission needed).
    nonisolated private static func queryActiveSnapshot() async -> PPTSlideSnapshot? {
        let apps = runningPresentationApps()
        guard !apps.isEmpty else { return nil }
        for app in apps {
            if case .success(let out) = await AppleScriptExecutor.shared.run(buildQueryScript(for: app), timeoutSeconds: 4.0),
               let snapshot = parseSnapshot(out) {
                return snapshot
            }
        }
        return nil
    }

    nonisolated private static func executeControlAction(_ action: PPTControlAction) async -> Result<PPTSlideSnapshot?, CloudFailure> {
        let apps = runningPresentationApps()
        if (action == .togglePointer || action == .restorePointer) && !apps.contains(.powerPoint) {
            return .failure(CloudFailure(message: "포인터는 PowerPoint 슬라이드 쇼에서만 사용할 수 있습니다."))
        }
        guard let targetApp = apps.first else {
            return .failure(CloudFailure(message: "Microsoft PowerPoint(또는 Keynote)가 실행 중이 아닙니다. 발표 파일을 먼저 열어주세요."))
        }
        let timeout: TimeInterval = {
            switch action {
            case .startShowFromBeginning, .startShowFromCurrent: return 12.0
            default: return 8.0
            }
        }()
        switch await AppleScriptExecutor.shared.run(buildControlScript(for: action, app: targetApp), timeoutSeconds: timeout) {
        case .success(let output):
            return .success(parseSnapshot(output))
        case .failure(let failure):
            let errMsg = failure.message
            if errMsg.contains("NO_APP") {
                return .failure(CloudFailure(message: "Microsoft PowerPoint(또는 Keynote)가 실행 중이 아닙니다. 발표 파일을 먼저 열어주세요."))
            }
            if errMsg.contains("NO_DECK") {
                return .failure(CloudFailure(message: "열려 있는 \(targetApp.rawValue) 프레젠테이션 파일이 없습니다."))
            }
            if action == .togglePointer && errMsg.contains("SHOW_NOT_RUNNING") {
                return .failure(CloudFailure(message: "먼저 PowerPoint 슬라이드 쇼를 시작하세요."))
            }
            if errMsg.contains("SHOW_NOT_RUNNING") {
                return .failure(CloudFailure(message: "블랙/화이트 화면 전환은 슬라이드 쇼 실행 중에만 사용할 수 있습니다."))
            }
            if errMsg.contains("SHOW_BLACKOUT_PPT_ONLY") {
                return .failure(CloudFailure(message: "블랙/화이트 화면 제어는 Microsoft PowerPoint 슬라이드 쇼에서 지원됩니다."))
            }
            if errMsg.contains("-1743") || errMsg.lowercased().contains("not authorized") {
                return .failure(CloudFailure(message: "\(targetApp.rawValue) 자동화 권한이 필요합니다. 시스템 설정 → 개인정보 보호 및 보안 → 자동화에서 SpikDoum의 \(targetApp.rawValue) 제어를 허용해주세요."))
            }
            return .failure(CloudFailure(message: "\(targetApp.rawValue) 제어 실패: \(errMsg)"))
        }
    }

    // MARK: - Live Presenter Notes Extraction (PowerPoint / Keynote + Local PPTX Hybrid)

    nonisolated static func buildNotesExportScript(for app: PPTProviderApp = .powerPoint) -> String {
        switch app {
        case .powerPoint:
            return """
            tell application "Microsoft PowerPoint"
                if (count of presentations) = 0 then error "NO_DECK"
                set p to active presentation
                set totalCnt to count of slides of p
                set outText to ""
                repeat with i from 1 to totalCnt
                    set sl to slide i of p
                    set titleText to ""
                    set hasExplicitTitle to "0"
                    try
                        repeat with sh in shapes of sl
                            try
                                if has text frame of sh then
                                    set phType to placeholder type of placeholder format of sh
                                    if phType is placeholder type title or phType is placeholder type center title then
                                        set tf to text frame of sh
                                        if has text of tf then
                                            set cand to content of text range of tf as string
                                            if cand is not "" then
                                                set titleText to cand
                                                set hasExplicitTitle to "1"
                                                exit repeat
                                            end if
                                        end if
                                    end if
                                end if
                            end try
                        end repeat
                    end try
                    if titleText is "" then
                        set bestSize to 0
                        set bestTop to 999999
                        try
                            repeat with sh in shapes of sl
                                try
                                    if has text frame of sh then
                                        set tf to text frame of sh
                                        if has text of tf then
                                            set cand to content of text range of tf as string
                                            if cand is not "" and cand is not (i as string) then
                                                set fSize to 0
                                                try
                                                    set fSize to font size of font of text range of tf
                                                end try
                                                set sTop to 999999
                                                try
                                                    set sTop to top position of sh
                                                end try
                                                if fSize > bestSize or (fSize = bestSize and sTop < bestTop) then
                                                    set bestSize to fSize
                                                    set bestTop to sTop
                                                    set titleText to cand
                                                end if
                                            end if
                                        end if
                                    end if
                                end try
                            end repeat
                        end try
                    end if
                    if titleText is "" then
                        try
                            set titleText to content of text range of text frame of place holder 1 of sl as string
                        end try
                    end if
                    set noteText to ""
                    try
                        set noteText to content of text range of text frame of place holder 2 of notes page of sl as string
                    on error
                        try
                            set np to notes page of sl
                            repeat with nsh in shapes of np
                                try
                                    if has text frame of nsh then
                                        set ntf to text frame of nsh
                                        if has text of ntf then
                                            set nt to content of text range of ntf as string
                                            if nt is not (i as string) then
                                                if noteText is "" then
                                                    set noteText to nt
                                                else
                                                    set noteText to noteText & linefeed & nt
                                                end if
                                            end if
                                        end if
                                    end if
                                end try
                            end repeat
                        end try
                    end try
                    set outText to outText & "<<<SPIK_SLIDE>>>" & (i as string) & "<<<SPIK_FIELD>>>" & hasExplicitTitle & "<<<SPIK_TITLE>>>" & titleText & "<<<SPIK_FIELD>>>" & noteText
                end repeat
                return outText
            end tell
            """
        case .keynote:
            return """
            tell application "Keynote"
                if (count of documents) = 0 then error "NO_DECK"
                set doc to front document
                set totalCnt to count of slides of doc
                set outText to ""
                repeat with i from 1 to totalCnt
                    set sl to slide i of doc
                    set titleText to ""
                    set hasExplicitTitle to "0"
                    try
                        set titleText to object text of default title item of sl as string
                        if titleText is not "" then set hasExplicitTitle to "1"
                    end try
                    set noteText to ""
                    try
                        set noteText to presenter notes of sl as string
                    end try
                    set outText to outText & "<<<SPIK_SLIDE>>>" & (i as string) & "<<<SPIK_FIELD>>>" & hasExplicitTitle & "<<<SPIK_TITLE>>>" & titleText & "<<<SPIK_FIELD>>>" & noteText
                end repeat
                return outText
            end tell
            """
        }
    }

    nonisolated static func parseLiveSlides(_ raw: String) -> [ImportedPPTSlide] {
        let records = raw.components(separatedBy: "<<<SPIK_SLIDE>>>")
        var slides: [ImportedPPTSlide] = []
        for record in records {
            let trimmedRecord = record.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedRecord.isEmpty else { continue }
            let fields = record.components(separatedBy: "<<<SPIK_FIELD>>>")
            guard fields.count >= 3,
                  let number = Int(fields[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                  number >= 1 else { continue }

            let rawTitleField = fields[1]
            let hasExplicitTitle: Bool
            let titleSource: String
            if let markerRange = rawTitleField.range(of: "<<<SPIK_TITLE>>>") {
                hasExplicitTitle = rawTitleField[..<markerRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines) == "1"
                titleSource = String(rawTitleField[markerRange.upperBound...])
            } else {
                hasExplicitTitle = false
                titleSource = rawTitleField
            }

            let rawTitle = titleSource
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")

            let noteRaw = fields[2...].joined(separator: "<<<SPIK_FIELD>>>")
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            let noteLines = noteRaw
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != String(number) }

            let resolvedTitle = rawTitle.isEmpty ? "슬라이드 \(number)" : String(rawTitle.prefix(80))
            slides.append(ImportedPPTSlide(
                number: number,
                title: resolvedTitle,
                bullets: [],
                speakerNotes: noteLines,
                hasExplicitTitle: hasExplicitTitle && !rawTitle.isEmpty
            ))
        }
        return slides.sorted { $0.number < $1.number }
    }

    /// Merges live presenter notes (including unsaved edits in PowerPoint) onto `.pptx` disk slides
    /// so we retain accurate OOXML slide titles & screen bullets alongside up-to-the-second notes.
    nonisolated static func mergeLiveNotes(baseSlides: [ImportedPPTSlide], liveSlides: [ImportedPPTSlide]) -> [ImportedPPTSlide] {
        guard !liveSlides.isEmpty else { return baseSlides }
        guard !baseSlides.isEmpty else { return liveSlides }
        let baseByNumber = Dictionary(uniqueKeysWithValues: baseSlides.map { ($0.number, $0) })
        return liveSlides.map { live in
            guard let base = baseByNumber[live.number] else { return live }
            let genericLiveTitle = live.title == "슬라이드 \(live.number)"
            let genericBaseTitle = base.title == "슬라이드 \(base.number)"
            let chosenTitle: String
            let chosenExplicit: Bool
            if live.hasExplicitTitle && !genericLiveTitle {
                chosenTitle = live.title
                chosenExplicit = true
            } else if base.hasExplicitTitle && !genericBaseTitle {
                chosenTitle = base.title
                chosenExplicit = true
            } else if !genericLiveTitle {
                chosenTitle = live.title
                chosenExplicit = false
            } else {
                chosenTitle = base.title
                chosenExplicit = base.hasExplicitTitle
            }
            let chosenNotes = live.speakerNotes.isEmpty ? base.speakerNotes : live.speakerNotes
            return ImportedPPTSlide(
                number: live.number,
                title: chosenTitle,
                bullets: base.bullets,
                speakerNotes: chosenNotes,
                hasExplicitTitle: chosenExplicit
            )
        }
    }

    struct LinkedDeckFetchResult: Sendable {
        var snapshot: PPTSlideSnapshot
        var slides: [ImportedPPTSlide]
        var usedLiveMemoryNotes: Bool
    }

    // A linked file can be refreshed without launching PowerPoint or querying an unrelated open deck.
    nonisolated static func reloadLinkedDeck(path: String?, name: String?, page: Int) async -> Result<LinkedDeckFetchResult, CloudFailure> {
        if let path, path.hasPrefix("/"), path.lowercased().hasSuffix(".pptx") {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: path) else {
                return .failure(CloudFailure(message: "연결된 파일 ‘\(url.lastPathComponent)’을 열 수 없습니다. PPTX 가져오기에서 파일을 다시 선택하세요."))
            }
            do {
                let slides = try PPTXSlideImporter.importPPTX(from: url)
                let snapshot = PPTSlideSnapshot(appName: "PowerPoint", presentationName: name ?? url.lastPathComponent,
                                                currentSlide: page, totalSlides: slides.count,
                                                isSlideShowRunning: false, screenMode: .normal, presentationPath: path)
                return .success(LinkedDeckFetchResult(snapshot: snapshot, slides: slides, usedLiveMemoryNotes: false))
            } catch {
                return .failure(CloudFailure(message: error.localizedDescription))
            }
        }
        guard let snapshot = await queryActiveSnapshot() else {
            return .failure(CloudFailure(message: "발표 자료를 열거나 PPTX 파일을 가져와 주세요."))
        }
        if let path, !path.isEmpty, snapshot.presentationPath != path {
            return .failure(CloudFailure(message: "열린 자료가 연결된 PPT와 다릅니다. 연결된 발표 자료를 열어 주세요."))
        }
        if (path ?? "").isEmpty, let name, !name.isEmpty, name != snapshot.presentationName {
            return .failure(CloudFailure(message: "연결된 발표 자료 ‘\(name)’을 열어 주세요."))
        }
        return await fetchActivePresentationSlides(preferredSnapshot: snapshot)
    }

    /// Fetches all slides and up-to-date presenter notes from the active PowerPoint or Keynote presentation.
    /// Uses a fast hybrid path: parses the local `.pptx` (for accurate slide titles & screen bullets) AND overlays
    /// live PowerPoint/Keynote presenter notes (so even unsaved note edits, OneDrive decks, and Keynote work seamlessly).
    nonisolated static func fetchActivePresentationSlides(
        preferredSnapshot: PPTSlideSnapshot? = nil
    ) async -> Result<LinkedDeckFetchResult, CloudFailure> {
        let snapshot: PPTSlideSnapshot
        if let preferredSnapshot {
            snapshot = preferredSnapshot
        } else if let queried = await queryActiveSnapshot() {
            snapshot = queried
        } else {
            return .failure(CloudFailure(message: "열려 있는 Microsoft PowerPoint(또는 Keynote) 발표 자료를 찾지 못했습니다."))
        }

        let app: PPTProviderApp = snapshot.appName.lowercased().contains("keynote") ? .keynote : .powerPoint

        // 1. Fast local `.pptx` parse for exact slide titles & screen bullets (if path is a readable local `.pptx`).
        var diskSlides: [ImportedPPTSlide] = []
        let candidatePath = snapshot.presentationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidatePath.isEmpty,
           !candidatePath.hasPrefix("http://"),
           !candidatePath.hasPrefix("https://"),
           candidatePath.lowercased().hasSuffix(".pptx"),
           FileManager.default.isReadableFile(atPath: candidatePath) {
            let url = URL(fileURLWithPath: candidatePath)
            if let parsed = try? PPTXSlideImporter.importPPTX(from: url) {
                diskSlides = parsed
            }
        }

        // 2. Live presenter notes extraction from PowerPoint/Keynote memory (captures unsaved edits & OneDrive/Keynote).
        let liveOutcome = await AppleScriptExecutor.shared.run(buildNotesExportScript(for: app), timeoutSeconds: 12.0)
        var liveSlides: [ImportedPPTSlide] = []
        if case .success(let raw) = liveOutcome {
            liveSlides = parseLiveSlides(raw)
        }

        if !liveSlides.isEmpty {
            let merged = mergeLiveNotes(baseSlides: diskSlides, liveSlides: liveSlides)
            return .success(LinkedDeckFetchResult(snapshot: snapshot, slides: merged, usedLiveMemoryNotes: true))
        }
        if !diskSlides.isEmpty {
            return .success(LinkedDeckFetchResult(snapshot: snapshot, slides: diskSlides, usedLiveMemoryNotes: false))
        }
        if case .failure(let failure) = liveOutcome {
            let errMsg = failure.message
            if errMsg.contains("-1743") || errMsg.lowercased().contains("not authorized") {
                return .failure(CloudFailure(message: "\(app.rawValue) 자동화 권한이 필요합니다. 시스템 설정 → 개인정보 보호 및 보안 → 자동화에서 SpikDoum의 \(app.rawValue) 제어를 허용해주세요."))
            }
            return .failure(CloudFailure(message: "\(app.rawValue) 메모를 가져오지 못했습니다: \(errMsg)"))
        }
        return .failure(CloudFailure(message: "열려 있는 \(app.rawValue) 발표 자료에서 슬라이드를 찾지 못했습니다."))
    }

    // MARK: - Live Presenter Notes Write-Back (SpikDoum Cue Cards -> PowerPoint / Keynote)

    struct SlideNoteUpdate: Equatable, Sendable {
        var slideNumber: Int
        var noteText: String
    }

    struct NotesWriteResult: Equatable, Sendable {
        var appName: String
        var presentationName: String
        var updatedCount: Int
        var totalSlides: Int
    }

    private nonisolated static let writeSlideDelimiter = "<<<SPIK_WRITE_SLIDE>>>"
    private nonisolated static let writeBodyDelimiter = "<<<SPIK_WRITE_BODY>>>"

    nonisolated static func serializeNotesWritePayload(_ updates: [SlideNoteUpdate]) -> String {
        updates
            .filter { $0.slideNumber >= 1 }
            .sorted { $0.slideNumber < $1.slideNumber }
            .map { update in
                let sanitized = update.noteText
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                    .replacingOccurrences(of: writeSlideDelimiter, with: "")
                    .replacingOccurrences(of: writeBodyDelimiter, with: "")
                return "\(update.slideNumber)\(writeBodyDelimiter)\(sanitized)"
            }
            .joined(separator: writeSlideDelimiter)
    }

    nonisolated static func parseNotesWriteOutput(_ raw: String, appName: String) -> NotesWriteResult? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("OK|") else { return nil }
        let parts = trimmed.components(separatedBy: "|")
        guard parts.count >= 3,
              let updated = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              let total = Int(parts[2].trimmingCharacters(in: .whitespaces)) else { return nil }
        let deckName = parts.count >= 4 ? parts[3...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return NotesWriteResult(
            appName: appName,
            presentationName: deckName,
            updatedCount: max(0, updated),
            totalSlides: max(0, total)
        )
    }

    nonisolated static func buildNotesWriteScript(for app: PPTProviderApp = .powerPoint) -> String {
        let helperHandlers = """
        on splitText(theText, delim)
            set oldDelims to AppleScript's text item delimiters
            set AppleScript's text item delimiters to delim
            set parts to text items of theText
            set AppleScript's text item delimiters to oldDelims
            return parts
        end splitText

        on replaceLinefeeds(theText, replacement)
            set oldDelims to AppleScript's text item delimiters
            set AppleScript's text item delimiters to linefeed
            set parts to text items of theText
            set AppleScript's text item delimiters to replacement
            set outText to parts as string
            set AppleScript's text item delimiters to oldDelims
            return outText
        end replaceLinefeeds
        """

        switch app {
        case .powerPoint:
            return """
            \(helperHandlers)

            on run argv
                if (count of argv) < 1 then error "NO_PAYLOAD"
                set payloadPath to item 1 of argv
                set rawPayload to read (POSIX file payloadPath) as «class utf8»
                set slideRecords to my splitText(rawPayload, "\(writeSlideDelimiter)")
                tell application "Microsoft PowerPoint"
                    if (count of presentations) = 0 then error "NO_DECK"
                    set p to active presentation
                    set totalCnt to count of slides of p
                    set deckName to ""
                    try
                        set deckName to name of p as string
                    end try
                    set updatedCnt to 0
                    repeat with rec in slideRecords
                        set recText to rec as string
                        if recText is not "" then
                            set fields to my splitText(recText, "\(writeBodyDelimiter)")
                            if (count of fields) >= 2 then
                                set slideNum to (item 1 of fields) as integer
                                set bodyText to item 2 of fields
                                if slideNum >= 1 and slideNum <= totalCnt then
                                    set sl to slide slideNum of p
                                    set pptNote to my replaceLinefeeds(bodyText, return)
                                    set didWrite to false
                                    try
                                        set content of text range of text frame of place holder 2 of notes page of sl to pptNote
                                        set didWrite to true
                                    end try
                                    if not didWrite then
                                        try
                                            set np to notes page of sl
                                            repeat with nsh in place holders of np
                                                try
                                                    set phType to placeholder type of nsh
                                                    if phType is placeholder type body placeholder then
                                                        set content of text range of text frame of nsh to pptNote
                                                        set didWrite to true
                                                        exit repeat
                                                    end if
                                                end try
                                            end repeat
                                        end try
                                    end if
                                    if didWrite then set updatedCnt to updatedCnt + 1
                                end if
                            end if
                        end if
                    end repeat
                    return "OK|" & (updatedCnt as string) & "|" & (totalCnt as string) & "|" & deckName
                end tell
            end run
            """

        case .keynote:
            return """
            \(helperHandlers)

            on run argv
                if (count of argv) < 1 then error "NO_PAYLOAD"
                set payloadPath to item 1 of argv
                set rawPayload to read (POSIX file payloadPath) as «class utf8»
                set slideRecords to my splitText(rawPayload, "\(writeSlideDelimiter)")
                tell application "Keynote"
                    if (count of documents) = 0 then error "NO_DECK"
                    set doc to front document
                    set totalCnt to count of slides of doc
                    set deckName to ""
                    try
                        set deckName to name of doc as string
                    end try
                    set updatedCnt to 0
                    repeat with rec in slideRecords
                        set recText to rec as string
                        if recText is not "" then
                            set fields to my splitText(recText, "\(writeBodyDelimiter)")
                            if (count of fields) >= 2 then
                                set slideNum to (item 1 of fields) as integer
                                set bodyText to item 2 of fields
                                if slideNum >= 1 and slideNum <= totalCnt then
                                    set presenter notes of slide slideNum of doc to bodyText
                                    set updatedCnt to updatedCnt + 1
                                end if
                            end if
                        end if
                    end repeat
                    return "OK|" & (updatedCnt as string) & "|" & (totalCnt as string) & "|" & deckName
                end tell
            end run
            """
        }
    }

    /// Writes edited cue-card speaker notes directly into the currently open PowerPoint or Keynote deck.
    /// Uses a temporary UTF-8 payload file passed via `argv` to guarantee lossless Unicode (Korean/English/quotes/newlines).
    nonisolated static func writePresentationNotes(
        _ updates: [SlideNoteUpdate],
        preferredSnapshot: PPTSlideSnapshot? = nil
    ) async -> Result<NotesWriteResult, CloudFailure> {
        let validUpdates = updates.filter { $0.slideNumber >= 1 }
        guard !validUpdates.isEmpty else {
            return .failure(CloudFailure(message: "반영할 큐카드 메모가 없습니다."))
        }

        let snapshot: PPTSlideSnapshot
        if let preferredSnapshot {
            snapshot = preferredSnapshot
        } else if let queried = await queryActiveSnapshot() {
            snapshot = queried
        } else {
            return .failure(CloudFailure(message: "열려 있는 Microsoft PowerPoint(또는 Keynote) 발표 자료를 찾지 못했습니다."))
        }

        let app: PPTProviderApp = snapshot.appName.lowercased().contains("keynote") ? .keynote : .powerPoint
        let payload = serializeNotesWritePayload(validUpdates)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("spikdoum-ppt-notes-\(UUID().uuidString).txt")
        do {
            try payload.write(to: tempURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(CloudFailure(message: "노트 임시 파일 생성 실패: \(error.localizedDescription)"))
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let outcome = await AppleScriptExecutor.shared.run(
            buildNotesWriteScript(for: app),
            arguments: [tempURL.path],
            timeoutSeconds: 15.0
        )
        switch outcome {
        case .success(let out):
            if let parsed = parseNotesWriteOutput(out, appName: app.rawValue) {
                return .success(parsed)
            }
            return .failure(CloudFailure(message: "\(app.rawValue) 노트 반영 응답을 해석하지 못했습니다: \(out)"))
        case .failure(let failure):
            let errMsg = failure.message
            if errMsg.contains("NO_DECK") {
                return .failure(CloudFailure(message: "열려 있는 \(app.rawValue) 프레젠테이션 파일이 없습니다."))
            }
            if errMsg.contains("-1743") || errMsg.lowercased().contains("not authorized") {
                return .failure(CloudFailure(message: "\(app.rawValue) 자동화 권한이 필요합니다. 시스템 설정 → 개인정보 보호 및 보안 → 자동화에서 SpikDoum의 \(app.rawValue) 제어를 허용해주세요."))
            }
            return .failure(CloudFailure(message: "\(app.rawValue) 노트 반영 실패: \(errMsg)"))
        }
    }
}
