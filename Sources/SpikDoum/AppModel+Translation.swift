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
            unavailableAppleTranslationPairs.removeAll()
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
        let preflightApplePair: String? = {
            guard settings.translation == .apple, !cleanedSource.isEmpty else { return nil }
            let targetSpec = targetLanguageSpec
            let isMicTurn = TranslationPolicy.sourceTag(of: source) == "마이크"
            let sentenceDetection = LanguageCatalog.detectLanguageDetailed(for: cleanedSource, preferredCodes: autoLanguagePrefs.preferredCodes)
            let detectedSpec: SupportedLanguage?
            if isMicTurn {
                detectedSpec = sentenceDetection?.language ?? (micLanguageMode == .autoOrTarget ? targetSpec : sourceLanguageSpec)
            } else if language == LanguageCatalog.autoCode {
                detectedSpec = sentenceDetection?.language ?? detectedSTTLanguage
            } else if let strong = sentenceDetection, strong.confidence >= 0.85, strong.language.shortCode != sourceLanguageSpec?.shortCode {
                detectedSpec = strong.language
            } else {
                detectedSpec = sourceLanguageSpec
            }
            let recentForeignPartner = recentDetectedLanguages.first { $0.translationCode != targetSpec.translationCode }
            let partnerSpec = sourceLanguageSpec ?? recentForeignPartner ?? detectedSTTLanguage
            let effectiveTarget: SupportedLanguage
            if isMicTurn,
               let detectedSpec,
               detectedSpec.translationCode == targetSpec.translationCode,
               let partnerSpec,
               partnerSpec.translationCode != targetSpec.translationCode {
                effectiveTarget = partnerSpec
            } else {
                effectiveTarget = targetSpec
            }
            if let detectedSpec, detectedSpec.translationCode == effectiveTarget.translationCode {
                return nil
            }
            let sourceCode = detectedSpec?.translationCode ?? "en"
            return "\(sourceCode)->\(effectiveTarget.translationCode)"
        }()
        // Prevent continuous UI redraw strobing when an Apple on-device language pack is not installed.
        if automatic, let pair = preflightApplePair, unavailableAppleTranslationPairs.contains(pair) {
            return
        }
        let token = UUID()
        translationToken = token
        translating = true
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
                let targetSpec = self.targetLanguageSpec
                let isMicTurn = TranslationPolicy.sourceTag(of: source) == "마이크"
                let translated: String
                let detectedSourceCode: String?
                let effectiveTargetCode: String
                if cleanedSource.isEmpty {
                    translated = "…"
                    detectedSourceCode = nil
                    effectiveTargetCode = targetSpec.code
                } else {
                    let preferredCodes = self.autoLanguagePrefs.preferredCodes
                    let sentenceDetection = LanguageCatalog.detectLanguageDetailed(for: cleanedSource, preferredCodes: preferredCodes)
                    let detectedSpec: SupportedLanguage?
                    if isMicTurn {
                        detectedSpec = sentenceDetection?.language ?? (self.micLanguageMode == .autoOrTarget ? targetSpec : self.sourceLanguageSpec)
                    } else if self.language == LanguageCatalog.autoCode {
                        detectedSpec = sentenceDetection?.language ?? self.detectedSTTLanguage
                    } else if let strong = sentenceDetection, strong.confidence >= 0.85, strong.language.shortCode != self.sourceLanguageSpec?.shortCode {
                        // Even in fixed-language mode, respect unmistakable script switches (e.g. Japanese/Korean spoken in an English call).
                        detectedSpec = strong.language
                    } else {
                        detectedSpec = self.sourceLanguageSpec
                    }
                    // Two-way mic translation: if the user speaks in their own target language (e.g. Korean)
                    // while listening to a foreign-language meeting (e.g. Japanese/English), translate the user's
                    // microphone turn into the most recently heard foreign partner language.
                    let recentForeignPartner = self.recentDetectedLanguages.first { $0.translationCode != targetSpec.translationCode }
                    let partnerSpec = self.sourceLanguageSpec ?? recentForeignPartner ?? self.detectedSTTLanguage
                    let effectiveTarget: SupportedLanguage
                    if isMicTurn,
                       let detectedSpec,
                       detectedSpec.translationCode == targetSpec.translationCode,
                       let partnerSpec,
                       partnerSpec.translationCode != targetSpec.translationCode {
                        effectiveTarget = partnerSpec
                    } else {
                        effectiveTarget = targetSpec
                    }
                    detectedSourceCode = detectedSpec?.code
                    effectiveTargetCode = effectiveTarget.code
                    let sourceShort = detectedSpec?.shortCode ?? LanguageCatalog.whisperLanguageParameter(for: self.language)
                    if self.settings.translation == .managed {
                        translated = try await self.managedModels.translate(
                            cleanedSource,
                            source: sourceShort,
                            target: effectiveTarget.shortCode,
                            targetName: effectiveTarget.englishName,
                            onDelta: { [weak self] partial in
                                guard let self, self.translationToken == token else { return }
                                self.liveTranslation = partial
                            }
                        )
                    } else if self.settings.translation == .local {
                        translated = try await LocalTranslator(settings: self.settings.localTranslation, key: SecretStore.read("translation-local")).translate(cleanedSource, source: sourceShort, target: effectiveTarget.shortCode)
                    } else if self.settings.translation == .azure {
                        translated = try await AzureTranslator(key: SecretStore.read("azure"), region: self.settings.azureRegion).translate(cleanedSource, target: effectiveTarget.azureCode)
                    } else if let detectedSpec, detectedSpec.translationCode == effectiveTarget.translationCode {
                        translated = cleanedSource
                    } else {
                        let sourceCode = detectedSpec?.translationCode ?? "en"
                        let targetCode = effectiveTarget.translationCode
                        translated = try await self.translateWithApple(cleanedSource, sourceCode: sourceCode, targetCode: targetCode)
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
                self.translationStatus = "번역 완료"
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
                    if let pair = preflightApplePair {
                        self.unavailableAppleTranslationPairs.insert(pair)
                    }
                    let msg = "기기 내 번역 언어가 준비되지 않았습니다. ‘번역 언어 준비’를 누르거나 엔진 설정에서 Azure 번역을 선택해주세요."
                    if self.translationError != msg { self.translationError = msg }
                } else {
                    self.translationError = "번역 실패: \(error.localizedDescription)"
                    self.retryTranslation()
                }
            }
        }
        translationWatchdog?.cancel()
        let timeout = settings.translation == .managed ? 120 : settings.translation == .local ? min(120, max(5, settings.localTranslation.timeout)) + 3 : 20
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
        nativeTranslationSessions.removeAll()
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
            return try await translateWithApple(cleaned, sourceCode: sourceCode, targetCode: targetSpec.translationCode)
        }
    }

    private func translateWithApple(_ text: String, sourceCode: String, targetCode: String) async throws -> String {
        let sourceLang = Locale.Language(identifier: sourceCode)
        let targetLang = Locale.Language(identifier: targetCode)
        if #available(macOS 26.4, *) {
            // Prefer lowLatency (lightweight on-device NMT) so live translation stays fast and
            // does not fail with ModelManagerError Code=1013 under CriticalMemoryPressure.
            let fastKey = "\(sourceCode)->\(targetCode):low"
            let fastSession: TranslationSession
            if let existing = nativeTranslationSessions[fastKey] {
                fastSession = existing
            } else {
                fastSession = TranslationSession(installedSource: sourceLang, target: targetLang, preferredStrategy: .lowLatency)
                nativeTranslationSessions[fastKey] = fastSession
            }
            do {
                return try await fastSession.translate(text).targetText
            } catch {
                nativeTranslationSessions.removeValue(forKey: fastKey)
                let fallbackKey = "\(sourceCode)->\(targetCode):default"
                let fallbackSession: TranslationSession
                if let existing = nativeTranslationSessions[fallbackKey] {
                    fallbackSession = existing
                } else {
                    fallbackSession = TranslationSession(installedSource: sourceLang, target: targetLang)
                    nativeTranslationSessions[fallbackKey] = fallbackSession
                }
                return try await fallbackSession.translate(text).targetText
            }
        } else {
            let cacheKey = "\(sourceCode)->\(targetCode)"
            let session: TranslationSession
            if let existing = nativeTranslationSessions[cacheKey] {
                session = existing
            } else {
                session = TranslationSession(installedSource: sourceLang, target: targetLang)
                nativeTranslationSessions[cacheKey] = session
            }
            return try await session.translate(text).targetText
        }
    }
    func warmUpTranslationEngine() {
        guard settings.translation == .apple else { return }
        let sourceCode = sourceLanguageSpec?.translationCode ?? detectedSTTLanguage?.translationCode ?? "en"
        let targetCode = targetLanguageSpec.translationCode
        guard sourceCode != targetCode else { return }
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.translateWithApple("OK", sourceCode: sourceCode, targetCode: targetCode)
        }
    }
    func prepareTranslationLanguages() {
        let sourceCode = sourceLanguageSpec?.translationCode ?? detectedSTTLanguage?.translationCode ?? "en"
        let targetCode = targetLanguageSpec.translationCode
        guard sourceCode != targetCode, !preparingTranslation else { return }
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)
        if translationConfiguration?.source == source && translationConfiguration?.target == target {
            translationConfiguration?.invalidate()
        } else {
            if #available(macOS 26.4, *) {
                translationConfiguration = TranslationSession.Configuration(source: source, target: target, preferredStrategy: .lowLatency)
            } else {
                translationConfiguration = TranslationSession.Configuration(source: source, target: target)
            }
        }
    }
    func prepareTranslation(using session: TranslationSession) async {
        preparingTranslation = true
        defer { preparingTranslation = false }
        do {
            try await session.prepareTranslation()
            translationError = nil
            nativeTranslationSessions.removeAll()
            unavailableAppleTranslationPairs.removeAll()
            translateLatest()
        } catch {
            translationError = "번역 언어 준비 실패: \(error.localizedDescription). ‘번역 언어 준비’를 눌러 다시 시도하세요."
        }
    }
}
