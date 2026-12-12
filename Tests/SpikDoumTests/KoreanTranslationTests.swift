import Foundation
import Testing
import Translation
@testable import SpikDoum

@Test func koreanRouteKeepsEnglishQuestionsAndRecognizesKoreanReplies() throws {
    let en = try #require(LanguageCatalog.language(for: "en-US"))
    let ko = try #require(LanguageCatalog.language(for: "ko-KR"))
    func route(_ text: String, mic: Bool = false) -> SupportedLanguage? {
        TranslationPolicy.spokenLanguage(text, detection: LanguageCatalog.detectLanguageDetailed(for: text),
                                         fixed: en, fallback: nil, micUsesTarget: mic, target: ko)
    }
    #expect(route("Can you ask 민수 to send the final report tomorrow?") == en)
    #expect(route("내일 회의는 오전 열 시입니다.", mic: true) == ko)
    #expect(route("Yes", mic: true) == en)
    #expect(route("API 오류를 확인해 주세요.") == ko)
}

@Test func pinnedTranslationSurvivesPendingSpeechAndPreservesNumbers() {
    let first = "The rate is 3.14%. "
    let result = "비율은 3.14%입니다. 다음 자료를 확인해 주세요."
    let entry = TranslationEntry(source: first, translated: result, sourceStart: 0, sourceEnd: first.count)
    let rows = ConversationBlocks.make(Conversation(transcript: first + "Still talking", translations: [entry]))
    #expect(ConversationBlocks.pinned(rows, count: 1, preferTranslation: true).first?.translation?.id == entry.id)
    #expect(ConversationBlocks.pinned(rows, count: 1, preferTranslation: false).first?.text == "Still talking")
    #expect(TranslationReading.formatted(result) == "비율은 3.14%입니다.\n다음 자료를 확인해 주세요.")
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SPIKDOUM_KO_E2E"] == "1"))
func appleEnglishToKoreanLiveSentences() async throws {
    let translator = AppleSentenceTranslator()
    for sample in ["Could you send me the updated report by tomorrow morning?",
                   "We should review the project timeline before the meeting.",
                   "The deadline has been moved to Friday."] {
        let result = try await translator.translate(sample, sourceCode: "en", targetCode: "ko")
        print("Korean translation:", result)
        #expect(result.contains { "가"..."힣" ~= $0 })
    }
}

@MainActor @Test func recentCaptionsTrackLongHistoryAndSameLengthRevisions() {
    let cache = PresentationRenderCache()
    let entries = (0..<100).map {
        TranslationEntry(source: "A", translated: "가", sourceStart: $0, sourceEnd: $0 + 1)
    }
    var conversation = Conversation(transcript: String(repeating: "A", count: 100), translations: entries)
    let rows = cache.recentCaptions(for: conversation)
    #expect(rows.count == 12)
    #expect(rows.map(\.id) == ConversationBlocks.make(conversation).suffix(12).reversed().map(\.id))
    conversation.translations?[99].translated = "나"
    #expect(cache.recentCaptions(for: conversation).first?.translation?.translated == "나")
    conversation.transcript = "B" + conversation.transcript.dropFirst()
    #expect(cache.recentCaptions(for: conversation).allSatisfy { $0.translation == nil })
}
