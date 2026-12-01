import Flutter
import UIKit
import XCTest

@testable import adaptive_platform_ui

/// A messenger that drops everything: the capsule only needs one to build its
/// channel.
private final class SilentMessenger: NSObject, FlutterBinaryMessenger {
    func send(onChannel channel: String, message: Data?) {}

    func send(
        onChannel channel: String, message: Data?,
        binaryReply callback: FlutterBinaryReply? = nil
    ) {}

    func setMessageHandlerOnChannel(
        _ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler? = nil
    ) -> FlutterBinaryMessengerConnection { 0 }

    func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}
}

@available(iOS 26.0, *)
final class GlassCapsuleLensTests: XCTestCase {
    private var window: UIWindow!
    private var capsule: iOS26GlassCapsuleView!

    override func setUp() {
        super.setUp()
        let frame = CGRect(x: 0, y: 0, width: 64, height: 320)
        capsule = iOS26GlassCapsuleView(
            frame: frame,
            viewIdentifier: 1,
            arguments: [
                "items": (0..<5).map { ["symbol": "circle.fill", "label": "Tab \($0)"] },
                "selectedIndex": 1,
                "showLabels": true,
            ],
            binaryMessenger: SilentMessenger()
        )
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 400))
        window.addSubview(capsule.view())
        window.isHidden = false
        capsule.view().layoutIfNeeded()
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        capsule = nil
        super.tearDown()
    }

    func testLensIsItsOwnGlassOverTheCapsule() {
        // Outside the capsule's glass container, so it refracts the tabs under
        // it instead of melting into the capsule.
        let lens = capsule.lensView
        XCTAssertFalse(lens.isDescendant(of: capsule.glassContainerView))
        XCTAssertTrue(lens.isDescendant(of: capsule.view()))
        let order = capsule.view().subviews
        let lensLayer = order.first { lens.isDescendant(of: $0) }!
        XCTAssertGreaterThan(
            order.firstIndex(of: lensLayer)!, order.firstIndex(of: capsule.glassContainerView)!)
        // It shares the capsule's coordinates.
        XCTAssertEqual(lensLayer.frame, capsule.glassContainerView.frame)
    }

    func testLensIsNotThereAtRest() {
        XCTAssertNil(capsule.lensView.effect)
        XCTAssertTrue(capsule.lensView.isHidden)
    }

    func testLensMaterializesAsInteractiveGlassAndFollowsTheFinger() {
        capsule.beginLensDrag()

        let glass = capsule.lensView.effect as? UIGlassEffect
        XCTAssertNotNil(glass)
        XCTAssertEqual(glass?.isInteractive, true)
        XCTAssertFalse(capsule.lensView.isHidden)
        // Wider than the capsule: it lifts off it, as on the tab bar.
        XCTAssertGreaterThan(capsule.lensView.bounds.width, capsule.view().bounds.width)

        let target = capsule.tabCenterY(at: 3)
        capsule.moveLensDrag(toY: target)
        XCTAssertEqual(capsule.lensView.center.y, target, accuracy: 0.5)
    }

    func testNoHighlightIsDrawnUnderTheClearLens() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        XCTAssertEqual(capsule.selectionHighlight.alpha, 0, "the lens is clear glass, with nothing in it")

        capsule.endLensDrag(committed: false)
        XCTAssertEqual(capsule.selectionHighlight.alpha, 1)
    }

    func testLensDoesNotLeaveTheTabs() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: 10_000)
        XCTAssertEqual(capsule.lensView.center.y, capsule.tabCenterY(at: 4), accuracy: 0.5)
        capsule.moveLensDrag(toY: -10_000)
        XCTAssertEqual(capsule.lensView.center.y, capsule.tabCenterY(at: 0), accuracy: 0.5)
    }

    func testLensDissolvesWhenLetGo() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        capsule.endLensDrag(committed: true)
        XCTAssertNil(capsule.lensView.effect)
    }

    // MARK: The lens, as on Instagram's rail

    func testLensIsARoundClearDropWiderThanTheCapsule() {
        capsule.beginLensDrag()
        let drop = iOS26GlassCapsuleView.lensOverhang
        XCTAssertGreaterThanOrEqual(drop, 10)
        let size = capsule.lensView.bounds.size
        XCTAssertEqual(size.width, capsule.view().bounds.width + 2 * drop, accuracy: 0.5)
        XCTAssertEqual(size.height, size.width, accuracy: 0.5)
        let glass = capsule.lensView.effect as? UIGlassEffect
        XCTAssertNotNil(glass)
    }

    // The clear glass blurs what is under it a little. As on the system lens,
    // its middle shows the tabs sharp: a copy of them, where they are, while
    // the tabs under that middle fade out. The rim keeps bending the tabs.

    func testLensShowsTheTabsSharpInItsMiddle() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))

        let sharp = capsule.lensSharpTabs
        XCTAssertFalse(sharp.isHidden)
        XCTAssertNotNil(sharp.image)
        // Above the glass, in the capsule's coordinates, not in the glass.
        XCTAssertFalse(sharp.isDescendant(of: capsule.lensView))
        let layer = capsule.lensView.superview!
        let holder = layer.subviews.first { sharp.isDescendant(of: $0) }
        XCTAssertNotNil(holder)
        XCTAssertGreaterThan(
            layer.subviews.firstIndex(of: holder!)!, layer.subviews.firstIndex(of: capsule.lensView)!)
        assertSharpTabsSitOnTheTabs()
    }

    func testSharpTabsStayOnTheTabsAsTheLensMoves() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 4))
        assertSharpTabsSitOnTheTabs()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 0) + 7)
        assertSharpTabsSitOnTheTabs()
    }

    func testSharpTabsFadeTowardTheRim() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))

        let fade = capsule.lensSharpTabs.superview?.layer.mask as? CAGradientLayer
        XCTAssertEqual(fade?.type, .radial)
        XCTAssertEqual(fade?.frame.size, capsule.lensView.bounds.size)
    }

    func testTabsUnderTheLensMiddleFadeOutWhileItIsHeld() {
        XCTAssertNil(capsule.tabsView.layer.mask)
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        XCTAssertNotNil(capsule.tabsView.layer.mask)

        capsule.endLensDrag(committed: false)
        XCTAssertNil(capsule.tabsView.layer.mask)
        XCTAssertTrue(capsule.lensSharpTabs.isHidden)
    }

    func testSharpTabsShowTheTintOfTheTabUnderTheLens() {
        capsule.beginLensDrag()
        let first = capsule.lensSharpTabs.image
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        XCTAssertNotNil(capsule.lensSharpTabs.image)
        XCTAssertFalse(capsule.lensSharpTabs.image === first, "drawn again with the new tint")
    }

    func testEverythingInTheLensTakesTheTint() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))

        // As in the system lens (Photos' rail), everything seen through the
        // lens takes the tint, not only the tab under its centre.
        XCTAssertEqual(sharpColor(atIconOf: 3), .systemBlue)
        XCTAssertEqual(sharpColor(atIconOf: 2), .systemBlue)
        XCTAssertEqual(sharpColor(atIconOf: 0), .systemBlue)
        // The tabs themselves keep their colours.
        XCTAssertEqual(capsule.tabTintColors[2], .label)
    }

    func testAPictureInTheSharpTabsKeepsItsColours() {
        let red = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        capsule = iOS26GlassCapsuleView(
            frame: CGRect(x: 0, y: 0, width: 64, height: 320),
            viewIdentifier: 2,
            arguments: [
                "items": [
                    ["symbol": "circle.fill", "label": "Home"],
                    ["symbol": "circle.fill", "label": "Chat"],
                    ["image": FlutterStandardTypedData(bytes: red.pngData()!), "label": "Profile"],
                ],
                "selectedIndex": 0,
            ],
            binaryMessenger: SilentMessenger()
        )
        window.addSubview(capsule.view())
        capsule.view().layoutIfNeeded()

        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 2))
        XCTAssertEqual(sharpColor(atIconOf: 2), .red, "an avatar is not painted over with the tint")
    }

    /// The colour the sharp tabs show at the icon of tab [index]: red, the
    /// tint (system blue), the label colour (black), or nil where clear.
    private func sharpColor(atIconOf index: Int) -> UIColor? {
        guard let image = capsule.lensSharpTabs.image, let cg = image.cgImage else { return nil }
        let point = capsule.iconCenter(at: index)
        let x = Int(point.x * image.scale), y = Int(point.y * image.scale)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
        guard pixel[3] > 128 else { return nil }
        let (r, g, b) = (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
        if r < 60 && g < 60 && b < 60 { return .label }
        return r > b ? .red : .systemBlue
    }

    private func assertSharpTabsSitOnTheTabs(file: StaticString = #filePath, line: UInt = #line) {
        let space = capsule.view()
        let sharp = capsule.lensSharpTabs.convert(capsule.lensSharpTabs.bounds, to: space)
        let tabs = capsule.tabsView.convert(capsule.tabsView.bounds, to: space)
        XCTAssertEqual(sharp.minX, tabs.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(sharp.minY, tabs.minY, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(sharp.width, tabs.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(sharp.height, tabs.height, accuracy: 0.5, file: file, line: line)
    }

    func testTheTabUnderTheLensTakesTheTint() {
        XCTAssertEqual(capsule.tabTintColors[1], .systemBlue)

        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        XCTAssertEqual(capsule.tabTintColors[3], .systemBlue)
        XCTAssertEqual(capsule.tabTintColors[1], .label)
    }

    func testLettingGoShowsTheTabsAsTheyWere() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        capsule.endLensDrag(committed: false)

        XCTAssertEqual(capsule.tabTintColors[1], .systemBlue)
        XCTAssertEqual(capsule.tabTintColors[3], .label)
    }
}
