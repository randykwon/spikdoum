import SwiftUI

enum PresentationFlowLayoutMode: String, CaseIterable, Identifiable {
    case vertical
    case horizontal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vertical: return "세로"
        case .horizontal: return "가로"
        }
    }

    var icon: String {
        switch self {
        case .vertical: return "arrow.down.circle"
        case .horizontal: return "arrow.right.circle"
        }
    }
}

/// Interactive graphical presentation flow map that analyzes the cue-card script into a visual
/// narrative arc, connected slide nodes, key metrics, transition bridges, and live speech progress.
struct PresentationFlowPanelView: View {
    let cards: [PresentationCueCard]
    let activeIndex: Int
    let targetMinutes: Int
    let sectionElapsed: [String: TimeInterval]
    let coverageByCardID: [String: CueCardCoverageSummary]
    var precomputedFlow: PresentationFlowMap? = nil
    let onSelectCard: (Int) -> Void

    @AppStorage("presentationFlowLayoutModeV1") private var layoutModeRaw: String = PresentationFlowLayoutMode.vertical.rawValue
    @AppStorage("presentationFlowShowDetailsV1") private var showSubPoints: Bool = true
    @State private var selectedStageFilter: PresentationFlowStage? = nil

    private var layoutMode: PresentationFlowLayoutMode {
        PresentationFlowLayoutMode(rawValue: layoutModeRaw) ?? .vertical
    }

