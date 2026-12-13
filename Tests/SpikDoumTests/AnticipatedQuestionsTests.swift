import Testing
@testable import SpikDoum

@Test func separatesAnticipatedQuestions() throws {
    let cards = PresentationNotesParser.parse("""
    # 소개
    시작합니다.
    ## 예상 질문
    - Q. 비용은?
    - A. 무료입니다.
    [마무리]
    감사합니다.
    # 다음
    예상 질문: 일정은?
    답변: 내일입니다.
    계속합니다.
    > [예상질문] 가격은?
    """)
    #expect(cards.count == 2)
    let first = CueCardReadabilityFormatter.format(try #require(cards.first))
    #expect(first.anticipatedQuestions == ["Q. 비용은?", "A. 무료입니다."])
    #expect(first.blocks.filter(\.isCuePoint).count == 2)
    let last = CueCardReadabilityFormatter.format(try #require(cards.last))
    #expect(last.anticipatedQuestions == ["일정은?", "답변: 내일입니다.", "가격은?"])
    #expect(last.blocks.count == 1)
}

@MainActor
@Test func bilingualCueReferences() throws {
    let cards = PresentationNotesParser.parse("""
    # 소개
    첫 문장입니다.
    **[예상 질문 | Anticipated Questions]**
    Q. 비용은?
    A. 무료입니다.
    ## [약어 설명 | Abbreviations]
    STT: Speech to Text
    AI: Artificial Intelligence
    [한국어 대본 | Korean Script]
    다음 문장입니다.
    # 두 번째
    > [약어 설명 | Abbreviations]
    > API: Application Programming Interface
    """)
    #expect(cards.count == 2)
    let first = CueCardReadabilityFormatter.format(try #require(cards.first))
    #expect(first.blocks.filter(\.isCuePoint).count == 2)
    #expect(first.abbreviations.count == 2)
    #expect(CueReferencePanel.matches(first.abbreviations, kind: .abbreviations, term: "stt") == ["STT: Speech to Text"])
    #expect(CueReferencePanel.matches(first.anticipatedQuestions, kind: .questions, term: "무료") == ["Q. 비용은?\nA. 무료입니다."])
    let last = CueCardReadabilityFormatter.format(try #require(cards.last))
    #expect(last.abbreviations == ["API: Application Programming Interface"])
    #expect(last.stageNotes.isEmpty)
}
