import SwiftUI
import AppKit

/// Right-side live presentation slide screen panel that mirrors the active PowerPoint, Keynote,
/// or browser slide window via ScreenCaptureKit, with built-in slide navigation and window selection.
struct PresentationSlidePreviewPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pptSync: PPTSlideSyncMonitor
    @ObservedObject var capturer: PresentationSlidePreviewCapturer
    let activeCard: PresentationCueCard?
    let totalCards: Int
    let onMoveCard: (Int) -> Void

    private var slideBadgeText: String {
        if let cur = pptSync.currentSlideNumber {
            let total = pptSync.totalSlides.map { "/\($0)" } ?? ""
            return "PPT #\(cur)\(total)"
        }
        if let card = activeCard, totalCards > 0 {
            return "카드 #\(card.index + 1)/\(totalCards)"
        }
        return "슬라이드 대기"
    }

    private var activeSourceTitle: String {
        if let win = capturer.activeWindow {
            return win.displayLabel
        }
        if let deck = pptSync.presentationName, !deck.isEmpty {
            return deck
        }
        return "자동 감지 (PPT · Keynote)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top source selector & live status bar
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(capturer.latestImage != nil ? Color.green : (capturer.permissionDenied ? Color.red : Color.orange))
                        .frame(width: 7, height: 7)
                    Text(capturer.latestImage != nil ? "LIVE" : "대기")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(capturer.latestImage != nil ? .green : .orange)
                }
                .padding(.horizontal, 6).padding(.vertical, 2.5)
                .background((capturer.latestImage != nil ? Color.green : Color.orange).opacity(0.12), in: Capsule())

                Text(slideBadgeText)
                    .font(.caption2.bold().monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(Color.indigo.opacity(0.12), in: Capsule())
                    .foregroundStyle(.indigo)

                Menu {
                    Button {
                        capturer.selectWindow(nil)
                    } label: {
                        if capturer.manualWindowID == nil {
                            Label("자동 감지 (PowerPoint · Keynote 우선)", systemImage: "checkmark")
                        } else {
                            Text("자동 감지 (PowerPoint · Keynote 우선)")
                        }
                    }

                    if !capturer.availableWindows.isEmpty {
                        Divider()
                        Section("열려 있는 창 선택") {
                            ForEach(capturer.availableWindows.prefix(16)) { win in
                                Button {
                                    capturer.selectWindow(win.id)
                                } label: {
                                    if capturer.manualWindowID == win.id {
                                        Label(win.displayLabel, systemImage: "checkmark")
                                    } else {
                                        Text(win.displayLabel)
                                    }
                                }
                            }
                        }
                    }

                    Divider()
                    Button {
                        Task {
                            model.syncSlidePreviewDeckHints()
                            await capturer.refreshWindowListNow()
                        }
                    } label: {
                        Label("창 목록 새로고침", systemImage: "arrow.clockwise")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "macwindow")
                            .font(.caption2)
                        Text(activeSourceTitle)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.10), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("실시간으로 미리 볼 발표 슬라이드 창 선택 (기본: PowerPoint / Keynote 자동 감지)")

                Button {
                    Task {
                        model.syncSlidePreviewDeckHints()
                        await capturer.captureOnce(forceRefreshWindowList: true)
                    }
                } label: {
                    if capturer.isCapturing && capturer.latestImage == nil {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("발표 슬라이드 화면 지금 새로고침")

                if pptSync.connectedApp != nil {
                    Button {
                        pptSync.perform(.bringToFront)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(pptSync.isSendingCommand)
                    .help("PowerPoint / Keynote 창 앞으로 가져오기")
                }
            }

            // Main Live Slide Screen Viewport
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black.opacity(capturer.latestImage != nil ? 0.90 : 0.06))

                if let image = capturer.latestImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(6)
                } else if capturer.permissionDenied {
                    permissionEmptyState
                } else {
                    waitingEmptyState
                }

                // Subtle bottom-right live window badge on the canvas
                if let image = capturer.latestImage {
                    let _ = image
                    VStack {
                        Spacer()
                        HStack {
                            if pptSync.isSlideShowRunning {
                                Label("슬라이드 쇼 진행 중", systemImage: "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(.black.opacity(0.62), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            if let updated = capturer.lastUpdatedAt {
                                Text(updated.formatted(.dateTime.hour().minute().second()))
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.black.opacity(0.55), in: Capsule())
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        (capturer.latestImage != nil ? Color.indigo : Color.secondary).opacity(0.24),
                        lineWidth: 1
                    )
            )

            // Compact Slide Navigation & Show Controls
            HStack(spacing: 6) {
                Button {
                    navigateSlide(delta: -1)
                } label: {
                    Label("이전", systemImage: "chevron.left")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .disabled(pptSync.isSendingCommand)
                .help("이전 슬라이드로 이동")

                if let card = activeCard {
                    Text("#\(card.index + 1) \(card.title)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    Spacer(minLength: 4)
                }

                Button {
                    navigateSlide(delta: 1)
                } label: {
                    Label("다음", systemImage: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .disabled(pptSync.isSendingCommand)
                .help("다음 슬라이드로 이동")

                if pptSync.connectedApp != nil {
                    Divider().frame(height: 14)

                    if pptSync.isSlideShowRunning {
                        Button {
                            pptSync.perform(.toggleBlackScreen)
                            capturer.triggerImmediateRefresh()
                        } label: {
                            Image(systemName: pptSync.screenMode == .black ? "rectangle.fill" : "rectangle")
                                .font(.caption2)
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                        .disabled(pptSync.isSendingCommand)
                        .help("블랙 화면 전환")

                        Button {
                            pptSync.perform(.endShow)
                            capturer.triggerImmediateRefresh()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.caption2)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .disabled(pptSync.isSendingCommand)
                        .help("슬라이드 쇼 종료")
                    } else {
                        Button {
                            pptSync.perform(.startShowFromCurrent(pptSync.slideShowMode))
                            capturer.triggerImmediateRefresh()
                        } label: {
                            Label("쇼 시작", systemImage: "play.rectangle.fill")
                                .font(.caption2.weight(.semibold))
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .disabled(pptSync.isSendingCommand)
                        .help("현재 슬라이드부터 PowerPoint 쇼 시작")
                    }
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.indigo.opacity(0.18), lineWidth: 1))
        .onAppear {
            model.startPresentationSlidePreview()
        }
    }

    private var permissionEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.dashed.badge.record")
                .font(.system(size: 28))
                .foregroundStyle(.orange)
            Text("화면 기록 권한이 필요합니다")
                .font(.subheadline.bold())
            Text("PowerPoint · Keynote 발표 슬라이드 화면을 실시간으로 표시하려면 macOS ‘화면 및 시스템 오디오 녹음’ 권한을 허용해주세요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            HStack(spacing: 8) {
                Link("시스템 설정 열기", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                Button("다시 확인") {
                    Task {
                        model.syncSlidePreviewDeckHints()
                        await capturer.captureOnce(forceRefreshWindowList: true)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(18)
    }

    private var waitingEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.rectangle.on.rectangle")
                .font(.system(size: 28))
                .foregroundStyle(.indigo)
            Text("발표 슬라이드 창을 찾는 중")
                .font(.subheadline.bold())
            Text("PowerPoint, Keynote, 또는 브라우저 슬라이드 창을 열어두면 자동으로 실시간 슬라이드 화면이 표시됩니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)

            if let card = activeCard {
                let previewLines = CueCardReadabilityFormatter.format(card).slidePreviewNotes
                VStack(alignment: .leading, spacing: 4) {
                    Text("#\(card.index + 1) \(card.title)")
                        .font(.caption.bold())
                        .foregroundStyle(.indigo)
                    if !previewLines.isEmpty {
                        ForEach(Array(previewLines.prefix(3).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: 300, alignment: .leading)
                .background(Color.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 8) {
                Button {
                    Task {
                        model.syncSlidePreviewDeckHints()
                        await capturer.captureOnce(forceRefreshWindowList: true)
                    }
                } label: {
                    Label("창 다시 찾기", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if pptSync.connectedApp != nil && !pptSync.isSlideShowRunning {
                    Button {
                        pptSync.perform(.startShowFromCurrent(pptSync.slideShowMode))
                        capturer.triggerImmediateRefresh()
                    } label: {
                        Label("PPT 쇼 시작", systemImage: "play.rectangle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                }
            }
        }
        .padding(18)
    }

    private func navigateSlide(delta: Int) {
        if pptSync.connectedApp != nil {
            pptSync.perform(delta < 0 ? .previousSlide : .nextSlide)
            capturer.triggerImmediateRefresh()
        } else {
            onMoveCard(delta)
            capturer.triggerImmediateRefresh()
        }
    }
}
