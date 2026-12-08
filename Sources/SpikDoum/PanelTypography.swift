import SwiftUI

struct PanelTypography: Codable, Equatable {
    var translation: Double = 19
    var advice: Double = 18
    var keywords: Double = 18
    var summary: Double = 16
    var sidebar: Double = 14
    var interviewFeed: Double = 14
    var interviewCoach: Double = 16
    var interviewToolkit: Double = 13

    init(
        translation: Double = 19,
        advice: Double = 18,
        keywords: Double = 18,
        summary: Double = 16,
        sidebar: Double = 14,
        interviewFeed: Double = 14,
        interviewCoach: Double = 16,
        interviewToolkit: Double = 13
    ) {
        self.translation = translation
        self.advice = advice
        self.keywords = keywords
        self.summary = summary
        self.sidebar = sidebar
        self.interviewFeed = interviewFeed
        self.interviewCoach = interviewCoach
        self.interviewToolkit = interviewToolkit
    }

    private enum CodingKeys: String, CodingKey {
        case translation, advice, keywords, summary, sidebar
        case interviewFeed, interviewCoach, interviewToolkit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        translation = try c.decodeIfPresent(Double.self, forKey: .translation) ?? 19
        advice = try c.decodeIfPresent(Double.self, forKey: .advice) ?? 18
        keywords = try c.decodeIfPresent(Double.self, forKey: .keywords) ?? 18
        summary = try c.decodeIfPresent(Double.self, forKey: .summary) ?? 16
        sidebar = try c.decodeIfPresent(Double.self, forKey: .sidebar) ?? 14
        interviewFeed = try c.decodeIfPresent(Double.self, forKey: .interviewFeed) ?? 14
        interviewCoach = try c.decodeIfPresent(Double.self, forKey: .interviewCoach) ?? 16
        interviewToolkit = try c.decodeIfPresent(Double.self, forKey: .interviewToolkit) ?? 13
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "panelTypography"), var value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        for path in paths { value[keyPath: path] = min(40, max(12, value[keyPath: path])) }
        return value
    }
    static let paths: [WritableKeyPath<Self, Double>] = [
        \.translation, \.advice, \.keywords, \.summary, \.sidebar,
        \.interviewFeed, \.interviewCoach, \.interviewToolkit
    ]
    mutating func adjust(by delta: Double) {
        for path in Self.paths { self[keyPath: path] = min(40, max(12, self[keyPath: path] + delta)) }
    }
    func save(defaults: UserDefaults = .standard) { if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "panelTypography") } }
}

struct PanelFontControls: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("패널 글자 크기").font(.headline)
            HStack {
                Button("전체 작게 A−") { adjust(-2) }
                Button("전체 크게 A+") { adjust(2) }
                Spacer()
                Button("기본값") { model.panelTypography = PanelTypography(); model.sttAppearance.fontSize = 20 }
            }
            sizeRow("STT 원문", value: $model.sttAppearance.fontSize, minimum: STTAppearance.minFontSize)
            sizeRow("번역", value: $model.panelTypography.translation)
            sizeRow("답변 · 조언", value: $model.panelTypography.advice)
            sizeRow("키워드", value: $model.panelTypography.keywords)
            sizeRow("전체 · 화자별 요약", value: $model.panelTypography.summary)
            sizeRow("대화 목록", value: $model.panelTypography.sidebar)
            Divider()
            Text("인터뷰 모드").font(.caption.bold()).foregroundStyle(.secondary)
            sizeRow("면접관 대화", value: $model.panelTypography.interviewFeed)
            sizeRow("AI 답변·스크립트", value: $model.panelTypography.interviewCoach)
            sizeRow("내 답변·STAR", value: $model.panelTypography.interviewToolkit)
            Text("슬라이더를 움직이면 즉시 반영되고 다음 실행에도 유지됩니다.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func adjust(_ delta: Double) {
        model.panelTypography.adjust(by: delta)
        model.sttAppearance.fontSize = min(STTAppearance.maxFontSize, max(STTAppearance.minFontSize, model.sttAppearance.fontSize + delta))
    }
    private func sizeRow(_ title: String, value: Binding<Double>, minimum: Double = 12) -> some View {
        HStack {
            Text(title).frame(width: 115, alignment: .leading)
            Slider(value: value, in: minimum...40, step: 1).accessibilityLabel(title + " 글자 크기")
            Text("\(Int(value.wrappedValue))pt").monospacedDigit().frame(width: 42)
        }
    }
}

struct PanelFontButton: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 12...40
    var defaultValue: Double = 16
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Image(systemName: "textformat.size")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("\(title) 글자 크기 (\(Int(value))pt)")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(title) 글자 크기").font(.headline)
                    Spacer()
                    Button("기본값") { value = defaultValue }.controlSize(.small)
                }
                HStack(spacing: 8) {
                    Button("A−") {
                        value = max(range.lowerBound, value - 1)
                    }
                    .controlSize(.small)
                    .disabled(value <= range.lowerBound)
                    Slider(value: $value, in: range, step: 1)
                        .frame(width: 150)
                        .accessibilityLabel(title + " 글자 크기")
                    Button("A+") {
                        value = min(range.upperBound, value + 1)
                    }
                    .controlSize(.small)
                    .disabled(value >= range.upperBound)
                    Text("\(Int(value))pt")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .padding(14)
        }
    }
}

