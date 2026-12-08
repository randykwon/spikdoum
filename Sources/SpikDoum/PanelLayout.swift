import SwiftUI
import UniformTypeIdentifiers

enum WorkspacePanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case stt
    case translation
    case coach
    case summaryScript

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .stt: return "mic.fill"
        case .translation: return "character.bubble"
        case .coach: return "sparkles"
        case .summaryScript: return "doc.text"
        }
    }

    func title(in ui: ResolvedUILanguage) -> String {
        switch self {
        case .stt: return L10n.t("panel.stt", lang: ui)
        case .translation: return L10n.t("panel.translation", lang: ui)
        case .coach: return L10n.t("panel.coach", lang: ui)
        case .summaryScript: return L10n.t("panel.summaryScriptToggle", lang: ui)
        }
    }
}

enum HideablePanel: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case stt
    case translation
    case coach
    case summary
    case script

    var id: String { rawValue }
}

enum LinkedPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case main
    case coach
    case summary

    var id: String { rawValue }
}

enum DockDropPlacement: String, Equatable, Sendable {
    case above
    case below
    case swap
}

/// Generic 2D column-stack layout (`columns[colIdx][rowIdx]`) supporting up/down/left/right
/// movement, vertical stacking / horizontal column splitting, and 3-zone drag-and-drop.
struct DockColumnLayout<Panel: Hashable & Codable & Sendable>: Codable, Equatable, Sendable {
    var columns: [[Panel]]

    init(columns: [[Panel]]) {
        self.columns = columns.filter { !$0.isEmpty }
    }

    static func normalized(
        _ columns: [[Panel]],
        allPanels: [Panel],
        defaultColumns: [[Panel]]
    ) -> DockColumnLayout<Panel> {
        var seen = Set<Panel>()
        var cleaned: [[Panel]] = []
        for col in columns {
            let unique = col.filter { allPanels.contains($0) && seen.insert($0).inserted }
            if !unique.isEmpty { cleaned.append(unique) }
        }
        // Append any newly introduced / missing panels according to defaultColumns grouping.
        for defaultCol in defaultColumns {
            let missing = defaultCol.filter { allPanels.contains($0) && seen.insert($0).inserted }
            if !missing.isEmpty { cleaned.append(missing) }
        }
        for panel in allPanels where seen.insert(panel).inserted {
            cleaned.append([panel])
        }
        return DockColumnLayout(columns: cleaned)
    }

    func visibleColumns(including visible: Set<Panel>) -> [[Panel]] {
        columns.compactMap { col in
            let kept = col.filter { visible.contains($0) }
            return kept.isEmpty ? nil : kept
        }
    }

    func visiblePosition(of panel: Panel, visible: Set<Panel>) -> (col: Int, row: Int, colCount: Int, rowCount: Int)? {
        let visCols = visibleColumns(including: visible)
        for (cIdx, col) in visCols.enumerated() {
            if let rIdx = col.firstIndex(of: panel) {
                return (cIdx, rIdx, visCols.count, col.count)
            }
        }
        return nil
    }

    func canMoveUp(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.row > 0
    }

    func canMoveDown(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.row < pos.rowCount - 1
    }

    func canMoveLeft(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.col > 0 || pos.rowCount > 1
    }

    func canMoveRight(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.col < pos.colCount - 1 || pos.rowCount > 1
    }

    func isStacked(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.rowCount > 1
    }

    func canToggleStack(_ panel: Panel, visible: Set<Panel>) -> Bool {
        guard let pos = visiblePosition(of: panel, visible: visible) else { return false }
        return pos.rowCount > 1 || pos.colCount > 1
    }

    private func rawLocation(of panel: Panel) -> (col: Int, row: Int)? {
        for (cIdx, col) in columns.enumerated() {
            if let rIdx = col.firstIndex(of: panel) {
                return (cIdx, rIdx)
            }
        }
        return nil
    }

    private mutating func pruneEmptyColumns() {
        columns.removeAll { $0.isEmpty }
    }

