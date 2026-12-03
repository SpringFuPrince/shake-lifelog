import CoreGraphics
import CoreVideo
import Foundation
import Vision

enum MemoryImageAnalysis {
    static let maximumAestheticPoints = 14.0

    static func coverComposition(of image: CGImage) -> MemoryCoverComposition {
        autoreleasepool {
            let handler = VNImageRequestHandler(cgImage: image)
            let instances = VNGenerateForegroundInstanceMaskRequest()
            instances.preferBackgroundProcessing = true
            try? handler.perform([instances])
            let foreground = instances.results?.first.flatMap { dominantObject(in: $0.instanceMask) }

            let faces = VNDetectFaceRectanglesRequest()
            faces.preferBackgroundProcessing = true
            try? handler.perform([faces])
            let faceRegions = (faces.results ?? []).map { face in
                let box = imageCoordinates(face.boundingBox)
                return box.insetBy(dx: -box.width * 0.13, dy: -box.height * 0.18)
            }

            var subjects: [CGRect] = []
            if foreground == nil {
                let saliency = VNGenerateObjectnessBasedSaliencyImageRequest()
                saliency.preferBackgroundProcessing = true
                try? handler.perform([saliency])
                subjects = (saliency.results?.first?.salientObjects ?? []).map { imageCoordinates($0.boundingBox) }
            }
            let attention = VNGenerateAttentionBasedSaliencyImageRequest()
            attention.preferBackgroundProcessing = true
            try? handler.perform([attention])
            let detail = attention.results?.first?.salientObjects?.first.map { imageCoordinates($0.boundingBox) }
                ?? (faceRegions.isEmpty ? contrastFocus(in: image) : nil)
            return MemoryCoverComposition(imageSize: CGSize(width: image.width, height: image.height),
                                          faces: faceRegions, subjects: subjects, foreground: foreground, attention: detail)
        }
    }

    private static func imageCoordinates(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    // Some devices cannot run saliency. Use local image detail to keep the fallback
    // crop away from large, uniform areas.
    static func contrastFocus(in image: CGImage) -> CGRect? {
        let size = 48
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        let centerWeights = (0..<size).map { sin(.pi * Double($0) / Double(size - 1)) }
        var total = 0.0
        var centerX = 0.0
        var centerY = 0.0
        for y in 1..<(size - 1) {
            for x in 1..<(size - 1) {
                let index = y * size + x
                let horizontal = abs(Int(pixels[index - 1]) - Int(pixels[index + 1]))
                let vertical = abs(Int(pixels[index - size]) - Int(pixels[index + size]))
                let detail = Double(max(0, min(60, horizontal + vertical) - 16))
                let weight = detail * centerWeights[x] * centerWeights[y]
                total += weight
                centerX += (Double(x) + 0.5) * weight
                centerY += (Double(y) + 0.5) * weight
            }
        }
        guard total > 0 else { return nil }
        let scale = Double(size) * total
        return CGRect(x: centerX / scale - 0.04, y: centerY / scale - 0.04, width: 0.08, height: 0.08)
    }

    private static func dominantObject(in mask: CVPixelBuffer) -> CGRect? {
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to: UInt8.self) else { return nil }

        struct Instance {
            var count = 0
            var left = Int.max
            var top = Int.max
            var right = 0
            var bottom = 0

            mutating func include(x: Int, y: Int) {
                count += 1
                left = min(left, x)
                top = min(top, y)
                right = max(right, x)
                bottom = max(bottom, y)
            }
        }

        let width = CVPixelBufferGetWidth(mask)
        let height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        var objects = Array(repeating: Instance(), count: 256)
        for y in 0..<height {
            for x in 0..<width {
                let label = Int(bytes[y * stride + x])
                if label != 0 { objects[label].include(x: x, y: y) }
            }
        }
        guard let object = objects.dropFirst().max(by: { $0.count < $1.count }),
              Double(object.count) >= Double(width * height) * 0.018 else { return nil }
        let bounds = CGRect(x: Double(object.left) / Double(width), y: Double(object.top) / Double(height),
                            width: Double(object.right - object.left + 1) / Double(width),
                            height: Double(object.bottom - object.top + 1) / Double(height))
        // Near-full-frame masks give little guidance on where to place the crop.
        return bounds.width * bounds.height < 0.92 ? bounds : nil
    }

    static func aesthetics(of image: CGImage) -> Double? {
        #if compiler(>=6.0)
        guard #available(iOS 18, macOS 15, *) else { return nil }
        return autoreleasepool {
            let request = VNCalculateImageAestheticsScoresRequest()
            request.preferBackgroundProcessing = true
            let handler = VNImageRequestHandler(cgImage: image)
            guard (try? handler.perform([request])) != nil, let result = request.results?.first,
                  result.overallScore.isFinite else { return nil }
            return min(Double(result.overallScore), 1) * maximumAestheticPoints - (result.isUtility ? 12 : 0)
        }
        #else
        return nil
        #endif
    }

    enum Subject: String, Codable, Sendable {
        case flowers = "花", trees = "树", mountains = "山", snow = "雪景", beach = "沙滩", river = "河流", sky = "天空"
        case dog = "小狗", cat = "猫", bicycle = "自行车", book = "书", street = "街景", train = "火车", portrait = "人像"
        case bread = "面包", cake = "蛋糕", coffee = "咖啡", pizza = "披萨", fruit = "水果", salad = "沙拉"
        case juice = "果汁", sandwich = "三明治", iceCream = "冰淇淋"

        var isFood: Bool { [.bread, .cake, .coffee, .pizza, .fruit, .salad, .juice, .sandwich, .iceCream].contains(self) }
    }

    static func subject(in image: CGImage) -> Subject? {
        let labels: [String: Subject] = [
            "flower": .flowers, "flower_arrangement": .flowers, "tree": .trees, "mountain": .mountains,
            "snow": .snow, "beach": .beach, "river": .river, "sky": .sky, "blue_sky": .sky, "night_sky": .sky,
            "dog": .dog, "cat": .cat, "adult_cat": .cat, "bicycle": .bicycle, "book": .book,
            "bread": .bread, "cake": .cake, "birthday_cake": .cake, "coffee": .coffee, "pizza": .pizza,
            "fruit": .fruit, "salad": .salad, "juice": .juice, "sandwich": .sandwich, "ice_cream": .iceCream,
            "street": .street, "train": .train
        ]
        return autoreleasepool {
            let request = VNClassifyImageRequest()
            request.preferBackgroundProcessing = true
            let handler = VNImageRequestHandler(cgImage: image)
            try? handler.perform([request])
            let classified = request.results?.filter { $0.confidence >= 0.7 }
                .sorted { $0.confidence > $1.confidence }
                .lazy.compactMap { labels[$0.identifier.lowercased()] }.first
            if let classified { return classified }
            let faces = VNDetectFaceRectanglesRequest()
            faces.preferBackgroundProcessing = true
            try? handler.perform([faces])
            return faces.results?.contains(where: { $0.confidence >= 0.7 }) == true ? .portrait : nil
        }
    }
}
