import SwiftUI
import ShakeCore
#if os(iOS)
import UIKit
#endif

public enum Alloy {
    public static let canvas = swatch(0xDCDCDE)
    public static let surface = swatch(0xDBDBDB)
    public static let litFace = swatch(0xE3E3E4)
    public static let foot = swatch(0xDADADA)
    public static let well = swatch(0xDADADA)
    public static let rim = swatch(0xE8E9EB)
    public static let shade = swatch(0xBFBFC0)
    public static let ink = swatch(0x0D0D0D)
    public static let muted = swatch(0x515154)
    public static let line = swatch(0xCCCCCE)
    public static let accent = swatch(0x454548)
    public static let dial = swatch(0x242426)
    public static let onDial = swatch(0xE8E9EB)
    fileprivate static let dialHighlight = swatch(0x414144)
    fileprivate static let dialShade = swatch(0x171719)

    private static func swatch(_ value: UInt32) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255, opacity: 1)
    }
}

extension View {
    public func relief<S: InsettableShape>(_ shape: S, inset: Bool = false, depth: CGFloat = 4, dark: Bool = false) -> some View {
        background {
            if inset {
                shape.fill(Alloy.well
                    .shadow(.inner(color: .black.opacity(0.19), radius: depth * 0.95,
                                   x: depth * 0.52, y: depth * 0.72))
                    .shadow(.inner(color: .black.opacity(0.1), radius: depth * 0.32,
                                   x: depth * 0.22, y: depth * 0.30))
                    .shadow(.inner(color: .white.opacity(0.68), radius: depth * 0.8,
                                   x: -depth * 0.46, y: -depth * 0.55)))
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(stops: [
                                .init(color: .black.opacity(0.12), location: 0),
                                .init(color: .clear, location: 0.56),
                                .init(color: .white.opacity(0.52), location: 1)
                            ], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1
                        )
                        .blur(radius: 0.4)
                    }
            } else {
                shape.fill(
                    LinearGradient(stops: [
                        .init(color: dark ? Alloy.dialHighlight : Alloy.litFace, location: 0),
                        .init(color: dark ? Alloy.dial : Alloy.canvas, location: 0.48),
                        .init(color: dark ? Alloy.dialShade : Alloy.foot, location: 1)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(stops: [
                            .init(color: .white.opacity(dark ? 0.31 : 0.66), location: 0),
                            .init(color: .white.opacity(0.06), location: 0.52),
                            .init(color: dark ? .black.opacity(0.55) : Alloy.shade.opacity(0.51), location: 1)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.35
                    )
                    .blur(radius: 0.45)
                }
                .shadow(color: .white.opacity(0.60), radius: depth * 1.13,
                        x: -depth * 0.52, y: -depth * 0.59)
                .shadow(color: .black.opacity(0.13), radius: depth * 0.66,
                        x: depth * 0.39, y: depth * 0.69)
                .shadow(color: .black.opacity(0.07), radius: depth * 1.45,
                        x: depth * 0.58, y: depth * 1.12)
            }
        }
    }

    func pageWidth(_ limit: CGFloat = 980) -> some View {
        frame(maxWidth: limit)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    func dismissEditingOnOutsideTap(active: Bool, _ dismiss: @escaping () -> Void) -> some View {
        #if os(iOS)
        background {
            if active { OutsideEditingTap(dismiss: dismiss) }
        }
        #else
        background {
            if active { Color.clear.contentShape(Rectangle()).onTapGesture(perform: dismiss) }
        }
        #endif
    }
}

public struct KeyPress: ButtonStyle {
    let sinksOnPress: Bool

    public init(sinksOnPress: Bool = false) { self.sinksOnPress = sinksOnPress }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if sinksOnPress && configuration.isPressed {
                    Color.clear.relief(Circle(), inset: true, depth: 3)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.36)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct CategoryBank: View {
    enum Purpose: String {
        case quickRecord = "quick."
        case editor = "record.editor.category."
        case filter = "record.filter."

        var label: String {
            switch self {
            case .quickRecord: "快速记录"
            case .editor: "记录类别"
            case .filter: "筛选类别"
            }
        }

        func buttonLabel(_ category: ShakeCore.Category) -> String {
            switch self {
            case .quickRecord: "记录" + category.title
            case .editor: category.title
            case .filter: "筛选" + category.title
            }
        }
    }

    var selection: Set<ShakeCore.Category> = []
    var categories = ShakeCore.Category.allCases
    var purpose: Purpose = .quickRecord
    let select: (ShakeCore.Category) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2),
                                 count: dynamicType.isAccessibilitySize ? 3 : categories.count), spacing: 3) {
            ForEach(categories) { topic in
                let selected = selection.contains(topic)
                Button { select(topic) } label: {
                    Image(systemName: topic.systemImage)
                        .font(.system(size: 22, weight: selected ? .semibold : .medium))
                        .frame(width: 42, height: 42)
                        .background {
                            if selected { Color.clear.relief(Circle(), inset: true, depth: 3) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 53)
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeyPress())
                .accessibilityLabel(purpose.buttonLabel(topic))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(purpose.rawValue + topic.rawValue)
                #if os(macOS)
                .help(purpose.buttonLabel(topic))
                #endif
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 3)
        .relief(.rect(cornerRadius: 25), depth: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(purpose.label)
    }
}

#if os(iOS)
private struct OutsideEditingTap: UIViewRepresentable {
    let dismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WindowObserver {
        let view = WindowObserver()
        view.isUserInteractionEnabled = false
        view.windowChanged = { [weak coordinator = context.coordinator] in coordinator?.attach(to: $0) }
        return view
    }

    func updateUIView(_ view: WindowObserver, context: Context) {
        context.coordinator.dismiss = dismiss
    }

    static func dismantleUIView(_ view: WindowObserver, coordinator: Coordinator) {
        coordinator.attach(to: nil)
    }

    final class WindowObserver: UIView {
        var windowChanged: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged?(window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var dismiss: (() -> Void)?
        private weak var window: UIWindow?
        private lazy var tap: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(finishEditing))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        func attach(to window: UIWindow?) {
            guard self.window !== window else { return }
            self.window?.removeGestureRecognizer(tap)
            self.window = window
            window?.addGestureRecognizer(tap)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var target = touch.view
            while let view = target {
                if view is UITextInput { return false }
                target = view.superview
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func finishEditing() { dismiss?() }
    }
}
#endif

struct RoundKey: View {
    let symbol: String
    let title: String
    var diameter: CGFloat = 44
    var symbolSize: CGFloat? = nil
    var inset = false
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize ?? (diameter >= 54 ? 23 : 16), weight: .medium))
                .foregroundStyle(Alloy.ink)
                .frame(width: diameter, height: diameter)
                .relief(Circle(), inset: inset || selected, depth: 3)
                .contentShape(Circle())
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if os(macOS)
        .help(title)
        #endif
    }
}

struct ActionKey: View {
    let title: String
    var symbol = "arrow.right"
    var strong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(strong ? Alloy.accent : Alloy.ink)
                .frame(maxWidth: .infinity, minHeight: 49)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .relief(Capsule(), depth: strong ? 4 : 2)
                .overlay {
                    if strong { Capsule().strokeBorder(Alloy.accent.opacity(0.24), lineWidth: 1) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(KeyPress())
    }
}

public struct ReliefActionLabel: View {
    let title: String
    let symbol: String?
    let prominent: Bool
    let busy: Bool

    public init(_ title: String, symbol: String? = nil, prominent: Bool = false, busy: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.prominent = prominent
        self.busy = busy
    }

    public var body: some View {
        HStack(spacing: 7) {
            if busy {
                ProgressView().controlSize(.small)
                    .tint(prominent ? Alloy.onDial : Alloy.accent)
                    .accessibilityHidden(true)
            } else if let symbol {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            Text(title)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(prominent ? Alloy.onDial : Alloy.ink)
        .padding(.horizontal, 15)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .relief(Capsule(), depth: 3, dark: prominent)
        .contentShape(Capsule())
    }
}

public struct ReliefActionButton: View {
    let label: ReliefActionLabel
    let role: ButtonRole?
    let action: () -> Void

    public init(_ title: String, symbol: String? = nil, prominent: Bool = false, busy: Bool = false,
                role: ButtonRole? = nil, action: @escaping () -> Void) {
        label = ReliefActionLabel(title, symbol: symbol, prominent: prominent, busy: busy)
        self.role = role
        self.action = action
    }

    public var body: some View {
        Button(role: role, action: action) { label }
            .buttonStyle(KeyPress())
            .disabled(label.busy)
    }
}

struct ChoiceKey: View {
    let title: String
    let selected: Bool
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title)
            }
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(Alloy.ink)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 44)
            .relief(.rect(cornerRadius: 12), inset: selected, depth: selected ? 3 : 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#if os(macOS)
struct ReliefSheet<Content: View, Actions: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 15)
            GroovedRule()
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            GroovedRule()
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                actions()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .foregroundStyle(Alloy.ink)
        .background(Alloy.canvas.ignoresSafeArea())
    }
}
#endif

struct GroovedRule: View {
    var body: some View {
        Rectangle().fill(Alloy.line.opacity(0.71)).frame(height: 1)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Alloy.rim.opacity(0.73)).frame(height: 1).offset(y: 1)
            }
            .accessibilityHidden(true)
    }
}

