@testable import AppBundle
import AppKit
import XCTest

@MainActor
final class FocusedWindowBorderTest: XCTestCase {
    override func setUp() async throws {
        _ = NSApplication.shared
        setUpWorkspacesForTests()
        config.focusedWindowBorder.on = true
        FocusedWindowBorderPanel.shared.hide()
    }

    override func tearDown() async throws {
        FocusedWindowBorderPanel.shared.hide()
    }

    private func window(_ id: UInt32) -> TestWindow {
        TestWindow.new(
            id: id,
            parent: focus.workspace.rootTilingContainer,
            rect: Rect(topLeftX: CGFloat(id) * 50, topLeftY: 100, width: 400, height: 300),
        )
    }

    func testInterruptedReadsKeepTheCurrentBorder() async {
        let target = window(1)
        _ = target.focusWindow()
        await refreshFocusedWindowBorder()
        let panel = FocusedWindowBorderPanel.shared
        let frame = panel.frame
        XCTAssertTrue(panel.isVisible)
        target.readRectForTest = { throw CancellationError() }
        await refreshFocusedWindowBorder()
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame, frame)
        target.readRectForTest = { nil }
        await refreshFocusedWindowBorder()
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.targetWindowId, target.windowId)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func testCancelledTaskCannotHideBorder() async {
        _ = window(1).focusWindow()
        await refreshFocusedWindowBorder()
        config.focusedWindowBorder.on = false
        let task = Task { await refreshFocusedWindowBorder() }
        task.cancel()
        await task.value
        XCTAssertTrue(FocusedWindowBorderPanel.shared.isVisible)
        await refreshFocusedWindowBorder()
        XCTAssertFalse(FocusedWindowBorderPanel.shared.isVisible)
    }

    func testOldReadCannotOverwriteNewFocus() async {
        let first = window(1), second = window(2)
        _ = first.focusWindow()
        first.readRectForTest = {
            _ = second.focusWindow()
            await refreshFocusedWindowBorder()
            return Rect(topLeftX: 50, topLeftY: 100, width: 400, height: 300)
        }
        await refreshFocusedWindowBorder()
        XCTAssertEqual(FocusedWindowBorderPanel.shared.targetWindowId, second.windowId)
    }

    func testCachedBorderStillUpdatesAndReopens() async {
        let target = window(1)
        _ = target.focusWindow()
        await refreshFocusedWindowBorder()
        let panel = FocusedWindowBorderPanel.shared
        let originalWidth = panel.frame.width
        config.focusedWindowBorder.width += 2
        await refreshFocusedWindowBorder()
        XCTAssertEqual(panel.frame.width, originalWidth + 4)
        config.focusedWindowBorder.on = false
        await refreshFocusedWindowBorder()
        XCTAssertFalse(panel.isVisible)
        config.focusedWindowBorder.on = true
        await refreshFocusedWindowBorder()
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.targetWindowId, target.windowId)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func testExcludedWindowKeepsOtherWindowsInTheSameAppEligible() async throws {
        let editor = window(1), overlay = window(2)
        let appId = try XCTUnwrap(overlay.app.rawAppBundleId)
        config.focusedWindowBorder.exclude = [appId: [overlay.description]]
        let panel = FocusedWindowBorderPanel.shared

        _ = editor.focusWindow()
        await refreshFocusedWindowBorder()
        XCTAssertEqual(panel.targetWindowId, editor.windowId)

        _ = overlay.focusWindow()
        await refreshFocusedWindowBorder()
        XCTAssertFalse(panel.isVisible)

        _ = editor.focusWindow()
        await refreshFocusedWindowBorder()
        XCTAssertEqual(panel.targetWindowId, editor.windowId)
    }

    func testMissingNewTargetClearsOldBorder() async {
        _ = window(1).focusWindow()
        await refreshFocusedWindowBorder()
        let next = window(2)
        next.readRectForTest = { nil }
        _ = next.focusWindow()
        await refreshFocusedWindowBorder()
        XCTAssertFalse(FocusedWindowBorderPanel.shared.isVisible)
        XCTAssertNil(FocusedWindowBorderPanel.shared.targetWindowId)
    }
}
