import Foundation
import Testing
@testable import SpikDoum

@Test @MainActor func storyBankCollectsAcrossConversationsDeduplicatesPersistsAndSorts() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("SpikDoumStoryBankTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let store = StoryBankStore(baseDirectory: tempRoot)
    #expect(store.items.isEmpty)

    // 1. Collect from multiple conversations: starter templates are skipped, custom stories are collected & deduplicated
    var c1 = Conversation(title: "Anthropic 1차 면접")
    var s1 = InterviewSession()
    let customCard1 = InterviewStoryCard(
        title: "글로벌 결제 지연 45% 단축",
        category: .technical,
        situation: "피크 시간대 p99 지연시간이 1.8초까지 치솟음",
        action: "읽기 전용 리플리카와 로컬 캐시 계층을 직접 설계·배포",
        result: "p99 45% 단축 및 장애 건수 0건 유지",
        keyMetrics: "p99 -45%, 장애 0건",
        tags: ["latency", "scale"]
    )
    s1.storyCards.insert(customCard1, at: 0)
    c1.interview = s1

    var c2 = Conversation(title: "AWS 2차 면접")
    var s2 = InterviewSession()
    let duplicateOfCard1 = InterviewStoryCard(
        title: "글로벌 결제 지연 45% 단축",
        category: .technical,
        situation: "피크 시간대 p99 지연시간이 1.8초까지 치솟음",
        action: "읽기 전용 리플리카와 로컬 캐시 계층을 직접 설계·배포",
        result: "p99 45% 단축 및 장애 건수 0건 유지",
        keyMetrics: "p99 -45%",
        tags: ["latency"]
    )
    let customCard2 = InterviewStoryCard(
        title: "PM과 출시 범위 갈등 조율",
        category: .challenge,
        situation: "출시 2주 전 신규 기능 5개 추가 요청으로 품질 리스크 발생",
        action: "핵심 KPI 기준 우선순위 매트릭스를 제시해 2단계 릴리스 합의",
        result: "정시 출시 달성 및 핵심 전환율 18% 상승",
        keyMetrics: "전환율 +18%",
        tags: ["conflict", "leadership"]
    )
    s2.storyCards.insert(customCard2, at: 0)
    s2.storyCards.insert(duplicateOfCard1, at: 1)
    c2.interview = s2

    let collected = store.collectFromConversations([c1, c2])
    #expect(collected == 2)
    #expect(store.items.count == 2)

    // 2. Pinning, usage tracking, sorting, and disk reload
    let targetID = store.items.first(where: { $0.title == "PM과 출시 범위 갈등 조율" })!.id
    store.togglePin(targetID)
    store.markUsed(targetID)
    store.markUsed(targetID)

    let reloaded = StoryBankStore(baseDirectory: tempRoot)
    #expect(reloaded.items.count == 2)
    #expect(reloaded.items.first?.id == targetID)
    #expect(reloaded.items.first?.isPinned == true)
    #expect(reloaded.items.first?.useCount == 2)
    #expect(reloaded.sortedItems(by: .mostUsed).first?.id == targetID)

    // 3. Delete removes item permanently
    reloaded.delete(targetID)
    #expect(reloaded.items.count == 1)
}

@Test func storyBankParserRoundTripsBilingualMarkdownStories() {
    let md = """
    ### Real-Time STT Latency Reduction
    - **Project:** SpikDoum Desktop
    - **Period:** 2026 Q4
    - **Metrics:** Latency 1800ms -> 290ms
    - **Situation:** Live captions lagged behind rapid interview speech.
    - **Task:** Cut end-to-end STT + UI latency under 350ms without memory spikes.
    - **Action:** Isolated LiveSTTDisplayStore and tuned chunk silence flushing.
    - **Result:** Sustained 290ms captions with zero dropped sentences.
    - **Tags:** performance, swift, audio

    ### 대규모 장애 사후 대응 프로세스 구축
    - **상황:** 배포 직후 결제 API 오류율이 4%까지 급증함
    - **과제:** 15분 내 롤백 및 근본 재발 방지 체계 수립
    - **행동:** 카나리 배포 자동 게이트와 실시간 알림 대시보드 도입
    - **결과:** 이후 12개월간 배포 기인 P0 장애 0건 달성
    - **핵심 수치:** P0 장애 0건, 복구 12분
    - **태그:** 장애, 리더십
    """

    let parsed = StoryBankParser.parse(markdown: md)
    #expect(parsed.count == 2)
    #expect(parsed[0].title == "Real-Time STT Latency Reduction")
    #expect(parsed[0].companyOrProject == "SpikDoum Desktop")
    #expect(parsed[0].category == .technical)
    #expect(parsed[0].keyMetrics == "Latency 1800ms -> 290ms")
    #expect(parsed[0].tags.contains("performance"))

    #expect(parsed[1].title == "대규모 장애 사후 대응 프로세스 구축")
    #expect(parsed[1].category == .challenge)
    #expect(parsed[1].result.contains("P0 장애 0건"))

    let exported = StoryBankParser.exportMarkdown(items: parsed)
    let reparsed = StoryBankParser.parse(markdown: exported)
    #expect(reparsed.count == 2)
    #expect(reparsed[0].title == parsed[0].title)
    #expect(reparsed[1].keyMetrics == parsed[1].keyMetrics)
}
