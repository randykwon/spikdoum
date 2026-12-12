import Foundation
import AppKit
import FoundationModels
import UniformTypeIdentifiers

extension AppModel {
    var activeInterview: InterviewSession {
        current?.interview ?? InterviewSession()
    }

    func ensureInterviewSession() {
        guard let index = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[index].archivedAt == nil else { return }
        if conversations[index].interview == nil {
            conversations[index].interview = InterviewSession()
            scheduleSave()
        }
    }

    func mutateInterview(saveImmediately: Bool = false, _ body: (inout InterviewSession) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[index].archivedAt == nil else { return }
        var session = conversations[index].interview ?? InterviewSession()
        body(&session)
        conversations[index].interview = session
        if saveImmediately { save() } else { scheduleSave() }
    }

    // MARK: - Story Card & Reverse Question Management

    func addInterviewStoryCard(_ card: InterviewStoryCard) {
        mutateInterview(saveImmediately: true) { session in
            session.storyCards.insert(card, at: 0)
        }
        storyBank.syncFromInterviewCard(card, conversationTitle: current?.title)
    }

    func updateInterviewStoryCard(_ card: InterviewStoryCard) {
        mutateInterview(saveImmediately: true) { session in
            guard let idx = session.storyCards.firstIndex(where: { $0.id == card.id }) else { return }
            session.storyCards[idx] = card
        }
        storyBank.syncFromInterviewCard(card, conversationTitle: current?.title)
    }

    func deleteInterviewStoryCard(_ id: UUID) {
        mutateInterview(saveImmediately: true) { session in
            session.storyCards.removeAll { $0.id == id }
        }
    }

    func toggleInterviewStoryUsed(_ id: UUID) {
        mutateInterview(saveImmediately: false) { session in
            guard let idx = session.storyCards.firstIndex(where: { $0.id == id }) else { return }
            session.storyCards[idx].usedInInterview.toggle()
        }
    }

    func addInterviewReverseQuestion(category: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cat = category.trimmingCharacters(in: .whitespacesAndNewlines)
        mutateInterview(saveImmediately: true) { session in
            session.reverseQuestions.insert(
                InterviewReverseQuestion(category: cat.isEmpty ? "직접 추가" : cat, text: trimmed),
                at: 0
            )
        }
    }

    func toggleInterviewReverseQuestionAsked(_ id: UUID) {
        mutateInterview(saveImmediately: false) { session in
            guard let idx = session.reverseQuestions.firstIndex(where: { $0.id == id }) else { return }
            session.reverseQuestions[idx].asked.toggle()
        }
    }

    func removeInterviewReverseQuestion(_ id: UUID) {
        mutateInterview(saveImmediately: true) { session in
            session.reverseQuestions.removeAll { $0.id == id }
        }
    }

