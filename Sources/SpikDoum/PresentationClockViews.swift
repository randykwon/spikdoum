import SwiftUI
import AppKit

// MARK: - Isolated 1-Second Clock Leaf Views (Zero Parent Workspace Redraws)

private func presentationClockFormat(_ remaining: TimeInterval) -> String {
    let sign = remaining < 0 ? "+" : ""
    return sign + presentationDurationFormat(abs(remaining))
}

private func presentationDurationFormat(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%02d:%02d", m, s)
}

private func presentationPaceColor(remaining: TimeInterval, targetSecs: TimeInterval) -> Color {
    let remainingRatio = targetSecs > 0 ? max(0, remaining / targetSecs) : 0
    if remaining < 0 || remaining <= 60 { return .red }
    if remainingRatio <= 0.20 || remaining <= 180 { return .orange }
    return .green
}

struct PresentationCountdownClockPill: View {
    @ObservedObject var clock: PresentationClockStore
    let targetMinutes: Int

    var body: some View {
        let targetSecs = TimeInterval(max(1, targetMinutes) * 60)
        let remaining = targetSecs - clock.elapsedSeconds
        let isOvertime = remaining < 0
        let paceColor = presentationPaceColor(remaining: remaining, targetSecs: targetSecs)

        HStack(spacing: 5) {
            Circle()
                .fill(clock.isRunning ? paceColor : Color.secondary.opacity(0.4))
                .frame(width: 7, height: 7)
            Text(presentationClockFormat(remaining))
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(isOvertime ? .red : (clock.isRunning ? paceColor : .primary))
            Text("/ \(targetMinutes)분")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((isOvertime ? Color.red : paceColor).opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct PresentationPaceProgressSection: View {
    @ObservedObject var clock: PresentationClockStore
    let targetMinutes: Int
    let headerExpanded: Bool
    let activeCard: PresentationCueCard?
    let checklistDone: Int
    let checklistTotal: Int

    var body: some View {
        let targetSecs = TimeInterval(max(1, targetMinutes) * 60)
        let elapsed = clock.elapsedSeconds
        let remaining = targetSecs - elapsed
        let isOvertime = remaining < 0
        let progress = targetSecs > 0 ? min(1.0, elapsed / targetSecs) : 0
        let paceColor = presentationPaceColor(remaining: remaining, targetSecs: targetSecs)

        VStack(spacing: 3) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.14))
                    Capsule()
                        .fill(paceColor.gradient)
                        .frame(width: max(4, geo.size.width * progress))
                }
            }
            .frame(height: 3.5)
            .help("발표 목표 시간 진행률 (우측 ▾ 버튼으로 상세 경과·섹션 시간 표시)")

            if headerExpanded {
                HStack(spacing: 12) {
                    Text(isOvertime ? "목표 시간 초과 (+\(presentationDurationFormat(abs(remaining))))" : "경과 \(presentationDurationFormat(elapsed)) · 남은 시간 \(presentationDurationFormat(remaining))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isOvertime ? .red : .secondary)

                    if let card = activeCard {
                        let cardSpent = clock.sectionElapsed[card.id] ?? 0
                        if let planned = card.targetSeconds {
                            let cardRemaining = planned - cardSpent
                            Text("현재 섹션 ‘\(card.title)’: \(presentationDurationFormat(cardSpent)) / \(presentationDurationFormat(planned)) (\(cardRemaining >= 0 ? "여유 \(presentationDurationFormat(cardRemaining))" : "초과 +\(presentationDurationFormat(abs(cardRemaining)))"))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(cardRemaining < 0 ? .orange : .secondary)
                                .lineLimit(1)
                        } else {
                            Text("현재 섹션 ‘\(card.title)’: \(presentationDurationFormat(cardSpent))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if checklistTotal > 0 {
                        Text("필수 포인트 \(checklistDone)/\(checklistTotal)")
                            .font(.caption2.bold())
                            .foregroundStyle(checklistDone == checklistTotal ? .green : .purple)
                    }
                }
            }
        }
    }
}

struct PresentationCardElapsedBadge: View {
    @ObservedObject var clock: PresentationClockStore
    let cardID: String
    let plannedSeconds: TimeInterval

    var body: some View {
        let spent = clock.sectionElapsed[cardID] ?? 0
        let over = spent > plannedSeconds
        Label("\(presentationDurationFormat(spent)) / \(presentationDurationFormat(plannedSeconds))", systemImage: "clock")
            .font(.caption2.monospacedDigit().bold())
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background((over ? Color.orange : Color.secondary).opacity(0.11), in: Capsule())
            .foregroundStyle(over ? .orange : .secondary)
    }
}
