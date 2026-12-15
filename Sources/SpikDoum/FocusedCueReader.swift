import SwiftUI
import NaturalLanguage

struct FocusedCueReader: View {
    let content: CueCardFormattedContent
    let filter: CueCardLanguageFilter
    let coverage: CueCardCoverageSummary?
    let fontSize: CGFloat
    // Subscribe here so a sentence step does not invalidate the whole presentation workspace.
    @ObservedObject var positions: CueReadingPositions
    @Binding var position: Int
    let nextTitle: String?
    var overlayVisible = false
    var directVisible = false
    @State private var lines: [Line] = []

    struct Line {
        let text: String
        let blockID: String
        let hint: String?
    }

    static func contextRange(position: Int, count: Int) -> Range<Int> {
        guard (0..<count).contains(position) else { return 0..<0 }
        return max(0, position - 3)..<min(count, position + 6)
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
                let context = Self.contextRange(position: position, count: lines.count)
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
                    Button(overlayVisible && !directVisible ? "이전 ←" : "이전 ↑") { step(-1) }.disabled(position == 0)
                    Button(directVisible ? "다음 ↓" : "다음 ␣") { step(1) }
                        .buttonStyle(.borderedProminent)
                        .disabled(position + 1 == lines.count)
                }
                if lines.count > 1 {
                    sentenceNavigation
                }
                ScrollViewReader { proxy in
                  ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(context.lowerBound..<position, id: \.self) { index in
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
                            ForEach((position + 1)..<context.upperBound, id: \.self) { index in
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
        .background(ReadingSpaceShortcut(enabled: !lines.isEmpty, handlesSpace: !directVisible, previous: (overlayVisible || directVisible) ? nil : { step(-1) }) { step(1) })
        .onChange(of: content.blocks, initial: true) { _, blocks in
            lines = Self.sentences(blocks, filter: filter)
            position = min(position, max(0, lines.count - 1))
        }
    }

    private var sentenceNavigation: some View {
        let last = lines.count - 1
        return HStack(spacing: 8) {
            Slider(value: Binding(
                get: { Double(position) },
                set: { position = min(last, max(0, Int($0.rounded()))) }
            ), in: 0...Double(last))
            .tint(.purple)
            .accessibilityLabel("문장 위치")
            .accessibilityValue("전체 \(lines.count)문장 중 \(position + 1)번째")
            .help("클릭하거나 드래그해 원하는 문장으로 이동")

            ControlGroup {
                jumpButton("처음", to: 0)
                if last > 1 {
                    jumpButton("중간", to: last / 2)
                }
                jumpButton("끝", to: last)
            }
            .fixedSize()
        }
    }

    private func jumpButton(_ title: String, to index: Int) -> some View {
        Button(title) { position = index }
            .disabled(position == index)
            .help("\(index + 1)번째 문장으로 이동")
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