struct RecordImage: View {
    let store: ShakeStore
    let record: LifeRecord
    var prefersPreview = false

    var body: some View {
        GeometryReader { size in
            if let refs = record.media,
               let bytes = (prefersPreview ? try? store.media.data(refs.preview) : nil)
                   ?? (try? store.media.data(refs.thumbnail)) {
                RecordPhoto(data: bytes)
                    .frame(width: size.size.width, height: size.size.height)
                    .clipped()
            } else {
                Alloy.well.overlay {
                    Image(systemName: record.category.systemImage)
                        .font(.title3.weight(.medium)).foregroundStyle(Alloy.muted)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension LifeRecord {
    private var enteredTitle: String? {
        [payload.title, payload.activity, payload.content, payload.note]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
    }

    var displayTitle: String { enteredTitle ?? summary }

    var phoneListTitle: String {
        guard category == .food else { return displayTitle }
        return enteredTitle ?? payload.meal?.title ?? "饮食记录"
    }
}

struct ReliefRecordRow: View {
    let store: ShakeStore
    let record: LifeRecord
    var showsTimestamp = false
    var showsChevron = true
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 60

    var body: some View {
        HStack(spacing: 11) {
            RecordImage(store: store, record: record)
                .frame(width: 43, height: 43)
                .clipShape(.rect(cornerRadius: 9))
                .padding(2)
                .relief(.rect(cornerRadius: 11), inset: true, depth: 2)
            VStack(alignment: .leading, spacing: 5) {
                #if os(iOS)
                let title = record.phoneListTitle
                #else
                let title = record.displayTitle
                #endif
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Label(showsTimestamp ? printed(record.capturedAt, "MM/dd HH:mm", zone: record.captureTimeZone)
                      : record.category.title, systemImage: record.category.systemImage)
                    .font(.caption).foregroundStyle(Alloy.muted)
            }
            Spacer(minLength: 4)
            if showsChevron {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Alloy.muted).accessibilityHidden(true)
            }
        }
        .frame(minHeight: rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

func printed(_ date: Date, _ format: String, zone: TimeZone = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = ShakeTheme.locale
    formatter.timeZone = zone
    formatter.dateFormat = format
    return formatter.string(from: date)
}

var reliefCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    return calendar
}

func reliefDay(_ date: Date, zone: TimeZone = .current) -> String {
    date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day().dateSeparator(.dash))
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct RecessMessage: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(Alloy.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relief(.rect(cornerRadius: 17), inset: true, depth: 3)
    }
}
