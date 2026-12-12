@testable import AppBundle
import AppKit
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct FocusedWindowBorderTest {
    init() {
        _ = NSApplication.shared
        setUpWorkspacesForTests()
        config.focusedWindowBorder.on = true
        FocusedWindowBorderPanel.shared.hide()
    }

    private func window(_ id: OpaqueWindowId) -> TestWindow {
        TestWindow.new(
            id: id,
            parent: globalFocus.workspace.rootTilingContainer,
            rect: Rect(topLeftX: CGFloat(id.rawId) * 50, topLeftY: 100, width: 400, height: 300),
        )
    }

    @Test func testInterruptedReadsKeepTheCurrentBorder() async {
        defer { FocusedWindowBorderPanel.shared.hide() }
        let target = window(1)
        _ = target.focusWindow()
        await refreshFocusedWindowBorder()
        let panel = FocusedWindowBorderPanel.shared
        let frame = panel.frame
        assertTrue(panel.isVisible)
        target.readRectForTest = { throw CancellationError() }
        await refreshFocusedWindowBorder()
        assertTrue(panel.isVisible)
        assertEquals(panel.frame, frame)
        target.readRectForTest = { nil }
        await refreshFocusedWindowBorder()
        assertTrue(panel.isVisible)
        assertEquals(panel.targetWindowId, target.windowId)
        assertFalse(panel.isKeyWindow)
    }

    @Test func testCancelledTaskCannotHideBorder() async {
        defer { FocusedWindowBorderPanel.shared.hide() }
        _ = window(1).focusWindow()
        await refreshFocusedWindowBorder()
        config.focusedWindowBorder.on = false
        let task = Task { await refreshFocusedWindowBorder() }
        task.cancel()
        await task.value
        assertTrue(FocusedWindowBorderPanel.shared.isVisible)
        await refreshFocusedWindowBorder()
        assertFalse(FocusedWindowBorderPanel.shared.isVisible)
    }

    @Test func testOldReadCannotOverwriteNewFocus() async {
        defer { FocusedWindowBorderPanel.shared.hide() }
        let first = window(1), second = window(2)
        _ = first.focusWindow()
        first.readRectForTest = {
            _ = second.focusWindow()
            await refreshFocusedWindowBorder()
            return Rect(topLeftX: 50, topLeftY: 100, width: 400, height: 300)
        }
        await refreshFocusedWindowBorder()
        assertEquals(FocusedWindowBorderPanel.shared.targetWindowId, second.windowId)
    }

    @Test func testCachedBorderStillUpdatesAndReopens() async {
        defer { FocusedWindowBorderPanel.shared.hide() }
        let target = window(1)
        _ = target.focusWindow()
        await refreshFocusedWindowBorder()
        let panel = FocusedWindowBorderPanel.shared
        let originalWidth = panel.frame.width
        config.focusedWindowBorder.width += 2
        await refreshFocusedWindowBorder()
        assertEquals(panel.frame.width, originalWidth + 4)
        config.focusedWindowBorder.on = false
        await refreshFocusedWindowBorder()
        assertFalse(panel.isVisible)
        config.focusedWindowBorder.on = true
        await refreshFocusedWindowBorder()
        assertTrue(panel.isVisible)
        assertEquals(panel.targetWindowId, target.windowId)
        assertFalse(panel.isKeyWindow)
    }

    @Test func testExcludedWindowKeepsOtherWindowsInTheSameAppEligible() async throws {
        defer { FocusedWindowBorderPanel.shared.hide() }
        let editor = window(1), overlay = window(2)
        let appId = try #require(overlay.app.rawAppBundleId)
        config.focusedWindowBorder.exclude = [appId: [overlay.description]]
        let panel = FocusedWindowBorderPanel.shared

        _ = editor.focusWindow()
        await refreshFocusedWindowBorder()
        assertEquals(panel.targetWindowId, editor.windowId)

        _ = overlay.focusWindow()
        await refreshFocusedWindowBorder()
        assertFalse(panel.isVisible)

        _ = editor.focusWindow()
        await refreshFocusedWindowBorder()
        assertEquals(panel.targetWindowId, editor.windowId)
    }

    @Test func testMissingNewTargetClearsOldBorder() async {
        defer { FocusedWindowBorderPanel.shared.hide() }
        _ = window(1).focusWindow()
        await refreshFocusedWindowBorder()
        let next = window(2)
        next.readRectForTest = { nil }
        _ = next.focusWindow()
        await refreshFocusedWindowBorder()
        assertFalse(FocusedWindowBorderPanel.shared.isVisible)
        assertNil(FocusedWindowBorderPanel.shared.targetWindowId)
    }
}
