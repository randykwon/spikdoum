import SwiftUI

enum SlidePageMove {
    case first, previous, middle, next, last

    func destination(from index: Int, count: Int) -> Int? {
        guard (0..<count).contains(index) else { return nil }
        let target: Int
        switch self {
        case .first: target = 0
        case .previous: target = index - 1
        case .middle: target = (count - 1) / 2
        case .next: target = index + 1
        case .last: target = count - 1
        }
        return target != index && (0..<count).contains(target) ? target : nil
    }
}

/// A deliberately hidden pointer must stay hidden for the rest of this show.
struct SlidePointerRestore {
    private var handled = false

    mutating func shouldRestore(showing: Bool, busy: Bool, canConfirmEnd: Bool) -> Bool {
        guard showing else {
            // Without sync, re-scanning the same window briefly clears its ID.
            if canConfirmEnd { handled = false }
            return false
        }
        guard !handled, !busy else { return false }
        handled = true
        return true
    }
}

struct SlideCueControls: View {
    let controller: SlideCueOverlay
    let positions: CueReadingPositions
    @ObservedObject var model: AppModel
    @ObservedObject var sync: PPTSlideSyncMonitor
    @AppStorage("presentationCueCardLanguageFilterV1") private var language = CueCardLanguageFilter.all.rawValue

    @AppStorage(SlideCueAppearance.badgeKey) private var badgeTransparency = SlideCueAppearance.badgeDefault
    @State private var pointerRestore = SlidePointerRestore()
    @State private var showAppearance = false
    @State private var confirmingReset = false

    private struct Page: Equatable {
        let card: PresentationCueCard?
        let count: Int
        let language: String
        let preferred: String
        let deckPath: String?
    }

    private var powerPointShow: String? {
        let ppt = PPTProviderApp.powerPoint
        if sync.isEnabled, sync.connectedApp == ppt.rawValue {
            return sync.isSlideShowRunning ? ppt.bundleIdentifier : nil
        }
        // Direct presentation can also run without the PowerPoint sync service.
        guard let id = controller.activeID, let title = controller.windows.first(where: { $0.id == id })?.title.lowercased(),
              title.contains("slide show") || title.contains("slideshow") || title.contains("슬라이드 쇼")
        else { return nil }
        return ppt.bundleIdentifier
    }

