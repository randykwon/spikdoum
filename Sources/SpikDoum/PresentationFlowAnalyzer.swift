import Foundation
import SwiftUI

enum PresentationFlowStage: String, CaseIterable, Identifiable, Equatable, Sendable {
    case opening
    case problem
    case solution
    case evidence
    case demo
    case closing

    var id: String { rawValue }

    var label: String {
        switch self {
        case .opening: return "도입"
        case .problem: return "문제·배경"
        case .solution: return "핵심·솔루션"
        case .evidence: return "성과·데이터"
        case .demo: return "데모·시연"
        case .closing: return "마무리·Q&A"
        }
    }

    var icon: String {
        switch self {
        case .opening: return "hand.wave.fill"
        case .problem: return "exclamationmark.triangle.fill"
        case .solution: return "cpu.fill"
        case .evidence: return "chart.bar.fill"
        case .demo: return "play.laptopcomputer"
        case .closing: return "flag.checkered"
        }
    }

    var color: Color {
        switch self {
        case .opening: return .blue
        case .problem: return .orange
        case .solution: return .purple
        case .evidence: return .teal
        case .demo: return .indigo
        case .closing: return .green
        }
    }
}

enum PresentationFlowNodeState: String, Equatable, Sendable {
    case completed
    case current
    case upcoming
    case skipped
}

struct PresentationFlowNode: Identifiable, Equatable, Sendable {
    var id: String
    var cardIndex: Int
    var slideNumber: Int
    var title: String
    var stage: PresentationFlowStage
    var keyMessage: String
    var subPoints: [String]
    var keyMetrics: [String]
    var transitionHint: String?
    var plannedSeconds: TimeInterval
    var elapsedSeconds: TimeInterval
    var mentionedCount: Int
    var totalPoints: Int
    var cardCoverageStatus: CuePointCoverageStatus = .unmentioned
    var state: PresentationFlowNodeState

    var isCardMentioned: Bool {
        cardCoverageStatus == .mentioned
    }

    var coverageRatio: Double {
        if cardCoverageStatus == .mentioned { return 1.0 }
        guard totalPoints > 0 else { return state == .completed ? 1.0 : 0.0 }
        return min(1.0, Double(mentionedCount) / Double(totalPoints))
    }

    var isOvertime: Bool {
        plannedSeconds > 0 && elapsedSeconds > plannedSeconds
    }
}

struct PresentationFlowPhaseGroup: Identifiable, Equatable, Sendable {
    var id: String
    var stage: PresentationFlowStage
    var firstCardIndex: Int
    var slideCount: Int
    var plannedSeconds: TimeInterval
    var completedSlides: Int
    var containsActive: Bool

    var progressRatio: Double {
        guard slideCount > 0 else { return 0 }
        return min(1.0, Double(completedSlides) / Double(slideCount))
    }
}

struct PresentationFlowMap: Equatable, Sendable {
    var nodes: [PresentationFlowNode]
    var phases: [PresentationFlowPhaseGroup]
    var totalPlannedSeconds: TimeInterval
    var completedCount: Int
    var skippedCount: Int
    var mentionedCardCount: Int = 0
    var overallCoverageRatio: Double
}

/// Deterministic, zero-latency analyzer that parses presentation cue-card scripts into a structured
/// narrative flow graph (story arc phases, per-slide key takeaways, metrics, bridge cues, and live coverage).
enum PresentationFlowAnalyzer {
    private static let openingKeywords = [
        "opening", "intro", "introduction", "welcome", "agenda", "overview", "context", "goal", "hook", "today",
        "오프닝", "도입", "소개", "목차", "개요", "인사", "배경", "시작", "오늘"
    ]
    private static let problemKeywords = [
        "problem", "challenge", "pain", "issue", "bottleneck", "gap", "risk", "limitation", "why", "obstacle", "failure", "hallucination",
        "문제", "과제", "한계", "병목", "어려움", "이슈", "원인", "왜", "위험", "고민", "환각"
    ]
    private static let demoKeywords = [
        "demo", "live", "walkthrough", "prototype", "showcase", "screen", "hands-on", "example", "workflow",
        "데모", "시연", "라이브", "화면", "실습", "예시", "워크플로우"
    ]
    private static let evidenceKeywords = [
        "result", "results", "metric", "metrics", "impact", "roi", "benchmark", "performance", "case study",
        "achieved", "reduced", "reduction", "improved", "growth", "revenue", "saving", "latency", "accuracy",
        "성과", "결과", "지표", "데이터", "효과", "벤치마크", "사례", "절감", "향상", "정확도", "매출", "수치", "비교"
    ]
    private static let solutionKeywords = [
        "solution", "architecture", "design", "approach", "ontology", "agent", "platform", "system", "model",
        "pipeline", "framework", "method", "engine", "strategy", "how we", "proposal", "feature",
        "솔루션", "해결", "아키텍처", "구조", "온톨로지", "에이전트", "플랫폼", "시스템", "모델", "전략", "제안", "핵심", "설계", "구현"
    ]
    private static let closingKeywords = [
        "summary", "wrap", "closing", "conclusion", "takeaway", "takeaways", "next step", "next steps",
        "roadmap", "q&a", "qa", "question", "questions", "thank", "thanks", "recap",
        "요약", "마무리", "결론", "질문", "감사", "향후", "로드맵", "다음 단계", "정리", "클로징"
    ]