    mutating func moveUp(_ panel: Panel, visible: Set<Panel>) {
        let visCols = visibleColumns(including: visible)
        guard let pos = visiblePosition(of: panel, visible: visible), pos.row > 0 else { return }
        let neighbor = visCols[pos.col][pos.row - 1]
        guard let a = rawLocation(of: panel), let b = rawLocation(of: neighbor), a.col == b.col else { return }
        columns[a.col].swapAt(a.row, b.row)
    }

    mutating func moveDown(_ panel: Panel, visible: Set<Panel>) {
        let visCols = visibleColumns(including: visible)
        guard let pos = visiblePosition(of: panel, visible: visible), pos.row < pos.rowCount - 1 else { return }
        let neighbor = visCols[pos.col][pos.row + 1]
        guard let a = rawLocation(of: panel), let b = rawLocation(of: neighbor), a.col == b.col else { return }
        columns[a.col].swapAt(a.row, b.row)
    }

    mutating func moveLeft(_ panel: Panel, visible: Set<Panel>) {
        let visCols = visibleColumns(including: visible)
        guard let pos = visiblePosition(of: panel, visible: visible),
              let raw = rawLocation(of: panel) else { return }

        if pos.rowCount > 1 {
            // Panel is stacked vertically: move into the column to the left, or pop out as new far-left column.
            columns[raw.col].remove(at: raw.row)
            if pos.col > 0, let anchor = visCols[pos.col - 1].first, let leftRaw = rawLocation(of: anchor) {
                columns[leftRaw.col].append(panel)
            } else {
                columns.insert([panel], at: 0)
            }
            pruneEmptyColumns()
        } else if pos.col > 0, let anchor = visCols[pos.col - 1].first, let leftRaw = rawLocation(of: anchor) {
            // Standalone column: swap horizontally with the visible column immediately to the left.
            columns.swapAt(raw.col, leftRaw.col)
        }
    }

    mutating func moveRight(_ panel: Panel, visible: Set<Panel>) {
        let visCols = visibleColumns(including: visible)
        guard let pos = visiblePosition(of: panel, visible: visible),
              let raw = rawLocation(of: panel) else { return }

        if pos.rowCount > 1 {
            // Panel is stacked vertically: move into the column to the right, or pop out as new far-right column.
            columns[raw.col].remove(at: raw.row)
            if pos.col < pos.colCount - 1, let anchor = visCols[pos.col + 1].first, let rightRaw = rawLocation(of: anchor) {
                columns[rightRaw.col].append(panel)
            } else {
                columns.append([panel])
            }
            pruneEmptyColumns()
        } else if pos.col < pos.colCount - 1, let anchor = visCols[pos.col + 1].first, let rightRaw = rawLocation(of: anchor) {
            // Standalone column: swap horizontally with the visible column immediately to the right.
            columns.swapAt(raw.col, rightRaw.col)
        }
    }

    /// Toggles between stacking vertically with an adjacent column and splitting out into its own column.
    mutating func toggleStackOrSplit(_ panel: Panel, visible: Set<Panel>) {
        let visCols = visibleColumns(including: visible)
        guard let pos = visiblePosition(of: panel, visible: visible),
              let raw = rawLocation(of: panel) else { return }

        if pos.rowCount > 1 {
            columns[raw.col].remove(at: raw.row)
            let insertAt = min(columns.count, raw.col + 1)
            columns.insert([panel], at: insertAt)
            pruneEmptyColumns()
        } else if pos.colCount > 1 {
            let targetVisCol = pos.col < pos.colCount - 1 ? pos.col + 1 : pos.col - 1
            guard let anchor = visCols[targetVisCol].first,
                  let targetRaw = rawLocation(of: anchor),
                  targetRaw.col != raw.col else { return }
            columns[raw.col].remove(at: raw.row)
            if pos.col < targetVisCol {
                columns[targetRaw.col].insert(panel, at: 0)
            } else {
                columns[targetRaw.col].append(panel)
            }
            pruneEmptyColumns()
        }
    }

