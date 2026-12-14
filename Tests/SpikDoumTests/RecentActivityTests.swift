import Foundation
import Testing
@testable import SpikDoum
@Test func recentSpeechPreservesOldTimesAndReplacesCorrections() {
    let start = Date(timeIntervalSince1970: 1000)
    let first = RecentActivity.update(old: "", new: "Hello", spans: [], at: start)
    let next = RecentActivity.update(old: "Hello", new: "Hello there", spans: first, at: start.addingTimeInterval(10))
    #expect(next.count == 2)
    #expect(next[0].date == start)
    let corrected = RecentActivity.update(old: "Hello there", new: "Hello everyone", spans: next, at: start.addingTimeInterval(11))
    #expect(corrected.map(\.text).joined() == "Hello everyone")
    #expect(corrected[0].date == start)
    let translation = TranslationEntry(source: "everyone", translated: "여러분", sourceStart: 6, sourceEnd: 14)
    #expect(RecentActivity.sourceDate(for: translation, spans: corrected) == start.addingTimeInterval(11))
}
@Test func liveWordsAreGroupedInsteadOfMakingOneCardPerWord() {
    let start = Date()
    let first = RecentActivity.update(old: "", new: "Hello", spans: [], at: start)
    let next = RecentActivity.update(old: "Hello", new: "Hello there", spans: first, at: start.addingTimeInterval(1))
    #expect(next.count == 1)
    #expect(next[0].id == first[0].id)
    #expect(next[0].text == "Hello there")
}

@Test func liveTranslationFilterKeepsValidatedSelectionAndRecentSpeech() {
    let now = Date(timeIntervalSince1970: 1000)
    let first = TranscriptSpan(date: now.addingTimeInterval(-120), start: 0, text: "Hello. ")
    let last = TranscriptSpan(date: now, start: 7, text: "안녕하세요.")
    let old = TranslationEntry(source: first.text, translated: "안녕", sourceStart: 0, sourceEnd: 7)
    let recent = TranslationEntry(source: last.text, translated: "Hello", sourceStart: 7, sourceEnd: 13)
    var conversation = Conversation(transcript: first.text + last.text, transcriptSpans: [first, last])
    let legacy = TranslationEntry(source: "legacy", date: now, translated: "이전 기록")
    conversation.translations = [recent, old, legacy]
    let cutoff = now.addingTimeInterval(-30)
    #expect(RecentActivity.visibleTranslations(in: conversation, cutoff: cutoff, selectedID: nil) == [recent, legacy])
    #expect(RecentActivity.visibleTranslations(in: conversation, cutoff: cutoff, selectedID: first.id) == [recent, old, legacy])
    conversation.transcript = "World. " + last.text
    #expect(RecentActivity.visibleTranslations(in: conversation, cutoff: cutoff, selectedID: first.id) == [recent, legacy])
    #expect(RecentActivity.visibleTranslations(in: conversation, cutoff: nil, selectedID: nil) == [recent, old, legacy])
}

@MainActor
@Test func linkedRowsPreserveSharedSpansAndInvalidateOnCorrections() {
    let cache = ConversationBlockCache()
    let a = TranscriptSpan(date: Date(), start: 0, text: "One. Two")
    let b = TranscriptSpan(date: Date(), start: 8, text: ". Three.")
    var conversation = Conversation(transcript: a.text + b.text, transcriptSpans: [a, b])
    conversation.translations = [
        TranslationEntry(source: "One.", translated: "하나", sourceStart: 0, sourceEnd: 4),
        TranslationEntry(source: " Two.", translated: "둘", sourceStart: 4, sourceEnd: 9)
    ]
    let rows = cache.blocks(for: conversation)
    #expect(rows.map(\.text) == ["One.", " Two.", " Three."])
    #expect(rows.map(\.spans) == [[a], [a,b], [b]])
    conversation.translations?[1].translated = "두"
    #expect(cache.blocks(for: conversation)[1].translation?.translated == "두")
    conversation.advice = [Advice(text: "note", sourceStart: 0, sourceEnd: 4, sourceExcerpt: "One.")]
    #expect(cache.blocks(for: conversation).first?.advice.first?.text == "note")
    conversation.transcript = "New. Two. Three."
    #expect(cache.blocks(for: conversation).first?.translation == nil)
}

@MainActor
@Test func latestCaptionSkipsEmptyTailsAndPreservesKorean() {
    let history = String(repeating: "previous sentence.\n", count: 600)
    #expect(LiveSTTDisplayStore.latestUtterance(from: history + "[마이크] 안녕하세요.\r\n [Mac 재생음] \n") == "안녕하세요.")
    #expect(LiveSTTDisplayStore.latestUtterance(from: "[마이크]\n   ") == "")
    #expect(LiveSTTDisplayStore.latestUtterance(from: history + String(repeating: "한", count: 300)).count == 240)
}

@Test func backgroundScriptRenderMatchesOriginalAndTracksCorrections() async throws {
    var conversation = Conversation(transcript: "A sentence. 두 번째 문장입니다.")
    conversation.translations = [TranslationEntry(source: "A sentence.", translated: "문장입니다.", sourceStart: 0, sourceEnd: 11)]
    let initial = ScriptRenderInput(conversation)
    let formatted = try await initial.render()
    #expect(formatted.paragraphs == ConversationScriptFormatter.paragraphs(for: conversation))
    #expect(formatted.hasTail)
    conversation.title = "Title change"
    #expect(initial == ScriptRenderInput(conversation))
    conversation.translations?[0].translated = "첫 문장입니다."
    #expect(initial != ScriptRenderInput(conversation))
    let revised = try await ScriptRenderInput(conversation).render()
    #expect(revised.paragraphs != formatted.paragraphs)
}
