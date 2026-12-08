import Foundation
import AppKit
import UniformTypeIdentifiers

extension AppModel {
    var linkedKnowledgeDocumentIDs: [UUID] {
        current?.knowledgeDocumentIDs ?? []
    }

    var linkedKnowledgeDocuments: [KnowledgeBankDocument] {
        linkedKnowledgeDocumentIDs.compactMap { knowledgeBank.document(for: $0) }
    }

    func isKnowledgeDocumentLinked(_ documentID: UUID) -> Bool {
        linkedKnowledgeDocumentIDs.contains(documentID)
    }

    func linkKnowledgeDocument(_ documentID: UUID, markUsed: Bool = true) {
        guard let idx = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[idx].archivedAt == nil,
              knowledgeBank.document(for: documentID) != nil else { return }
        var ids = conversations[idx].knowledgeDocumentIDs ?? []
        if !ids.contains(documentID) {
            ids.append(documentID)
            conversations[idx].knowledgeDocumentIDs = ids
            save()
        }
        if markUsed {
            knowledgeBank.markUsed(documentID)
        }
    }

    func unlinkKnowledgeDocument(_ documentID: UUID) {
        guard let idx = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[idx].archivedAt == nil else { return }
        var ids = conversations[idx].knowledgeDocumentIDs ?? []
        let before = ids.count
        ids.removeAll { $0 == documentID }
        guard ids.count != before else { return }
        conversations[idx].knowledgeDocumentIDs = ids.isEmpty ? nil : ids
        save()
    }

    func toggleKnowledgeDocumentLink(_ documentID: UUID) {
        if isKnowledgeDocumentLinked(documentID) {
            unlinkKnowledgeDocument(documentID)
        } else {
            linkKnowledgeDocument(documentID)
        }
    }

    func deleteKnowledgeDocument(_ documentID: UUID) {
        for idx in conversations.indices {
            if var ids = conversations[idx].knowledgeDocumentIDs {
                let before = ids.count
                ids.removeAll { $0 == documentID }
                if ids.count != before {
                    conversations[idx].knowledgeDocumentIDs = ids.isEmpty ? nil : ids
                }
            }
        }
        knowledgeBank.delete(documentID)
        save()
    }

    /// Archives an uploaded file into the Knowledge Bank (deduplicated by SHA-256) and optionally links it to the active conversation.
    @discardableResult
    func registerFileInKnowledgeBank(
        from url: URL,
        preferredCategory: KnowledgeBankCategory? = nil,
        autoLink: Bool = true
    ) -> KnowledgeBankDocument? {
        do {
            let result = try knowledgeBank.addFile(from: url, preferredCategory: preferredCategory)
            if autoLink {
                linkKnowledgeDocument(result.document.id, markUsed: false)
            }
            return result.document
        } catch {
            knowledgeBank.lastError = "‘\(url.lastPathComponent)’ 저장 실패: \(error.localizedDescription)"
            return nil
        }
    }

