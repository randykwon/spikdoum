import SwiftUI
import AppKit

// MARK: - STAR Story Card Add/Edit Sheet

struct InterviewStoryEditorSheet: View {
    let initial: InterviewStoryCard?
    let onSave: (InterviewStoryCard) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var category: InterviewQuestionCategory
    @State private var situation: String
    @State private var action: String
    @State private var result: String
    @State private var keyMetrics: String
    @State private var tagsText: String

    init(initial: InterviewStoryCard?, onSave: @escaping (InterviewStoryCard) -> Void, onCancel: @escaping () -> Void) {
        self.initial = initial
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: initial?.title ?? "")
        _category = State(initialValue: initial?.category ?? .behavioral)
        _situation = State(initialValue: initial?.situation ?? "")
        _action = State(initialValue: initial?.action ?? "")
        _result = State(initialValue: initial?.result ?? "")
        _keyMetrics = State(initialValue: initial?.keyMetrics ?? "")
        _tagsText = State(initialValue: initial?.tags.joined(separator: ", ") ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(initial == nil ? "새 STAR 경험 카드 추가" : "STAR 경험 카드 수정")
                    .font(.headline)
                Spacer()
            }

            HStack(spacing: 8) {
                TextField("경험 제목 (예: 검색 지연시간 45% 단축)", text: $title)
                    .textFieldStyle(.roundedBorder)
                Picker("카테고리", selection: $category) {
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 150)
            }

            TextField("핵심 수치 (예: 지연 45% 절감 · 월 3천만원 비용 절감)", text: $keyMetrics)
                .textFieldStyle(.roundedBorder)

            TextField("매칭 키워드 태그 (쉼표 구분: 성능, 장애, 리더십, latency)", text: $tagsText)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 4) {
                Text("Situation / Task (상황·과제)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("어떤 문제나 목표가 있었나요?", text: $situation, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Action (내가 직접 실행한 핵심 행동)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("본인이 주도한 설계·결단·협업 내용을 적어주세요", text: $action, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...5)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Result (정량 성과 및 배운 점)").font(.caption.bold()).foregroundStyle(.secondary)
                TextField("구체적 수치와 조직/비즈니스 임팩트", text: $result, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("저장") {
                    let tags = tagsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let card = InterviewStoryCard(
                        id: initial?.id ?? UUID(),
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        category: category,
                        situation: situation.trimmingCharacters(in: .whitespacesAndNewlines),
                        action: action.trimmingCharacters(in: .whitespacesAndNewlines),
                        result: result.trimmingCharacters(in: .whitespacesAndNewlines),
                        keyMetrics: keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines),
                        tags: tags,
                        usedInInterview: initial?.usedInInterview ?? false
                    )
                    onSave(card)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 520)
    }
}

// MARK: - Prepared Answer Paste Sheet

struct InterviewPreparedPasteSheet: View {
    let hasExistingAnswers: Bool
    let onImport: (String, Bool) -> Void
    let onCancel: () -> Void

    @State private var rawText: String = ""
    @State private var replaceExisting: Bool = true

