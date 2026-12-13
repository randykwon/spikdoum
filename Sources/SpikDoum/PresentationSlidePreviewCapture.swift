import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Pure, unit-testable ranking algorithm that picks the best live presentation slide window
/// (prioritizing PowerPoint/Keynote Slide Show windows, then matching deck documents, then browser slides).
enum PresentationSlideWindowSelector {
    static func preferredWindow(
        from windows: [ShareableWindowInfo],
        connectedApp: String?,
        presentationName: String?,
        linkedDeckName: String?,
        manualWindowID: CGWindowID?
    ) -> ShareableWindowInfo? {
        if let manualWindowID,
           let pinned = windows.first(where: { $0.id == manualWindowID }) {
            return pinned
        }
        guard !windows.isEmpty else { return nil }
        return windows.max { lhs, rhs in
            let lScore = score(lhs, connectedApp: connectedApp, presentationName: presentationName, linkedDeckName: linkedDeckName)
            let rScore = score(rhs, connectedApp: connectedApp, presentationName: presentationName, linkedDeckName: linkedDeckName)
            if lScore != rScore { return lScore < rScore }
            return (lhs.width * lhs.height) < (rhs.width * rhs.height)
        }
    }

    static func sortedCandidates(
        from windows: [ShareableWindowInfo],
        connectedApp: String?,
        presentationName: String?,
        linkedDeckName: String?
    ) -> [ShareableWindowInfo] {
        windows.sorted { lhs, rhs in
            let lScore = score(lhs, connectedApp: connectedApp, presentationName: presentationName, linkedDeckName: linkedDeckName)
            let rScore = score(rhs, connectedApp: connectedApp, presentationName: presentationName, linkedDeckName: linkedDeckName)
            if lScore != rScore { return lScore > rScore }
            return (lhs.width * lhs.height) > (rhs.width * rhs.height)
        }
    }

    static func score(
        _ win: ShareableWindowInfo,
        connectedApp: String?,
        presentationName: String?,
        linkedDeckName: String?
    ) -> Int {
        let appLower = win.appName.lowercased()
        let bundleLower = win.bundleID.lowercased()
        let titleLower = win.title.lowercased()
        var points = 0

        let isPowerPoint = bundleLower.contains("powerpoint") || appLower.contains("powerpoint")
        let isKeynote = bundleLower.contains("keynote") || appLower.contains("keynote")
        let isBrowser = ["chrome", "safari", "arc", "edge", "firefox", "brave", "whale"]
            .contains(where: { bundleLower.contains($0) || appLower.contains($0) })
        let isPreview = bundleLower.contains("preview") || appLower.contains("미리보기") || appLower.contains("preview")

        if isPowerPoint { points += 500 }
        else if isKeynote { points += 480 }
        else if isBrowser { points += 120 }
        else if isPreview { points += 110 }

        if let connected = connectedApp?.lowercased(), !connected.isEmpty {
            if appLower.contains(connected) || bundleLower.contains(connected) {
                points += 180
            }
        }

        let isPresenterView = titleLower.contains("presenter view")
            || titleLower.contains("발표자 도구")
            || titleLower.contains("발표자 화면")
            || titleLower.contains("발표자 디스플레이")
        let isSlideShow = titleLower.contains("slide show")
            || titleLower.contains("slideshow")
            || titleLower.contains("슬라이드 쇼")
            || titleLower.contains("재생 중")

        if isSlideShow && !isPresenterView {
            points += 450
        } else if isPresenterView {
            points -= 260
        }

        // Match open deck filename stem (without extension) in window title.
        let deckStems: [String] = [presentationName, linkedDeckName].compactMap { raw in
            guard let raw else { return nil }
            let stem = URL(fileURLWithPath: raw).deletingPathExtension().lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return stem.count >= 2 ? stem : nil
        }
        if deckStems.contains(where: { titleLower.contains($0) }) {
            points += 240
        }

        // Web slide decks & PDFs in browsers.
        let webSlideHints = ["google slides", "slides", "canva", "figma", "pitch", "prezi", "miro", "powerpoint", "keynote", ".pdf", "프레젠테이션"]
        if (isBrowser || isPreview) && webSlideHints.contains(where: { titleLower.contains($0) }) {
            points += 220
        }

        // Prefer wide 16:9 / 4:3 slide aspect ratios over narrow helper/inspector windows.
        let aspect = win.height > 0 ? Double(win.width) / Double(win.height) : 0
        if aspect >= 1.2 && aspect <= 2.2 {
            points += 40
        }
        if win.width >= 640 && win.height >= 360 {
            points += 30
        }

        return points
    }
}

