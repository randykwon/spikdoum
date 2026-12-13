import SwiftUI
import AppKit

@MainActor
final class IndependentTimer: ObservableObject {
    @Published private(set) var duration = 300
    @Published private(set) var remaining: TimeInterval = 300
    @Published private(set) var running = false
    private var task: Task<Void, Never>?
    private var deadline = ContinuousClock.now

    func start() {
        guard !running else { return }
        if remaining <= 0 { remaining = Double(duration) }
        deadline = .now.advanced(by: .seconds(remaining))
        running = true
        task = Task { [weak self] in
            while !Task.isCancelled, let self, self.running {
                self.refresh()
                guard self.running else { return }
                let delay = self.remaining - ceil(self.remaining) + 1
                do { try await Task.sleep(for: .seconds(max(0.01, delay))) }
                catch { return }
            }
        }
    }

    private func refresh() {
        let delta = ContinuousClock.now.duration(to: deadline).components
        remaining = max(0, Double(delta.seconds) + Double(delta.attoseconds) / 1e18)
        if remaining == 0 {
            running = false
            NSSound.beep()
        }
    }

    func pause() {
        guard running else { return }
        task?.cancel()
        refresh()
        running = false
    }

    func reset(to seconds: Int) {
        task?.cancel()
        running = false
        duration = max(1, seconds)
        remaining = Double(duration)
    }

    var display: String {
        let seconds = Int(ceil(remaining))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct IndependentTimerButton: View {
    @ObservedObject var timer: IndependentTimer
    @State private var open = false
    @State private var minutes = "5"
    @State private var seconds = "0"

    private var input: Int? {
        guard let m = Int(minutes), (0...999).contains(m),
              let s = Int(seconds), (0...59).contains(s), m + s > 0 else { return nil }
        return m * 60 + s
    }

    private func populate() {
        minutes = String(timer.duration / 60)
        seconds = String(timer.duration % 60)
    }

    var body: some View {
        Button {
            populate()
            open.toggle()
        } label: {
            Label(timer.remaining == 0 ? "시간 종료" : timer.display, systemImage: "timer")
                .monospacedDigit()
                .foregroundStyle(timer.remaining == 0 ? Color.red : timer.running ? Color.green : Color.primary)
        }
        .controlSize(.small)
        .help("자유 타이머 · 발표 시간과 별도로 설정")
        .popover(isPresented: $open) {
            VStack(spacing: 14) {
                Text("자유 타이머").font(.headline)
                Text(timer.display).font(.system(size: 42, weight: .semibold, design: .rounded)).monospacedDigit()
                ProgressView(value: timer.remaining, total: Double(timer.duration))
                Group {
                    HStack {
                        TextField("분", text: $minutes).multilineTextAlignment(.trailing)
                        Text("분")
                        TextField("초", text: $seconds).multilineTextAlignment(.trailing)
                        Text("초")
                    }
                    HStack {
                        ForEach([1, 3, 5, 10, 15], id: \.self) { value in
                            Button("\(value)분") {
                                minutes = String(value)
                                seconds = "0"
                            }
                        }
                    }
                }
                .disabled(timer.running)
                if input == nil {
                    Text("0~999분, 0~59초 범위에서 1초 이상 입력하세요.").font(.caption)
                }
                HStack {
                    Button("초기화") {
                        timer.reset(to: timer.duration)
                        populate()
                    }
                    Spacer()
                    if timer.running {
                        Button("일시정지") { timer.pause() }
                    } else {
                        Button(input == timer.duration && timer.remaining > 0 && timer.remaining < Double(timer.duration) ? "계속" : "시작") {
                            guard let input else { return }
                            if input != timer.duration { timer.reset(to: input) }
                            timer.start()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(input == nil)
                    }
                }
            }
            .padding(18)
            .frame(width: 300)
        }
    }
}
