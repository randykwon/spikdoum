import SwiftUI

struct CueReferencePanel: View {
    typealias Kind = CueCardReadabilityFormatter.ReferenceKind
    let cache: PresentationRenderCache
    let markdown: String
    let current: Int
    @Binding var selection: Kind?
    var detach: ((Kind, String) -> Void)? = nil
    @State var query = ""
    @AppStorage("floatingReferenceFont") private var referenceSize = 16.0
    @AppStorage("floatingReferenceOpacity") private var opacity = 0.92
    @State private var adjusting = false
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
        VStack(spacing: detach == nil ? 7 : 12) {
            HStack {
                if let detach {
                    Text("큐카드 자료").font(.headline)
                    Spacer()
                    Button("플로팅 자료", systemImage: "pip.enter") {
                        detach(selection ?? .questions, query)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                } else {
                    Label("큐카드 자료", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 24)
                        .overlay(PanelDragArea())
                        .help("드래그해서 자료 창 이동")
                    Button { referenceSize = max(12, referenceSize - 1) } label: {
                        Image(systemName: "textformat.size.smaller")
                    }.buttonStyle(.plain).help("글자 작게")
                    Button { referenceSize = min(28, referenceSize + 1) } label: {
                        Image(systemName: "textformat.size.larger")
                    }.buttonStyle(.plain).help("글자 크게")
                    Button { adjusting.toggle() } label: {
                        Image(systemName: "circle.lefthalf.filled")
                    }.buttonStyle(.plain).help("배경 투명도")
                }
                Button("닫기", systemImage: "xmark.circle.fill") { selection = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
            }
            if adjusting {
                HStack {
                    Text("투명도 \(Int(((1 - opacity) * 100).rounded()))%").monospacedDigit()
                    Slider(value: Binding(get: { 1 - opacity }, set: { opacity = 1 - ($0 * 100).rounded() / 100 }), in: 0...1)
                    Button("완료") { adjusting = false }
                }
                .controlSize(.small)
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
                                    .font(.system(size: detach == nil ? referenceSize : 16))
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(detach == nil ? Color.white.opacity(0.09) : Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                .id([selection?.rawValue ?? "", query, String(current)])
            }
        }
        .padding(detach == nil ? 10 : 16)
        .background(Color(red: 0.055, green: 0.074, blue: 0.115).opacity(detach == nil ? opacity : 0),
                    in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: selection, initial: true) { _, _ in searching = true }
    }
}