    private var previewParse: InterviewPreparedGuideParseResult {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return InterviewPreparedGuideParseResult(guideTitle: nil, targetRoleHint: nil, companyHint: nil, answers: [])
        }
        return InterviewPreparedAnswerParser.parse(rawText)
    }

    var body: some View {
        let parsed = previewParse
        let blankCount = parsed.answers.reduce(0) { $0 + $1.unfinishedPlaceholders.count }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("내 면접 답변 가이드 붙여넣기", systemImage: "doc.on.clipboard")
                    .font(.headline)
                Spacer()
                if !parsed.answers.isEmpty {
                    HStack(spacing: 5) {
                        Text("인식됨: \(parsed.answers.count)개 질문")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.teal.opacity(0.15), in: Capsule())
                            .foregroundStyle(.teal)
                        if blankCount > 0 {
                            Text("빈칸 \(blankCount)곳")
                                .font(.caption2.bold())
                                .padding(.horizontal, 7).padding(.vertical, 2.5)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            Text("Markdown(`### ★. Why Anthropic?`, `### 1. ...`, `**영어 답변**`, `**한글 해설**`, `**핵심 키워드**`) 또는 일반 `Q:` / `A:` 텍스트를 그대로 붙여넣으면 질문별로 자동 분리됩니다.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineSpacing(2)

            TextEditor(text: $rawText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible)
                .padding(8)
                .frame(minHeight: 280, maxHeight: 380)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))

            HStack {
                if hasExistingAnswers {
                    Picker("가져오기 방식", selection: $replaceExisting) {
                        Text("기존 목록 덮어쓰기").tag(true)
                        Text("기존 목록 뒤에 추가").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }

                Spacer()

                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])

                Button(parsed.answers.isEmpty ? "불러오기" : "\(parsed.answers.count)개 불러오기") {
                    onImport(rawText, replaceExisting)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(parsed.answers.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 640)
    }
}

// MARK: - Prepared Answer Add/Edit Sheet

struct InterviewPreparedAnswerEditorSheet: View {
    let initial: InterviewPreparedAnswer?
    let onSave: (InterviewPreparedAnswer) -> Void
    let onCancel: () -> Void

    @State private var badge: String
    @State private var partTitle: String
    @State private var question: String
    @State private var category: InterviewQuestionCategory
    @State private var estimatedDuration: String
    @State private var englishAnswer: String
    @State private var koreanNotesText: String
    @State private var followUpOrBackup: String
    @State private var keywordsText: String

    init(
        initial: InterviewPreparedAnswer?,
        onSave: @escaping (InterviewPreparedAnswer) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initial = initial
        self.onSave = onSave
        self.onCancel = onCancel
        _badge = State(initialValue: initial?.badge ?? "")
        _partTitle = State(initialValue: initial?.partTitle ?? "")
        _question = State(initialValue: initial?.question ?? "")
        _category = State(initialValue: initial?.category ?? .general)
        _estimatedDuration = State(initialValue: initial?.estimatedDuration ?? "")
        _englishAnswer = State(initialValue: initial?.englishAnswer ?? "")
        _koreanNotesText = State(initialValue: initial?.koreanNotes.joined(separator: "\n") ?? "")
        _followUpOrBackup = State(initialValue: initial?.followUpOrBackup ?? "")
        _keywordsText = State(initialValue: initial?.keywords.joined(separator: ", ") ?? "")
    }

    private var remainingPlaceholders: [String] {
        let temp = InterviewPreparedAnswer(
            question: question,
            englishAnswer: englishAnswer,
            followUpOrBackup: followUpOrBackup
        )
        return temp.unfinishedPlaceholders
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(initial == nil ? "내 준비 답변 추가" : "내 준비 답변 수정")
                    .font(.headline)
                Spacer()
                if !remainingPlaceholders.isEmpty {
                    Text("남은 빈칸 \(remainingPlaceholders.count)개")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            if !remainingPlaceholders.isEmpty {
                Text("아래 대괄호 빈칸을 실제 사실/수치로 바꿔 저장하세요: \(remainingPlaceholders.joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            HStack(spacing: 8) {
                TextField("번호 (예: ★, 1)", text: $badge)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                TextField("예상 질문 (예: Why Anthropic?)", text: $question)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                TextField("섹션/파트 (선택)", text: $partTitle)
                    .textFieldStyle(.roundedBorder)
                TextField("예상 시간 (예: 약 40초)", text: $estimatedDuration)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                Picker("분류", selection: $category) {
                    ForEach(InterviewQuestionCategory.allCases) { cat in
                        Text(cat.label).tag(cat)
                    }
                }
                .frame(width: 140)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("바로 읽기 답변 스크립트 (영어 또는 한국어)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $englishAnswer)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 130)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("한글 해설 · 핵심 포인트 (줄바꿈으로 항목 구분)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $koreanNotesText)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 75)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("꼬리질문 대비 · 백업 버전 (선택)")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextEditor(text: $followUpOrBackup)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
                    .padding(6)
                    .frame(height: 70)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.22), lineWidth: 0.8))
            }

            TextField("핵심 키워드 (쉼표 구분: frontier of LLMs, safe & trustworthy, tight feedback loop)", text: $keywordsText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            HStack {
                Spacer()
                Button("취소", action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("저장") {
                    let notes = koreanNotesText
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let keywords = keywordsText
                        .components(separatedBy: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    let duration = estimatedDuration.trimmingCharacters(in: .whitespacesAndNewlines)
                    let updated = InterviewPreparedAnswer(
                        id: initial?.id ?? UUID(),
                        badge: badge.trimmingCharacters(in: .whitespacesAndNewlines),
                        partTitle: partTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                        question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                        englishAnswer: englishAnswer.trimmingCharacters(in: .whitespacesAndNewlines),
                        koreanNotes: notes,
                        followUpOrBackup: followUpOrBackup.trimmingCharacters(in: .whitespacesAndNewlines),
                        keywords: keywords,
                        estimatedDuration: duration.isEmpty ? nil : duration,
                        category: category,
                        usedInInterview: initial?.usedInInterview ?? false
                    )
                    onSave(updated)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 600)
    }
}

