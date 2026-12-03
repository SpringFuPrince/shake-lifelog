import CoreGraphics
import Foundation

public struct MemoryCoverComposition: Codable, Sendable {
    public static let aspectRatio: CGFloat = 2.1
    static let maximumQualityPoints = 8.0

    private let imageRatio: CGFloat
    // Image-relative coordinates with the origin at the top left.
    private let faces: [CGRect]
    private let object: CGRect?
    private let attention: CGRect?

    init(imageSize: CGSize, faces: [CGRect], subjects: [CGRect], foreground: CGRect? = nil, attention: CGRect? = nil) {
        imageRatio = imageSize.width / imageSize.height
        let imageBounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        let foreground = foreground.map { $0.intersection(imageBounds) }.flatMap { $0.isEmpty ? nil : $0 }
        let subjects = subjects.map { $0.intersection(imageBounds) }.filter { !$0.isEmpty }
        object = foreground ?? subjects.max {
            Self.prominence($0) < Self.prominence($1)
        }
        self.faces = faces.map { $0.intersection(imageBounds) }.filter { face in
            !face.isEmpty && (foreground == nil || foreground?.intersects(face) == true)
        }
        self.attention = attention.map { $0.intersection(imageBounds) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    var crop: CGRect { framing(for: Self.aspectRatio).window }
    var qualityPoints: Double { framing(for: Self.aspectRatio).qualityPoints }

    private func framing(for aspectRatio: CGFloat) -> (window: CGRect, qualityPoints: Double) {
        let width = min(1, aspectRatio / imageRatio)
        let height = min(1, imageRatio / aspectRatio)
        let movesHorizontally = width < 1
        let span = movesHorizontally ? width : height
        let travel = 1 - span
        let detail = attention.flatMap { region -> CGRect? in
            guard let object else { return region }
            // When the whole object cannot fit, locate its visually important area.
            let objectSpan = movesHorizontally ? object.width : object.height
            return objectSpan > span && Self.coverage(region, inside: object) > 0.5 ? region : nil
        }
        let faceBounds = faces.reduce(CGRect.null) { $0.union($1) }
        let focus = faces.isEmpty ? detail ?? object : faceBounds
        let center = focus.map { movesHorizontally ? $0.midX : $0.midY } ?? 0.5

        var origins = [travel / 2, 0, travel]
        for region in faces + [focus, object, detail].compactMap({ $0 }) {
            let low = movesHorizontally ? region.minX : region.minY
            let high = movesHorizontally ? region.maxX : region.maxY
            origins.append(contentsOf: [low, high - span, (low + high - span) / 2])
        }

        var bestCrop = CGRect(x: 0, y: 0, width: width, height: height)
        var bestScore = -Double.infinity
        var bestCoverage = 0.0
        let imageCoverage = Double(width * height).squareRoot()
        for origin in origins {
            let position = min(max(0, origin), travel)
            let window = CGRect(x: movesHorizontally ? position : 0, y: movesHorizontally ? 0 : position,
                                width: width, height: height)
            let faceCoverage = faces.reduce(0.0) { $0 + Self.coverage($1, inside: window) } / Double(max(faces.count, 1))
            let objectCoverage = object.map { Self.coverage($0, inside: window) } ?? 0
            let detailCoverage = detail.map { Self.coverage($0, inside: window) } ?? 0
            let offset = abs(Double(position + span / 2 - center))
            let score = 12 * faceCoverage + 5 * objectCoverage + 3 * detailCoverage - 0.20 * offset
            guard score > bestScore else { continue }
            bestScore = score
            bestCrop = window
            if !faces.isEmpty { bestCoverage = faceCoverage }
            else if detail != nil && object != nil { bestCoverage = 0.7 * objectCoverage + 0.3 * detailCoverage }
            else { bestCoverage = object == nil ? detailCoverage : objectCoverage }
        }
        let contentCoverage = focus == nil ? imageCoverage : bestCoverage
        return (bestCrop, Self.maximumQualityPoints * (0.35 * imageCoverage + 0.65 * contentCoverage))
    }

    func croppedImage(_ image: CGImage, aspectRatio: CGFloat = Self.aspectRatio) -> CGImage? {
        let crop = framing(for: aspectRatio).window
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixels = CGRect(x: crop.minX * width, y: crop.minY * height,
                            width: crop.width * width, height: crop.height * height)
        return image.cropping(to: pixels.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height)))
    }

    private static func coverage(_ region: CGRect, inside window: CGRect) -> Double {
        let overlap = region.intersection(window)
        guard !overlap.isEmpty else { return 0 }
        return Double(overlap.width * overlap.height / (region.width * region.height))
    }

    private static func prominence(_ region: CGRect) -> CGFloat {
        let centerDistance = abs(region.midX - 0.5) + abs(region.midY - 0.5)
        return region.width * region.height / (1 + centerDistance)
    }
}