/// Compact inline per-panel font stepper (`− 16pt +`) with a click-to-open slider popover and default reset.
struct PanelInlineFontStepper: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 12...36
    var step: Double = 1
    var defaultValue: Double = 16
    @State private var showingPopover = false

    var body: some View {
        HStack(spacing: 2) {
            Button {
                value = max(range.lowerBound, value - step)
            } label: {
                Image(systemName: "textformat.size.smaller")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 17)
            }
            .buttonStyle(.plain)
            .foregroundStyle(value <= range.lowerBound ? .quaternary : .secondary)
            .disabled(value <= range.lowerBound)
            .help("글자 크기 작게")

            Button {
                showingPopover.toggle()
            } label: {
                Text("\(Int(value))pt")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28)
            }
            .buttonStyle(.plain)
            .help("글자 크기 슬라이더 및 기본값")
            .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(title) 글자 크기").font(.headline)
                        Spacer()
                        Button("기본값") { value = defaultValue }.controlSize(.small)
                    }
                    HStack(spacing: 8) {
                        Button("A−") {
                            value = max(range.lowerBound, value - step)
                        }
                        .controlSize(.small)
                        .disabled(value <= range.lowerBound)
                        Slider(value: $value, in: range, step: step)
                            .frame(width: 150)
                            .accessibilityLabel(title + " 글자 크기")
                        Button("A+") {
                            value = min(range.upperBound, value + step)
                        }
                        .controlSize(.small)
                        .disabled(value >= range.upperBound)
                        Text("\(Int(value))pt")
                            .font(.caption.bold())
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                }
                .padding(14)
            }

            Button {
                value = min(range.upperBound, value + step)
            } label: {
                Image(systemName: "textformat.size.larger")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 17)
            }
            .buttonStyle(.plain)
            .foregroundStyle(value >= range.upperBound ? .quaternary : .secondary)
            .disabled(value >= range.upperBound)
            .help("글자 크기 크게")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .background(Color.secondary.opacity(0.09), in: Capsule())
    }
}

/// Compact inline vertical line-spacing stepper (`↕ − 1.5 +`) matching `PanelInlineFontStepper`,
/// with a popover slider and quick tightness presets (`아주 좁게 / 좁게 / 보통 / 넓게`).
struct PanelInlineLineSpacingStepper: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...12
    var step: Double = 0.5
    var defaultValue: Double = 1.5
    @State private var showingPopover = false

    private var formattedValue: String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }

    var body: some View {
        HStack(spacing: 1) {
            Button {
                value = max(range.lowerBound, ((value - step) * 2).rounded() / 2)
            } label: {
                Image(systemName: "arrow.down.and.line.horizontal.and.arrow.up")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 17)
            }
            .buttonStyle(.plain)
            .foregroundStyle(value <= range.lowerBound ? .quaternary : .secondary)
            .disabled(value <= range.lowerBound)
            .help("문장 세로 간격 좁게")

            Button {
                showingPopover.toggle()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text(formattedValue)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .frame(minWidth: 28)
            }
            .buttonStyle(.plain)
            .help("문장 세로 간격 조절 슬라이더 및 프리셋")
            .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(title) 문장 세로 간격").font(.headline)
                        Spacer()
                        Button("기본값") { value = defaultValue }.controlSize(.small)
                    }
                    HStack(spacing: 8) {
                        Button("−") {
                            value = max(range.lowerBound, ((value - step) * 2).rounded() / 2)
                        }
                        .controlSize(.small)
                        .disabled(value <= range.lowerBound)
                        Slider(value: $value, in: range, step: step)
                            .frame(width: 150)
                            .accessibilityLabel(title + " 문장 세로 간격")
                        Button("+") {
                            value = min(range.upperBound, ((value + step) * 2).rounded() / 2)
                        }
                        .controlSize(.small)
                        .disabled(value >= range.upperBound)
                        Text("\(formattedValue)pt")
                            .font(.caption.bold())
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                    HStack(spacing: 6) {
                        ForEach([("아주 좁게", 0.0), ("좁게", 1.5), ("보통", 3.5), ("넓게", 6.0)], id: \.0) { label, preset in
                            let active = abs(value - preset) < 0.25
                            Button(label) {
                                value = preset
                            }
                            .controlSize(.mini)
                            .buttonStyle(.bordered)
                            .tint(active ? .teal : .secondary)
                        }
                    }
                }
                .padding(14)
            }

            Button {
                value = min(range.upperBound, ((value + step) * 2).rounded() / 2)
            } label: {
                Image(systemName: "arrow.up.and.line.horizontal.and.arrow.down")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 17)
            }
            .buttonStyle(.plain)
            .foregroundStyle(value >= range.upperBound ? .quaternary : .secondary)
            .disabled(value >= range.upperBound)
            .help("문장 세로 간격 넓게")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .background(Color.secondary.opacity(0.09), in: Capsule())
    }
}
