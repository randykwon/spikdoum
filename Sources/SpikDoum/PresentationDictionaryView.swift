import SwiftUI
import AppKit

/// Dictionary-style quick lookup panel inside Presentation Mode for instant access to
/// high-frequency seminar & video meeting verbs, core sentences, and related expressions.
struct PresentationDictionaryView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: PresentationDictionaryStore

    @State private var searchQuery = ""
    @State private var selectedSituation: DictionarySituation? = nil
    @State private var favoritesOnly = false
    @State private var expandedIDs: Set<String> = []
    @State private var copiedKey: String? = nil
    @State private var showingAddForm = false
    @State private var newTerm = ""
    @State private var newMeaning = ""
    @State private var newUsageNote = ""
    @State private var newSituation: DictionarySituation = .qaResponse
    @State private var newExamplesText = ""
    @State private var newRelatedText = ""

    init(model: AppModel) {
        self.model = model
        self.store = model.presentationDictionary
    }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredEntries: [PresentationDictionaryEntry] {
        PresentationDictionarySearch.filter(
            entries: store.allEntries,
            query: trimmedQuery,
            situation: selectedSituation,
            favoritesOnly: favoritesOnly,
            favoriteIDs: store.favoriteIDs
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Label("발표 표현 사전", systemImage: "book.closed.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.indigo)
                Text("\(filteredEntries.count)/\(store.allEntries.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if expandedIDs.count == filteredEntries.count {
                            expandedIDs.removeAll()
                        } else {
                            expandedIDs = Set(filteredEntries.map(\.id))
                        }
                    }
                } label: {
                    Text(expandedIDs.count == filteredEntries.count && !filteredEntries.isEmpty ? "모두 접기" : "모두 펼치기")
                        .font(.caption2)
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showingAddForm.toggle()
                    }
                } label: {
                    Label("용어 추가", systemImage: showingAddForm ? "minus.circle" : "plus.circle")
                }
                .controlSize(.mini)
            }

            // Instant Dictionary Search Box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("동사·뜻·상황 검색 (예: pull up, 끊김, 자료, wrap up, 채팅…)", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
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
            .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))

            // Situation Filter Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterChip(
                        title: "전체",
                        icon: nil,
                        isSelected: selectedSituation == nil && !favoritesOnly,
                        tint: .indigo
                    ) {
                        selectedSituation = nil
                        favoritesOnly = false
                    }
                    filterChip(
                        title: store.favoriteIDs.isEmpty ? "즐겨찾기" : "즐겨찾기 (\(store.favoriteIDs.count))",
                        icon: "star.fill",
                        isSelected: favoritesOnly,
                        tint: .orange
                    ) {
                        favoritesOnly.toggle()
                        if favoritesOnly { selectedSituation = nil }
                    }
                    ForEach(DictionarySituation.allCases) { sit in
                        filterChip(
                            title: sit.title,
                            icon: sit.icon,
                            isSelected: selectedSituation == sit && !favoritesOnly,
                            tint: .indigo
                        ) {
                            favoritesOnly = false
                            selectedSituation = (selectedSituation == sit) ? nil : sit
                        }
                    }
                }
            }

            // Quick Headword Index Strip (1-click jump/expand)
            if trimmedQuery.isEmpty && !filteredEntries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(filteredEntries) { entry in
                            let isOpen = expandedIDs.contains(entry.id)
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    if isOpen {
                                        expandedIDs.remove(entry.id)
                                    } else {
                                        expandedIDs = [entry.id]
                                    }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    if let num = entry.number {
                                        Text("\(num).")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(isOpen ? .white.opacity(0.85) : .secondary)
                                    }
                                    Text(entry.shortChip)
                                        .font(.caption2.weight(isOpen ? .bold : .medium))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    isOpen ? Color.purple : Color.indigo.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .foregroundStyle(isOpen ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if showingAddForm {
                addCustomEntryForm
            }

            // Dictionary Entries List
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if filteredEntries.isEmpty {
                            VStack(spacing: 6) {
                                Text(favoritesOnly ? "즐겨찾기한 표현이 아직 없습니다. 카드의 ★ 버튼을 눌러 자주 쓰는 표현을 고정해 보세요." : "‘\(trimmedQuery)’와 일치하는 표현이 없습니다.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if !searchQuery.isEmpty || selectedSituation != nil || favoritesOnly {
                                    Button("필터 초기화") {
                                        searchQuery = ""
                                        selectedSituation = nil
                                        favoritesOnly = false
                                    }
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.top, 8)
                        }

                        ForEach(filteredEntries) { entry in
                            entryCard(entry)
                                .id(entry.id)
                        }

                        // Source Attribution Footer
                        if trimmedQuery.isEmpty && !favoritesOnly {
                            HStack(spacing: 6) {
                                Image(systemName: "play.rectangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.red.opacity(0.8))
                                Text("출처: 구슬쌤 · 화상 미팅·세미나 핵심 동사 11개")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let url = URL(string: PresentationDictionaryCatalog.sourceURL) {
                                    Link("영상 보기", destination: url)
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                    .padding(.bottom, 6)
                }
                .onChange(of: expandedIDs) { _, newValue in
                    if newValue.count == 1, let target = newValue.first {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Entry Card

    private func entryCard(_ entry: PresentationDictionaryEntry) -> some View {
        let isExpanded = !trimmedQuery.isEmpty || expandedIDs.contains(entry.id)
        let isStarred = store.isFavorite(entry.id)

        return VStack(alignment: .leading, spacing: 7) {
            // Headword Row (tap to expand/collapse)
            HStack(alignment: .top, spacing: 7) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if expandedIDs.contains(entry.id) {
                            expandedIDs.remove(entry.id)
                        } else {
                            expandedIDs.insert(entry.id)
                        }
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let num = entry.number {
                            Text("\(num)")
                                .font(.caption2.bold().monospacedDigit())
                                .frame(width: 18, height: 18)
                                .background(Color.indigo.opacity(0.14), in: Circle())
                                .foregroundStyle(.indigo)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.term)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text(entry.situation.title)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.indigo.opacity(0.10), in: Capsule())
                                    .foregroundStyle(.indigo)
                                if entry.isCustom {
                                    Text("내 사전")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.purple.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.purple)
                                }
                            }
                            Text(entry.meaning)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary.opacity(0.85))
                            if !entry.usageNote.isEmpty {
                                Text(entry.usageNote)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Button {
                        store.toggleFavorite(entry.id)
                    } label: {
                        Image(systemName: isStarred ? "star.fill" : "star")
                            .font(.caption)
                            .foregroundStyle(isStarred ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(isStarred ? "즐겨찾기 해제" : "즐겨찾기 고정")

                    if entry.isCustom {
                        Button {
                            store.removeCustomEntry(entry.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("사용자 표현 삭제")
                    }

                    if trimmedQuery.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                if expandedIDs.contains(entry.id) {
                                    expandedIDs.remove(entry.id)
                                } else {
                                    expandedIDs.insert(entry.id)
                                }
                            }
                        } label: {
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Preview of first example when collapsed
            if !isExpanded, let firstExample = entry.examples.first {
                HStack(spacing: 6) {
                    Text("“\(firstExample)”")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text("예문 \(entry.examples.count)\(entry.related.isEmpty ? "" : " · 관련 \(entry.related.count)")")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.indigo.opacity(0.85))
                }
                .padding(.leading, entry.number != nil ? 24 : 0)
            }

            // Expanded Body: Core Sentences + Related Expressions
            if isExpanded {
                if !entry.examples.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("핵심 문장")
                            .font(.caption2.bold())
                            .foregroundStyle(.indigo)
                        ForEach(Array(entry.examples.enumerated()), id: \.offset) { idx, example in
                            let key = "\(entry.id)-ex-\(idx)"
                            let speakable = PresentationDictionarySearch.speakableText(from: example)
                            HStack(alignment: .top, spacing: 6) {
                                Text("•")
                                    .font(.caption.bold())
                                    .foregroundStyle(.indigo)
                                Text(example)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 5) {
                                    Button {
                                        copyText(speakable, key: key)
                                    } label: {
                                        Image(systemName: copiedKey == key ? "checkmark" : "doc.on.doc")
                                            .font(.caption2)
                                            .foregroundStyle(copiedKey == key ? .green : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("문장 복사")

                                    Button {
                                        model.addCustomPhrase(
                                            category: entry.situation.signpostCategory,
                                            text: speakable,
                                            meaning: "\(entry.term) · \(entry.meaning)"
                                        )
                                        model.presetNotice = "내 전환구에 저장했습니다: \(speakable)"
                                    } label: {
                                        Image(systemName: "plus.circle")
                                            .font(.caption2)
                                            .foregroundStyle(.purple)
                                    }
                                    .buttonStyle(.plain)
                                    .help("내 전환구에 추가")
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.indigo.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }

                if !entry.related.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("함께 알아둘 표현")
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                        ForEach(entry.related) { rel in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(rel.term)
                                        .font(.caption.bold())
                                        .foregroundStyle(.teal)
                                        .textSelection(.enabled)
                                    if !rel.meaning.isEmpty {
                                        Text(rel.meaning)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 4)
                                    let relKey = "\(entry.id)-rel-\(rel.id)"
                                    Button {
                                        copyText(rel.term, key: relKey)
                                    } label: {
                                        Image(systemName: copiedKey == relKey ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 10))
                                            .foregroundStyle(copiedKey == relKey ? .green : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("표현 복사")
                                }
                                ForEach(Array(rel.examples.enumerated()), id: \.offset) { exIdx, relExample in
                                    let relExKey = "\(entry.id)-rel-\(rel.id)-\(exIdx)"
                                    HStack(alignment: .top, spacing: 5) {
                                        Text("예)")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.teal.opacity(0.85))
                                        Text(relExample)
                                            .font(.caption2.weight(.medium))
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Button {
                                            copyText(relExample, key: relExKey)
                                        } label: {
                                            Image(systemName: copiedKey == relExKey ? "checkmark" : "doc.on.doc")
                                                .font(.system(size: 10))
                                                .foregroundStyle(copiedKey == relExKey ? .green : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("예문 복사")
                                    }
                                    .padding(.leading, 8)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(isStarred ? Color.orange.opacity(0.06) : Color.secondary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(isExpanded ? Color.indigo.opacity(0.28) : Color.clear, lineWidth: 1)
        )
    }

    // MARK: - Add Custom Entry Form

    private var addCustomEntryForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("핵심 동사/표현 (예: touch base)", text: $newTerm)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Picker("상황", selection: $newSituation) {
                    ForEach(DictionarySituation.allCases) { sit in
                        Text(sit.title).tag(sit)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 105)
            }
            TextField("뜻 (예: 간단히 연락해 상황을 확인하다)", text: $newMeaning)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            TextField("사용 상황 메모 (선택)", text: $newUsageNote)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            TextField("핵심 문장 (줄바꿈으로 여러 문장 입력)", text: $newExamplesText, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            TextField("함께 알아둘 표현 (선택 · 예: follow up: 후속 조치하다)", text: $newRelatedText, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            HStack {
                Spacer()
                Button("취소") {
                    showingAddForm = false
                }
                .controlSize(.small)
                Button("사전에 저장") {
                    store.addCustomEntry(
                        term: newTerm,
                        meaning: newMeaning,
                        usageNote: newUsageNote,
                        situation: newSituation,
                        examplesText: newExamplesText,
                        relatedText: newRelatedText
                    )
                    newTerm = ""
                    newMeaning = ""
                    newUsageNote = ""
                    newExamplesText = ""
                    newRelatedText = ""
                    showingAddForm = false
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(8)
        .background(Color.indigo.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Helpers

    private func filterChip(title: String, icon: String?, isSelected: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9))
                }
                Text(title)
                    .font(.caption2.weight(isSelected ? .bold : .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? tint : Color.secondary.opacity(0.10), in: Capsule())
            .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private func copyText(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKey = key
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copiedKey == key { copiedKey = nil }
        }
    }
}
