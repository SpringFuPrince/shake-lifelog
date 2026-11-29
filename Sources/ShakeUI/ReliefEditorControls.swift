import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor
enum RecordFeedback {
    case tap, photo, choice, duration, calendar, save, warning, weightTick, weightMajor, timeTick

    #if os(iOS)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    #endif

    static func play(_ feedback: Self) {
        #if os(iOS)
        switch feedback {
        case .tap: soft.impactOccurred(intensity: 0.55)
        case .photo: medium.impactOccurred(intensity: 0.55)
        case .choice: selection.selectionChanged()
        case .duration: light.impactOccurred(intensity: 0.85)
        case .calendar: light.impactOccurred(intensity: 0.53)
        case .save: notification.notificationOccurred(.success)
        case .warning: notification.notificationOccurred(.warning)
        case .weightTick:
            soft.impactOccurred(intensity: 0.32)
            soft.prepare()
        case .weightMajor:
            medium.impactOccurred(intensity: 0.47)
            medium.prepare()
        case .timeTick:
            rigid.impactOccurred(intensity: 0.39)
            rigid.prepare()
        }
        #endif
    }

    static func prepareWeight() {
        #if os(iOS)
        soft.prepare()
        medium.prepare()
        #endif
    }

    static func prepareWheel() {
        #if os(iOS)
        rigid.prepare()
        #endif
    }
}

struct WeightRuler: View {
    @Binding var weight: String
    @State private var dragOrigin: Int?
    @State private var lastFeedbackTime: TimeInterval = -.infinity
    private let spacing: CGFloat = 10
    private let maximum = Int.max / 4

    private var tick: Int {
        guard let value = Double(weight.trimmed.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0 else { return 600 }
        return Int(max(1, min((value * 10).rounded(), Double(maximum))))
    }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(weight.trimmed.isEmpty ? "—" : formattedWeight)
                        .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("kg").font(.subheadline).foregroundStyle(Alloy.muted)
                }
                if weight.trimmed.isEmpty {
                    Text("左右滑动填写").font(.caption).foregroundStyle(Alloy.muted)
                }
            }
            .accessibilityHidden(true)

            Canvas { context, size in
                let sideCount = Int((size.width / (2 * spacing)).rounded(.up))
                for offset in -sideCount...sideCount {
                    let mark = tick + offset
                    guard mark > 0, mark <= maximum else { continue }
                    let x = size.width / 2 + CGFloat(offset) * spacing
                    let major = mark.isMultiple(of: 10)
                    let height: CGFloat = major ? 24 : mark.isMultiple(of: 5) ? 17 : 10
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 24))
                    line.addLine(to: CGPoint(x: x, y: 24 + height))
                    context.stroke(line, with: .color(major ? Alloy.accent : Alloy.muted.opacity(0.55)), lineWidth: 1)
                    if major {
                        context.draw(
                            Text(String(mark / 10)).font(.caption2.monospacedDigit()).foregroundColor(Alloy.muted),
                            at: CGPoint(x: x, y: 61)
                        )
                    }
                }
            }
            .frame(height: 77)
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.13),
                    .init(color: .black, location: 0.87),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .top) {
                Capsule().fill(Alloy.ink).frame(width: 2.5, height: 36).padding(.top, 13)
                    .allowsHitTesting(false)
            }
            .relief(.rect(cornerRadius: 14), inset: true, depth: 3)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if dragOrigin == nil {
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            dragOrigin = tick
                            RecordFeedback.prepareWeight()
                        }
                        guard let origin = dragOrigin else { return }
                        setTick(origin - Int((value.translation.width / spacing).rounded()))
                    }
                    .onEnded { value in
                        guard let origin = dragOrigin else { return }
                        dragOrigin = nil
                        let projectedTravel = value.predictedEndTranslation.width - value.translation.width
                        let momentum = min(48, max(-48, Int((projectedTravel / (spacing * 3)).rounded())))
                        setTick(origin - Int((value.translation.width / spacing).rounded()) - momentum)
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("体重刻度")
            .accessibilityValue(weight.isEmpty ? "未填写" : formattedWeight + " 千克")
            .accessibilityIdentifier("editor.weightRuler")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: setTick(tick + 1)
                case .decrement: setTick(tick - 1)
                @unknown default: break
                }
            }
        }
        .padding(12)
        .relief(.rect(cornerRadius: 18), depth: 3)
    }

    private var formattedWeight: String {
        let text = weight.trimmed.replacingOccurrences(of: ",", with: ".")
        if !text.contains("."), !text.lowercased().contains("e") { return text + ".0" }
        return text
    }

    private func setTick(_ proposed: Int) {
        let value = min(maximum, max(1, proposed))
        let previous = tick
        guard value != previous || weight.isEmpty else { return }
        weight = "\(value / 10).\(value % 10)"
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastFeedbackTime >= 0.035 {
            let major = value.isMultiple(of: 10) || value / 10 != previous / 10
            RecordFeedback.play(major ? .weightMajor : .weightTick)
            lastFeedbackTime = now
        }
    }
}

