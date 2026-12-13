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
