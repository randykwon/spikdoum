import SwiftUI
import AppKit

/// Isolated leaf view for Interview Mode's rolling bilingual live subtitle board.
/// Observes ONLY `LiveSTTDisplayStore` so high-frequency STT interim words never redraw the full workspace.
/// Retains the last 3 finalized sentences alongside their matched/streaming Korean translations
/// so sentences never vanish before the user finishes reading them, and supports 1-click Freeze ("읽기 고정").
struct InterviewLiveSubtitleBoard: View {
    @ObservedObject var liveSTT: LiveSTTDisplayStore
    let feedFont: CGFloat
    let fixedHeight: CGFloat
    let isListening: Bool
    let dualAudioMode: Bool
    let interviewerOnly: Bool
    let onToggleInterviewerOnly: () -> Void
    let isFrozen: Bool
    let frozenUtterances: [LiveSTTRecentUtterance]
    let frozenInterimText: String
    let frozenInterimSourceTag: String?
    let pendingNewEntriesCount: Int
    let onToggleFreeze: () -> Void
    let onHideBoard: () -> Void
    let fallbackEntries: [InterviewSpeakerEntry]
    let recentTranslations: [TranslationEntry]
    let streamingSource: String
    let streamingTranslation: String
    let translationPreview: TranslationEntry?
    let isTranslating: Bool
    let translationMode: InterviewTranslationDisplayMode

    private var effectiveSourceFilter: String? {
        (dualAudioMode && interviewerOnly) ? "Mac 재생음" : nil
    }

    private var effectiveTranslations: [TranslationEntry] {
        var list = recentTranslations
        if let preview = translationPreview {
            list.append(preview)
        }
        return list
    }

    private struct DisplaySubtitleLine: Identifiable {
        let id: String
        let text: String
        let sourceTag: String?
        let fallbackTranslation: String?
    }

