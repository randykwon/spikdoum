import SwiftUI
import AppKit

/// Dedicated 3-column Interview Helper Workspace:
/// 1) Live interviewer & candidate STT/translation feed with 1-click "Answer this"
/// 2) Real-time AI STAR Answer Coach (BLUF headline, STAR bullets, English script, follow-up prep)
/// 3) Auto-matched STAR Story Card bank, Reverse Questions checklist, Resume/Profile editor, and Dictionary
struct InterviewWorkspaceView: View {
    @ObservedObject var model: AppModel
    @State private var manualQuestionText: String = ""
    @State private var toolkitTab: ToolkitTab = .prepared
    @State private var newReverseQuestionText: String = ""
    @State private var newReverseCategory: String = "팀·역할"
    @State private var editingStory: InterviewStoryCard? = nil
    @State private var addingNewStory = false
    @State private var showingPastePreparedSheet = false
    @State private var editingPreparedAnswer: InterviewPreparedAnswer? = nil
    @State private var addingNewPreparedAnswer = false
    @State private var preparedSearchText: String = ""
    @State private var showOnlyUnfinishedPrepared = false
    @AppStorage("interviewPreparedSortModeV1") private var preparedSortModeRaw: String = InterviewPreparedAnswerSortMode.match.rawValue
    @AppStorage("interviewPreparedSortAscendingV1") private var preparedSortAscending: Bool = true
    @AppStorage("interviewFeedViewModeV1") private var feedViewModeRaw: String = InterviewFeedViewMode.bySpeaker.rawValue
    @AppStorage("interviewFeedTranslationModeV1") private var feedTranslationModeRaw: String = InterviewTranslationDisplayMode.both.rawValue
    @AppStorage("interviewLiveInterviewerOnlyV1") private var liveInterviewerOnly: Bool = false
    @AppStorage("interviewShowLiveFeedPanelV1") private var showLiveFeedPanel: Bool = true
    @AppStorage("interviewShowLiveSubtitleBoardV1") private var showLiveSubtitleBoard: Bool = true
    @AppStorage("interviewCoachLineSpacingV1") private var coachLineSpacing: Double = 1.5
    @State private var collapsedSpeakerKeys: Set<String> = []
    @State private var pinnedPreparedAnswerID: UUID? = nil
    @State private var isReadingFrozen: Bool = false
    @State private var frozenFeedSnapshot: InterviewRenderCache.FeedSnapshot? = nil
    @State private var frozenRecentUtterances: [LiveSTTRecentUtterance] = []
    @State private var frozenInterimText: String = ""
    @State private var frozenInterimSourceTag: String? = nil
    @State private var frozenRecentTranslations: [TranslationEntry] = []
    @State private var frozenStreamingTranslation: String = ""
    @State private var frozenStreamingSource: String = ""
    @State private var frozenFeedBaselineCount: Int = 0

    private var preparedSortMode: InterviewPreparedAnswerSortMode {
        InterviewPreparedAnswerSortMode(rawValue: preparedSortModeRaw) ?? .match
    }

    private var feedViewMode: InterviewFeedViewMode {
        InterviewFeedViewMode(rawValue: feedViewModeRaw) ?? .bySpeaker
    }

    private var feedTranslationMode: InterviewTranslationDisplayMode {
        InterviewTranslationDisplayMode(rawValue: feedTranslationModeRaw) ?? .both
    }
    @State private var showSpotlightDetails = true
    @State private var showRelatedMaterials = true
    @State private var copiedID: String? = nil

    enum ToolkitTab: String, CaseIterable {
        case prepared = "내 답변"
        case stories = "STAR"
        case reverse = "역질문"
        case profile = "프로필"
        case dictionary = "사전"
    }

    private var session: InterviewSession { model.activeInterview }

    private var activeQuestionForMatching: (text: String, translated: String?, category: InterviewQuestionCategory)? {
        guard !session.pauseAnswerMatching else { return nil }
        if let activeTurn = model.activeInterviewerTurn {
            let liveFull = activeTurn.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            if liveFull.count >= 8 {
                return (liveFull, activeTurn.fullTranslation, InterviewAssistantEngine.classifyQuestion(liveFull))
            }
        }
        if let latest = session.qaItems.first {
            return (latest.question, latest.translatedQuestion, latest.category)
        }
        let live = model.liveSTT.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
        if live.count >= 8 {
            return (live, nil, InterviewAssistantEngine.classifyQuestion(live))
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            interviewControlHeader

            if let error = model.interviewError, !error.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        model.interviewError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            interviewDockWorkspace
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .layoutPriority(1)
        }
        .onAppear {
            model.ensureInterviewSession()
        }
        .sheet(isPresented: $addingNewStory) {
            InterviewStoryEditorSheet(
                initial: nil,
                onSave: { card in
                    model.addInterviewStoryCard(card)
                    addingNewStory = false
                },
                onCancel: { addingNewStory = false }
            )
        }
        .sheet(item: $editingStory) { story in
            InterviewStoryEditorSheet(
                initial: story,
                onSave: { updated in
                    model.updateInterviewStoryCard(updated)
                    editingStory = nil
                },
                onCancel: { editingStory = nil }
            )
        }
        .sheet(isPresented: $showingPastePreparedSheet) {
            InterviewPreparedPasteSheet(
                hasExistingAnswers: !session.preparedAnswers.isEmpty,
                onImport: { markdown, replace in
                    let count = model.importInterviewPreparedAnswers(
                        fromMarkdown: markdown,
                        sourceName: "붙여넣은 답변 가이드",
                        replaceExisting: replace
                    )
                    if count > 0 {
                        toolkitTab = .prepared
                        pinnedPreparedAnswerID = nil
                        showingPastePreparedSheet = false
                    }
                },
                onCancel: { showingPastePreparedSheet = false }
            )
        }
        .sheet(isPresented: $addingNewPreparedAnswer) {
            InterviewPreparedAnswerEditorSheet(
                initial: nil,
                onSave: { answer in
                    model.addInterviewPreparedAnswer(answer)
                    pinnedPreparedAnswerID = answer.id
                    toolkitTab = .prepared
                    addingNewPreparedAnswer = false
                },
                onCancel: { addingNewPreparedAnswer = false }
            )
        }
        .sheet(item: $editingPreparedAnswer) { answer in
            InterviewPreparedAnswerEditorSheet(
                initial: answer,
                onSave: { updated in
                    model.updateInterviewPreparedAnswer(updated)
                    editingPreparedAnswer = nil
                },
                onCancel: { editingPreparedAnswer = nil }
            )
        }
    }

    // MARK: - Top Compact Interview Control Bar

