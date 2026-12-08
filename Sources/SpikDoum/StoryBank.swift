import Foundation
import SwiftUI

/// A reusable STAR story stored in the persistent cross-conversation Story Bank.
struct StoryBankItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var category: InterviewQuestionCategory
    var companyOrProject: String
    var period: String
    var situation: String
    var task: String
    var action: String
    var result: String
    var keyMetrics: String
    var englishPitch: String
    var tags: [String]
    var isPinned: Bool
    var createdAt: Date
    var updatedAt: Date
    var useCount: Int
    var sourceConversationTitle: String?

    init(
        id: UUID = UUID(),
        title: String,
        category: InterviewQuestionCategory = .behavioral,
        companyOrProject: String = "",
        period: String = "",
        situation: String = "",
        task: String = "",
        action: String = "",
        result: String = "",
        keyMetrics: String = "",
        englishPitch: String = "",
        tags: [String] = [],
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        useCount: Int = 0,
        sourceConversationTitle: String? = nil
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.companyOrProject = companyOrProject
        self.period = period
        self.situation = situation
        self.task = task
        self.action = action
        self.result = result
        self.keyMetrics = keyMetrics
        self.englishPitch = englishPitch
        self.tags = tags
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.useCount = useCount
        self.sourceConversationTitle = sourceConversationTitle
    }

    init(from card: InterviewStoryCard, sourceConversationTitle: String? = nil) {
        self.init(
            id: card.id,
            title: card.title,
            category: card.category,
            situation: card.situation,
            task: "",
            action: card.action,
            result: card.result,
            keyMetrics: card.keyMetrics,
            tags: card.tags,
            sourceConversationTitle: sourceConversationTitle
        )
    }

    func toInterviewStoryCard() -> InterviewStoryCard {
        let combinedSituation: String = {
            let s = situation.trimmingCharacters(in: .whitespacesAndNewlines)
            let t = task.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty { return t }
            if t.isEmpty { return s }
            return "\(s) / 과제: \(t)"
        }()
        return InterviewStoryCard(
            id: id,
            title: title,
            category: category,
            situation: combinedSituation,
            action: action,
            result: result,
            keyMetrics: keyMetrics,
            tags: tags,
            usedInInterview: false
        )
    }

    var dedupeKey: String {
        let normTitle = title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let normAction = String(action.prefix(80)).lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return "\(normTitle)|\(normAction)"
    }

    var searchableText: String {
        ([title, companyOrProject, period, situation, task, action, result, keyMetrics, englishPitch, category.label] + tags)
            .joined(separator: " ")
            .lowercased()
    }

    func formattedMarkdown() -> String {
        var lines: [String] = ["### \(title)"]
        var meta: [String] = ["분류: \(category.label)"]
        if !companyOrProject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            meta.append("프로젝트/회사: \(companyOrProject)")
        }
        if !period.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            meta.append("시기: \(period)")
        }
        lines.append("- \(meta.joined(separator: " | "))")
        if !keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **핵심 수치**: \(keyMetrics)")
        }
        if !situation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **Situation (상황)**: \(situation)")
        }
        if !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **Task (과제)**: \(task)")
        }
        if !action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **Action (행동)**: \(action)")
        }
        if !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **Result (결과)**: \(result)")
        }
        if !englishPitch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- **English Pitch**: \(englishPitch)")
        }
        if !tags.isEmpty {
            lines.append("- **Tags**: \(tags.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }
}

enum StoryBankSortMode: String, CaseIterable, Identifiable, Sendable {
    case pinnedAndRecent
    case mostUsed
    case category
    case title

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pinnedAndRecent: return "즐겨찾기·최신순"
        case .mostUsed: return "자주 쓴 순"
        case .category: return "카테고리순"
        case .title: return "제목순"
        }
    }
}

