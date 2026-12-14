import Testing
@testable import SpikDoum
@Test func headsetConversationCombinesBothSourcesWithoutRepeats() {
    var state = DuplexTranscript()
    _ = state.update(source: "마이크", text: "Hello")
    _ = state.update(source: "Mac 재생음", text: "Hi")
    let combined = state.update(source: "마이크", text: "Hello there")
    #expect(combined.contains("[마이크] Hello"))
    #expect(combined.contains("[Mac 재생음] Hi"))
    #expect(state.update(source: "마이크", text: "Hello there") == combined)
    let corrected = state.update(source: "Mac 재생음", text: "Hi, how are you?")
    #expect(corrected.contains("how are you?"))
    #expect(!corrected.contains("[Mac 재생음] Hi\n[Mac 재생음] Hi"))
}

@Test func duplexAppendKeepsSourceOffsetsAcrossCorrectionsAndComposedCharacters() {
    var state = DuplexTranscript()
    _ = state.update(source: "mic", text: "가")
    _ = state.update(source: "mac", text: "Hello")
    #expect(state.update(source: "mic", text: "가나다") == "[mic] 가\n[mac] Hello\n[mic] 나다")
    #expect(state.latestPart(for: "mic")?.start == 1)
    #expect(state.update(source: "mic", text: "가나") == "[mic] 가\n[mac] Hello\n[mic] 나")
    #expect(state.update(source: "mic", text: "가나다") == "[mic] 가\n[mac] Hello\n[mic] 나다")
    #expect(state.update(source: "mac", text: "") == "[mic] 가\n[mic] 나다")
    _ = state.update(source: "mac", text: "e")
    #expect(state.update(source: "mac", text: "e\u{301}").hasSuffix("[mac] é"))
}