/// Continuously captures the active presentation slide window (PowerPoint, Keynote, Google Slides, PDF, etc.)
/// silently via ScreenCaptureKit so presenters can view their live slide inside SpikDoum's right-side panel
/// without stealing focus or flashing the screen.
@MainActor
final class PresentationSlidePreviewCapturer: ObservableObject {
    @Published private(set) var availableWindows: [ShareableWindowInfo] = []
    @Published var manualWindowID: CGWindowID? = nil
    @Published private(set) var activeWindow: ShareableWindowInfo? = nil
    @Published private(set) var latestImage: NSImage? = nil
    @Published private(set) var lastUpdatedAt: Date? = nil
    @Published private(set) var isCapturing = false
    @Published var lastError: String? = nil
    @Published var permissionDenied = false

    private var refreshTask: Task<Void, Never>?
    private var immediateRefreshTask: Task<Void, Never>?
    private var activeRequest: UUID?
    private var lastWindowListRefreshAt: Date = .distantPast
    private var lastFrameFingerprint: UInt64? = nil
    private var lastCapturedWindowID: CGWindowID? = nil
    private var cachedWindows: [SCWindow] = []
    private var lastSlideChangeHint: (connectedApp: String?, presentationName: String?, linkedDeckName: String?) = (nil, nil, nil)

    var isRunning: Bool {
        refreshTask != nil
    }

    func updateDeckHints(connectedApp: String?, presentationName: String?, linkedDeckName: String?) {
        lastSlideChangeHint = (connectedApp, presentationName, linkedDeckName)
    }

    func selectWindow(_ id: CGWindowID?) {
        invalidateCapture()
        manualWindowID = id
        lastWindowListRefreshAt = .distantPast
        lastFrameFingerprint = nil
        immediateRefreshTask = Task { [weak self] in
            await self?.captureOnce(forceRefreshWindowList: true)
        }
    }

