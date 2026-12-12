import Foundation
import AppKit
import UniformTypeIdentifiers

extension AppModel {
    func isStoryInActiveInterview(_ storyID: UUID) -> Bool {
        activeInterview.storyCards.contains { $0.id == storyID }
    }

    func toggleStoryInActiveInterview(_ item: StoryBankItem) {
        guard current?.archivedAt == nil else { return }
        ensureInterviewSession()
        if isStoryInActiveInterview(item.id) {
            mutateInterview(saveImmediately: true) { session in
                session.storyCards.removeAll { $0.id == item.id }
            }
            presetNotice = "‘\(item.title)’ 스토리를 현재 면접 카드 목록에서 해제했습니다."
        } else {
            let card = item.toInterviewStoryCard()
            mutateInterview(saveImmediately: true) { session in
                if let idx = session.storyCards.firstIndex(where: { $0.id == card.id }) {
                    session.storyCards[idx] = card
                } else {
                    session.storyCards.insert(card, at: 0)
                }
            }
            storyBank.markUsed(item.id)
            presetNotice = "‘\(item.title)’ 스토리를 현재 면접 STAR 카드에 적용했습니다."
        }
    }

    @discardableResult
    func applyStoriesToActiveInterview(_ items: [StoryBankItem]) -> Int {
        guard current?.archivedAt == nil, !items.isEmpty else { return 0 }
        ensureInterviewSession()
        var added = 0
        mutateInterview(saveImmediately: true) { session in
            let existingIDs = Set(session.storyCards.map(\.id))
            for item in items.reversed() {
                guard !existingIDs.contains(item.id) else { continue }
                session.storyCards.insert(item.toInterviewStoryCard(), at: 0)
                added += 1
            }
        }
        for item in items {
            storyBank.markUsed(item.id)
        }
        if added > 0 {
            presetNotice = "스토리 뱅크에서 \(added)개 경험 카드를 현재 면접에 불러왔습니다."
        } else {
            presetNotice = "선택한 스토리가 이미 현재 면접에 모두 적용되어 있습니다."
        }
        return added
    }

    func collectAllConversationStoriesIntoBank() {
        let added = storyBank.collectFromConversations(conversations)
        if added > 0 {
            presetNotice = "이전 대화에서 커스텀 STAR 스토리 \(added)개를 스토리 뱅크에 모았습니다."
        } else {
            presetNotice = "모든 대화의 커스텀 STAR 스토리가 이미 스토리 뱅크에 모여 있습니다."
        }
    }

    func importStoriesFromFile() {
        let panel = NSOpenPanel()
        panel.title = "스토리 뱅크 파일 가져오기 (.md, .txt, .pdf, .docx)"
        panel.prompt = "가져오기"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.plainText, .utf8PlainText, .pdf]
        for ext in ["md", "docx"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.insert(ut, at: 0)
            }
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let extracted = try await Task.detached(priority: .userInitiated) { try KnowledgeBankExtractor.extract(from: url) }.value
                let count = storyBank.importMarkdown(extracted.extractedText)
                if count > 0 {
                    storyBank.lastError = nil
                    presetNotice = "‘\(url.lastPathComponent)’에서 STAR 스토리 \(count)개를 스토리 뱅크에 추가했습니다."
                } else {
                    storyBank.lastError = "파일에서 STAR 형식(`### 제목` + Situation/Task/Action/Result 또는 상황/행동/결과)을 찾지 못했습니다."
                }
            } catch {
                storyBank.lastError = "파일을 읽지 못했습니다: \(error.localizedDescription)"
            }
        }
    }

    func importStoriesFromKnowledgeDocument(_ doc: KnowledgeBankDocument) {
        guard let text = knowledgeBank.readText(for: doc.id), !text.isEmpty else {
            storyBank.lastError = "지식은행 ‘\(doc.title)’ 내용을 읽지 못했습니다."
            return
        }
        let count = storyBank.importMarkdown(text)
        if count > 0 {
            storyBank.lastError = nil
            knowledgeBank.markUsed(doc.id)
            presetNotice = "지식은행 ‘\(doc.title)’에서 STAR 스토리 \(count)개를 스토리 뱅크에 가져왔습니다."
        } else {
            storyBank.lastError = "‘\(doc.title)’에서 STAR 형식(`### 제목` + 상황/행동/결과)을 찾지 못했습니다."
        }
    }

    func exportStoryBankToFile() {
        guard !storyBank.items.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "스토리 뱅크 Markdown 내보내기"
        panel.nameFieldStringValue = "SpikDoum-StoryBank.md"
        if let mdType = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [mdType, .plainText]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let markdown = StoryBankParser.exportMarkdown(items: storyBank.items)
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            presetNotice = "스토리 뱅크 \(storyBank.items.count)개를 ‘\(url.lastPathComponent)’로 내보냈습니다."
        } catch {
            storyBank.lastError = "내보내기 실패: \(error.localizedDescription)"
        }
    }
}
