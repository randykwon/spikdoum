import Foundation
import Testing
@testable import SpikDoum

@Test func quickReloadReadsUpdatedSavedPPTX() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = root.appendingPathComponent("발표 자료.pptx")
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    for directory in ["ppt/slides", "ppt/notesSlides"] {
        try fm.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
    }
    for note in ["첫 번째 대본", "수정된 대본입니다."] {
        let xml = "<root><p><t>\(note)</t></p></root>"
        for entry in ["ppt/slides/slide1.xml", "ppt/notesSlides/notesSlide1.xml"] {
            try Data(xml.utf8).write(to: root.appendingPathComponent(entry))
        }
        let process = Process()
        process.currentDirectoryURL = root
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-r", file.path, "ppt"]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        let result = await PPTSlideSyncMonitor.reloadLinkedDeck(path: file.path, name: nil, page: 1)
        let fetched = try result.get()
        #expect(fetched.snapshot.presentationPath == file.path)
        #expect(fetched.slides.first?.speakerNotes == [note])
        #expect(!fetched.usedLiveMemoryNotes)
    }
    try fm.removeItem(at: file)
    let missing = await PPTSlideSyncMonitor.reloadLinkedDeck(path: file.path, name: nil, page: 1)
    if case .success = missing { Issue.record("Missing PPTX must not fall back to another open deck") }
}
