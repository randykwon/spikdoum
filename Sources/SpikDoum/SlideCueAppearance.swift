import SwiftUI

enum SlideCueAppearance {
    static let badgeKey = "slideCueBadgeTransparencyV1"
    static let boxKey = "slideCueBoxTransparencyV1"
    static let badgeDefault = 35
    static let boxDefault = 58

    static func opacity(_ transparency: Int) -> Double {
        Double(100 - min(100, max(0, transparency))) / 100
    }
}

struct SlideCueAppearanceControls: View {
    @AppStorage(SlideCueAppearance.badgeKey) private var badge = SlideCueAppearance.badgeDefault
    @AppStorage(SlideCueAppearance.boxKey) private var box = SlideCueAppearance.boxDefault

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("번호 버튼", value: $badge)
            row("문구 박스", value: $box)
            HStack {
                Text("높을수록 배경이 더 비칩니다.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("기본값 복원") {
                    badge = SlideCueAppearance.badgeDefault
                    box = SlideCueAppearance.boxDefault
                }
                .controlSize(.small)
            }
        }
    }

    private func row(_ title: String, value: Binding<Int>) -> some View {
        HStack {
            Text(title).fixedSize()
            Slider(value: Binding(get: { Double(value.wrappedValue) },
                                  set: { value.wrappedValue = Int($0.rounded()) }), in: 0...100)
                .accessibilityLabel("\(title) 배경 투명도")
                .accessibilityValue("\(value.wrappedValue)%")
            Text("\(value.wrappedValue)%").monospacedDigit().frame(width: 46, alignment: .trailing)
        }
    }
}

struct SlideCueTipBackground: View {
    @AppStorage(SlideCueAppearance.boxKey) private var box = SlideCueAppearance.boxDefault
    var body: some View {
        RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(SlideCueAppearance.opacity(box)))
    }
}