    /// Handles 3-zone drag-and-drop: swap in place, stack directly above target, or stack directly below target.
    mutating func drop(_ source: Panel, onto target: Panel, placement: DockDropPlacement) {
        guard source != target,
              let src = rawLocation(of: source),
              let dst = rawLocation(of: target) else { return }

        switch placement {
        case .swap:
            if src.col == dst.col {
                columns[src.col].swapAt(src.row, dst.row)
            } else {
                let tmp = columns[src.col][src.row]
                columns[src.col][src.row] = columns[dst.col][dst.row]
                columns[dst.col][dst.row] = tmp
            }
        case .above, .below:
            columns[src.col].remove(at: src.row)
            pruneEmptyColumns()
            guard let refreshedDst = rawLocation(of: target) else {
                columns.append([source])
                return
            }
            let insertRow = placement == .above ? refreshedDst.row : refreshedDst.row + 1
            columns[refreshedDst.col].insert(source, at: min(insertRow, columns[refreshedDst.col].count))
        }
    }
}

enum PresentationPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case flowMap
    case cueCards
    case liveSTT
    case tools
    case slidePreview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flowMap: return "발표 플로우"
        case .cueCards: return "발표 큐카드"
        case .liveSTT: return "실시간 STT 자막 · 역번역"
        case .tools: return "발표 보조 도구"
        case .slidePreview: return "발표 슬라이드 화면"
        }
    }

    var icon: String {
        switch self {
        case .flowMap: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .cueCards: return "rectangle.stack"
        case .liveSTT: return "waveform"
        case .tools: return "checklist"
        case .slidePreview: return "play.rectangle.on.rectangle.fill"
        }
    }

    static let defaultColumns: [[Self]] = [[.flowMap], [.cueCards], [.liveSTT, .tools], [.slidePreview]]
}

enum PresentationQAPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case cueCards
    case qaTranslation
    case qaCoach

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cueCards: return "발표 큐카드"
        case .qaTranslation: return "Q&A 실시간 번역"
        case .qaCoach: return "Q&A AI 답변 코치"
        }
    }

    var icon: String {
        switch self {
        case .cueCards: return "rectangle.stack"
        case .qaTranslation: return "character.bubble"
        case .qaCoach: return "sparkles"
        }
    }

    static let defaultColumns: [[Self]] = [[.cueCards], [.qaTranslation, .qaCoach]]
}

enum InterviewPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case liveFeed
    case answerCoach
    case toolkit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liveFeed: return "실시간 면접관 질문 · 자막"
        case .answerCoach: return "AI 답변 어시스턴트"
        case .toolkit: return "STAR 경험 카드 · 역질문"
        }
    }

    var icon: String {
        switch self {
        case .liveFeed: return "waveform.badge.mic"
        case .answerCoach: return "sparkles"
        case .toolkit: return "star.square.on.square"
        }
    }

    static let defaultColumns: [[Self]] = [[.liveFeed], [.answerCoach], [.toolkit]]
}

enum LinkedDockPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case main
    case coach
    case summary
    case script
    case learningCaptures
    case questionNotes

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .main: return "rectangle.split.2x1"
        case .coach: return "sparkles"
        case .summary: return "text.alignleft"
        case .script: return "doc.text"
        case .learningCaptures: return "camera.viewfinder"
        case .questionNotes: return "pin.fill"
        }
    }

    func title(in ui: ResolvedUILanguage) -> String {
        switch self {
        case .main: return L10n.t("view.linked", lang: ui)
        case .coach: return L10n.t("panel.coach", lang: ui)
        case .summary: return L10n.t("panel.summary", lang: ui)
        case .script: return L10n.t("panel.fullScript", lang: ui)
        case .learningCaptures: return "강의 화면 기록"
        case .questionNotes: return "질문기록"
        }
    }

    static let defaultColumns: [[Self]] = [[.main], [.coach], [.summary, .script], [.learningCaptures], [.questionNotes]]
}

