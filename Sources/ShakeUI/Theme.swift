import SwiftUI
import ShakeCore

public enum ShakeTheme {
    public static let onAccent = Alloy.onDial
    public static let ink = Alloy.ink
    public static let secondary = Alloy.muted
    public static let locale = Locale(identifier: "zh-Hans-CN")
    public static let accent = Alloy.dial
    public static let paper = Alloy.canvas
    public static let card = Alloy.surface
    public static let mutedInk = Alloy.muted
    public static let separator = Alloy.line

    public static func dateTime(in zone: TimeZone = .current) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: zone).year().month(.wide).day().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }

    public static func clock(in zone: TimeZone = .current) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: zone).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }
}

public extension ShakeCore.Category {
    var color: Color {
        switch self {
        case .food: Color(red: 0.53, green: 0.34, blue: 0.13)
        case .weight: Color(red: 0.15, green: 0.41, blue: 0.43)
        case .mood: Color(red: 0.46, green: 0.35, blue: 0.57)
        case .knowledge: Color(red: 0.24, green: 0.37, blue: 0.60)
        case .sport, .daily: Color(red: 0.30, green: 0.42, blue: 0.22)
        }
    }
}

public struct RecordPhoto: View {
    let data: Data?
    var contentMode: ContentMode = .fill
    public init(data: Data?, contentMode: ContentMode = .fill) { self.data = data; self.contentMode = contentMode }
    public var body: some View {
        Group {
            #if os(iOS)
            if let data, let image = UIImage(data: data) { Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode) }
            else { placeholder }
            #else
            if let data, let image = NSImage(data: data) { Image(nsImage: image).resizable().aspectRatio(contentMode: contentMode) }
            else { placeholder }
            #endif
        }
    }
    private var placeholder: some View {
        ZStack { ShakeTheme.paper; Image(systemName: "photo").foregroundStyle(ShakeTheme.secondary) }
    }
}

public struct ShakeCard: ViewModifier {
    public init() {}
    public func body(content: Content) -> some View {
        content.relief(.rect(cornerRadius: 20), depth: 4)
    }
}