    static func analyze(
        cards: [PresentationCueCard],
        totalTargetMinutes: Int,
        activeCardIndex: Int,
        sectionElapsed: [String: TimeInterval],
        coverageByCardID: [String: CueCardCoverageSummary] = [:]
    ) -> PresentationFlowMap {
        guard !cards.isEmpty else {
            return PresentationFlowMap(
                nodes: [],
                phases: [],
                totalPlannedSeconds: TimeInterval(max(1, totalTargetMinutes) * 60),
                completedCount: 0,
                skippedCount: 0,
                overallCoverageRatio: 0
            )
        }

        let formattedCards = cards.map { CueCardReadabilityFormatter.format($0) }
        let targetTotalSecs = TimeInterval(max(1, totalTargetMinutes) * 60)

        // Compute planned seconds per slide (explicit duration tags take priority; remaining budget scales by reading time).
        let explicitSum = cards.compactMap(\.targetSeconds).reduce(0, +)
        let unallocatedIndices = cards.indices.filter { cards[$0].targetSeconds == nil }
        let remainingBudget = max(TimeInterval(unallocatedIndices.count * 20), targetTotalSecs - explicitSum)
        let unallocatedReadWeight = unallocatedIndices.reduce(0.0) { acc, idx in
            acc + Double(max(15, formattedCards[idx].estimatedReadSeconds))
        }

        var nodes: [PresentationFlowNode] = []
        nodes.reserveCapacity(cards.count)

        var completedCount = 0
        var skippedCount = 0
        var mentionedCardCount = 0

        for (idx, card) in cards.enumerated() {
            let formatted = formattedCards[idx]
            let coverage = coverageByCardID[card.id]
            let stage = classifyStage(
                title: card.title,
                formatted: formatted,
                index: idx,
                totalCount: cards.count
            )

            let cueTexts = formatted.blocks.compactMap { block -> (score: Int, text: String)? in
                guard case .cuePoint(_, let lead, let text, _) = block.kind else { return nil }
                let clean = cleanPlain(text)
                guard !clean.isEmpty else { return nil }
                let combined = lead.map { "\($0): \(clean)" } ?? clean
                var score = 0
                if text.contains("**") { score += 4 }
                if lead != nil { score += 3 }
                if !CueCardReadabilityFormatter.extractMetrics(from: clean).isEmpty { score += 3 }
                return (score, combined)
            }

            let keyMessage: String = {
                if let best = cueTexts.max(by: { $0.score < $1.score }), best.score >= 3 {
                    return truncate(best.text, limit: 84)
                }
                if let first = cueTexts.first {
                    return truncate(first.text, limit: 84)
                }
                if let preview = formatted.slidePreviewNotes.first {
                    return truncate(preview, limit: 84)
                }
                return "(메모 없음)"
            }()

            let subPoints = cueTexts
                .map(\.text)
                .filter { truncate($0, limit: 84) != keyMessage }
                .prefix(2)
                .map { truncate($0, limit: 64) }

            var metrics: [String] = []
            var seenMetrics = Set<String>()
            for item in cueTexts {
                for metric in CueCardReadabilityFormatter.extractMetrics(from: item.text) where seenMetrics.insert(metric).inserted {
                    metrics.append(metric)
                    if metrics.count >= 2 { break }
                }
                if metrics.count >= 2 { break }
            }

            let plannedSeconds: TimeInterval
            if let explicit = card.targetSeconds {
                plannedSeconds = explicit
            } else if unallocatedReadWeight > 0 {
                let weight = Double(max(15, formatted.estimatedReadSeconds))
                plannedSeconds = max(15, (remainingBudget * (weight / unallocatedReadWeight)).rounded())
            } else {
                plannedSeconds = max(15, (targetTotalSecs / Double(cards.count)).rounded())
            }

            let elapsed = sectionElapsed[card.id] ?? 0
            let mentioned = coverage?.mentionedCount ?? 0
            let totalPts = coverage?.totalPoints ?? cueTexts.count
            let cardStatus = coverage?.cardStatus ?? .unmentioned
            if cardStatus == .mentioned {
                mentionedCardCount += 1
            }

            let state: PresentationFlowNodeState
            if idx == activeCardIndex {
                state = .current
            } else if let coverage, coverage.isCardMentioned {
                state = .completed
            } else if idx < activeCardIndex {
                // Earlier slide: if user has started tracking speech and this cue card is still unmentioned, flag skipped
                if let coverage,
                   coverage.cardStatus == .unmentioned,
                   (coverage.isCardManualOverride || (coverage.totalPoints > 0 && elapsed < 2)) {
                    state = .skipped
                } else {
                    state = .completed
                }
            } else {
                state = .upcoming
            }

            if state == .completed { completedCount += 1 }
            if state == .skipped { skippedCount += 1 }

            let stageHint = formatted.stageNotes.first.map { truncate($0, limit: 54) }

            nodes.append(PresentationFlowNode(
                id: card.id,
                cardIndex: idx,
                slideNumber: idx + 1,
                title: cleanSlideTitle(card.title, slideNumber: idx + 1),
                stage: stage,
                keyMessage: keyMessage,
                subPoints: subPoints,
                keyMetrics: metrics,
                transitionHint: stageHint,
                plannedSeconds: plannedSeconds,
                elapsedSeconds: elapsed,
                mentionedCount: mentioned,
                totalPoints: totalPts,
                cardCoverageStatus: cardStatus,
                state: state
            ))
        }

        // Fill smart stage-to-stage bridge hints where no explicit delivery/stage note exists.
        for idx in 0..<max(0, nodes.count - 1) {
            if nodes[idx].transitionHint == nil {
                let curStage = nodes[idx].stage
                let nextStage = nodes[idx + 1].stage
                if curStage != nextStage {
                    nodes[idx].transitionHint = "\(curStage.label) → \(nextStage.label)"
                }
            }
        }

        // Build grouped narrative phase arc for the top visual timeline.
        var phases: [PresentationFlowPhaseGroup] = []
        for node in nodes {
            if var last = phases.last, last.stage == node.stage {
                last.slideCount += 1
                last.plannedSeconds += node.plannedSeconds
                if node.state == .completed { last.completedSlides += 1 }
                if node.state == .current { last.containsActive = true }
                phases[phases.count - 1] = last
            } else {
                phases.append(PresentationFlowPhaseGroup(
                    id: "phase-\(phases.count)-\(node.stage.rawValue)",
                    stage: node.stage,
                    firstCardIndex: node.cardIndex,
                    slideCount: 1,
                    plannedSeconds: node.plannedSeconds,
                    completedSlides: node.state == .completed ? 1 : 0,
                    containsActive: node.state == .current
                ))
            }
        }

        let totalPlanned = nodes.reduce(0) { $0 + $1.plannedSeconds }
        let overallRatio = cards.isEmpty ? 0 : min(1.0, Double(mentionedCardCount) / Double(cards.count))

        return PresentationFlowMap(
            nodes: nodes,
            phases: phases,
            totalPlannedSeconds: totalPlanned,
            completedCount: completedCount,
            skippedCount: skippedCount,
            mentionedCardCount: mentionedCardCount,
            overallCoverageRatio: overallRatio
        )
    }