    /// Archives pasted markdown/text into the Knowledge Bank (deduplicated by content hash) and links it.
    @discardableResult
    func registerTextInKnowledgeBank(
        title: String,
        text: String,
        fileExtension: String = "md",
        preferredCategory: KnowledgeBankCategory? = nil,
        autoLink: Bool = true
    ) -> KnowledgeBankDocument? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        do {
            let result = try knowledgeBank.addTextNote(
                title: title,
                text: cleaned,
                fileExtension: fileExtension,
                preferredCategory: preferredCategory
            )
            if autoLink {
                linkKnowledgeDocument(result.document.id, markUsed: false)
            }
            return result.document
        } catch {
            knowledgeBank.lastError = "메모 저장 실패: \(error.localizedDescription)"
            return nil
        }
    }

    /// Opens a multi-select file dialog to import reusable files into the Knowledge Bank.
    @discardableResult
    func importFilesIntoKnowledgeBank(autoLinkToCurrent: Bool = true) -> [KnowledgeBankDocument] {
        let panel = NSOpenPanel()
        panel.title = "지식은행에 재활용할 파일 추가 (.md, .txt, .pdf, .pptx, .docx 등)"
        panel.prompt = "지식은행에 추가"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = KnowledgeBankExtractor.allowedContentTypes
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return [] }
        return importDroppedURLsIntoKnowledgeBank(panel.urls, autoLinkToCurrent: autoLinkToCurrent)
    }

    @discardableResult
    func importDroppedURLsIntoKnowledgeBank(
        _ urls: [URL],
        autoLinkToCurrent: Bool = true
    ) -> [KnowledgeBankDocument] {
        var added: [KnowledgeBankDocument] = []
        var duplicateCount = 0
        var failures: [String] = []
        for url in urls {
            do {
                let result = try knowledgeBank.addFile(from: url)
                if result.wasDuplicate { duplicateCount += 1 }
                added.append(result.document)
                if autoLinkToCurrent {
                    linkKnowledgeDocument(result.document.id, markUsed: false)
                }
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            knowledgeBank.lastError = failures.joined(separator: "\n")
        } else {
            knowledgeBank.lastError = nil
        }
        if !added.isEmpty {
            if added.count == 1, let first = added.first {
                presetNotice = duplicateCount > 0
                    ? "지식은행에 이미 보관된 ‘\(first.title)’ 파일을 재활용 연결했습니다."
                    : "‘\(first.title)’ 파일을 지식은행에 보관\(autoLinkToCurrent ? "하고 현재 대화에 연결" : "")했습니다."
            } else {
                presetNotice = "지식은행에 \(added.count)개 파일을 추가\(autoLinkToCurrent ? "하고 현재 대화에 연결" : "")했습니다."
            }
        }
        return added
    }

    /// Reuses a stored Knowledge Bank document as Interview Mode Prepared Answers without re-uploading.
    @discardableResult
    func applyKnowledgeDocumentAsInterviewAnswers(
        _ doc: KnowledgeBankDocument,
        replaceExisting: Bool = true
    ) -> Int {
        guard let text = knowledgeBank.readText(for: doc.id), !text.isEmpty else {
            interviewError = "지식은행에서 ‘\(doc.title)’ 내용을 읽지 못했습니다."
            return 0
        }
        let count = importInterviewPreparedAnswers(
            fromMarkdown: text,
            sourceName: doc.title,
            replaceExisting: replaceExisting,
            archiveToKnowledgeBank: false
        )
        if count > 0 {
            linkKnowledgeDocument(doc.id, markUsed: true)
            if perspective != .interview {
                switchPerspective(.interview)
            }
        }
        return count
    }

    /// Reuses a stored Knowledge Bank document as Interview Mode Resume / Profile summary.
    func applyKnowledgeDocumentAsInterviewResume(_ doc: KnowledgeBankDocument) {
        guard current?.archivedAt == nil else { return }
        guard let text = knowledgeBank.readText(for: doc.id), !text.isEmpty else {
            interviewError = "지식은행에서 ‘\(doc.title)’ 내용을 읽지 못했습니다."
            return
        }
        ensureInterviewSession()
        mutateInterview(saveImmediately: true) { session in
            session.resumeSummary = String(text.prefix(4000))
        }
        linkKnowledgeDocument(doc.id, markUsed: true)
        interviewError = nil
        presetNotice = "지식은행 ‘\(doc.title)’을(를) 면접 이력·경력 요약에 재활용 적용했습니다."
        if perspective != .interview {
            switchPerspective(.interview)
        }
    }

    /// Reuses a stored `.pptx` Knowledge Bank file in Presentation Mode without picking from Finder.
    func applyKnowledgeDocumentAsPresentationPPTX(_ doc: KnowledgeBankDocument) {
        guard doc.isPPTX else {
            presentationError = "PowerPoint(.pptx) 파일만 발표 슬라이드로 불러올 수 있습니다."
            return
        }
        let storedURL = knowledgeBank.storedFileURL(for: doc)
        guard FileManager.default.fileExists(atPath: storedURL.path) else {
            presentationError = "지식은행에 보관된 PPTX 파일을 찾을 수 없습니다."
            return
        }
        if perspective != .presentation {
            switchPerspective(.presentation)
        }
        importPPTXPresentation(
            from: storedURL,
            displayDeckName: doc.originalFileName,
            archiveToKnowledgeBank: false
        )
        linkKnowledgeDocument(doc.id, markUsed: true)
    }

    /// Builds a bounded, query-relevant reference context string from documents linked to the active conversation.
    func activeKnowledgeContext(for query: String, maxCharacters: Int = 2000) -> String {
        let ids = linkedKnowledgeDocumentIDs
        guard !ids.isEmpty else { return "" }
        return knowledgeBank.buildReferenceContext(
            for: ids,
            query: query,
            maxCharacters: maxCharacters
        )
    }
}
