import SwiftUI
import AppKit

/// Inline tray displaying Local LLM alternative phrasings for a single cue-card script line.
struct CueCardPhraseSuggestionTrayView: View {
    let targetKey: String
    let isLoading: Bool
    let result: CueCardPhraseSuggestionResult?
    var errorMessage: String? = nil
    let isExportingPPT: Bool
    let onApply: (String, Bool) -> Void
    let onRegenerate: () -> Void
    let onClose: () -> Void

    @State private var copiedID: UUID? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption2.bold())
                    .foregroundStyle(.indigo)
                Text("추천문구")
                    .font(.caption2.bold())
                    .foregroundStyle(.indigo)
                if let modelLabel = result?.modelLabel, !modelLabel.isEmpty {
                    Text("· \(modelLabel)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                    Text("로컬 LLM으로 더 자연스러운 표현 생성 중…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if !isLoading {
                    Button {
                        onRegenerate()
                    } label: {
                        Label("다시 추천", systemImage: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.indigo)
                }
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("추천문구 닫기")
            }

            if let errorMessage, !errorMessage.isEmpty, !isLoading {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .padding(.top, 1)
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }

            if let suggestions = result?.suggestions, !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(suggestions) { item in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(item.styleLabel)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                                        .background(Color.indigo.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.indigo)
                                    if !item.nuance.isEmpty {
                                        Text(item.nuance)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Text(item.phrase)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            VStack(alignment: .trailing, spacing: 4) {
                                HStack(spacing: 4) {
                                    Button {
                                        onApply(item.phrase, false)
                                    } label: {
                                        Label("적용", systemImage: "checkmark")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .controlSize(.mini)
                                    .buttonStyle(.borderedProminent)
                                    .tint(.indigo)
                                    .help("이 추천문구로 현재 줄을 즉시 교체합니다")

                                    Button {
                                        onApply(item.phrase, true)
                                    } label: {
                                        Image(systemName: "arrow.up.doc.on.clipboard")
                                            .font(.system(size: 10.5))
                                    }
                                    .controlSize(.mini)
                                    .buttonStyle(.bordered)
                                    .tint(.orange)
                                    .disabled(isExportingPPT)
                                    .help("이 추천문구로 교체하고 PowerPoint 발표자 노트에 즉시 반영합니다")

                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(item.phrase, forType: .string)
                                        copiedID = item.id
                                        Task {
                                            try? await Task.sleep(for: .seconds(1.2))
                                            if copiedID == item.id { copiedID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedID == item.id ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 10))
                                            .foregroundStyle(copiedID == item.id ? .green : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("추천문구 복사")
                                }
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.indigo.opacity(0.18), lineWidth: 0.8)
                        )
                    }
                }
            }
        }
        .padding(9)
        .background(Color.indigo.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.indigo.opacity(0.24), lineWidth: 0.9)
        )
    }
}