struct DurationControl: View {
    @Binding var duration: String
    let focus: FocusState<EditorFocus?>.Binding
    @State private var draft = ""

    private var value: Int { max(0, Int(duration.trimmed) ?? 0) }
    private var isEditing: Bool { focus.wrappedValue == .duration }

    private var minutes: Binding<String> {
        Binding(get: { draft }, set: { input in
            let digits = input.filter { ("0"..."9").contains($0) }
            guard digits != draft else { return }
            if digits.isEmpty {
                draft = ""
                duration = ""
            } else if let number = Int(digits) {
                draft = String(number)
                duration = number == 0 ? "" : draft
            }
        })
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundKey(symbol: "minus", title: "减少十分钟") { adjust(increasing: false) }
                .buttonRepeatBehavior(.enabled)
                .disabled(value == 0)
                .accessibilityIdentifier("editor.duration.previous")
            VStack(spacing: 3) {
                durationInput
                Text("分钟").font(.caption).foregroundStyle(Alloy.muted)
            }
            .frame(maxWidth: .infinity)
            RoundKey(symbol: "plus", title: "增加十分钟") { adjust(increasing: true) }
                .buttonRepeatBehavior(.enabled)
                .disabled(value == Int.max)
                .accessibilityIdentifier("editor.duration.next")
        }
        .padding(8)
        .relief(.rect(cornerRadius: 16), inset: true, depth: 3)
    }

    private var durationInput: some View {
        let display = value == 0 ? "—" : String(value)
        return ZStack {
            TextField("运动时长", text: minutes, prompt: Text(display).foregroundStyle(Alloy.muted))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .focused(focus, equals: .duration)
                .submitLabel(.done)
                .onSubmit { focus.wrappedValue = nil }
                .accessibilityIdentifier("editor.duration.value")
                .opacity(isEditing ? 1 : 0)
                .allowsHitTesting(isEditing)
                .accessibilityHidden(!isEditing)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            if !isEditing {
                Button {
                    RecordFeedback.play(.tap)
                    draft = ""
                    focus.wrappedValue = .duration
                } label: {
                    Text(display)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeyPress())
                .accessibilityLabel("修改运动时长")
                .accessibilityValue(value == 0 ? "未填写" : display)
                .accessibilityIdentifier("editor.duration.edit")
            }
        }
        .font(.system(.title, design: .monospaced).weight(.semibold))
        .frame(minHeight: 44)
    }

    private func adjust(increasing: Bool) {
        focus.wrappedValue = nil
        let updated = increasing ? value + min(10, Int.max - value) : max(0, value - 10)
        guard updated != value else { return }
        RecordFeedback.play(.duration)
        duration = updated == 0 ? "" : String(updated)
    }
}

struct OccurrenceEditor: View {
    let original: Date
    let close: () -> Void
    let apply: (Date) -> Void
    @State private var month: Date
    @State private var day: Date
    @State private var hour: Int
    @State private var minute: Int
    private let calendar: Calendar

