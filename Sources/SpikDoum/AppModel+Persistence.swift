import Foundation

extension AppModel {
    func retryMediaRemoval() {
        pendingMediaRemoval = ConversationLifecycle.removeMedia(ids: pendingMediaRemoval, file: store.file)
    }

    func scheduleSave() {
        guard !suspendPersistenceAfterLoadFailure else { return }
        saveRevision += 1
        hasUnsavedChanges = true
        // Keep the existing deadline even during continuous transcription.
        if persistenceTask == nil { enqueueSave(after: .milliseconds(2500)) }
    }

    private func enqueueSave(after delay: Duration) {
        persistenceTask?.cancel()
        persistenceTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.save()
        }
    }

    func save() {
        guard !suspendPersistenceAfterLoadFailure else { return }
        persistenceTask?.cancel()
        persistenceTask = nil
        saveRevision += 1
        let revision = saveRevision
        hasUnsavedChanges = true
        store.saveAsync(conversations) { [weak self] result in
            Task { @MainActor in
                guard let self, self.saveRevision == revision else { return }
                switch result {
                case .success:
                    self.hasUnsavedChanges = false
                    self.saveError = nil
                    self.retryDelay = 2
                case .failure(let error):
                    self.saveError = "기록 저장 실패: \(error.localizedDescription)"
                    self.enqueueSave(after: .seconds(self.retryDelay))
                    self.retryDelay = min(60, self.retryDelay * 2)
                }
            }
        }
    }

    func saveSynchronously() {
        guard !suspendPersistenceAfterLoadFailure else { return }
        saveRevision += 1
        persistenceTask?.cancel()
        persistenceTask = nil
        do {
            try store.saveSync(conversations)
            hasUnsavedChanges = false
            saveError = nil
        } catch {
            hasUnsavedChanges = true
            saveError = "기록 저장 실패: \(error.localizedDescription)"
        }
    }
}