/// Line-by-line inline Quick Editor for a single presentation cue card, supporting independent per-line apply,
/// per-line PowerPoint write-back, Local LLM alternative phrasing suggestions, reordering, and raw text mode.
struct CueCardQuickLineEditorView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pptSync: PPTSlideSyncMonitor
    let card: PresentationCueCard
    let cardFontSize: Double
    let onClose: () -> Void

    @State private var editMode: QuickEditMode = .lineByLine
    @State private var lines: [CueCardEditableLine] = []
    @State private var rawDraftText: String = ""
    @State private var hasStructuralChanges = false
    @State private var recentlyAppliedLineID: UUID? = nil

    enum QuickEditMode: String, CaseIterable, Identifiable {
        case lineByLine
        case rawText

        var id: String { rawValue }
        var label: String {
            switch self {
            case .lineByLine: return "라인별 수정"
            case .rawText: return "전체 텍스트"
            }
        }
    }

    private var dirtyLineCount: Int {
        lines.filter(\.isDirty).count
    }

    private var hasAnyUnsavedChanges: Bool {
        dirtyLineCount > 0 || hasStructuralChanges
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header bar: Slide badge, dirty indicator, and Line-by-Line vs Raw toggle
            HStack(spacing: 8) {
                Label("슬라이드 #\(card.index + 1) 빠른 수정", systemImage: "square.and.pencil")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)

                if editMode == .lineByLine {
                    if dirtyLineCount > 0 {
                        Text("수정됨 \(dirtyLineCount)줄")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    } else if hasStructuralChanges {
                        Text("순서/줄 변경됨")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    } else {
                        Text("각 줄에서 바로 고치고 ‘반영’ 또는 ‘추천문구’를 누르세요")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Label(model.localCuePhraseModelBadge, systemImage: "cpu")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.indigo.opacity(0.09), in: Capsule())
                        .foregroundStyle(.indigo)
                        .lineLimit(1)
                        .help("추천문구 생성에 사용되는 로컬 LLM 엔진")
                } else {
                    Text("한 줄당 한 항목 · `> `로 무대 팁 작성 (슬라이드 화면 키워드 자동 유지)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Picker("편집 방식", selection: $editMode) {
                    ForEach(QuickEditMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .frame(width: 158)
                .onChange(of: editMode) { _, nextMode in
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    if nextMode == .rawText {
                        rawDraftText = lines.compactMap(\.markdownLine).joined(separator: "\n")
                    } else {
                        let tempCard = PresentationNotesParser.parse("# \(card.title)\n" + rawDraftText).first
                        lines = tempCard.map { PresentationNotesParser.editableLines(for: $0) } ?? lines
                    }
                }
            }

            if editMode == .lineByLine {
                lineByLineBody
            } else {
                TextEditor(text: $rawDraftText)
                    .font(.system(size: max(13, min(18, cardFontSize - 2)), design: .default))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(10)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(1)
                    .background(Color.orange.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
                    )
            }

            // Bottom Action Bar
            HStack(spacing: 8) {
                if editMode == .lineByLine {
                    Button {
                        lines.append(CueCardEditableLine(kind: .script, text: "", savedKind: .script, savedText: "", isNewLine: true))
                        hasStructuralChanges = true
                    } label: {
                        Label("대본 추가", systemImage: "plus.circle")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)

                    Button {
                        lines.append(CueCardEditableLine(kind: .stageNote, text: "", savedKind: .stageNote, savedText: "", isNewLine: true))
                        hasStructuralChanges = true
                    } label: {
                        Label("무대 팁", systemImage: "text.quote")
                            .font(.caption2.weight(.semibold))
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(.teal)
                }

                Toggle("PPT 자동 반영", isOn: $pptSync.autoPushNotesToPPT)
                    .toggleStyle(.checkbox)
                    .font(.caption2.weight(.medium))
                    .help("켜두면 줄별 ‘반영’ 또는 ‘전체 반영’ 시 열려 있는 PowerPoint 발표자 노트에 자동 반영됩니다")

                if let pushSummary = pptSync.lastNotesPushSummary, !pushSummary.isEmpty {
                    Text(pushSummary)
                        .font(.caption2)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button("닫기") {
                    onClose()
                }
                .controlSize(.small)
                .keyboardShortcut(.escape, modifiers: [])

                Button("전체 반영") {
                    commitAllAndClose(pushToPPT: false)
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help(pptSync.autoPushNotesToPPT ? "모든 줄을 저장하고 PowerPoint 노트에 자동 반영" : "모든 줄을 큐카드에 저장")

                Button {
                    commitAllAndClose(pushToPPT: true)
                } label: {
                    if pptSync.isExportingNotes {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                            Text("PPT 반영 중…")
                        }
                    } else {
                        Label("전체 반영 + PPT", systemImage: "arrow.up.doc.on.clipboard")
                    }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes)
                .keyboardShortcut(.return, modifiers: .command)
                .help("수정 내용을 큐카드에 저장하고 열려 있는 PowerPoint 슬라이드 #\(card.index + 1) 노트에 즉시 반영 (⌘↩)")
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear {
            loadFromCard()
        }
        .onChange(of: card.id) { _, _ in
            loadFromCard()
        }
    }

    private var lineByLineBody: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 6) {
                if lines.isEmpty {
                    HStack(spacing: 8) {
                        Text("아직 작성된 줄이 없습니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("첫 대본 줄 추가") {
                            lines.append(CueCardEditableLine(kind: .script, text: "", savedKind: .script, savedText: "", isNewLine: true))
                            hasStructuralChanges = true
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                        editableLineRow(index: idx, line: line)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(2)
        }
        .scrollIndicators(.visible)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .layoutPriority(1)
        .clipped()
    }

    @ViewBuilder
    private func editableLineRow(index: Int, line: CueCardEditableLine) -> some View {
        let lineID = line.id
        let targetKey = "quick-\(card.index)-\(lineID.uuidString)"
        let isLoadingRec = model.loadingCueLineSuggestionKeys.contains(targetKey)
        let recResult = model.cueLineSuggestions[targetKey]
        let recError = model.cueLineSuggestionErrors[targetKey]
        let isScript = line.kind == .script
        let isRecentlyApplied = recentlyAppliedLineID == lineID && !line.isDirty
        let rowTint: Color = line.isDirty ? .orange : (isRecentlyApplied ? .green : (isScript ? .purple : .teal))

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                // Line number + Script/Tip kind toggle
                VStack(spacing: 3) {
                    Text("\(index + 1)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(line.isDirty ? .white : rowTint)
                        .frame(width: 20, height: 20)
                        .background(line.isDirty ? Color.orange : rowTint.opacity(0.14), in: Circle())

                    Button {
                        guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                        lines[currentIdx].kind = lines[currentIdx].kind == .script ? .stageNote : .script
                    } label: {
                        Text(isScript ? "대본" : "팁")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1.5)
                            .background((isScript ? Color.purple : Color.teal).opacity(0.13), in: Capsule())
                            .foregroundStyle(isScript ? .purple : .teal)
                    }
                    .buttonStyle(.plain)
                    .help("클릭하여 발표 대본(-) ↔ 무대 팁(>) 전환")
                }
                .padding(.top, 2)

                // Individual line multi-line TextField
                TextField(
                    isScript ? "발표 문구를 입력하세요…" : "무대·전달 팁을 입력하세요…",
                    text: Binding(
                        get: { lines.first(where: { $0.id == lineID })?.text ?? "" },
                        set: { newValue in
                            guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                            lines[currentIdx].text = newValue
                        }
                    ),
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: max(13, min(17, cardFontSize - 2)), weight: isScript ? .medium : .regular))
                .lineLimit(1...6)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(line.isDirty ? Color.orange.opacity(0.55) : Color.secondary.opacity(0.20), lineWidth: line.isDirty ? 1.2 : 0.8)
                )

                // Per-line Action Controls
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 4) {
                        // Local LLM Alternative Phrasing Button
                        Button {
                            let currentText = lines.first(where: { $0.id == lineID })?.text ?? line.text
                            let surrounding = lines
                                .filter { $0.id != lineID && $0.kind == .script }
                                .map(\.text)
                            Task {
                                await model.suggestAlternativePhrasesForCueLine(
                                    targetKey: targetKey,
                                    lineText: currentText,
                                    slideTitle: card.title,
                                    surroundingLines: surrounding
                                )
                            }
                        } label: {
                            if isLoadingRec {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else {
                                Label("추천문구", systemImage: "sparkles")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                        .tint(.indigo)
                        .disabled(isLoadingRec || line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Local LLM으로 이 줄보다 더 자연스럽고 설득력 있는 추천문구 3가지를 받아봅니다")

                        // Per-Line Apply Button
                        let applyTint: Color = line.isDirty ? .orange : (isRecentlyApplied ? .green : .secondary)
                        Button {
                            if let currentIdx = lines.firstIndex(where: { $0.id == lineID }) {
                                applySingleLine(at: currentIdx, pushToPPT: false)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if isRecentlyApplied {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                Text(isRecentlyApplied ? "반영됨" : "반영")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderedProminent)
                        .tint(applyTint)
                        .disabled(!line.isDirty && !isRecentlyApplied)
                        .help("이 줄만 즉시 큐카드에 반영합니다 (PPT 자동 반영 ON 시 PowerPoint에도 자동 반영)")

                        // Per-Line Apply + Push to PPT Button
                        Button {
                            if let currentIdx = lines.firstIndex(where: { $0.id == lineID }) {
                                applySingleLine(at: currentIdx, pushToPPT: true)
                            }
                        } label: {
                            Image(systemName: "arrow.up.doc.on.clipboard")
                                .font(.system(size: 10.5))
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .disabled(pptSync.isExportingNotes || pptSync.isImportingNotes)
                        .help("이 줄을 반영하고 PowerPoint 슬라이드 #\(card.index + 1) 노트에 즉시 저장")
                    }

                    // Compact utility row (Revert / Up / Down / Insert Below / Delete)
                    HStack(spacing: 5) {
                        if line.isDirty {
                            Button {
                                guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                                if lines[currentIdx].isNewLine {
                                    NSApp.keyWindow?.makeFirstResponder(nil)
                                    let removed = lines.remove(at: currentIdx)
                                    model.dismissCueLineSuggestions(for: "quick-\(card.index)-\(removed.id.uuidString)")
                                } else {
                                    lines[currentIdx].revert()
                                }
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.orange)
                            }
                            .buttonStyle(.plain)
                            .help("이 줄 수정 되돌리기")
                        }

                        Button {
                            guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }), currentIdx > 0 else { return }
                            lines.swapAt(currentIdx, currentIdx - 1)
                            hasStructuralChanges = true
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10))
                                .foregroundStyle(index > 0 ? .secondary : .quaternary)
                        }
                        .buttonStyle(.plain)
                        .disabled(index == 0)
                        .help("위로 이동")

                        Button {
                            guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }), currentIdx + 1 < lines.count else { return }
                            lines.swapAt(currentIdx, currentIdx + 1)
                            hasStructuralChanges = true
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10))
                                .foregroundStyle(index + 1 < lines.count ? .secondary : .quaternary)
                        }
                        .buttonStyle(.plain)
                        .disabled(index + 1 >= lines.count)
                        .help("아래로 이동")

                        Button {
                            guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                            let kind = lines[currentIdx].kind
                            lines.insert(
                                CueCardEditableLine(kind: kind, text: "", savedKind: kind, savedText: "", isNewLine: true),
                                at: currentIdx + 1
                            )
                            hasStructuralChanges = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("아래에 새 줄 추가")

                        Button {
                            guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                            NSApp.keyWindow?.makeFirstResponder(nil)
                            let removed = lines.remove(at: currentIdx)
                            model.dismissCueLineSuggestions(for: "quick-\(card.index)-\(removed.id.uuidString)")
                            hasStructuralChanges = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("이 줄 삭제")
                    }
                }
            }

            // Local LLM Recommendation Tray right under this line
            if isLoadingRec || recResult != nil || recError != nil {
                CueCardPhraseSuggestionTrayView(
                    targetKey: targetKey,
                    isLoading: isLoadingRec,
                    result: recResult,
                    errorMessage: recError,
                    isExportingPPT: pptSync.isExportingNotes,
                    onApply: { chosenPhrase, pushPPT in
                        guard let currentIdx = lines.firstIndex(where: { $0.id == lineID }) else { return }
                        lines[currentIdx].text = chosenPhrase
                        applySingleLine(at: currentIdx, pushToPPT: pushPPT)
                        model.dismissCueLineSuggestions(for: targetKey)
                    },
                    onRegenerate: {
                        let currentText = lines.first(where: { $0.id == lineID })?.text ?? line.text
                        let surrounding = lines
                            .filter { $0.id != lineID && $0.kind == .script }
                            .map(\.text)
                        Task {
                            await model.suggestAlternativePhrasesForCueLine(
                                targetKey: targetKey,
                                lineText: currentText,
                                slideTitle: card.title,
                                surroundingLines: surrounding
                            )
                        }
                    },
                    onClose: {
                        model.dismissCueLineSuggestions(for: targetKey)
                    }
                )
                .padding(.leading, 27)
            }
        }
        .padding(7)
        .background(rowTint.opacity(line.isDirty ? 0.065 : 0.035), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(rowTint.opacity(line.isDirty ? 0.35 : 0.14), lineWidth: line.isDirty ? 1.1 : 0.7)
        )
    }

    private func loadFromCard() {
        lines = PresentationNotesParser.editableLines(for: card)
        rawDraftText = PresentationNotesParser.editableNotesText(for: card)
        hasStructuralChanges = false
        recentlyAppliedLineID = nil
    }

    /// Commits ONLY the single line at `index` (leaving any other un-applied edits in other rows untouched until applied).
    private func applySingleLine(at index: Int, pushToPPT: Bool) {
        guard lines.indices.contains(index) else { return }
        let appliedID = lines[index].id
        let snapshotLines = PresentationNotesParser.committedLinesSnapshot(
            from: lines,
            applyingLineID: appliedID
        )
        lines[index].markSaved()
        if lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.remove(at: index)
        }
        hasStructuralChanges = false
        recentlyAppliedLineID = appliedID
        model.saveQuickEditedCueCardLines(
            at: card.index,
            lines: snapshotLines,
            pushToPPT: pushToPPT,
            notice: pushToPPT ? nil : "슬라이드 #\(card.index + 1)의 \(index + 1)번 줄을 반영했습니다."
        )
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            if recentlyAppliedLineID == appliedID {
                recentlyAppliedLineID = nil
            }
        }
    }

    private func commitAllAndClose(pushToPPT: Bool) {
        if editMode == .rawText {
            model.saveQuickEditedCueCard(at: card.index, editedBody: rawDraftText, pushToPPT: pushToPPT)
        } else {
            model.saveQuickEditedCueCardLines(
                at: card.index,
                lines: lines,
                pushToPPT: pushToPPT,
                notice: pushToPPT ? nil : "슬라이드 #\(card.index + 1) 수정 내용을 반영했습니다."
            )
        }
        onClose()
    }
}
