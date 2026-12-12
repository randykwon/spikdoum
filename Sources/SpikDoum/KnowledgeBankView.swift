import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Compact global toolbar button showing Knowledge Bank access and active linked document count.
struct KnowledgeBankToolbarButton: View {
    @ObservedObject var bank: KnowledgeBankStore
    let linkedCount: Int
    let action: () -> Void

    var body: some View {
        let hasLinked = linkedCount > 0
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: hasLinked ? "books.vertical.fill" : "books.vertical")
                    .font(.caption2.bold())
                Text(hasLinked ? "지식은행 · \(linkedCount)" : (bank.documents.isEmpty ? "지식은행" : "지식은행 (\(bank.documents.count))"))
                    .font(.caption2.weight(hasLinked ? .bold : .semibold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                hasLinked ? Color.indigo : Color.indigo.opacity(0.12),
                in: Capsule()
            )
            .foregroundStyle(hasLinked ? Color.white : Color.indigo)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("지식은행 열기 (첨부파일 보관·검색·재활용 · ⇧⌘K)")
    }
}

/// Reusable File & Reference Library ("지식은행") modal.
/// Allows uploading, dragging & dropping, categorizing, editing, and 1-click reusing
/// files across conversations, AI coaching, Interview Mode, and Presentation Mode.
struct KnowledgeBankView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var bank: KnowledgeBankStore
    @Environment(\.dismiss) private var dismiss

    enum FilterScope: Hashable {
        case all
        case linked
        case category(KnowledgeBankCategory)
    }

    @State private var importTask: Task<Void, Never>?
    @State private var importStatus = ""
    @State private var filterScope: FilterScope = .all
    @State private var searchText: String = ""
    @State private var selectedDocID: UUID? = nil
    @State private var isDropTargeted: Bool = false
    @State private var showingNewNoteSheet: Bool = false
    @State private var editingText: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftTagsText: String = ""
    @State private var draftBodyText: String = ""
    @State private var confirmDeleteDoc: KnowledgeBankDocument? = nil

    private var linkedIDSet: Set<UUID> {
        Set(model.linkedKnowledgeDocumentIDs)
    }

    private var filteredDocuments: [KnowledgeBankDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return bank.documents.filter { doc in
            switch filterScope {
            case .all:
                break
            case .linked:
                guard linkedIDSet.contains(doc.id) else { return false }
            case .category(let cat):
                guard doc.category == cat else { return false }
            }
            guard !query.isEmpty else { return true }
            if doc.title.lowercased().contains(query) { return true }
            if doc.originalFileName.lowercased().contains(query) { return true }
            if doc.preview.lowercased().contains(query) { return true }
            if doc.category.label.lowercased().contains(query) { return true }
            if doc.tags.contains(where: { $0.lowercased().contains(query) }) { return true }
            return false
        }
    }

    private var selectedDocument: KnowledgeBankDocument? {
        if let id = selectedDocID, let found = bank.document(for: id) {
            return found
        }
        return filteredDocuments.first ?? bank.documents.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar
            Divider()

            if importTask != nil {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(importStatus).lineLimit(1)
                    Button("취소") { importTask?.cancel() }
                }.padding(6)
            }
            if let err = bank.lastError, !err.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        bank.lastError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.10))
                Divider()
            }

            HSplitView {
                leftLibraryPane
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                rightInspectorPane
                    .frame(minWidth: 420, maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, idealWidth: 940, minHeight: 540, idealHeight: 640)
        .onDisappear { importTask?.cancel() }
        .onAppear {
            if selectedDocID == nil {
                selectedDocID = bank.documents.first?.id
            }
            syncDrafts(for: selectedDocument)
        }
        .onChange(of: selectedDocID) { _, _ in
            editingText = false
            syncDrafts(for: selectedDocument)
        }
        .sheet(isPresented: $showingNewNoteSheet) {
            KnowledgeBankNewNoteSheet { title, category, tags, text in
                if let created = model.registerTextInKnowledgeBank(
                    title: title,
                    text: text,
                    fileExtension: "md",
                    preferredCategory: category,
                    autoLink: true
                ) {
                    if !tags.isEmpty {
                        bank.updateMetadata(id: created.id, tags: tags)
                    }
                    selectedDocID = created.id
                    syncDrafts(for: bank.document(for: created.id))
                    showingNewNoteSheet = false
                }
            } onCancel: {
                showingNewNoteSheet = false
            }
        }
        .alert(
            "지식은행에서 삭제할까요?",
            isPresented: Binding(
                get: { confirmDeleteDoc != nil },
                set: { if !$0 { confirmDeleteDoc = nil } }
            ),
            presenting: confirmDeleteDoc
        ) { doc in
            Button("취소", role: .cancel) { confirmDeleteDoc = nil }
            Button("삭제", role: .destructive) {
                let deletingID = doc.id
                model.deleteKnowledgeDocument(deletingID)
                if selectedDocID == deletingID {
                    selectedDocID = bank.documents.first?.id
                    syncDrafts(for: selectedDocument)
                }
                confirmDeleteDoc = nil
            }
        } message: { doc in
            Text("‘\(doc.title)’ 파일과 추출된 텍스트가 지식은행에서 영구 삭제되며, 연결된 대화에서도 해제됩니다.")
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "books.vertical.fill")
                    .font(.title3)
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text("지식은행")
                        .font(.headline)
                    Text("보관 파일 \(bank.documents.count)개 · 현재 대화에 \(linkedIDSet.count)개 연결됨 · 모든 모드에서 재활용 가능")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                guard importTask == nil else { return }
                startImport(model.pickKnowledgeFiles())
            } label: {
                Label("파일 추가", systemImage: "doc.badge.plus")
                    .font(.caption.bold())
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .help("PDF, Markdown, TXT, PPTX, DOCX, CSV, JSON 파일을 지식은행에 보관합니다")

            Button {
                showingNewNoteSheet = true
            } label: {
                Label("텍스트 메모", systemImage: "square.and.pencil")
                    .font(.caption.weight(.semibold))
            }
            .controlSize(.small)
            .buttonStyle(.bordered)

            Button("닫기") {
                dismiss()
            }
            .controlSize(.small)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.28))
    }

    // MARK: - Left Library Pane

    private var leftLibraryPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Search box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("파일명, 태그, 내용 검색…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))

            // Category & scope filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    filterChip(title: "전체 (\(bank.documents.count))", active: filterScope == .all, tint: .indigo) {
                        filterScope = .all
                    }
                    filterChip(title: "연결됨 (\(linkedIDSet.count))", active: filterScope == .linked, tint: .teal) {
                        filterScope = .linked
                    }
                    ForEach(KnowledgeBankCategory.allCases) { cat in
                        let cnt = bank.documents.filter { $0.category == cat }.count
                        if cnt > 0 {
                            filterChip(title: "\(cat.label) \(cnt)", active: filterScope == .category(cat), tint: cat.tintColor) {
                                filterScope = .category(cat)
                            }
                        }
                    }
                }
            }

            // Document list + drop target
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if filteredDocuments.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text(bank.documents.isEmpty
                                 ? "여기에 파일을 드래그 앤 드롭하거나\n상단 ‘파일 추가’를 눌러 보관하세요."
                                 : "조건에 맞는 보관 파일이 없습니다.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text("지원 형식: MD · TXT · PDF · PPTX · DOCX · CSV · JSON · RTF\n면접 답변·이력서·발표 PPTX를 올리면 자동으로 보관됩니다.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                                .foregroundStyle(isDropTargeted ? Color.indigo : Color.secondary.opacity(0.3))
                        )
                    } else {
                        ForEach(filteredDocuments) { doc in
                            documentRow(doc)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 0, maxHeight: .infinity)

            // Drag & Drop footer hint
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.doc")
                    .font(.caption2)
                    .foregroundStyle(isDropTargeted ? Color.indigo : Color.secondary)
                Text(isDropTargeted ? "놓으면 지식은행에 보관하고 현재 대화에 연결합니다" : "파일을 이 목록으로 드래그해 바로 추가할 수 있습니다")
                    .font(.caption2)
                    .foregroundStyle(isDropTargeted ? Color.indigo : Color.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                (isDropTargeted ? Color.indigo.opacity(0.14) : Color.secondary.opacity(0.07)),
                in: RoundedRectangle(cornerRadius: 7)
            )
        }
        .padding(10)
        .background(isDropTargeted ? Color.indigo.opacity(0.05) : Color.clear)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    @ViewBuilder
    private func filterChip(title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(active ? tint : Color.secondary.opacity(0.10), in: Capsule())
                .foregroundStyle(active ? Color.white : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func documentRow(_ doc: KnowledgeBankDocument) -> some View {
        let isSelected = selectedDocument?.id == doc.id
        let isLinked = linkedIDSet.contains(doc.id)

        HStack(alignment: .top, spacing: 8) {
            Image(systemName: doc.category.icon)
                .font(.caption.bold())
                .foregroundStyle(doc.category.tintColor)
                .frame(width: 24, height: 24)
                .background(doc.category.tintColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if doc.isPinned {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                    }
                    Text(doc.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(doc.displayExtension)
                        .font(.system(size: 8.5, weight: .bold))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 5) {
                    Text(doc.category.label)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(doc.category.tintColor)
                    Text("·")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                    Text(doc.formattedFileSize)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    if doc.preparedAnswerCount > 0 {
                        Text("· Q&A \(doc.preparedAnswerCount)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.orange)
                    } else if doc.slideCount > 0 {
                        Text("· 슬라이드 \(doc.slideCount)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.purple)
                    }
                    if doc.useCount > 1 {
                        Text("· 재활용 \(doc.useCount)회")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)

                if !doc.tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(doc.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.10), in: Capsule())
                        }
                    }
                }
            }

            Button {
                model.toggleKnowledgeDocumentLink(doc.id)
            } label: {
                Text(isLinked ? "연결됨" : "+ 연결")
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 3)
                    .background(isLinked ? Color.teal : Color.secondary.opacity(0.12), in: Capsule())
                    .foregroundStyle(isLinked ? Color.white : Color.primary)
            }
            .buttonStyle(.plain)
            .disabled(model.current?.archivedAt != nil)
            .help(isLinked ? "현재 대화 참고자료 연결 해제" : "현재 대화 AI 참고자료로 연결")
        }
        .padding(8)
        .background(
            isSelected ? Color.indigo.opacity(0.12) : Color(nsColor: .textBackgroundColor).opacity(0.65),
            in: RoundedRectangle(cornerRadius: 8.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8.5)
                .strokeBorder(
                    isSelected ? Color.indigo.opacity(0.55) : (isLinked ? Color.teal.opacity(0.35) : Color.secondary.opacity(0.16)),
                    lineWidth: isSelected ? 1.2 : 0.8
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedDocID = doc.id
        }
    }

    // MARK: - Right Inspector & Reuse Hub

    @ViewBuilder
    private var rightInspectorPane: some View {
        if let doc = selectedDocument {
            let isLinked = linkedIDSet.contains(doc.id)
            let canApplyToActive = model.current?.archivedAt == nil

            VStack(alignment: .leading, spacing: 10) {
                // Metadata header
                HStack(spacing: 8) {
                    TextField("문서 제목", text: $draftTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline.weight(.semibold))
                        .onSubmit {
                            bank.updateMetadata(id: doc.id, title: draftTitle)
                        }

                    Picker("분류", selection: Binding(
                        get: { doc.category },
                        set: { bank.updateMetadata(id: doc.id, category: $0) }
                    )) {
                        ForEach(KnowledgeBankCategory.allCases) { cat in
                            Text(cat.label).tag(cat)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 112)

                    Button {
                        bank.updateMetadata(id: doc.id, isPinned: !doc.isPinned)
                    } label: {
                        Image(systemName: doc.isPinned ? "star.fill" : "star")
                            .foregroundStyle(doc.isPinned ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(doc.isPinned ? "즐겨찾기 해제" : "상단 고정 (즐겨찾기)")

                    Button {
                        let url = bank.storedFileURL(for: doc)
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Finder에서 보관된 원본 파일 보기")

                    Button(role: .destructive) {
                        confirmDeleteDoc = doc
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("지식은행에서 삭제")
                }

                // Tags + file info row
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "tag")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("태그 (쉼표 구분: Anthropic, 이력서, 2026)", text: $draftTagsText)
                            .textFieldStyle(.plain)
                            .font(.caption)
                            .onSubmit { saveTagsAndTitle(for: doc.id) }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.20), lineWidth: 0.7))

                    Button("메타 저장") {
                        saveTagsAndTitle(for: doc.id)
                    }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)

                    Text("\(doc.originalFileName) · \(doc.characterCount.formatted())자")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // 1-Click Reuse Action Hub
                VStack(alignment: .leading, spacing: 6) {
                    Text("이 파일 바로 재활용하기")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        Button {
                            model.toggleKnowledgeDocumentLink(doc.id)
                        } label: {
                            Label(
                                isLinked ? "현재 대화 연결됨 (해제)" : "현재 대화 AI 참고자료 연결",
                                systemImage: isLinked ? "checkmark.circle.fill" : "link.badge.plus"
                            )
                            .font(.caption.bold())
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .tint(isLinked ? .teal : .indigo)
                        .disabled(!canApplyToActive)

                        if doc.isPPTX {
                            Button {
                                model.applyKnowledgeDocumentAsPresentationPPTX(doc)
                                dismiss()
                            } label: {
                                Label("발표 슬라이드로 불러오기", systemImage: "play.rectangle.on.rectangle")
                                    .font(.caption.weight(.semibold))
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .tint(.purple)
                            .disabled(!canApplyToActive)
                        } else {
                            Menu {
                                Button {
                                    _ = model.applyKnowledgeDocumentAsInterviewAnswers(doc, replaceExisting: true)
                                    dismiss()
                                } label: {
                                    Label("기존 내 답변 덮어쓰기", systemImage: "arrow.triangle.2.circlepath")
                                }
                                Button {
                                    _ = model.applyKnowledgeDocumentAsInterviewAnswers(doc, replaceExisting: false)
                                    dismiss()
                                } label: {
                                    Label("기존 내 답변 목록에 추가", systemImage: "plus.rectangle.on.folder")
                                }
                            } label: {
                                Label(
                                    doc.preparedAnswerCount > 0 ? "면접 답변 적용 (\(doc.preparedAnswerCount)개)" : "면접 답변으로 불러오기",
                                    systemImage: "text.book.closed"
                                )
                                .font(.caption.weight(.semibold))
                            }
                            .menuStyle(.borderedButton)
                            .controlSize(.small)
                            .disabled(!canApplyToActive)

                            Button {
                                model.applyKnowledgeDocumentAsInterviewResume(doc)
                                dismiss()
                            } label: {
                                Label("면접 이력서 적용", systemImage: "person.text.rectangle")
                                    .font(.caption.weight(.semibold))
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .disabled(!canApplyToActive)
                        }

                        Spacer(minLength: 0)
                    }
                }
                .padding(9)
                .background(Color.indigo.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.indigo.opacity(0.18), lineWidth: 0.8))

                // Extracted text viewer / inline editor
                HStack {
                    Text(editingText ? "보관 텍스트 직접 편집" : "추출된 내용 미리보기")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if editingText {
                        Button("취소") {
                            draftBodyText = bank.readText(for: doc.id) ?? ""
                            editingText = false
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)

                        Button("내용 저장") {
                            bank.updateText(id: doc.id, newText: draftBodyText)
                            if bank.lastError == nil { editingText = false }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                    } else {
                        Button {
                            draftBodyText = bank.readText(for: doc.id) ?? ""
                            editingText = true
                        } label: {
                            Label("내용 편집", systemImage: "pencil")
                                .font(.caption2.weight(.semibold))
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }
                }

                if editingText {
                    TextEditor(text: $draftBodyText)
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.visible)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.teal.opacity(0.35), lineWidth: 1))
                } else {
                    let body = bank.readText(for: doc.id) ?? doc.preview
                    ScrollView(.vertical, showsIndicators: true) {
                        Text(body.isEmpty ? "(추출된 텍스트가 없습니다)" : body)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 0.8))
                }
            }
            .padding(12)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "books.vertical")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("지식은행에 보관된 파일이 없습니다")
                    .font(.headline)
                Text("이력서, 면접 예상 답변 가이드, 발표 PPTX, 회의 기획서(PDF·MD·DOCX)를 한 번 추가해두면\n새 대화를 열 때마다 다시 업로드하지 않고 원클릭으로 재활용할 수 있습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    guard importTask == nil else { return }
                    startImport(model.pickKnowledgeFiles())
                } label: {
                    Label("첫 파일 추가하기", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        }
    }

    private func syncDrafts(for doc: KnowledgeBankDocument?) {
        guard let doc else {
            draftTitle = ""
            draftTagsText = ""
            draftBodyText = ""
            return
        }
        draftTitle = doc.title
        draftTagsText = doc.tags.joined(separator: ", ")
        draftBodyText = bank.readText(for: doc.id) ?? ""
    }

    private func saveTagsAndTitle(for id: UUID) {
        let tags = draftTagsText
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        bank.updateMetadata(id: id, title: draftTitle, tags: tags)
    }

    private func startImport(_ urls: [URL]) {
        guard !urls.isEmpty, importTask == nil else { return }
        importTask = Task { @MainActor in
            defer { importTask = nil }
            let added = await model.importDroppedURLsIntoKnowledgeBank(urls) { index, name in
                importStatus = "\(index + 1)/\(urls.count) · \(name)"
            }
            if let first = added.first {
                selectedDocID = first.id
                syncDrafts(for: first)
            }
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let str = item as? String {
                    resolved = URL(string: str)
                }
                if let resolved, resolved.isFileURL {
                    lock.lock()
                    urls.append(resolved)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            guard !urls.isEmpty else { return }
            startImport(urls)
        }
        return true
    }
}

private struct KnowledgeBankNewNoteSheet: View {
    let onSave: (String, KnowledgeBankCategory, [String], String) -> Void
    let onCancel: () -> Void

    @State private var title: String = ""
    @State private var category: KnowledgeBankCategory = .meetingDoc
    @State private var tagsText: String = ""
    @State private var bodyText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("지식은행에 텍스트 메모 추가")
                .font(.headline)

            HStack(spacing: 8) {
                TextField("제목 (예: 2026 면접 핵심 답변, 제품 스펙 요약)", text: $title)
                    .textFieldStyle(.roundedBorder)
                Picker("분류", selection: $category) {
                    ForEach(KnowledgeBankCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 130)
            }

            TextField("태그 (쉼표 구분, 선택)", text: $tagsText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            TextEditor(text: $bodyText)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(8)
                .frame(height: 240)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("지식은행에 저장") {
                    let tags = tagsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    onSave(title, category, tags, bodyText)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .disabled(bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 560)
    }
}
