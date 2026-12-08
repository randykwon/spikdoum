import SwiftUI
import AppKit

enum AppPerspective: String, CaseIterable, Identifiable, Codable, Sendable {
    static let storageKey = "appPerspectiveV1"

    case standard
    case presentation
    case meeting
    case learning
    case interview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "기본"
        case .presentation: return "프레젠테이션"
        case .meeting: return "미팅"
        case .learning: return "온라인 교육"
        case .interview: return "인터뷰"
        }
    }

    var icon: String {
        switch self {
        case .standard: return "rectangle.3.group"
        case .presentation: return "play.rectangle.on.rectangle"
        case .meeting: return "person.2.wave.2"
        case .learning: return "graduationcap"
        case .interview: return "briefcase.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .standard: return .accentColor
        case .presentation: return .purple
        case .meeting: return .teal
        case .learning: return .indigo
        case .interview: return .orange
        }
    }

    var subtitle: String {
        switch self {
        case .standard: return "실시간 다국어 통번역 · 코치 · 요약"
        case .presentation: return "발표 타이머 · 큐카드 · 체크리스트 · Q&A"
        case .meeting: return "마이크 + Mac 양방향 · 구간 요약 · 코치"
        case .learning: return "Mac 소리 자막 · 키워드 단어장 · 복습 요약"
        case .interview: return "면접관 질문 자동 감지 · STAR 답변 코치 · 경험 카드 · 역질문"
        }
    }

    /// Recommended audio routing applied only when switching while NOT currently listening.
    var recommendedAudio: (includeSystem: Bool, systemOnly: Bool)? {
        switch self {
        case .standard: return nil
        case .presentation: return (false, false)
        case .meeting: return (true, false)
        case .learning: return (true, true)
        case .interview: return (true, false)
        }
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let raw = defaults.string(forKey: storageKey),
              let value = Self(rawValue: raw) else {
            return .standard
        }
        return value
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

/// Controls macOS window capture visibility (`NSWindow.sharingType = .none`) so presenter notes,
/// timers, and translations can be hidden during screen sharing.
struct WindowPrivacyController: NSViewRepresentable {
    let hideFromScreenShare: Bool

    final class Coordinator {
        var lastApplied: Bool?
        weak var lastWindow: NSWindow?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        apply(to: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if context.coordinator.lastApplied == hideFromScreenShare,
           let window = nsView.window,
           context.coordinator.lastWindow === window {
            return
        }
        apply(to: nsView, coordinator: context.coordinator)
    }

    private func apply(to view: NSView, coordinator: Coordinator) {
        let hide = hideFromScreenShare
        DispatchQueue.main.async { [weak view, weak coordinator] in
            guard let window = view?.window, let coordinator else { return }
            coordinator.lastWindow = window
            coordinator.lastApplied = hide
            let desired: NSWindow.SharingType = hide ? .none : .readOnly
            if window.sharingType != desired {
                window.sharingType = desired
            }
        }
    }
}
