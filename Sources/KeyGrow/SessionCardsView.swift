import SwiftUI

struct SessionCardsView: View {
    let sessions: [PracticeSession]
    let showsDate: Bool
    let onSelect: (PracticeSession) -> Void

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 230), spacing: 10)],
            alignment: .leading,
            spacing: 10
        ) {
            ForEach(sessions) { session in
                SessionCardView(session: session, showsDate: showsDate) {
                    onSelect(session)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SessionCardView: View {
    let session: PracticeSession
    let showsDate: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.startedAt.formatted(
                        date: showsDate ? .abbreviated : .omitted,
                        time: .shortened
                    ))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
                    Spacer()
                    Text("\(session.mode == .smart ? "智能" : "自由") · \(DurationPicker.title(for: Int(session.timeLimitSeconds)))")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.accent)
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(String(format: "%.0f", session.wpm))
                        .font(Theme.mono(28, weight: .bold))
                        .foregroundColor(Theme.accent)
                    Text("WPM")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Text(String(format: "%.1f%%", session.accuracy * 100))
                        .font(Theme.mono(15, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                }
                HStack {
                    Text(String(format: "Raw %.0f · 稳定 %.0f", session.rawWPM, session.consistency))
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Text("错误 \(session.errorKeystrokes)")
                        .font(.system(size: 11))
                        .foregroundColor(session.errorKeystrokes > 0 ? Theme.error : Theme.textSecondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.accent.opacity(hovering ? 0.35 : 0), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityHint("打开场次详情")
    }
}
