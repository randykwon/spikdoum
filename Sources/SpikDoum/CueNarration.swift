import SwiftUI
import AVFoundation

enum NarrationLanguage: String, CaseIterable {
    case automatic = "자동"
    case korean = "한국어"
    case english = "English"
}

struct NarrationSentence {
    let text: String
    let locale: String
    let pause: TimeInterval

    static func script(_ content: CueCardFormattedContent, language: NarrationLanguage) -> [Self] {
        let lines = FocusedCueReader.sentences(content.blocks, filter: .all)
        let hints = Dictionary(uniqueKeysWithValues: content.blocks.compactMap { block -> (String, CueCardScriptLanguage)? in
            guard case .cuePoint(_, _, _, let lang) = block.kind else { return nil }
            return (block.id, lang)
        })
        var result: [Self] = []
        var lastBlock: String?
        var lastLocale = language == .english ? "en-US" : "ko-KR"
        for line in lines {
            let text = line.text.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var lang = CueCardReadabilityFormatter.detectScriptLanguage(text)
            if lang == .neutral { lang = hints[line.blockID] ?? .neutral }
            if lang == .neutral, text.range(of: "[가-힣]", options: .regularExpression) != nil { lang = .korean }
            if language == .korean && lang == .english || language == .english && lang == .korean { continue }
            if lang != .neutral { lastLocale = lang == .english ? "en-US" : "ko-KR" }
            let pause = lastBlock == nil ? 0.0 : (lastBlock == line.blockID ? 0.22 : 0.48)
            result.append(Self(text: text, locale: lastLocale, pause: pause))
            lastBlock = line.blockID
        }
        return result
    }
}

@MainActor
private final class PageNarrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var index = 0
    @Published private(set) var paused = false
    @Published var message: String?
    private var engine: AVSpeechSynthesizer?
    private var queue: [AVSpeechUtterance] = []
    var total: Int { queue.count }

    func start(_ content: CueCardFormattedContent, language: NarrationLanguage, speed: Double) {
        stop()
        let script = NarrationSentence.script(content, language: language)
        guard !script.isEmpty else {
            message = "이 페이지에 선택한 언어의 대본이 없습니다. 다른 언어를 선택하세요."
            return
        }
        var voices: [String: AVSpeechSynthesisVoice] = [:]
        for locale in Set(script.map(\.locale)) {
            guard let voice = AVSpeechSynthesisVoice(language: locale) else {
                message = "\(locale) 음성을 사용할 수 없습니다. macOS 시스템 설정에서 음성을 확인하세요."
                return
            }
            voices[locale] = voice
        }
        let synth = AVSpeechSynthesizer()
        engine = synth
        synth.delegate = self
        queue = script.map { sentence in
            let utterance = AVSpeechUtterance(string: sentence.text)
            utterance.voice = voices[sentence.locale]
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(0.94 * speed)
            utterance.preUtteranceDelay = sentence.pause / speed
            return utterance
        }
        index = 1
        for utterance in queue { synth.speak(utterance) }
    }

    func togglePause() {
        guard let engine else { return }
        if paused {
            if engine.continueSpeaking() { paused = false }
        } else if engine.pauseSpeaking(at: .immediate) {
            paused = true
        }
    }

    func stop() {
        engine?.delegate = nil
        engine?.stopSpeaking(at: .immediate)
        engine = nil
        queue.removeAll()
        index = 0
        paused = false
        message = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, engine === synthesizer, queue.indices.contains(index - 1),
                  queue[index - 1] === utterance else { return }
            if index == total { stop() } else { index += 1 }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, engine === synthesizer else { return }
            stop()
        }
    }
}

struct CueNarrationBar: View {
    let content: CueCardFormattedContent
    @StateObject private var narrator = PageNarrator()
    @AppStorage("cueNarrationLanguage") private var language = NarrationLanguage.automatic
    @AppStorage("cueNarrationSpeed") private var speed = 1.0

    var body: some View {
        HStack(spacing: 8) {
            if narrator.index == 0 {
                Button("대본 읽기", systemImage: "speaker.wave.2.fill") {
                    narrator.start(content, language: language, speed: speed)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
            } else {
                Button(narrator.paused ? "계속" : "일시정지", systemImage: narrator.paused ? "play.fill" : "pause.fill") {
                    narrator.togglePause()
                }
                Button("정지", systemImage: "stop.fill") { narrator.stop() }
                    .labelStyle(.iconOnly)
                    .help("낭독 정지")
                Text("\(narrator.index)/\(narrator.total)").monospacedDigit()
            }
            Spacer(minLength: 0)
            Picker("낭독 언어", selection: $language) {
                ForEach(NarrationLanguage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .help("자동은 한영 대본을 순서대로 읽습니다. 언어를 지정하면 해당 언어의 문장만 읽습니다.")
            Picker("낭독 속도", selection: $speed) {
                ForEach([0.8, 0.9, 1.0, 1.1, 1.2], id: \.self) { rate in
                    Text(String(format: "%.1f×", rate)).tag(rate)
                }
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: content.blocks) { _, _ in narrator.stop() }
        .onChange(of: language) { _, _ in narrator.stop() }
        .onChange(of: speed) { _, _ in narrator.stop() }
        .onDisappear { narrator.stop() }
        .alert("대본 읽기", isPresented: Binding(get: { narrator.message != nil }, set: { if !$0 { narrator.message = nil } })) {
            Button("확인") { narrator.message = nil }
        } message: { Text(narrator.message ?? "") }
    }
}
