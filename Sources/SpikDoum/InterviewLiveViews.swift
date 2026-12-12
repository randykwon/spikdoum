import SwiftUI
import AppKit

// MARK: - Isolated Fixed-Height Live Interviewer Turn Leaf View

struct FixedInterviewerTurnBoxView: View {
    @ObservedObject var liveTurnStore: InterviewLiveTurnStore
    let latestFinalized: InterviewQAItem?
    let isListening: Bool
    let isMatchingPaused: Bool
    let fontSize: CGFloat
    let onDiscard: () -> Void
    let onCommitNow: () -> Void

    var body: some View {
        let activeTurn: InterviewLiveTurn? = {
            guard let t = liveTurnStore.turn,
                  !t.fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return t
        }()
        let isLive = activeTurn != nil
        let isSettling = activeTurn?.phase == .settling
        let fixedHeight = min(156, max(112, fontSize * 5.8 + 40))

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(isLive ? (isSettling ? Color.teal : Color.orange) : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)

                Text(activeTurn?.speakerLabel ?? (latestFinalized?.sourceLabel ?? "면접관 발화"))
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background((isLive ? Color.orange : Color.secondary).opacity(0.15), in: Capsule())
                    .foregroundStyle(isLive ? .orange : .secondary)

                Text(
                    isLive
                        ? (isSettling ? "마무리 확인 중…" : "질문 듣는 중…")
                        : (isMatchingPaused ? "자동 찾기 중지됨" : (latestFinalized != nil ? "최근 확정 질문" : "면접관 발화 대기"))
                )
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isLive ? (isSettling ? .teal : .orange) : .secondary)
                .lineLimit(1)

                if let count = activeTurn?.segments.count, count >= 2 {
                    Text("\(count)문장")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 2)

                if isLive {
                    Button(action: onDiscard) {
                        Text("무시")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("잡담·추임새인 경우 이 발화를 무시합니다")

                    Button(action: onCommitNow) {
                        Label("확정·답변", systemImage: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .controlSize(.mini)
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .help("기다리지 않고 현재까지 수집된 질문으로 즉시 추천 답변을 생성합니다")
                }
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let turn = activeTurn {
                            Text(turn.fullText)
                                .font(.system(size: fontSize, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineSpacing(max(2, fontSize * 0.18))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let tr = turn.fullTranslation, !tr.isEmpty {
                                Text("→ \(tr)")
                                    .font(.system(size: max(11, fontSize - 1)))
                                    .foregroundStyle(.teal)
                                    .lineSpacing(max(2, fontSize * 0.15))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else if let latest = latestFinalized {
                            Text("Q. \(latest.question)")
                                .font(.system(size: fontSize, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.85))
                                .lineSpacing(max(2, fontSize * 0.16))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let tr = latest.translatedQuestion, !tr.isEmpty {
                                Text("→ \(tr)")
                                    .font(.system(size: max(11, fontSize - 1)))
                                    .foregroundStyle(.teal.opacity(0.9))
                                    .lineSpacing(max(2, fontSize * 0.15))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            Text(isListening
                                 ? "면접관이 질문하면 여기에 끝까지 안정적으로 표시됩니다."
                                 : "‘면접 듣기 시작’을 누르면 면접관의 실시간 질문이 이 고정 영역에 표시됩니다.")
                                .font(.system(size: max(11, fontSize - 1)))
                                .foregroundStyle(.secondary)
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("interviewer-turn-bottom")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.visible)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .onChange(of: activeTurn?.fullText ?? "") { _, newValue in
                    guard !newValue.isEmpty else { return }
                    proxy.scrollTo("interviewer-turn-bottom", anchor: .bottom)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity)
        .frame(height: fixedHeight)
        .background(
            isLive ? Color.orange.opacity(0.07) : Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isLive ? (isSettling ? Color.teal.opacity(0.55) : Color.orange.opacity(0.55)) : Color.secondary.opacity(0.20),
                    lineWidth: isLive ? 1.2 : 0.8
                )
        )
    }
}

// MARK: - Isolated 1-Second Answer Stopwatch Leaf View

struct InterviewAnswerStopwatchView: View {
    @ObservedObject var timer: InterviewAnswerTimerStore

    private var formattedTime: String {
        let m = timer.elapsedSeconds / 60
        let s = timer.elapsedSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                timer.toggle()
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(timer.isRunning ? timer.paceColor : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                    Text(formattedTime)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(timer.isRunning || timer.elapsedSeconds > 0 ? timer.paceColor : .primary)
                    Text(timer.guidanceLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(timer.isRunning ? timer.paceColor : .secondary)
                }
                .padding(.horizontal, 8).padding(.vertical, 3.5)
                .background((timer.isRunning ? timer.paceColor : Color.secondary).opacity(0.11), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("클릭하여 개별 답변 시간 측정 시작/일시정지 (90초 이하 권장 · 2분 15초 초과 시 빨간색 경고)")

            if timer.elapsedSeconds > 0 {
                Button {
                    timer.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("답변 타이머 초기화")
            }
        }
    }
}