    static func classifyStage(
        title: String,
        formatted: CueCardFormattedContent,
        index: Int,
        totalCount: Int
    ) -> PresentationFlowStage {
        let titleLower = title.lowercased()
        let bodyLower = formatted.blocks
            .compactMap(\.plainSpokenText)
            .prefix(4)
            .joined(separator: " ")
            .lowercased()

        func score(_ keywords: [String]) -> Int {
            var total = 0
            for kw in keywords {
                if titleLower.contains(kw) { total += 3 }
                else if bodyLower.contains(kw) { total += 1 }
            }
            return total
        }

        var scores: [PresentationFlowStage: Int] = [
            .opening: score(openingKeywords),
            .problem: score(problemKeywords),
            .solution: score(solutionKeywords),
            .evidence: score(evidenceKeywords),
            .demo: score(demoKeywords),
            .closing: score(closingKeywords)
        ]

        // Strong metric density boosts evidence stage.
        let metricCount = CueCardReadabilityFormatter.extractMetrics(from: bodyLower).count
        if metricCount >= 2 { scores[.evidence, default: 0] += 3 }
        else if metricCount == 1 { scores[.evidence, default: 0] += 1 }

        // Positional priors for first & last slides when scores are tied/low.
        if index == 0 { scores[.opening, default: 0] += 2 }
        if totalCount >= 2 && index == totalCount - 1 { scores[.closing, default: 0] += 2 }

        let priorityOrder: [PresentationFlowStage] = [.demo, .closing, .opening, .problem, .evidence, .solution]
        if let best = priorityOrder.max(by: { lhs, rhs in
            let lScore = scores[lhs, default: 0]
            let rScore = scores[rhs, default: 0]
            if lScore != rScore { return lScore < rScore }
            return false
        }), scores[best, default: 0] > 0 {
            return best
        }

        // Positional fallback for unlabeled slides
        if index == 0 { return .opening }
        if totalCount >= 2 && index == totalCount - 1 { return .closing }
        let ratio = Double(index) / Double(max(1, totalCount - 1))
        if ratio < 0.25 { return .problem }
        if ratio < 0.70 { return .solution }
        return .evidence
    }

    private static func cleanSlideTitle(_ raw: String, slideNumber: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "\(slideNumber)."
        if trimmed.hasPrefix(prefix) {
            let stripped = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return stripped.isEmpty ? trimmed : stripped
        }
        return trimmed
    }

    private static func cleanPlain(_ text: String) -> String {
        text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
