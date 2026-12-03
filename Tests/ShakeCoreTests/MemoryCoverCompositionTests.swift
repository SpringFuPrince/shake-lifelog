import CoreGraphics
import XCTest
@testable import ShakeCore

final class MemoryCoverCompositionTests: XCTestCase {
    func testPortraitCropMovesUpToKeepTheEntireSubject() throws {
        let subject = CGRect(x: 0.25, y: 0.04, width: 0.5, height: 0.17)
        let portrait = MemoryCoverComposition(imageSize: CGSize(width: 900, height: 1_600), faces: [], subjects: [subject])
        let crop = portrait.crop
        XCTAssertTrue(crop.contains(subject))
        XCTAssertLessThan(crop.midY, 0.2)
        XCTAssertEqual(crop.width * 900 / (crop.height * 1_600), MemoryCoverComposition.aspectRatio, accuracy: 0.0001)
    }

    func testFaceTakesPriorityWhenAnObjectCannotFitInTheSameCrop() {
        let face = CGRect(x: 0.30, y: 0.06, width: 0.26, height: 0.16)
        let object = CGRect(x: 0.18, y: 0.57, width: 0.62, height: 0.35)
        let portrait = MemoryCoverComposition(imageSize: CGSize(width: 900, height: 1_600), faces: [face], subjects: [object])
        XCTAssertTrue(portrait.crop.contains(face))
        XCTAssertFalse(portrait.crop.intersects(object))
    }

    func testPortraitWithoutAFocusRegionStillFillsTheCover() {
        let portrait = MemoryCoverComposition(imageSize: CGSize(width: 900, height: 1_600), faces: [], subjects: [])
        let landscape = MemoryCoverComposition(imageSize: CGSize(width: 2_200, height: 1_000), faces: [], subjects: [])
        XCTAssertEqual(portrait.crop.midY, 0.5, accuracy: 0.0001)
        XCTAssertEqual(portrait.crop.height, 900 / (1_600 * MemoryCoverComposition.aspectRatio), accuracy: 0.0001)
        XCTAssertGreaterThan(landscape.qualityPoints, portrait.qualityPoints)
    }

    func testForegroundBookWinsOverAnUnrelatedFaceInTheBackground() {
        let book = CGRect(x: 0.18, y: 0.48, width: 0.57, height: 0.38)
        let backgroundFace = CGRect(x: 0.74, y: 0.06, width: 0.12, height: 0.10)
        let cover = MemoryCoverComposition(imageSize: CGSize(width: 900, height: 1_600), faces: [backgroundFace],
                                           subjects: [], foreground: book)
        XCTAssertTrue(cover.crop.contains(CGPoint(x: book.midX, y: book.midY)))
        XCTAssertFalse(cover.crop.intersects(backgroundFace))
        XCTAssertEqual(cover.crop.width * 900 / (cover.crop.height * 1_600),
                       MemoryCoverComposition.aspectRatio, accuracy: 0.0001)
    }

    func testPlateFitsInTheBanner() {
        let plate = CGRect(x: 0.34, y: 0.06, width: 0.36, height: 0.26)
        let cover = MemoryCoverComposition(imageSize: CGSize(width: 1200, height: 1600), faces: [], subjects: [], foreground: plate)
        XCTAssertTrue(cover.crop.contains(plate))
    }

    func testWeighInCropKeepsTheDisplayAboveAnOversizedForeground() {
        let foreground = CGRect(x: 0, y: 0.09, width: 1, height: 0.89)
        let display = CGRect(x: 0.44, y: 0.10, width: 0.15, height: 0.07)
        let cover = MemoryCoverComposition(imageSize: CGSize(width: 527, height: 428),
                                           faces: [], subjects: [], foreground: foreground, attention: display)
        XCTAssertTrue(cover.crop.contains(display))
        XCTAssertEqual(cover.crop.width * 527 / (cover.crop.height * 428),
                       MemoryCoverComposition.aspectRatio, accuracy: 0.0001)
    }

    func testWhenVisionIsUnavailableCropFollowsDetailAndFitsTheActualCardRatio() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 160, bitsPerComponent: 8,
                                              bytesPerRow: 120, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.15, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 160))
        context.setFillColor(gray: 0.9, alpha: 1)
        for x in stride(from: 33, through: 81, by: 8) {
            context.fill(CGRect(x: x, y: 125, width: 4, height: 13))
        }
        let photo = try XCTUnwrap(context.makeImage())
        let detail = try XCTUnwrap(MemoryImageAnalysis.contrastFocus(in: photo))
        let cover = MemoryCoverComposition(imageSize: CGSize(width: 120, height: 160), faces: [], subjects: [],
                                           attention: detail)
        XCTAssertLessThan(cover.crop.midY, 0.25)
        let desktopCover = try XCTUnwrap(cover.croppedImage(photo, aspectRatio: 2.67))
        XCTAssertEqual(desktopCover.width, 120)
        XCTAssertEqual(Double(desktopCover.height), 45, accuracy: 1)
    }
}
