import SwiftUI

/// 某一天的练习汇总，用于热力图展示
struct DailyPracticeSummary: Hashable, Sendable {
    /// 当天 0 点（Calendar.current.startOfDay）
    var day: Date
    var totalSeconds: Double
    var sessionCount: Int
    var averageAccuracy: Double
}

/// 练习日历热力图：按周对齐，显示截至今天的最近 N 周
struct PracticeHeatmapView: View {
    let entries: [DailyPracticeSummary]
    let weeks: Int
    @Binding var selectedDay: Date?
    @State private var contentWidth: CGFloat = 0

    /// 将练习场次按天聚合，accuracy 按 totalKeystrokes 加权平均
    static func makeEntries(from sessions: [PracticeSession]) -> [DailyPracticeSummary] {
        var grouped: [Date: (seconds: Double, count: Int, weighted: Double, keystrokes: Int, plain: Double)] = [:]
        for session in sessions {
            let day = dayStart(for: session.startedAt)
            var item = grouped[day] ?? (0, 0, 0, 0, 0)
            item.seconds += session.elapsedSeconds
            item.count += 1
            item.weighted += session.accuracy * Double(session.totalKeystrokes)
            item.keystrokes += session.totalKeystrokes
            item.plain += session.accuracy
            grouped[day] = item
        }
        return grouped
            .map { day, item in
                let accuracy = item.keystrokes > 0
                    ? item.weighted / Double(item.keystrokes)
                    : (item.count > 0 ? item.plain / Double(item.count) : 0)
                return DailyPracticeSummary(
                    day: day,
                    totalSeconds: item.seconds,
                    sessionCount: item.count,
                    averageAccuracy: accuracy
                )
            }
            .sorted { $0.day < $1.day }
    }

    static func level(forSeconds seconds: Double) -> Int {
        if seconds <= 0 { return 0 }
        switch seconds {
        case ..<120: return 1
        case ..<300: return 2
        case ..<600: return 3
        default: return 4
        }
    }

    static func dayStart(for date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    static func rangeStart(weeks: Int, today: Date = .now) -> Date {
        let today = dayStart(for: today)
        return Calendar.current.date(byAdding: .day, value: -(weeks * 7 - 1), to: today) ?? today
    }

    static func isVisible(_ day: Date, weeks: Int, today: Date = .now) -> Bool {
        let day = dayStart(for: day)
        return day >= rangeStart(weeks: weeks, today: today) && day <= dayStart(for: today)
    }

    private var today: Date { Self.dayStart(for: Date.now) }

    private var gridStart: Date {
        let calendar = Calendar.current
        let start = Self.rangeStart(weeks: weeks)
        let weekday = calendar.component(.weekday, from: start) // 1 = 周日
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: start) ?? start
    }

    private var columnCount: Int {
        let days = Calendar.current.dateComponents([.day], from: gridStart, to: today).day ?? 0
        return days / 7 + 1
    }

    private var entryByDay: [Date: DailyPracticeSummary] {
        Dictionary(entries.map { (Self.dayStart(for: $0.day), $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static let monthLabelHeight: CGFloat = 14
    private static let legendHeight: CGFloat = 16

    private static let minimumCellSize: CGFloat = 10
    private static let spacingRatio: CGFloat = 0.25

    private var cellSize: CGFloat {
        guard contentWidth > 0 else { return 12 }
        let units = CGFloat(columnCount) + CGFloat(columnCount - 1) * Self.spacingRatio
        let fit = (contentWidth - 24) / units
        return max(fit, Self.minimumCellSize)
    }

    var body: some View {
        let spacing = cellSize * Self.spacingRatio
        let gridWidth = CGFloat(columnCount) * cellSize + CGFloat(columnCount - 1) * spacing
        let isOverflowing = contentWidth > 0 && gridWidth > contentWidth - 24
        let contentHeight = max(Self.monthLabelHeight, spacing) + 7 * cellSize + 6 * spacing + Self.legendHeight + 4
        HStack(alignment: .top, spacing: 0) {
            weekdayColumn(cellSize: cellSize, spacing: spacing)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    heatmap(cellSize: cellSize, spacing: spacing, lookup: entryByDay)
                        .padding(.bottom, isOverflowing ? 12 : 0)
                }
                .frame(height: contentHeight + (isOverflowing ? 12 : 0))
                .onAppear { scrollToLatest(proxy) }
                .onChange(of: weeks) { scrollToLatest(proxy) }
            }
        }
        .frame(height: contentHeight + (isOverflowing ? 12 : 0))
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            contentWidth = width
        }
        .onAppear {
            if selectedDay == nil {
                selectedDay = today
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("练习日历热力图")
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            proxy.scrollTo(columnCount - 1, anchor: .trailing)
        }
    }

    private func heatmap(cellSize: CGFloat, spacing: CGFloat, lookup: [Date: DailyPracticeSummary]) -> some View {
        let days = allDays()
        return VStack(alignment: .trailing, spacing: 4) {
            grid(days: days, cellSize: cellSize, spacing: spacing, lookup: lookup)
            HStack(spacing: 4) {
                Text("少")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.textSecondary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: max(cellSize * 0.7 / 4, 2), style: .continuous)
                        .fill(fillColor(level: level))
                        .frame(width: cellSize * 0.7, height: cellSize * 0.7)
                }
                Text("多")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    private func allDays() -> [Date] {
        let calendar = Calendar.current
        return (0..<columnCount * 7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: gridStart)
        }
    }

    private func weekdayColumn(cellSize: CGFloat, spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            Spacer()
                .frame(height: max(Self.monthLabelHeight - spacing, 0))
            ForEach(0..<7, id: \.self) { row in
                Text(row == 0 || row == 2 || row == 4 ? weekdayName(row) : " ")
                    .font(.system(size: 9))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 20, height: cellSize, alignment: .trailing)
            }
        }
        .padding(.trailing, 2)
    }