enum SplitDockPanelKind: String, CaseIterable, Codable, Identifiable, Equatable, Hashable, Sendable {
    case stt
    case translation
    case coach
    case summary
    case script
    case learningCaptures
    case questionNotes

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .stt: return "mic.fill"
        case .translation: return "character.bubble"
        case .coach: return "sparkles"
        case .summary: return "text.alignleft"
        case .script: return "doc.text"
        case .learningCaptures: return "camera.viewfinder"
        case .questionNotes: return "pin.fill"
        }
    }

    func title(in ui: ResolvedUILanguage) -> String {
        switch self {
        case .stt: return L10n.t("panel.stt", lang: ui)
        case .translation: return L10n.t("panel.translation", lang: ui)
        case .coach: return L10n.t("panel.coach", lang: ui)
        case .summary: return L10n.t("panel.summary", lang: ui)
        case .script: return L10n.t("panel.fullScript", lang: ui)
        case .learningCaptures: return "강의 화면 기록"
        case .questionNotes: return "질문기록"
        }
    }

    static let defaultColumns: [[Self]] = [[.stt], [.translation], [.coach], [.summary, .script], [.learningCaptures], [.questionNotes]]
}

struct PanelLayout: Codable, Equatable, Sendable {
    static let storageKey = "panelLayoutOrderV1"
    static let defaultOrder: [WorkspacePanelKind] = [.stt, .translation, .coach, .summaryScript]
    static let defaultLinkedOrder: [LinkedPanelKind] = [.main, .coach, .summary]

    var splitOrder: [WorkspacePanelKind] = defaultOrder
    var linkedSummaryOnLeft: Bool = false
    var linkedOrder: [LinkedPanelKind] = defaultLinkedOrder
    var summaryScriptReversed: Bool = false
    var hiddenPanels: Set<HideablePanel> = []

    var presentationDock: DockColumnLayout<PresentationPanelKind> = DockColumnLayout(columns: PresentationPanelKind.defaultColumns)
    var presentationQADock: DockColumnLayout<PresentationQAPanelKind> = DockColumnLayout(columns: PresentationQAPanelKind.defaultColumns)
    var interviewDock: DockColumnLayout<InterviewPanelKind> = DockColumnLayout(columns: InterviewPanelKind.defaultColumns)
    var linkedDock: DockColumnLayout<LinkedDockPanelKind> = DockColumnLayout(columns: LinkedDockPanelKind.defaultColumns)
    var splitDock: DockColumnLayout<SplitDockPanelKind> = DockColumnLayout(columns: SplitDockPanelKind.defaultColumns)

    init(
        splitOrder: [WorkspacePanelKind] = defaultOrder,
        linkedSummaryOnLeft: Bool = false,
        linkedOrder: [LinkedPanelKind]? = nil,
        summaryScriptReversed: Bool = false,
        hiddenPanels: Set<HideablePanel> = [],
        presentationDock: DockColumnLayout<PresentationPanelKind>? = nil,
        presentationQADock: DockColumnLayout<PresentationQAPanelKind>? = nil,
        interviewDock: DockColumnLayout<InterviewPanelKind>? = nil,
        linkedDock: DockColumnLayout<LinkedDockPanelKind>? = nil,
        splitDock: DockColumnLayout<SplitDockPanelKind>? = nil
    ) {
        let normSplit = Self.normalized(splitOrder)
        let fallbackLinked: [LinkedPanelKind] = linkedSummaryOnLeft ? [.summary, .main, .coach] : Self.defaultLinkedOrder
        let normLinked = Self.normalizedLinked(linkedOrder ?? fallbackLinked)

        self.splitOrder = normSplit
        self.linkedSummaryOnLeft = linkedSummaryOnLeft
        self.linkedOrder = normLinked
        self.summaryScriptReversed = summaryScriptReversed
        self.hiddenPanels = hiddenPanels

        self.presentationDock = DockColumnLayout.normalized(
            presentationDock?.columns ?? PresentationPanelKind.defaultColumns,
            allPanels: PresentationPanelKind.allCases,
            defaultColumns: PresentationPanelKind.defaultColumns
        )
        self.presentationQADock = DockColumnLayout.normalized(
            presentationQADock?.columns ?? PresentationQAPanelKind.defaultColumns,
            allPanels: PresentationQAPanelKind.allCases,
            defaultColumns: PresentationQAPanelKind.defaultColumns
        )
        self.interviewDock = DockColumnLayout.normalized(
            interviewDock?.columns ?? InterviewPanelKind.defaultColumns,
            allPanels: InterviewPanelKind.allCases,
            defaultColumns: InterviewPanelKind.defaultColumns
        )
        let derivedLinkedCols: [[LinkedDockPanelKind]] = normLinked.map { item in
            switch item {
            case .main: return [.main]
            case .coach: return [.coach]
            case .summary: return summaryScriptReversed ? [.script, .summary] : [.summary, .script]
            }
        } + [[.learningCaptures], [.questionNotes]]
        self.linkedDock = DockColumnLayout.normalized(
            linkedDock?.columns ?? derivedLinkedCols,
            allPanels: LinkedDockPanelKind.allCases,
            defaultColumns: LinkedDockPanelKind.defaultColumns
        )
        let derivedSplitCols: [[SplitDockPanelKind]] = normSplit.map { item in
            switch item {
            case .stt: return [.stt]
            case .translation: return [.translation]
            case .coach: return [.coach]
            case .summaryScript: return summaryScriptReversed ? [.script, .summary] : [.summary, .script]
            }
        } + [[.learningCaptures], [.questionNotes]]
        self.splitDock = DockColumnLayout.normalized(
            splitDock?.columns ?? derivedSplitCols,
            allPanels: SplitDockPanelKind.allCases,
            defaultColumns: SplitDockPanelKind.defaultColumns
        )

        ensureAtLeastOneMainPanelVisible()
    }