    var body: some View {
        let flow = precomputedFlow ?? PresentationFlowAnalyzer.analyze(
            cards: cards,
            totalTargetMinutes: targetMinutes,
            activeCardIndex: activeIndex,
            sectionElapsed: sectionElapsed,
            coverageByCardID: coverageByCardID
        )
        let visibleNodes: [PresentationFlowNode] = {
            guard let filter = selectedStageFilter else { return flow.nodes }
            let matched = flow.nodes.filter { $0.stage == filter }
            return matched.isEmpty ? flow.nodes : matched
        }()

        VStack(alignment: .leading, spacing: 8) {
            if flow.nodes.isEmpty {
                emptyState
            } else {
                // Header Summary + Layout Mode Switch
                HStack(spacing: 6) {
                    Label("\(flow.nodes.count)단계", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.caption2.bold().monospacedDigit())
                        .foregroundStyle(.purple)

                    if flow.mentionedCardCount > 0 {
                        Label("언급 \(flow.mentionedCardCount)/\(flow.nodes.count)", systemImage: "checkmark.circle.fill")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.green.opacity(0.14), in: Capsule())
                            .foregroundStyle(.green)
                    }

                    if flow.skippedCount > 0 {
                        Label("미언급 \(flow.skippedCount)", systemImage: "exclamationmark.circle.fill")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                            .foregroundStyle(.orange)
                            .help("지나친 슬라이드 중 아직 언급되지 않은 항목이 있습니다")
                    }

                    Spacer(minLength: 4)

                    if selectedStageFilter != nil {
                        Button("전체") {
                            selectedStageFilter = nil
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.plain)
                        .foregroundStyle(.indigo)
                    }

                    Button {
                        showSubPoints.toggle()
                    } label: {
                        Image(systemName: showSubPoints ? "text.alignleft" : "list.bullet")
                            .font(.caption2)
                            .foregroundStyle(showSubPoints ? .purple : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(showSubPoints ? "핵심 문장만 간단히 보기" : "보조 포인트 함께 보기")

                    Picker("플로우 방향", selection: $layoutModeRaw) {
                        ForEach(PresentationFlowLayoutMode.allCases) { mode in
                            Image(systemName: mode.icon)
                                .tag(mode.rawValue)
                                .help("\(mode.label) 플로우 보기")
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .frame(width: 58)
                }

                // Story Arc Graphic Bar (Proportional Narrative Stages)
                storyArcTimeline(flow: flow)

                Divider().opacity(0.6)

                // Graphical Connected Flowchart
                if layoutMode == .vertical {
                    verticalFlowchart(nodes: visibleNodes)
                } else {
                    horizontalFlowchart(nodes: visibleNodes)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.purple.opacity(0.20), lineWidth: 1))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("발표 플로우 분석 대기", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.subheadline.bold())
                .foregroundStyle(.purple)
            Text("발표 큐카드 메모를 입력하거나 PowerPoint를 연동하면 스크립트를 분석해 도입 → 문제 → 솔루션 → 성과 → 마무리 흐름도를 자동으로 그려줍니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(6)
    }

    // MARK: - Story Arc Proportional Graphic Bar

    private func storyArcTimeline(flow: PresentationFlowMap) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let totalSecs = max(1, flow.totalPlannedSeconds)
                let spacing: CGFloat = 3
                let usableWidth = max(40, geo.size.width - CGFloat(max(0, flow.phases.count - 1)) * spacing)

                HStack(spacing: spacing) {
                    ForEach(flow.phases) { phase in
                        let share = max(0.08, phase.plannedSeconds / totalSecs)
                        let width = max(24, usableWidth * share)
                        let isSelectedFilter = selectedStageFilter == phase.stage

                        Button {
                            if selectedStageFilter == phase.stage {
                                selectedStageFilter = nil
                            } else {
                                onSelectCard(phase.firstCardIndex)
                            }
                        } label: {
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(phase.stage.color.opacity(phase.containsActive ? 0.28 : 0.14))
                                if phase.progressRatio > 0 {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(phase.stage.color.opacity(0.55))
                                        .frame(width: max(4, width * phase.progressRatio))
                                }
                                HStack(spacing: 3) {
                                    if phase.containsActive {
                                        Circle()
                                            .fill(phase.stage.color)
                                            .frame(width: 5, height: 5)
                                    }
                                    Text(phase.stage.label)
                                        .font(.system(size: 9.5, weight: phase.containsActive ? .bold : .semibold))
                                        .foregroundStyle(phase.containsActive ? .primary : phase.stage.color)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 4)
                            }
                            .frame(width: width, height: 20)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(
                                        phase.containsActive || isSelectedFilter ? phase.stage.color : phase.stage.color.opacity(0.25),
                                        lineWidth: phase.containsActive || isSelectedFilter ? 1.4 : 0.7
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .help("\(phase.stage.label) (\(phase.slideCount)장 · 예상 \(formatShortDuration(phase.plannedSeconds))) · 클릭하면 해당 구간 첫 슬라이드로 이동")
                    }
                }
            }
            .frame(height: 20)

            // Stage Filter Legend Chips
            let uniqueStages = uniqueStagesInOrder(from: flow.nodes)
            if uniqueStages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(uniqueStages) { stage in
                            let count = flow.nodes.filter { $0.stage == stage }.count
                            let isFiltered = selectedStageFilter == stage
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    selectedStageFilter = isFiltered ? nil : stage
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: stage.icon)
                                        .font(.system(size: 8.5))
                                    Text("\(stage.label) \(count)")
                                        .font(.system(size: 9.5, weight: isFiltered ? .bold : .medium))
                                }
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(isFiltered ? stage.color : stage.color.opacity(0.10), in: Capsule())
                                .foregroundStyle(isFiltered ? .white : stage.color)
                            }
                            .buttonStyle(.plain)
                            .help("\(stage.label) 단계 슬라이드만 필터링")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Vertical Visual Flowchart

    private func verticalFlowchart(nodes: [PresentationFlowNode]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                        let isLast = idx == nodes.count - 1
                        verticalFlowNodeRow(node: node, isLast: isLast)
                            .id(node.id)
                    }
                }
                .padding(.vertical, 2)
            }
            .onChange(of: activeIndex) { _, newIdx in
                if cards.indices.contains(newIdx) {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(cards[newIdx].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func verticalFlowNodeRow(node: PresentationFlowNode, isLast: Bool) -> some View {
        let isCurrent = node.state == .current
        let isCompleted = node.state == .completed
        let isSkipped = node.state == .skipped
        let nodeColor: Color = isCompleted ? .green : (isSkipped ? .orange : node.stage.color)

        return HStack(alignment: .top, spacing: 8) {
            // Left Graphical Spine (Node Dot + Vertical Flow Line + Directional Arrow)
            VStack(spacing: 0) {
                ZStack {
                    if isCurrent {
                        Circle()
                            .fill(nodeColor.opacity(0.22))
                            .frame(width: 24, height: 24)
                    }
                    Circle()
                        .fill(isCurrent || isCompleted ? nodeColor : (isSkipped ? Color.orange.opacity(0.18) : Color(nsColor: .textBackgroundColor)))
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .strokeBorder(nodeColor, lineWidth: isCurrent ? 2 : 1.5)
                        )
                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    } else if isSkipped {
                        Image(systemName: "exclamationmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.orange)
                    } else {
                        Text("\(node.slideNumber)")
                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                            .foregroundStyle(isCurrent ? .white : nodeColor)
                    }
                }
                .frame(width: 24, height: 24)
                .padding(.top, 5)

                if !isLast {
                    Rectangle()
                        .fill(isCompleted ? Color.green.opacity(0.55) : nodeColor.opacity(0.28))
                        .frame(width: 2)
                        .frame(minHeight: 16, maxHeight: .infinity)
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 6.5))
                        .foregroundStyle(isCompleted ? Color.green.opacity(0.65) : nodeColor.opacity(0.45))
                        .padding(.bottom, 1)
                }
            }
            .frame(width: 24)

            // Right Flowchart Card + Transition Bridge
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    onSelectCard(node.cardIndex)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Label(node.stage.label, systemImage: node.stage.icon)
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(node.stage.color.opacity(isCurrent ? 0.20 : 0.11), in: Capsule())
                                .foregroundStyle(node.stage.color)

                            if isCurrent {
                                Text("진행 중")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Color.purple, in: Capsule())
                                    .foregroundStyle(.white)
                            } else if isSkipped {
                                Text("미언급")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Color.orange.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.orange)
                            }

                            Spacer(minLength: 2)

                            Text(formatShortDuration(node.plannedSeconds))
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(node.isOvertime ? .orange : .secondary)
                        }