    private func weekdayName(_ row: Int) -> String {
        ["一", "二", "三", "四", "五", "六", "日"][row]
    }

    private func grid(days: [Date], cellSize: CGFloat, spacing: CGFloat, lookup: [Date: DailyPracticeSummary]) -> some View {
        let months = monthMarkers(days: days)
        return HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<columnCount, id: \.self) { column in
                VStack(spacing: spacing) {
                    Color.clear
                        .frame(width: cellSize, height: max(Self.monthLabelHeight - spacing, 0))
                        .overlay(alignment: .leading) {
                            Text(months[column] ?? " ")
                                .font(.system(size: 9))
                                .foregroundColor(Theme.textSecondary)
                                .fixedSize()
                        }
                    ForEach(0..<7, id: \.self) { row in
                        let index = column * 7 + row
                        if days.indices.contains(index) {
                            cell(for: days[index], size: cellSize, lookup: lookup)
                        }
                    }
                }
            }
        }
    }

    /// 月份标签跟随每周第一个范围内日期，兼容首周和今天的非完整周
    private func monthMarkers(days: [Date]) -> [Int: String] {
        var markers: [Int: String] = [:]
        var previousMonth = -1
        var lastMarkerColumn = -2
        let formatter = DateFormatter()
        formatter.dateFormat = "M月"
        for column in 0..<columnCount {
            let index = column * 7
            let week = days[index..<min(index + 7, days.count)]
            guard let day = week.first(where: { Self.isVisible($0, weeks: weeks, today: today) }) else { continue }
            let month = Calendar.current.component(.month, from: day)
            if month != previousMonth {
                // 首周只包含月末几天时，避免相邻两列的月份标签互相覆盖
                if column - lastMarkerColumn >= 2 {
                    markers[column] = formatter.string(from: day)
                    lastMarkerColumn = column
                }
                previousMonth = month
            }
        }
        return markers
    }

    @ViewBuilder
    private func cell(for day: Date, size: CGFloat, lookup: [Date: DailyPracticeSummary]) -> some View {
        if Self.isVisible(day, weeks: weeks, today: today) {
            let entry = lookup[day]
            let level = Self.level(forSeconds: entry?.totalSeconds ?? 0)
            let isSelected = selectedDay.map { Self.dayStart(for: $0) == day } ?? false
            Button {
                if isSelected {
                    selectedDay = nil
                } else {
                    selectedDay = day
                }
            } label: {
                RoundedRectangle(cornerRadius: max(size / 4, 2), style: .continuous)
                    .fill(fillColor(level: level))
                    .frame(width: size, height: size)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: max(size / 4, 2), style: .continuous)
                                .stroke(Theme.textPrimary, lineWidth: 1.5)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(tooltip(for: day, entry: entry))
            .accessibilityLabel(accessibilityText(for: day, entry: entry))
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    private func fillColor(level: Int) -> Color {
        switch level {
        case 1: return Theme.accent.opacity(0.25)
        case 2: return Theme.accent.opacity(0.45)
        case 3: return Theme.accent.opacity(0.7)
        case 4: return Theme.accent
        default: return Theme.surface
        }
    }

    private func tooltip(for day: Date, entry: DailyPracticeSummary?) -> String {
        let date = DateFormatter()
        date.dateFormat = "M月d日"
        guard let entry, entry.sessionCount > 0 else {
            return "\(date.string(from: day)) · 无练习记录"
        }
        return String(
            format: "%@ · %d场 · %d分钟 · 平均准确率 %.1f%%",
            date.string(from: day),
            entry.sessionCount,
            Int((entry.totalSeconds / 60).rounded()),
            entry.averageAccuracy * 100
        )
    }

    private func accessibilityText(for day: Date, entry: DailyPracticeSummary?) -> String {
        let date = DateFormatter()
        date.dateFormat = "yyyy年M月d日"
        guard let entry, entry.sessionCount > 0 else {
            return "\(date.string(from: day))，无练习记录"
        }
        return String(
            format: "%@，%d场练习，共%d分钟，平均准确率 %.1f%%",
            date.string(from: day),
            entry.sessionCount,
            Int((entry.totalSeconds / 60).rounded()),
            entry.averageAccuracy * 100
        )
    }
}
