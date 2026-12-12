import Foundation
import SwiftUI
import AppKit
import CryptoKit
import PDFKit
import UniformTypeIdentifiers

enum KnowledgeBankCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case interviewAnswers
    case resume
    case presentation
    case meetingDoc
    case studyNote
    case general

    var id: String { rawValue }

    var label: String {
        switch self {
        case .interviewAnswers: return "면접 답변"
        case .resume: return "이력서·경력"
        case .presentation: return "발표 PPTX"
        case .meetingDoc: return "회의·문서"
        case .studyNote: return "학습·자료"
        case .general: return "일반 자료"
        }
    }

    var icon: String {
        switch self {
        case .interviewAnswers: return "text.book.closed.fill"
        case .resume: return "person.text.rectangle.fill"
        case .presentation: return "play.rectangle.on.rectangle.fill"
        case .meetingDoc: return "doc.text.fill"
        case .studyNote: return "graduationcap.fill"
        case .general: return "folder.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .interviewAnswers: return .orange
        case .resume: return .indigo
        case .presentation: return .purple
        case .meetingDoc: return .teal
        case .studyNote: return .blue
        case .general: return .secondary
        }
    }
}

struct KnowledgeBankDocument: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var originalFileName: String
    var fileExtension: String
    var storedFileName: String
    var extractedTextFileName: String
    var contentHash: String
    var fileSizeBytes: Int64
    var characterCount: Int
    var preview: String
    var category: KnowledgeBankCategory
    var tags: [String]
    var isPinned: Bool
    var createdAt: Date
    var lastUsedAt: Date?
    var useCount: Int
    var preparedAnswerCount: Int
    var slideCount: Int

    var displayExtension: String {
        let ext = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return ext.isEmpty ? "TXT" : ext
    }

    var isPPTX: Bool {
        fileExtension.lowercased() == "pptx"
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: max(0, fileSizeBytes), countStyle: .file)
    }

    init(
        id: UUID = UUID(),
        title: String,
        originalFileName: String,
        fileExtension: String,
        storedFileName: String,
        extractedTextFileName: String,
        contentHash: String,
        fileSizeBytes: Int64,
        characterCount: Int,
        preview: String,
        category: KnowledgeBankCategory,
        tags: [String] = [],
        isPinned: Bool = false,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil,
        useCount: Int = 0,
        preparedAnswerCount: Int = 0,
        slideCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.originalFileName = originalFileName
        self.fileExtension = fileExtension
        self.storedFileName = storedFileName
        self.extractedTextFileName = extractedTextFileName
        self.contentHash = contentHash
        self.fileSizeBytes = fileSizeBytes
        self.characterCount = characterCount
        self.preview = preview
        self.category = category
        self.tags = tags
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.useCount = useCount
        self.preparedAnswerCount = preparedAnswerCount
        self.slideCount = slideCount
    }
}

struct KnowledgeBankExtractionResult: Sendable {
    var extractedText: String
    var suggestedCategory: KnowledgeBankCategory
    var preparedAnswerCount: Int
    var slideCount: Int
}

enum KnowledgeBankExtractor {
    static let supportedExtensions: Set<String> = [
        "md", "markdown", "txt", "pdf", "pptx", "docx", "rtf", "csv", "json", "yaml", "yml"
    ]

    static var allowedContentTypes: [UTType] {
        var types: [UTType] = [.plainText, .utf8PlainText, .pdf, .rtf, .commaSeparatedText, .json]
        for ext in ["md", "markdown", "pptx", "docx", "yaml", "yml"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.append(ut)
            }
        }
        return types
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func extract(from url: URL, originalName: String? = nil) throws -> KnowledgeBankExtractionResult {
        let ext = url.pathExtension.lowercased()
        var text = ""
        var slideCount = 0

        switch ext {
        case "pdf":
            text = extractPDFText(from: url)
        case "pptx":
            let slides = try PPTXSlideImporter.importPPTX(from: url)
            slideCount = slides.count
            text = PPTXSlideImporter.formatAsCueCardMarkdown(slides: slides, totalMinutes: max(5, slides.count * 2))
        case "docx":
            text = extractDocxText(from: url)
        case "rtf":
            text = extractRTFText(from: url)
        default:
            text = try readPlainText(from: url)
        }

        let cleaned = normalizeExtractedText(text)
        let parsedAnswers = InterviewPreparedAnswerParser.parse(cleaned).answers.count
        let suggested = inferCategory(
            fileName: originalName ?? url.lastPathComponent,
            fileExtension: ext,
            text: cleaned,
            preparedAnswerCount: parsedAnswers,
            slideCount: slideCount
        )
        return KnowledgeBankExtractionResult(
            extractedText: cleaned,
            suggestedCategory: suggested,
            preparedAnswerCount: parsedAnswers,
            slideCount: slideCount
        )
    }