    private enum CodingKeys: String, CodingKey {
        case splitOrder, linkedSummaryOnLeft, linkedOrder, summaryScriptReversed, hiddenPanels
        case presentationDock, presentationQADock, interviewDock, linkedDock, splitDock
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let order = try values.decodeIfPresent([WorkspacePanelKind].self, forKey: .splitOrder) ?? Self.defaultOrder
        let linkedLeft = try values.decodeIfPresent(Bool.self, forKey: .linkedSummaryOnLeft) ?? false
        let decodedLinked = try values.decodeIfPresent([LinkedPanelKind].self, forKey: .linkedOrder)
        let reversed = try values.decodeIfPresent(Bool.self, forKey: .summaryScriptReversed) ?? false
        let hidden = try values.decodeIfPresent(Set<HideablePanel>.self, forKey: .hiddenPanels) ?? []
        let presDock = try values.decodeIfPresent(DockColumnLayout<PresentationPanelKind>.self, forKey: .presentationDock)
        let presQADock = try values.decodeIfPresent(DockColumnLayout<PresentationQAPanelKind>.self, forKey: .presentationQADock)
        let intDock = try values.decodeIfPresent(DockColumnLayout<InterviewPanelKind>.self, forKey: .interviewDock)
        let lnkDock = try values.decodeIfPresent(DockColumnLayout<LinkedDockPanelKind>.self, forKey: .linkedDock)
        let splDock = try values.decodeIfPresent(DockColumnLayout<SplitDockPanelKind>.self, forKey: .splitDock)
        self.init(
            splitOrder: order,
            linkedSummaryOnLeft: linkedLeft,
            linkedOrder: decodedLinked,
            summaryScriptReversed: reversed,
            hiddenPanels: hidden,
            presentationDock: presDock,
            presentationQADock: presQADock,
            interviewDock: intDock,
            linkedDock: lnkDock,
            splitDock: splDock
        )
    }

    static func normalized(_ order: [WorkspacePanelKind]) -> [WorkspacePanelKind] {
        var result: [WorkspacePanelKind] = []
        for panel in order where !result.contains(panel) {
            result.append(panel)
        }
        for panel in defaultOrder where !result.contains(panel) {
            result.append(panel)
        }
        return result
    }

    static func normalizedLinked(_ order: [LinkedPanelKind]) -> [LinkedPanelKind] {
        var result: [LinkedPanelKind] = []
        for panel in order where !result.contains(panel) {
            result.append(panel)
        }
        for panel in defaultLinkedOrder where !result.contains(panel) {
            result.append(panel)
        }
        return result
    }

    func isVisible(_ panel: HideablePanel) -> Bool {
        !hiddenPanels.contains(panel)
    }

