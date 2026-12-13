import Testing
@testable import SpikDoum

@Test func pageNarrationLanguages() throws {
    let cards = PresentationNotesParser.parse("""
    # 시작
    오늘 발표를 시작합니다. 만나서 반갑습니다.
    Welcome to our presentation.
    > 천천히
    [예상 질문 | Anticipated Questions]
    가격은?
    [약어 설명 | Abbreviations]
    AI: Artificial Intelligence
    # 다음
    다음 페이지입니다.
    """)
    let first = CueCardReadabilityFormatter.format(try #require(cards.first))
    let script = NarrationSentence.script(first, language: .automatic)
    #expect(script.map(\.locale) == ["ko-KR", "ko-KR", "en-US"])
    #expect(script.map(\.pause) == [0, 0.22, 0.48])
    #expect(NarrationSentence.script(first, language: .korean).count == 2)
    #expect(NarrationSentence.script(first, language: .english).map(\.text) == ["Welcome to our presentation."])
    let last = CueCardReadabilityFormatter.format(try #require(cards.last))
    #expect(NarrationSentence.script(last, language: .english).isEmpty)
}