    static func analyzeText(
        _ rawText: String,
        fileName: String,
        fileExtension: String
    ) -> KnowledgeBankExtractionResult {
        let cleaned = normalizeExtractedText(rawText)
        let parsedAnswers = InterviewPreparedAnswerParser.parse(cleaned).answers.count
        let suggested = inferCategory(
            fileName: fileName,
            fileExtension: fileExtension.lowercased(),
            text: cleaned,
            preparedAnswerCount: parsedAnswers,
            slideCount: 0
        )
        return KnowledgeBankExtractionResult(
            extractedText: cleaned,
            suggestedCategory: suggested,
            preparedAnswerCount: parsedAnswers,
            slideCount: 0
        )
    }

    static func makePreview(from text: String, maxLength: Int = 240) -> String {
        let compact = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard compact.count > maxLength else { return compact }
        return String(compact.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    static func inferCategory(
        fileName: String,
        fileExtension: String,
        text: String,
        preparedAnswerCount: Int,
        slideCount: Int
    ) -> KnowledgeBankCategory {
        let lowerName = fileName.lowercased()
        let lowerHead = String(text.prefix(1200)).lowercased()

        if fileExtension == "pptx" || slideCount > 0 {
            return .presentation
        }
        if preparedAnswerCount >= 2 {
            return .interviewAnswers
        }
        let resumeSignals = ["resume", "curriculum vitae", "cv", "이력서", "경력기술서", "경력 요약", "work experience", "education"]
        if resumeSignals.contains(where: { lowerName.contains($0) || lowerHead.contains($0) }) {
            return .resume
        }
        let interviewSignals = ["interview", "면접", "인터뷰", "예상 질문", "star", "모범 답변", "답변 가이드"]
        if interviewSignals.contains(where: { lowerName.contains($0) || lowerHead.contains($0) }) {
            return .interviewAnswers
        }
        let presentationSignals = ["발표", "프레젠테이션", "키노트", "slide", "deck", "pitch", "큐카드"]
        if presentationSignals.contains(where: { lowerName.contains($0) }) {
            return .presentation
        }
        let studySignals = ["강의", "논문", "학습", "수업", "lecture", "paper", "study", "course", "tutorial"]
        if studySignals.contains(where: { lowerName.contains($0) }) {
            return .studyNote
        }
        let meetingSignals = ["회의", "미팅", "기획", "prd", "spec", "rfc", "agenda", "meeting", "proposal", "제안서"]
        if meetingSignals.contains(where: { lowerName.contains($0) || lowerHead.contains($0) }) {
            return .meetingDoc
        }
        return .general
    }

    private static func readPlainText(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        if let eucKR = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))) {
            return eucKR
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func extractPDFText(from url: URL) -> String {
        guard let pdf = PDFDocument(url: url) else { return "" }
        var pages: [String] = []
        let count = pdf.pageCount
        for idx in 0..<count {
            guard let pageText = pdf.page(at: idx)?.string?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !pageText.isEmpty else { continue }
            if count > 1 {
                pages.append("[Page \(idx + 1)]\n\(pageText)")
            } else {
                pages.append(pageText)
            }
        }
        return pages.joined(separator: "\n\n")
    }

    private static func extractDocxText(from url: URL) -> String {
        if let attr = try? NSAttributedString(
            url: url,
            options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
            documentAttributes: nil
        ) {
            let str = attr.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !str.isEmpty { return str }
        }
        // Fallback: unzip word/document.xml and strip XML tags
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, "word/document.xml"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let xml = String(data: data, encoding: .utf8) else { return "" }
            let withBreaks = xml.replacingOccurrences(of: "</w:p>", with: "\n")
            let stripped = withBreaks.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            return decodeXMLEntities(stripped)
        } catch {
            return ""
        }
    }

    private static func extractRTFText(from url: URL) -> String {
        if let attr = try? NSAttributedString(
            url: url,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) {
            return attr.string
        }
        return (try? readPlainText(from: url)) ?? ""
    }

