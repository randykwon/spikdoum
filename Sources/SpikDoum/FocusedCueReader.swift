import SwiftUI
import NaturalLanguage

struct FocusedCueReader: View {
    let content: CueCardFormattedContent
    let filter: CueCardLanguageFilter
    let coverage: CueCardCoverageSummary?
    let fontSize: CGFloat
    @Binding var position: Int
    let nextTitle: String?
    @State private var lines: [Line] = []

    struct Line {
        let text: String
        let blockID: String
        let hint: String?
    }

    static func sentences(_ blocks: [CueCardDisplayBlock], filter: CueCardLanguageFilter) -> [Line] {
        let tokenizer = NLTokenizer(unit: .sentence)
        let cues = blocks.filter(\.isCuePoint)
        // Interleaved scripts may put either language first. Do not pair sectioned scripts by position.
        func language(_ block: CueCardDisplayBlock) -> CueCardScriptLanguage {
            if case .cuePoint(_, _, _, let lang) = block.kind { return lang }
            return .neutral
        }
        let paired = cues.count.isMultiple(of: 2) && stride(from: 0, to: cues.count, by: 2).allSatisfy {
            Set([language(cues[$0]), language(cues[$0 + 1])]) == [.korean, .english]
                && cues[$0 + 1].sourceLineIndex == (cues[$0].sourceLineIndex ?? -2) + 1
        }
        return cues.enumerated().flatMap { index, cue -> [Line] in
            let lang = language(cue)
            guard !(filter == .english && lang == .korean || filter == .korean && lang == .english),
                  let text = cue.plainSpokenText, !text.isEmpty else { return [] }
            let hint = paired && filter != .all ? cues[index ^ 1].plainSpokenText : nil
            tokenizer.string = text
            let ranges = tokenizer.tokens(for: text.startIndex..<text.endIndex)
            return (ranges.isEmpty ? [text.startIndex..<text.endIndex] : ranges).map {
                Line(text: String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines), blockID: cue.id, hint: hint)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if lines.indices.contains(position) {
                let line = lines[position]
                HStack {
                    Text("지금 문장").font(.headline)
                    Menu {
                        ForEach(lines.indices, id: \.self) { index in
                            Button("\(index + 1). \(lines[index].text.prefix(55))") { position = index }
                        }
                    } label: {
                        Text("\(position + 1) / \(lines.count)").monospacedDigit()
                    }
                    .fixedSize()
                    .help("읽을 문장으로 바로 이동")
                    if coverage?.byBlockID[line.blockID]?.status == .mentioned {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("언급 완료")
                    }
                    Spacer()
                    Button("이전 ↑") { step(-1) }.disabled(position == 0)
                    Button("다음 ␣") { step(1) }
                        .buttonStyle(.borderedProminent)
                        .disabled(position + 1 == lines.count)
                }
                ProgressView(value: Double(position + 1), total: Double(lines.count))
                    .tint(.purple)
                ScrollViewReader { proxy in
                  ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(max(0, position - 3)..<position, id: \.self) { index in
                            contextLine(index, previous: true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                        if let hint = line.hint {
                            Text(hint).font(.system(size: max(15, fontSize))).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Text(line.text).font(.system(size: max(30, fontSize * 1.85), weight: .semibold))
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(Color.purple.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .id("current-cue")
                        if position + 1 < lines.count {
                            Divider()
                            ForEach((position + 1)..<min(lines.count, position + 6), id: \.self) { index in
                                contextLine(index, previous: false)
                            }
                        } else if let nextTitle {
                            Label("다음 카드 →  \(nextTitle)", systemImage: "rectangle.stack")
                                .font(.headline)
                        } else {
                            Label("마지막 문장", systemImage: "flag.checkered")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                  }
                  .onChange(of: position, initial: true) { _, _ in
                      proxy.scrollTo("current-cue", anchor: UnitPoint(x: 0.5, y: 0.32))
                  }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ReadingSpaceShortcut(enabled: !lines.isEmpty, previous: { step(-1) }) { step(1) })
        .onChange(of: content.blocks, initial: true) { _, blocks in
            lines = Self.sentences(blocks, filter: filter)
            position = min(position, max(0, lines.count - 1))
        }
    }

    private func contextLine(_ index: Int, previous: Bool) -> some View {
        Button {
            position = index
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 24, alignment: .trailing)
                Text(lines[index].text)
                    .font(.system(size: previous ? max(15, fontSize * 0.9) : max(18, fontSize * 1.1),
                                  weight: index == position + 1 ? .semibold : .regular))
                    .foregroundStyle(previous ? Color.secondary : Color.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("이 문장으로 이동")
    }

    private func step(_ offset: Int) {
        position = min(max(0, lines.count - 1), max(0, position + offset))
    }
}
