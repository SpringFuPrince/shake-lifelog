import SwiftUI
import ShakeUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum CameraLens {
    case rear, front

    var label: String {
        switch self {
        case .rear: "后置"
        case .front: "前置"
        }
    }

    #if targetEnvironment(simulator)
    var sample: String {
        self == .rear ? "Ginkgo" : "Noodles"
    }
    #endif
}

struct CameraDial: View {
    static let touchPadding: CGFloat = 11

    let size: CGFloat
    let zoom: CGFloat
    var lens: CameraLens? = nil
    let canShoot: Bool
    let zoomTo: (CGFloat) -> Void
    var toggleFacing: (() -> Bool)? = nil
    let shoot: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle: Double = 0
    @State private var dragging = false
    @State private var shutterPressed = false
    @State private var travel: Double = 0
    @State private var initialZoom: CGFloat = 1
    @State private var lastTouchAngle: Double?
    @State private var detent = 0
    @State private var feedbackTime: TimeInterval = -.infinity
    @State private var turns = RingTurns()
    @State private var recoil: Task<Void, Never>?

    private var hitSize: CGFloat { size + Self.touchPadding * 2 }

    var body: some View {
        ZStack {
            knob
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            Color.clear
                .frame(width: hitSize, height: hitSize)
                .contentShape(RingHitArea(innerRadius: size * 0.35), eoFill: true)
                .gesture(ringGesture)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("变焦环")
                .accessibilityValue((lens.map { $0.label + "，" } ?? "") + String(format: "%.2f 倍", zoom))
                .accessibilityIdentifier("camera.ring")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: adjustZoom(by: 1.15)
                    case .decrement: adjustZoom(by: 1 / 1.15)
                    @unknown default: break
                    }
                }
                .accessibilityActions {
                    if let lens, let toggleFacing {
                        Button(lens == .rear ? "切换前置镜头" : "切换后置镜头") {
                            if toggleFacing() { CameraFeedback.impact(.lens) }
                        }
                    }
                }

            Button {
                CameraFeedback.shutter()
                shoot()
            } label: { Color.clear }
                .buttonStyle(ShutterButtonStyle(size: size * 0.70) { pressed in
                    withAnimation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.72)) {
                        shutterPressed = pressed
                    }
                })
                .disabled(!canShoot)
                .accessibilityLabel("拍摄")
                .accessibilityIdentifier("camera.shutter")
        }
        .frame(width: hitSize, height: hitSize)
        .onDisappear { recoil?.cancel() }
    }

    private var knob: some View {
        ZStack {
            Circle().fill(CameraFinish.dark.opacity(0.19))
                .frame(width: size * 0.985, height: size * 0.985)
                .blur(radius: size * 0.062)
                .offset(x: size * 0.024, y: size * 0.048)
            Circle().fill(CameraFinish.dark.opacity(0.23))
                .frame(width: size * 0.977, height: size * 0.977)
                .blur(radius: size * 0.024)
                .offset(x: size * 0.012, y: size * 0.028)
            CameraKnobModel(rotation: angle, pressDepth: shutterPressed ? 1 : 0)
                .frame(width: size * 1.22, height: size * 1.22)
        }
        .frame(width: size, height: size)
    }

    private var ringGesture: some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                if !dragging {
                    recoil?.cancel()
                    dragging = true
                    travel = 0
                    detent = 0
                    initialZoom = zoom
                    lastTouchAngle = touchAngle(value.startLocation)
                    CameraFeedback.prepare()
                }
                guard let current = touchAngle(value.location) else {
                    lastTouchAngle = nil
                    return
                }
                if let previous = lastTouchAngle {
                    travel += RingTurns.delta(from: previous, to: current)
                    angle = min(74, max(-74, travel))
                    let effectiveTravel = travel.sign == .minus ? -max(0, -travel - 3) : max(0, travel - 3)
                    zoomTo(initialZoom * CGFloat(pow(2, min(8, max(-8, effectiveTravel / 76)))))
                    let step = Int(travel / 8)
                    let now = ProcessInfo.processInfo.systemUptime
                    if step != detent, now - feedbackTime >= 0.032 {
                        CameraFeedback.impact(.tick)
                        feedbackTime = now
                    }
                    detent = step
                }
                lastTouchAngle = current
            }
            .onEnded { _ in
                guard dragging else { return }
                dragging = false
                lastTouchAngle = nil
                let turned = travel
                travel = 0
                if let toggleFacing, turns.register(turned, at: ProcessInfo.processInfo.systemUptime), toggleFacing() {
                    CameraFeedback.impact(.lens)
                }
                withAnimation(reduceMotion ? nil : .interpolatingSpring(mass: 0.48, stiffness: 640, damping: 25)) {
                    angle = 0
                }
                guard abs(turned) >= 5 else { return }
                recoil = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 20 : 96))
                    if !Task.isCancelled { CameraFeedback.impact(.release) }
                }
            }
    }

    private func touchAngle(_ point: CGPoint) -> Double? {
        let x = Double(point.x - hitSize / 2)
        let y = Double(point.y - hitSize / 2)
        guard hypot(x, y) >= Double(size * 0.18) else { return nil }
        return atan2(y, x) * 180 / .pi
    }

    private func adjustZoom(by factor: CGFloat) {
        zoomTo(zoom * factor)
        CameraFeedback.impact(.tick)
    }
}