    var body: some View {
        let session = model.activePresentation
        let cards = model.presentationRenderCache.cards(for: session.notesMarkdown)
        let index = min(max(0, session.activeCardIndex), max(0, cards.count - 1))
        let page = Page(card: cards.indices.contains(index) ? cards[index] : nil, count: cards.count,
                        language: language, preferred: model.sourceLanguageSpec?.code ?? model.lastFixedLanguage, deckPath: session.linkedDeckPath)
        let count = controller.items.filter { controller.checked.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("슬라이드 직접 발표", systemImage: "scope")
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 24)
                    .overlay(PanelDragArea())
                if powerPointShow != nil {
                    Button { sync.perform(.togglePointer) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "cursorarrow")
                            Text(sync.pointerVisible.map { $0 ? "ON" : "OFF" } ?? "포인터")
                        }
                        .foregroundStyle(sync.pointerVisible == false ? Color.orange : Color.mint)
                    }
                    .controlSize(.small)
                    .disabled(sync.isSendingCommand)
                    .help("PowerPoint 슬라이드 쇼 포인터 표시 또는 숨기기")
                }
                Button("투명도 설정", systemImage: "slider.horizontal.3") { showAppearance.toggle() }
                    .labelStyle(.iconOnly)
                    .help("번호 버튼과 문구 박스 투명도 설정")
                    .popover(isPresented: $showAppearance) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("직접 발표 · 배경 투명도").font(.headline)
                            SlideCueAppearanceControls()
                        }
                        .padding(16)
                        .frame(width: 310)
                    }
                Button("닫기", systemImage: "xmark.circle.fill") { controller.close() }
                    .labelStyle(.iconOnly)
            }
            HStack {
                Button(sync.isEnabled ? "PPT 연동 중" : "PPT 연동 켜기") {
                    if sync.isEnabled { sync.refreshNow() } else { sync.setEnabled(true) }
                }
                Menu("대상 창") {
                    Button("PowerPoint 자동 선택") { controller.autoSelect() }
                    ForEach(controller.windows, id: \.id) { window in
                        Button((controller.activeID == window.id ? "✓ " : "") +
                               "\(window.title.isEmpty ? "PowerPoint" : window.title) · \(window.width)×\(window.height)") {
                            controller.reload(window: window.id)
                        }
                    }
                    Divider()
                    ForEach(NSScreen.screens, id: \.self) { screen in
                        Button("수동 화면 · \(screen.localizedName)") { controller.useScreen(screen) }
                    }
                }
                .fixedSize()
                Spacer()
                Button("다시 인식", systemImage: "arrow.clockwise") { controller.reload() }
            }
            .controlSize(.small)
            HStack {
                Text(controller.status).lineLimit(1).help(controller.status)
                Spacer(minLength: 2)
                if sync.isSendingCommand {
                    ProgressView().controlSize(.small)
                } else if !sync.isEnabled || !sync.autoSyncCueCardsToPPT || sync.connectedApp == nil {
                    Text("큐카드만 이동").foregroundStyle(.orange).fixedSize()
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            if let error = sync.lastControlError {
                Button { sync.lastControlError = nil } label: {
                    Label(error, systemImage: "xmark.circle").lineLimit(2)
                }
                .buttonStyle(.plain).font(.caption).foregroundStyle(.orange).help(error)
            }
            if let placing = controller.placing {
                HStack {
                    Text("\(placing + 1)번 위치를 슬라이드에서 클릭하세요.").foregroundStyle(.mint)
                    Spacer()
                    Button("취소") { controller.redraw() }
                }
            } else {
                Text("↑ 이전 · ↓ 다음 · Space 체크 · ⇧드래그 위치 이동")
                    .font(.caption).foregroundStyle(.mint)
            }
            HStack {
                Text(page.card?.title ?? "큐카드 없음").font(.headline).lineLimit(1)
                Spacer()
                Text("\(count)/\(controller.items.count) 완료").monospacedDigit().foregroundStyle(.mint)
            }
            ProgressView(value: Double(count), total: Double(max(1, controller.items.count))).tint(.mint)
            if controller.items.isEmpty {
                Text("해당 페이지에 발표 문장이 없습니다.").frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, item in
                                row(index, item).id(index)
                            }
                        }
                    }
                    .onChange(of: controller.current) { _, index in proxy.scrollTo(index, anchor: .center) }
                    .onChange(of: page) { _, _ in proxy.scrollTo(controller.current, anchor: .top) }
                }
            }
            HStack(spacing: 6) {
                pageButton("‹ 이전 페이지", .previous, index, cards.count)
                Spacer(minLength: 0)
                Text("\(cards.isEmpty ? 0 : index + 1) / \(cards.count)").monospacedDigit().bold()
                Spacer(minLength: 0)
                pageButton("다음 페이지 ›", .next, index, cards.count)
                    .buttonStyle(.borderedProminent)
            }
            HStack(spacing: 4) {
                pageButton("처음", .first, index, cards.count)
                pageButton("중간", .middle, index, cards.count)
                pageButton("끝", .last, index, cards.count)
                Spacer(minLength: 0)
                Button("현재 리셋") {
                    controller.resetPage(model: model, positions: positions)
                }
                .disabled(cards.isEmpty)
                Button("모두 리셋") { confirmingReset = true }
                    .disabled(cards.isEmpty || model.current?.archivedAt != nil)
                    .help("현재 발표의 모든 페이지에서 완료 체크와 읽기 위치 초기화")
                    .popover(isPresented: $confirmingReset) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("모든 페이지를 리셋할까요?").font(.headline)
                            Text("완료 체크를 지우고 각 페이지의 첫 문장으로 돌아갑니다. 현재 슬라이드와 저장한 번호 위치는 유지됩니다.")
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Spacer()
                                Button("취소") { confirmingReset = false }
                                Button("모두 리셋", role: .destructive) {
                                    confirmingReset = false
                                    controller.resetAll(model: model, positions: positions)
                                }
                            }
                        }
                        .padding(14)
                        .frame(width: 270)
                    }
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            Text("전체 화면 공유 시 표시될 수 있습니다. PPT 창만 공유하세요.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.97), in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .allowsWindowActivationEvents()
        .background {
            if controller.visible && !controller.items.isEmpty && !showAppearance && !confirmingReset {
                OverlayArrowKeys(slideShowApp: powerPointShow, keySet: .direct) { [weak controller] direction in
                    controller?.handleShortcut(direction)
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: powerPointShow != nil, initial: true) { _, _ in restorePointerIfNeeded() }
        .onChange(of: sync.isSendingCommand) { _, busy in
            if !busy { restorePointerIfNeeded() }
        }
        .onChange(of: badgeTransparency, initial: true) { _, value in
            controller.applyBadgeTransparency(value)
        }
        .onChange(of: page, initial: true) { _, newPage in
            confirmingReset = false
            guard let card = newPage.card else { controller.load(page: 0, items: [], positions: positions); return }
            let content = model.presentationRenderCache.formattedCard(for: card, in: session.notesMarkdown)
            var filter = CueCardLanguageFilter(rawValue: newPage.language) ?? .all
            if !content.isBilingual { filter = .all }
            else if filter == .all { filter = newPage.preferred.hasPrefix("ko") ? .korean : .english }
            controller.load(page: card.index, pageCount: newPage.count, items: SlideCueItem.items(card: card, content: content, filter: filter),
                            positions: positions, card: card.id, filter: filter)
        }
    }

    private func restorePointerIfNeeded() {
        guard controller.visible else { return }
        let ended = sync.isEnabled && sync.connectedApp == PPTProviderApp.powerPoint.rawValue && !sync.isSlideShowRunning
        if pointerRestore.shouldRestore(showing: powerPointShow != nil, busy: sync.isSendingCommand, canConfirmEnd: ended) {
            sync.perform(.restorePointer)
        }
    }

    private func pageButton(_ title: String, _ move: SlidePageMove, _ index: Int, _ count: Int) -> some View {
        SlidePageButton(title: title, move: move, index: index, count: count, model: model, sync: sync)
    }

    private func row(_ index: Int, _ item: SlideCueItem) -> some View {
        let done = controller.checked.contains(item.id)
        let manual = controller.pins[item.id] != nil
        return HStack(alignment: .top, spacing: 8) {
            Button { controller.check(index) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(done ? Color.green : .secondary)
            }
            .buttonStyle(.plain)
            .help("완료 표시 또는 취소")
            Button { controller.select(index) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1). \(item.text)").font(.system(size: 15, weight: .medium))
                    if let hint = item.koreanText ?? item.hint { Text(hint).foregroundStyle(.secondary) }
                    Text(manual ? "직접 지정" : controller.matches[index].map { "자동 · \($0.text)" } ?? "왼쪽 상단 배치")
                        .font(.caption).foregroundStyle(manual || controller.matches[index] != nil ? Color.mint : .orange)
                        .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            VStack {
                Button("위치") { controller.beginPlacement(index) }
                    .disabled(controller.activeID == nil && !controller.manualScreen)
                if manual {
                    Button("해제") { controller.setPin(index, point: nil) }
                        .help("수동 위치를 지우고 자동 연결로 복원")
                }
            }.controlSize(.small)
        }
        .padding(8)
        .background(controller.current == index ? Color.teal.opacity(0.28) : Color.white.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SlidePageButton: View {
    let title: String
    let move: SlidePageMove
    let index: Int
    let count: Int
    let model: AppModel
    @ObservedObject var sync: PPTSlideSyncMonitor
    var besideBadge = false

    var body: some View {
        let target = move.destination(from: index, count: count)
        let linked = sync.isEnabled && sync.autoSyncCueCardsToPPT && sync.connectedApp != nil
        Button {
            guard let target, model.activePresentation.activeCardIndex == index else { return }
            if linked {
                sync.perform(.goToSlide(target + 1))
            } else {
                model.updatePresentation { $0.activeCardIndex = target }
            }
        } label: {
            if besideBadge {
                Label(title, systemImage: "arrow.right.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0.02, green: 0.39, blue: 0.42), in: Capsule())
                    .contentShape(Capsule())
            } else {
                Text(title)
            }
        }
        .disabled(target == nil || (linked && sync.isSendingCommand))
        .help(target.map { "\(linked ? "PPT와 큐카드" : "큐카드만") \($0 + 1)페이지로 이동" } ?? title)
    }
}