    var body: some View {
        let liveLines: [LiveSTTRecentUtterance] = isFrozen
            ? Array(frozenUtterances.suffix(3))
            : liveSTT.recentLines(sourceTag: effectiveSourceFilter, limit: 3)

        let rawInterim: String = {
            if isFrozen { return frozenInterimText }
            if let filter = effectiveSourceFilter {
                return liveSTT.interimText(forSourceTag: filter) ?? ""
            }
            return liveSTT.text
        }()
        let trimmedInterim = rawInterim.trimmingCharacters(in: .whitespacesAndNewlines)

        // If liveSTT buffer is empty (e.g. listening paused or historical conversation opened),
        // retain the latest 3 feed entries with stable IDs so recognized sentences and translations stay readable.
        let lines: [DisplaySubtitleLine] = {
            if !liveLines.isEmpty {
                return liveLines.map { line in
                    DisplaySubtitleLine(
                        id: "live-\(line.id.uuidString)",
                        text: line.text,
                        sourceTag: line.sourceTag,
                        fallbackTranslation: nil
                    )
                }
            }
            if !trimmedInterim.isEmpty { return [] }
            return fallbackEntries.map { entry in
                DisplaySubtitleLine(
                    id: "fb-\(entry.id)",
                    text: entry.text,
                    sourceTag: entry.sourceTag ?? (entry.role == .candidate ? "마이크" : "Mac 재생음"),
                    fallbackTranslation: entry.translated
                )
            }
        }()

        let lastLineNorm = lines.last?.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let showInterim = !trimmedInterim.isEmpty && trimmedInterim.lowercased() != lastLineNorm
        let interimTag: String? = isFrozen
            ? frozenInterimSourceTag
            : (effectiveSourceFilter ?? liveSTT.sourceTag)

        let cleanStreamingTr = streamingTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanStreamingSrc = TranslationPolicy.displayText(strippingSourceTag: streamingSource)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let streamingMatchesFilteredSource: Bool = {
            guard let filter = effectiveSourceFilter else { return true }
            let srcTag = TranslationPolicy.sourceTag(of: streamingSource)
            return srcTag == nil || srcTag == filter
        }()
        let showStreamingStrip = translationMode != .originalOnly
            && !cleanStreamingTr.isEmpty
            && streamingMatchesFilteredSource

        let hasAnyContent = !lines.isEmpty || showInterim || showStreamingStrip
        let scrollTrigger = "\(lines.count)|\(lines.last?.text.count ?? 0)|\(trimmedInterim.count)|\(cleanStreamingTr.count)|\(recentTranslations.count)"

        VStack(alignment: .leading, spacing: 5) {
            // Header strip: status + speaker filter + 1-click Freeze button
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    if isFrozen {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.orange)
                        Text(pendingNewEntriesCount > 0 ? "읽기 고정 (+\(pendingNewEntriesCount))" : "읽기 고정됨")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.orange)
                    } else {
                        Circle()
                            .fill((isListening || hasAnyContent) ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(isListening ? "실시간 자막 · 최근 3문장 유지" : "최근 인식 자막")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(
                    (isFrozen ? Color.orange : Color.secondary).opacity(isFrozen ? 0.16 : 0.10),
                    in: Capsule()
                )

                Spacer(minLength: 2)

                if dualAudioMode {
                    Button(action: onToggleInterviewerOnly) {
                        HStack(spacing: 3) {
                            Image(systemName: interviewerOnly ? "person.wave.2.fill" : "person.2.fill")
                                .font(.system(size: 9, weight: .semibold))
                            Text(interviewerOnly ? "면접관만" : "전체 화자")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            (interviewerOnly ? Color.orange : Color.secondary).opacity(interviewerOnly ? 0.16 : 0.10),
                            in: Capsule()
                        )
                        .foregroundStyle(interviewerOnly ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("켜면 내 마이크 소리에 가려지지 않고 면접관(Mac 재생음) 문장만 자막창에 유지합니다")
                }

                Button(action: onToggleFreeze) {
                    HStack(spacing: 3) {
                        Image(systemName: isFrozen ? "play.circle.fill" : "pause.circle")
                            .font(.system(size: 10, weight: .bold))
                        Text(isFrozen ? "최신 보기" : "읽기 고정")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        isFrozen ? Color.orange : Color.indigo.opacity(0.14),
                        in: Capsule()
                    )
                    .foregroundStyle(isFrozen ? Color.white : Color.indigo)
                }
                .buttonStyle(.plain)
                .help("클릭하면 인식·번역은 백그라운드에서 계속되면서 화면 문장이 넘어가지 않도록 고정합니다")

                Button(action: onHideBoard) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("실시간 STT 자막창 숨기기 (아래 화자별 번역 목록만 넓게 보기)")
            }

            // Rolling multi-sentence + translation viewport
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 7) {
                        if !hasAnyContent {
                            Text(
                                isListening
                                    ? "면접관 음성을 듣고 있습니다. 인식된 문장과 번역이 최근 3문장까지 여기에 유지됩니다…"
                                    : "‘면접 듣기 시작’을 누르면 인식된 문장과 번역이 최근 3문장까지 사라지지 않고 표시됩니다."
                            )
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                        } else {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                                let isLatestFinal = (idx == lines.count - 1) && !showInterim
                                let matchedTr = InterviewSpeakerFeedBuilder.matchTranslation(
                                    for: line.text,
                                    sourceTag: line.sourceTag,
                                    in: effectiveTranslations
                                ) ?? line.fallbackTranslation
                                let isLineStreaming = matchedTr == nil
                                    && showStreamingStrip
                                    && !cleanStreamingSrc.isEmpty
                                    && (line.text.lowercased().contains(cleanStreamingSrc.lowercased())
                                        || cleanStreamingSrc.lowercased().contains(line.text.lowercased()))
                                let lineTr = matchedTr ?? (isLineStreaming ? cleanStreamingTr : nil)

                                subtitleUtteranceRow(
                                    text: line.text,
                                    sourceTag: line.sourceTag,
                                    translated: lineTr,
                                    isLatest: isLatestFinal,
                                    isStreamingTranslation: isLineStreaming
                                )
                                .opacity(isLatestFinal || idx == lines.count - 1 ? 1.0 : 0.80)

                                if idx < lines.count - 1 || showInterim {
                                    Divider()
                                        .opacity(0.35)
                                }
                            }

                            if showInterim {
                                HStack(alignment: .top, spacing: 6) {
                                    Capsule()
                                        .fill(Color.green)
                                        .frame(width: 2.5)
                                        .padding(.vertical, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        if dualAudioMode && !interviewerOnly, let tag = interimTag {
                                            Text(tag == "마이크" ? "나 (말하는 중)" : "면접관 (말하는 중)")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(tag == "마이크" ? Color.blue : Color.orange)
                                        }
                                        Text(trimmedInterim)
                                            .font(.system(size: feedFont, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineSpacing(max(2.5, feedFont * 0.22))
                                            .textSelection(.enabled)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }

                            // Dedicated live streaming translation bar if not already attached to a line above
                            let alreadyAttachedStreaming = lines.contains { line in
                                guard !cleanStreamingSrc.isEmpty else { return false }
                                let low = line.text.lowercased()
                                let srcLow = cleanStreamingSrc.lowercased()
                                return low.contains(srcLow) || srcLow.contains(low)
                            }
                            if showStreamingStrip && !alreadyAttachedStreaming {
                                subtitleTranslationPill(
                                    cleanStreamingTr,
                                    prominent: translationMode == .translationFirst || translationMode == .translationOnly,
                                    streaming: true
                                )
                            } else if isTranslating && translationMode != .originalOnly && !showStreamingStrip {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.55)
                                    Text("실시간 번역 중…")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.teal)
                                }
                            }
                        }

                        Color.clear.frame(height: 1).id("interview-subtitle-tail")
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                }
                .onChange(of: scrollTrigger) { _, _ in
                    guard !isFrozen, hasAnyContent else { return }
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        proxy.scrollTo("interview-subtitle-tail", anchor: .bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8.5))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5)
                    .strokeBorder(
                        isFrozen ? Color.orange.opacity(0.55) : Color.secondary.opacity(0.24),
                        lineWidth: isFrozen ? 1.2 : 0.85
                    )
            )
        }
        .frame(height: fixedHeight)
    }

    @ViewBuilder
    private func subtitleUtteranceRow(
        text: String,
        sourceTag: String?,
        translated: String?,
        isLatest: Bool,
        isStreamingTranslation: Bool
    ) -> some View {
        let isMic = sourceTag == "마이크"
        let speakerTint: Color = isMic ? Color.blue : Color.orange
        let hasTranslation = translated?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false

        VStack(alignment: .leading, spacing: 4) {
            if dualAudioMode && !interviewerOnly, let tag = sourceTag {
                Text(tag == "마이크" ? "나" : "면접관")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(speakerTint.opacity(0.14), in: Capsule())
                    .foregroundStyle(speakerTint)
            }

            switch translationMode {
            case .both:
                Text(text)
                    .font(.system(size: feedFont, weight: isLatest ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(max(2.5, feedFont * 0.20))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let tr = translated, !tr.isEmpty {
                    subtitleTranslationPill(tr, prominent: false, streaming: isStreamingTranslation)
                }

            case .translationFirst:
                if let tr = translated, !tr.isEmpty {
                    subtitleTranslationPill(tr, prominent: true, streaming: isStreamingTranslation)
                }
                Text(text)
                    .font(.system(size: max(11.5, feedFont - 1.5), weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineSpacing(max(2, feedFont * 0.16))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .translationOnly:
                if let tr = translated, !tr.isEmpty {
                    subtitleTranslationPill(tr, prominent: true, streaming: isStreamingTranslation)
                } else {
                    Text(text)
                        .font(.system(size: max(11.5, feedFont - 1)))
                        .foregroundStyle(.secondary)
                        .lineSpacing(max(2, feedFont * 0.16))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

            case .originalOnly:
                Text(text)
                    .font(.system(size: feedFont, weight: isLatest ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(max(2.5, feedFont * 0.20))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !hasTranslation && translationMode != .originalOnly && isLatest && isTranslating {
                Text("번역 대기 중…")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.teal)
            }
        }
    }

    @ViewBuilder
    private func subtitleTranslationPill(_ translated: String, prominent: Bool, streaming: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Capsule()
                .fill(Color.teal)
                .frame(width: 2.5)
                .padding(.vertical, 1.5)

            Text(translated)
                .font(.system(size: prominent ? feedFont + 0.5 : feedFont, weight: prominent ? .bold : .semibold))
                .foregroundStyle(.primary)
                .lineSpacing(max(2.5, feedFont * 0.22))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if streaming {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.55)
            }
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.teal.opacity(prominent ? 0.15 : 0.11), in: RoundedRectangle(cornerRadius: 6.5))
    }
}