    func startLivePreview(intervalMilliseconds: Int = 1800) {
        guard refreshTask == nil else {
            triggerImmediateRefresh()
            return
        }
        if lastError != nil { lastError = nil }
        refreshTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                await self.captureOnce(forceRefreshWindowList: tick == 0 || tick % 5 == 0)
                tick += 1
                try? await Task.sleep(for: .milliseconds(max(900, intervalMilliseconds)))
            }
        }
    }

    func stopLivePreview() {
        refreshTask?.cancel()
        refreshTask = nil
        invalidateCapture()
    }

    private func invalidateCapture() {
        activeRequest = nil
        if isCapturing { isCapturing = false }
        immediateRefreshTask?.cancel()
        immediateRefreshTask = nil
    }

    /// Triggers a quick capture right after a slide navigation command so slide transitions appear immediately.
    func triggerImmediateRefresh() {
        guard refreshTask != nil else { return }
        immediateRefreshTask?.cancel()
        immediateRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            await self?.captureOnce(forceRefreshWindowList: true)
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await self?.captureOnce(forceRefreshWindowList: false)
        }
    }

    func refreshWindowListNow() async {
        lastFrameFingerprint = nil
        await captureOnce(forceRefreshWindowList: true)
    }

    // Hash every channel off the main actor. Regular sample strides can miss
    // entire color channels or a small annotation on an otherwise static slide.
    nonisolated static func quickFrameFingerprint(of cgImage: CGImage) -> UInt64? {
        guard let data = cgImage.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        var hash = Hasher()
        hash.combine(cgImage.width)
        hash.combine(cgImage.height)
        hash.combine(bytes: UnsafeRawBufferPointer(start: bytes, count: CFDataGetLength(data)))
        return UInt64(truncatingIfNeeded: hash.finalize())
    }

    func captureOnce(forceRefreshWindowList: Bool = false) async {
        guard !Task.isCancelled, activeRequest == nil else { return }
        let request = UUID()
        activeRequest = request
        let showSpinner = (latestImage == nil)
        if showSpinner && !isCapturing { isCapturing = true }
        defer {
            if activeRequest == request {
                activeRequest = nil
                if isCapturing { isCapturing = false }
            }
        }

        let needsListRefresh = forceRefreshWindowList
            || cachedWindows.isEmpty
            || Date().timeIntervalSince(lastWindowListRefreshAt) >= 8.0

        do {
            if needsListRefresh {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard activeRequest == request, !Task.isCancelled else { return }
                let ownBundle = Bundle.main.bundleIdentifier ?? "dev.spikdoum.app"
                let ignoredBundles: Set<String> = [
                    ownBundle,
                    "com.apple.dock",
                    "com.apple.WindowManager",
                    "com.apple.controlcenter",
                    "com.apple.notificationcenterui",
                    "com.apple.SystemUIServer"
                ]

                let filteredSC: [SCWindow] = content.windows.filter { win in
                    guard let app = win.owningApplication else { return false }
                    if ignoredBundles.contains(app.bundleIdentifier) { return false }
                    let w = Int(win.frame.width.rounded())
                    let h = Int(win.frame.height.rounded())
                    guard w >= 280, h >= 180 else { return false }
                    let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !appName.isEmpty else { return false }
                    let title = (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let bid = app.bundleIdentifier.lowercased()
                    let isKnownDeckApp = bid.contains("powerpoint")
                        || bid.contains("keynote")
                        || bid.contains("chrome")
                        || bid.contains("safari")
                        || bid.contains("arc")
                        || bid.contains("edge")
                        || bid.contains("firefox")
                        || bid.contains("preview")
                    if title.isEmpty && !isKnownDeckApp { return false }
                    return true
                }

                cachedWindows = filteredSC
                lastWindowListRefreshAt = Date()

                let mapped = filteredSC.map { win in
                    ShareableWindowInfo(
                        id: win.windowID,
                        appName: win.owningApplication?.applicationName ?? "",
                        bundleID: win.owningApplication?.bundleIdentifier ?? "",
                        title: (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        width: Int(win.frame.width.rounded()),
                        height: Int(win.frame.height.rounded())
                    )
                }

                let sorted = PresentationSlideWindowSelector.sortedCandidates(
                    from: mapped,
                    connectedApp: lastSlideChangeHint.connectedApp,
                    presentationName: lastSlideChangeHint.presentationName,
                    linkedDeckName: lastSlideChangeHint.linkedDeckName
                )
                if availableWindows != sorted {
                    availableWindows = sorted
                }

                if let pinned = manualWindowID, !availableWindows.contains(where: { $0.id == pinned }) {
                    manualWindowID = nil
                }
            }

            if permissionDenied { permissionDenied = false }

            guard let chosenInfo = PresentationSlideWindowSelector.preferredWindow(
                from: availableWindows,
                connectedApp: lastSlideChangeHint.connectedApp,
                presentationName: lastSlideChangeHint.presentationName,
                linkedDeckName: lastSlideChangeHint.linkedDeckName,
                manualWindowID: manualWindowID
            ),
            let scWindow = cachedWindows.first(where: { $0.windowID == chosenInfo.id }) else {
                if activeWindow != nil { activeWindow = nil }
                if lastError != nil { lastError = nil }
                return
            }

            if activeWindow != chosenInfo {
                activeWindow = chosenInfo
            }

            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let config = SCStreamConfiguration()
            let rawW = max(320, Int(scWindow.frame.width * 1.25))
            let rawH = max(180, Int(scWindow.frame.height * 1.25))
            let maxWidth = 960
            if rawW > maxWidth {
                let scale = Double(maxWidth) / Double(rawW)
                config.width = maxWidth
                config.height = max(180, Int((Double(rawH) * scale).rounded()))
            } else {
                config.width = rawW
                config.height = rawH
            }
            config.showsCursor = false
            config.scalesToFit = true

            let captured: (image: CGImage, fingerprint: UInt64?) = try await Task.detached(priority: .utility) {
                let cgImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                let fp = PresentationSlidePreviewCapturer.quickFrameFingerprint(of: cgImage)
                return (cgImage, fp)
            }.value

            guard activeRequest == request, !Task.isCancelled else { return }
            // Skip allocating NSImage and redrawing SwiftUI when slide pixels did not change!
            if lastCapturedWindowID == chosenInfo.id,
               let prevFP = lastFrameFingerprint,
               prevFP == captured.fingerprint,
               latestImage != nil {
                if lastError != nil { lastError = nil }
                return
            }

            lastCapturedWindowID = chosenInfo.id
            lastFrameFingerprint = captured.fingerprint
            latestImage = NSImage(
                cgImage: captured.image,
                size: NSSize(width: captured.image.width, height: captured.image.height)
            )
            lastUpdatedAt = Date()
            if lastError != nil { lastError = nil }
        } catch {
            guard activeRequest == request, !Task.isCancelled else { return }
            let desc = error.localizedDescription
            let lower = desc.lowercased()
            if !CGPreflightScreenCaptureAccess()
                || lower.contains("declined")
                || lower.contains("permission")
                || lower.contains("not authorized")
                || lower.contains("tcc") {
                if !permissionDenied { permissionDenied = true }
                let msg = "화면 기록 권한이 필요합니다. 시스템 설정에서 SpikDoum 권한을 허용해주세요."
                if lastError != msg { lastError = msg }
            } else {
                // Window might have just closed or transitioned (e.g. entering/exiting PowerPoint Slide Show); force re-scan next tick.
                lastWindowListRefreshAt = .distantPast
                lastFrameFingerprint = nil
                if lastError != desc { lastError = desc }
            }
        }
    }
}
