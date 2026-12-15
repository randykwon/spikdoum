import SwiftUI
import AppKit

struct PresentationWorkspaceView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pptSync: PPTSlideSyncMonitor
    @Environment(\.openWindow) private var openWindow
    @State private var referenceTab: CueCardReadabilityFormatter.ReferenceKind?
    @State private var editingNotes = false
    @State private var rightTab: RightCompanionTab = .checklist
    @State private var selectedCategory: SignpostingCategory = .opening
    @State private var newChecklistText = ""
    @State private var newPhraseText = ""
    @State private var newPhraseMeaning = ""
    @State private var showingAddPhrase = false
    @State private var phraseSearch = ""
    @State private var copiedPhraseID: UUID? = nil
    @State private var qaCompanionMode: QACompanionMode = .liveCoach
    @State private var readingCaptions: [ConversationBlock] = []
    @State private var captionConversationID: UUID?
    @State private var holdCaptionList = false
    @State private var liveCaptionDragStart: Double? = nil
    @State private var focusedCueBlockID: String? = nil
    @State private var readingPositions = CueReadingPositions()
    @StateObject private var cueOverlay = PPTCueOverlay()
    @State private var directCues = SlideCueOverlay()
    @State private var showingCardReadabilityPopover = false
    @AppStorage("presentationShowCardStripV1") private var showCardStrip = false
    @State private var showOnlyUnmentionedCues = false
    @State private var quickEditingCardIndex: Int? = nil
    @State private var accessoryTab: PresentationAccessoryTab = .tools
    @AppStorage("presentationAccessoryOpenV1") private var accessoryOpen = false
    @AppStorage("presentationHeaderExpandedV2") private var headerExpanded = false
    @AppStorage("presentationLiveSTTCollapsedV1") private var liveCaptionCollapsed = false
    @AppStorage("presentationLiveSTTSlotHeightV1") private var liveCaptionSlotHeight: Double = 116
    @AppStorage("presentationCueCardSpacingModeV1") private var cueCardSpacingRaw: String = CueCardSpacingMode.comfortable.rawValue
    @AppStorage("presentationCueCardFocusModeV1") private var cueCardFocusMode: Bool = false
    @AppStorage("presentationCueCardHighlightMetricsV1") private var cueCardHighlightMetrics: Bool = true
    @AppStorage("presentationCueCardLanguageFilterV1") private var cueCardLanguageFilterRaw: String = CueCardLanguageFilter.all.rawValue
    @AppStorage("presentationCueCardTrackSpeechV1") private var cueCardTrackSpeech: Bool = true
    @AppStorage("presentationUpcomingHighlightsOpenV1") private var showUpcomingHighlights: Bool = true
    @AppStorage("presentationUpcomingHighlightsHiddenV1") private var hideUpcomingHighlightsPanel: Bool = false
    @AppStorage("presentationFlowPanelVisibleV1") private var showFlowPanel: Bool = true

    private var cueCardSpacingMode: CueCardSpacingMode {
        CueCardSpacingMode(rawValue: cueCardSpacingRaw) ?? .comfortable
    }

    private var cueCardLanguageFilter: CueCardLanguageFilter {
        CueCardLanguageFilter(rawValue: cueCardLanguageFilterRaw) ?? .all
    }

    init(model: AppModel) {
        self.model = model
        self.pptSync = model.pptSlideSync
    }

    enum RightCompanionTab: String, CaseIterable {
        case checklist = "체크리스트"
        case questions = "질문기록"
        case phrases = "전환구"
        case dictionary = "표현 사전"
    }

    enum QACompanionMode {
        case liveCoach
        case questions
        case dictionary
    }

    private enum PresentationAccessoryTab: String, CaseIterable {
        case tools = "보조 도구"
        case flow = "발표 플로우"
        case slides = "슬라이드"

        var icon: String {
            switch self {
            case .tools: return "checklist"
            case .flow: return "point.topleft.down.to.point.bottomright.curvepath.fill"
            case .slides: return "play.rectangle.on.rectangle.fill"
            }
        }
    }

    private func toggleAccessory(_ tab: PresentationAccessoryTab) {
        let shouldClose = accessoryOpen && accessoryTab == tab
        accessoryTab = tab
        accessoryOpen = !shouldClose
        model.setSlidePreviewPanelVisible(accessoryOpen && tab == .slides)
    }

    private var session: PresentationSession { model.activePresentation }
    private var cards: [PresentationCueCard] { model.presentationRenderCache.cards(for: session.notesMarkdown) }
    private var activeIndex: Int {
        guard !cards.isEmpty else { return 0 }
        return min(max(0, session.activeCardIndex), cards.count - 1)
    }
    private var activeCard: PresentationCueCard? {
        cards.indices.contains(activeIndex) ? cards[activeIndex] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: headerExpanded ? 8 : 6) {
            presenterControlHeader
            if let error = model.presentationError ?? pptSync.lastControlError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).font(.caption).foregroundStyle(.orange)
                    Spacer()
                    if error.contains("자동화 권한") {
                        Link("자동화 권한 열기", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                            .font(.caption.bold())
                    }
                    Button {
                        model.presentationError = nil
                        pptSync.lastControlError = nil
                    } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            if let pendingDeck = model.linkedPPTNotesPendingUpdate {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass").foregroundStyle(.indigo)
                    Text("연결된 PowerPoint ‘\(pendingDeck)’의 발표자 메모를 가져올까요? (현재 직접 편집한 메모가 있어 자동으로 덮어쓰지 않았습니다.)")
                        .font(.caption)
                        .foregroundStyle(.primary)
                    Spacer()
                    Button("PPT 메모 가져오기") {
                        Task { await model.syncLinkedPPTNotes(force: true) }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                    .disabled(pptSync.isImportingNotes)
                    Button {
                        model.linkedPPTNotesPendingUpdate = nil
                    } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }

            if session.inQAMode {
                presentationQADockWorkspace
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(1)
            } else {
                presentationNormalDockWorkspace
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(1)
            }
        }
        .overlay(alignment: .trailing) {
            if referenceTab != nil {
                CueReferencePanel(cache: model.presentationRenderCache, markdown: session.notesMarkdown,
                                  current: activeIndex, selection: $referenceTab,
                                  detach: { kind, term in
                                      referenceTab = nil
                                      cueOverlay.references.show(model: model, kind: kind, query: term)
                                  })
                    .frame(maxWidth: 395, maxHeight: .infinity)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.16), radius: 10, x: -4)
                    .padding(6)
            }
        }
        .onChange(of: activeIndex) { _, _ in
            focusedCueBlockID = nil
            quickEditingCardIndex = nil
        }
        .onChange(of: activeCard?.index, initial: true) { _, _ in
            model.cuePageStartedAt = Date()
        }
        .onChange(of: model.selectedID) { _, _ in
            model.cuePageStartedAt = Date()
            referenceTab = nil
            cueOverlay.references.close()
            directCues.close()
        }
        .onAppear {
            model.ensurePresentationSession()
            if pptSync.autoImportNotes && !pptSync.isEnabled {
                pptSync.setEnabled(true)
            } else {
                pptSync.refreshNow()
            }
            if model.showSlidePreviewPanel {
                model.startPresentationSlidePreview()
            }
        }
        .onDisappear {
            cueOverlay.close()
            cueOverlay.references.close()
            directCues.close()
            model.slidePreviewCapturer.stopLivePreview()
        }
        .onChange(of: pptSync.currentSlideNumber) { _, _ in
            if model.showSlidePreviewPanel {
                model.syncSlidePreviewDeckHints()
                model.slidePreviewCapturer.triggerImmediateRefresh()
            }
        }
        .onChange(of: pptSync.presentationName) { _, _ in
            if model.showSlidePreviewPanel {
                model.syncSlidePreviewDeckHints()
                model.slidePreviewCapturer.triggerImmediateRefresh()
            }
        }
        .onChange(of: pptSync.isSlideShowRunning) { _, _ in
            if model.showSlidePreviewPanel {
                model.syncSlidePreviewDeckHints()
                model.slidePreviewCapturer.triggerImmediateRefresh()
            }
        }
    }

    // MARK: - Top Control Header + Traffic-Light Pace Bar

    private var floatingCueButton: some View {
        Button {
            cueOverlay.toggle(model: model, positions: readingPositions, direct: directCues)
        } label: {
            Label(cueOverlay.visible ? "플로팅 닫기" : "플로팅 큐카드", systemImage: cueOverlay.visible ? "pip.exit" : "pip.enter")
                .font(.callout.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .tint(cueOverlay.visible ? .secondary : .indigo)
        .help("PPT 위에 큐카드 열기 또는 닫기 (⇧⌘P) · 전체 화면 공유 시 청중에게 보일 수 있으므로 PPT 창만 공유하세요.")
    }

    private var presenterControlHeader: some View {
        let paceMetrics = SpeakingPaceCalculator.calculate(
            spans: model.current?.transcriptSpans ?? [],
            referenceDate: Date()
        )

        let qCount = session.resolvedQuestionNotes.count
        let checkedCount = session.checklist.filter(\.isChecked).count

        return VStack(alignment: .leading, spacing: headerExpanded ? 6 : 4) {
            // Unified Primary Presentation Command Bar (replaces 4 stacked bars!)
            HStack(spacing: 6) {
                // Interactive Countdown Clock + Timer Menu
                Menu {
                    Section("타이머 제어") {
                        Button {
                            model.togglePresentationTimer()
                        } label: {
                            Label(model.presentationTimerRunning ? "타이머 일시정지" : "타이머만 시작", systemImage: model.presentationTimerRunning ? "pause.fill" : "play.fill")
                        }
                        Button {
                            model.resetPresentationTimer()
                        } label: {
                            Label("타이머 초기화", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(session.elapsedSeconds == 0 && model.presentationClock.elapsedSeconds == 0 && !model.presentationTimerRunning)
                    }
                    Divider()
                    Section("발표 목표 시간") {
                        ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { mins in
                            Button {
                                model.updatePresentation { $0.targetMinutes = mins }
                            } label: {
                                if session.targetMinutes == mins {
                                    Label("\(mins)분", systemImage: "checkmark")
                                } else {
                                    Text("\(mins)분")
                                }
                            }
                        }
                        Button("+1분 늘리기") {
                            model.updatePresentation { $0.targetMinutes = min(180, $0.targetMinutes + 1) }
                        }
                        Button("-1분 줄이기") {
                            model.updatePresentation { $0.targetMinutes = max(1, $0.targetMinutes - 1) }
                        }
                    }
                } label: {
                    PresentationCountdownClockPill(
                        clock: model.presentationClock,
                        targetMinutes: session.targetMinutes
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("클릭하여 발표 목표 시간 설정 · 타이머 일시정지/초기화")

                // Live WPM / CPM Gauge
                paceGaugePill(metrics: paceMetrics)

                Divider().frame(height: 16)

                // Compact PowerPoint Live Remote
                HStack(spacing: 3) {
                    Button {
                        pptSync.perform(.previousSlide)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .disabled(pptSync.isSendingCommand)
                    .help("PowerPoint 이전 슬라이드")

                    Button {
                        pptSync.perform(.bringToFront)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(pptSync.isSlideShowRunning ? Color.green : (pptSync.connectedApp != nil ? Color.orange : Color.secondary.opacity(0.45)))
                                .frame(width: 6, height: 6)
                            if let cur = pptSync.currentSlideNumber {
                                Text("PPT #\(cur)\(pptSync.totalSlides.map { "/\($0)" } ?? "")")
                                    .font(.caption2.bold().monospacedDigit())
                            } else {
                                Text("PPT 대기")
                                    .font(.caption2.weight(.medium))
                            }
                        }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.orange.opacity(pptSync.connectedApp != nil ? 0.13 : 0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(pptSync.presentationName.map { "\($0) · 클릭하여 PowerPoint 창 앞으로 가져오기" } ?? "PowerPoint 창 앞으로 가져오기")

                    Button {
                        pptSync.perform(.nextSlide)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(pptSync.isSendingCommand)
                    .help("PowerPoint 다음 슬라이드")

                    if pptSync.isSlideShowRunning {
                        Button {
                            pptSync.perform(.endShow)
                        } label: {
                            Label("쇼 종료", systemImage: "stop.fill")
                                .font(.caption2.weight(.semibold))
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(pptSync.isSendingCommand)
                        .help("PowerPoint 슬라이드 쇼 종료 (Esc)")

                        Button {
                            pptSync.perform(.toggleBlackScreen)
                        } label: {
                            Image(systemName: pptSync.screenMode == .black ? "rectangle.fill" : "rectangle")
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                        .tint(pptSync.screenMode == .black ? .primary : .secondary)
                        .disabled(pptSync.isSendingCommand)
                        .help("슬라이드 쇼 블랙 화면 전환")
                    } else {
                        Button {
                            pptSync.perform(.startShowFromCurrent(pptSync.slideShowMode))
                        } label: {
                            Label("쇼 시작", systemImage: "play.rectangle.fill")
                                .font(.caption2.weight(.semibold))
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .disabled(pptSync.isSendingCommand)
                        .help("현재 슬라이드부터 쇼 시작 (\(pptSync.slideShowMode.label))")
                    }

                    // Consolidated PPT & Meet Setup Menu
                    Menu {
                        Section("발표 준비 · 동기화") {
                            Button {
                                model.prepareGoogleMeetPresentation(browser: model.meetingTarget)
                                openWindow(id: "presenter-hud")
                            } label: {
                                Label("Google Meet PPT 한 번에 준비", systemImage: "video.badge.checkmark")
                            }
                            Button {
                                model.importPPTXPresentation()
                                editingNotes = false
                            } label: {
                                Label("PPTX 파일 불러오기…", systemImage: "doc.richtext")
                            }
                            .disabled(model.current?.archivedAt != nil)
                            let bankPPTXDocs = model.knowledgeBank.documents.filter(\.isPPTX)
                            if !bankPPTXDocs.isEmpty {
                                Menu {
                                    ForEach(bankPPTXDocs.prefix(12)) { doc in
                                        Button {
                                            model.applyKnowledgeDocumentAsPresentationPPTX(doc)
                                            editingNotes = false
                                        } label: {
                                            Text(doc.slideCount > 0 ? "\(doc.title) (\(doc.slideCount)장)" : doc.title)
                                        }
                                    }
                                    Divider()
                                    Button {
                                        model.showingKnowledgeBank = true
                                    } label: {
                                        Label("지식은행 열기…", systemImage: "books.vertical")
                                    }
                                } label: {
                                    Label("지식은행 PPTX 재활용 (\(bankPPTXDocs.count))", systemImage: "books.vertical.fill")
                                }
                                .disabled(model.current?.archivedAt != nil)
                            }
                            Button {
                                Task { await model.syncLinkedPPTNotes(force: true) }
                            } label: {
                                Label("PPT 발표자 메모 지금 가져오기", systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                            }
                            .disabled(pptSync.isImportingNotes || pptSync.isExportingNotes || model.current?.archivedAt != nil)
                            Button {
                                Task { await model.pushCueCardsToPPTNotes(slideIndex: nil, automatic: false) }
                            } label: {
                                Label("큐카드 메모 → PPT 노트에 반영", systemImage: "arrow.up.doc.on.clipboard")
                            }
                            .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes || cards.isEmpty || model.current?.archivedAt != nil)
                            if let card = activeCard {
                                Button {
                                    Task { await model.pushCueCardsToPPTNotes(slideIndex: card.index, automatic: false) }
                                } label: {
                                    Label("현재 슬라이드(#\(card.index + 1))만 PPT 노트에 반영", systemImage: "doc.badge.arrow.up")
                                }
                                .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes || model.current?.archivedAt != nil)
                            }
                            Button {
                                pptSync.refreshNow()
                            } label: {
                                Label("PowerPoint 연결 상태 새로고침", systemImage: "arrow.clockwise")
                            }
                        }

                        Divider()

                        Section("슬라이드 쇼 제어") {
                            Button {
                                pptSync.perform(.startShowFromBeginning(pptSync.slideShowMode))
                            } label: {
                                Label("처음부터 쇼 시작 (\(pptSync.slideShowMode.label))", systemImage: "play.rectangle.fill")
                            }
                            Button {
                                pptSync.perform(.firstSlide)
                            } label: {
                                Label("첫 슬라이드로 이동", systemImage: "backward.end.fill")
                            }
                            Button {
                                pptSync.perform(.lastSlide)
                            } label: {
                                Label("마지막 슬라이드로 이동", systemImage: "forward.end.fill")
                            }
                            if pptSync.isSlideShowRunning {
                                Button {
                                    pptSync.perform(.toggleWhiteScreen)
                                } label: {
                                    Label("화이트 화면 전환", systemImage: "sun.max")
                                }
                            }
                            Picker("쇼 방식", selection: $pptSync.slideShowMode) {
                                Text("창 모드 (Google Meet 추천)").tag(PPTSlideShowMode.windowed)
                                Text("전체 화면 (프로젝터용)").tag(PPTSlideShowMode.fullScreen)
                            }
                        }

                        Divider()

                        Section("자동 연동 옵션") {
                            Toggle("PPT 자동 연동", isOn: Binding(
                                get: { pptSync.isEnabled },
                                set: { pptSync.setEnabled($0) }
                            ))
                            Toggle("발표자 메모 자동 가져오기 (PPT → 앱)", isOn: $pptSync.autoImportNotes)
                            Toggle("메모 수정 시 PPT 노트에 자동 반영 (앱 → PPT)", isOn: $pptSync.autoPushNotesToPPT)
                            Toggle("큐카드 ↔ PPT 슬라이드 연동", isOn: $pptSync.autoSyncCueCardsToPPT)
                        }

                        Divider()

                        Button {
                            model.duplicatePresentationToNewConversation()
                        } label: {
                            Label("현재 발표 세트 복제", systemImage: "doc.on.doc")
                        }
                    } label: {
                        HStack(spacing: 3) {
                            if pptSync.isImportingNotes || pptSync.isExportingNotes {
                                ProgressView().controlSize(.mini).scaleEffect(0.7)
                            } else {
                                Image(systemName: "slider.horizontal.below.rectangle")
                                    .font(.caption2)
                            }
                            Text("PPT 도구")
                                .font(.caption2.weight(.semibold))
                        }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.indigo.opacity(0.10), in: Capsule())
                        .foregroundStyle(.indigo)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Google Meet 준비 · PPTX 불러오기 · 메모 동기화 · 슬라이드 쇼 상세 옵션")
                }

                Spacer(minLength: 4)

                // Optional presentation panels stay in one collapsible side area.
                if !session.inQAMode {
                    Button {
                        toggleAccessory(.flow)
                    } label: {
                        Label("플로우", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(accessoryOpen && accessoryTab == .flow ? .purple : .secondary)
                    .help("오른쪽에서 발표 플로우 보기 또는 접기")

                    Button {
                        toggleAccessory(.slides)
                    } label: {
                        Label("슬라이드", systemImage: "play.rectangle.on.rectangle.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(accessoryOpen && accessoryTab == .slides ? .indigo : .secondary)
                    .help("오른쪽에서 슬라이드 미리보기 또는 접기")

                    Button {
                        toggleAccessory(.tools)
                    } label: {
                        Label("도구", systemImage: "checklist")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(accessoryOpen && accessoryTab == .tools ? .teal : .secondary)
                    .help("오른쪽에서 체크리스트·질문기록·표현 사전 보기 또는 접기")
                }

                // Screen-Share Privacy Icon Toggle
                Button {
                    model.hideFromScreenShare.toggle()
                } label: {
                    Image(systemName: model.hideFromScreenShare ? "eye.slash.fill" : "eye.slash")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .tint(model.hideFromScreenShare ? .purple : .secondary)
                .help(model.hideFromScreenShare ? "화면 공유 숨김 ON (Zoom·Meet 공유에서 숨겨짐 · 클릭해 해제)" : "화면 공유 숨기기 켜기")

                floatingCueButton
                    .controlSize(.small)
                    .keyboardShortcut("p", modifiers: [.command, .shift])

                // Floating HUD Button
                Button {
                    openWindow(id: "presenter-hud")
                } label: {
                    Image(systemName: "macwindow.on.rectangle")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("카메라 아래 플로팅 HUD 열기 (Google Meet 화면 공유 자동 숨김)")

                // One-Click Question Record Button
                if model.recordingQuestionNote {
                    Button {
                        model.stopAndSaveQuestionNoteRecording()
                        rightTab = .questions
                    } label: {
                        Label("저장 (\(model.recordingQuestionSeconds)초)", systemImage: "stop.circle.fill")
                            .font(.caption2.weight(.bold).monospacedDigit())
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help("녹음 중인 질문기록 저장")
                } else {
                    Button {
                        model.captureRecentQuestionAsPostIt()
                        rightTab = .questions
                    } label: {
                        Label(qCount > 0 ? "질문 (\(qCount))" : "질문기록", systemImage: "pin.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .disabled(model.current?.archivedAt != nil)
                    .help("방금 들린 질문과 음성을 질문기록으로 저장 (⌥⌘Q)")
                }

                // Q&A Mode Toggle
                Button {
                    model.togglePresentationQAMode()
                } label: {
                    Label(session.inQAMode ? "발표 복귀" : "Q&A", systemImage: session.inQAMode ? "arrow.uturn.backward" : "bubble.left.and.exclamationmark.bubble.right.fill")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(session.inQAMode ? .teal : .indigo)
                .help("청중 질문(Mac 재생음) + 내 마이크 동시 청취 및 AI 답변 코치로 전환")

                // Presentation Start / Stop
                if model.presentationTimerRunning && model.listening {
                    Button {
                        model.stopPresentation()
                    } label: {
                        Label("발표 정지", systemImage: "stop.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button {
                        if !session.inQAMode && !editingNotes && quickEditingCardIndex == nil {
                            cueCardFocusMode = true
                            headerExpanded = false
                        }
                        model.startPresentation()
                    } label: {
                        Label("발표 시작", systemImage: "play.circle.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .disabled(model.starting || model.current?.archivedAt != nil)
                    .help("타이머와 실시간 STT 듣기를 동시에 시작합니다")
                }

                // Expand / Collapse Extra PPT Remote Details
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { headerExpanded.toggle() }
                } label: {
                    Image(systemName: headerExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help(headerExpanded ? "상세 리모컨 접기 · 아래 공간 최대화" : "PowerPoint 상세 리모컨 · 섹션 시간 정보 펼치기")
            }

            if headerExpanded {
                powerPointRemoteBar
            }

            // Isolated Traffic-Light Pace Progress Line (only this leaf redraws every 1s)
            PresentationPaceProgressSection(
                clock: model.presentationClock,
                targetMinutes: session.targetMinutes,
                headerExpanded: headerExpanded,
                activeCard: activeCard,
                checklistDone: checkedCount,
                checklistTotal: session.checklist.count
            )
        }
        .padding(.horizontal, 9)
        .padding(.vertical, headerExpanded ? 8 : 6)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
    }

    private var powerPointRemoteBar: some View {
        let isConnected = pptSync.connectedApp != nil
        let slideBadge: String = {
            if let app = pptSync.connectedApp, let cur = pptSync.currentSlideNumber {
                let totalPart = pptSync.totalSlides.map { "/\($0)" } ?? ""
                return "\(app) #\(cur)\(totalPart)"
            }
            return "PowerPoint 감지 대기"
        }()

        return HStack(spacing: 8) {
            // Connection & Deck Badge
            HStack(spacing: 5) {
                Circle()
                    .fill(pptSync.isSlideShowRunning ? Color.green : (isConnected ? Color.orange : Color.secondary.opacity(0.45)))
                    .frame(width: 7, height: 7)
                Text(slideBadge)
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(isConnected ? .primary : .secondary)
                if let deck = pptSync.presentationName, !deck.isEmpty {
                    Text("· \(deck)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 160, alignment: .leading)
                }
                if pptSync.isSendingCommand {
                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                } else {
                    Button {
                        pptSync.refreshNow()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("열려 있는 PowerPoint / Keynote 상태 새로고침")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.orange.opacity(isConnected ? 0.12 : 0.06), in: Capsule())

            Divider().frame(height: 16)

            // Slide Show Start / Stop Controls
            if pptSync.isSlideShowRunning {
                Button {
                    pptSync.perform(.endShow)
                } label: {
                    Label("쇼 종료", systemImage: "stop.fill")
                        .font(.caption.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(pptSync.isSendingCommand)
                .help("PowerPoint 슬라이드 쇼 종료 (Esc)")
            } else {
                Picker("쇼 방식", selection: $pptSync.slideShowMode) {
                    Text("창 모드").tag(PPTSlideShowMode.windowed)
                    Text("전체 화면").tag(PPTSlideShowMode.fullScreen)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 132)
                .help("창 모드: Google Meet 창 공유와 SpikDoum 동시 표시에 최적 · 전체 화면: 프로젝터/듀얼 모니터용")

                Button {
                    pptSync.perform(.startShowFromBeginning(pptSync.slideShowMode))
                } label: {
                    Label("처음부터 쇼", systemImage: "play.rectangle.fill")
                        .font(.caption.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(pptSync.isSendingCommand)
                .help("PowerPoint 1번 슬라이드부터 \(pptSync.slideShowMode.label) 슬라이드 쇼 시작")

                Button {
                    pptSync.perform(.startShowFromCurrent(pptSync.slideShowMode))
                } label: {
                    Label("현재부터 쇼", systemImage: "play.fill")
                        .font(.caption.weight(.medium))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .disabled(pptSync.isSendingCommand)
                .help("현재 슬라이드부터 \(pptSync.slideShowMode.label) 슬라이드 쇼 시작")
            }

            Divider().frame(height: 16)

            // Slide Navigation Remote
            HStack(spacing: 4) {
                Button {
                    pptSync.perform(.firstSlide)
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .controlSize(.small)
                .disabled(pptSync.isSendingCommand)
                .help("첫 슬라이드로 이동")

                Button {
                    pptSync.perform(.previousSlide)
                } label: {
                    Label("이전", systemImage: "chevron.left")
                        .font(.caption.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .disabled(pptSync.isSendingCommand)
                .help("PowerPoint 이전 슬라이드")

                Button {
                    pptSync.perform(.nextSlide)
                } label: {
                    Label("다음", systemImage: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .disabled(pptSync.isSendingCommand)
                .help("PowerPoint 다음 슬라이드")

                Button {
                    pptSync.perform(.lastSlide)
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .controlSize(.small)
                .disabled(pptSync.isSendingCommand)
                .help("마지막 슬라이드로 이동")
            }

            // Screen Blackout / Whiteout (Active during Slide Show)
            if pptSync.isSlideShowRunning {
                Divider().frame(height: 16)
                Button {
                    pptSync.perform(.toggleBlackScreen)
                } label: {
                    Label("블랙", systemImage: pptSync.screenMode == .black ? "rectangle.fill" : "rectangle")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .tint(pptSync.screenMode == .black ? .primary : .secondary)
                .disabled(pptSync.isSendingCommand)
                .help("청중 시선 집중을 위해 슬라이드 쇼 화면을 검정으로 가리기/해제")

                Button {
                    pptSync.perform(.toggleWhiteScreen)
                } label: {
                    Label("화이트", systemImage: pptSync.screenMode == .white ? "sun.max.fill" : "sun.max")
                        .font(.caption2.weight(.medium))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .tint(pptSync.screenMode == .white ? .orange : .secondary)
                .disabled(pptSync.isSendingCommand)
                .help("슬라이드 쇼 화면을 흰색으로 가리기/해제")
            }

            Spacer(minLength: 4)

            Button {
                Task { await model.syncLinkedPPTNotes(force: true) }
            } label: {
                if pptSync.isImportingNotes {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini).scaleEffect(0.75)
                        Text("가져오는 중…").font(.caption2.weight(.medium))
                    }
                } else {
                    Label("PPT 가져오기", systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                        .font(.caption2.weight(.semibold))
                }
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            .tint(.indigo)
            .disabled(pptSync.isImportingNotes || pptSync.isExportingNotes || model.current?.archivedAt != nil)
            .help("열려 있는 PowerPoint / Keynote의 최신 발표자 메모(저장 전 수정본 포함)를 즉시 가져옵니다")

            Button {
                Task { await model.pushCueCardsToPPTNotes(slideIndex: nil, automatic: false) }
            } label: {
                if pptSync.isExportingNotes {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini).scaleEffect(0.75)
                        Text("반영 중…").font(.caption2.weight(.medium))
                    }
                } else {
                    Label("PPT 노트에 반영", systemImage: "arrow.up.doc.on.clipboard")
                        .font(.caption2.weight(.semibold))
                }
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            .tint(.orange)
            .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes || cards.isEmpty || model.current?.archivedAt != nil)
            .help("SpikDoum에서 수정한 큐카드 메모를 열려 있는 PowerPoint / Keynote 발표자 노트에 바로 반영합니다")

            Toggle("자동 가져오기", isOn: $pptSync.autoImportNotes)
                .toggleStyle(.checkbox)
                .font(.caption2)
                .help("PowerPoint 발표 모드 진입 또는 슬라이드 쇼 시작 시 연결된 PPT의 발표자 메모를 자동으로 가져옵니다")

            Toggle("PPT 자동 반영", isOn: $pptSync.autoPushNotesToPPT)
                .toggleStyle(.checkbox)
                .font(.caption2)
                .help("큐카드나 메모 편집에서 내용을 수정하면 열려 있는 PowerPoint 발표자 노트에 자동으로 반영합니다")

            Toggle("카드↔PPT", isOn: $pptSync.autoSyncCueCardsToPPT)
                .toggleStyle(.checkbox)
                .font(.caption2)
                .help("큐카드를 클릭하거나 넘길 때 PowerPoint 슬라이드도 함께 이동합니다")

            Button {
                pptSync.perform(.bringToFront)
            } label: {
                Image(systemName: "macwindow")
            }
            .controlSize(.small)
            .disabled(pptSync.isSendingCommand)
            .help("PowerPoint 창 앞으로 가져오기")
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.orange.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.18), lineWidth: 1))
    }

    private func paceGaugePill(metrics: SpeakingPaceMetrics) -> some View {
        let color: Color = {
            switch metrics.zone {
            case .idle: return .secondary
            case .slow: return .blue
            case .ideal: return .green
            case .fast: return .orange
            }
        }()
        return HStack(spacing: 5) {
            Image(systemName: "speedometer")
                .font(.caption2)
                .foregroundStyle(color)
            if metrics.rate > 0 {
                Text("\(metrics.rate) \(metrics.unitLabel)")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(color)
                Text(metrics.guidance)
                    .font(.caption2)
                    .foregroundStyle(color)
            } else {
                Text(model.listening ? metrics.guidance : "속도 대기")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.10), in: Capsule())
        .help("최근 30초 내 발화 기준 말하기 속도 (영어 권장 110~155 WPM · 한국어 권장 210~360 자/분)")
    }

    // MARK: - Left Main Column: Cue Cards & Notes Editor

    private var cueCardColumn: some View {
        let fontBinding = Binding<Double>(
            get: { session.cueCardFontSize },
            set: { newVal in
                let clamped = min(36, max(12, newVal))
                UserDefaults.standard.set(clamped, forKey: "presentationCueCardFontSizeV1")
                model.updatePresentation { $0.cueCardFontSize = clamped }
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("메모 보기", selection: $editingNotes) {
                    Text("발표 큐카드 (\(cards.count))").tag(false)
                    Text("메모 편집").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
                .controlSize(.small)

                PPTQuickReloadButton(model: model, sync: pptSync, editingCard: quickEditingCardIndex != nil)

                Spacer()

                if model.compressingCueCards {
                    ProgressView().controlSize(.small)
                }
                Button {
                    Task { await model.compressNotesToCueCards() }
                } label: {
                    Label("AI 큐카드 압축", systemImage: "wand.and.stars")
                }
                .controlSize(.small)
                .disabled(model.compressingCueCards || session.notesMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.current?.archivedAt != nil)
                .help("긴 대본·메모를 발표 언어 핵심 불릿 + 모국어 전달 팁 큐카드로 자동 정리")

                if editingNotes {
                    Button("샘플 템플릿") {
                        model.updatePresentation {
                            $0.notesMarkdown = PresentationSession.starterTemplate
                            $0.activeCardIndex = 0
                        }
                    }
                    .controlSize(.small)
                }
            }

            if editingNotes {
                notesEditorView
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(1)
            } else {
                cueCardPresentationView(fontBinding: fontBinding)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(1)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private var notesEditorView: some View {
        let notesBinding = Binding<String>(
            get: { session.notesMarkdown },
            set: { text in model.updatePresentationNotesMarkdown(text) }
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("작성 팁:", systemImage: "info.circle")
                    .font(.caption2.bold()).foregroundStyle(.secondary)
                Text("`# 섹션 제목 [2분]` 카드 분할 · `- 핵심 문장` · `> 무대 팁`")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("카드 \(cards.count)장")
                    .font(.caption2.bold()).foregroundStyle(.purple)
                    .fixedSize()

                Spacer(minLength: 4)

                if let pushSummary = pptSync.lastNotesPushSummary, !pushSummary.isEmpty {
                    Label(pushSummary, systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }

                Toggle("PPT 자동 반영", isOn: $pptSync.autoPushNotesToPPT)
                    .toggleStyle(.checkbox)
                    .font(.caption2.weight(.medium))
                    .fixedSize()
                    .help("메모 편집을 멈추면 1.4초 뒤 열려 있는 PowerPoint / Keynote 발표자 노트에 변경된 슬라이드만 자동으로 반영합니다")

                Button {
                    Task { await model.pushCueCardsToPPTNotes(slideIndex: nil, automatic: false) }
                } label: {
                    if pptSync.isExportingNotes {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                            Text("반영 중…").font(.caption2.weight(.semibold))
                        }
                    } else {
                        Label("PPT 노트에 반영", systemImage: "arrow.up.doc.on.clipboard")
                            .font(.caption2.weight(.semibold))
                    }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes || cards.isEmpty || model.current?.archivedAt != nil)
                .help("수정된 발표 메모를 열려 있는 PowerPoint / Keynote 발표자 노트에 즉시 반영합니다 (반영 후 PowerPoint에서 ⌘S로 저장)")
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

            TextEditor(text: notesBinding)
                .font(.system(size: 14, design: .monospaced))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(10)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .layoutPriority(1)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private func displayCardChipTitle(for card: PresentationCueCard) -> String {
        let numPrefix = "\(card.index + 1)."
        if card.title.hasPrefix(numPrefix) {
            return card.title
        }
        return "\(card.index + 1). \(card.title)"
    }

    private func cueCardStripChip(
        card: PresentationCueCard,
        chipStatus: CuePointCoverageStatus,
        isSelected: Bool,
        isSectionOver: Bool
    ) -> some View {
        let isChipMentioned = chipStatus == .mentioned
        let isChipPartial = chipStatus == .partial
        let bgColor: Color = {
            if isSelected {
                if isSectionOver { return .orange }
                return isChipMentioned ? .green : .purple
            }
            if isChipMentioned { return Color.green.opacity(0.12) }
            if isChipPartial { return Color.orange.opacity(0.11) }
            return Color.secondary.opacity(0.10)
        }()
        let borderColor: Color = {
            guard !isSelected else { return .clear }
            if isChipMentioned { return Color.green.opacity(0.32) }
            if isChipPartial { return Color.orange.opacity(0.30) }
            return .clear
        }()
        let fgColor: Color = isSelected ? .white : (isSectionOver ? .orange : .primary)

        return Button {
            selectCard(at: card.index)
        } label: {
            HStack(spacing: 4) {
                if cueCardTrackSpeech {
                    if isChipMentioned {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? Color.white : Color.green)
                    } else if isChipPartial {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? Color.white : Color.orange)
                    }
                }
                Text(displayCardChipTitle(for: card))
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
                if let mins = card.targetMinutes {
                    Text(mins == floor(mins) ? "\(Int(mins))분" : String(format: "%.1f분", mins))
                        .font(.caption2.monospacedDigit())
                        .opacity(0.85)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(bgColor, in: Capsule())
            .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.8))
            .foregroundStyle(fgColor)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if cueCardTrackSpeech {
                Button {
                    model.toggleCueCardMentioned(cardID: card.id, currentlyMentioned: isChipMentioned)
                } label: {
                    Label(
                        isChipMentioned ? "미언급으로 되돌리기" : "언급 완료로 표시",
                        systemImage: isChipMentioned ? "arrow.uturn.backward.circle" : "checkmark.circle.fill"
                    )
                }
            }
        }
    }

    private func cardStrip(_ coverageByCardID: [String: CueCardCoverageSummary]) -> some View {
        let mentionedCardCount = cards.filter { coverageByCardID[$0.id]?.isCardMentioned == true }.count
        let displayedStripCards: [PresentationCueCard] = {
            guard showOnlyUnmentionedCues, cueCardTrackSpeech else { return cards }
            let filtered = cards.filter { $0.index == activeIndex || coverageByCardID[$0.id]?.isCardMentioned != true }
            return filtered.isEmpty ? cards : filtered
        }()
        // Auto-Scrolling Section Strip with Card-Unit Coverage Indicators
        return HStack(spacing: 6) {
            if cueCardTrackSpeech && !cards.isEmpty {
                let allMentioned = mentionedCardCount == cards.count
                Label("\(mentionedCardCount)/\(cards.count)", systemImage: allMentioned ? "checkmark.seal.fill" : "checkmark.circle")
                    .font(.caption2.bold().monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(
                        (allMentioned ? Color.green : (mentionedCardCount > 0 ? Color.teal : Color.secondary)).opacity(0.13),
                        in: Capsule()
                    )
                    .foregroundStyle(allMentioned ? .green : (mentionedCardCount > 0 ? .teal : .secondary))
                    .help("전체 큐카드 중 언급 완료된 카드 수")
            }

            ScrollViewReader { stripProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(displayedStripCards) { card in
                            let isSelected = card.index == activeIndex
                            let spent = session.sectionElapsed[card.id] ?? 0
                            let isSectionOver = card.targetSeconds.map { spent > $0 } ?? false
                            let chipStatus = coverageByCardID[card.id]?.cardStatus ?? .unmentioned
                            cueCardStripChip(
                                card: card,
                                chipStatus: chipStatus,
                                isSelected: isSelected,
                                isSectionOver: isSectionOver
                            )
                            .id(card.id)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .onChange(of: activeIndex, initial: true) { _, newIdx in
                    if cards.indices.contains(newIdx) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            stripProxy.scrollTo(cards[newIdx].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func cueCardPresentationView(fontBinding: Binding<Double>) -> some View {
        let autoMentioned = session.resolvedAutoMentionedCues
        let manualOverrides = session.resolvedSpokenCueOverrides
        let coverageByCardID = model.presentationRenderCache.coverageByCardID(
            markdown: session.notesMarkdown,
            conversation: model.displayConversation,
            autoMentioned: autoMentioned,
            manualOverrides: manualOverrides,
            trackSpeech: cueCardTrackSpeech
        )
        let nextUnmentionedCard: PresentationCueCard? = {
            guard cueCardTrackSpeech else { return nil }
            if let after = cards.first(where: { $0.index > activeIndex && coverageByCardID[$0.id]?.isCardMentioned != true }) {
                return after
            }
            return cards.first(where: { $0.index < activeIndex && coverageByCardID[$0.id]?.isCardMentioned != true })
        }()

        return VStack(alignment: .leading, spacing: 10) {
            if showCardStrip {
                cardStrip(coverageByCardID)
            }

            // Main High-Readability Cue Card Surface
            if let card = activeCard {
                let formatted = model.presentationRenderCache.formattedCard(for: card, in: session.notesMarkdown)
                let coverage: CueCardCoverageSummary? = cueCardTrackSpeech ? coverageByCardID[card.id] : nil
                let cardStatus = coverage?.cardStatus ?? .unmentioned
                let isCardMentioned = cardStatus == .mentioned
                let isCardPartial = cardStatus == .partial
                let effectiveFilter: CueCardLanguageFilter = formatted.isBilingual ? cueCardLanguageFilter : .all
                let visibleBlocks = formatted.filteredBlocks(languageFilter: effectiveFilter)
                let cuePointIDs = visibleBlocks.filter(\.isCuePoint).map(\.id)
                let activeCueID: String? = {
                    if let current = focusedCueBlockID, cuePointIDs.contains(current) {
                        return current
                    }
                    if cueCardFocusMode {
                        return cuePointIDs.first
                    }
                    return nil
                }()
                let spacing = cueCardSpacingMode

                VStack(alignment: .leading, spacing: 0) {
                    // Tier 1: Compact Status + Card-Unit Coverage Toggle + Readability Controls Bar
                    HStack(spacing: 6) {
                        Text("SLIDE \(card.index + 1) / \(cards.count)")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background((isCardMentioned ? Color.green : Color.purple).opacity(0.15), in: Capsule())
                            .foregroundStyle(isCardMentioned ? .green : .purple)

                        // Card-Unit Speech Coverage Pill (clickable to toggle this entire cue card mentioned/unmentioned)
                        if cueCardTrackSpeech {
                            Button {
                                model.toggleCueCardMentioned(cardID: card.id, currentlyMentioned: isCardMentioned)
                            } label: {
                                if isCardMentioned {
                                    Label("언급 완료", systemImage: "checkmark.circle.fill")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color.green.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.green)
                                } else if isCardPartial {
                                    Label("언급 중", systemImage: "waveform")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.orange)
                                } else {
                                    Label("미언급", systemImage: "circle")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color.secondary.opacity(0.10), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(
                                isCardMentioned
                                    ? "이 큐카드는 언급 완료 상태입니다 · 클릭하면 미언급으로 되돌립니다"
                                    : (isCardPartial
                                        ? "이 큐카드 내용을 언급하는 중입니다 · 클릭하면 카드 전체를 언급 완료로 표시합니다"
                                        : "아직 언급되지 않은 큐카드입니다 · 클릭하면 카드 전체를 언급 완료로 표시합니다")
                            )
                        }

                        if let planned = card.targetSeconds {
                            PresentationCardElapsedBadge(
                                clock: model.presentationClock,
                                cardID: card.id,
                                plannedSeconds: planned
                            )
                        } else if formatted.estimatedReadSeconds >= 5 {
                            Label("예상 ~\(formatEstimatedReadTime(formatted.estimatedReadSeconds))", systemImage: "timer")
                                .font(.caption2.monospacedDigit())
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.09), in: Capsule())
                                .foregroundStyle(.secondary)
                                .help("현재 카드 텍스트 분량 기준 예상 낭독 시간")
                        }

                        Spacer(minLength: 4)

                        // Quick Inline Edit Button (edit this slide's notes right inside the cue card & push to PPT)
                        let isQuickEditingThisCard = (quickEditingCardIndex == card.index)
                        Button {
                            if isQuickEditingThisCard {
                                NSApp.keyWindow?.makeFirstResponder(nil)
                                quickEditingCardIndex = nil
                            } else {
                                quickEditingCardIndex = card.index
                            }
                        } label: {
                            Label(
                                isQuickEditingThisCard ? "수정 닫기" : "빠른 수정",
                                systemImage: isQuickEditingThisCard ? "xmark.circle.fill" : "square.and.pencil"
                            )
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(isQuickEditingThisCard ? Color.orange : Color.orange.opacity(0.11), in: Capsule())
                            .foregroundStyle(isQuickEditingThisCard ? .white : .orange)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.current?.archivedAt != nil)
                        .help("이 슬라이드의 발표 메모를 큐카드 안에서 바로 수정하고 PowerPoint 노트에 반영합니다")

                        // Card-Unit "Unmentioned Cards" Filter + Quick Jump
                        if cueCardTrackSpeech && cards.count > 1 {
                            if isCardMentioned, let nextUnmentioned = nextUnmentionedCard {
                                Button {
                                    selectCard(at: nextUnmentioned.index)
                                } label: {
                                    Label("다음 미언급 #\(nextUnmentioned.index + 1)", systemImage: "arrow.right.circle.fill")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.orange)
                                }
                                .buttonStyle(.plain)
                                .help("아직 언급하지 않은 다음 큐카드로 바로 이동합니다")
                            }

                            if showCardStrip {
                                let unmentionedCardCount = cards.filter { coverageByCardID[$0.id]?.isCardMentioned != true }.count
                                Button {
                                    showOnlyUnmentionedCues.toggle()
                                } label: {
                                    Label(
                                        showOnlyUnmentionedCues ? "미언급 카드 ON" : "미언급 카드 (\(unmentionedCardCount))",
                                        systemImage: showOnlyUnmentionedCues ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
                                    )
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(showOnlyUnmentionedCues ? Color.orange : Color.secondary.opacity(0.10), in: Capsule())
                                    .foregroundStyle(showOnlyUnmentionedCues ? .white : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help("상단 큐카드 목록에서 아직 언급하지 않은 카드만 필터링합니다")
                            }
                        }

                        // Auto-shown Bilingual Filter (when card contains both Korean & English)
                        if formatted.isBilingual {
                            HStack(spacing: 2) {
                                ForEach(CueCardLanguageFilter.allCases) { filter in
                                    let selected = cueCardLanguageFilter == filter
                                    Button {
                                        cueCardLanguageFilterRaw = filter.rawValue
                                        focusedCueBlockID = nil
                                    } label: {
                                        Text(filter.label)
                                            .font(.caption2.weight(selected ? .bold : .medium))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(selected ? Color.indigo : Color.clear, in: Capsule())
                                            .foregroundStyle(selected ? .white : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(2)
                            .background(Color.indigo.opacity(0.10), in: Capsule())
                            .help("이중 언어(영어·한국어) 대본 보기 필터")
                        }

                        // Focus / Line-Step Control
                        HStack(spacing: 2) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    cueCardFocusMode.toggle()
                                    if cueCardFocusMode && focusedCueBlockID == nil {
                                        focusedCueBlockID = cuePointIDs.first
                                    }
                                }
                            } label: {
                                Label("포커스", systemImage: cueCardFocusMode ? "viewfinder.circle.fill" : "viewfinder")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(cueCardFocusMode ? Color.purple : Color.secondary.opacity(0.10), in: Capsule())
                                    .foregroundStyle(cueCardFocusMode ? .white : .secondary)
                            }
                            .buttonStyle(.plain)
                            .help("지금 문장과 다음 문장 보기 · 스페이스로 다음, ↑로 이전")


                        }

                        // Readability Settings Popover (Spacing + Highlight + Speech Tracking + Font Slider)
                        Button {
                            showingCardReadabilityPopover.toggle()
                        } label: {
                            Image(systemName: "text.alignleft")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(Color.secondary.opacity(0.10), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("큐카드 줄 간격 · 언급 자동 표시 · 글자 크기 상세 설정")
                        .popover(isPresented: $showingCardReadabilityPopover, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("큐카드 가독성 설정")
                                        .font(.headline)
                                    Spacer()
                                    Button("기본값") {
                                        fontBinding.wrappedValue = 20
                                        cueCardSpacingRaw = CueCardSpacingMode.comfortable.rawValue
                                        cueCardHighlightMetrics = true
                                        cueCardFocusMode = false
                                        cueCardTrackSpeech = true
                                        showCardStrip = false
                                        showOnlyUnmentionedCues = false
                                        hideUpcomingHighlightsPanel = false
                                    }
                                    .controlSize(.small)
                                }

                                Toggle("상단에 전체 큐카드 목록 표시", isOn: $showCardStrip)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("줄 간격 · 여백")
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                    Picker("줄 간격", selection: $cueCardSpacingRaw) {
                                        ForEach(CueCardSpacingMode.allCases) { mode in
                                            Text(mode.label).tag(mode.rawValue)
                                        }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                    .controlSize(.small)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("글자 크기")
                                            .font(.caption.bold())
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(Int(session.cueCardFontSize))pt")
                                            .font(.caption.bold().monospacedDigit())
                                            .foregroundStyle(.purple)
                                    }
                                    Slider(value: fontBinding, in: 12...36, step: 1)
                                        .frame(width: 220)
                                }

                                Toggle("발표 음성 듣고 큐카드 단위 언급 자동 표시", isOn: $cueCardTrackSpeech)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .font(.caption)

                                Toggle("핵심 수치 · 강조 표현 하이라이트 (35%, **강조**)", isOn: $cueCardHighlightMetrics)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .font(.caption)

                                Toggle("지금 문장 + 다음 문장 보기", isOn: $cueCardFocusMode)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .font(.caption)

                                Toggle(
                                    "다음 장 하이라이트 패널 표시",
                                    isOn: Binding(
                                        get: { !hideUpcomingHighlightsPanel },
                                        set: { hideUpcomingHighlightsPanel = !$0 }
                                    )
                                )
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .font(.caption)

                                Divider()

                                HStack {
                                    Button {
                                        model.resetCueCardCoverage()
                                    } label: {
                                        Label("언급 표시 초기화", systemImage: "arrow.counterclockwise")
                                    }
                                    .controlSize(.small)
                                    .disabled(autoMentioned.isEmpty && manualOverrides.isEmpty)
                                    Spacer()
                                }
                            }
                            .padding(14)
                            .frame(width: 280)
                        }

                        // Compact One-Click Font Size Capsule
                        HStack(spacing: 2) {
                            Button {
                                fontBinding.wrappedValue = max(12, session.cueCardFontSize - 2)
                            } label: {
                                Image(systemName: "textformat.size.smaller")
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 22, height: 20)
                            }
                            .buttonStyle(.plain)
                            .disabled(session.cueCardFontSize <= 12)
                            .help("큐카드 글자 작게")

                            Text("\(Int(session.cueCardFontSize))pt")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 28)

                            Button {
                                fontBinding.wrappedValue = min(36, session.cueCardFontSize + 2)
                            } label: {
                                Image(systemName: "textformat.size.larger")
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 22, height: 20)
                            }
                            .buttonStyle(.plain)
                            .disabled(session.cueCardFontSize >= 36)
                            .help("큐카드 글자 크게")
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.09), in: Capsule())
                    }
                    .padding(.horizontal, spacing.cardPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 5)

                    // Tier 2: Dedicated Full-Width Slide Title + Extracted Metadata Strip + Card-Unit Coverage Bar
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .center, spacing: 8) {
                            if isCardMentioned {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: max(18, min(28, session.cueCardFontSize))))
                                    .foregroundStyle(.green)
                            }
                            Text(card.title)
                                .font(.system(size: max(19, min(34, session.cueCardFontSize + 3)), weight: .bold))
                                .foregroundStyle(.primary)
                                .lineSpacing(2)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                directCues.toggle(model, positions: readingPositions)
                            } label: {
                                Label(directCues.visible ? "직접 발표 닫기" : "슬라이드 직접 발표", systemImage: "scope")
                            }
                            .controlSize(.small)
                            .disabled(model.current?.archivedAt != nil)
                            .help("PowerPoint 위에 발표 문장 번호 표시 · 전체 화면 공유 시 청중에게 보일 수 있습니다.")
                            Button("리셋", systemImage: "arrow.counterclockwise") {
                                directCues.resetPage(model: model, positions: readingPositions)
                            }
                            .controlSize(.small)
                            .disabled(model.current?.archivedAt != nil)
                            .help("현재 페이지의 완료 체크를 지우고 첫 문장으로 이동")
                            floatingCueButton
                                .controlSize(.regular)
                                .fixedSize()
                        }

                        if !formatted.metadata.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(formatted.metadata) { meta in
                                    HStack(spacing: 4) {
                                        Text(meta.label)
                                            .font(.caption2.bold())
                                            .foregroundStyle(.purple)
                                        Text(meta.value)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.purple.opacity(0.08), in: Capsule())
                                }
                            }
                        }

                        if let coverage, coverage.cardStatus != .unmentioned {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.14))
                                    Capsule()
                                        .fill(coverage.isCardMentioned ? Color.green : Color.orange)
                                        .frame(width: max(6, geo.size.width * coverage.cardProgressRatio))
                                        .animation(.easeInOut(duration: 0.25), value: coverage.cardProgressRatio)
                                }
                            }
                            .frame(height: 3.5)
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, spacing.cardPadding)
                    .padding(.bottom, 8)

                    Divider()
                        .opacity(0.75)

                        if quickEditingCardIndex == card.index {
                            CueCardQuickLineEditorView(
                                model: model,
                                pptSync: pptSync,
                                card: card,
                                cardFontSize: session.cueCardFontSize,
                                onClose: {
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                    quickEditingCardIndex = nil
                                }
                            )
                            .padding(.horizontal, spacing.cardPadding)
                            .padding(.vertical, 10)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                            .layoutPriority(1)
                            .transaction { $0.animation = nil }
                        } else if cueCardFocusMode && !cuePointIDs.isEmpty {
                            let spokenFilter: CueCardLanguageFilter = formatted.isBilingual && effectiveFilter == .all
                                ? ((model.sourceLanguageSpec?.code ?? model.lastFixedLanguage).hasPrefix("ko") ? .korean : .english)
                                : effectiveFilter
                            let key = "\(model.selectedID?.uuidString ?? "")-\(card.id)-\(spokenFilter.rawValue)"
                            let progress = readingPositions.binding(session: model.selectedID, card: card.id, filter: spokenFilter)
                            let nextTitle: String? = cards.indices.contains(activeIndex + 1) ? cards[activeIndex + 1].title : nil
                            FocusedCueReader(content: formatted, filter: spokenFilter, coverage: coverage,
                                             fontSize: CGFloat(session.cueCardFontSize),
                                             positions: readingPositions, position: progress, nextTitle: nextTitle, overlayVisible: cueOverlay.visible,
                                             directVisible: directCues.visible && !directCues.items.isEmpty)
                                .id(key)
                        } else {
                    // Scrollable Card Body with Comfortable Measure (clean card-unit coverage without per-line noise)
                    ScrollViewReader { bodyProxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: spacing.itemSpacing) {
                                Color.clear
                                    .frame(height: 0)
                                    .id("cue-card-scroll-top")
                                if visibleBlocks.isEmpty && formatted.stageNotes.isEmpty && formatted.slidePreviewNotes.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if formatted.blocks.isEmpty && (!formatted.anticipatedQuestions.isEmpty || !formatted.abbreviations.isEmpty) {
                                            Text("하단의 예상 질문 또는 약어 설명을 열어 확인하세요.")
                                                .foregroundStyle(.secondary)
                                        } else {
                                            Text(formatted.blocks.isEmpty ? "이 큐카드에 아직 내용이 없습니다." : "선택한 언어 필터에 해당하는 문장이 없습니다.")
                                                .foregroundStyle(.secondary)
                                        }
                                        HStack(spacing: 8) {
                                            if !formatted.blocks.isEmpty && cueCardLanguageFilter != .all {
                                                Button("전체 언어로 보기") {
                                                    cueCardLanguageFilterRaw = CueCardLanguageFilter.all.rawValue
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .tint(.indigo)
                                            }
                                            Button("메모 편집하기") { editingNotes = true }
                                                .buttonStyle(.bordered)
                                        }
                                    }
                                    .padding(.vertical, 20)
                                } else {
                                    ForEach(Array(visibleBlocks.enumerated()), id: \.element.id) { idx, block in
                                        cueCardBlockRow(
                                            card: card,
                                            block: block,
                                            displayIndex: idx,
                                            isBilingualCard: formatted.isBilingual,
                                            activeCueID: activeCueID,
                                            spacing: spacing
                                        )
                                        .id(block.id)
                                    }

                                    // Slide Screen Preview Strip (when PPTX bullets are attached)
                                    if !formatted.slidePreviewNotes.isEmpty {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Label("슬라이드 화면 키워드", systemImage: "rectangle.on.rectangle")
                                                .font(.caption.bold())
                                                .foregroundStyle(.indigo)
                                            ForEach(Array(formatted.slidePreviewNotes.enumerated()), id: \.offset) { _, preview in
                                                Text(preview)
                                                    .font(.system(size: max(13, session.cueCardFontSize - 4), weight: .regular))
                                                    .foregroundStyle(.primary.opacity(0.78))
                                                    .lineSpacing(4)
                                                    .textSelection(.enabled)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                            }
                                        }
                                        .padding(.horizontal, 14).padding(.vertical, 10)
                                        .background(Color.indigo.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .strokeBorder(Color.indigo.opacity(0.18), lineWidth: 0.8)
                                        )
                                        .padding(.top, 4)
                                    }

                                    // Delivery Intent / Stage Direction Callout
                                    if !formatted.stageNotes.isEmpty {
                                        HStack(alignment: .top, spacing: 10) {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(Color.teal)
                                                .frame(width: 3.5)
                                            VStack(alignment: .leading, spacing: 6) {
                                                Label("전달 의도 · 무대 메모", systemImage: "text.quote")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(.teal)
                                                ForEach(Array(formatted.stageNotes.enumerated()), id: \.offset) { _, note in
                                                    Text(CueCardReadabilityFormatter.styledAttributedText(
                                                        note,
                                                        fontSize: max(14, session.cueCardFontSize - 3),
                                                        highlightMetrics: cueCardHighlightMetrics,
                                                        accentColor: .teal
                                                    ))
                                                    .font(.system(size: max(14, session.cueCardFontSize - 3), weight: .regular))
                                                    .foregroundStyle(.primary.opacity(0.86))
                                                    .lineSpacing(spacing.lineSpacing(for: max(14, session.cueCardFontSize - 3)))
                                                    .textSelection(.enabled)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                }
                                            }
                                        }
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(13)
                                        .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .strokeBorder(Color.teal.opacity(0.20), lineWidth: 0.8)
                                        )
                                        .padding(.top, 4)
                                    }
                                }
                            }
                            .frame(maxWidth: 880, alignment: .leading)
                            .padding(.horizontal, spacing.cardPadding)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .scrollIndicators(.visible)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .layoutPriority(1)
                        .clipped()
                        .onChange(of: card.id) { _, _ in
                            bodyProxy.scrollTo("cue-card-scroll-top", anchor: .top)
                        }
                        .onChange(of: focusedCueBlockID) { _, newID in
                            if let newID {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    bodyProxy.scrollTo(newID, anchor: .center)
                                }
                            }
                        }
                    }
                    }

                    if quickEditingCardIndex != card.index {
                        Divider()
                        CueNarrationBar(content: formatted)
                            .id("\(model.selectedID?.uuidString ?? "")-\(card.id)")
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Button("예상 질문", systemImage: "questionmark.bubble") { referenceTab = .questions }
                            .keyboardShortcut("f", modifiers: [.command, .option])
                            .help("전체 카드에서 예상 질문 검색 (⌥⌘F)")
                        Button("약어 설명", systemImage: "book") { referenceTab = .abbreviations }
                            .help("전체 카드에서 약어 검색")
                        Spacer(minLength: 0)
                        Label("현재 페이지", systemImage: "stopwatch")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(model.cuePageStartedAt, style: .timer)
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.purple)
                            .fixedSize()
                            .help("페이지를 이동할 때마다 경과 시간이 0초부터 다시 시작됩니다.")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .layoutPriority(1)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isCardMentioned ? Color.green.opacity(0.42) : Color.purple.opacity(0.22), lineWidth: isCardMentioned ? 1.4 : 1)
                )
            }

            // Upcoming Slides Highlights Panel (cached per markdown + active card + language filter)
            let upcomingSlides = model.presentationRenderCache.upcomingHighlights(
                markdown: session.notesMarkdown,
                after: activeIndex,
                languageFilter: cueCardLanguageFilter
            )
            if !cueCardFocusMode && !upcomingSlides.isEmpty && !hideUpcomingHighlightsPanel {
                upcomingSlidesHighlightsSection(upcomingSlides)
            }

            // Card Navigation Footer
            if quickEditingCardIndex == nil {
                HStack(spacing: 8) {
                    Button {
                        moveCard(by: -1)
                    } label: {
                        Label("이전 카드", systemImage: "chevron.left")
                    }
                    .keyboardShortcut(cueOverlay.visible ? nil : KeyboardShortcut(.leftArrow, modifiers: []))
                    .disabled(activeIndex <= 0)

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(cards) { card in
                            let isCurrent = card.index == activeIndex
                            let dotStatus = cueCardTrackSpeech ? (coverageByCardID[card.id]?.cardStatus ?? .unmentioned) : .unmentioned
                            let dotColor: Color = {
                                if isCurrent {
                                    return dotStatus == .mentioned ? Color.green : Color.purple
                                }
                                switch dotStatus {
                                case .mentioned: return Color.green.opacity(0.85)
                                case .partial: return Color.orange.opacity(0.75)
                                case .unmentioned: return Color.secondary.opacity(0.28)
                                }
                            }()
                            Circle()
                                .fill(dotColor)
                                .frame(width: isCurrent ? 9 : 6, height: isCurrent ? 9 : 6)
                                .overlay(
                                    Circle()
                                        .strokeBorder(isCurrent && dotStatus == .mentioned ? Color.purple.opacity(0.75) : Color.clear, lineWidth: 1.5)
                                        .frame(width: 12, height: 12)
                                )
                                .onTapGesture {
                                    selectCard(at: card.index)
                                }
                        }
                    }

                    Spacer()

                    if !cueCardFocusMode && hideUpcomingHighlightsPanel && !upcomingSlides.isEmpty {
                        upcomingSlidesRestoreButton(count: upcomingSlides.count)
                    }

                    Button {
                        moveCard(by: 1)
                    } label: {
                        Label("다음 카드", systemImage: "chevron.right")
                    }
                    .keyboardShortcut(cueOverlay.visible ? nil : KeyboardShortcut(.rightArrow, modifiers: []))
                    .disabled(activeIndex >= cards.count - 1)
                }
                .controlSize(.regular)
            } else if !cueCardFocusMode && hideUpcomingHighlightsPanel && !upcomingSlides.isEmpty {
                HStack {
                    Spacer()
                    upcomingSlidesRestoreButton(count: upcomingSlides.count)
                    Spacer()
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private func upcomingSlidesRestoreButton(count: Int) -> some View {
        Button {
            hideUpcomingHighlightsPanel = false
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 9.5, weight: .bold))
                Text("다음 장 하이라이트")
                    .font(.caption2.weight(.semibold))
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 4.5).padding(.vertical, 0.5)
                    .background(Color.indigo.opacity(0.16), in: Capsule())
            }
            .foregroundStyle(.indigo)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.indigo.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.indigo.opacity(0.22), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .help("아래로 숨긴 다음 장 하이라이트 패널을 다시 펼칩니다")
    }

    @ViewBuilder
    private func upcomingSlidesHighlightsSection(_ upcoming: [CueCardUpcomingHighlight]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Subtle Top Grabber + Collapsible / Hide-Downward Header
            VStack(spacing: 4) {
                Capsule()
                    .fill(Color.indigo.opacity(0.28))
                    .frame(width: 32, height: 3.5)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        hideUpcomingHighlightsPanel = true
                    }
                    .help("아래로 드래그하거나 클릭해 다음 장 하이라이트 패널을 숨깁니다")

                HStack(spacing: 8) {
                    Button {
                        showUpcomingHighlights.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.caption2)
                                .foregroundStyle(.indigo)
                            Text("다음 장 하이라이트")
                                .font(.caption.bold())
                                .foregroundStyle(.indigo)
                            Text("남은 \(upcoming.count)장")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.indigo.opacity(0.14), in: Capsule())
                                .foregroundStyle(.indigo)
                            Image(systemName: showUpcomingHighlights ? "chevron.down" : "chevron.up")
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(showUpcomingHighlights ? "1줄 요약으로 접기" : "다음 장들의 핵심 하이라이트 펼치기")

                    if !showUpcomingHighlights {
                        // Collapsed 1-line roadmap preview of upcoming slides
                        HStack(spacing: 6) {
                            ForEach(upcoming.prefix(3)) { item in
                                Button {
                                    selectCard(at: item.cardIndex)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("#\(item.cardIndex + 1) \(item.title)")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let firstMetric = item.keyMetrics.first {
                                            Text(firstMetric)
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.indigo)
                                        }
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.indigo.opacity(0.08), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if showUpcomingHighlights, let immediateNext = upcoming.first {
                        Button {
                            selectCard(at: immediateNext.cardIndex)
                        } label: {
                            Label("바로 다음 (#\(immediateNext.cardIndex + 1))", systemImage: "arrow.right.circle.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.purple)
                        }
                        .buttonStyle(.plain)
                        .help("다음 슬라이드로 이동 (→)")
                    }

                    Button {
                        hideUpcomingHighlightsPanel = true
                    } label: {
                        Label("숨기기", systemImage: "arrow.down.to.line")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("다음 장 하이라이트 패널을 아래로 완전히 숨깁니다")
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onEnded { value in
                        if value.translation.height > 24 {
                            hideUpcomingHighlightsPanel = true
                        }
                    }
            )

            if showUpcomingHighlights {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(upcoming) { item in
                            let isImmediateNext = item.offsetFromCurrent == 1
                            let cardTint: Color = isImmediateNext ? .purple : .indigo
                            Button {
                                selectCard(at: item.cardIndex)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    // Mini Card Header
                                    HStack(spacing: 5) {
                                        Text(isImmediateNext ? "다음" : "+\(item.offsetFromCurrent)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(cardTint.opacity(isImmediateNext ? 0.18 : 0.12), in: Capsule())
                                            .foregroundStyle(cardTint)
                                        Text("#\(item.cardIndex + 1) \(item.title)")
                                            .font(.caption.bold())
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer(minLength: 2)
                                        if let mins = item.plannedMinutes {
                                            Text(mins == floor(mins) ? "\(Int(mins))분" : String(format: "%.1f분", mins))
                                                .font(.system(size: 10).monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    // Standout Metric Chips
                                    if !item.keyMetrics.isEmpty {
                                        HStack(spacing: 4) {
                                            ForEach(item.keyMetrics, id: \.self) { metric in
                                                Text(metric)
                                                    .font(.system(size: 10, weight: .bold))
                                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                                    .background(cardTint.opacity(0.11), in: Capsule())
                                                    .foregroundStyle(cardTint)
                                            }
                                        }
                                    }

                                    // Key Highlight Bullets
                                    if item.highlights.isEmpty {
                                        Text("(작성된 내용 없음)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        VStack(alignment: .leading, spacing: 3) {
                                            ForEach(Array(item.highlights.enumerated()), id: \.offset) { _, point in
                                                HStack(alignment: .top, spacing: 5) {
                                                    Circle()
                                                        .fill(cardTint.opacity(0.65))
                                                        .frame(width: 4, height: 4)
                                                        .padding(.top, 5)
                                                    Text(CueCardReadabilityFormatter.styledAttributedText(
                                                        point,
                                                        fontSize: 12,
                                                        highlightMetrics: cueCardHighlightMetrics,
                                                        accentColor: cardTint
                                                    ))
                                                    .font(.system(size: 12, weight: .regular))
                                                    .foregroundStyle(.primary.opacity(0.88))
                                                    .lineSpacing(1.5)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                }
                                            }
                                        }
                                    }

                                    if let hint = item.stageHint, !hint.isEmpty {
                                        Text("💡 \(hint)")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.teal)
                                            .lineLimit(1)
                                            .padding(.top, 1)
                                    }

                                    Spacer(minLength: 0)
                                }
                                .padding(9)
                                .frame(width: 248, alignment: .topLeading)
                                .frame(minHeight: 96, maxHeight: 136, alignment: .topLeading)
                                .background(
                                    Color(nsColor: .textBackgroundColor).opacity(isImmediateNext ? 1.0 : 0.85),
                                    in: RoundedRectangle(cornerRadius: 10)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(cardTint.opacity(isImmediateNext ? 0.36 : 0.18), lineWidth: isImmediateNext ? 1.1 : 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("클릭하면 #\(item.cardIndex + 1) \(item.title) 카드로 이동합니다")
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.indigo.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.indigo.opacity(0.16), lineWidth: 0.8))
    }

    @ViewBuilder
    private func cueCardBlockRow(
        card: PresentationCueCard,
        block: CueCardDisplayBlock,
        displayIndex: Int,
        isBilingualCard: Bool,
        activeCueID: String?,
        spacing: CueCardSpacingMode
    ) -> some View {
        switch block.kind {
        case .sectionHeader(let title, let headerLang):
            let tint: Color = {
                switch headerLang {
                case .english: return .indigo
                case .korean: return .teal
                case .neutral: return .purple
                }
            }()
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
                    .foregroundStyle(tint)
                Rectangle()
                    .fill(tint.opacity(0.22))
                    .frame(height: 1)
            }
            .padding(.top, displayIndex == 0 ? 0 : 4)
            .padding(.bottom, 1)

        case .cuePoint(let numberBadge, let leadLabel, let text, let lang):
            let isActive = activeCueID == block.id
            let isDimmedByFocus = cueCardFocusMode && activeCueID != nil && !isActive
            let accent: Color = {
                if isBilingualCard {
                    switch lang {
                    case .english: return .indigo
                    case .korean: return .teal
                    case .neutral: return .purple
                    }
                }
                return .purple
            }()
            let rowFill: Color = {
                if isActive { return accent.opacity(0.11) }
                return displayIndex.isMultiple(of: 2)
                    ? Color.primary.opacity(0.022)
                    : Color.clear
            }()
            let borderColor: Color = isActive ? accent.opacity(0.48) : Color.clear
            let rowOpacity: Double = isDimmedByFocus ? 0.34 : 1.0

            let recKey = "card-\(card.index)-\(block.id)"
            let isLoadingRec = model.loadingCueLineSuggestionKeys.contains(recKey)
            let recResult = model.cueLineSuggestions[recKey]
            let recError = model.cueLineSuggestionErrors[recKey]
            let hasRecTray = isLoadingRec || recResult != nil || recError != nil

            VStack(alignment: .leading, spacing: hasRecTray ? 4 : 0) {
                HStack(alignment: .top, spacing: 9) {
                    // Clean Reading Guide Indicator (mentioned tracking is shown at the cue-card unit level)
                    if let badge = numberBadge {
                        Text(badge)
                            .font(.system(size: max(10, min(13, session.cueCardFontSize * 0.56)), weight: .bold, design: .rounded))
                            .foregroundStyle(isActive ? .white : accent)
                            .frame(width: max(20, min(24, session.cueCardFontSize * 0.98)), height: max(20, min(24, session.cueCardFontSize * 0.98)))
                            .background(isActive ? accent : accent.opacity(0.14), in: Circle())
                            .padding(.top, 1)
                    } else {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isActive ? accent : accent.opacity(isBilingualCard ? 0.65 : 0.45))
                            .frame(width: isActive ? 3.5 : 2.5, height: max(14, session.cueCardFontSize * 0.88))
                            .padding(.top, 3)
                    }

                    CueCardStaticLineText(
                        leadLabel: leadLabel,
                        text: text,
                        fontSize: session.cueCardFontSize,
                        lineSpacing: spacing.lineSpacing(for: session.cueCardFontSize),
                        highlightMetrics: cueCardHighlightMetrics,
                        accentColor: accent,
                        isActive: isActive
                    )

                    // Local LLM Phrase Recommender
                    if model.current?.archivedAt == nil, block.sourceLineIndex != nil {
                        Button {
                            if hasRecTray && !isLoadingRec {
                                model.dismissCueLineSuggestions(for: recKey)
                            } else if !isLoadingRec {
                                let surrounding = card.bodyLines.map { CueCardReadabilityFormatter.stripLeadingBullet($0) }
                                Task {
                                    await model.suggestAlternativePhrasesForCueLine(
                                        targetKey: recKey,
                                        lineText: text,
                                        slideTitle: card.title,
                                        surroundingLines: surrounding
                                    )
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if isLoadingRec {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.65)
                                } else {
                                    Image(systemName: hasRecTray ? "sparkles.rectangle.stack.fill" : "sparkles")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                Text(isLoadingRec ? "추천 중" : "추천문구")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(hasRecTray ? Color.white : Color.indigo)
                            .padding(.horizontal, 6).padding(.vertical, 2.5)
                            .background(hasRecTray ? Color.indigo : Color.indigo.opacity(0.11), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingRec)
                        .help("Local LLM(\(model.localCuePhraseModelBadge))으로 이 문구보다 더 자연스럽고 효과적인 추천문구 3가지를 제안받습니다")
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, spacing.rowVerticalPadding)
                .background(rowFill, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(borderColor, lineWidth: isActive ? 1.2 : 0.8)
                )
                .opacity(rowOpacity)
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        if focusedCueBlockID == block.id && !cueCardFocusMode {
                            focusedCueBlockID = nil
                        } else {
                            focusedCueBlockID = block.id
                        }
                    }
                }

                // Inline Local LLM Alternative Phrasing Tray right underneath this cue card line
                if hasRecTray {
                    CueCardPhraseSuggestionTrayView(
                        targetKey: recKey,
                        isLoading: isLoadingRec,
                        result: recResult,
                        errorMessage: recError,
                        isExportingPPT: pptSync.isExportingNotes,
                        onApply: { chosenPhrase, pushPPT in
                            if let rawIdx = block.sourceLineIndex {
                                let finalLine = CueCardPhraseSuggester.applyingSuggestion(
                                    chosenPhrase,
                                    numberBadge: numberBadge,
                                    leadLabel: leadLabel
                                )
                                model.replaceSingleCueCardBodyLine(
                                    at: card.index,
                                    bodyLineIndex: rawIdx,
                                    with: finalLine,
                                    pushToPPT: pushPPT
                                )
                            }
                            model.dismissCueLineSuggestions(for: recKey)
                        },
                        onRegenerate: {
                            let surrounding = card.bodyLines.map { CueCardReadabilityFormatter.stripLeadingBullet($0) }
                            Task {
                                await model.suggestAlternativePhrasesForCueLine(
                                    targetKey: recKey,
                                    lineText: text,
                                    slideTitle: card.title,
                                    surroundingLines: surrounding
                                )
                            }
                        },
                        onClose: {
                            model.dismissCueLineSuggestions(for: recKey)
                        }
                    )
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                }
            }
        }
    }

    private func formatEstimatedReadTime(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)초" }
        let mins = seconds / 60
        let secs = seconds % 60
        return secs == 0 ? "\(mins)분" : "\(mins)분 \(secs)초"
    }

    private func selectCard(at index: Int) {
        let clamped = min(max(0, index), max(0, cards.count - 1))
        model.updatePresentation { $0.activeCardIndex = clamped }
        if pptSync.autoSyncCueCardsToPPT && pptSync.connectedApp != nil {
            pptSync.perform(.goToSlide(clamped + 1))
        }
    }

    private func moveCard(by delta: Int) {
        let next = min(max(0, activeIndex + delta), max(0, cards.count - 1))
        guard next != activeIndex else { return }
        selectCard(at: next)
    }

    // MARK: - 2D Movable & Persisted Presentation Dock Layouts

    private var presentationNormalDockWorkspace: some View {
        return HSplitView {
            cueCardColumn
                .frame(minWidth: 340, idealWidth: 650, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            liveSelfCaptionCard
                .frame(minWidth: 340, idealWidth: 630, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 8) {
                    ForEach(PresentationAccessoryTab.allCases, id: \.self) { tab in
                        Button {
                            toggleAccessory(tab)
                        } label: {
                            Image(systemName: tab.icon)
                                .frame(width: 28, height: 28)
                                .foregroundStyle(accessoryOpen && accessoryTab == tab ? Color.accentColor : Color.secondary)
                                .background(accessoryOpen && accessoryTab == tab ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help("\(tab.rawValue) \(accessoryOpen && accessoryTab == tab ? "접기" : "보기")")
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 6)
                .frame(width: 36)
                .frame(maxHeight: .infinity)

                if accessoryOpen {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.18))
                        .frame(width: 1)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Label(accessoryTab.rawValue, systemImage: accessoryTab.icon)
                                .font(.caption.bold())
                            Spacer(minLength: 2)
                            Button {
                                accessoryOpen = false
                                model.setSlidePreviewPanelVisible(false)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(.plain)
                            .help("보조 패널 접기")
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 26)

                        Group {
                            switch accessoryTab {
                            case .tools:
                                presentationToolsPanel
                            case .flow:
                                presentationFlowMapPanel
                            case .slides:
                                PresentationSlidePreviewPanelView(
                                    model: model,
                                    pptSync: pptSync,
                                    capturer: model.slidePreviewCapturer,
                                    activeCard: activeCard,
                                    totalCards: cards.count,
                                    onMoveCard: { delta in moveCard(by: delta) }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .padding(.leading, 8)
                    .frame(minWidth: 240, idealWidth: 320, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(minWidth: accessoryOpen ? 285 : 36, idealWidth: accessoryOpen ? 360 : 36, maxWidth: accessoryOpen ? .infinity : 36, maxHeight: .infinity, alignment: .topLeading)
        }
        .transaction { $0.animation = nil }
    }

    private func presentationDockPanelView(
        _ panel: PresentationPanelKind,
        visibleSet: Set<PresentationPanelKind>,
        isStacked: Bool
    ) -> some View {
        let dragID = "pres-\(panel.rawValue)"
        let dock = model.panelLayout.presentationDock
        let isCustomLayout = dock.columns != PresentationPanelKind.defaultColumns

        let extraIcon: String? = {
            if panel == .flowMap || panel == .slidePreview { return "xmark" }
            if panel == .cueCards && isCustomLayout { return "arrow.counterclockwise" }
            return nil
        }()
        let extraHelp: String? = {
            if panel == .flowMap { return "발표 플로우 패널 닫기 (상단 ‘플로우’ 버튼으로 다시 열기)" }
            if panel == .slidePreview { return "발표 슬라이드 화면 패널 닫기 (상단 ‘슬라이드’ 버튼으로 다시 열기)" }
            if panel == .cueCards && isCustomLayout { return "발표 패널 배치 기본값으로 초기화" }
            return nil
        }()
        let extraAction: (() -> Void)? = {
            if panel == .flowMap { return { showFlowPanel = false } }
            if panel == .slidePreview { return { model.setSlidePreviewPanelVisible(false) } }
            if panel == .cueCards && isCustomLayout { return { model.panelLayout.resetPresentationDock() } }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 6) {
            PanelReorderBar(
                title: panel.title,
                icon: panel.icon,
                dragPayload: dragID,
                canMoveLeft: dock.canMoveLeft(panel, visible: visibleSet),
                canMoveRight: dock.canMoveRight(panel, visible: visibleSet),
                moveLeftHelp: "패널 왼쪽으로 이동",
                moveRightHelp: "패널 오른쪽으로 이동",
                dragHelp: "드래그하여 다른 패널 위·아래로 쌓거나 위치를 바꿉니다",
                onMoveLeft: {
                    model.panelLayout.presentationDock.moveLeft(panel, visible: visibleSet)
                },
                onMoveRight: {
                    model.panelLayout.presentationDock.moveRight(panel, visible: visibleSet)
                },
                canMoveUp: dock.canMoveUp(panel, visible: visibleSet),
                canMoveDown: dock.canMoveDown(panel, visible: visibleSet),
                onMoveUp: {
                    model.panelLayout.presentationDock.moveUp(panel, visible: visibleSet)
                },
                onMoveDown: {
                    model.panelLayout.presentationDock.moveDown(panel, visible: visibleSet)
                },
                isStacked: isStacked,
                canToggleStack: dock.canToggleStack(panel, visible: visibleSet),
                onToggleStack: {
                    model.panelLayout.presentationDock.toggleStackOrSplit(panel, visible: visibleSet)
                },
                extraActionIcon: extraIcon,
                extraActionHelp: extraHelp,
                onExtraAction: extraAction
            )

            switch panel {
            case .flowMap:
                presentationFlowMapPanel
            case .cueCards:
                cueCardColumn
            case .liveSTT:
                liveSelfCaptionCard
            case .tools:
                presentationToolsPanel
            case .slidePreview:
                PresentationSlidePreviewPanelView(
                    model: model,
                    pptSync: pptSync,
                    capturer: model.slidePreviewCapturer,
                    activeCard: activeCard,
                    totalCards: cards.count,
                    onMoveCard: { delta in
                        moveCard(by: delta)
                    }
                )
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .dockPanelDropTarget(targetID: dragID, acceptedPrefix: "pres-") { payload, placement in
            guard let source = PresentationPanelKind(rawValue: String(payload.dropFirst("pres-".count))) else {
                return false
            }
            model.panelLayout.presentationDock.drop(source, onto: panel, placement: placement)
            return true
        }
    }

    private var presentationFlowMapPanel: some View {
        let coverageByCardID = model.presentationRenderCache.coverageByCardID(
            markdown: session.notesMarkdown,
            conversation: model.displayConversation,
            autoMentioned: session.resolvedAutoMentionedCues,
            manualOverrides: session.resolvedSpokenCueOverrides,
            trackSpeech: cueCardTrackSpeech
        )
        let cachedFlow = model.presentationRenderCache.flowMap(
            markdown: session.notesMarkdown,
            targetMinutes: session.targetMinutes,
            activeIndex: activeIndex,
            sectionElapsed: session.sectionElapsed,
            coverageByCardID: coverageByCardID
        )

        return PresentationFlowPanelView(
            cards: cards,
            activeIndex: activeIndex,
            targetMinutes: session.targetMinutes,
            sectionElapsed: session.sectionElapsed,
            coverageByCardID: coverageByCardID,
            precomputedFlow: cachedFlow,
            onSelectCard: { idx in
                selectCard(at: idx)
            }
        )
    }

    private var presentationQADockWorkspace: some View {
        let qCount = session.resolvedQuestionNotes.count
        let visibleSet: Set<PresentationQAPanelKind> = qaCompanionMode == .liveCoach
            ? Set(PresentationQAPanelKind.allCases)
            : [.cueCards, .qaCoach]
        let columns = model.panelLayout.presentationQADock.visibleColumns(including: visibleSet)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Q&A 실시간 대응 중", systemImage: "bubble.left.and.exclamationmark.bubble.right.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.teal)
                Spacer()
                Button {
                    model.captureRecentQuestionAsPostIt()
                } label: {
                    Label("방금 질문 저장", systemImage: "pin.fill")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(.orange)
                .help("방금 나온 질문의 음성과 텍스트를 질문기록에 따로 저장 (⌥⌘Q)")

                Button {
                    qaCompanionMode = (qaCompanionMode == .questions) ? .liveCoach : .questions
                } label: {
                    Label(qCount > 0 ? "질문기록 (\(qCount))" : "질문기록", systemImage: "note.text")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(qaCompanionMode == .questions ? .orange : .secondary)

                Button {
                    qaCompanionMode = (qaCompanionMode == .dictionary) ? .liveCoach : .dictionary
                } label: {
                    Label("표현 사전", systemImage: "book.closed.fill")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(qaCompanionMode == .dictionary ? .indigo : .secondary)
                .help("화상 미팅·세미나 핵심 동사 및 발표 표현 사전 열기")

                if qaCompanionMode == .liveCoach {
                    Button {
                        Task { await model.advise() }
                    } label: {
                        Label("답변 추천", systemImage: "sparkles")
                    }
                    .controlSize(.mini)
                    .disabled(model.generating)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

            let qaStructureID = columns.map { $0.map(\.rawValue).joined(separator: "+") }.joined(separator: "|")
            HSplitView {
                ForEach(Array(columns.enumerated()), id: \.element) { colIdx, colPanels in
                    let isFirst = colIdx == 0
                    let isLast = colIdx == columns.count - 1
                    let hasCueCards = colPanels.contains(.cueCards)

                    Group {
                        if colPanels.count == 1, let only = colPanels.first {
                            presentationQADockPanelView(only, visibleSet: visibleSet, isStacked: false)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            VSplitView {
                                ForEach(Array(colPanels.enumerated()), id: \.element) { rowIdx, panel in
                                    presentationQADockPanelView(panel, visibleSet: visibleSet, isStacked: true)
                                        .padding(.top, rowIdx == 0 ? 0 : 6)
                                        .padding(.bottom, rowIdx == colPanels.count - 1 ? 0 : 6)
                                        .frame(minHeight: 160, maxHeight: .infinity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(
                        minWidth: hasCueCards ? 420 : 310,
                        idealWidth: hasCueCards ? 620 : 410,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .padding(.leading, isFirst ? 0 : 8)
                    .padding(.trailing, isLast ? 0 : 8)
                }
            }
            .id(qaStructureID)
            .transaction { $0.animation = nil }
        }
    }

    private func presentationQADockPanelView(
        _ panel: PresentationQAPanelKind,
        visibleSet: Set<PresentationQAPanelKind>,
        isStacked: Bool
    ) -> some View {
        let dragID = "presqa-\(panel.rawValue)"
        let dock = model.panelLayout.presentationQADock
        let displayTitle: String = {
            if panel == .qaCoach && qaCompanionMode == .questions { return "질문기록" }
            if panel == .qaCoach && qaCompanionMode == .dictionary { return "표현 사전" }
            return panel.title
        }()

        return VStack(alignment: .leading, spacing: 6) {
            PanelReorderBar(
                title: displayTitle,
                icon: panel.icon,
                dragPayload: dragID,
                canMoveLeft: dock.canMoveLeft(panel, visible: visibleSet),
                canMoveRight: dock.canMoveRight(panel, visible: visibleSet),
                moveLeftHelp: "패널 왼쪽으로 이동",
                moveRightHelp: "패널 오른쪽으로 이동",
                dragHelp: "드래그하여 위·아래로 쌓거나 위치를 바꿉니다",
                onMoveLeft: {
                    model.panelLayout.presentationQADock.moveLeft(panel, visible: visibleSet)
                },
                onMoveRight: {
                    model.panelLayout.presentationQADock.moveRight(panel, visible: visibleSet)
                },
                canMoveUp: dock.canMoveUp(panel, visible: visibleSet),
                canMoveDown: dock.canMoveDown(panel, visible: visibleSet),
                onMoveUp: {
                    model.panelLayout.presentationQADock.moveUp(panel, visible: visibleSet)
                },
                onMoveDown: {
                    model.panelLayout.presentationQADock.moveDown(panel, visible: visibleSet)
                },
                isStacked: isStacked,
                canToggleStack: dock.canToggleStack(panel, visible: visibleSet),
                onToggleStack: {
                    model.panelLayout.presentationQADock.toggleStackOrSplit(panel, visible: visibleSet)
                }
            )

            switch panel {
            case .cueCards:
                cueCardColumn
            case .qaTranslation:
                TranslationView(model: model)
            case .qaCoach:
                switch qaCompanionMode {
                case .questions:
                    PresentationQuestionNotesView(model: model)
                case .dictionary:
                    PresentationDictionaryView(model: model)
                case .liveCoach:
                    CoachView(model: model)
                }
            }
        }
        .dockPanelDropTarget(targetID: dragID, acceptedPrefix: "presqa-") { payload, placement in
            guard let source = PresentationQAPanelKind(rawValue: String(payload.dropFirst("presqa-".count))) else {
                return false
            }
            model.panelLayout.presentationQADock.drop(source, onto: panel, placement: placement)
            return true
        }
    }

    private var presentationToolsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                let qCount = session.resolvedQuestionNotes.count
                Picker("발표 보조 도구", selection: $rightTab) {
                    ForEach(RightCompanionTab.allCases, id: \.self) { tab in
                        if tab == .questions && qCount > 0 {
                            Text("\(tab.rawValue) (\(qCount))").tag(tab)
                        } else {
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
            if rightTab == .checklist {
                checklistSection
            } else if rightTab == .questions {
                PresentationQuestionNotesView(model: model)
            } else if rightTab == .phrases {
                signpostingSection
            } else {
                PresentationDictionaryView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var liveSelfCaptionCard: some View {
        let latestBlocks = captionConversationID == model.displayConversation?.id ? readingCaptions : []
        let effectiveLiveHeight: CGFloat = max(
            CGFloat(liveCaptionSlotHeight),
            min(200, CGFloat(model.sttAppearance.latestFontSize) * 3.6 + 38)
        )
        let latestTextSize: CGFloat = max(12, min(32, CGFloat(model.sttAppearance.fontSize)))
        let olderTextSize: CGFloat = max(11, latestTextSize - 3)
        let translationTextSize: CGFloat = max(12, CGFloat(model.panelTypography.translation))

        return VStack(alignment: .leading, spacing: liveCaptionCollapsed ? 0 : 6) {
            if liveCaptionCollapsed {
                let latestSnippet: String? = latestBlocks.first.map { block in
                    let translated = block.translation?.translated.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if !translated.isEmpty { return translated }
                    return block.text
                        .replacingOccurrences(of: "[마이크]", with: "")
                        .replacingOccurrences(of: "[Mac 재생음]", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
                Button {
                    liveCaptionCollapsed = false
                } label: {
                    HStack(spacing: 7) {
                        Label("실시간 STT 자막 · 역번역", systemImage: "waveform")
                            .font(.caption.bold())
                            .foregroundStyle(.blue)
                            .fixedSize()
                        if model.listening {
                            Text(model.micMuted ? "음소거됨" : "수신 중")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background((model.micMuted ? Color.red : Color.green).opacity(0.15), in: Capsule())
                                .foregroundStyle(model.micMuted ? .red : .green)
                                .fixedSize()
                        }
                        if let snippet = latestSnippet, !snippet.isEmpty {
                            Text("· \(snippet)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: 4)
                        Label("펼치기", systemImage: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                            .foregroundStyle(.blue)
                            .fixedSize()
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(Color.blue.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.blue.opacity(0.16), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("실시간 STT 자막 · 역번역 패널 펼치기")
            } else {
            HStack(spacing: 6) {
                Button {
                    liveCaptionCollapsed = true
                } label: {
                    Label("실시간 STT 자막 · 역번역", systemImage: "waveform")
                        .font(.subheadline.bold())
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("클릭하면 실시간 STT 자막 · 역번역 패널을 접습니다")
                Spacer()
                Text("\(Int(model.sttAppearance.fontSize))pt")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                PanelFontButton(
                    title: "STT 자막",
                    value: $model.sttAppearance.fontSize,
                    range: STTAppearance.minFontSize...STTAppearance.maxFontSize,
                    defaultValue: 18
                )
                if model.listening {
                    Text(model.micMuted ? "음소거됨" : "수신 중")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((model.micMuted ? Color.red : Color.green).opacity(0.15), in: Capsule())
                        .foregroundStyle(model.micMuted ? .red : .green)
                }
                Button {
                    liveCaptionCollapsed = true
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.semibold))
                        .frame(width: 20, height: 20)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("실시간 STT 자막 · 역번역 패널 접기 (체크리스트 · 질문기록 · 표현 사전 넓게 보기)")
            }

            LiveSTTCaptionRow(
                liveSTT: model.liveSTT,
                appearance: model.sttAppearance,
                followLive: model.followLive,
                isListening: model.listening,
                compact: false,
                alwaysReserveSpace: true,
                fixedHeight: effectiveLiveHeight,
                idlePlaceholder: model.listening ? "음성 대기 중… 한 문장이 온전히 여기에 고정 표시됩니다." : "발표를 시작하면 실시간 STT 자막이 흔들림 없이 표시됩니다."
            )

            HStack {
                Text("최근 원문 · 번역").font(.caption.bold())
                Spacer()
                Button(holdCaptionList ? "최신 보기" : "읽기 고정") {
                    holdCaptionList.toggle()
                    if !holdCaptionList {
                        readingCaptions = model.presentationRenderCache.recentCaptions(for: model.displayConversation)
                    }
                }
                .controlSize(.small)
                .disabled(latestBlocks.isEmpty)
            }

            Group {
                if latestBlocks.isEmpty {
                    Text("발화가 완료되면 최근 원문과 역번역이 이 고정 영역에 표시됩니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(latestBlocks.enumerated()), id: \.element.id) { idx, block in
                                let cleanText = block.text
                                    .replacingOccurrences(of: "[마이크]", with: "")
                                    .replacingOccurrences(of: "[Mac 재생음]", with: "")
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                VStack(alignment: .leading, spacing: 4) {
                                    if !TranslationReading.repeatsSource(cleanText, translation: block.translation?.translated) {
                                        Text(cleanText)
                                            .font(.system(size: idx == 0 ? latestTextSize : olderTextSize, weight: idx == 0 ? .semibold : .regular))
                                            .foregroundStyle(idx == 0 ? .primary : .secondary)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(nil)
                                            .lineSpacing(3)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    if let translated = block.translation?.translated, !translated.isEmpty {
                                        TranslationReadingText(
                                            text: translated,
                                            size: idx == 0 ? translationTextSize : max(12, translationTextSize - 2),
                                            compact: false
                                        )
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 4)
                                    }
                                }
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor).opacity(idx == 0 ? 1.0 : 0.72), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(idx == 0 ? 0.24 : 0.14), lineWidth: 0.8))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transaction { $0.animation = nil }

            // Drag handle to resize the live STT slot height
            HStack {
                Spacer()
                Capsule()
                    .fill(Color.secondary.opacity(0.30))
                    .frame(width: 38, height: 3)
                Spacer()
            }
            .frame(height: 7)
            .contentShape(Rectangle())
            .verticalResizeHoverCursor()
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if liveCaptionDragStart == nil { liveCaptionDragStart = liveCaptionSlotHeight }
                        let base = liveCaptionDragStart ?? liveCaptionSlotHeight
                        liveCaptionSlotHeight = min(240, max(88, base + value.translation.height))
                    }
                    .onEnded { _ in liveCaptionDragStart = nil }
            )
            .help("위아래로 드래그하여 실시간 STT 자막 창 높이를 조절합니다")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: liveCaptionCollapsed ? nil : .infinity, alignment: .topLeading)
        .task(id: model.displayConversation?.id) {
            let id = model.displayConversation?.id
            captionConversationID = id
            holdCaptionList = false
            repeat {
                guard !Task.isCancelled, model.displayConversation?.id == id else { return }
                if !holdCaptionList {
                    readingCaptions = model.presentationRenderCache.recentCaptions(for: model.displayConversation)
                }
                do {
                    try await Task.sleep(for: .milliseconds(readingCaptions.isEmpty ? 400 : 6000))
                } catch { return }
            } while !Task.isCancelled
        }
    }

    private var checklistSection: some View {
        let items = session.checklist
        let doneCount = items.filter(\.isChecked).count

        let profile = PresentationDurationProfile.profile(for: session.targetMinutes)
        let elapsedMinutes = Int(session.elapsedSeconds / 60)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("필수 언급 포인트")
                    .font(.subheadline.bold())
                if !items.isEmpty {
                    Text("\(doneCount)/\(items.count)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((doneCount == items.count ? Color.green : Color.purple).opacity(0.15), in: Capsule())
                        .foregroundStyle(doneCount == items.count ? .green : .purple)
                }
                Spacer()
                if model.recommendingPresentation {
                    ProgressView().controlSize(.mini)
                }
                Button {
                    Task { await model.recommendPresentationAids() }
                } label: {
                    Label("맞춤 추천", systemImage: "sparkles")
                }
                .controlSize(.mini)
                .disabled(model.recommendingPresentation || model.current?.archivedAt != nil)
                .help("발표 시간(\(session.targetMinutes)분)과 메모 내용을 분석해 필수 체크리스트와 전환구를 자동 추천합니다")
                if !items.isEmpty {
                    Button("초기화") { model.resetChecklist() }
                        .controlSize(.mini)
                }
            }

            // Duration pacing guidance banner (TED / Stanford GSB)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.caption2)
                        .foregroundStyle(.indigo)
                    Text("\(profile.label) · 권장 \(profile.recommendedChecklistRange.lowerBound)~\(profile.recommendedChecklistRange.upperBound)개")
                        .font(.caption2.bold())
                        .foregroundStyle(.indigo)
                }
                Text(profile.pacingTip)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))

            // Recommended checklist tray (AI or Instant)
            if let rec = model.presentationRecommendation, !rec.checklist.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label(rec.isAIGenerated ? "AI 추천 포인트" : "시간·내용 즉시 추천", systemImage: "sparkles")
                            .font(.caption2.bold())
                            .foregroundStyle(.purple)
                        Spacer()
                        Button("모두 추가") { model.acceptAllPresentationRecommendations() }
                            .controlSize(.mini)
                        Button { model.dismissPresentationRecommendations() } label: {
                            Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(rec.rationale)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    ForEach(rec.checklist) { item in
                        HStack(spacing: 6) {
                            if let tag = item.stageTag, !tag.isEmpty {
                                Text(tag)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.purple.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                            if let minMark = item.targetMinute {
                                Text("\(minMark)분")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(item.title)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Button {
                                model.acceptRecommendedChecklistItem(item)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.purple)
                            }
                            .buttonStyle(.plain)
                            .help("체크리스트에 추가")
                        }
                    }
                }
                .padding(8)
                .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 6) {
                TextField("예: 35% 절감 / 35% / thirty-five percent", text: $newChecklistText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(submitChecklistItem)
                Button("추가", action: submitChecklistItem)
                    .controlSize(.small)
                    .disabled(newChecklistText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Text("‘/’ 또는 ‘,’로 영어·한국어 별칭을 함께 적으면 발표 중 말할 때 STT가 자동 체크합니다.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ScrollView {
                if items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("등록된 필수 포인트가 없습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Button("\(session.targetMinutes)분 표준 체크리스트 채우기") {
                                model.applyDurationStarterChecklist()
                            }
                            .controlSize(.small)
                            Button {
                                Task { await model.recommendPresentationAids() }
                            } label: {
                                Label("메모 기반 자동 추천", systemImage: "sparkles")
                            }
                            .controlSize(.small)
                            .disabled(model.recommendingPresentation)
                        }
                    }
                    .padding(.top, 8)
                } else {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(items) { item in
                            let overdue = !item.isChecked && item.targetMinute.map { elapsedMinutes > $0 && session.elapsedSeconds > 10 } ?? false
                            HStack(spacing: 8) {
                                Button {
                                    model.toggleChecklistItem(item.id)
                                } label: {
                                    Image(systemName: item.isChecked ? "checkmark.circle.fill" : (overdue ? "exclamationmark.circle.fill" : "circle"))
                                        .foregroundStyle(item.isChecked ? .green : (overdue ? .orange : .secondary))
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        if let tag = item.stageTag, !tag.isEmpty {
                                            Text(tag)
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background((item.isChecked ? Color.green : Color.purple).opacity(0.14), in: Capsule())
                                                .foregroundStyle(item.isChecked ? .green : .purple)
                                        }
                                        if let minMark = item.targetMinute {
                                            Text("\(minMark)분")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(overdue ? .orange : .secondary)
                                        }
                                        if overdue {
                                            Text("아직 미언급")
                                                .font(.caption2.bold())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    Text(item.title)
                                        .font(.system(size: 13, weight: item.isChecked ? .medium : .regular))
                                        .strikethrough(item.isChecked)
                                        .foregroundStyle(item.isChecked ? .secondary : .primary)
                                    if item.autoMatched, let matchedAt = item.matchedAt {
                                        Text("STT 자동 감지 · \(matchedAt.formatted(.dateTime.hour().minute().second()))")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Spacer()
                                Button {
                                    model.removeChecklistItem(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background((item.isChecked ? Color.green : (overdue ? Color.orange : Color.secondary)).opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    private func submitChecklistItem() {
        model.addChecklistItem(newChecklistText)
        newChecklistText = ""
    }

    private var signpostingSection: some View {
        let langCode = model.presentationLanguageCode
        let trimmedQuery = phraseSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let builtInAll = SignpostingCatalog.builtInPhrases(forLanguageCode: langCode)
        let filteredBuiltIn: [PresentationPhrase]
        let filteredCustom: [PresentationPhrase]
        if trimmedQuery.isEmpty {
            filteredBuiltIn = builtInAll.filter { $0.category == selectedCategory }
            filteredCustom = session.customPhrases.filter { $0.category == selectedCategory }
        } else {
            filteredBuiltIn = builtInAll.filter {
                $0.text.localizedCaseInsensitiveContains(trimmedQuery) || $0.meaning.localizedCaseInsensitiveContains(trimmedQuery)
            }
            filteredCustom = session.customPhrases.filter {
                $0.text.localizedCaseInsensitiveContains(trimmedQuery) || $0.meaning.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }
        let combined = filteredCustom + filteredBuiltIn
        let liveSuggestion = PresentationAdvisor.contextualLiveRecommendation(
            session: session,
            cards: cards,
            activeCardIndex: activeIndex,
            languageCode: langCode
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("전환구 치트시트 (\(LanguageCatalog.displayName(for: langCode, in: model.uiLanguage)))")
                    .font(.subheadline.bold())
                    .lineLimit(1)
                Spacer()
                if model.recommendingPresentation {
                    ProgressView().controlSize(.mini)
                }
                Button {
                    Task { await model.recommendPresentationAids() }
                } label: {
                    Label("맞춤 추천", systemImage: "sparkles")
                }
                .controlSize(.mini)
                .disabled(model.recommendingPresentation || model.current?.archivedAt != nil)
                .help("현재 발표 시간과 메모 내용에 꼭 맞는 전환구 표현을 추천합니다")
                Button {
                    showingAddPhrase.toggle()
                } label: {
                    Label("내 표현", systemImage: showingAddPhrase ? "minus.circle" : "plus.circle")
                }
                .controlSize(.mini)
            }

            // Live context-aware "Right Now" signposting card
            if !liveSuggestion.phrases.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Label(liveSuggestion.badge, systemImage: liveSuggestion.category.icon)
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                        Spacer()
                        Button(liveSuggestion.category.title + " 더보기") {
                            selectedCategory = liveSuggestion.category
                            phraseSearch = ""
                        }
                        .font(.caption2)
                        .buttonStyle(.plain)
                        .foregroundStyle(.teal)
                    }
                    Text(liveSuggestion.reason)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ForEach(liveSuggestion.phrases) { item in
                        HStack(alignment: .top, spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.text)
                                    .font(.caption.weight(.semibold))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(item.meaning)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.text, forType: .string)
                                copiedPhraseID = item.id
                                Task {
                                    try? await Task.sleep(for: .seconds(1.2))
                                    if copiedPhraseID == item.id { copiedPhraseID = nil }
                                }
                            } label: {
                                Image(systemName: copiedPhraseID == item.id ? "checkmark" : "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(copiedPhraseID == item.id ? .green : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                .padding(8)
                .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
            }

            // Recommended topic-specific phrases tray
            if let rec = model.presentationRecommendation, !rec.phrases.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Label(rec.isAIGenerated ? "AI 맞춤 추천 전환구" : "내용 기반 추천 전환구", systemImage: "sparkles")
                            .font(.caption2.bold())
                            .foregroundStyle(.purple)
                        Spacer()
                        Button("모두 저장") { model.acceptAllPresentationRecommendations() }
                            .controlSize(.mini)
                        Button { model.dismissPresentationRecommendations() } label: {
                            Image(systemName: "xmark").font(.caption2).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(rec.phrases) { phrase in
                        HStack(alignment: .top, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(phrase.category.title)] \(phrase.text)")
                                    .font(.caption.weight(.medium))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(phrase.meaning)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                model.acceptRecommendedPhrase(phrase)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.purple)
                            }
                            .buttonStyle(.plain)
                            .help("내 전환구에 저장")
                        }
                    }
                }
                .padding(8)
                .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if showingAddPhrase {
                VStack(spacing: 6) {
                    TextField("발표 표현 (예: Let me double-check that after the session.)", text: $newPhraseText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    HStack(spacing: 6) {
                        TextField("뜻 / 메모 (선택)", text: $newPhraseMeaning)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                        Button("저장") {
                            model.addCustomPhrase(category: selectedCategory, text: newPhraseText, meaning: newPhraseMeaning)
                            newPhraseText = ""
                            newPhraseMeaning = ""
                            showingAddPhrase = false
                        }
                        .controlSize(.small)
                        .disabled(newPhraseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(8)
                .background(Color.purple.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }

            TextField("전환구 검색 (예: chart, demo, Q&A, 시간…)", text: $phraseSearch)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

            if trimmedQuery.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(SignpostingCategory.allCases) { cat in
                            let selected = selectedCategory == cat
                            Button {
                                selectedCategory = cat
                            } label: {
                                Text(cat.title)
                                    .font(.caption2.weight(selected ? .bold : .medium))
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(selected ? Color.purple : Color.secondary.opacity(0.10), in: Capsule())
                                    .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    if combined.isEmpty {
                        Text("일치하는 전환구가 없습니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    ForEach(combined) { phrase in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(phrase.text)
                                    .font(.system(size: 13, weight: .semibold))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 6) {
                                    if !trimmedQuery.isEmpty {
                                        Text(phrase.category.title)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(Color.purple.opacity(0.12), in: Capsule())
                                            .foregroundStyle(.purple)
                                    }
                                    Text(phrase.meaning)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if phrase.isCustom {
                                        Text("내 표현")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.purple)
                                    }
                                }
                            }
                            VStack(spacing: 4) {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(phrase.text, forType: .string)
                                    copiedPhraseID = phrase.id
                                    Task {
                                        try? await Task.sleep(for: .seconds(1.2))
                                        if copiedPhraseID == phrase.id { copiedPhraseID = nil }
                                    }
                                } label: {
                                    Image(systemName: copiedPhraseID == phrase.id ? "checkmark" : "doc.on.doc")
                                        .font(.caption2)
                                        .foregroundStyle(copiedPhraseID == phrase.id ? .green : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help("표현 복사")

                                if phrase.isCustom {
                                    Button {
                                        model.removeCustomPhrase(phrase.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(9)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    // MARK: - Live Q&A Mode Right Column

    private var qaCompanionView: some View {
        let qCount = session.resolvedQuestionNotes.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Q&A 실시간 대응 중", systemImage: "bubble.left.and.exclamationmark.bubble.right.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.teal)
                Spacer()
                Button {
                    model.captureRecentQuestionAsPostIt()
                } label: {
                    Label("방금 질문 저장", systemImage: "pin.fill")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(.orange)
                .help("방금 나온 질문의 음성과 텍스트를 질문기록에 따로 저장 (⌥⌘Q)")

                Button {
                    qaCompanionMode = (qaCompanionMode == .questions) ? .liveCoach : .questions
                } label: {
                    Label(qCount > 0 ? "질문기록 (\(qCount))" : "질문기록", systemImage: "note.text")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(qaCompanionMode == .questions ? .orange : .secondary)

                Button {
                    qaCompanionMode = (qaCompanionMode == .dictionary) ? .liveCoach : .dictionary
                } label: {
                    Label("표현 사전", systemImage: "book.closed.fill")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .tint(qaCompanionMode == .dictionary ? .indigo : .secondary)
                .help("화상 미팅·세미나 핵심 동사 및 발표 표현 사전 열기")

                if qaCompanionMode == .liveCoach {
                    Button {
                        Task { await model.advise() }
                    } label: {
                        Label("답변 추천", systemImage: "sparkles")
                    }
                    .controlSize(.mini)
                    .disabled(model.generating)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

            switch qaCompanionMode {
            case .questions:
                PresentationQuestionNotesView(model: model)
            case .dictionary:
                PresentationDictionaryView(model: model)
            case .liveCoach:
                VSplitView {
                    TranslationView(model: model)
                        .frame(minHeight: 160, idealHeight: 230)
                        .padding(.bottom, 6)

                    CoachView(model: model)
                        .frame(minHeight: 180, idealHeight: 260)
                        .padding(.top, 6)
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private func formatClock(_ remaining: TimeInterval) -> String {
        let sign = remaining < 0 ? "+" : ""
        return sign + formatDuration(abs(remaining))
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
