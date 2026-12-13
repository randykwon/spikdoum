import SwiftUI

struct CueReferencePanel: View {
    typealias Kind = CueCardReadabilityFormatter.ReferenceKind
    let cache: PresentationRenderCache
    let markdown: String
    let current: Int
    @Binding var selection: Kind?
    @State private var query = ""
    @FocusState private var searching: Bool

    struct Page: Identifiable {
        let id: Int
        let title: String
        let entries: [String]
    }

    static func matches(_ lines: [String], kind: Kind, term: String) -> [String] {
        var entries: [String] = []
        for line in lines {
            if kind == .questions, !entries.isEmpty,
               line.range(of: #"(?i)^(?:\*\*)?(?:답변|예상 답변|모범 답변|A|Answer)\s*[.：:]"#, options: .regularExpression) != nil {
                entries[entries.count - 1] += "\n" + line
            } else {
                entries.append(line)
            }
        }
        return term.isEmpty ? entries : entries.filter { $0.localizedStandardContains(term) }
    }

    private var results: [Page] {
        let kind = selection ?? .questions
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var pages: [Page] = []
        for card in cache.cards(for: markdown) {
            let content = cache.formattedCard(for: card, in: markdown)
            let lines = kind == .questions ? content.anticipatedQuestions : content.abbreviations
            let entries = Self.matches(lines, kind: kind, term: term)
            guard !entries.isEmpty else { continue }
            let page = Page(id: card.index, title: card.title, entries: entries)
            if card.index == current { pages.insert(page, at: 0) }
            else { pages.append(page) }
        }
        return pages
    }

    var body: some View {
        let pages = results
        VStack(spacing: 12) {
            HStack {
                Text("큐카드 자료").font(.headline)
                Spacer()
                Button("닫기", systemImage: "xmark.circle.fill") { selection = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
            }
            Picker("자료 유형", selection: $selection) {
                ForEach(Kind.allCases, id: \.self) { kind in
                    Text(kind.rawValue).tag(Optional(kind))
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("전체 페이지에서 검색", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                if !query.isEmpty {
                    Button("검색어 지우기", systemImage: "xmark.circle") {
                        query = ""
                        searching = true
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                }
            }
            .padding(9)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            if pages.isEmpty {
                ContentUnavailableView(query.isEmpty ? "등록된 자료가 없습니다" : "검색 결과가 없습니다",
                                       systemImage: "magnifyingglass")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(pages) { page in
                            Text("\(page.id == current ? "현재 · " : "")\(page.id + 1)쪽  \(page.title)")
                                .font(.subheadline.bold())
                                .foregroundStyle(page.id == current ? Color.accentColor : Color.secondary)
                            ForEach(page.entries.indices, id: \.self) { index in
                                Text(page.entries[index])
                                    .font(.system(size: 16))
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                .id([selection?.rawValue ?? "", query, String(current)])
            }
        }
        .padding(16)
        .onChange(of: selection, initial: true) { _, _ in searching = true }
    }
}