    func importInterviewResumeFromFile() {
        let panel = NSOpenPanel()
        panel.title = "이력서 · 경력 요약 파일 불러오기 (.txt, .md, .pdf, .docx)"
        panel.prompt = "불러오기"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.plainText, .utf8PlainText, .pdf]
        for ext in ["md", "docx"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.append(ut)
            }
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target = selectedID
        Task {
            do {
                let extracted = try await Task.detached(priority: .userInitiated) { try KnowledgeBankExtractor.extract(from: url) }.value
                guard selectedID == target else { return }
                let text = extracted.extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    interviewError = "선택한 파일에 텍스트 내용이 없습니다."
                    return
                }
                mutateInterview(saveImmediately: true) { session in
                    session.resumeSummary = String(text.prefix(4000))
                }
                let archived = await registerFileInKnowledgeBank(from: url, preferredCategory: .resume, autoLink: true)
                    guard selectedID == target else { return }
                    guard archived != nil else { interviewError = knowledgeBank.lastError; return }
                interviewError = nil
                presetNotice = "‘\(url.lastPathComponent)’에서 이력·경력 요약을 불러오고 지식은행에 자동 보관했습니다."
            } catch {
                interviewError = "파일을 읽지 못했습니다: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Prepared Answers Upload, Parsing & Management

    func importInterviewPreparedAnswersFromFile(replaceExisting: Bool = true) {
        let panel = NSOpenPanel()
        panel.title = "내 면접 답변 가이드 불러오기 (.md, .txt, .pdf, .docx)"
        panel.prompt = "불러오기"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.plainText, .utf8PlainText, .pdf]
        for ext in ["md", "docx"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.insert(ut, at: 0)
            }
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target = selectedID
        Task {
            do {
                let extracted = try await Task.detached(priority: .userInitiated) { try KnowledgeBankExtractor.extract(from: url) }.value
                guard selectedID == target else { return }
                let count = importInterviewPreparedAnswers(
                    fromMarkdown: extracted.extractedText,
                    sourceName: url.lastPathComponent,
                    replaceExisting: replaceExisting,
                    archiveToKnowledgeBank: false
                )
                if count > 0 {
                    let archived = await registerFileInKnowledgeBank(from: url, preferredCategory: .interviewAnswers, autoLink: true)
                    guard selectedID == target else { return }
                    guard archived != nil else { interviewError = knowledgeBank.lastError; return }
                }
            } catch {
                interviewError = "답변 파일을 읽지 못했습니다: \(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    func importInterviewPreparedAnswers(
        fromMarkdown rawText: String,
        sourceName: String? = nil,
        replaceExisting: Bool = true,
        archiveToKnowledgeBank: Bool = true
    ) -> Int {
        guard current?.archivedAt == nil else { return 0 }
        ensureInterviewSession()

        let parsed = InterviewPreparedAnswerParser.parse(rawText)
        guard !parsed.answers.isEmpty else {
            interviewError = "불러올 질문·답변 항목을 찾지 못했습니다. ‘### 1. 질문’ 또는 ‘Q: 질문 / A: 답변’ 형식인지 확인해주세요."
            return 0
        }

        let cleanSourceName = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = parsed.guideTitle ?? ((cleanSourceName?.isEmpty == false) ? cleanSourceName : nil)

        mutateInterview(saveImmediately: true) { session in
            if replaceExisting {
                session.preparedAnswers = parsed.answers
                if let resolvedTitle {
                    session.preparedGuideTitle = resolvedTitle
                }
            } else {
                session.preparedAnswers.append(contentsOf: parsed.answers)
                if session.preparedGuideTitle == nil, let resolvedTitle {
                    session.preparedGuideTitle = resolvedTitle
                }
            }

            if session.companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let company = parsed.companyHint, !company.isEmpty {
                session.companyName = company
            }
            if session.targetRole.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let role = parsed.targetRoleHint, !role.isEmpty {
                session.targetRole = role
            }
            if parsed.answers.contains(where: { !$0.englishAnswer.isEmpty }) {
                session.includeEnglishAnswer = true
            }
        }

        if archiveToKnowledgeBank {
            _ = registerTextInKnowledgeBank(
                title: resolvedTitle ?? "면접 준비 답변 가이드",
                text: rawText,
                fileExtension: "md",
                preferredCategory: .interviewAnswers,
                autoLink: true
            )
        }

        interviewError = nil
        let unfilledCount = parsed.answers.reduce(0) { $0 + $1.unfinishedPlaceholders.count }
        let label = resolvedTitle ?? "붙여넣은 가이드"
        let actionVerb = replaceExisting ? "불러왔습니다" : "추가했습니다"
        if unfilledCount > 0 {
            presetNotice = "‘\(label)’에서 준비 답변 \(parsed.answers.count)개를 \(actionVerb) (미완성 빈칸 \(unfilledCount)곳)."
        } else {
            presetNotice = "‘\(label)’에서 준비 답변 \(parsed.answers.count)개를 \(actionVerb)."
        }
        return parsed.answers.count
    }

    func addInterviewPreparedAnswer(_ answer: InterviewPreparedAnswer) {
        ensureInterviewSession()
        mutateInterview(saveImmediately: true) { session in
            session.preparedAnswers.insert(answer, at: 0)
            if !answer.englishAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                session.includeEnglishAnswer = true
            }
        }
    }

    func updateInterviewPreparedAnswer(_ answer: InterviewPreparedAnswer) {
        mutateInterview(saveImmediately: true) { session in
            guard let idx = session.preparedAnswers.firstIndex(where: { $0.id == answer.id }) else { return }
            session.preparedAnswers[idx] = answer
        }
    }

    func deleteInterviewPreparedAnswer(_ id: UUID) {
        mutateInterview(saveImmediately: true) { session in
            session.preparedAnswers.removeAll { $0.id == id }
        }
    }

    func toggleInterviewPreparedAnswerUsed(_ id: UUID) {
        mutateInterview(saveImmediately: false) { session in
            guard let idx = session.preparedAnswers.firstIndex(where: { $0.id == id }) else { return }
            session.preparedAnswers[idx].usedInInterview.toggle()
        }
    }

    func clearInterviewPreparedAnswers() {
        mutateInterview(saveImmediately: true) { session in
            session.preparedAnswers.removeAll()
            session.preparedGuideTitle = nil
        }
    }

    /// Generates an AI answer specifically adapted from a chosen prepared answer
    /// (either adapting it to the latest live question or refining the prepared question itself).
    func generateInterviewAnswerFromPrepared(
        _ prepared: InterviewPreparedAnswer,
        forExistingQAItemID existingID: UUID? = nil,
        lengthMode: InterviewAnswerLengthMode? = nil
    ) {
        guard current?.archivedAt == nil else { return }
        ensureInterviewSession()
        interviewError = nil

        let resolvedMode = lengthMode ?? (prepared.englishAnswer.isEmpty ? defaultInterviewAnswerLengthMode() : .englishReply)
        if let existingID, activeInterview.qaItems.contains(where: { $0.id == existingID }) {
            Task { [weak self] in
                await self?.generateInterviewAnswer(for: existingID, lengthMode: resolvedMode, forcedPreparedAnswer: prepared)
            }
            return
        }

        let item = InterviewQAItem(
            sourceLabel: "내 답변 변형",
            question: prepared.question,
            translatedQuestion: nil,
            category: prepared.category,
            autoCaptured: false
        )
        mutateInterview(saveImmediately: true) { session in
            session.qaItems.insert(item, at: 0)
        }
        Task { [weak self] in
            await self?.generateInterviewAnswer(for: item.id, lengthMode: resolvedMode, forcedPreparedAnswer: prepared)
        }
    }

    // MARK: - Speaker Role Assignment & End-of-Turn Question Catcher

    enum InterviewTurnFinalizeReason {
        case silenceTimeout
        case speakerSwitch
        case manualForce
        case captureStopped
    }

    func assignInterviewSpeakerRole(_ speakerID: Int, role: InterviewSpeakerRole) {
        ensureInterviewSession()
        mutateInterview(saveImmediately: false) { session in
            if role == .candidate {
                session.candidateSpeakerID = speakerID
                session.interviewerSpeakerIDs.removeAll { $0 == speakerID }
            } else if role == .interviewer {
                if session.candidateSpeakerID == speakerID {
                    session.candidateSpeakerID = nil
                }
                if !session.interviewerSpeakerIDs.contains(speakerID) {
                    session.interviewerSpeakerIDs.append(speakerID)
                }
            } else {
                if session.candidateSpeakerID == speakerID {
                    session.candidateSpeakerID = nil
                }
                session.interviewerSpeakerIDs.removeAll { $0 == speakerID }
            }
        }
        // If an active turn belongs to a speaker who was just marked as candidate ("나"), discard it.
        if let turn = activeInterviewerTurn, turn.diarizedSpeakerID == speakerID {
            if role == .candidate {
                discardActiveInterviewerTurn()
            } else if role == .interviewer {
                activeInterviewerTurn?.speakerRole = .interviewer
                activeInterviewerTurn?.speakerLabel = "면접관 (화자 \(speakerID))"
            }
        }
    }

    func cycleInterviewSpeakerRole(_ speakerID: Int) {
        let session = activeInterview
        if session.interviewerSpeakerIDs.contains(speakerID) {
            assignInterviewSpeakerRole(speakerID, role: .candidate)
        } else if session.candidateSpeakerID == speakerID {
            assignInterviewSpeakerRole(speakerID, role: .unknown)
        } else {
            assignInterviewSpeakerRole(speakerID, role: .interviewer)
        }
    }

    func setInterviewAnswerMatchingPaused(_ paused: Bool) {
        ensureInterviewSession()
        mutateInterview(saveImmediately: false) { session in
            session.pauseAnswerMatching = paused
        }
        if paused {
            interviewTurnSettleTask?.cancel()
            interviewTurnSettleTask = nil
            interviewFollowUpRegenTask?.cancel()
            interviewFollowUpRegenTask = nil
            activeInterviewerTurn = nil
            lastFinalizedInterviewerTurn = nil
        }
    }

    func handleInterviewLiveInterim(text: String, sourceTag: String?) {
        guard perspective == .interview,
              let convoIndex = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[convoIndex].archivedAt == nil else { return }

        let session = conversations[convoIndex].interview ?? InterviewSession()
        guard !session.pauseAnswerMatching else { return }

        let cleaned = TranslationPolicy.displayText(strippingSourceTag: text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let diarizedID = (!includeSystemAudio && !systemAudioOnly)
            ? conversations[convoIndex].turns?.last?.speaker
            : nil
        let resolved = InterviewTurnCatcher.resolveSpeaker(
            sourceTag: sourceTag,
            diarizedSpeakerID: diarizedID,
            includeSystemAudio: includeSystemAudio,
            systemAudioOnly: systemAudioOnly,
            session: session
        )

        // When candidate ("나") begins speaking clearly, interviewer has finished asking — finalize immediately!
        if resolved.role == .candidate {
            if cleaned.count >= 6, activeInterviewerTurn != nil {
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
            }
            if cleaned.count >= 6 {
                lastFinalizedInterviewerTurn = nil
            }
            return
        }

        // Interviewer (or unknown speaker in single-mic mode) is actively talking:
        // keep extending live interim and pause settle timeout so we NEVER cut off mid-sentence.
        guard !InterviewTurnCatcher.isBackchannelOrFiller(cleaned) || activeInterviewerTurn != nil else {
            return
        }

        let now = Date()
        if var turn = activeInterviewerTurn {
            if turn.speakerKey == resolved.key || (turn.speakerKey == "mic" && resolved.key.hasPrefix("speaker-")) {
                turn.speakerKey = resolved.key
                turn.speakerLabel = resolved.label
                turn.speakerRole = resolved.role
                turn.diarizedSpeakerID = resolved.diarizedSpeakerID
                turn.interimText = cleaned
                turn.lastActivityAt = now
                turn.phase = .collecting
                activeInterviewerTurn = turn
                // Defer settle while interviewer is still speaking; schedule safety settle in case STT drops final callback.
                scheduleInterviewTurnSettle(for: turn, extraSafetyBuffer: 1.4)
            } else if cleaned.count >= 8 {
                // Speaker switched in single-mic diarized mode -> finalize previous speaker's question first!
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
                startCollectingInterimTurn(resolved: resolved, interimText: cleaned, at: now)
            }
        } else if cleaned.count >= 5 && !InterviewTurnCatcher.isBackchannelOrFiller(cleaned) {
            startCollectingInterimTurn(resolved: resolved, interimText: cleaned, at: now)
        }
    }

    private func startCollectingInterimTurn(
        resolved: InterviewTurnCatcher.ResolvedSpeaker,
        interimText: String,
        at now: Date
    ) {
        let turn = InterviewLiveTurn(
            speakerKey: resolved.key,
            speakerLabel: resolved.label,
            speakerRole: resolved.role,
            diarizedSpeakerID: resolved.diarizedSpeakerID,
            segments: [],
            interimText: interimText,
            startedAt: now,
            lastActivityAt: now,
            phase: .collecting
        )
        activeInterviewerTurn = turn
        scheduleInterviewTurnSettle(for: turn, extraSafetyBuffer: 1.6)
    }

    func syncInterviewDiarizedSpeaker(at index: Int) {
        guard perspective == .interview,
              conversations.indices.contains(index),
              conversations[index].id == selectedID,
              !includeSystemAudio && !systemAudioOnly,
              let latestTurn = conversations[index].turns?.last,
              let speakerID = latestTurn.speaker else { return }

        let session = conversations[index].interview ?? InterviewSession()
        guard !session.pauseAnswerMatching else { return }
        let resolved = InterviewTurnCatcher.resolveSpeaker(
            sourceTag: nil,
            diarizedSpeakerID: speakerID,
            includeSystemAudio: false,
            systemAudioOnly: false,
            session: session
        )

        if resolved.role == .candidate {
            if let active = activeInterviewerTurn, active.diarizedSpeakerID != speakerID {
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
            } else if let active = activeInterviewerTurn, active.diarizedSpeakerID == speakerID {
                discardActiveInterviewerTurn()
            }
            lastFinalizedInterviewerTurn = nil
            return
        }

        if var active = activeInterviewerTurn {
            if let existingID = active.diarizedSpeakerID, existingID != speakerID {
                // Diarized voice changed from one speaker to another -> finish previous question first.
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
            } else {
                active.diarizedSpeakerID = speakerID
                active.speakerKey = resolved.key
                active.speakerLabel = resolved.label
                active.speakerRole = resolved.role
                activeInterviewerTurn = active
            }
        }
    }

    func handleInterviewCaptureStopped() {
        interviewTurnSettleTask?.cancel()
        interviewTurnSettleTask = nil
        interviewFollowUpRegenTask?.cancel()
        interviewFollowUpRegenTask = nil
        if activeInterviewerTurn != nil {
            finalizeActiveInterviewerTurn(reason: .captureStopped)
        }
    }

    func commitActiveInterviewerTurnNow(lengthMode: InterviewAnswerLengthMode? = nil) {
        finalizeActiveInterviewerTurn(reason: .manualForce, lengthModeOverride: lengthMode)
    }

    func discardActiveInterviewerTurn() {
        interviewTurnSettleTask?.cancel()
        interviewTurnSettleTask = nil
        activeInterviewerTurn = nil
    }

    // MARK: - Interview Q&A Capture & AI Answer Generation

    func deleteInterviewQAItem(_ id: UUID) {
        interviewAnswerTokens.removeValue(forKey: id)
        loadingInterviewQAIDs.remove(id)
        if lastFinalizedInterviewerTurn?.qaItemID == id {
            lastFinalizedInterviewerTurn = nil
        }
        mutateInterview(saveImmediately: true) { session in
            session.qaItems.removeAll { $0.id == id }
        }
    }

    func toggleInterviewQAPin(_ id: UUID) {
        mutateInterview(saveImmediately: false) { session in
            guard let idx = session.qaItems.firstIndex(where: { $0.id == id }) else { return }
            session.qaItems[idx].isPinned.toggle()
        }
    }

    /// Captures the complete latest interviewer turn (immediately committing any in-progress multi-sentence turn,
    /// or gathering all consecutive trailing interviewer spans) and generates a tailored STAR interview answer.
    func captureAndAnswerLatestInterviewerTurn(lengthMode: InterviewAnswerLengthMode? = nil) {
        guard current?.archivedAt == nil else { return }
        ensureInterviewSession()

        if let active = activeInterviewerTurn,
           !active.fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalizeActiveInterviewerTurn(reason: .manualForce, lengthModeOverride: lengthMode)
            return
        }

        let spans = current?.transcriptSpans ?? []
        let remoteSpans = spans.filter { TranslationPolicy.sourceTag(of: $0.text) == "Mac 재생음" }

        var rawQuestion = ""
        var sourceLabel = "면접관"
        var sourceSpanID: UUID? = nil

        if let lastRemote = remoteSpans.last {
            // Gather consecutive trailing interviewer spans within 20s so multi-sentence questions stay intact.
            var collected: [TranscriptSpan] = [lastRemote]
            for prev in spans.reversed().drop(while: { $0.id != lastRemote.id }).dropFirst() {
                guard TranslationPolicy.sourceTag(of: prev.text) == "Mac 재생음" else { break }
                if let earliest = collected.first, earliest.date.timeIntervalSince(prev.date) <= 20.0 {
                    collected.insert(prev, at: 0)
                } else {
                    break
                }
            }
            rawQuestion = collected.reduce("") { acc, span in
                let clean = TranslationPolicy.displayText(strippingSourceTag: span.text)
                return InterviewTurnCatcher.mergeTurnText(existing: acc, incoming: clean)
            }
            sourceLabel = "면접관"
            sourceSpanID = lastRemote.id
        } else if let lastTurn = current?.turns?.last,
                  !lastTurn.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawQuestion = lastTurn.text.trimmingCharacters(in: .whitespacesAndNewlines)
            sourceLabel = lastTurn.speaker.map { "화자 \($0)" } ?? "현장 질문"
        } else if let lastSpan = spans.last {
            rawQuestion = TranslationPolicy.displayText(strippingSourceTag: lastSpan.text)
            let tag = TranslationPolicy.sourceTag(of: lastSpan.text)
            sourceLabel = tag == "Mac 재생음" ? "면접관" : "현장 질문"
            sourceSpanID = lastSpan.id
        } else if !liveSTT.displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawQuestion = liveSTT.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            sourceLabel = liveSTT.displaySourceTag == "Mac 재생음" ? "면접관" : "실시간 질문"
        }