enum StoryBankParser {
    /// Parses STAR stories from Markdown headings (`### Story 1: ...` / `## ...`) with Situation/Task/Action/Result fields.
    static func parse(markdown raw: String) -> [StoryBankItem] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [(title: String, body: [String])] = []
        var currentTitle: String? = nil
        var currentBody: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") {
                if let title = currentTitle {
                    blocks.append((title, currentBody))
                }
                let heading = trimmed
                    .replacingOccurrences(of: #"^#{2,3}\s+"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                currentTitle = heading
                currentBody = []
            } else if currentTitle != nil {
                currentBody.append(line)
            }
        }
        if let title = currentTitle {
            blocks.append((title, currentBody))
        }

        var items: [StoryBankItem] = []
        for block in blocks {
            var situation = ""
            var task = ""
            var action = ""
            var result = ""
            var metrics = ""
            var englishPitch = ""
            var company = ""
            var period = ""
            var tags: [String] = []
            var categoryOverride: InterviewQuestionCategory? = nil
            var looseLines: [String] = []

            for rawLine in block.body {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty else { continue }
                let cleaned = line
                    .replacingOccurrences(of: #"^[-*•]\s+"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: "**", with: "")
                    .trimmingCharacters(in: .whitespaces)

                if let value = extractField(cleaned, prefixes: ["situation (상황):", "situation:", "상황:", "배경:", "s:"]) {
                    situation = appendSegment(situation, value)
                } else if let value = extractField(cleaned, prefixes: ["task (과제):", "task:", "과제:", "목표:", "t:"]) {
                    task = appendSegment(task, value)
                } else if let value = extractField(cleaned, prefixes: ["action (행동):", "action:", "행동:", "해결:", "실행:", "a:"]) {
                    action = appendSegment(action, value)
                } else if let value = extractField(cleaned, prefixes: ["result (결과):", "result:", "결과:", "성과:", "r:"]) {
                    result = appendSegment(result, value)
                } else if let value = extractField(cleaned, prefixes: ["핵심 수치:", "metrics:", "key metrics:", "수치:", "지표:"]) {
                    metrics = appendSegment(metrics, value)
                } else if let value = extractField(cleaned, prefixes: ["english pitch:", "english:", "영어 요약:", "영어:"]) {
                    englishPitch = appendSegment(englishPitch, value)
                } else if let value = extractField(cleaned, prefixes: ["tags:", "keywords:", "태그:", "키워드:"]) {
                    tags.append(contentsOf: value.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                } else if let value = extractField(cleaned, prefixes: ["프로젝트/회사:", "회사:", "company:", "project:"]) {
                    company = value
                } else if let value = extractField(cleaned, prefixes: ["시기:", "기간:", "period:", "date:"]) {
                    period = value
                } else if cleaned.lowercased().hasPrefix("분류:") {
                    let parts = cleaned.components(separatedBy: "|")
                    for part in parts {
                        let p = part.trimmingCharacters(in: .whitespaces)
                        if let catVal = extractField(p, prefixes: ["분류:"]) {
                            categoryOverride = InterviewQuestionCategory.allCases.first { $0.label == catVal }
                        } else if let compVal = extractField(p, prefixes: ["프로젝트/회사:"]) {
                            company = compVal
                        } else if let perVal = extractField(p, prefixes: ["시기:"]) {
                            period = perVal
                        }
                    }
                } else {
                    looseLines.append(cleaned)
                }
            }

            let hasSTAR = !situation.isEmpty || !task.isEmpty || !action.isEmpty || !result.isEmpty
            guard hasSTAR else { continue }
            if action.isEmpty && !looseLines.isEmpty {
                action = looseLines.joined(separator: " ")
            }
            let inferredCat = categoryOverride ?? inferCategory(title: block.title, body: [situation, action, result, tags.joined(separator: " ")].joined(separator: " "))
            items.append(StoryBankItem(
                title: block.title,
                category: inferredCat,
                companyOrProject: company,
                period: period,
                situation: situation,
                task: task,
                action: action,
                result: result,
                keyMetrics: metrics,
                englishPitch: englishPitch,
                tags: Array(Set(tags)).sorted()
            ))
        }
        return items
    }

    static func exportMarkdown(items: [StoryBankItem]) -> String {
        var header = "# 내 STAR 스토리 뱅크 (\(items.count)개)\n\n"
        header += items.map { $0.formattedMarkdown() }.joined(separator: "\n\n---\n\n")
        return header
    }

    private static func extractField(_ line: String, prefixes: [String]) -> String? {
        let lower = line.lowercased()
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let value = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    private static func appendSegment(_ base: String, _ added: String) -> String {
        base.isEmpty ? added : "\(base) \(added)"
    }

    private static func inferCategory(title: String, body: String) -> InterviewQuestionCategory {
        let combined = "\(title) \(body)".lowercased()
        if ["갈등", "실패", "장애", "충돌", "약점", "conflict", "failure", "mistake", "wrong", "disagree"].contains(where: { combined.contains($0) }) {
            return .challenge
        }
        if ["아키텍처", "설계", "최적화", "latency", "scale", "system", "database", "algorithm", "성능", "인프라"].contains(where: { combined.contains($0) }) {
            return .technical
        }
        if ["지원동기", "회사", "왜 ", "why ", "motivation", "culture", "vision"].contains(where: { combined.contains($0) }) {
            return .motivation
        }
        if ["자기소개", "강점", "intro", "background", "about me"].contains(where: { combined.contains($0) }) {
            return .intro
        }
        return .behavioral
    }
}

/// Persistent cross-conversation STAR Story Bank stored under `~/Library/Application Support/SpikDoum/StoryBank/`.
@MainActor
final class StoryBankStore: ObservableObject {
    @Published private(set) var items: [StoryBankItem] = []
    @Published var lastError: String? = nil

    let baseDirectory: URL
    private let fileURL: URL
    private let fileManager: FileManager

    private static let starterTitles: Set<String> = Set(
        InterviewStoryCard.starterCards.map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    )
    private static let starterSituations: Set<String> = Set(
        InterviewStoryCard.starterCards.map { $0.situation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    )

    init(
        baseDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        let root = baseDirectory ?? AppStorageMigration.appSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("StoryBank", isDirectory: true)
        self.baseDirectory = root
        self.fileURL = root.appendingPathComponent("stories.json")
        load()
    }

    func load() {
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            guard fileManager.fileExists(atPath: fileURL.path) else {
                items = []
                return
            }
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([StoryBankItem].self, from: data)
            items = Self.sort(decoded, by: .pinnedAndRecent)
            lastError = nil
        } catch {
            lastError = "스토리 뱅크를 불러오지 못했습니다: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func upsert(_ item: StoryBankItem) -> StoryBankItem {
        var next = item
        next.updatedAt = Date()
        next.tags = Self.cleanTags(item.tags)

        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            next.createdAt = items[idx].createdAt
            next.useCount = max(items[idx].useCount, item.useCount)
            items[idx] = next
        } else if let dupIdx = items.firstIndex(where: { $0.dedupeKey == next.dedupeKey && !next.dedupeKey.isEmpty }) {
            var merged = items[dupIdx]
            merged.title = next.title
            merged.category = next.category
            if !next.companyOrProject.isEmpty { merged.companyOrProject = next.companyOrProject }
            if !next.period.isEmpty { merged.period = next.period }
            if !next.situation.isEmpty { merged.situation = next.situation }
            if !next.task.isEmpty { merged.task = next.task }
            if !next.action.isEmpty { merged.action = next.action }
            if !next.result.isEmpty { merged.result = next.result }
            if !next.keyMetrics.isEmpty { merged.keyMetrics = next.keyMetrics }
            if !next.englishPitch.isEmpty { merged.englishPitch = next.englishPitch }
            merged.tags = Self.cleanTags(merged.tags + next.tags)
            merged.updatedAt = Date()
            items[dupIdx] = merged
            next = merged
        } else {
            items.insert(next, at: 0)
        }
        items = Self.sort(items, by: .pinnedAndRecent)
        persist()
        return next
    }

    /// Syncs a custom STAR story card created/edited in an interview session into the persistent Story Bank.
    func syncFromInterviewCard(_ card: InterviewStoryCard, conversationTitle: String?) {
        guard !Self.isUneditedStarterCard(card) else { return }
        if let idx = items.firstIndex(where: { $0.id == card.id }) {
            var updated = items[idx]
            updated.title = card.title
            updated.category = card.category
            updated.situation = card.situation
            updated.action = card.action
            updated.result = card.result
            updated.keyMetrics = card.keyMetrics
            updated.tags = Self.cleanTags(card.tags)
            updated.updatedAt = Date()
            items[idx] = updated
            items = Self.sort(items, by: .pinnedAndRecent)
            persist()
        } else {
            _ = upsert(StoryBankItem(from: card, sourceConversationTitle: conversationTitle))
        }
    }

    /// Scans all conversations and gathers every custom STAR story card into the unified Story Bank without duplicates.
    @discardableResult
    func collectFromConversations(_ conversations: [Conversation]) -> Int {
        var addedCount = 0
        let existingKeys = Set(items.map(\.dedupeKey))
        var seenKeys = existingKeys
        let existingIDs = Set(items.map(\.id))

        for convo in conversations {
            guard let cards = convo.interview?.storyCards else { continue }
            for card in cards {
                guard !Self.isUneditedStarterCard(card) else { continue }
                let candidate = StoryBankItem(from: card, sourceConversationTitle: convo.title)
                if existingIDs.contains(candidate.id) || seenKeys.contains(candidate.dedupeKey) {
                    continue
                }
                seenKeys.insert(candidate.dedupeKey)
                items.append(candidate)
                addedCount += 1
            }
        }
        if addedCount > 0 {
            items = Self.sort(items, by: .pinnedAndRecent)
            persist()
        }
        return addedCount
    }

    @discardableResult
    func importMarkdown(_ rawText: String) -> Int {
        let parsed = StoryBankParser.parse(markdown: rawText)
        guard !parsed.isEmpty else { return 0 }
        let before = items.count
        for item in parsed {
            _ = upsert(item)
        }
        return max(parsed.count, items.count - before)
    }

    func togglePin(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle()
        items = Self.sort(items, by: .pinnedAndRecent)
        persist()
    }

    func markUsed(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].useCount += 1
        items[idx].updatedAt = Date()
        persist()
    }

    func delete(_ id: UUID) {
        let before = items.count
        items.removeAll { $0.id == id }
        if items.count != before {
            persist()
        }
    }

    func sortedItems(by mode: StoryBankSortMode) -> [StoryBankItem] {
        Self.sort(items, by: mode)
    }

    func categoryCounts() -> [(category: InterviewQuestionCategory, count: Int)] {
        InterviewQuestionCategory.allCases.compactMap { cat in
            let count = items.filter { $0.category == cat }.count
            return count > 0 ? (cat, count) : nil
        }
    }

    static func isUneditedStarterCard(_ card: InterviewStoryCard) -> Bool {
        let normTitle = card.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normSit = card.situation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return starterTitles.contains(normTitle) && starterSituations.contains(normSit)
    }

    private static func cleanTags(_ raw: [String]) -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for tag in raw {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    private static func sort(_ list: [StoryBankItem], by mode: StoryBankSortMode) -> [StoryBankItem] {
        list.sorted { lhs, rhs in
            switch mode {
            case .pinnedAndRecent:
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .mostUsed:
                if lhs.useCount != rhs.useCount { return lhs.useCount > rhs.useCount }
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.updatedAt > rhs.updatedAt
            case .category:
                let lc = InterviewQuestionCategory.allCases.firstIndex(of: lhs.category) ?? 99
                let rc = InterviewQuestionCategory.allCases.firstIndex(of: rhs.category) ?? 99
                if lc != rc { return lc < rc }
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .title:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private func persist() {
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(items)
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = "스토리 뱅크 저장 실패: \(error.localizedDescription)"
        }
    }
}
