import SwiftUI

struct PPTQuickReloadButton: View {
    let model: AppModel
    @ObservedObject var sync: PPTSlideSyncMonitor
    let editingCard: Bool
    @State private var confirming = false
    @State private var completed = false

    var body: some View {
        let session = model.activePresentation
        let name = session.linkedDeckName ?? "열린 발표 자료"
        let local = session.linkedDeckPath.map { $0.hasPrefix("/") && $0.lowercased().hasSuffix(".pptx") } ?? false
        let source = local ? "저장된 PPTX 파일" : "현재 열린 발표 자료"
        Button {
            if model.canAutoReplacePresentationNotes(for: session) { reload() }
            else { confirming = true }
        } label: {
            HStack(spacing: 4) {
                if sync.isImportingNotes {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: completed ? "checkmark.circle.fill" : "arrow.clockwise")
                        .foregroundStyle(completed ? Color.green : Color.indigo)
                }
                Text(completed ? "최신 PPT 확인" : "PPT 새로고침")
                if session.linkedDeckName != nil {
                    Text(name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 115)
                }
            }
        }
        .controlSize(.small)
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .disabled(editingCard || sync.isImportingNotes || sync.isExportingNotes || model.compressingCueCards || model.current?.archivedAt != nil)
        .help(editingCard ? "큐카드 편집을 먼저 마쳐 주세요." : "\(source)에서 대본과 슬라이드 내용을 다시 가져옵니다 (⇧⌘R)\n\(session.linkedDeckPath ?? name)")
        .alert("수정한 대본을 교체할까요?", isPresented: $confirming) {
            Button("취소", role: .cancel) {}
            Button("새로 가져오기", role: .destructive) { reload() }
        } message: {
            Text("앱에서 편집한 큐카드가 \(source) ‘\(name)’의 내용으로 바뀝니다.")
        }
    }

    private func reload() {
        let target = model.selectedID
        Task {
            completed = false
            await model.syncLinkedPPTNotes(quickReload: true)
            guard model.selectedID == target, model.presentationError == nil else { return }
            completed = true
            try? await Task.sleep(for: .seconds(2))
            completed = false
        }
    }
}