    var hasHiddenPanels: Bool {
        !hiddenPanels.isEmpty
    }

    var hasAnySummaryScriptVisible: Bool {
        isVisible(.summary) || isVisible(.script)
    }

    /// Always keeps at least one core conversation panel (STT, Translation, or Coach) visible.
    func canHide(_ panel: HideablePanel, includeCoach: Bool = true) -> Bool {
        guard isVisible(panel) else { return false }
        switch panel {
        case .summary, .script:
            return true
        case .stt, .translation, .coach:
            let core: [HideablePanel] = includeCoach ? [.stt, .translation, .coach] : [.stt, .translation]
            let visibleCore = core.filter { isVisible($0) }
            return visibleCore.count > 1 || !visibleCore.contains(panel)
        }
    }

    mutating func setVisible(_ panel: HideablePanel, _ visible: Bool, includeCoach: Bool = true) {
        if visible {
            hiddenPanels.remove(panel)
        } else if canHide(panel, includeCoach: includeCoach) {
            hiddenPanels.insert(panel)
        }
        ensureAtLeastOneMainPanelVisible()
    }

    mutating func toggle(_ panel: HideablePanel, includeCoach: Bool = true) {
        setVisible(panel, !isVisible(panel), includeCoach: includeCoach)
    }

    mutating func showAllPanels() {
        hiddenPanels = []
    }

    private mutating func ensureAtLeastOneMainPanelVisible() {
        let core: [HideablePanel] = [.stt, .translation, .coach]
        if !core.contains(where: { !hiddenPanels.contains($0) }) {
            hiddenPanels.remove(.stt)
        }
    }

    func visibleSplitPanels(includeSummaryScript: Bool) -> [WorkspacePanelKind] {
        let filtered = Self.normalized(splitOrder).filter { panel in
            switch panel {
            case .stt: return isVisible(.stt)
            case .translation: return isVisible(.translation)
            case .coach: return isVisible(.coach)
            case .summaryScript: return includeSummaryScript && hasAnySummaryScriptVisible
            }
        }
        return filtered.isEmpty ? [.stt] : filtered
    }

    mutating func move(_ panel: WorkspacePanelKind, by delta: Int, includeSummaryScript: Bool) {
        splitOrder = Self.normalized(splitOrder)
        let visible = visibleSplitPanels(includeSummaryScript: includeSummaryScript)
        guard let visibleIndex = visible.firstIndex(of: panel) else { return }
        let targetVisibleIndex = visibleIndex + delta
        guard targetVisibleIndex >= 0, targetVisibleIndex < visible.count else { return }
        let neighbor = visible[targetVisibleIndex]
        guard let fromIndex = splitOrder.firstIndex(of: panel),
              let toIndex = splitOrder.firstIndex(of: neighbor) else { return }
        splitOrder.swapAt(fromIndex, toIndex)
    }

    mutating func move(_ source: WorkspacePanelKind, to target: WorkspacePanelKind) {
        guard source != target else { return }
        splitOrder = Self.normalized(splitOrder)
        guard let fromIndex = splitOrder.firstIndex(of: source),
              let toIndex = splitOrder.firstIndex(of: target) else { return }
        let item = splitOrder.remove(at: fromIndex)
        splitOrder.insert(item, at: toIndex)
    }

    func visibleLinkedPanels(includeCoach: Bool, includeSummary: Bool) -> [LinkedPanelKind] {
        Self.normalizedLinked(linkedOrder).filter { panel in
            switch panel {
            case .main: return true
            case .coach: return includeCoach && isVisible(.coach)
            case .summary: return includeSummary
            }
        }
    }

    mutating func moveLinked(_ panel: LinkedPanelKind, by delta: Int, includeCoach: Bool, includeSummary: Bool) {
        linkedOrder = Self.normalizedLinked(linkedOrder)
        let visible = visibleLinkedPanels(includeCoach: includeCoach, includeSummary: includeSummary)
        guard let visibleIndex = visible.firstIndex(of: panel) else { return }
        let targetVisibleIndex = visibleIndex + delta
        guard targetVisibleIndex >= 0, targetVisibleIndex < visible.count else { return }
        let neighbor = visible[targetVisibleIndex]
        guard let fromIndex = linkedOrder.firstIndex(of: panel),
              let toIndex = linkedOrder.firstIndex(of: neighbor) else { return }
        linkedOrder.swapAt(fromIndex, toIndex)
        syncLinkedSummarySideFlag()
    }