        let trimmed = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            interviewError = "아직 인식된 면접관 질문이 없습니다. 듣기를 시작하거나 아래 입력창에 질문을 직접 입력해보세요."
            return
        }

        interviewError = nil
        let matchedTranslation = latestTranslationMatching(question: trimmed)
        let category = InterviewAssistantEngine.classifyQuestion(trimmed)
        let item = InterviewQAItem(
            sourceLabel: sourceLabel,
            question: trimmed,
            translatedQuestion: matchedTranslation,
            category: category,
            autoCaptured: false,
            sourceSpanID: sourceSpanID
        )
        mutateInterview(saveImmediately: true) { session in
            session.qaItems.insert(item, at: 0)
        }
        let resolvedMode = lengthMode ?? defaultInterviewAnswerLengthMode()
        Task { [weak self] in
            await self?.generateInterviewAnswer(for: item.id, lengthMode: resolvedMode)
        }
    }

    func askManualInterviewQuestion(_ rawQuestion: String, lengthMode: InterviewAnswerLengthMode? = nil) {
        let trimmed = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, current?.archivedAt == nil else { return }
        ensureInterviewSession()
        interviewError = nil

        let category = InterviewAssistantEngine.classifyQuestion(trimmed)
        let item = InterviewQAItem(
            sourceLabel: "직접 입력",
            question: trimmed,
            translatedQuestion: nil,
            category: category,
            autoCaptured: false
        )
        mutateInterview(saveImmediately: true) { session in
            session.qaItems.insert(item, at: 0)
        }
        let resolvedMode = lengthMode ?? defaultInterviewAnswerLengthMode()
        Task { [weak self] in
            await self?.generateInterviewAnswer(for: item.id, lengthMode: resolvedMode)
        }
    }

    func answerSpecificTranscriptBlock(
        text: String,
        translated: String?,
        sourceTag: String?,
        speakerLabelOverride: String? = nil
    ) {
        let cleaned = TranslationPolicy.displayText(strippingSourceTag: text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, current?.archivedAt == nil else { return }
        ensureInterviewSession()
        interviewError = nil

        let category = InterviewAssistantEngine.classifyQuestion(cleaned)
        let label = speakerLabelOverride ?? (sourceTag == "Mac 재생음" ? "면접관" : "현장 질문")
        let item = InterviewQAItem(
            sourceLabel: label,
            question: cleaned,
            translatedQuestion: translated,
            category: category,
            autoCaptured: false
        )
        mutateInterview(saveImmediately: true) { session in
            session.qaItems.insert(item, at: 0)
        }
        let resolvedMode = defaultInterviewAnswerLengthMode()
        Task { [weak self] in
            await self?.generateInterviewAnswer(for: item.id, lengthMode: resolvedMode)
        }
    }

    /// Speaker-aware end-of-turn interviewer question catcher (single-mic / span fallback path).
    func detectAndAutoCaptureInterviewQuestion(at index: Int) {
        guard perspective == .interview,
              conversations.indices.contains(index),
              conversations[index].archivedAt == nil,
              let latestSpan = conversations[index].transcriptSpans?.last else { return }

        // If RecentActivity coalesced multiple lines into one span, always inspect the newest line's explicit source tag.
        let lines = latestSpan.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let focusedLine = lines.last ?? latestSpan.text
        let sourceTag = TranslationPolicy.sourceTag(of: focusedLine) ?? TranslationPolicy.sourceTag(of: latestSpan.text)
        let diarizedID = (!includeSystemAudio && !systemAudioOnly)
            ? conversations[index].turns?.last?.speaker
            : nil

        handleInterviewCommittedUtterance(
            sourceTag: sourceTag,
            segmentID: latestSpan.id,
            rawText: focusedLine,
            diarizedSpeakerID: diarizedID,
            at: latestSpan.date
        )
    }

    /// Authoritative committed utterance handler called directly from `receiveDuplex` (bypassing RecentActivity's
    /// 8s/220-char span coalescing so `[Mac 재생음]` and `[마이크]` can NEVER bleed into each other!)
    /// and from single-mic `detectAndAutoCaptureInterviewQuestion`.
    func handleInterviewCommittedUtterance(
        sourceTag: String?,
        segmentID: UUID,
        rawText: String,
        diarizedSpeakerID: Int?,
        at timestamp: Date
    ) {
        guard perspective == .interview,
              let index = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[index].archivedAt == nil else { return }

        if conversations[index].interview == nil {
            conversations[index].interview = InterviewSession()
        }
        guard let session = conversations[index].interview, !session.pauseAnswerMatching else { return }

        let resolved = InterviewTurnCatcher.resolveSpeaker(
            sourceTag: sourceTag,
            diarizedSpeakerID: diarizedSpeakerID,
            includeSystemAudio: includeSystemAudio,
            systemAudioOnly: systemAudioOnly,
            session: session
        )

        // 1. Candidate ("나") spoke -> immediately finalize any pending interviewer question & clear continuation window.
        if resolved.role == .candidate {
            if activeInterviewerTurn != nil {
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
            }
            lastFinalizedInterviewerTurn = nil
            return
        }

        let cleanText = TranslationPolicy.displayText(strippingSourceTag: rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return }

        let matchedTranslation = latestTranslationMatching(question: cleanText)

        // Ignore pure short acknowledgements & housekeeping ("Okay, got it", "Can you hear me?") when no turn is active.
        if activeInterviewerTurn == nil
            && (InterviewTurnCatcher.isBackchannelOrFiller(cleanText) || InterviewTurnCatcher.isHousekeepingOrGreeting(cleanText)) {
            return
        }

        // 2. Post-finalization continuation window:
        // If the same interviewer adds one more clarifying sentence within 8 seconds (before candidate starts answering),
        // merge it into the just-finalized question and refresh the AI recommendation cleanly!
        if activeInterviewerTurn == nil,
           let recent = lastFinalizedInterviewerTurn,
           recent.speakerKey == resolved.key,
           timestamp.timeIntervalSince(recent.finalizedAt) <= 8.0,
           !InterviewTurnCatcher.isBackchannelOrFiller(cleanText),
           var updatedSession = conversations[index].interview,
           let qaIdx = updatedSession.qaItems.firstIndex(where: { $0.id == recent.qaItemID }) {
            let existingQ = updatedSession.qaItems[qaIdx].question
            let mergedQ = InterviewTurnCatcher.mergeTurnText(existing: existingQ, incoming: cleanText)
            if mergedQ != existingQ {
                updatedSession.qaItems[qaIdx].question = mergedQ
                updatedSession.qaItems[qaIdx].category = InterviewAssistantEngine.classifyQuestion(mergedQ)
                updatedSession.qaItems[qaIdx].sourceSpanID = segmentID
                updatedSession.qaItems[qaIdx].aiMatchedPreparedID = nil
                updatedSession.qaItems[qaIdx].aiMatchedPreparedReason = nil
                if let matchedTranslation {
                    let prevTr = updatedSession.qaItems[qaIdx].translatedQuestion ?? ""
                    updatedSession.qaItems[qaIdx].translatedQuestion = InterviewTurnCatcher.mergeTurnText(
                        existing: prevTr,
                        incoming: matchedTranslation
                    )
                }
                conversations[index].interview = updatedSession
                lastFinalizedInterviewerTurn = (recent.qaItemID, recent.speakerKey, timestamp)

                let itemID = recent.qaItemID
                let mode = defaultInterviewAnswerLengthMode()
                interviewFollowUpRegenTask?.cancel()
                interviewFollowUpRegenTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(1200))
                    guard !Task.isCancelled, let self, self.perspective == .interview else { return }
                    if self.activeInterview.autoGenerateAnswers {
                        await self.generateInterviewAnswer(for: itemID, lengthMode: mode)
                    } else {
                        _ = await self.refinePreparedAnswerMatchIfNeeded(for: itemID)
                    }
                }
            }
            return
        }

        // 3. Accumulate into the active interviewer turn until the interviewer finishes speaking completely.
        if var active = activeInterviewerTurn {
            let isSameSpeaker = active.speakerKey == resolved.key
                || (active.speakerKey == "mic" && resolved.key.hasPrefix("speaker-"))
            let withinTurnGap = timestamp.timeIntervalSince(active.lastActivityAt) <= 25.0

            if !isSameSpeaker || !withinTurnGap {
                finalizeActiveInterviewerTurn(reason: .speakerSwitch)
                active = InterviewLiveTurn(
                    speakerKey: resolved.key,
                    speakerLabel: resolved.label,
                    speakerRole: resolved.role,
                    diarizedSpeakerID: resolved.diarizedSpeakerID,
                    segments: [],
                    interimText: "",
                    startedAt: timestamp,
                    lastActivityAt: timestamp,
                    phase: .settling
                )
            }

            if let segIdx = active.segments.firstIndex(where: { $0.id == segmentID }) {
                active.segments[segIdx].text = cleanText
                if let matchedTranslation { active.segments[segIdx].translated = matchedTranslation }
                active.segments[segIdx].date = timestamp
            } else {
                active.segments.append(InterviewLiveTurnSegment(
                    id: segmentID,
                    text: cleanText,
                    translated: matchedTranslation,
                    date: timestamp
                ))
            }
            active.speakerKey = resolved.key
            active.speakerLabel = resolved.label
            active.speakerRole = resolved.role
            active.diarizedSpeakerID = resolved.diarizedSpeakerID
            active.interimText = ""
            active.lastActivityAt = timestamp
            active.phase = .settling
            activeInterviewerTurn = active
            scheduleInterviewTurnSettle(for: active)
        } else {
            let newTurn = InterviewLiveTurn(
                speakerKey: resolved.key,
                speakerLabel: resolved.label,
                speakerRole: resolved.role,
                diarizedSpeakerID: resolved.diarizedSpeakerID,
                segments: [
                    InterviewLiveTurnSegment(
                        id: segmentID,
                        text: cleanText,
                        translated: matchedTranslation,
                        date: timestamp
                    )
                ],
                interimText: "",
                startedAt: timestamp,
                lastActivityAt: timestamp,
                phase: .settling
            )
            activeInterviewerTurn = newTurn
            scheduleInterviewTurnSettle(for: newTurn)
        }
    }

    private func scheduleInterviewTurnSettle(for turn: InterviewLiveTurn, extraSafetyBuffer: Double = 0) {
        interviewTurnSettleTask?.cancel()
        let baseSeconds = activeInterview.turnSettleSeconds
        let delay = InterviewTurnCatcher.recommendedSettleDelay(for: turn.fullText, baseSeconds: baseSeconds) + extraSafetyBuffer
        let turnID = turn.id
        interviewTurnSettleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            guard !Task.isCancelled, let self, self.perspective == .interview else { return }
            guard self.activeInterviewerTurn?.id == turnID else { return }
            self.finalizeActiveInterviewerTurn(reason: .silenceTimeout)
        }
    }

    func finalizeActiveInterviewerTurn(
        reason: InterviewTurnFinalizeReason,
        lengthModeOverride: InterviewAnswerLengthMode? = nil
    ) {
        interviewTurnSettleTask?.cancel()
        interviewTurnSettleTask = nil

        guard let turn = activeInterviewerTurn else { return }
        activeInterviewerTurn = nil

        guard let convoIndex = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[convoIndex].archivedAt == nil else { return }

        let fullText = turn.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fullText.isEmpty else { return }

        if conversations[convoIndex].interview == nil {
            conversations[convoIndex].interview = InterviewSession()
        }
        guard var session = conversations[convoIndex].interview else { return }

        // Manual commit always accepts; automatic commits use calibrated multi-signal confidence (including prepared-guide resonance).
        if reason != .manualForce {
            guard InterviewTurnCatcher.isCompleteQuestionOrPrompt(
                fullText,
                speakerRole: turn.speakerRole,
                preparedAnswers: session.preparedAnswers
            ) else {
                return
            }
        }

        // Deduplicate against recent Q&A items within 25s
        let lowerCandidate = fullText.lowercased()
        if reason != .manualForce,
           session.qaItems.prefix(4).contains(where: {
               abs(turn.lastActivityAt.timeIntervalSince($0.createdAt)) <= 25.0
                   && $0.question.lowercased() == lowerCandidate
           }) {
            return
        }

        let resolvedTranslation: String? = {
            if let turnTr = turn.fullTranslation, !turnTr.isEmpty { return turnTr }
            return latestTranslationMatching(question: fullText)
        }()

        let newItem = InterviewQAItem(
            createdAt: turn.lastActivityAt,
            sourceLabel: turn.speakerLabel,
            question: fullText,
            translatedQuestion: resolvedTranslation,
            category: InterviewAssistantEngine.classifyQuestion(fullText),
            autoCaptured: reason != .manualForce,
            sourceSpanID: turn.segments.last?.id
        )
        session.qaItems.insert(newItem, at: 0)
        if session.qaItems.count > 40 {
            session.qaItems = Array(session.qaItems.prefix(40))
        }
        conversations[convoIndex].interview = session
        scheduleSave()

        lastFinalizedInterviewerTurn = (newItem.id, turn.speakerKey, turn.lastActivityAt)

        if session.autoGenerateAnswers || reason == .manualForce {
            let itemID = newItem.id
            let mode = lengthModeOverride ?? defaultInterviewAnswerLengthMode()
            Task { [weak self] in
                guard let self, self.perspective == .interview else { return }
                await self.generateInterviewAnswer(for: itemID, lengthMode: mode)
            }
        } else if !session.preparedAnswers.isEmpty {
            let itemID = newItem.id
            Task { [weak self] in
                guard let self, self.perspective == .interview else { return }
                _ = await self.refinePreparedAnswerMatchIfNeeded(for: itemID)
            }
        }
    }

    /// Stage 2 fast semantic reranker: runs a lightweight ~250-token LLM check when Stage 1 local hybrid matching
    /// is uncertain or top-2 candidates are close, upgrading the Spotlight Card with an AI-verified match + 1-line reason.
    @discardableResult
    func refinePreparedAnswerMatchIfNeeded(for itemID: UUID) async -> InterviewPreparedAnswer? {
        guard let convoIndex = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[convoIndex].archivedAt == nil,
              let session = conversations[convoIndex].interview,
              !session.pauseAnswerMatching,
              session.preparedAnswers.count >= 2,
              let item = session.qaItems.first(where: { $0.id == itemID }) else { return nil }

        if let existingID = item.aiMatchedPreparedID,
           let existing = session.preparedAnswers.first(where: { $0.id == existingID }) {
            return existing
        }

        let stage1 = InterviewPreparedAnswerMatcher.rank(
            question: item.question,
            translatedQuestion: item.translatedQuestion,
            category: item.category,
            preparedAnswers: session.preparedAnswers
        )
        guard InterviewPreparedAnswerMatcher.shouldRunLLMRerank(
            stage1Matches: stage1,
            preparedCount: session.preparedAnswers.count
        ) else {
            return stage1.first(where: { $0.score >= 12 })?.answer
        }

        let prompt = InterviewPreparedAnswerMatcher.buildRerankPrompt(
            question: item.question,
            translatedQuestion: item.translatedQuestion,
            preparedAnswers: session.preparedAnswers,
            targetLanguageName: targetLanguageName
        )

        do {
            let (raw, _) = try await runInterviewLLM(instructions: prompt.instructions, input: prompt.input)
            guard let decision = InterviewPreparedAnswerMatcher.parseRerankResponse(
                raw,
                preparedAnswers: session.preparedAnswers
            ),
            let matchedAnswer = session.preparedAnswers.first(where: { $0.id == decision.bestAnswerID }) else {
                return stage1.first(where: { $0.score >= 12 })?.answer
            }

            mutateInterview(saveImmediately: false) { s in
                if let idx = s.qaItems.firstIndex(where: { $0.id == itemID }) {
                    s.qaItems[idx].aiMatchedPreparedID = decision.bestAnswerID
                    s.qaItems[idx].aiMatchedPreparedConfidence = decision.confidencePercent
                    s.qaItems[idx].aiMatchedPreparedReason = decision.reason
                }
            }
            return matchedAnswer
        } catch {
            return stage1.first(where: { $0.score >= 12 })?.answer
        }
    }

    func generateInterviewAnswer(
        for itemID: UUID,
        lengthMode: InterviewAnswerLengthMode? = nil,
        forcedPreparedAnswer: InterviewPreparedAnswer? = nil
    ) async {
        guard let convoIndex = conversations.firstIndex(where: { $0.id == selectedID }),
              conversations[convoIndex].archivedAt == nil,
              let session = conversations[convoIndex].interview,
              let item = session.qaItems.first(where: { $0.id == itemID }) else { return }

        let token = UUID()
        interviewAnswerTokens[itemID] = token
        loadingInterviewQAIDs.insert(itemID)
        interviewError = nil
        mutateInterview { s in
            if let idx = s.qaItems.firstIndex(where: { $0.id == itemID }) {
                s.qaItems[idx].errorMessage = nil
            }
        }
        defer {
            if interviewAnswerTokens[itemID] == token {
                loadingInterviewQAIDs.remove(itemID)
            }
        }

        let mode = lengthMode ?? defaultInterviewAnswerLengthMode()
        let ranked = InterviewAssistantEngine.rankedStories(
            for: item.question,
            category: item.category,
            stories: session.storyCards
        )
        let topStories = ranked.filter { $0.score > 0 }.prefix(2).map(\.card)

        var topPrepared: [InterviewPreparedAnswer] = []
        if let forcedPreparedAnswer {
            topPrepared.append(forcedPreparedAnswer)
        } else if !session.preparedAnswers.isEmpty {
            if let aiVerified = await refinePreparedAnswerMatchIfNeeded(for: itemID) {
                topPrepared.append(aiVerified)
            }
        }
        guard interviewAnswerTokens[itemID] == token else { return }

        let rankedPrepared = InterviewPreparedAnswerMatcher.rank(
            question: item.question,
            translatedQuestion: item.translatedQuestion,
            category: item.category,
            preparedAnswers: session.preparedAnswers
        )
        for match in rankedPrepared where match.score >= 10 {
            if !topPrepared.contains(where: { $0.id == match.answer.id }) {
                topPrepared.append(match.answer)
            }
            if topPrepared.count >= 2 { break }
        }

        let recentTranscript = conversations[convoIndex].transcript
        let knowledgeContext = activeKnowledgeContext(
            for: [item.question, item.translatedQuestion ?? ""].joined(separator: " "),
            maxCharacters: 1400
        )

        let prompt = InterviewAssistantEngine.buildPrompt(
            question: item.question,
            translatedQuestion: item.translatedQuestion,
            category: item.category,
            session: session,
            matchedStories: Array(topStories),
            matchedPreparedAnswers: topPrepared,
            lengthMode: mode,
            recentTranscript: recentTranscript,
            targetLanguageName: targetLanguageName,
            knowledgeContext: knowledgeContext
        )

        let matchedTitles: [String] = topPrepared.map { prep in
            let prefix = prep.badge.isEmpty ? "내 답변" : "내 답변 \(prep.badge)"
            let shortQ = prep.question.count > 26 ? String(prep.question.prefix(26)) + "…" : prep.question
            return "\(prefix): \(shortQ)"
        } + topStories.map(\.title)

        do {
            let (rawOutput, modelLabel) = try await runInterviewLLM(
                instructions: prompt.instructions,
                input: prompt.input
            )
            guard interviewAnswerTokens[itemID] == token else { return }

            guard let parsed = InterviewAssistantEngine.parseAnswer(
                from: rawOutput,
                lengthMode: mode,
                matchedStoryTitles: matchedTitles,
                modelLabel: modelLabel
            ) else {
                mutateInterview(saveImmediately: false) { s in
                    if let idx = s.qaItems.firstIndex(where: { $0.id == itemID }) {
                        s.qaItems[idx].errorMessage = "답변 초안을 해석하지 못했습니다. ‘다시 생성’을 눌러보세요."
                    }
                }
                return
            }

            mutateInterview(saveImmediately: true) { s in
                if let idx = s.qaItems.firstIndex(where: { $0.id == itemID }) {
                    s.qaItems[idx].answer = parsed
                    s.qaItems[idx].errorMessage = nil
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard interviewAnswerTokens[itemID] == token else { return }
            mutateInterview(saveImmediately: false) { s in
                if let idx = s.qaItems.firstIndex(where: { $0.id == itemID }) {
                    s.qaItems[idx].errorMessage = "답변 생성 실패: \(error.localizedDescription)"
                }
            }
        }
    }

    private func defaultInterviewAnswerLengthMode() -> InterviewAnswerLengthMode {
        activeInterview.interviewType == .english ? .englishReply : .standard90s
    }

    private func latestTranslationMatching(question: String) -> String? {
        guard let translations = current?.translations, !translations.isEmpty else { return nil }
        let normQ = question.lowercased()
        for entry in translations.reversed().prefix(12) {
            let src = TranslationPolicy.displayText(strippingSourceTag: entry.source)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !src.isEmpty else { continue }
            if normQ.contains(src.lowercased()) || src.lowercased().contains(normQ) {
                let tr = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
                if !tr.isEmpty { return tr }
            }
        }
        return nil
    }

    /// Runs the user's preferred Coach LLM (OpenAI / Compatible Server / Managed Local GGUF / Apple AI)
    /// with graceful local fallback so interview coaching stays reliable under pressure.
    private func runInterviewLLM(
        instructions: String,
        input: String
    ) async throws -> (output: String, modelLabel: String) {
        let engine = settings.effectiveLLM(for: .coach)

        switch engine {
        case .openAI:
            let key = SecretStore.read("openai")
            if !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let output = try await LLMClient(settings: settings, key: key, engineOverride: .openAI)
                    .generate(instructions: instructions, input: input, json: true)
                return (output, "OpenAI · \(settings.cloudModel)")
            }
        case .compatible:
            let key = SecretStore.read("local")
            do {
                let output = try await LLMClient(settings: settings, key: key, engineOverride: .compatible)
                    .generate(instructions: instructions, input: input, json: true)
                let name = settings.serverModel.trimmingCharacters(in: .whitespacesAndNewlines)
                return (output, name.isEmpty ? "로컬 서버" : "로컬 서버 · \(name)")
            } catch {
                if let managed = managedModels.selected(.llm), managedModels.installed.contains(managed.id) {
                    let output = try await managedModels.generateLLM(instructions: instructions, input: input, json: true, maxTokens: 780)
                    return (output, "로컬 LLM · \(managed.name)")
                }
                throw error
            }
        case .managed:
            if let managed = managedModels.selected(.llm), managedModels.installed.contains(managed.id) {
                let output = try await managedModels.generateLLM(instructions: instructions, input: input, json: true, maxTokens: 780)
                let short = managed.name.replacingOccurrences(of: " Instruct", with: "").replacingOccurrences(of: " · Q4", with: "")
                return (output, "로컬 LLM · \(short)")
            }
        case .apple:
            if modelStatus == nil {
                let boundedPrompt = await fitApplePrompt(
                    instructions: instructions,
                    maxOutputTokens: 520,
                    initialBudget: 1100
                ) { budget in
                    AdvicePolicy.boundedHead(input, maxTokens: budget)
                }
                let session = LanguageModelSession(instructions: instructions)
                let output = try await session.respond(
                    to: boundedPrompt,
                    options: GenerationOptions(maximumResponseTokens: 520)
                ).content
                return (output, "온디바이스 · Apple AI")
            }
        }

        // Graceful fallback chain: Managed Local GGUF -> Apple AI -> Compatible server
        if let managed = managedModels.selected(.llm), managedModels.installed.contains(managed.id) {
            let output = try await managedModels.generateLLM(instructions: instructions, input: input, json: true, maxTokens: 780)
            return (output, "로컬 LLM · \(managed.name)")
        }
        if modelStatus == nil {
            let boundedPrompt = await fitApplePrompt(
                instructions: instructions,
                maxOutputTokens: 520,
                initialBudget: 1100
            ) { budget in
                AdvicePolicy.boundedHead(input, maxTokens: budget)
            }
            let session = LanguageModelSession(instructions: instructions)
            let output = try await session.respond(
                to: boundedPrompt,
                options: GenerationOptions(maximumResponseTokens: 520)
            ).content
            return (output, "온디바이스 · Apple AI")
        }
        throw CloudFailure(message: "사용 가능한 LLM이 없습니다. 엔진 설정 또는 모델 관리에서 LLM을 설정해주세요.")
    }
}
