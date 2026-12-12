import Foundation
import Testing
@testable import SpikDoum

@Test @MainActor func knowledgeBankArchivesDeduplicatesPersistsAndDeletesFiles() async throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("SpikDoumKnowledgeBankTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

    let bankDir = tempRoot.appendingPathComponent("Bank", isDirectory: true)
    let store = KnowledgeBankStore(baseDirectory: bankDir)
    #expect(store.documents.isEmpty)

    // 1. Add an interview Q&A markdown file — auto-categorized as .interviewAnswers with answer count
    let guideFile = tempRoot.appendingPathComponent("anthropic_answers.md")
    let guideContent = """
    # Anthropic Interview Guide

    ### 1. Why Anthropic?
    I want to work on safe, reliable frontier AI systems with a tight feedback loop.

    ### 2. Tell me about a time you were wrong.
    I underestimated tail latency during a regional migration and built canary guards afterward.
    """
    try guideContent.write(to: guideFile, atomically: true, encoding: .utf8)

    let firstAdd = try await store.addFile(from: guideFile, tags: ["Anthropic", "면접"])
    #expect(firstAdd.wasDuplicate == false)
    #expect(firstAdd.document.category == .interviewAnswers)
    #expect(firstAdd.document.preparedAnswerCount == 2)
    #expect(firstAdd.document.tags == ["Anthropic", "면접"])
    #expect(FileManager.default.fileExists(atPath: store.storedFileURL(for: firstAdd.document).path))

    // 2. Adding the identical file again deduplicates by SHA-256 and increments useCount
    let secondAdd = try await store.addFile(from: guideFile)
    #expect(secondAdd.wasDuplicate == true)
    #expect(secondAdd.document.id == firstAdd.document.id)
    #expect(secondAdd.document.useCount == 2)
    #expect(store.documents.count == 1)

    // 3. Add a text note (resume) and verify reload persistence
    let resumeAdd = try store.addTextNote(
        title: "2026 경력 요약 이력서",
        text: "Work Experience: Principal Engineer at AWS. Reduced p99 latency by 45% across 12 regions.",
        fileExtension: "md"
    )
    #expect(resumeAdd.document.category == .resume)
    #expect(store.documents.count == 2)

    // Pin resume and verify pinned sorting persists after fresh reload
    store.updateMetadata(id: resumeAdd.document.id, tags: ["경력", "AWS"], isPinned: true)
    let reloaded = KnowledgeBankStore(baseDirectory: bankDir)
    #expect(reloaded.documents.count == 2)
    #expect(reloaded.documents.first?.id == resumeAdd.document.id)
    #expect(reloaded.documents.first?.isPinned == true)
    #expect(reloaded.readText(for: firstAdd.document.id)?.contains("Why Anthropic?") == true)

    // 4. Inline text edit updates preview, character count, and parsed Q&A count
    let updatedGuide = """
    ### 1. Why Anthropic?
    Safety and alignment first.
    """
    reloaded.updateText(id: firstAdd.document.id, newText: updatedGuide)
    #expect(reloaded.document(for: firstAdd.document.id)?.preparedAnswerCount == 1)
    #expect(reloaded.readText(for: firstAdd.document.id)?.contains("Safety and alignment first.") == true)

    // 5. Delete cleans up both index and disk files
    let archivedPath = reloaded.storedFileURL(for: firstAdd.document).path
    reloaded.delete(firstAdd.document.id)
    #expect(reloaded.documents.count == 1)
    #expect(!FileManager.default.fileExists(atPath: archivedPath))
}

@Test @MainActor func knowledgeBankSelectsRelevantExcerptsAndIntegratesWithPromptsAndConversations() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("SpikDoumKnowledgeContextTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let store = KnowledgeBankStore(baseDirectory: tempRoot)
    let longDocText = """
    Project Overview: SpikDoum real-time desktop assistant for multilingual conversations.

    Database Architecture: We migrated billing storage to PostgreSQL with read replicas and strict serializable transactions for ledger integrity.

    Latency Optimization: By moving Whisper inference to Metal GPU and isolating LiveSTTDisplayStore, end-to-end caption latency dropped from 1800ms to 290ms.

    Hiring Roadmap: Q3 hiring focuses on iOS and security engineers.
    """
    let added = try store.addTextNote(
        title: "Q2 Architecture Spec",
        text: longDocText,
        preferredCategory: .meetingDoc
    )

    let context = store.buildReferenceContext(
        for: [added.document.id],
        query: "How did you optimize Metal GPU caption latency?",
        maxCharacters: 260
    )
    #expect(context.contains("Q2 Architecture Spec"))
    #expect(context.contains("290ms"))

    // Interview prompt cleanly embeds linked Knowledge Bank reference material
    let prompt = InterviewAssistantEngine.buildPrompt(
        question: "How did you reduce latency?",
        translatedQuestion: "지연 시간을 어떻게 줄였나요?",
        category: .technical,
        session: InterviewSession(),
        matchedStories: [],
        lengthMode: .concise30s,
        recentTranscript: "",
        targetLanguageName: "한국어",
        knowledgeContext: context
    )
    #expect(prompt.input.contains("Attached Knowledge Bank Reference Material:"))
    #expect(prompt.input.contains("290ms"))

    // Conversation Codable preserves knowledgeDocumentIDs and stays backwards-compatible
    var convo = Conversation(title: "아키텍처 미팅")
    convo.knowledgeDocumentIDs = [added.document.id]
    let encoded = try JSONEncoder().encode(convo)
    let decoded = try JSONDecoder().decode(Conversation.self, from: encoded)
    #expect(decoded.knowledgeDocumentIDs == [added.document.id])
}