                        Text("#\(node.slideNumber) \(node.title)")
                            .font(.system(size: 12, weight: isCurrent ? .bold : .semibold))
                            .foregroundStyle(isCompleted ? .secondary : .primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(node.keyMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(isCompleted ? Color.secondary : Color.primary.opacity(0.84))
                            .lineLimit(isCurrent ? 3 : 2)
                            .multilineTextAlignment(.leading)

                        if showSubPoints && !node.subPoints.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(node.subPoints, id: \.self) { sub in
                                    HStack(alignment: .top, spacing: 4) {
                                        Circle()
                                            .fill(nodeColor.opacity(0.55))
                                            .frame(width: 3.5, height: 3.5)
                                            .padding(.top, 5)
                                        Text(sub)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 4) {
                            ForEach(node.keyMetrics, id: \.self) { metric in
                                Text(metric)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(node.stage.color.opacity(0.12), in: Capsule())
                                    .foregroundStyle(node.stage.color)
                            }

                            Spacer(minLength: 2)

                            if node.isCardMentioned {
                                Label("언급 완료", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.green)
                            } else if node.cardCoverageStatus == .partial {
                                Label("언급 중", systemImage: "waveform")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isCurrent
                            ? node.stage.color.opacity(0.10)
                            : (isCompleted ? Color.green.opacity(0.045) : (isSkipped ? Color.orange.opacity(0.06) : Color.secondary.opacity(0.05))),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(
                                isCurrent ? node.stage.color.opacity(0.65) : (isSkipped ? Color.orange.opacity(0.35) : Color.secondary.opacity(0.14)),
                                lineWidth: isCurrent ? 1.5 : 0.8
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("클릭하면 #\(node.slideNumber) \(node.title) 큐카드로 이동합니다")

                // Transition Bridge Chip between consecutive cards
                if !isLast {
                    if let hint = node.transitionHint, !hint.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.teal)
                            Text(hint)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.teal)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.teal.opacity(0.08), in: Capsule())
                        .padding(.vertical, 3)
                    } else {
                        Spacer().frame(height: 6)
                    }
                }
            }
        }
    }

    // MARK: - Horizontal Flowchart Mode

    private func horizontalFlowchart(nodes: [PresentationFlowNode]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .center, spacing: 6) {
                    ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                        let isCurrent = node.state == .current
                        let isCompleted = node.state == .completed
                        let isSkipped = node.state == .skipped
                        let nodeColor: Color = isCompleted ? .green : (isSkipped ? .orange : node.stage.color)

                        Button {
                            onSelectCard(node.cardIndex)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 4) {
                                    Text("#\(node.slideNumber)")
                                        .font(.caption2.bold().monospacedDigit())
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(nodeColor.opacity(isCurrent ? 1.0 : 0.16), in: Capsule())
                                        .foregroundStyle(isCurrent ? .white : nodeColor)
                                    Text(node.stage.label)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(node.stage.color)
                                    Spacer(minLength: 2)
                                    Text(formatShortDuration(node.plannedSeconds))
                                        .font(.system(size: 9.5).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                Text(node.title)
                                    .font(.caption.bold())
                                    .foregroundStyle(isCompleted ? .secondary : .primary)
                                    .lineLimit(1)

                                Text(node.keyMessage)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)

                                Spacer(minLength: 0)

                                HStack(spacing: 4) {
                                    ForEach(node.keyMetrics, id: \.self) { m in
                                        Text(m)
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(node.stage.color.opacity(0.12), in: Capsule())
                                            .foregroundStyle(node.stage.color)
                                    }
                                    Spacer(minLength: 2)
                                    if node.isCardMentioned || isCompleted {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    } else if node.cardCoverageStatus == .partial {
                                        Image(systemName: "waveform")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    } else if isSkipped {
                                        Image(systemName: "exclamationmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                            .padding(9)
                            .frame(width: 210, height: 132, alignment: .topLeading)
                            .background(
                                isCurrent ? node.stage.color.opacity(0.11) : Color.secondary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(isCurrent ? node.stage.color : nodeColor.opacity(0.25), lineWidth: isCurrent ? 1.6 : 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(node.id)

                        if idx < nodes.count - 1 {
                            VStack(spacing: 2) {
                                Image(systemName: "arrow.right")
                                    .font(.caption2.bold())
                                    .foregroundStyle(isCompleted ? .green : nodeColor.opacity(0.55))
                                if let hint = node.transitionHint, !hint.isEmpty {
                                    Text(hint)
                                        .font(.system(size: 8.5, weight: .medium))
                                        .foregroundStyle(.teal)
                                        .lineLimit(1)
                                        .frame(maxWidth: 74)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: activeIndex) { _, newIdx in
                if cards.indices.contains(newIdx) {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(cards[newIdx].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func uniqueStagesInOrder(from nodes: [PresentationFlowNode]) -> [PresentationFlowStage] {
        var seen = Set<PresentationFlowStage>()
        var result: [PresentationFlowStage] = []
        for node in nodes where seen.insert(node.stage).inserted {
            result.append(node.stage)
        }
        return result
    }

    private func formatShortDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let m = total / 60
        let s = total % 60
        if m == 0 { return "\(s)초" }
        if s == 0 { return "\(m)분" }
        return String(format: "%d:%02d", m, s)
    }
}
