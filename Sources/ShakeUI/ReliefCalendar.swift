import SwiftUI

struct CalendarTray: View {
    @Binding var month: Date
    @Binding var day: Date
    var counts: [String: Int]? = nil
    var recordFeedback = false
    var onSelect: ((Date) -> Void)? = nil
    var calendar = reliefCalendar

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                Text(printed(month, "yyyy / MM", zone: calendar.timeZone)).font(.system(.title2, design: .monospaced, weight: .light))
                Spacer()
                RoundKey(symbol: "chevron.left", title: "上个月") { move(-1) }
                RoundKey(symbol: "chevron.right", title: "下个月") { move(1) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                    Text($0).font(.caption).foregroundStyle(Alloy.muted).accessibilityHidden(true)
                }
                ForEach(Array(dates.enumerated()), id: \.offset) { _, value in
                    if let value {
                        dateKey(value, count: counts?[reliefDay(value, zone: calendar.timeZone)] ?? 0)
                    } else {
                        Color.clear.frame(height: 44).accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(11)
        .relief(.rect(cornerRadius: 22), depth: 4)
    }

    private var dates: [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let leading = (calendar.component(.weekday, from: start) + 5) % 7
        return Array(repeating: nil, count: leading) + range.map { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
    }

    private func dateKey(_ value: Date, count: Int) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: value)
        return Button {
            if recordFeedback { RecordFeedback.play(.calendar) }
            day = value
            onSelect?(value)
        } label: {
            VStack(spacing: 4) {
                Text(printed(value, "d", zone: calendar.timeZone)).font(.subheadline.monospacedDigit())
                Capsule().fill(count == 0 ? Color.clear : selected ? Alloy.onDial : Alloy.ink)
                    .frame(width: min(15, CGFloat(count) * 5), height: 2)
            }
            .foregroundStyle(selected ? Alloy.onDial : Alloy.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? Alloy.dial : Color.clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel(printed(value, "M月d日", zone: calendar.timeZone) + (counts == nil ? "" : "，\(count) 条记录"))
        .accessibilityIdentifier("archive.calendar.day." + reliefDay(value, zone: calendar.timeZone))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(_ offset: Int) {
        guard let value = calendar.date(byAdding: .month, value: offset, to: month) else { return }
        if recordFeedback { RecordFeedback.play(.tap) }
        month = value
        if onSelect == nil, counts != nil {
            day = calendar.dateInterval(of: .month, for: value)?.start ?? value
        }
    }
}