    private var interviewControlHeader: some View {
        HStack(spacing: 8) {
            // Interview Type Picker
            Menu {
                ForEach(InterviewType.allCases) { type in
                    Button {
                        model.mutateInterview(saveImmediately: true) { $0.interviewType = type }
                    } label: {
                        if session.interviewType == type {
                            Label(type.label, systemImage: "checkmark")
                        } else {
                            Label(type.label, systemImage: type.icon)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: session.interviewType.icon)
                        .font(.caption2.bold())
                    Text(session.interviewType.label)
                        .font(.caption.bold())
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .opacity(0.75)
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(session.interviewType.tintColor.opacity(0.14), in: Capsule())
                .foregroundStyle(session.interviewType.tintColor)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("인터뷰 유형 선택 (답변 구조·톤이 자동 최적화됩니다)")

            // Isolated Answer Length Stopwatch (green <= 90s, orange <= 135s, red > 135s)
            InterviewAnswerStopwatchView(timer: model.interviewAnswerTimer)

            Divider().frame(height: 16)

            // Pause automatic answer finding / matching checkbox
            Toggle(
                "답변 찾기 중지",
                isOn: Binding(
                    get: { session.pauseAnswerMatching },
                    set: { val in model.setInterviewAnswerMatchingPaused(val) }
                )
            )
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(session.pauseAnswerMatching ? .orange : .primary)
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .background(session.pauseAnswerMatching ? Color.orange.opacity(0.14) : Color.clear, in: Capsule())
            .fixedSize()
            .help("체크하면 면접관 질문 자동 감지, 내 답변/관련 자료 자동 매칭, AI 자동 답변 생성을 잠시 중지합니다")

            // Auto-answer & English-script toggles
            Toggle(
                "자동 답변",
                isOn: Binding(
                    get: { session.autoGenerateAnswers },
                    set: { val in model.mutateInterview { $0.autoGenerateAnswers = val } }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption2.weight(.semibold))
            .disabled(session.pauseAnswerMatching)
            .fixedSize()
            .help("면접관 질문이 끝나면 자동으로 추천 답변 초안을 생성합니다")

            // End-of-turn silence wait picker so multi-sentence questions are caught completely
            Menu {
                ForEach([1.2, 2.0, 3.0], id: \.self) { sec in
                    Button {
                        model.mutateInterview(saveImmediately: true) { $0.turnSettleSeconds = sec }
                    } label: {
                        let title = sec <= 1.3
                            ? "빠름 (\(String(format: "%.1f", sec))초)"
                            : (sec <= 2.2 ? "권장 · 끝까지 듣기 (\(String(format: "%.1f", sec))초)" : "긴 질문 여유 (\(String(format: "%.1f", sec))초)")
                        if abs(session.turnSettleSeconds - sec) < 0.2 {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("끝 대기 \(String(format: "%.1f", session.turnSettleSeconds))초")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.secondary.opacity(0.10), in: Capsule())
                .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("면접관의 긴 질문을 끝까지 모은 뒤 답변을 생성하기까지의 침묵 대기 시간")

            Toggle(
                "영어 포함",
                isOn: Binding(
                    get: { session.includeEnglishAnswer || session.interviewType == .english },
                    set: { val in model.mutateInterview { $0.includeEnglishAnswer = val } }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption2.weight(.semibold))
            .disabled(session.interviewType == .english)
            .fixedSize()
            .help("답변 초안에 바로 읽을 수 있는 영어 스크립트를 함께 생성합니다")

            // Prepared Answers Upload / Status Menu
            Menu {
                Button {
                    model.importInterviewPreparedAnswersFromFile(replaceExisting: true)
                    if !model.activeInterview.preparedAnswers.isEmpty {
                        toolkitTab = .prepared
                        pinnedPreparedAnswerID = nil
                    }
                } label: {
                    Label("답변 파일 업로드 (.md / .txt / .pdf / .docx)", systemImage: "doc.badge.plus")
                }

                Button {
                    showingPastePreparedSheet = true
                } label: {
                    Label("답변 텍스트 직접 붙여넣기", systemImage: "doc.on.clipboard")
                }

                let bankAnswerDocs = model.knowledgeBank.documents.filter {
                    !$0.isPPTX && ($0.category == .interviewAnswers || $0.preparedAnswerCount > 0)
                }
                if !bankAnswerDocs.isEmpty {
                    Menu {
                        ForEach(bankAnswerDocs.prefix(12)) { doc in
                            Button {
                                _ = model.applyKnowledgeDocumentAsInterviewAnswers(doc, replaceExisting: true)
                                if !model.activeInterview.preparedAnswers.isEmpty {
                                    toolkitTab = .prepared
                                    pinnedPreparedAnswerID = nil
                                }
                            } label: {
                                Text(doc.preparedAnswerCount > 0 ? "\(doc.title) (\(doc.preparedAnswerCount)개)" : doc.title)
                            }
                        }
                        Divider()
                        Button {
                            model.showingKnowledgeBank = true
                        } label: {
                            Label("지식은행 전체 열기…", systemImage: "books.vertical")
                        }
                    } label: {
                        Label("지식은행에서 재활용 (\(bankAnswerDocs.count))", systemImage: "books.vertical.fill")
                    }
                } else {
                    Button {
                        model.showingKnowledgeBank = true
                    } label: {
                        Label("지식은행에서 불러오기…", systemImage: "books.vertical")
                    }
                }

                if !session.preparedAnswers.isEmpty {
                    Button {
                        model.importInterviewPreparedAnswersFromFile(replaceExisting: false)
                        toolkitTab = .prepared
                    } label: {
                        Label("기존 목록에 파일 추가하기", systemImage: "plus.rectangle.on.folder")
                    }

                    Divider()

                    Button {
                        toolkitTab = .prepared
                    } label: {
                        Label("내 답변 목록 보기 (\(session.preparedAnswers.count)개)", systemImage: "list.bullet.rectangle")
                    }

                    Button(role: .destructive) {
                        pinnedPreparedAnswerID = nil
                        model.clearInterviewPreparedAnswers()
                    } label: {
                        Label("업로드한 답변 모두 비우기", systemImage: "trash")
                    }
                }
            } label: {
                let count = session.preparedAnswers.count
                HStack(spacing: 4) {
                    Image(systemName: count > 0 ? "text.book.closed.fill" : "square.and.arrow.up")
                        .font(.caption2.bold())
                    Text(count > 0 ? "내 답변 \(count)" : "내 답변 업로드")
                        .font(.caption2.bold())
                }
                .padding(.horizontal, 8).padding(.vertical, 3.5)
                .background((count > 0 ? Color.teal : Color.indigo).opacity(0.14), in: Capsule())
                .foregroundStyle(count > 0 ? .teal : .indigo)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(model.current?.archivedAt != nil)
            .help("미리 정리한 면접 답변 가이드(.md/.txt)를 업로드하거나 붙여넣어 실시간 매칭 및 AI 답변 근거로 활용합니다")

            StoryBankHeaderButton(store: model.storyBank) {
                model.showingStoryBank = true
            }

            if !session.companyName.isEmpty || !session.targetRole.isEmpty {
                Button {
                    toolkitTab = .profile
                } label: {
                    let label = [session.companyName, session.targetRole].filter { !$0.isEmpty }.joined(separator: " · ")
                    Label(label, systemImage: "person.text.rectangle")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.10), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("클릭해 지원 포지션·회사·이력 요약을 편집합니다")
            }

            Spacer(minLength: 4)

            // Toggle visibility of the left STT / Speaker-Split Feed panel
            Button {
                showLiveFeedPanel.toggle()
            } label: {
                Label(
                    showLiveFeedPanel ? "STT 패널 숨기기" : "STT 패널 보기",
                    systemImage: showLiveFeedPanel ? "sidebar.leading" : "eye"
                )
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7).padding(.vertical, 3.5)
                .background(
                    showLiveFeedPanel ? Color.secondary.opacity(0.11) : Color.teal,
                    in: Capsule()
                )
                .foregroundStyle(showLiveFeedPanel ? Color.secondary : Color.white)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(showLiveFeedPanel ? "좌측 STT · 화자별 번역 패널을 숨겨 답변 영역을 넓힙니다" : "숨겨둔 좌측 STT · 화자별 번역 패널을 다시 표시합니다")

            // Screen-Share Privacy Shield
            Button {
                model.hideFromScreenShare.toggle()
            } label: {
                Label(
                    model.hideFromScreenShare ? "공유 숨김 ON" : "화면 공유 숨김",
                    systemImage: model.hideFromScreenShare ? "eye.slash.fill" : "eye.slash"
                )
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7).padding(.vertical, 3.5)
                .background(model.hideFromScreenShare ? Color.green : Color.secondary.opacity(0.11), in: Capsule())
                .foregroundStyle(model.hideFromScreenShare ? .white : .secondary)
            }
            .buttonStyle(.plain)
            .help("Zoom · Google Meet · Teams 화면 공유에서 SpikDoum 창을 보이지 않게 숨깁니다")

            // 1-Click Answer Latest Interviewer Question
            Button {
                model.captureAndAnswerLatestInterviewerTurn()
            } label: {
                Label("방금 질문 답변", systemImage: "sparkles")
                    .font(.caption2.bold())
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(model.current?.archivedAt != nil)
            .help("가장 최근에 인식된 면접관 질문을 잡아 즉시 STAR 답변 초안을 생성합니다")

            // Start / Stop Listening
            if model.listening {
                Button {
                    model.pauseListening()
                } label: {
                    Label("듣기 정지", systemImage: "stop.fill")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    Task { await model.start() }
                } label: {
                    Label("면접 듣기 시작", systemImage: "mic.fill")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(model.starting || model.current?.archivedAt != nil)
                .help("면접관 음성(Mac 재생음) + 내 마이크 동시 듣기를 시작합니다")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: - 3-Column Movable Dock Workspace

    private var interviewDockWorkspace: some View {
        let visibleSet: Set<InterviewPanelKind> = showLiveFeedPanel
            ? Set(InterviewPanelKind.allCases)
            : [.answerCoach, .toolkit]
        let columns = model.panelLayout.interviewDock.visibleColumns(including: visibleSet)
        let structureID = columns.map { $0.map(\.rawValue).joined(separator: "+") }.joined(separator: "|")

        return HSplitView {
            ForEach(Array(columns.enumerated()), id: \.element) { colIdx, colPanels in
                let isFirst = colIdx == 0
                let isLast = colIdx == columns.count - 1
                let hasCoach = colPanels.contains(.answerCoach)

                Group {
                    if colPanels.count == 1, let only = colPanels.first {
                        interviewDockPanelView(only, visibleSet: visibleSet, isStacked: false)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VSplitView {
                            ForEach(Array(colPanels.enumerated()), id: \.element) { rowIdx, panel in
                                interviewDockPanelView(panel, visibleSet: visibleSet, isStacked: true)
                                    .padding(.top, rowIdx == 0 ? 0 : 6)
                                    .padding(.bottom, rowIdx == colPanels.count - 1 ? 0 : 6)
                                    .frame(minHeight: 180, maxHeight: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(
                    minWidth: hasCoach ? 380 : 280,
                    idealWidth: hasCoach ? 500 : 340,
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .padding(.leading, isFirst ? 0 : 8)
                .padding(.trailing, isLast ? 0 : 8)
            }
        }
        .id(structureID)
        .transaction { $0.animation = nil }
    }

    private var feedFont: CGFloat { CGFloat(model.panelTypography.interviewFeed) }
    private var coachFont: CGFloat { CGFloat(model.panelTypography.interviewCoach) }
    private var toolkitFont: CGFloat { CGFloat(model.panelTypography.interviewToolkit) }
    private var coachLineSpacingCG: CGFloat { CGFloat(min(12.0, max(0.0, coachLineSpacing))) }
    private var coachParagraphSpacing: CGFloat { max(2, coachLineSpacingCG * 1.4 + 2) }
    private var coachBulletSpacing: CGFloat { max(2, coachLineSpacingCG * 1.1 + 2) }

    /// Splits answer text on blank lines (`\n\n`) so Markdown paragraph gaps shrink smoothly
    /// with the user's vertical line-spacing control instead of rendering fixed full-height empty lines.
    static func normalizedCoachParagraphs(from raw: String) -> [String] {
        let unified = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"\n[ \t]*\n+"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unified.isEmpty else { return [] }
        return unified
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @ViewBuilder
    private func coachBodyText(
        _ text: String,
        size: CGFloat,
        weight: Font.Weight = .regular,
        color: Color = .primary
    ) -> some View {
        let paragraphs = Self.normalizedCoachParagraphs(from: text)
        if paragraphs.count <= 1 {
            Text(paragraphs.first ?? text)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineSpacing(coachLineSpacingCG)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: coachParagraphSpacing) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, para in
                    Text(para)
                        .font(.system(size: size, weight: weight))
                        .foregroundStyle(color)
                        .lineSpacing(coachLineSpacingCG)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func interviewDockPanelView(
        _ panel: InterviewPanelKind,
        visibleSet: Set<InterviewPanelKind>,
        isStacked: Bool
    ) -> some View {
        let dragID = "intv-\(panel.rawValue)"
        let dock = model.panelLayout.interviewDock
        let isCustomLayout = dock.columns != InterviewPanelKind.defaultColumns

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                PanelReorderBar(
                    title: panel.title,
                    icon: panel.icon,
                    dragPayload: dragID,
                    canMoveLeft: dock.canMoveLeft(panel, visible: visibleSet),
                    canMoveRight: dock.canMoveRight(panel, visible: visibleSet),
                    moveLeftHelp: "패널 왼쪽으로 이동",
                    moveRightHelp: "패널 오른쪽으로 이동",
                    dragHelp: "드래그하여 패널 위치를 바꾸거나 위·아래로 합칩니다",
                    onMoveLeft: { model.panelLayout.interviewDock.moveLeft(panel, visible: visibleSet) },
                    onMoveRight: { model.panelLayout.interviewDock.moveRight(panel, visible: visibleSet) },
                    canMoveUp: dock.canMoveUp(panel, visible: visibleSet),
                    canMoveDown: dock.canMoveDown(panel, visible: visibleSet),
                    onMoveUp: { model.panelLayout.interviewDock.moveUp(panel, visible: visibleSet) },
                    onMoveDown: { model.panelLayout.interviewDock.moveDown(panel, visible: visibleSet) },
                    isStacked: isStacked,
                    canToggleStack: dock.canToggleStack(panel, visible: visibleSet),
                    onToggleStack: { model.panelLayout.interviewDock.toggleStackOrSplit(panel, visible: visibleSet) },
                    extraActionIcon: panel == .liveFeed
                        ? "eye.slash"
                        : ((panel == .answerCoach && isCustomLayout) ? "arrow.counterclockwise" : nil),
                    extraActionHelp: panel == .liveFeed
                        ? "STT 대화 패널 숨기기"
                        : ((panel == .answerCoach && isCustomLayout) ? "인터뷰 패널 배치 초기화" : nil),
                    onExtraAction: panel == .liveFeed
                        ? { showLiveFeedPanel = false }
                        : ((panel == .answerCoach && isCustomLayout) ? { model.panelLayout.resetInterviewDock() } : nil)
                )

                interviewPanelFontStepper(for: panel)
            }

            switch panel {
            case .liveFeed:
                liveInterviewerFeedPanel
            case .answerCoach:
                interviewAnswerCoachPanel
            case .toolkit:
                interviewToolkitPanel
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .dockPanelDropTarget(targetID: dragID, acceptedPrefix: "intv-") { payload, placement in
            guard let source = InterviewPanelKind(rawValue: String(payload.dropFirst("intv-".count))) else {
                return false
            }
            model.panelLayout.interviewDock.drop(source, onto: panel, placement: placement)
            return true
        }
    }

    @ViewBuilder
    private func interviewPanelFontStepper(for panel: InterviewPanelKind) -> some View {
        switch panel {
        case .liveFeed:
            PanelInlineFontStepper(
                title: "면접관 대화",
                value: $model.panelTypography.interviewFeed,
                range: 12...34,
                step: 1,
                defaultValue: 14
            )
        case .answerCoach:
            HStack(spacing: 4) {
                PanelInlineLineSpacingStepper(
                    title: "AI 답변 · 스크립트",
                    value: $coachLineSpacing,
                    range: 0...12,
                    step: 0.5,
                    defaultValue: 1.5
                )
                PanelInlineFontStepper(
                    title: "AI 답변 · 스크립트",
                    value: $model.panelTypography.interviewCoach,
                    range: 12...36,
                    step: 1,
                    defaultValue: 16
                )
            }
        case .toolkit:
            PanelInlineFontStepper(
                title: "내 답변 · STAR",
                value: $model.panelTypography.interviewToolkit,
                range: 12...30,
                step: 1,
                defaultValue: 13
            )
        }
    }

    // MARK: - Panel 1: Live Interviewer Feed

    private func toggleInterviewReadingFreeze(liveSnapshot: InterviewRenderCache.FeedSnapshot) {
        if isReadingFrozen {
            isReadingFrozen = false
            frozenFeedSnapshot = nil
            frozenRecentUtterances = []
            frozenInterimText = ""
            frozenInterimSourceTag = nil
            frozenRecentTranslations = []
            frozenStreamingTranslation = ""
            frozenStreamingSource = ""
            frozenFeedBaselineCount = 0
        } else {
            let dualAudio = model.includeSystemAudio && !model.systemAudioOnly
            let filterTag: String? = (dualAudio && liveInterviewerOnly) ? "Mac 재생음" : nil
            frozenFeedSnapshot = liveSnapshot
            frozenFeedBaselineCount = liveSnapshot.entries.count
            frozenRecentUtterances = model.liveSTT.recentLines(sourceTag: filterTag, limit: 4)
            if let filterTag {
                frozenInterimText = model.liveSTT.interimText(forSourceTag: filterTag) ?? ""
                frozenInterimSourceTag = frozenInterimText.isEmpty ? nil : filterTag
            } else {
                frozenInterimText = model.liveSTT.text
                frozenInterimSourceTag = model.liveSTT.sourceTag
            }
            frozenRecentTranslations = Array((model.displayConversation?.translations ?? []).suffix(12))
            frozenStreamingTranslation = model.liveTranslation
            frozenStreamingSource = model.translationSource
            isReadingFrozen = true
        }
    }

    private var liveInterviewerFeedPanel: some View {
        let liveFeedSnapshot = model.interviewRenderCache.feedSnapshot(
            conversation: model.displayConversation,
            includeSystemAudio: model.includeSystemAudio,
            systemAudioOnly: model.systemAudioOnly,
            session: session,
            translationPreview: model.translationPreview
        )
        let activeFeedSnapshot = (isReadingFrozen ? frozenFeedSnapshot : nil) ?? liveFeedSnapshot
        let pendingNewEntriesCount = isReadingFrozen
            ? max(0, liveFeedSnapshot.entries.count - frozenFeedBaselineCount)
            : 0
        let allEntries = activeFeedSnapshot.entries
        let filteredEntries = InterviewSpeakerFeedBuilder.filter(allEntries, mode: feedViewMode)
        let speakerGroups = activeFeedSnapshot.groups
        let detectedSpeakerIDs = activeFeedSnapshot.detectedSpeakerIDs
        let dualAudioMode = model.includeSystemAudio && !model.systemAudioOnly
        let recentTranslations = isReadingFrozen
            ? frozenRecentTranslations
            : Array((model.displayConversation?.translations ?? []).suffix(12))
        let subtitleFallbackEntries: [InterviewSpeakerEntry] = {
            let sourceEntries: [InterviewSpeakerEntry]
            if dualAudioMode && liveInterviewerOnly {
                sourceEntries = allEntries.filter { $0.role == .interviewer || $0.sourceTag == "Mac 재생음" }
            } else {
                sourceEntries = allEntries
            }
            return Array(sourceEntries.prefix(3).reversed())
        }()
        let subtitleBoardHeight = min(270, max(165, feedFont * 8.2 + 56))

        return VStack(alignment: .leading, spacing: 8) {
            interviewSpeakerRoleStrip(detectedSpeakerIDs: detectedSpeakerIDs)

            if showLiveSubtitleBoard {
                InterviewLiveSubtitleBoard(
                    liveSTT: model.liveSTT,
                    feedFont: feedFont,
                    fixedHeight: subtitleBoardHeight,
                    isListening: model.listening,
                    dualAudioMode: dualAudioMode,
                    interviewerOnly: liveInterviewerOnly,
                    onToggleInterviewerOnly: { liveInterviewerOnly.toggle() },
                    isFrozen: isReadingFrozen,
                    frozenUtterances: frozenRecentUtterances,
                    frozenInterimText: frozenInterimText,
                    frozenInterimSourceTag: frozenInterimSourceTag,
                    pendingNewEntriesCount: pendingNewEntriesCount,
                    onToggleFreeze: { toggleInterviewReadingFreeze(liveSnapshot: liveFeedSnapshot) },
                    onHideBoard: { showLiveSubtitleBoard = false },
                    fallbackEntries: subtitleFallbackEntries,
                    recentTranslations: recentTranslations,
                    streamingSource: isReadingFrozen ? frozenStreamingSource : model.translationSource,
                    streamingTranslation: isReadingFrozen ? frozenStreamingTranslation : model.liveTranslation,
                    translationPreview: isReadingFrozen ? nil : model.translationPreview,
                    isTranslating: !isReadingFrozen && model.translating,
                    translationMode: feedTranslationMode
                )
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("실시간 STT 자막창 숨김됨")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        showLiveSubtitleBoard = true
                    } label: {
                        Label("자막창 보기", systemImage: "eye")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.teal.opacity(0.14), in: Capsule())
                            .foregroundStyle(.teal)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            }

            // Speaker-split & translation display controls directly under live subtitle board
            interviewFeedModeBar(totalCount: allEntries.count)

            if let trError = model.translationError, !trError.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(trError)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if model.settings.translation == .apple {
                        Button("언어 준비") {
                            model.prepareTranslationLanguages()
                        }
                        .font(.system(size: 9.5, weight: .bold))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    Button("재시도") {
                        model.translateLatest(automatic: false)
                    }
                    .font(.system(size: 9.5, weight: .bold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.7))
            }

            if isReadingFrozen {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                    Text(
                        pendingNewEntriesCount > 0
                            ? "읽기 고정됨 · 백그라운드에 새 발화 +\(pendingNewEntriesCount)건 도착"
                            : "읽기 고정됨 · 문장이 넘어가지 않도록 화면을 멈춰두었습니다"
                    )
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        toggleInterviewReadingFreeze(liveSnapshot: liveFeedSnapshot)
                    } label: {
                        Text("최신 반영")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.orange, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.8))
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if allEntries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("면접 대화 · 화자별 번역 대기 중", systemImage: "ear.badge.waveform")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text("• 화상 면접(Zoom·Meet·Teams): 면접관([Mac 재생음])과 나([마이크])의 대화가 화자별로 나뉘어 원문·번역이 함께 표시됩니다.\n• 대면 면접(마이크 전용): 화자 1 · 화자 2를 자동 구분하며, 상단 화자 배지를 클릭해 면접관/나를 지정할 수 있습니다.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineSpacing(3)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    } else if feedViewMode == .bySpeaker {
                        ForEach(speakerGroups) { group in
                            interviewSpeakerGroupSection(group)
                        }
                    } else if filteredEntries.isEmpty {
                        Text(feedViewMode == .candidateOnly ? "아직 내 발화 기록이 없습니다." : "아직 면접관 발화 기록이 없습니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                    } else {
                        ForEach(filteredEntries) { entry in
                            interviewSpeakerEntryCard(entry, showSpeakerBadge: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .scrollIndicators(.visible)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
        }
        .padding(10)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.16), lineWidth: 0.8))
    }

    @ViewBuilder
    private func interviewFeedModeBar(totalCount: Int) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(InterviewFeedViewMode.allCases) { mode in
                    let active = feedViewMode == mode
                    Button {
                        feedViewModeRaw = mode.rawValue
                    } label: {
                        Text(mode.shortLabel)
                            .font(.system(size: 10, weight: active ? .bold : .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2.5)
                            .background(active ? Color.teal : Color.clear, in: Capsule())
                            .foregroundStyle(active ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.secondary.opacity(0.10), in: Capsule())

            Spacer(minLength: 2)

            Menu {
                ForEach(InterviewTranslationDisplayMode.allCases) { mode in
                    Button {
                        feedTranslationModeRaw = mode.rawValue
                    } label: {
                        if feedTranslationMode == mode {
                            Label(mode.label, systemImage: "checkmark")
                        } else {
                            Text(mode.label)
                        }
                    }
                }
            } label: {
                let isHighlight = feedTranslationMode == .translationFirst || feedTranslationMode == .translationOnly
                let pillTint: Color = feedTranslationMode == .originalOnly ? Color.secondary : (isHighlight ? Color.indigo : Color.teal)
                HStack(spacing: 3) {
                    Image(systemName: "character.bubble.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(feedTranslationMode.label)
                        .font(.system(size: 10, weight: .bold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .opacity(0.75)
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(pillTint.opacity(0.15), in: Capsule())
                .foregroundStyle(pillTint)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("원문+번역 / 번역 크게 / 번역만 / 원문만 보기를 선택합니다")

            if totalCount > 0 {
                if model.translating {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.65)
                } else {
                    Button {
                        model.translateLatest(automatic: false)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("최신 대화를 즉시 번역합니다")
                }
            }
        }
    }

    @ViewBuilder
    private func interviewSpeakerGroupSection(_ group: InterviewSpeakerGroup) -> some View {
        let isInterviewer = group.role == .interviewer
        let isCandidate = group.role == .candidate
        let tint: Color = isInterviewer ? .orange : (isCandidate ? .blue : .secondary)
        let isCollapsed = collapsedSpeakerKeys.contains(group.speakerKey)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    if isCollapsed {
                        collapsedSpeakerKeys.remove(group.speakerKey)
                    } else {
                        collapsedSpeakerKeys.insert(group.speakerKey)
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(tint)
                }
                .buttonStyle(.plain)

                if let spk = group.diarizedSpeakerID {
                    Button {
                        model.cycleInterviewSpeakerRole(spk)
                    } label: {
                        Text(group.speakerLabel)
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(tint.opacity(0.16), in: Capsule())
                            .foregroundStyle(tint)
                    }
                    .buttonStyle(.plain)
                    .help("클릭해 이 화자를 면접관 / 나 / 자동으로 전환합니다")
                } else {
                    Text(group.speakerLabel)
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(tint.opacity(0.16), in: Capsule())
                        .foregroundStyle(tint)
                }

                Text("\(group.entries.count)건")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                let copyBundle = group.entries.reversed().map { entry in
                    if let tr = entry.translated, !tr.isEmpty {
                        return "\(entry.text)\n→ \(tr)"
                    }
                    return entry.text
                }.joined(separator: "\n\n")
                copyMiniButton(text: copyBundle, id: "spk-\(group.speakerKey)")
            }

            if !isCollapsed {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(group.entries) { entry in
                        interviewSpeakerEntryCard(entry, showSpeakerBadge: false)
                    }
                }
            }
        }
        .padding(8)
        .background(tint.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(tint.opacity(isInterviewer ? 0.32 : 0.22), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func interviewSpeakerEntryCard(
        _ entry: InterviewSpeakerEntry,
        showSpeakerBadge: Bool
    ) -> some View {
        let isInterviewer = entry.role == .interviewer
        let isCandidate = entry.role == .candidate
        let tint: Color = isInterviewer ? .orange : (isCandidate ? .blue : .secondary)
        let committedTranslation = entry.translated?.trimmingCharacters(in: .whitespacesAndNewlines)
        let streamingMatch: String? = {
            guard committedTranslation?.isEmpty != false,
                  !isReadingFrozen,
                  model.translating else { return nil }
            let liveTr = model.liveTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !liveTr.isEmpty else { return nil }
            let cleanSrc = TranslationPolicy.displayText(strippingSourceTag: model.translationSource)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let cleanEntry = entry.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !cleanSrc.isEmpty, !cleanEntry.isEmpty else { return nil }
            if cleanEntry.contains(cleanSrc) || cleanSrc.contains(cleanEntry) {
                return liveTr
            }
            return nil
        }()
        let displayTranslation = (committedTranslation?.isEmpty == false) ? committedTranslation : streamingMatch
        let isStreamingThisCard = (committedTranslation?.isEmpty != false) && streamingMatch != nil
        let hasTranslation = (displayTranslation?.isEmpty == false)

        VStack(alignment: .leading, spacing: 6) {
            if showSpeakerBadge || !isCandidate {
                HStack(spacing: 6) {
                    if showSpeakerBadge {
                        if let spk = entry.diarizedSpeakerID {
                            Button {
                                model.cycleInterviewSpeakerRole(spk)
                            } label: {
                                Text(entry.speakerLabel)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                                    .background(tint.opacity(0.15), in: Capsule())
                                    .foregroundStyle(tint)
                            }
                            .buttonStyle(.plain)
                            .help("클릭해 이 화자의 역할(면접관 / 나)을 지정합니다")
                        } else {
                            Text(entry.speakerLabel)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(tint.opacity(0.15), in: Capsule())
                                .foregroundStyle(tint)
                        }
                    }

                    Spacer()

                    if !isCandidate {
                        Button {
                            model.answerSpecificTranscriptBlock(
                                text: entry.text,
                                translated: displayTranslation,
                                sourceTag: entry.sourceTag,
                                speakerLabelOverride: entry.speakerLabel
                            )
                        } label: {
                            Label("답변 생성", systemImage: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.orange.opacity(0.12), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.current?.archivedAt != nil)
                        .help("이 발화를 질문으로 잡아 AI 추천 답변을 생성합니다")
                    }
                }
            }

            switch feedTranslationMode {
            case .both:
                Text(entry.text)
                    .font(.system(size: feedFont, weight: isInterviewer ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(max(2.5, feedFont * 0.22))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let translated = displayTranslation, !translated.isEmpty {
                    interviewTranslationCallout(translated, prominent: false, streaming: isStreamingThisCard)
                }

            case .translationFirst:
                if let translated = displayTranslation, !translated.isEmpty {
                    interviewTranslationCallout(translated, prominent: true, streaming: isStreamingThisCard)
                }

                Text(entry.text)
                    .font(.system(size: max(11.5, feedFont - 1.5), weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineSpacing(max(2, feedFont * 0.18))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .translationOnly:
                if let translated = displayTranslation, !translated.isEmpty {
                    interviewTranslationCallout(translated, prominent: true, streaming: isStreamingThisCard)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.text)
                            .font(.system(size: max(11.5, feedFont - 1)))
                            .foregroundStyle(.secondary)
                            .lineSpacing(max(2, feedFont * 0.18))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(model.translating ? "번역 중…" : "번역 대기 중…")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.teal)
                    }
                }

            case .originalOnly:
                Text(entry.text)
                    .font(.system(size: feedFont, weight: isInterviewer ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(max(2.5, feedFont * 0.22))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if (feedTranslationMode == .both || feedTranslationMode == .translationFirst) && !hasTranslation && model.translating {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.6)
                    Text("번역 생성 중…")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.teal)
                }
            }
        }
        .padding(9.5)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(tint.opacity(isInterviewer ? 0.26 : 0.16), lineWidth: 0.9)
        )
    }

    @ViewBuilder
    private func interviewTranslationCallout(_ translated: String, prominent: Bool, streaming: Bool) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Capsule()
                .fill(Color.teal)
                .frame(width: 3)
                .padding(.vertical, 1.5)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Text(streaming ? "실시간 번역" : "번역")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.teal.opacity(0.20), in: Capsule())
                        .foregroundStyle(.teal)
                    if streaming {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.55)
                    }
                }

                Text(translated)
                    .font(.system(size: prominent ? feedFont + 1 : feedFont, weight: prominent ? .bold : .semibold))
                    .foregroundStyle(.primary)
                    .lineSpacing(max(3, feedFont * 0.24))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.teal.opacity(prominent ? 0.14 : 0.10), in: RoundedRectangle(cornerRadius: 7.5))
    }

    @ViewBuilder
    private func interviewSpeakerRoleStrip(detectedSpeakerIDs: [Int]) -> some View {
        HStack(spacing: 5) {
            if model.includeSystemAudio && !model.systemAudioOnly {
                Label("면접관 · Mac 재생음", systemImage: "person.wave.2.fill")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                    .foregroundStyle(.orange)
                Label("나 · 마이크", systemImage: "mic.fill")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.13), in: Capsule())
                    .foregroundStyle(.blue)
                Spacer(minLength: 2)
            } else if !detectedSpeakerIDs.isEmpty {
                Text("화자 역할:")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(detectedSpeakerIDs, id: \.self) { spk in
                            let resolved = InterviewTurnCatcher.resolveSpeaker(
                                sourceTag: nil,
                                diarizedSpeakerID: spk,
                                includeSystemAudio: false,
                                systemAudioOnly: false,
                                session: session
                            )
                            let tint: Color = resolved.role == .interviewer ? .orange : (resolved.role == .candidate ? .blue : .secondary)
                            Button {
                                model.cycleInterviewSpeakerRole(spk)
                            } label: {
                                Text(resolved.label)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6.5).padding(.vertical, 2)
                                    .background(tint.opacity(0.15), in: Capsule())
                                    .foregroundStyle(tint)
                            }
                            .buttonStyle(.plain)
                            .help("클릭해 이 화자를 면접관 / 나 / 자동 전환합니다")
                        }
                    }
                }
            } else {
                Label(
                    model.systemAudioOnly ? "면접관 전용 · Mac 재생음" : "대면 모드 · 화자 자동 구분 대기",
                    systemImage: "person.2.wave.2"
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                Spacer(minLength: 2)
            }
        }
    }

    // MARK: - Panel 2: AI STAR Answer Assistant

    private var interviewAnswerCoachPanel: some View {
        let sortedQA: [InterviewQAItem] = {
            let pinned = session.qaItems.filter(\.isPinned)
            let rest = session.qaItems.filter { !$0.isPinned }
            return pinned + rest
        }()

        let matchSnapshot: InterviewRenderCache.MatchSnapshot? = {
            guard let q = activeQuestionForMatching else { return nil }
            return model.interviewRenderCache.matchSnapshot(
                question: q.text,
                translated: q.translated,
                category: q.category,
                session: session
            )
        }()
        let relatedMaterials = matchSnapshot?.materials
        let rankedPrepared = matchSnapshot?.rankedPrepared ?? []

        let pinnedPrepared: InterviewPreparedAnswer? = pinnedPreparedAnswerID.flatMap { pid in
            session.preparedAnswers.first(where: { $0.id == pid })
        }
        // Stage 2 AI-verified match from the active finalized question (when not overridden by live turn or manual pin)
        let aiVerifiedQA: InterviewQAItem? = {
            guard !session.pauseAnswerMatching,
                  model.activeInterviewerTurn == nil,
                  let latest = session.qaItems.first,
                  latest.aiMatchedPreparedID != nil else { return nil }
            return latest
        }()
        let aiVerifiedPrepared: InterviewPreparedAnswer? = aiVerifiedQA?.aiMatchedPreparedID.flatMap { aid in
            session.preparedAnswers.first(where: { $0.id == aid })
        }
        let autoMatchedPrepared: InterviewPreparedAnswerMatcher.Match? = {
            guard let top = rankedPrepared.first, top.score >= 12 else { return nil }
            return top
        }()
        let spotlightAnswer: InterviewPreparedAnswer? = pinnedPrepared ?? aiVerifiedPrepared ?? autoMatchedPrepared?.answer
        let isAIVerifiedSpotlight = (pinnedPrepared == nil && aiVerifiedPrepared != nil && spotlightAnswer?.id == aiVerifiedPrepared?.id)
        let spotlightMatch: InterviewPreparedAnswerMatcher.Match? = {
            guard let spotlightAnswer else { return nil }
            return rankedPrepared.first(where: { $0.answer.id == spotlightAnswer.id })
        }()
        let spotlightConfidence: Int? = isAIVerifiedSpotlight
            ? (aiVerifiedQA?.aiMatchedPreparedConfidence ?? spotlightMatch?.confidencePercent)
            : (spotlightMatch.flatMap { $0.score >= 12 ? $0.confidencePercent : nil })
        let spotlightReason: String? = isAIVerifiedSpotlight
            ? (aiVerifiedQA?.aiMatchedPreparedReason ?? spotlightMatch?.matchReason)
            : spotlightMatch?.matchReason
        let alternativeMatches: [InterviewPreparedAnswerMatcher.Match] = rankedPrepared
            .filter { $0.score >= 12 && $0.answer.id != spotlightAnswer?.id }
            .prefix(2)
            .map { $0 }

        let topKeywords: [String] = {
            if let spotlightAnswer, !spotlightAnswer.keywords.isEmpty {
                return spotlightAnswer.keywords
            }
            return Array((model.displayConversation?.allKeywords ?? []).prefix(8))
        }()
        let topKeywordsIsFromPrepared = (spotlightAnswer?.keywords.isEmpty == false)

        return VStack(alignment: .leading, spacing: 8) {
            // Pinned top keywords bar (very top of the center panel!)
            if !topKeywords.isEmpty {
                HStack(spacing: 6) {
                    Label(topKeywordsIsFromPrepared ? "핵심 키워드" : "대화 키워드", systemImage: "tag.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.teal)
                        .fixedSize()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(topKeywords, id: \.self) { kw in
                                Text(kw)
                                    .font(.system(size: max(11, coachFont - 3), weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.teal.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.teal)
                            }
                        }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 8.5))
                .overlay(RoundedRectangle(cornerRadius: 8.5).strokeBorder(Color.teal.opacity(0.24), lineWidth: 0.8))
            }

            // Manual question / mock practice input bar
            HStack(spacing: 6) {
                TextField("면접 질문을 직접 입력하거나 붙여넣어 STAR 답변 받기…", text: $manualQuestionText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .onSubmit {
                        submitManualQuestion()
                    }
                Button {
                    submitManualQuestion()
                } label: {
                    Label("답변 생성", systemImage: "sparkles")
                        .font(.caption.bold())
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(manualQuestionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.current?.archivedAt != nil)
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if session.pauseAnswerMatching {
                        HStack(spacing: 8) {
                            Image(systemName: "pause.circle.fill")
                                .foregroundStyle(.orange)
                            Text("적절 답변 자동 찾기 중지됨 — 대화 기록·번역만 계속 진행되며, 필요 시 우측 ‘내 답변’을 직접 클릭하거나 ‘방금 질문 답변’을 눌러 사용할 수 있습니다.")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button("다시 켜기") {
                                model.setInterviewAnswerMatchingPaused(false)
                            }
                            .controlSize(.mini)
                            .buttonStyle(.bordered)
                            .tint(.orange)
                        }
                        .padding(9)
                        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.8))
                    }

                    if let spotlightAnswer {
                        preparedAnswerSpotlightCard(
                            answer: spotlightAnswer,
                            confidencePercent: spotlightConfidence,
                            matchReason: spotlightReason,
                            isAIVerified: isAIVerifiedSpotlight,
                            isPinned: pinnedPrepared?.id == spotlightAnswer.id,
                            alternatives: alternativeMatches
                        )
                    }

                    if let relatedMaterials, relatedMaterials.hasSecondaryMaterials {
                        relatedMaterialsCard(relatedMaterials)
                    }

                    if sortedQA.isEmpty {
                        interviewCoachEmptyState
                    } else {
                        ForEach(sortedQA) { item in
                            interviewQACard(item)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .scrollIndicators(.visible)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
        }
        .padding(10)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orange.opacity(0.24), lineWidth: 1))
    }

    @ViewBuilder
    private func relatedMaterialsCard(_ materials: InterviewRelatedMaterials) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                showRelatedMaterials.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showRelatedMaterials ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.purple)
                    Label("이 질문 관련 내 자료", systemImage: "folder.badge.person.crop")
                        .font(.caption2.bold())
                        .foregroundStyle(.purple)

                    if !materials.storyMatches.isEmpty {
                        Text("STAR \(materials.storyMatches.count)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                    if !materials.resumeSnippets.isEmpty {
                        Text("이력 \(materials.resumeSnippets.count)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Color.blue.opacity(0.13), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    if !materials.reverseQuestions.isEmpty {
                        Text("역질문 \(materials.reverseQuestions.count)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Color.green.opacity(0.14), in: Capsule())
                            .foregroundStyle(.green)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            if showRelatedMaterials {
                if !materials.storyMatches.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("추천 STAR 경험 카드")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("STAR 탭 열기") {
                                toolkitTab = .stories
                            }
                            .font(.system(size: 10, weight: .semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(.orange)
                        }
                        ForEach(Array(materials.storyMatches.prefix(2))) { match in
                            let card = match.card
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(card.title)
                                        .font(.system(size: max(12, coachFont - 1.5), weight: .bold))
                                        .foregroundStyle(.primary)
                                    if !card.keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(card.keyMetrics)
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                            .background(Color.teal.opacity(0.13), in: Capsule())
                                            .foregroundStyle(.teal)
                                    }
                                    Spacer()
                                }
                                if !card.action.isEmpty || !card.result.isEmpty {
                                    Text([card.action, card.result].filter { !$0.isEmpty }.joined(separator: " → "))
                                        .font(.system(size: max(11, coachFont - 2.5)))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(7.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.7))
                        }
                    }
                }

                if !materials.resumeSnippets.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("관련 이력 · 경력 발췌")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("프로필 열기") {
                                toolkitTab = .profile
                            }
                            .font(.system(size: 10, weight: .semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(.blue)
                        }
                        ForEach(materials.resumeSnippets, id: \.self) { snippet in
                            Text("• \(snippet)")
                                .font(.system(size: max(11, coachFont - 2)))
                                .foregroundStyle(.primary.opacity(0.9))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                if !materials.reverseQuestions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("지금 물어보기 좋은 역질문")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        ForEach(materials.reverseQuestions) { rq in
                            HStack(alignment: .top, spacing: 6) {
                                Button {
                                    model.toggleInterviewReverseQuestionAsked(rq.id)
                                } label: {
                                    Image(systemName: rq.asked ? "checkmark.circle.fill" : "circle")
                                        .font(.caption2)
                                        .foregroundStyle(rq.asked ? .green : .secondary)
                                        .padding(.top, 2)
                                }
                                .buttonStyle(.plain)
                                Text(rq.text)
                                    .font(.system(size: max(11, coachFont - 2)))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
        .padding(9.5)
        .background(Color.purple.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.purple.opacity(0.24), lineWidth: 0.9))
    }

    @ViewBuilder
    private func preparedAnswerSpotlightCard(
        answer: InterviewPreparedAnswer,
        confidencePercent: Int?,
        matchReason: String?,
        isAIVerified: Bool,
        isPinned: Bool,
        alternatives: [InterviewPreparedAnswerMatcher.Match]
    ) -> some View {
        let placeholders = answer.unfinishedPlaceholders

        VStack(alignment: .leading, spacing: 8) {
            // Top bar: Match indicator / Pinned status + actions
            HStack(spacing: 6) {
                Label(
                    isPinned ? "선택한 내 준비 답변" : (isAIVerified ? "AI 정밀 매칭" : "내 준비 답변 즉시 매칭"),
                    systemImage: isPinned ? "bookmark.fill" : (isAIVerified ? "sparkles" : "bolt.badge.checkmark.fill")
                )
                .font(.system(size: 10.5, weight: .bold))
                .padding(.horizontal, 7).padding(.vertical, 2.5)
                .background(isAIVerified ? Color.indigo : Color.teal, in: Capsule())
                .foregroundStyle(.white)

                if let confidencePercent {
                    Text("\(confidencePercent)% 일치")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((isAIVerified ? Color.indigo : Color.teal).opacity(0.14), in: Capsule())
                        .foregroundStyle(isAIVerified ? .indigo : .teal)
                }

                if let duration = answer.estimatedDuration, !duration.isEmpty {
                    Text(duration)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.11), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    model.interviewAnswerTimer.restart()
                } label: {
                    Label("타이머", systemImage: "stopwatch")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.green)
                .help("이 답변의 말하기 시간을 측정합니다")

                Button {
                    model.toggleInterviewPreparedAnswerUsed(answer.id)
                } label: {
                    Label(answer.usedInInterview ? "답변함" : "미사용", systemImage: answer.usedInInterview ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(answer.usedInInterview ? .green : .secondary)
                }
                .buttonStyle(.plain)
                .help("면접에서 이미 사용한 답변인지 표시합니다")

                Button {
                    editingPreparedAnswer = answer
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("준비 답변 수정 (빈칸 채우기)")

                if isPinned {
                    Button {
                        pinnedPreparedAnswerID = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("선택 고정 해제 (자동 매칭으로 복귀)")
                }
            }

            // Question Title
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if !answer.badge.isEmpty {
                        Text(answer.badge)
                            .font(.system(size: 11, weight: .heavy))
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(Color.teal.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(.teal)
                    }
                    Text(answer.question)
                        .font(.system(size: coachFont + 1, weight: .bold))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !answer.partTitle.isEmpty {
                    Text(answer.partTitle)
                        .font(.system(size: max(10.5, coachFont - 4.5)))
                        .foregroundStyle(.secondary)
                }
                if let matchReason, !matchReason.isEmpty, !isPinned {
                    Text(matchReason)
                        .font(.system(size: max(10.5, coachFont - 4), weight: .medium))
                        .foregroundStyle(isAIVerified ? .indigo : .teal)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Unfilled placeholder alert
            if !placeholders.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text("미완성 빈칸 \(placeholders.count)곳: \(placeholders.joined(separator: ", "))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer()
                    Button("지금 채우기") {
                        editingPreparedAnswer = answer
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(.orange)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            }

            // Main Spoken Script (Teleprompter-ready)
            if !answer.englishAnswer.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("바로 읽기 스크립트", systemImage: "quote.bubble.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                        Spacer()
                        copyMiniButton(text: answer.englishAnswer, id: "prep-\(answer.id)")
                    }
                    coachBodyText(answer.englishAnswer, size: coachFont + 1, weight: .medium, color: .primary)
                }
                .padding(10)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.teal.opacity(0.24), lineWidth: 0.9))
            }

            // Korean Notes & Follow-Up / Backup (collapsible when English script is present)
            let hasNotesOrBackup = !answer.koreanNotes.isEmpty || !answer.followUpOrBackup.isEmpty
            if hasNotesOrBackup {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        showSpotlightDetails.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showSpotlightDetails ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("한글 해설 · 꼬리질문/백업")
                                .font(.caption2.bold())
                            if !answer.followUpOrBackup.isEmpty {
                                Text("백업/꼬리질문 포함")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.indigo.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.indigo)
                            }
                            Spacer()
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    if showSpotlightDetails {
                        if !answer.koreanNotes.isEmpty {
                            VStack(alignment: .leading, spacing: coachBulletSpacing) {
                                ForEach(Array(answer.koreanNotes.enumerated()), id: \.offset) { _, note in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("•")
                                            .font(.system(size: max(11.5, coachFont - 1.5), weight: .bold))
                                            .foregroundStyle(.teal)
                                        coachBodyText(note, size: max(11.5, coachFont - 1.5), weight: .regular, color: .primary.opacity(0.9))
                                    }
                                }
                            }
                        }

                        if !answer.followUpOrBackup.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Label("꼬리질문 대비 · 백업 버전", systemImage: "arrow.triangle.branch")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.indigo)
                                    Spacer()
                                    copyMiniButton(text: answer.followUpOrBackup, id: "prep-fu-\(answer.id)")
                                }
                                coachBodyText(answer.followUpOrBackup, size: max(11.5, coachFont - 1.5), weight: .regular, color: .primary.opacity(0.9))
                            }
                            .padding(8)
                            .background(Color.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.indigo.opacity(0.18), lineWidth: 0.7))
                        }
                    }
                }
            }

            // Action row + Runner-up candidates
            HStack(spacing: 6) {
                Button {
                    model.generateInterviewAnswerFromPrepared(
                        answer,
                        forExistingQAItemID: session.qaItems.first?.id
                    )
                } label: {
                    Label(
                        session.qaItems.isEmpty ? "이 답변으로 AI 연습" : "현재 질문에 맞춰 AI 변형",
                        systemImage: "sparkles"
                    )
                    .font(.caption2.bold())
                }
                .controlSize(.mini)
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(model.current?.archivedAt != nil)

                if !alternatives.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(alternatives) { alt in
                                Button {
                                    pinnedPreparedAnswerID = alt.answer.id
                                } label: {
                                    let label = alt.answer.badge.isEmpty ? String(alt.answer.question.prefix(16)) : "#\(alt.answer.badge) \(String(alt.answer.question.prefix(14)))"
                                    Text("후보 \(label)… (\(alt.confidencePercent)%)")
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                                        .background(Color.secondary.opacity(0.10), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(11)
        .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color.teal.opacity(0.45), lineWidth: 1.3)
        )
    }

    private var interviewCoachEmptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("실시간 인터뷰 답변 어시스턴트", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("면접관 질문을 감지하면 **업로드한 내 준비 답변을 0초 만에 즉시 띄우고**, 질문이 변형되었을 때는 내 답변·이력·STAR 카드를 근거로 AI가 맞춤 변형 초안을 구성합니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(3)

            if session.preparedAnswers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("미리 정리한 면접 답변이 있나요?", systemImage: "text.book.closed.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.teal)
                    Text("Markdown(.md)이나 텍스트(.txt) 답변 가이드를 올려두면, 면접 중 질문이 나올 때마다 내 영어 스크립트·키워드·꼬리질문 백업이 자동으로 매칭됩니다.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                    HStack(spacing: 6) {
                        Button {
                            model.importInterviewPreparedAnswersFromFile(replaceExisting: true)
                            if !model.activeInterview.preparedAnswers.isEmpty {
                                toolkitTab = .prepared
                            }
                        } label: {
                            Label(".md / .txt 파일 업로드", systemImage: "doc.badge.plus")
                                .font(.caption2.bold())
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)

                        Button {
                            showingPastePreparedSheet = true
                        } label: {
                            Label("텍스트 직접 붙여넣기", systemImage: "doc.on.clipboard")
                                .font(.caption2.weight(.semibold))
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.teal.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.teal.opacity(0.24), lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(session.preparedAnswers.isEmpty ? "빠른 연습 질문으로 미리 테스트해보기" : "업로드한 내 질문으로 바로 테스트해보기")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                let samples: [String] = session.preparedAnswers.isEmpty
                    ? [
                        "1분 자기소개와 가장 자신 있는 강점을 말씀해 주세요.",
                        "가장 어려웠던 기술적 문제나 갈등을 해결한 경험을 STAR로 설명해 주세요.",
                        "Why are you interested in this role and our company?"
                    ]
                    : Array(session.preparedAnswers.prefix(3).map(\.question))
                ForEach(samples, id: \.self) { sample in
                    Button {
                        model.askManualInterviewQuestion(sample)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text(sample)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(Color.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.18), lineWidth: 0.8))
    }

    @ViewBuilder
    private func interviewQACard(_ item: InterviewQAItem) -> some View {
        let isLoading = model.loadingInterviewQAIDs.contains(item.id)

        VStack(alignment: .leading, spacing: 8) {
            // Card Header: Category + Source + Time + Pin/Delete
            HStack(spacing: 6) {
                Label(item.category.label, systemImage: item.category.icon)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(item.category.color.opacity(0.14), in: Capsule())
                    .foregroundStyle(item.category.color)

                Text(item.sourceLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(item.createdAt.formatted(.dateTime.hour().minute().second()))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.tertiary)

                Spacer()

                Button {
                    model.interviewAnswerTimer.restart()
                } label: {
                    Label("타이머 시작", systemImage: "stopwatch")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.green)
                .help("이 질문에 대한 답변 시간 측정 시작 (90초 권장)")

                Button {
                    model.toggleInterviewQAPin(item.id)
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.caption2)
                        .foregroundStyle(item.isPinned ? .orange : .secondary)
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "고정 해제" : "상단에 고정")

                Button {
                    model.deleteInterviewQAItem(item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("질문 카드 삭제")
            }

            // Question Text (+ Translation)
            VStack(alignment: .leading, spacing: 3) {
                Text("Q. \(item.question)")
                    .font(.system(size: coachFont, weight: .bold))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let translated = item.translatedQuestion, !translated.isEmpty {
                    Text(translated)
                        .font(.system(size: max(11.5, coachFont - 1.5)))
                        .foregroundStyle(.teal)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // Regeneration Style Controls (30s / 90s STAR / English)
            HStack(spacing: 5) {
                ForEach(InterviewAnswerLengthMode.allCases) { mode in
                    let isCurrent = item.answer?.lengthMode == mode
                    Button {
                        Task { await model.generateInterviewAnswer(for: item.id, lengthMode: mode) }
                    } label: {
                        Text(mode.label)
                            .font(.system(size: 10, weight: isCurrent ? .bold : .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(isCurrent ? Color.orange : Color.secondary.opacity(0.10), in: Capsule())
                            .foregroundStyle(isCurrent ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading)
                }

                Spacer()

                if isLoading {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                        Text("답변 구성 중…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let modelLabel = item.answer?.modelLabel, !modelLabel.isEmpty {
                    Text(modelLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }

            if let errorMsg = item.errorMessage, !errorMsg.isEmpty, !isLoading {
                Text(errorMsg)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            // Structured Answer Body
            if let answer = item.answer {
                VStack(alignment: .leading, spacing: 8) {
                    // 1-Line BLUF Conclusion
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Label("핵심 결론 (먼저 말할 첫 문장)", systemImage: "bolt.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.orange)
                            Spacer()
                            copyMiniButton(text: answer.headline, id: "\(item.id)-headline")
                        }
                        coachBodyText(answer.headline, size: coachFont + 1, weight: .semibold, color: .primary)
                    }
                    .padding(9)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                    // STAR Spoken Bullets
                    if !answer.starBullets.isEmpty {
                        VStack(alignment: .leading, spacing: coachBulletSpacing) {
                            Text("말하기 포인트 (STAR)")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            ForEach(Array(answer.starBullets.enumerated()), id: \.offset) { idx, bullet in
                                let badgeSize = max(17, min(26, coachFont * 1.12))
                                HStack(alignment: .top, spacing: 7) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: max(10, min(14, coachFont * 0.65)), weight: .bold).monospacedDigit())
                                        .foregroundStyle(.orange)
                                        .frame(width: badgeSize, height: badgeSize)
                                        .background(Color.orange.opacity(0.14), in: Circle())
                                        .padding(.top, 1)
                                    coachBodyText(bullet, size: coachFont, weight: .medium, color: .primary)
                                }
                            }
                        }
                    }

                    // English Spoken Script (when requested or English interview)
                    if let eng = answer.englishScript, !eng.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Label("English Spoken Script", systemImage: "globe")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.indigo)
                                Spacer()
                                copyMiniButton(text: eng, id: "\(item.id)-en")
                            }
                            coachBodyText(eng, size: coachFont, weight: .medium, color: .primary)
                        }
                        .padding(9)
                        .background(Color.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.indigo.opacity(0.18), lineWidth: 0.7))
                    }

                    // Likely Follow-Up Question Prep
                    if let followUp = answer.likelyFollowUp, !followUp.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.caption2.bold())
                                .foregroundStyle(.teal)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("예상 꼬리질문 · 대비")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.teal)
                                coachBodyText(followUp, size: max(11.5, coachFont - 1.5), weight: .regular, color: .primary.opacity(0.88))
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.teal.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                    }

                    // Matched Story Badges
                    if !answer.matchedStoryTitles.isEmpty {
                        HStack(spacing: 5) {
                            Text("반영된 내 경험:")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(answer.matchedStoryTitles, id: \.self) { title in
                                Text(title)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                                    .background(Color.purple.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                }
            }
        }
        .padding(11)
        .background(Color.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(item.isPinned ? Color.orange.opacity(0.45) : Color.secondary.opacity(0.18), lineWidth: item.isPinned ? 1.2 : 0.8)
        )
    }

    private func copyMiniButton(text: String, id: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copiedID = id
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                if copiedID == id { copiedID = nil }
            }
        } label: {
            Label(copiedID == id ? "복사됨" : "복사", systemImage: copiedID == id ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(copiedID == id ? .green : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func submitManualQuestion() {
        let q = manualQuestionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        manualQuestionText = ""
        model.askManualInterviewQuestion(q)
    }

    // MARK: - Panel 3: Interview Toolkit (STAR Story Bank, Reverse Questions, Profile, Dictionary)

    private var interviewToolkitPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Isolated fixed-height interviewer utterance box pinned to top of right panel
            // so high-frequency STT interim updates never redraw the rest of the window.
            FixedInterviewerTurnBoxView(
                liveTurnStore: model.interviewLiveTurn,
                latestFinalized: session.qaItems.first,
                isListening: model.listening,
                isMatchingPaused: session.pauseAnswerMatching,
                fontSize: toolkitFont,
                onDiscard: { model.discardActiveInterviewerTurn() },
                onCommitNow: { model.commitActiveInterviewerTurnNow() }
            )

            Picker("인터뷰 도구", selection: $toolkitTab) {
                ForEach(ToolkitTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)

            switch toolkitTab {
            case .prepared:
                preparedAnswersTab
            case .stories:
                storyBankTab
            case .reverse:
                reverseQuestionsTab
            case .profile:
                profileResumeTab
            case .dictionary:
                PresentationDictionaryView(model: model)
            }
        }
        .padding(10)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.16), lineWidth: 0.8))
    }

    private var preparedAnswersTab: some View {
        let matchLookup: [UUID: InterviewPreparedAnswerMatcher.Match] = {
            guard let q = activeQuestionForMatching, !session.preparedAnswers.isEmpty else { return [:] }
            return model.interviewRenderCache.matchSnapshot(
                question: q.text,
                translated: q.translated,
                category: q.category,
                session: session
            ).matchLookup
        }()

        let query = preparedSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [InterviewPreparedAnswer] = {
            let base = session.preparedAnswers.filter { item in
                if showOnlyUnfinishedPrepared && item.unfinishedPlaceholders.isEmpty {
                    return false
                }
                guard !query.isEmpty else { return true }
                let hay = ([item.badge, item.partTitle, item.question, item.englishAnswer, item.followUpOrBackup]
                    + item.koreanNotes + item.keywords)
                    .joined(separator: " ")
                    .lowercased()
                return hay.contains(query)
            }
            return preparedSortMode.sort(
                base,
                matches: matchLookup,
                ascending: preparedSortAscending
            )
        }()

        let unfinishedItemCount = session.preparedAnswers.filter { !$0.unfinishedPlaceholders.isEmpty }.count

        return VStack(alignment: .leading, spacing: 7) {
            // Header row: count + upload/paste/add actions
            HStack(spacing: 5) {
                Text(session.preparedAnswers.isEmpty ? "내 준비 답변" : "내 답변 (\(session.preparedAnswers.count))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                Button {
                    model.importInterviewPreparedAnswersFromFile(replaceExisting: true)
                    pinnedPreparedAnswerID = nil
                } label: {
                    Label("업로드", systemImage: "doc.badge.plus")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(.teal)
                .help(".md 또는 .txt 면접 답변 가이드 파일을 불러옵니다")

                Button {
                    showingPastePreparedSheet = true
                } label: {
                    Label("붙여넣기", systemImage: "doc.on.clipboard")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .help("답변 마크다운/텍스트를 직접 붙여넣어 등록합니다")

                Button {
                    addingNewPreparedAnswer = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.teal)
                }
                .buttonStyle(.plain)
                .help("개별 준비 답변 1개 직접 추가")
            }

            if let guideTitle = session.preparedGuideTitle, !guideTitle.isEmpty, !session.preparedAnswers.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.teal)
                    Text(guideTitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if unfinishedItemCount > 0 {
                        Button {
                            showOnlyUnfinishedPrepared.toggle()
                        } label: {
                            Text("빈칸 \(unfinishedItemCount)")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(showOnlyUnfinishedPrepared ? Color.orange : Color.orange.opacity(0.14), in: Capsule())
                                .foregroundStyle(showOnlyUnfinishedPrepared ? .white : .orange)
                        }
                        .buttonStyle(.plain)
                        .help("아직 채우지 않은 [빈칸]이 남아있는 답변만 모아봅니다")
                    }
                }
            }

            if !session.preparedAnswers.isEmpty {
                HStack(spacing: 5) {
                    TextField("질문 · 키워드 · 내용 검색…", text: $preparedSearchText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    Menu {
                        ForEach(InterviewPreparedAnswerSortMode.allCases) { mode in
                            Button {
                                preparedSortModeRaw = mode.rawValue
                            } label: {
                                if preparedSortMode == mode {
                                    Label(mode.label, systemImage: "checkmark")
                                } else {
                                    Label(mode.label, systemImage: mode.icon)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 9, weight: .bold))
                            Text(preparedSortMode.label)
                                .font(.system(size: 10, weight: .bold))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6.5).padding(.vertical, 3)
                        .background(Color.teal.opacity(0.14), in: Capsule())
                        .foregroundStyle(.teal)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("내 답변 정렬 기준 선택 (매칭순 · 번호순 · 가나다순 · 카테고리순 · 미사용 우선 · 빈칸 우선)")

                    Button {
                        preparedSortAscending.toggle()
                    } label: {
                        Image(systemName: preparedSortAscending ? "arrow.up" : "arrow.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 20, height: 20)
                            .background(Color.secondary.opacity(0.11), in: Circle())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("정렬 순서 반전 (오름차순 / 내림차순)")
                }
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 7) {
                    if session.preparedAnswers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("나의 예상 질문·답변을 미리 올려두세요", systemImage: "text.book.closed.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.teal)
                            Text("• `### ★. Why Anthropic?`, `### 1. ...` 같은 마스터 가이드 Markdown을 자동 분석합니다.\n• 영어 답변, 한글 해설, 꼬리질문/백업 버전, 핵심 키워드, `[빈칸]`까지 구조화되어 저장됩니다.\n• 면접 중 질문이 들리면 일치하는 내 답변이 중앙 화면 상단에 **0초 만에 자동 표시**되고, AI 변형 답변도 내 스크립트를 최우선 근거로 삼습니다.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineSpacing(3)

                            HStack(spacing: 6) {
                                Button {
                                    model.importInterviewPreparedAnswersFromFile(replaceExisting: true)
                                } label: {
                                    Label("파일 업로드", systemImage: "doc.badge.plus")
                                        .font(.caption2.bold())
                                }
                                .controlSize(.small)
                                .buttonStyle(.borderedProminent)
                                .tint(.teal)

                                Button {
                                    showingPastePreparedSheet = true
                                } label: {
                                    Label("텍스트 붙여넣기", systemImage: "doc.on.clipboard")
                                        .font(.caption2.weight(.semibold))
                                }
                                .controlSize(.small)
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.teal.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.teal.opacity(0.22), lineWidth: 0.8))
                    } else if filtered.isEmpty {
                        Text("조건에 맞는 준비 답변이 없습니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                    } else {
                        ForEach(filtered) { item in
                            preparedAnswerRowCard(
                                item: item,
                                match: matchLookup[item.id],
                                isPinned: pinnedPreparedAnswerID == item.id
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .scrollIndicators(.visible)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private func preparedAnswerRowCard(
        item: InterviewPreparedAnswer,
        match: InterviewPreparedAnswerMatcher.Match?,
        isPinned: Bool
    ) -> some View {
        let isStrongMatch = (match?.score ?? 0) >= 12
        let blankCount = item.unfinishedPlaceholders.count

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if !item.badge.isEmpty {
                    Text(item.badge)
                        .font(.system(size: 10, weight: .heavy))
                        .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                        .background((isPinned || isStrongMatch ? Color.teal : Color.secondary).opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(isPinned || isStrongMatch ? .teal : .primary)
                }

                if isStrongMatch, let match {
                    Text("\(match.confidencePercent)% 매칭")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                        .background(Color.teal, in: Capsule())
                        .foregroundStyle(.white)
                }

                if blankCount > 0 {
                    Text("빈칸 \(blankCount)")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }

                Spacer()

                Button {
                    model.toggleInterviewPreparedAnswerUsed(item.id)
                } label: {
                    Image(systemName: item.usedInInterview ? "checkmark.circle.fill" : "circle")
                        .font(.caption2)
                        .foregroundStyle(item.usedInInterview ? .green : .secondary)
                }
                .buttonStyle(.plain)
                .help("이미 답변함 표시")

                Button {
                    editingPreparedAnswer = item
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("준비 답변 수정")

                Button {
                    if pinnedPreparedAnswerID == item.id { pinnedPreparedAnswerID = nil }
                    model.deleteInterviewPreparedAnswer(item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("준비 답변 삭제")
            }

            Text(item.question)
                .font(.system(size: toolkitFont, weight: .bold))
                .foregroundStyle(item.usedInInterview ? .secondary : .primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            let previewText = !item.englishAnswer.isEmpty
                ? item.englishAnswer.replacingOccurrences(of: "\n", with: " ")
                : (item.koreanNotes.first ?? "")
            if !previewText.isEmpty {
                Text(previewText)
                    .font(.system(size: max(10.5, toolkitFont - 1.5)))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !item.keywords.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(item.keywords.prefix(3)), id: \.self) { kw in
                        Text(kw)
                            .font(.system(size: max(9.5, toolkitFont - 2.5), weight: .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Color.teal.opacity(0.10), in: Capsule())
                            .foregroundStyle(.teal)
                    }
                }
            }
        }
        .padding(8.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isPinned ? Color.teal.opacity(0.10) : (isStrongMatch ? Color.teal.opacity(0.055) : Color(nsColor: .textBackgroundColor)),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    isPinned ? Color.teal : (isStrongMatch ? Color.teal.opacity(0.45) : Color.secondary.opacity(0.16)),
                    lineWidth: isPinned ? 1.5 : (isStrongMatch ? 1.1 : 0.8)
                )
        )
        .opacity(item.usedInInterview ? 0.62 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .onTapGesture {
            if pinnedPreparedAnswerID == item.id {
                pinnedPreparedAnswerID = nil
            } else {
                pinnedPreparedAnswerID = item.id
            }
        }
    }

    private var storyBankTab: some View {
        let rankedMatches: [InterviewAssistantEngine.StoryMatch] = {
            if let q = activeQuestionForMatching {
                return InterviewAssistantEngine.rankedStories(
                    for: q.text,
                    category: q.category,
                    stories: session.storyCards
                )
            }
            return session.storyCards.map { InterviewAssistantEngine.StoryMatch(card: $0, score: 0, matchedKeywords: []) }
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("내 STAR 경험 카드 (\(session.storyCards.count))")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.showingStoryBank = true
                } label: {
                    Label("모아보기", systemImage: "rectangle.stack.fill")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.13), in: Capsule())
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help("스토리 뱅크 전체 모아보기 창을 열어 모든 STAR 스토리를 관리·재활용합니다")

                Button {
                    addingNewStory = true
                } label: {
                    Label("카드 추가", systemImage: "plus.circle.fill")
                        .font(.caption2.bold())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(rankedMatches) { match in
                        let card = match.card
                        let isMatched = match.score >= 5
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                if isMatched {
                                    Label("추천 매칭", systemImage: "sparkles")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                                        .background(Color.orange, in: Capsule())
                                        .foregroundStyle(.white)
                                }
                                Label(card.category.label, systemImage: card.category.icon)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(card.category.color.opacity(0.14), in: Capsule())
                                    .foregroundStyle(card.category.color)

                                Spacer()

                                Button {
                                    model.toggleInterviewStoryUsed(card.id)
                                } label: {
                                    Label(card.usedInInterview ? "사용함" : "미사용", systemImage: card.usedInInterview ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(card.usedInInterview ? .green : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help("면접에서 이미 언급한 경험인지 표시해 중복 답변을 방지합니다")

                                Button {
                                    editingStory = card
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("STAR 카드 수정")

                                Button {
                                    model.deleteInterviewStoryCard(card.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("STAR 카드 삭제")
                            }

                            Text(card.title)
                                .font(.system(size: toolkitFont + 0.5, weight: .bold))
                                .foregroundStyle(card.usedInInterview ? .secondary : .primary)

                            if !card.keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("수치: \(card.keyMetrics)")
                                    .font(.system(size: max(10, toolkitFont - 2), weight: .bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.teal)
                            }

                            VStack(alignment: .leading, spacing: 2.5) {
                                if !card.situation.isEmpty {
                                    Text("S/T: \(card.situation)")
                                        .font(.system(size: max(11, toolkitFont - 1)))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !card.action.isEmpty {
                                    Text("A: \(card.action)")
                                        .font(.system(size: max(11, toolkitFont - 1)))
                                        .foregroundStyle(.primary.opacity(0.88))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !card.result.isEmpty {
                                    Text("R: \(card.result)")
                                        .font(.system(size: max(11, toolkitFont - 1), weight: .medium))
                                        .foregroundStyle(.teal)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isMatched ? Color.orange.opacity(0.065) : Color(nsColor: .textBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(isMatched ? Color.orange.opacity(0.45) : Color.secondary.opacity(0.16), lineWidth: isMatched ? 1.2 : 0.8)
                        )
                        .opacity(card.usedInInterview ? 0.65 : 1.0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .scrollIndicators(.visible)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
        }
    }

    private var reverseQuestionsTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("면접관에게 물어볼 역질문 추가…", text: $newReverseQuestionText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit {
                        addReverseQuestion()
                    }
                Button("추가") {
                    addReverseQuestion()
                }
                .controlSize(.small)
                .disabled(newReverseQuestionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(session.reverseQuestions) { item in
                        HStack(alignment: .top, spacing: 7) {
                            Button {
                                model.toggleInterviewReverseQuestionAsked(item.id)
                            } label: {
                                Image(systemName: item.asked ? "checkmark.circle.fill" : "circle")
                                    .font(.caption)
                                    .foregroundStyle(item.asked ? .green : .secondary)
                                    .padding(.top, 2)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.category)
                                    .font(.system(size: max(9.5, toolkitFont - 2.5), weight: .bold))
                                    .foregroundStyle(.indigo)
                                Text(item.text)
                                    .font(.system(size: toolkitFont))
                                    .foregroundStyle(item.asked ? .secondary : .primary)
                                    .strikethrough(item.asked)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            Button {
                                model.removeInterviewReverseQuestion(item.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(8)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.15), lineWidth: 0.7))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .scrollIndicators(.visible)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
        }
    }

    private func addReverseQuestion() {
        let trimmed = newReverseQuestionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.addInterviewReverseQuestion(category: newReverseCategory, text: trimmed)
        newReverseQuestionText = ""
    }

    private var profileResumeTab: some View {
        let roleBinding = Binding<String>(
            get: { session.targetRole },
            set: { val in model.mutateInterview { $0.targetRole = val } }
        )
        let companyBinding = Binding<String>(
            get: { session.companyName },
            set: { val in model.mutateInterview { $0.companyName = val } }
        )
        let resumeBinding = Binding<String>(
            get: { session.resumeSummary },
            set: { val in model.mutateInterview { $0.resumeSummary = val } }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("내 프로필 · 핵심 이력 (AI 답변 근거)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.importInterviewResumeFromFile()
                } label: {
                    Label("파일 불러오기", systemImage: "doc.badge.plus")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .help(".txt, .md, .pdf, .docx 이력서 요약을 불러오고 지식은행에 자동 보관합니다")

                Menu {
                    let bankResumes = model.knowledgeBank.documents.filter { !$0.isPPTX }
                    if bankResumes.isEmpty {
                        Button("지식은행 열기…") {
                            model.showingKnowledgeBank = true
                        }
                    } else {
                        ForEach(bankResumes.prefix(10)) { doc in
                            Button {
                                model.applyKnowledgeDocumentAsInterviewResume(doc)
                            } label: {
                                Text("\(doc.title) · \(doc.category.label)")
                            }
                        }
                        Divider()
                        Button {
                            model.showingKnowledgeBank = true
                        } label: {
                            Label("지식은행 전체 열기…", systemImage: "books.vertical")
                        }
                    }
                } label: {
                    Label("지식은행", systemImage: "books.vertical")
                        .font(.caption2.weight(.semibold))
                }
                .menuStyle(.borderedButton)
                .controlSize(.mini)
                .fixedSize()
                .help("지식은행에 보관된 이력서·참고 파일을 바로 재활용합니다")
            }

            HStack(spacing: 6) {
                TextField("지원 회사 (예: Google)", text: companyBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                TextField("지원 포지션 (예: Staff Engineer)", text: roleBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
            }

            Text("주요 경력 · 프로젝트 성과 · 기술 스택을 적어두면 AI가 내 실제 경험에 맞춰 답변을 생성합니다.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            TextEditor(text: resumeBinding)
                .font(.system(size: toolkitFont))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(8)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .layoutPriority(1)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.20), lineWidth: 0.8))
        }
    }
}

// MARK: - Isolated Fixed-Height Live Interviewer Turn Leaf View

private struct FixedInterviewerTurnBoxView: View {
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

private struct InterviewAnswerStopwatchView: View {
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

// MARK: - STAR Story Card Add/Edit Sheet

private struct InterviewStoryEditorSheet: View {
    let initial: InterviewStoryCard?
    let onSave: (InterviewStoryCard) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var category: InterviewQuestionCategory
    @State private var situation: String
    @State private var action: String
    @State private var result: String
    @State private var keyMetrics: String
    @State private var tagsText: String

    init(initial: InterviewStoryCard?, onSave: @escaping (InterviewStoryCard) -> Void, onCancel: @escaping () -> Void) {
        self.initial = initial
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: initial?.title ?? "")
        _category = State(initialValue: initial?.category ?? .behavioral)
        _situation = State(initialValue: initial?.situation ?? "")
        _action = State(initialValue: initial?.action ?? "")
        _result = State(initialValue: initial?.result ?? "")
        _keyMetrics = State(initialValue: initial?.keyMetrics ?? "")
        _tagsText = State(initialValue: initial?.tags.joined(separator: ", ") ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(initial == nil ? "새 STAR 경험 카드 추가" : "STAR 경험 카드 수정")
                    .font(.headline)
                Spacer()
            }

            HStack(spacing: 8) {
                TextField("경험 제목 (예: 검색 지연시간 45% 단축)", text: $title)
                    .textFieldStyle(.roundedBorder)
                Picker("카테고리", selection: $category) {
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 150)
            }

            TextField("핵심 수치 (예: 지연 45% 절감 · 월 3천만원 비용 절감)", text: $keyMetrics)
                .textFieldStyle(.roundedBorder)

            TextField("매칭 키워드 태그 (쉼표 구분: 성능, 장애, 리더십, latency)", text: $tagsText)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 4) {
                Text("Situation / Task (상황·과제)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("어떤 문제나 목표가 있었나요?", text: $situation, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Action (내가 직접 실행한 핵심 행동)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("본인이 주도한 설계·결단·협업 내용을 적어주세요", text: $action, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...5)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Result (정량 성과 및 배운 점)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("구체적 수치와 조직/비즈니스 임팩트", text: $result, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("저장") {
                    let tags = tagsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let card = InterviewStoryCard(
                        id: initial?.id ?? UUID(),
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        category: category,
                        situation: situation.trimmingCharacters(in: .whitespacesAndNewlines),
                        action: action.trimmingCharacters(in: .whitespacesAndNewlines),
                        result: result.trimmingCharacters(in: .whitespacesAndNewlines),
                        keyMetrics: keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines),
                        tags: tags,
                        usedInInterview: initial?.usedInInterview ?? false
                    )
                    onSave(card)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 520)
    }
}

// MARK: - Prepared Answer Paste Sheet

private struct InterviewPreparedPasteSheet: View {
    let hasExistingAnswers: Bool
    let onImport: (String, Bool) -> Void
    let onCancel: () -> Void

    @State private var rawText: String = ""
    @State private var replaceExisting: Bool = true

    private var previewParse: InterviewPreparedGuideParseResult {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return InterviewPreparedGuideParseResult(guideTitle: nil, targetRoleHint: nil, companyHint: nil, answers: [])
        }
        return InterviewPreparedAnswerParser.parse(rawText)
    }

    var body: some View {
        let parsed = previewParse
        let blankCount = parsed.answers.reduce(0) { $0 + $1.unfinishedPlaceholders.count }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("내 면접 답변 가이드 붙여넣기", systemImage: "doc.on.clipboard")
                    .font(.headline)
                Spacer()
                if !parsed.answers.isEmpty {
                    HStack(spacing: 5) {
                        Text("인식됨: \(parsed.answers.count)개 질문")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.teal.opacity(0.15), in: Capsule())
                            .foregroundStyle(.teal)
                        if blankCount > 0 {
                            Text("빈칸 \(blankCount)곳")
                                .font(.caption2.bold())
                                .padding(.horizontal, 7).padding(.vertical, 2.5)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            Text("Markdown(`### ★. Why Anthropic?`, `### 1. ...`, `**영어 답변**`, `**한글 해설**`, `**핵심 키워드**`) 또는 일반 `Q:` / `A:` 텍스트를 그대로 붙여넣으면 질문별로 자동 분리됩니다.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineSpacing(2)

            TextEditor(text: $rawText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(8)
                .frame(minHeight: 280, maxHeight: 380)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))

            HStack {
                if hasExistingAnswers {
                    Picker("가져오기 방식", selection: $replaceExisting) {
                        Text("기존 목록 덮어쓰기").tag(true)
                        Text("기존 목록 뒤에 추가").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }

                Spacer()

                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])

                Button(parsed.answers.isEmpty ? "불러오기" : "\(parsed.answers.count)개 불러오기") {
                    onImport(rawText, replaceExisting)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(parsed.answers.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 640)
    }
}

// MARK: - Prepared Answer Add/Edit Sheet

private struct InterviewPreparedAnswerEditorSheet: View {
    let initial: InterviewPreparedAnswer?
    let onSave: (InterviewPreparedAnswer) -> Void
    let onCancel: () -> Void

    @State private var badge: String
    @State private var partTitle: String
    @State private var question: String
    @State private var category: InterviewQuestionCategory
    @State private var estimatedDuration: String
    @State private var englishAnswer: String
    @State private var koreanNotesText: String
    @State private var followUpOrBackup: String
    @State private var keywordsText: String

    init(
        initial: InterviewPreparedAnswer?,
        onSave: @escaping (InterviewPreparedAnswer) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initial = initial
        self.onSave = onSave
        self.onCancel = onCancel
        _badge = State(initialValue: initial?.badge ?? "")
        _partTitle = State(initialValue: initial?.partTitle ?? "")
        _question = State(initialValue: initial?.question ?? "")
        _category = State(initialValue: initial?.category ?? .general)
        _estimatedDuration = State(initialValue: initial?.estimatedDuration ?? "")
        _englishAnswer = State(initialValue: initial?.englishAnswer ?? "")
        _koreanNotesText = State(initialValue: initial?.koreanNotes.joined(separator: "\n") ?? "")
        _followUpOrBackup = State(initialValue: initial?.followUpOrBackup ?? "")
        _keywordsText = State(initialValue: initial?.keywords.joined(separator: ", ") ?? "")
    }

    private var remainingPlaceholders: [String] {
        let temp = InterviewPreparedAnswer(
            question: question,
            englishAnswer: englishAnswer,
            followUpOrBackup: followUpOrBackup
        )
        return temp.unfinishedPlaceholders
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(initial == nil ? "내 준비 답변 추가" : "내 준비 답변 수정")
                    .font(.headline)
                Spacer()
                if !remainingPlaceholders.isEmpty {
                    Text("남은 빈칸 \(remainingPlaceholders.count)개")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            if !remainingPlaceholders.isEmpty {
                Text("아래 대괄호 빈칸을 실제 사실/수치로 바꿔 저장하세요: \(remainingPlaceholders.joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            HStack(spacing: 8) {
                TextField("번호 (예: ★, 1)", text: $badge)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                TextField("예상 질문 (예: Why Anthropic?)", text: $question)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                TextField("섹션/파트 (선택)", text: $partTitle)
                    .textFieldStyle(.roundedBorder)
                TextField("예상 시간 (예: 약 40초)", text: $estimatedDuration)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                Picker("분류", selection: $category) {
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 140)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("바로 읽기 답변 스크립트 (영어 또는 한국어)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $englishAnswer)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 130)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("한글 해설 · 핵심 포인트 (줄바꿈으로 항목 구분)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $koreanNotesText)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 75)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("꼬리질문 대비 · 백업 버전 (선택)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $followUpOrBackup)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 70)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            TextField("핵심 키워드 (쉼표 구분: frontier of LLMs, safe & trustworthy, tight feedback loop)", text: $keywordsText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("저장") {
                    let notes = koreanNotesText
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let keywords = keywordsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let duration = estimatedDuration.trimmingCharacters(in: .whitespacesAndNewlines)
                    let updated = InterviewPreparedAnswer(
                        id: initial?.id ?? UUID(),
                        badge: badge.trimmingCharacters(in: .whitespacesAndNewlines),
                        partTitle: partTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                        question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                        englishAnswer: englishAnswer.trimmingCharacters(in: .whitespacesAndNewlines),
                        koreanNotes: notes,
                        followUpOrBackup: followUpOrBackup.trimmingCharacters(in: .whitespacesAndNewlines),
                        keywords: keywords,
                        estimatedDuration: duration.isEmpty ? nil : duration,
                        category: category,
                        usedInInterview: initial?.usedInInterview ?? false
                    )
                    onSave(updated)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 600)
    }
}

/// Isolated leaf view for Interview Mode's rolling bilingual live subtitle board.
/// Observes ONLY `LiveSTTDisplayStore` so high-frequency STT interim words never redraw the full workspace.
/// Retains the last 3 finalized sentences alongside their matched/streaming Korean translations
/// so sentences never vanish before the user finishes reading them, and supports 1-click Freeze ("읽기 고정").
private struct InterviewLiveSubtitleBoard: View {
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
