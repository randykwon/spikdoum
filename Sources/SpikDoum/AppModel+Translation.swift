import Foundation
import Translation

extension AppModel {
    var translationSilenceFlushSeconds: TimeInterval {
        if perspective == .interview { return 1.0 }
        return simpleFastMode ? 1.5 : 2.0
    }
    var translationMaxWaitSeconds: TimeInterval {
        if perspective == .interview { return 3.2 }
        return simpleFastMode ? 4.5 : 6.0
    }

    func scheduleTranslation(immediate: Bool = false) {
        if immediate {
            translationDebounce?.cancel()
            translationDebounce = nil
            translateLatest(automatic: true)
            return
        }
        // Coalesce rapid STT updates briefly without postponing translation during continuous speech.
        guard translationDebounce == nil else { return }
        let delayMS = (simpleFastMode || perspective == .interview) ? 80 : 150
        translationDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMS))
            guard !Task.isCancelled, let self else { return }
            self.translationDebounce = nil
            self.translateLatest(automatic: true)
        }
    }
    func translateLatest(automatic: Bool = false) {
        if !automatic {
            translationRetryCount = 0
            translationRetryAfter = .distantPast
            missingTranslationPair = nil
        }
        if Date() < translationRetryAfter { return }
        if translationRetryCount >= 3 {
            // Cooldown elapsed: reset retry count so automatic translation resumes instead of staying dead permanently.
            translationRetryCount = 0
        }
        guard !translating, let item = current, item.archivedAt == nil else { return }
        let flush = !automatic || !listening || TranslationPolicy.shouldFlush(
            now: Date(),
            lastChange: lastTranscriptChange,
            batchStarted: translationBatchStartedAt,
            silenceSeconds: translationSilenceFlushSeconds,
            maxWaitSeconds: translationMaxWaitSeconds
        )
        let work = TranslationPolicy.plan(
            transcript: stableCloudTranscript ?? item.transcript,
            entries: item.translations ?? [],
            flush: flush,
            targetLanguage: targetLanguage,
            minSentences: 1,
            maxSentences: 1
        )
        if let index = conversations.firstIndex(where: { $0.id == item.id }),
           conversations[index].translations?.count != work.retained.count {
            conversations[index].translations = work.retained
            scheduleSave()
        }
        if work.waitingForSentences {
            if translationBatchStartedAt == nil { translationBatchStartedAt = Date() }
            let waitingStatus = simpleFastMode ? "심플 패스트 · 한 문장 모으는 중" : "한 문장 모으는 중…"
            if translationStatus != waitingStatus { translationStatus = waitingStatus }
            scheduleTranslation()
            return
        }
        let source = work.source
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            translationBatchStartedAt = nil
            return
        }
        let cleanedSource = TranslationPolicy.preparedForTranslation(source)
        let targetSpec = targetLanguageSpec
        let mic = TranslationPolicy.sourceTag(of: source) == "마이크"
        let detection = LanguageCatalog.detectLanguageDetailed(for: cleanedSource, preferredCodes: autoLanguagePrefs.preferredCodes)
        let detectedSpec = TranslationPolicy.spokenLanguage(
            cleanedSource, detection: detection, fixed: sourceLanguageSpec,
            fallback: detectedSTTLanguage, micUsesTarget: mic && micLanguageMode == .autoOrTarget,
            target: targetSpec
        )
        let partner = sourceLanguageSpec ?? recentDetectedLanguages.first { $0.translationCode != targetSpec.translationCode } ?? detectedSTTLanguage
        let effectiveTarget = mic && detectedSpec?.translationCode == targetSpec.translationCode ? (partner ?? targetSpec) : targetSpec
        let sourceCode = detectedSpec?.translationCode ?? "en"
        let targetCode = effectiveTarget.translationCode
        if settings.translation == .apple, sourceCode != targetCode {
            requestLowLatencyModelIfNeeded(sourceCode: sourceCode, targetCode: targetCode)
        }
        missingTranslationPair = nil
        let token = UUID()
        translationToken = token
        translating = true
        translationSourceStart = work.start
        translationSource = source
        translationStatus = simpleFastMode ? "심플 패스트 · \(targetLanguageName) 번역 중" : "새 문장 \(targetLanguageName) 번역 중"
        liveTranslation = ""
        translationError = nil
        translationTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.translationToken == token {
                    self.translationWatchdog?.cancel()
                    self.translating = false
                    if self.translationError == nil {
                        let hasMorePending: Bool = {
                            guard let current = self.current, current.archivedAt == nil else { return false }
                            let nextFlush = !self.listening || TranslationPolicy.shouldFlush(
                                now: Date(),
                                lastChange: self.lastTranscriptChange,
                                batchStarted: self.translationBatchStartedAt,
                                silenceSeconds: self.translationSilenceFlushSeconds,
                                maxWaitSeconds: self.translationMaxWaitSeconds
                            )
                            let next = TranslationPolicy.plan(
                                transcript: self.stableCloudTranscript ?? current.transcript,
                                entries: current.translations ?? [],
                                flush: nextFlush,
                                targetLanguage: self.targetLanguage,
                                minSentences: 1,
                                maxSentences: 1
                            )
                            return !next.waitingForSentences && !next.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        }()
                        self.scheduleTranslation(immediate: hasMorePending)
                    }
                }
            }
            do {
                let started = Date()
                let translated: String
                let detectedSourceCode = detectedSpec?.code
                let effectiveTargetCode = effectiveTarget.code
                var usedLocalFallback = false
                if cleanedSource.isEmpty {
                    translated = "…"
                } else if detectedSpec?.translationCode == targetCode {
                    translated = cleanedSource
                } else {
                    let sourceShort = detectedSpec?.shortCode ?? LanguageCatalog.whisperLanguageParameter(for: self.language)
                    if self.settings.translation == .managed {
                        let clock = ContinuousClock()
                        var nextPreview = clock.now
                        translated = try await self.managedModels.translate(
                            cleanedSource,
                            source: sourceShort,
                            target: effectiveTarget.shortCode,
                            targetName: effectiveTarget.englishName,
                            onDelta: { [weak self] partial in
                                guard let self, self.translationToken == token else { return }
                                let now = clock.now
                                guard now >= nextPreview else { return }
                                nextPreview = now.advanced(by: .milliseconds(100))
                                self.liveTranslation = partial
                            }
                        )
                    } else if self.settings.translation == .local {
                        translated = try await LocalTranslator(settings: self.settings.localTranslation, key: SecretStore.read("translation-local")).translate(cleanedSource, source: sourceShort, target: effectiveTarget.shortCode)
                    } else if self.settings.translation == .azure {
                        translated = try await AzureTranslator(key: SecretStore.read("azure"), region: self.settings.azureRegion).translate(cleanedSource, target: effectiveTarget.azureCode)
                    } else {
                        do {
                            translated = try await self.appleTranslator.translate(cleanedSource, sourceCode: sourceCode, targetCode: targetCode)
                        } catch {
                            guard case TranslationError.notInstalled = error else { throw error }
                            try Task.checkCancellation()
                            guard self.translationToken == token else { return }
                            guard self.managedModels.installed.contains(self.managedModels.selectedTranslation) else {
                                throw error
                            }
                            usedLocalFallback = true
                            self.translationStatus = "Apple 언어 모델 미설치 · 로컬 모델로 번역 중"
                            self.startTranslationWatchdog(token: token, timeout: 120)
                            translated = try await self.managedModels.translate(
                                cleanedSource, source: sourceShort, target: effectiveTarget.shortCode,
                                targetName: effectiveTarget.englishName
                            )
                        }
                        guard self.translationToken == token, !Task.isCancelled else { return }
                    }
                }
                guard !Task.isCancelled, self.translationToken == token,
                      let index = self.conversations.firstIndex(where: { $0.id == item.id }) else { return }
                guard !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CloudFailure(message: "번역 결과가 비어 있습니다.") }
                self.liveTranslation = translated
                guard TranslationPolicy.isCurrent(work, transcript: self.conversations[index].transcript) else {
                    self.translationPreview = TranslationEntry(source: source, translated: self.liveTranslation, sourceLanguageCode: detectedSourceCode, targetLanguage: effectiveTargetCode)
                    self.translationStatus = "원문 수정 반영 중 · 아래 번역은 표시된 원문 기준"
                    self.liveTranslation = ""
                    self.translationSource = ""
                    return
                }
                self.translationLatency = Int(Date().timeIntervalSince(started) * 1000)
                let entry = TranslationEntry(source: source, translated: self.liveTranslation, sourceLanguageCode: detectedSourceCode, targetLanguage: effectiveTargetCode, sourceStart: work.start, sourceEnd: work.end)
                if self.conversations[index].translations == nil { self.conversations[index].translations = [] }
                self.conversations[index].translations?.append(entry)
                if self.conversations[index].presentation != nil {
                    self.backfillQuestionNoteTranslation(entry, at: index)
                    self.syncPresentationCueCardCoverage(at: index)
                }
                if self.conversations[index].screenCaptures != nil {
                    self.backfillLearningCaptureTranslation(entry, at: index)
                }
                self.translationPreview = nil
                self.translationBatchStartedAt = nil
                self.translationRetryCount = 0
                self.translationRetryAfter = .distantPast
                self.translationStatus = usedLocalFallback ? "로컬 모델로 번역 완료" : "번역 완료"
                UserDefaults.standard.set("completed", forKey: "translationDiagnostic")
                self.liveTranslation = ""
                self.translationSource = ""
                self.scheduleSave()
            } catch {
                guard self.translationToken == token else { return }
                let errStatus = "번역 오류 · 언어 모델과 연결 설정을 확인하세요"
                if self.translationStatus != errStatus { self.translationStatus = errStatus }
                self.translationSource = ""
                UserDefaults.standard.set("\(self.language): \(error)", forKey: "translationDiagnostic")
                if case TranslationError.notInstalled = error {
                    self.missingTranslationPair = (sourceCode, targetCode)
                    self.translationError = "\(sourceCode.uppercased()) → \(targetCode.uppercased()) 언어 모델이 필요합니다."
                    self.retryTranslation()
                } else {
                    self.translationError = "번역 실패: \(error.localizedDescription)"
                    self.retryTranslation()
                }
            }
        }
        let timeout = settings.translation == .managed ? 120 : settings.translation == .local ? min(120, max(5, settings.localTranslation.timeout)) + 3 : 20
        startTranslationWatchdog(token: token, timeout: timeout)
    }

    private func startTranslationWatchdog(token: UUID, timeout: TimeInterval) {
        translationWatchdog?.cancel()
        translationWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self, self.translationToken == token, self.translating else { return }
            self.translationToken = UUID()
            self.translationTask?.cancel()
            self.translating = false
            self.liveTranslation = ""
            self.translationSource = ""
            self.translationError = "번역 응답 시간이 초과되었습니다."
            self.retryTranslation()
        }
    }
    func retryTranslation() {
        appleTranslator.reset()
        translationRetryCount += 1
        let delay: Double
        if translationRetryCount >= 3 {
            translationStatus = "일시적 번역 오류 · 30초 후 자동 재시도 (또는 수동 재시도)"
            delay = 30
        } else {
            translationStatus = "일시적 번역 오류 · 자동 재시도 대기"
            delay = Double(translationRetryCount * 2)
        }
        translationRetryAfter = Date().addingTimeInterval(delay)
        translationDebounce?.cancel()
        translationDebounce = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self.translationDebounce = nil
            self.translateLatest(automatic: true)
        }
    }
    func translateTextWithConfiguredEngine(_ text: String, sourceHint: SupportedLanguage? = nil, into targetSpec: SupportedLanguage) async throws -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        let detected = sourceHint ?? LanguageCatalog.detectLanguage(for: cleaned)
        if let detected, detected.translationCode == targetSpec.translationCode {
            return cleaned
        }
        let sourceShort = detected?.shortCode ?? "auto"
        switch settings.translation {
        case .managed:
            return try await managedModels.translate(cleaned, source: sourceShort, target: targetSpec.shortCode, targetName: targetSpec.englishName)
        case .local:
            return try await LocalTranslator(settings: settings.localTranslation, key: SecretStore.read("translation-local")).translate(cleaned, source: sourceShort, target: targetSpec.shortCode)
        case .azure:
            return try await AzureTranslator(key: SecretStore.read("azure"), region: settings.azureRegion).translate(cleaned, target: targetSpec.azureCode)
        case .apple:
            let sourceCode = detected?.translationCode ?? "en"
            return try await appleTranslator.translate(cleaned, sourceCode: sourceCode, targetCode: targetSpec.translationCode)
        }
    }

    func warmUpTranslationEngine() {
        guard settings.translation == .apple else { return }
        // Auto detection has no known source language until an utterance arrives.
        guard let sourceCode = sourceLanguageSpec?.translationCode else { return }
        let targetCode = targetLanguageSpec.translationCode
        guard sourceCode != targetCode else { return }
        requestLowLatencyModelIfNeeded(sourceCode: sourceCode, targetCode: targetCode)
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.appleTranslator.translate("OK", sourceCode: sourceCode, targetCode: targetCode)
        }
    }
    func requestLowLatencyModelIfNeeded(sourceCode: String, targetCode: String) {
        guard settings.translation == .apple, sourceCode != targetCode else { return }
        let preferredCodes = autoLanguagePrefs.preferredCodes.compactMap { LanguageCatalog.language(for: $0)?.translationCode }
        guard TranslationLanguageDownloadPolicy.allowsAutomaticRequest(
            sourceCode: sourceCode,
            targetCode: targetCode,
            fixedSourceCode: sourceLanguageSpec?.translationCode,
            preferredSourceCodes: preferredCodes,
            userTargetCode: targetLanguageSpec.translationCode
        ) else { return }
        let key = "\(sourceCode)->\(targetCode)"
        guard requestedLowLatencyPairs.insert(key).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            let source = Locale.Language(identifier: sourceCode)
            let target = Locale.Language(identifier: targetCode)
            let availability: LanguageAvailability
            if #available(macOS 26.4, *) {
                availability = LanguageAvailability(preferredStrategy: .lowLatency)
            } else {
                availability = LanguageAvailability()
            }
            guard await availability.status(from: source, to: target) == .supported else { return }
            guard self.settings.translation == .apple,
                  TranslationLanguageDownloadPolicy.allowsAutomaticRequest(
                    sourceCode: sourceCode,
                    targetCode: targetCode,
                    fixedSourceCode: self.sourceLanguageSpec?.translationCode,
                    preferredSourceCodes: self.autoLanguagePrefs.preferredCodes.compactMap { LanguageCatalog.language(for: $0)?.translationCode },
                    userTargetCode: self.targetLanguageSpec.translationCode
                  ) else { return }
            if #available(macOS 26.4, *) {
                self.translationConfiguration = TranslationSession.Configuration(
                    source: source, target: target, preferredStrategy: .lowLatency)
            } else {
                self.translationConfiguration = TranslationSession.Configuration(source: source, target: target)
            }
            self.translationStatus = "저지연 번역 언어 설치 요청 중"
        }
    }
    func prepareTranslationLanguages() {
        let preferred = autoLanguagePrefs.preferredCodes.compactMap { LanguageCatalog.language(for: $0)?.translationCode }
        guard let sourceCode = missingTranslationPair?.source
            ?? sourceLanguageSpec?.translationCode
            ?? detectedSTTLanguage?.translationCode
            ?? (preferred.count == 1 ? preferred.first : nil) else {
            translationError = "원문 언어를 선택하거나 음성 인식 후 필요한 언어쌍을 준비하세요."
            return
        }
        let targetCode = missingTranslationPair?.target ?? targetLanguageSpec.translationCode
        guard sourceCode != targetCode, !preparingTranslation else { return }
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)
        if #available(macOS 26.4, *) {
            // This button explicitly downloads the traditional model. The high-fidelity
            // model can already be installed while low-latency remains only supported.
            translationConfiguration = TranslationSession.Configuration(source: source, target: target, preferredStrategy: .lowLatency)
        } else {
            translationConfiguration = TranslationSession.Configuration(source: source, target: target)
        }
    }
    func prepareTranslation(using session: TranslationSession) async {
        preparingTranslation = true
        defer { preparingTranslation = false }
        do {
            try await session.prepareTranslation()
            let source = session.sourceLanguage
            let target = session.targetLanguage
            if let source, let target {
                let availability: LanguageAvailability
                if #available(macOS 26.4, *) {
                    availability = LanguageAvailability(preferredStrategy: .lowLatency)
                } else {
                    availability = LanguageAvailability()
                }
                if await availability.status(from: source, to: target) == .installed {
                    translationStatus = "저지연 번역 언어 준비 완료"
                    translationError = nil
                    appleTranslator.reset()
                    missingTranslationPair = nil
                    translationRetryAfter = .distantPast
                    preparingTranslation = false
                    translateLatest(automatic: true)
                } else {
                    translationStatus = "저지연 번역 언어 다운로드 대기 중"
                }
            }
        } catch {
            translationError = "번역 언어 준비 실패: \(error.localizedDescription). ‘번역 언어 준비’를 눌러 다시 시도하세요."
        }
    }
}

enum TranslationLanguageDownloadPolicy {
    static func allowsAutomaticRequest(
        sourceCode: String,
        targetCode: String,
        fixedSourceCode: String?,
        preferredSourceCodes: [String],
        userTargetCode: String
    ) -> Bool {
        guard sourceCode != targetCode else { return false }
        let selectedSources = fixedSourceCode.map { [$0] } ?? preferredSourceCodes
        // A configured source can translate into the user's target, and the microphone
        // can reverse that direction. Never request a pair for an unrelated detection.
        guard !selectedSources.isEmpty else { return true }
        let selected = Set(selectedSources)
        return (targetCode == userTargetCode && selected.contains(sourceCode))
            || (sourceCode == userTargetCode && selected.contains(targetCode))
    }
}