struct RingTurns {
    private var leftTurn: TimeInterval?

    mutating func register(_ degrees: Double, at time: TimeInterval) -> Bool {
        if degrees >= 23 { leftTurn = nil }
        guard degrees <= -23 else { return false }
        if let leftTurn, (0...1.45).contains(time - leftTurn) {
            self.leftTurn = nil
            return true
        }
        leftTurn = time
        return false
    }

    static func delta(from previous: Double, to current: Double) -> Double {
        let change = (current - previous).truncatingRemainder(dividingBy: 360)
        if change > 180 { return change - 360 }
        if change < -180 { return change + 360 }
        return change
    }
}

private struct RingHitArea: Shape {
    let innerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: rect)
        path.addEllipse(in: CGRect(x: rect.midX - innerRadius, y: rect.midY - innerRadius,
                                  width: 2 * innerRadius, height: 2 * innerRadius))
        return path
    }
}

private struct ShutterButtonStyle: ButtonStyle {
    let size: CGFloat
    let setPressed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .contentShape(Circle())
            .onChange(of: configuration.isPressed) { _, pressed in setPressed(pressed) }
            .onDisappear { setPressed(false) }
    }
}

enum CameraFinish {
    // Previous warm camera palette, retained for visual comparison.
    // static let porcelain = Color(red: 0.959, green: 0.947, blue: 0.927)
    // static let enamel = Color(red: 0.884, green: 0.863, blue: 0.833)
    // static let matteHighlight = Color(red: 0.929, green: 0.913, blue: 0.887)
    // static let edge = Color(red: 0.553, green: 0.517, blue: 0.466)
    // static let dark = Color(red: 0.115, green: 0.102, blue: 0.092)
    static let porcelain = Alloy.canvas
    static let enamel = Alloy.well
    static let matteHighlight = Alloy.litFace
    static let edge = Alloy.muted
    static let dark = Alloy.dial
    static let ready = Color(red: 0.20, green: 0.83, blue: 0.34)
}

struct CameraBody: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [CameraFinish.porcelain, CameraFinish.matteHighlight, CameraFinish.enamel],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.27), .clear], center: UnitPoint(x: 0.19, y: 0.32),
                           startRadius: 25, endRadius: 355)
            MatteGrain()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CameraDockWell: View {
    var body: some View {
        let shape = Capsule()
        shape
            .fill(LinearGradient(colors: [CameraFinish.matteHighlight, CameraFinish.enamel],
                                 startPoint: .leading, endPoint: .trailing)
                .shadow(.inner(color: CameraFinish.dark.opacity(0.22), radius: 7, x: 1.4, y: 5))
                .shadow(.inner(color: CameraFinish.edge.opacity(0.17), radius: 2.5, x: 0.5, y: 1.6))
                .shadow(.inner(color: .white.opacity(0.58), radius: 6, x: -1, y: -3.5)))
            .overlay { MatteGrain().clipShape(shape) }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(stops: [
                        .init(color: CameraFinish.dark.opacity(0.10), location: 0),
                        .init(color: .clear, location: 0.55),
                        .init(color: .white.opacity(0.52), location: 1)
                    ], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
                .blur(radius: 0.7)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct MatteGrain: View {
    var body: some View {
        Canvas { context, size in
            let pitch: CGFloat = 3.6
            var highlights = Path()
            var shadows = Path()
            for row in 0..<Int(size.height / pitch) {
                for column in 0..<Int(size.width / pitch) {
                    let seed = (row * 1543 ^ column * 2539 ^ (row * column * 17)) & 255
                    let x = CGFloat(column) * pitch + CGFloat(seed & 7) * 0.38
                    let y = CGFloat(row) * pitch + CGFloat((seed >> 3) & 7) * 0.38
                    let diameter: CGFloat = seed.isMultiple(of: 5) ? 0.95 : 0.55
                    let dot = CGRect(x: x, y: y, width: diameter, height: diameter)
                    if seed.isMultiple(of: 2) { highlights.addEllipse(in: dot) }
                    else { shadows.addEllipse(in: dot) }
                }
            }
            context.fill(highlights, with: .color(.white.opacity(0.13)))
            context.fill(shadows, with: .color(CameraFinish.edge.opacity(0.08)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
private enum CameraFeedback {
    enum Event { case tick, lens, release }

    #if os(iOS)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)

    static func prepare() {
        rigid.prepare()
        soft.prepare()
    }

    static func impact(_ event: Event) {
        switch event {
        case .tick:
            rigid.impactOccurred(intensity: 0.34)
            rigid.prepare()
        case .lens:
            medium.impactOccurred(intensity: 0.82)
        case .release:
            soft.impactOccurred(intensity: 0.43)
        }
    }

    static func shutter() {
        rigid.impactOccurred(intensity: 0.95)
        soft.prepare()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(43))
            soft.impactOccurred(intensity: 0.53)
        }
    }
    #else
    static func prepare() {}

    static func impact(_ event: Event) {
        NSHapticFeedbackManager.defaultPerformer.perform(event == .tick ? .alignment : .generic, performanceTime: .now)
    }

    static func shutter() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
    #endif
}