    private static func decodeXMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    private static func normalizeExtractedText(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Persistent reusable file & reference library stored under `~/Library/Application Support/SpikDoum/KnowledgeBank/`.
/// Keeps original attached files safely archived alongside extracted text so any file can be reused
/// across conversations, Interview Mode, Presentation Mode, and AI coaching without re-uploading.
@MainActor
final class KnowledgeBankStore: ObservableObject {
    @Published private(set) var documents: [KnowledgeBankDocument] = []
    @Published var lastError: String? = nil

    let baseDirectory: URL
    private let filesDirectory: URL
    private let textsDirectory: URL
    private let indexFileURL: URL
    private let fileManager: FileManager
    private var indexUnreadable = false
    private var textCache: [UUID: String] = [:]

    init(
        baseDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        let root = baseDirectory ?? AppStorageMigration.appSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("KnowledgeBank", isDirectory: true)
        self.baseDirectory = root
        self.filesDirectory = root.appendingPathComponent("Files", isDirectory: true)
        self.textsDirectory = root.appendingPathComponent("Texts", isDirectory: true)
        self.indexFileURL = root.appendingPathComponent("index.json")
        load()
    }

    func load() {
        do {
            indexUnreadable = false
            try ensureDirectories()
            guard fileManager.fileExists(atPath: indexFileURL.path) else {
                documents = []
                return
            }
            let data = try Data(contentsOf: indexFileURL)
            let decoded = try JSONDecoder().decode([KnowledgeBankDocument].self, from: data)
            documents = Self.sorted(decoded)
            lastError = nil
        } catch {
            indexUnreadable = true
            lastError = "지식은행 목록을 불러오지 못했습니다: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func addFile(
        from sourceURL: URL,
        preferredCategory: KnowledgeBankCategory? = nil,
        tags: [String] = []
    ) async throws -> (document: KnowledgeBankDocument, wasDuplicate: Bool) {
        try ensureDirectories()
        let id = UUID()
        let rawExt = sourceURL.pathExtension.lowercased()
        let safeExt = rawExt.isEmpty ? "txt" : rawExt
        let storedFileName = "\(id.uuidString).\(safeExt)"
        let textFileName = "\(id.uuidString).txt"

        let destFileURL = filesDirectory.appendingPathComponent(storedFileName)
        let destTextURL = textsDirectory.appendingPathComponent(textFileName)
        var committed = false
        defer {
            if !committed {
                try? fileManager.removeItem(at: destFileURL)
                try? fileManager.removeItem(at: destTextURL)
            }
        }
        let worker = Task.detached(priority: .userInitiated) {
            let limit = 100 * 1024 * 1024
            let sizeError = CloudFailure(message: "100 MiB 이하의 일반 파일을 선택하세요.")
            let attributes = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let size = attributes[.size] as? NSNumber, size.int64Value <= Int64(limit) else {
                throw sizeError
            }
            try Task.checkCancellation()
            let handle = try FileHandle(forReadingFrom: sourceURL)
            defer { try? handle.close() }
            var raw = Data()
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try Task.checkCancellation()
                guard raw.count + chunk.count <= limit else { throw sizeError }
                raw.append(chunk)
            }
            let hash = KnowledgeBankExtractor.sha256Hex(of: raw)
            try raw.write(to: destFileURL, options: .atomic)
            try Task.checkCancellation()
            let result = try KnowledgeBankExtractor.extract(from: destFileURL, originalName: sourceURL.lastPathComponent)
            try Task.checkCancellation()
            try Data(result.extractedText.utf8).write(to: destTextURL, options: .atomic)
            return (hash, raw.count, result)
        }
        let (hash, byteCount, extracted) = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: { worker.cancel() }
        try Task.checkCancellation()

        if let existingIdx = documents.firstIndex(where: { $0.contentHash == hash }) {
            var existing = documents[existingIdx]
            existing.lastUsedAt = Date()
            existing.useCount += 1
            if let preferredCategory, existing.category == .general {
                existing.category = preferredCategory
            }
            if !tags.isEmpty {
                let mergedTags = Array(Set(existing.tags + tags)).sorted()
                existing.tags = mergedTags
            }
            var next = documents
            next[existingIdx] = existing
            try commit(next)
            return (existing, true)
        }

        let baseTitle = sourceURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = baseTitle.isEmpty ? sourceURL.lastPathComponent : baseTitle

        let doc = KnowledgeBankDocument(
            id: id,
            title: displayTitle,
            originalFileName: sourceURL.lastPathComponent,
            fileExtension: safeExt,
            storedFileName: storedFileName,
            extractedTextFileName: textFileName,
            contentHash: hash,
            fileSizeBytes: Int64(byteCount),
            characterCount: extracted.extractedText.count,
            preview: KnowledgeBankExtractor.makePreview(from: extracted.extractedText),
            category: preferredCategory ?? extracted.suggestedCategory,
            tags: Self.cleanTags(tags),
            isPinned: false,
            createdAt: Date(),
            lastUsedAt: Date(),
            useCount: 1,
            preparedAnswerCount: extracted.preparedAnswerCount,
            slideCount: extracted.slideCount
        )
        try commit(documents + [doc])
        committed = true
        textCache[id] = extracted.extractedText
        return (doc, false)
    }

    @discardableResult
    func addTextNote(
        title: String,
        text rawText: String,
        fileExtension: String = "md",
        preferredCategory: KnowledgeBankCategory? = nil,
        tags: [String] = []
    ) throws -> (document: KnowledgeBankDocument, wasDuplicate: Bool) {
        try ensureDirectories()
        let cleanedText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(cleanedText.utf8)
        let hash = KnowledgeBankExtractor.sha256Hex(of: data)

        if let existingIdx = documents.firstIndex(where: { $0.contentHash == hash }) {
            var existing = documents[existingIdx]
            existing.lastUsedAt = Date()
            existing.useCount += 1
            var next = documents
            next[existingIdx] = existing
            try commit(next)
            return (existing, true)
        }

        let safeExt = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ext = safeExt.isEmpty ? "md" : safeExt
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleanTitle.isEmpty ? "새 지식 메모" : cleanTitle
        let originalFileName = finalTitle.lowercased().hasSuffix(".\(ext)") ? finalTitle : "\(finalTitle).\(ext)"

        let analysis = KnowledgeBankExtractor.analyzeText(cleanedText, fileName: originalFileName, fileExtension: ext)
        let id = UUID()
        let storedFileName = "\(id.uuidString).\(ext)"
        let textFileName = "\(id.uuidString).txt"

        var committed = false
        defer {
            if !committed {
                try? fileManager.removeItem(at: filesDirectory.appendingPathComponent(storedFileName))
                try? fileManager.removeItem(at: textsDirectory.appendingPathComponent(textFileName))
            }
        }
        try data.write(to: filesDirectory.appendingPathComponent(storedFileName), options: .atomic)
        try Data(analysis.extractedText.utf8).write(to: textsDirectory.appendingPathComponent(textFileName), options: .atomic)

        let doc = KnowledgeBankDocument(
            id: id,
            title: finalTitle,
            originalFileName: originalFileName,
            fileExtension: ext,
            storedFileName: storedFileName,
            extractedTextFileName: textFileName,
            contentHash: hash,
            fileSizeBytes: Int64(data.count),
            characterCount: analysis.extractedText.count,
            preview: KnowledgeBankExtractor.makePreview(from: analysis.extractedText),
            category: preferredCategory ?? analysis.suggestedCategory,
            tags: Self.cleanTags(tags),
            isPinned: false,
            createdAt: Date(),
            lastUsedAt: Date(),
            useCount: 1,
            preparedAnswerCount: analysis.preparedAnswerCount,
            slideCount: 0
        )
        try commit(documents + [doc])
        committed = true
        textCache[id] = analysis.extractedText
        return (doc, false)
    }

    func document(for id: UUID) -> KnowledgeBankDocument? {
        documents.first { $0.id == id }
    }

    func storedFileURL(for doc: KnowledgeBankDocument) -> URL {
        filesDirectory.appendingPathComponent(doc.storedFileName)
    }

    func readText(for id: UUID) -> String? {
        if let cached = textCache[id] { return cached }
        guard let doc = document(for: id) else { return nil }
        let url = textsDirectory.appendingPathComponent(doc.extractedTextFileName)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        textCache[id] = text
        return text
    }

    func updateMetadata(
        id: UUID,
        title: String? = nil,
        category: KnowledgeBankCategory? = nil,
        tags: [String]? = nil,
        isPinned: Bool? = nil
    ) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        var next = documents
        if let title {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { next[idx].title = trimmed }
        }
        if let category {
            next[idx].category = category
        }
        if let tags {
            next[idx].tags = Self.cleanTags(tags)
        }
        if let isPinned {
            next[idx].isPinned = isPinned
        }
        do { try commit(next) } catch { return }
    }

    func updateText(id: UUID, newText rawText: String) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(cleaned.utf8)
        let doc = documents[idx]
        var next = documents
        let original = storedFileURL(for: doc)
        let textFile = textsDirectory.appendingPathComponent(doc.extractedTextFileName)
        var rollback: [(URL, Data)] = []
        func replace(_ url: URL) throws {
            rollback.append((url, try Data(contentsOf: url)))
            try data.write(to: url, options: .atomic)
        }
        do {
            try ensureDirectories()
            try replace(textFile)
            if ["md", "markdown", "txt", "csv", "json", "yaml", "yml"].contains(doc.fileExtension.lowercased()) {
                try replace(original)
                next[idx].fileSizeBytes = Int64(data.count)
                next[idx].contentHash = KnowledgeBankExtractor.sha256Hex(of: data)
            }
            next[idx].characterCount = cleaned.count
            next[idx].preview = KnowledgeBankExtractor.makePreview(from: cleaned)
            next[idx].preparedAnswerCount = InterviewPreparedAnswerParser.parse(cleaned).answers.count
            try commit(next)
            textCache[id] = cleaned
        } catch {
            for (url, bytes) in rollback { try? bytes.write(to: url, options: .atomic) }
            lastError = "문서 내용을 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    func markUsed(_ id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        var next = documents
        next[idx].useCount += 1
        next[idx].lastUsedAt = Date()
        do { try commit(next) } catch { return }
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        guard let removed = document(for: id) else { return false }
        do { try commit(documents.filter { $0.id != id }) } catch { return false }
        textCache.removeValue(forKey: id)
        for url in [storedFileURL(for: removed), textsDirectory.appendingPathComponent(removed.extractedTextFileName)] {
            do { try fileManager.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile { continue }
            catch { lastError = "파일 삭제 실패: \(url.path)" }
        }
        return true
    }

    /// Selects the most relevant excerpts from linked Knowledge Bank documents for AI coaching & interview prompts.
    func buildReferenceContext(
        for documentIDs: [UUID],
        query: String,
        maxCharacters: Int = 2200
    ) -> String {
        guard !documentIDs.isEmpty, maxCharacters > 120 else { return "" }
        let linkedDocs = documentIDs.compactMap { document(for: $0) }
        guard !linkedDocs.isEmpty else { return "" }

        let queryTokens = Self.tokenize(query)
        let perDocBudget = max(350, maxCharacters / linkedDocs.count)
        var sections: [String] = []
        var usedChars = 0

        for doc in linkedDocs {
            guard usedChars < maxCharacters else { break }
            guard let fullText = readText(for: doc.id), !fullText.isEmpty else { continue }
            let remaining = maxCharacters - usedChars
            let budget = min(perDocBudget, remaining)
            let excerpt = Self.bestExcerpt(from: fullText, queryTokens: queryTokens, maxCharacters: budget)
            guard !excerpt.isEmpty else { continue }
            let section = "[\(doc.title) · \(doc.category.label)]\n\(excerpt)"
            sections.append(section)
            usedChars += section.count + 2
        }

        return sections.joined(separator: "\n\n")
    }

    static func bestExcerpt(from text: String, queryTokens: Set<String>, maxCharacters: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxCharacters else { return trimmed }

        let paragraphs = trimmed
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !queryTokens.isEmpty, paragraphs.count > 1 else {
            return String(trimmed.prefix(maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let scored: [(index: Int, score: Int, text: String)] = paragraphs.enumerated().map { idx, para in
            let paraTokens = tokenize(para)
            let overlap = paraTokens.intersection(queryTokens).count
            let bonus = idx == 0 ? 1 : 0
            return (idx, overlap * 3 + bonus, para)
        }

        let topRanked = scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.index < rhs.index
            }

        var chosenIndices: [Int] = []
        var total = 0
        for item in topRanked {
            let cost = item.text.count + 2
            if total + cost <= maxCharacters || chosenIndices.isEmpty {
                chosenIndices.append(item.index)
                total += cost
            }
            if total >= maxCharacters { break }
        }

        let ordered = chosenIndices.sorted().map { paragraphs[$0] }.joined(separator: "\n\n")
        if ordered.count <= maxCharacters { return ordered }
        return String(ordered.prefix(maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tokenize(_ text: String) -> Set<String> {
        let parts = text
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        return Set(parts)
    }

    private static func cleanTags(_ raw: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for tag in raw {
            let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                result.append(cleaned)
            }
        }
        return result
    }

    private static func sorted(_ docs: [KnowledgeBankDocument]) -> [KnowledgeBankDocument] {
        docs.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            let lDate = lhs.lastUsedAt ?? lhs.createdAt
            let rDate = rhs.lastUsedAt ?? rhs.createdAt
            if lDate != rDate { return lDate > rDate }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: textsDirectory, withIntermediateDirectories: true)
    }

    private func commit(_ proposed: [KnowledgeBankDocument]) throws {
        do {
            try ensureDirectories()
            guard !indexUnreadable else { throw CloudFailure(message: "기존 목록을 읽지 못해 덮어쓰기를 중단했습니다.") }
            let next = Self.sorted(proposed)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(next)
            try data.write(to: indexFileURL, options: .atomic)
            documents = next
            lastError = nil
        } catch {
            lastError = "지식은행 저장 실패: \(error.localizedDescription)"
            throw error
        }
    }
}
