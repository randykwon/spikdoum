import SwiftUI
import AppKit

/// Compact button for Interview Mode header that opens the unified Story Bank overview.
struct StoryBankHeaderButton: View {
    @ObservedObject var store: StoryBankStore
    let action: () -> Void

    var body: some View {
        let count = store.items.count
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.caption2.bold())
                Text(count > 0 ? "스토리 뱅크 \(count)" : "스토리 뱅크")
                    .font(.caption2.bold())
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.orange.opacity(0.14), in: Capsule())
            .foregroundStyle(.orange)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("모든 STAR 경험 스토리를 한눈에 모아보고 관리·재활용합니다 (⇧⌘B)")
    }
}

/// Full-featured unified Story Bank ("스토리 뱅크 모아보기") sheet with Gallery Grid & Split Inspector views.
struct StoryBankView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: StoryBankStore
    @Environment(\.dismiss) private var dismiss

    enum LayoutMode: String, CaseIterable, Identifiable {
        case gallery = "카드 모아보기"
        case inspector = "상세 보기"
        var id: String { rawValue }
    }

    enum FilterScope: Hashable {
        case all
        case pinned
        case activeInterview
        case category(InterviewQuestionCategory)
    }

    @State private var layoutMode: LayoutMode = .gallery
    @State private var filterScope: FilterScope = .all
    @State private var sortMode: StoryBankSortMode = .pinnedAndRecent
    @State private var searchText: String = ""
    @State private var selectedStoryID: UUID? = nil
    @State private var editingItem: StoryBankItem? = nil
    @State private var addingNewItem: Bool = false
    @State private var confirmDeleteItem: StoryBankItem? = nil
    @State private var copiedID: String? = nil

    private var activeInterviewIDs: Set<UUID> {
        Set(model.activeInterview.storyCards.map(\.id))
    }

    private var filteredItems: [StoryBankItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sorted = store.sortedItems(by: sortMode)
        return sorted.filter { item in
            switch filterScope {
            case .all:
                break
            case .pinned:
                guard item.isPinned else { return false }
            case .activeInterview:
                guard activeInterviewIDs.contains(item.id) else { return false }
            case .category(let cat):
                guard item.category == cat else { return false }
            }
            guard !query.isEmpty else { return true }
            return item.searchableText.contains(query)
        }
    }

    private var selectedItem: StoryBankItem? {
        if let id = selectedStoryID, let found = store.items.first(where: { $0.id == id }) {
            return found
        }
        return filteredItems.first ?? store.items.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar
            Divider()

            if let err = store.lastError, !err.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        store.lastError = nil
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

            filterAndSearchBar
            Divider()

            if store.items.isEmpty {
                emptyBankState
            } else if layoutMode == .gallery {
                galleryGridView
            } else {
                splitInspectorView
            }
        }
        .frame(minWidth: 880, idealWidth: 1020, minHeight: 580, idealHeight: 680)
        .onAppear {
            _ = store.collectFromConversations(model.conversations)
            if selectedStoryID == nil {
                selectedStoryID = store.items.first?.id
            }
        }
        .sheet(isPresented: $addingNewItem) {
            StoryBankItemEditorSheet(initial: nil) { created in
                let saved = store.upsert(created)
                selectedStoryID = saved.id
                addingNewItem = false
            } onCancel: {
                addingNewItem = false
            }
        }
        .sheet(item: $editingItem) { target in
            StoryBankItemEditorSheet(initial: target) { updated in
                let saved = store.upsert(updated)
                if model.isStoryInActiveInterview(saved.id) {
                    model.updateInterviewStoryCard(saved.toInterviewStoryCard())
                }
                selectedStoryID = saved.id
                editingItem = nil
            } onCancel: {
                editingItem = nil
            }
        }
        .alert(
            "스토리 뱅크에서 삭제할까요?",
            isPresented: Binding(
                get: { confirmDeleteItem != nil },
                set: { if !$0 { confirmDeleteItem = nil } }
            ),
            presenting: confirmDeleteItem
        ) { item in
            Button("취소", role: .cancel) { confirmDeleteItem = nil }
            Button("삭제", role: .destructive) {
                let id = item.id
                store.delete(id)
                if selectedStoryID == id {
                    selectedStoryID = store.items.first?.id
                }
                confirmDeleteItem = nil
            }
        } message: { item in
            Text("‘\(item.title)’ 경험 스토리가 스토리 뱅크에서 영구 삭제됩니다.")
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        let appliedCount = store.items.filter { activeInterviewIDs.contains($0.id) }.count

        return HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("스토리 뱅크 모아보기")
                        .font(.headline)
                    Text("보관 스토리 \(store.items.count)개 · 현재 면접 적용 \(appliedCount)개 · 모든 면접에서 바로 재활용")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Picker("보기 방식", selection: $layoutMode) {
                ForEach(LayoutMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 196)

            Menu {
                Button {
                    model.collectAllConversationStoriesIntoBank()
                } label: {
                    Label("모든 대화에서 스토리 모으기", systemImage: "tray.and.arrow.down.fill")
                }

                Button {
                    model.importStoriesFromFile()
                } label: {
                    Label("파일에서 가져오기 (.md / .txt / .pdf / .docx)", systemImage: "doc.badge.plus")
                }

                let textDocs = model.knowledgeBank.documents.filter { !$0.isPPTX }
                if !textDocs.isEmpty {
                    Menu {
                        ForEach(textDocs.prefix(12)) { doc in
                            Button(doc.title) {
                                model.importStoriesFromKnowledgeDocument(doc)
                            }
                        }
                    } label: {
                        Label("지식은행 파일에서 가져오기", systemImage: "books.vertical")
                    }
                }

                Divider()

                Button {
                    let md = StoryBankParser.exportMarkdown(items: filteredItems)
                    copyText(md, id: "export-all")
                } label: {
                    Label("현재 목록 Markdown 복사", systemImage: "doc.on.doc")
                }
                .disabled(filteredItems.isEmpty)

                Button {
                    model.exportStoryBankToFile()
                } label: {
                    Label("전체 Markdown 파일로 내보내기…", systemImage: "square.and.arrow.up")
                }
                .disabled(store.items.isEmpty)
            } label: {
                Label("모으기 · 내보내기", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.semibold))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)

            Button {
                addingNewItem = true
            } label: {
                Label("새 스토리", systemImage: "plus")
                    .font(.caption.bold())
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(.orange)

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

    // MARK: - Search, Sort & Category Coverage Filter Bar

    private var filterAndSearchBar: some View {
        let unappliedFiltered = filteredItems.filter { !activeInterviewIDs.contains($0.id) }

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("제목, 프로젝트, 상황/행동/결과, 핵심 수치, 태그 검색…", text: $searchText)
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
                .padding(.vertical, 5.5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))

                Picker("정렬", selection: $sortMode) {
                    ForEach(StoryBankSortMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 132)

                if !unappliedFiltered.isEmpty && model.current?.archivedAt == nil {
                    Button {
                        _ = model.applyStoriesToActiveInterview(unappliedFiltered)
                    } label: {
                        Label("현재 면접에 모두 적용 (\(unappliedFiltered.count))", systemImage: "checkmark.circle.badge.plus")
                            .font(.caption2.bold())
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(.teal)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterChip(title: "전체 (\(store.items.count))", active: filterScope == .all, tint: .orange) {
                        filterScope = .all
                    }
                    let pinnedCount = store.items.filter(\.isPinned).count
                    if pinnedCount > 0 {
                        filterChip(title: "★ 즐겨찾기 \(pinnedCount)", active: filterScope == .pinned, tint: .orange) {
                            filterScope = .pinned
                        }
                    }
                    let appliedCount = store.items.filter { activeInterviewIDs.contains($0.id) }.count
                    filterChip(title: "현재 면접 적용 \(appliedCount)", active: filterScope == .activeInterview, tint: .teal) {
                        filterScope = .activeInterview
                    }
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        let cnt = store.items.filter { $0.category == cat }.count
                        if cnt > 0 {
                            filterChip(title: "\(cat.label) \(cnt)", active: filterScope == .category(cat), tint: cat.color) {
                                filterScope = .category(cat)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func filterChip(title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                .padding(.horizontal, 8.5)
                .padding(.vertical, 3.5)
                .background(active ? tint : Color.secondary.opacity(0.10), in: Capsule())
                .foregroundStyle(active ? Color.white : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Gallery Grid View ("한눈에 모아보기")

    private var galleryGridView: some View {
        ScrollView(.vertical, showsIndicators: true) {
            if filteredItems.isEmpty {
                Text("검색·필터 조건에 맞는 스토리가 없습니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
            } else {
                let columns = [GridItem(.adaptive(minimum: 280, maximum: 380), spacing: 12, alignment: .top)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(filteredItems) { item in
                        galleryCard(item)
                    }
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func galleryCard(_ item: StoryBankItem) -> some View {
        let isApplied = activeInterviewIDs.contains(item.id)

        VStack(alignment: .leading, spacing: 7) {
            // Top badges + Pin + Apply toggle
            HStack(spacing: 5) {
                Label(item.category.label, systemImage: item.category.icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(item.category.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(item.category.color)

                Button {
                    store.togglePin(item.id)
                } label: {
                    Image(systemName: item.isPinned ? "star.fill" : "star")
                        .font(.system(size: 10.5))
                        .foregroundStyle(item.isPinned ? Color.orange : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "즐겨찾기 해제" : "즐겨찾기 고정")

                Spacer(minLength: 2)

                Button {
                    model.toggleStoryInActiveInterview(item)
                } label: {
                    Text(isApplied ? "적용됨" : "+ 면접 적용")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(isApplied ? Color.teal : Color.secondary.opacity(0.12), in: Capsule())
                        .foregroundStyle(isApplied ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .disabled(model.current?.archivedAt != nil)
            }

            // Title & Company/Period
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                let metaParts = [item.companyOrProject, item.period].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: " · "))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Key Metrics callout
            if !item.keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(item.keyMetrics)
                        .font(.system(size: 10.5, weight: .bold))
                        .lineLimit(2)
                }
                .foregroundStyle(.teal)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.teal.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
            }

            // Compact STAR summary lines
            VStack(alignment: .leading, spacing: 4) {
                if !item.situation.isEmpty {
                    compactSTARRow(letter: "S", color: .blue, text: item.situation)
                }
                if !item.task.isEmpty {
                    compactSTARRow(letter: "T", color: .purple, text: item.task)
                }
                if !item.action.isEmpty {
                    compactSTARRow(letter: "A", color: .orange, text: item.action)
                }
                if !item.result.isEmpty {
                    compactSTARRow(letter: "R", color: .green, text: item.result)
                }
            }

            if !item.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(item.tags.prefix(4)), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.10), in: Capsule())
                    }
                }
            }

            Divider().opacity(0.45)

            HStack(spacing: 8) {
                if item.useCount > 0 {
                    Text("활용 \(item.useCount)회")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button {
                    selectedStoryID = item.id
                    layoutMode = .inspector
                } label: {
                    Label("크게 보기", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.indigo)

                Button {
                    editingItem = item
                } label: {
                    Label("수정", systemImage: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Button {
                    copyText(item.formattedMarkdown(), id: item.id.uuidString)
                } label: {
                    Image(systemName: copiedID == item.id.uuidString ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundStyle(copiedID == item.id.uuidString ? Color.green : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("스토리 복사")
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(
                    isApplied ? Color.teal.opacity(0.45) : item.category.color.opacity(0.24),
                    lineWidth: isApplied ? 1.2 : 0.85
                )
        )
    }

    @ViewBuilder
    private func compactSTARRow(letter: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text(letter)
                .font(.system(size: 9.5, weight: .heavy))
                .foregroundStyle(color)
                .frame(width: 15, height: 15)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Split Inspector View ("상세 보기")

    private var splitInspectorView: some View {
        HSplitView {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(filteredItems) { item in
                        let isSelected = selectedItem?.id == item.id
                        let isApplied = activeInterviewIDs.contains(item.id)
                        HStack(alignment: .top, spacing: 7) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    if item.isPinned {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.orange)
                                    }
                                    Text(item.title)
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                HStack(spacing: 4) {
                                    Text(item.category.label)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(item.category.color)
                                    if !item.keyMetrics.isEmpty {
                                        Text("· \(item.keyMetrics)")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.teal)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            Spacer(minLength: 4)
                            if isApplied {
                                Text("적용됨")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.teal, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(8)
                        .background(
                            isSelected ? Color.orange.opacity(0.12) : Color(nsColor: .textBackgroundColor).opacity(0.7),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isSelected ? Color.orange.opacity(0.55) : Color.secondary.opacity(0.16), lineWidth: isSelected ? 1.2 : 0.7)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedStoryID = item.id
                        }
                    }
                }
                .padding(10)
            }
            .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)

            if let item = selectedItem {
                storyDetailPane(item)
                    .frame(minWidth: 460, maxWidth: .infinity)
            } else {
                Text("왼쪽에서 스토리를 선택하세요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func storyDetailPane(_ item: StoryBankItem) -> some View {
        let isApplied = activeInterviewIDs.contains(item.id)

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Label(item.category.label, systemImage: item.category.icon)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(item.category.color.opacity(0.15), in: Capsule())
                        .foregroundStyle(item.category.color)

                    if !item.companyOrProject.isEmpty {
                        Text(item.companyOrProject)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                    if !item.period.isEmpty {
                        Text(item.period)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        store.togglePin(item.id)
                    } label: {
                        Image(systemName: item.isPinned ? "star.fill" : "star")
                            .foregroundStyle(item.isPinned ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        editingItem = item
                    } label: {
                        Label("수정", systemImage: "pencil")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        copyText(item.formattedMarkdown(), id: "detail-\(item.id)")
                    } label: {
                        Label(copiedID == "detail-\(item.id)" ? "복사됨" : "복사", systemImage: copiedID == "detail-\(item.id)" ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(role: .destructive) {
                        confirmDeleteItem = item
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text(item.title)
                    .font(.title3.bold())
                    .textSelection(.enabled)

                HStack(spacing: 8) {
                    Button {
                        model.toggleStoryInActiveInterview(item)
                    } label: {
                        Label(
                            isApplied ? "현재 면접에 적용됨 (해제)" : "현재 면접 STAR 카드에 적용",
                            systemImage: isApplied ? "checkmark.circle.fill" : "plus.circle.fill"
                        )
                        .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isApplied ? .teal : .orange)
                    .controlSize(.small)
                    .disabled(model.current?.archivedAt != nil)

                    if let src = item.sourceConversationTitle, !src.isEmpty {
                        Text("출처 대화: \(src)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                if !item.keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("핵심 정량 성과 (Metrics)", systemImage: "chart.bar.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                        Text(item.keyMetrics)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.teal.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                }

                detailSTARSection(letter: "S", title: "Situation (상황 · 배경)", color: .blue, body: item.situation)
                detailSTARSection(letter: "T", title: "Task (내 역할 · 과제)", color: .purple, body: item.task)
                detailSTARSection(letter: "A", title: "Action (내가 직접 실행한 행동)", color: .orange, body: item.action)
                detailSTARSection(letter: "R", title: "Result (정량 결과 · 배운 점)", color: .green, body: item.result)

                if !item.englishPitch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("English 30s Pitch", systemImage: "globe")
                                .font(.caption2.bold())
                                .foregroundStyle(.indigo)
                            Spacer()
                            Button {
                                copyText(item.englishPitch, id: "en-\(item.id)")
                            } label: {
                                Text(copiedID == "en-\(item.id)" ? "복사됨" : "영어 복사")
                                    .font(.caption2.weight(.semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.indigo)
                        }
                        Text(item.englishPitch)
                            .font(.system(size: 13.5, weight: .medium))
                            .lineSpacing(2.5)
                            .textSelection(.enabled)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                }

                if !item.tags.isEmpty {
                    HStack(spacing: 5) {
                        Text("태그")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        ForEach(item.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func detailSTARSection(letter: String, title: String, color: Color, body: String) -> some View {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(letter)
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 19, height: 19)
                        .background(color, in: RoundedRectangle(cornerRadius: 5))
                    Text(title)
                        .font(.caption.bold())
                        .foregroundStyle(color)
                }
                Text(trimmed)
                    .font(.system(size: 13.5))
                    .lineSpacing(2.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(color.opacity(0.22), lineWidth: 0.8))
        }
    }

    // MARK: - Empty State

    private var emptyBankState: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("스토리 뱅크에 모아둔 STAR 경험이 아직 없습니다")
                .font(.headline)
            Text("대표 프로젝트 성과, 갈등 해결, 장애 대응, 리더십 경험을 STAR 구조로 정리해두면\n모든 면접에서 한눈에 모아보고 원클릭으로 AI 답변 근거에 바로 적용할 수 있습니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button {
                    addingNewItem = true
                } label: {
                    Label("첫 STAR 스토리 작성", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Button {
                    model.importStoriesFromFile()
                } label: {
                    Label("파일에서 가져오기", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)

                Button {
                    model.collectAllConversationStoriesIntoBank()
                } label: {
                    Label("이전 대화에서 모으기", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func copyText(_ text: String, id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedID = id
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if copiedID == id { copiedID = nil }
        }
    }
}

private struct StoryBankItemEditorSheet: View {
    let initial: StoryBankItem?
    let onSave: (StoryBankItem) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var category: InterviewQuestionCategory
    @State private var companyOrProject: String
    @State private var period: String
    @State private var keyMetrics: String
    @State private var situation: String
    @State private var task: String
    @State private var action: String
    @State private var result: String
    @State private var englishPitch: String
    @State private var tagsText: String
    @State private var isPinned: Bool

    init(
        initial: StoryBankItem?,
        onSave: @escaping (StoryBankItem) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initial = initial
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: initial?.title ?? "")
        _category = State(initialValue: initial?.category ?? .behavioral)
        _companyOrProject = State(initialValue: initial?.companyOrProject ?? "")
        _period = State(initialValue: initial?.period ?? "")
        _keyMetrics = State(initialValue: initial?.keyMetrics ?? "")
        _situation = State(initialValue: initial?.situation ?? "")
        _task = State(initialValue: initial?.task ?? "")
        _action = State(initialValue: initial?.action ?? "")
        _result = State(initialValue: initial?.result ?? "")
        _englishPitch = State(initialValue: initial?.englishPitch ?? "")
        _tagsText = State(initialValue: initial?.tags.joined(separator: ", ") ?? "")
        _isPinned = State(initialValue: initial?.isPinned ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(initial == nil ? "새 STAR 스토리 추가" : "STAR 스토리 편집")
                    .font(.headline)
                Spacer()
                Toggle("즐겨찾기 고정", isOn: $isPinned)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.caption)
            }

            HStack(spacing: 8) {
                TextField("스토리 제목 (예: 글로벌 결제 지연시간 45% 단축)", text: $title)
                    .textFieldStyle(.roundedBorder)
                Picker("분류", selection: $category) {
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 135)
            }

            HStack(spacing: 8) {
                TextField("회사 / 프로젝트명 (선택)", text: $companyOrProject)
                    .textFieldStyle(.roundedBorder)
                TextField("시기 (예: 2024 Q3)", text: $period)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                TextField("핵심 수치 (예: p99 -45%, 월 $120K 절감)", text: $keyMetrics)
                    .textFieldStyle(.roundedBorder)
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    starField(label: "S · Situation (상황 / 배경)", text: $situation, height: 58)
                    starField(label: "T · Task (내 역할 / 과제 — 선택)", text: $task, height: 48)
                    starField(label: "A · Action (내가 직접 실행한 핵심 행동)", text: $action, height: 72)
                    starField(label: "R · Result (정량 성과 / 배운 점)", text: $result, height: 60)
                    starField(label: "English 30s Pitch (영어 요약 스크립트 — 선택)", text: $englishPitch, height: 62)
                }
            }
            .frame(height: 360)

            TextField("태그 (쉼표 구분: latency, leadership, conflict, scale)", text: $tagsText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("스토리 뱅크에 저장") {
                    let tags = tagsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let saved = StoryBankItem(
                        id: initial?.id ?? UUID(),
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        category: category,
                        companyOrProject: companyOrProject.trimmingCharacters(in: .whitespacesAndNewlines),
                        period: period.trimmingCharacters(in: .whitespacesAndNewlines),
                        situation: situation.trimmingCharacters(in: .whitespacesAndNewlines),
                        task: task.trimmingCharacters(in: .whitespacesAndNewlines),
                        action: action.trimmingCharacters(in: .whitespacesAndNewlines),
                        result: result.trimmingCharacters(in: .whitespacesAndNewlines),
                        keyMetrics: keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines),
                        englishPitch: englishPitch.trimmingCharacters(in: .whitespacesAndNewlines),
                        tags: tags,
                        isPinned: isPinned,
                        createdAt: initial?.createdAt ?? Date(),
                        updatedAt: Date(),
                        useCount: initial?.useCount ?? 0,
                        sourceConversationTitle: initial?.sourceConversationTitle
                    )
                    onSave(saved)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 620)
    }

    @ViewBuilder
    private func starField(label: String, text: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(6)
                .frame(height: height)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
        }
    }
}
