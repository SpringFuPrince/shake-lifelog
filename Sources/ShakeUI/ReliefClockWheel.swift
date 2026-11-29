#if os(iOS)
import SwiftUI
import UIKit

struct ClockWheel: View {
    let title: String
    let key: String
    let limit: Int
    @Binding var value: Int

    var body: some View {
        ClockWheelSurface(title: title, key: key, limit: limit, value: $value)
            .frame(maxWidth: .infinity)
            .frame(height: ClockWheelView.rowHeight * 5)
    }
}

private struct ClockWheelSurface: UIViewRepresentable {
    let title: String
    let key: String
    let limit: Int
    @Binding var value: Int

    func makeUIView(context: Context) -> ClockWheelView {
        let view = ClockWheelView(limit: limit)
        view.accessibilityLabel = title
        view.accessibilityIdentifier = "editor.clock." + key
        return view
    }

    func updateUIView(_ view: ClockWheelView, context: Context) {
        view.onValueChange = { selected in
            if value != selected { value = selected }
        }
        view.setSelection(value)
    }
}

private final class ClockWheelView: UIView, UIScrollViewDelegate {
    static let rowHeight: CGFloat = 31

    var onValueChange: ((Int) -> Void)?

    private let limit: Int
    private let digitStrings: [String]
    private let scroller = UIScrollView()
    private let digits = (0..<8).map { _ in UILabel() }
    private let normalFont = UIFont.monospacedDigitSystemFont(ofSize: 26, weight: .regular)
    private let selectedFont = UIFont.monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
    private var selection = 0
    private var hasPosition = false
    private var isPositioning = false
    private var lastFeedbackTime: TimeInterval = -.infinity

    private var middleIndex: Int { limit * 200 }
    private var lastIndex: Int { middleIndex * 2 }
    private var position: CGFloat { scroller.contentOffset.y / Self.rowHeight }

    init(limit: Int) {
        self.limit = limit
        digitStrings = (0..<limit).map { String(format: "%02d", $0) }
        super.init(frame: .zero)
        clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityValue = display(0)

        // The scroll surface supplies deceleration, while the wheel draws its own digits.
        scroller.delegate = self
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.showsVerticalScrollIndicator = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.scrollsToTop = false
        scroller.bounces = false
        scroller.decelerationRate = .fast
        scroller.accessibilityElementsHidden = true
        scroller.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(selectTappedRow(_:))))
        addSubview(scroller)

        for label in digits {
            label.textAlignment = .center
            label.textColor = UIColor(Alloy.ink)
            label.isUserInteractionEnabled = false
            label.isAccessibilityElement = false
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        if scroller.frame != bounds {
            scroller.frame = bounds
            scroller.contentSize = CGSize(width: bounds.width, height: bounds.height + CGFloat(lastIndex) * Self.rowHeight)
        }
        if !hasPosition {
            hasPosition = true
            centerSelection()
        }
        drawDigits()
    }

    func setSelection(_ value: Int) {
        let normalized = wrapped(value)
        guard normalized != selection else { return }
        selection = normalized
        accessibilityValue = display(normalized)
        if hasPosition { centerSelection() }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        RecordFeedback.prepareWheel()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard hasPosition, !isPositioning else { return }
        drawDigits()

        let current = wrapped(Int(position.rounded()))
        guard current != selection else { return }
        selection = current
        accessibilityValue = display(current)
        onValueChange?(current)

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastFeedbackTime >= 0.035 {
            RecordFeedback.play(.timeTick)
            lastFeedbackTime = now
        }
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let proposed = UIAccessibility.isReduceMotionEnabled ? scrollView.contentOffset.y : targetContentOffset.pointee.y
        targetContentOffset.pointee.y = snappedOffset(proposed)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settle() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle() }

    override func accessibilityIncrement() { nudge(1) }

    override func accessibilityDecrement() { nudge(-1) }

    @objc private func selectTappedRow(_ recognizer: UITapGestureRecognizer) {
        let y = recognizer.location(in: self).y
        let next = snappedOffset(scroller.contentOffset.y + y - bounds.midY)
        guard abs(next - scroller.contentOffset.y) > 0.5 else { return }
        RecordFeedback.prepareWheel()
        scroller.setContentOffset(CGPoint(x: 0, y: next), animated: !UIAccessibility.isReduceMotionEnabled)
        if UIAccessibility.isReduceMotionEnabled { settle() }
    }

    private func nudge(_ amount: Int) {
        let next = snappedOffset(scroller.contentOffset.y + CGFloat(amount) * Self.rowHeight)
        scroller.setContentOffset(CGPoint(x: 0, y: next), animated: false)
        settle()
    }

    private func settle() {
        // Reuse the middle cycle after a completed gesture. The modulo value and visible rows stay the same.
        centerSelection()
    }

    private func centerSelection() {
        isPositioning = true
        scroller.setContentOffset(CGPoint(x: 0, y: CGFloat(middleIndex + selection) * Self.rowHeight), animated: false)
        isPositioning = false
        drawDigits()
    }

    private func snappedOffset(_ offset: CGFloat) -> CGFloat {
        let index = min(CGFloat(lastIndex), max(0, (offset / Self.rowHeight).rounded()))
        return index * Self.rowHeight
    }

    private func drawDigits() {
        let location = position
        let first = Int(location.rounded(.down)) - 3
        for (offset, label) in digits.enumerated() {
            let index = first + offset
            let distance = CGFloat(index) - location
            let prominence = min(1, abs(distance) / 2.6)
            let text = display(wrapped(index))
            if label.text != text { label.text = text }
            let font = abs(distance) < 0.5 ? selectedFont : normalFont
            if label.font != font { label.font = font }
            label.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: Self.rowHeight)
            label.center = CGPoint(x: bounds.midX, y: bounds.midY + distance * Self.rowHeight)
            label.transform = CGAffineTransform(scaleX: 1 - 0.26 * prominence, y: 1 - 0.26 * prominence)
            label.alpha = 1 - 0.84 * prominence
        }
    }

    private func wrapped(_ value: Int) -> Int { (value % limit + limit) % limit }

    private func display(_ value: Int) -> String { digitStrings[value] }
}
#endif