    init(date: Date, zone: TimeZone, close: @escaping () -> Void, apply: @escaping (Date) -> Void) {
        var calendar = reliefCalendar
        calendar.timeZone = zone
        self.calendar = calendar
        original = date
        self.close = close
        self.apply = apply
        _month = State(initialValue: date)
        _day = State(initialValue: date)
        let components = calendar.dateComponents([.hour, .minute], from: date)
        _hour = State(initialValue: components.hour ?? 0)
        _minute = State(initialValue: components.minute ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("发生时间").font(.title2.weight(.medium)).accessibilityAddTraits(.isHeader)
                Spacer()
                RoundKey(symbol: "xmark", title: "关闭") { RecordFeedback.play(.tap); close() }
            }
            .padding(.vertical, 12)
            .pageWidth(450)
            ScrollView {
                CalendarTray(month: $month, day: $day, recordFeedback: true, calendar: calendar)
                    .padding(.vertical, 5)
                    .pageWidth(450)
            }
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Text("小时").frame(maxWidth: .infinity)
                    Text("分钟").frame(maxWidth: .infinity)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Alloy.muted)
                .accessibilityHidden(true)
                HStack(spacing: 10) {
                    ClockWheel(title: "小时", key: "hour", limit: 24, value: $hour)
                    ClockWheel(title: "分钟", key: "minute", limit: 60, value: $minute)
                }
                .background {
                    Capsule().fill(Alloy.line.opacity(0.75)).frame(height: 34)
                        .accessibilityHidden(true)
                }
                if proposedDate == nil {
                    Text("该日期没有这个本地时间，请选择其他时间。")
                        .font(.footnote).foregroundStyle(Alloy.ink)
                }
            }
            .padding(.top, 7)
            .pageWidth(450)
            ActionKey(title: "应用时间", symbol: "checkmark", strong: true) {
                if let date = proposedDate {
                    RecordFeedback.play(.calendar)
                    apply(date)
                }
            }
            .disabled(proposedDate == nil)
            .accessibilityIdentifier("editor.time.apply")
            .padding(.vertical, 10)
            .pageWidth(450)
        }
        .background(Alloy.canvas.ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 430, minHeight: 630)
        #endif
    }

    private var proposedDate: Date? {
        let originalTime = calendar.dateComponents([.hour, .minute], from: original)
        if calendar.isDate(day, inSameDayAs: original), hour == originalTime.hour, minute == originalTime.minute {
            return original
        }
        guard let value = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day, matchingPolicy: .strict),
              calendar.isDate(value, inSameDayAs: day) else { return nil }
        return value
    }
}

#if os(macOS)
private struct ClockWheel: View {
    let title: String
    let key: String
    let limit: Int
    @Binding var value: Int

    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let rowHeight: CGFloat = 31

    var body: some View {
        let steps = Int((drag / rowHeight).rounded())
        let remainder = drag - CGFloat(steps) * rowHeight
        return ZStack {
            ForEach(-3...3, id: \.self) { row in
                let y = CGFloat(row) * rowHeight + remainder
                let distance = min(3, abs(y / rowHeight))
                Text(String(format: "%02d", wrapped(value + row - steps)))
                    .font(.system(size: 26 - 3 * distance, weight: distance < 0.5 ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(Alloy.ink)
                    .opacity(max(0.08, 1 - 0.30 * distance))
                    .offset(y: y)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: rowHeight * 5)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 5)
                .updating($drag) { change, state, _ in state = change.translation.height }
                .onEnded { change in
                    let travel = change.translation.height
                    let extra = min(rowHeight * 5, max(-rowHeight * 5, change.predictedEndTranslation.height - travel))
                    let count = Int(((travel + extra) / rowHeight).rounded())
                    select(value - count)
                }
        )
        .onTapGesture(coordinateSpace: .local) { point in
            let steps = Int(((point.y - rowHeight * 2.5) / rowHeight).rounded())
            select(value + steps)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(String(format: "%02d", value))
        .accessibilityIdentifier("editor.clock." + key)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(value + 1)
            case .decrement: select(value - 1)
            @unknown default: break
            }
        }
    }

    private func wrapped(_ number: Int) -> Int { (number % limit + limit) % limit }

    private func select(_ number: Int) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            value = wrapped(number)
        }
    }
}
#endif