    mutating func moveLinked(_ source: LinkedPanelKind, to target: LinkedPanelKind) {
        guard source != target else { return }
        linkedOrder = Self.normalizedLinked(linkedOrder)
        guard let fromIndex = linkedOrder.firstIndex(of: source),
              let toIndex = linkedOrder.firstIndex(of: target) else { return }
        let item = linkedOrder.remove(at: fromIndex)
        linkedOrder.insert(item, at: toIndex)
        syncLinkedSummarySideFlag()
    }

    private mutating func syncLinkedSummarySideFlag() {
        if let summaryIdx = linkedOrder.firstIndex(of: .summary),
           let mainIdx = linkedOrder.firstIndex(of: .main) {
            linkedSummaryOnLeft = summaryIdx < mainIdx
        }
    }

    mutating func swapLinkedSide() {
        linkedSummaryOnLeft.toggle()
        linkedOrder = Self.normalizedLinked(linkedOrder)
        if let summaryIdx = linkedOrder.firstIndex(of: .summary),
           let mainIdx = linkedOrder.firstIndex(of: .main),
           (summaryIdx < mainIdx) != linkedSummaryOnLeft {
            linkedOrder.swapAt(summaryIdx, mainIdx)
        }
    }

    mutating func toggleSummaryScriptOrder() {
        summaryScriptReversed.toggle()
    }

    mutating func reset() {
        splitOrder = Self.defaultOrder
        linkedSummaryOnLeft = false
        linkedOrder = Self.defaultLinkedOrder
        summaryScriptReversed = false
        hiddenPanels = []
        presentationDock = DockColumnLayout(columns: PresentationPanelKind.defaultColumns)
        presentationQADock = DockColumnLayout(columns: PresentationQAPanelKind.defaultColumns)
        interviewDock = DockColumnLayout(columns: InterviewPanelKind.defaultColumns)
        linkedDock = DockColumnLayout(columns: LinkedDockPanelKind.defaultColumns)
        splitDock = DockColumnLayout(columns: SplitDockPanelKind.defaultColumns)
    }

    mutating func resetPresentationDock() {
        presentationDock = DockColumnLayout(columns: PresentationPanelKind.defaultColumns)
        presentationQADock = DockColumnLayout(columns: PresentationQAPanelKind.defaultColumns)
    }

    mutating func resetInterviewDock() {
        interviewDock = DockColumnLayout(columns: InterviewPanelKind.defaultColumns)
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(Self.self, from: data) else {
            return Self()
        }
        return decoded
    }

    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

struct PanelReorderBar: View {
    let title: String
    let icon: String
    let dragPayload: String
    let canMoveLeft: Bool
    let canMoveRight: Bool
    let moveLeftHelp: String
    let moveRightHelp: String
    let dragHelp: String
    var onMoveLeft: () -> Void
    var onMoveRight: () -> Void
    var canMoveUp: Bool = false
    var canMoveDown: Bool = false
    var onMoveUp: (() -> Void)? = nil
    var onMoveDown: (() -> Void)? = nil
    var isStacked: Bool = false
    var canToggleStack: Bool = false
    var onToggleStack: (() -> Void)? = nil
    var extraActionIcon: String? = nil
    var extraActionHelp: String? = nil
    var onExtraAction: (() -> Void)? = nil
    var hideHelp: String = "이 패널 숨기기"
    var onHide: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .help(dragHelp)
            .draggable(dragPayload) {
                Label(title, systemImage: icon)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }

            Spacer(minLength: 4)

