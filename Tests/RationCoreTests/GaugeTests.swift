import AppKit
import XCTest
@testable import RationCore

/// Guards against the gauge drawing nothing.
///
/// The status bar image is built by hand, so a drawing mistake produces a blank
/// or half-blank icon that still compiles, still runs, and is easy to miss —
/// a `dynamicProvider` NSColor set as a stroke, for instance, draws nothing at
/// all in this context. These tests count the pixels that actually landed.
final class GaugeTests: XCTestCase {
    private func opaquePixelCount(_ image: NSImage) throws -> Int {
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        var count = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                if let alpha = rep.colorAt(x: x, y: y)?.alphaComponent, alpha > 0.05 { count += 1 }
            }
        }
        return count
    }

    /// The battery shell alone must put ink on the canvas. This is the exact
    /// failure that made the outline and its nub disappear while the coloured
    /// fill survived.
    func testEmptyGaugeStillDrawsItsShell() throws {
        let shell = try opaquePixelCount(gaugeImage(remainingFraction: 0))
        XCTAssertGreaterThan(shell, 20, "빈 게이지에도 배터리 외곽선은 남아야 한다")
    }

    func testFullGaugeDrawsMoreThanTheShell() throws {
        let shell = try opaquePixelCount(gaugeImage(remainingFraction: 0))
        let full = try opaquePixelCount(gaugeImage(remainingFraction: 1))
        XCTAssertGreaterThan(full, shell + 40, "가득 찬 게이지는 외곽선보다 훨씬 많이 그려져야 한다")
    }

    /// Unknown quota draws a dash, never an empty gauge, which would read as
    /// "you are out".
    func testUnknownGaugeDrawsADash() throws {
        let shell = try opaquePixelCount(gaugeImage(remainingFraction: 0))
        let unknown = try opaquePixelCount(gaugeImage(remainingFraction: nil))
        XCTAssertGreaterThan(unknown, shell, "데이터 없음은 빈 게이지가 아니라 대시로 표시된다")
    }

    func testAlmostEmptyKeepsASliverVisible() throws {
        let shell = try opaquePixelCount(gaugeImage(remainingFraction: 0))
        let sliver = try opaquePixelCount(gaugeImage(remainingFraction: 0.01))
        XCTAssertGreaterThan(sliver, shell, "1%도 눈에 보이는 조각으로 남아야 한다")
    }
}
