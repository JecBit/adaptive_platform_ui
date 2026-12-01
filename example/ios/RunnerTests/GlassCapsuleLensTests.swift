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

    func testLensHoldsNothingButGlass() {
        capsule.beginLensDrag()
        capsule.moveLensDrag(toY: capsule.tabCenterY(at: 3))
        // The system glass bends the tabs under it; no copy of them is drawn.
        XCTAssertTrue(capsule.lensView.contentView.subviews.isEmpty)
        XCTAssertNil(capsule.tabsView.layer.mask)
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