            if let extraActionIcon, let onExtraAction {
                Button(action: onExtraAction) {
                    Image(systemName: extraActionIcon)
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(extraActionHelp ?? "")
            }

            if let onMoveUp, let onMoveDown, (canMoveUp || canMoveDown) {
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(canMoveUp ? .secondary : .quaternary)
                .disabled(!canMoveUp)
                .help("패널 위로 이동")

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(canMoveDown ? .secondary : .quaternary)
                .disabled(!canMoveDown)
                .help("패널 아래로 이동")
            }

            if let onToggleStack, canToggleStack {
                Button(action: onToggleStack) {
                    Image(systemName: isStacked ? "rectangle.split.2x1" : "rectangle.split.1x2")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(isStacked ? "옆 열(독립 패널)로 분리" : "옆 패널과 위·아래로 합치기")
            }

            Button(action: onMoveLeft) {
                Image(systemName: "chevron.left")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(canMoveLeft ? .secondary : .quaternary)
            .disabled(!canMoveLeft)
            .help(moveLeftHelp)

            Button(action: onMoveRight) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(canMoveRight ? .secondary : .quaternary)
            .disabled(!canMoveRight)
            .help(moveRightHelp)

            if let onHide {
                Button(action: onHide) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(hideHelp)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// 3-zone drag-and-drop overlay modifier: drop on top edge to stack above, bottom edge to stack below,
/// or middle area to swap panel positions cleanly.
struct DockPanelDropTargetModifier: ViewModifier {
    let targetID: String
    let acceptedPrefix: String
    let onDropPayload: (String, DockDropPlacement) -> Bool

    @State private var panelHeight: CGFloat = 200
    @State private var activeZone: DockDropPlacement? = nil

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                let clamped = max(80, newHeight)
                if abs(clamped - panelHeight) >= 24 {
                    panelHeight = clamped
                }
            }
            .overlay {
                if let zone = activeZone {
                    switch zone {
                    case .above:
                        VStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor)
                                .frame(height: 4)
                                .overlay(alignment: .center) {
                                    Text("여기에 위로 쌓기")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(Color.accentColor, in: Capsule())
                                        .foregroundStyle(.white)
                                        .offset(y: 12)
                                }
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    case .below:
                        VStack {
                            Spacer()
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor)
                                .frame(height: 4)
                                .overlay(alignment: .center) {
                                    Text("여기에 아래로 쌓기")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(Color.accentColor, in: Capsule())
                                        .foregroundStyle(.white)
                                        .offset(y: -12)
                                }
                        }
                        .allowsHitTesting(false)
                    case .swap:
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.accentColor, lineWidth: 2)
                            .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            .allowsHitTesting(false)
                    }
                }
            }
            .dropDestination(for: String.self) { items, location in
                activeZone = nil
                guard let payload = items.first,
                      payload != targetID,
                      payload.hasPrefix(acceptedPrefix) else { return false }
                let placement = placementFor(y: location.y)
                return onDropPayload(payload, placement)
            } isTargeted: { targeted in
                if !targeted {
                    activeZone = nil
                } else if activeZone == nil {
                    activeZone = .swap
                }
            }
    }

    private func placementFor(y: CGFloat) -> DockDropPlacement {
        let ratio = y / max(1, panelHeight)
        if ratio < 0.28 { return .above }
        if ratio > 0.72 { return .below }
        return .swap
    }
}

extension View {
    func dockPanelDropTarget(
        targetID: String,
        acceptedPrefix: String,
        onDrop: @escaping (String, DockDropPlacement) -> Bool
    ) -> some View {
        modifier(DockPanelDropTargetModifier(
            targetID: targetID,
            acceptedPrefix: acceptedPrefix,
            onDropPayload: onDrop
        ))
    }

    func verticalResizeHoverCursor() -> some View {
        modifier(VerticalResizeCursorModifier())
    }
}

/// Safely balances `NSCursor.resizeUpDown.push()` / `pop()` across hover changes and view disappearance
/// so torn-down resize handles can never corrupt AppKit's cursor stack.
struct VerticalResizeCursorModifier: ViewModifier {
    @State private var isPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering {
                    if !isPushed {
                        NSCursor.resizeUpDown.push()
                        isPushed = true
                    }
                } else if isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
            .onDisappear {
                if isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
    }
}
