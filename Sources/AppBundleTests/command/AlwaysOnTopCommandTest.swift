@testable import AppBundle
import AppKit
import Common
import SwiftUI
import Testing

@MainActor
@Suite(.serializedGlobally)
struct AlwaysOnTopCommandTest {
    init() {
        _ = NSApplication.shared
        setUpWorkspacesForTests()
        AlwaysOnTopPanel.closeAll()
    }

    private func window(_ id: OpaqueWindowId) -> TestWindow {
        TestWindow.new(
            id: id,
            parent: globalFocus.workspace.rootTilingContainer,
            rect: Rect(topLeftX: CGFloat(id.rawId) * 50, topLeftY: 100, width: 400, height: 300),
        )
    }

    private func run(_ command: String) async -> Int32 {
        await parseCommand(command).cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue
    }

    @Test func testParse() {
        assertNil(parseCommand("always-on-top").errorOrNil)
        assertNil(parseCommand("always-on-top --window-id 1 on --fail-if-noop").errorOrNil)
        testParseCommandFail("always-on-top --fail-if-noop", msg: "--fail-if-noop requires 'on' or 'off' argument", exitCode: 2)
    }

    @Test func testToggleMakesTilingWindowFloating() async {
        defer { AlwaysOnTopPanel.closeAll() }
        let target = window(1)
        _ = target.focusWindow()
        assertEquals(await run("always-on-top"), 0)
        assertTrue(target.isAlwaysOnTop)
        assertTrue(target.isFloating)
        let noopExitCode = await run("always-on-top on --fail-if-noop")
        assertNotEquals(noopExitCode, 0)
        assertEquals(await run("always-on-top"), 0)
        assertFalse(target.isAlwaysOnTop)
        assertTrue(target.isFloating)
    }

    @Test func testMenuBarFollowsFocusedWindow() async {
        defer { AlwaysOnTopPanel.closeAll() }
        updateTrayText()
        assertNil(TrayMenuModel.shared.focusedWindow)
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top")
        updateTrayText()
        assertEquals(TrayMenuModel.shared.focusedWindow?.isOnTop, true)
        _ = other.focusWindow()
        updateTrayText()
        assertEquals(TrayMenuModel.shared.focusedWindow?.isOnTop, false)
    }

    @Test func testMenuBarShowsConfiguredShortcut() {
        assertNil(alwaysOnTopBinding)
        config = parseConfig(
            """
            [mode.main.binding]
            alt-shift-t = 'always-on-top'
            alt-o = 'always-on-top on'
            alt-f = 'fullscreen'
            """,
        ).config
        assertEquals(alwaysOnTopBinding?.descriptionWithKeyNotation, "alt-shift-t")
        assertEquals(alwaysOnTopBinding?.keyboardShortcut, KeyboardShortcut("t", modifiers: [.option, .shift]))

        config = parseConfig("mode.main.binding.f5 = 'always-on-top'").config
        assertEquals(alwaysOnTopBinding?.descriptionWithKeyNotation, "f5")
        assertNil(alwaysOnTopBinding?.keyboardShortcut)
    }

    @Test func testPanelShowsOnlyWhileAnotherWindowIsFocused() async throws {
        defer { AlwaysOnTopPanel.closeAll() }
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top on")
        await refreshAlwaysOnTopPanels()
        let panel = try #require(AlwaysOnTopPanel.panels[1])
        assertFalse(panel.isVisible)

        _ = other.focusWindow()
        await refreshAlwaysOnTopPanels()
        assertTrue(panel.isVisible)
        assertFalse(panel.ignoresMouseEvents)
        assertFalse(panel.isKeyWindow)
        assertEquals(panel.frame.size, CGSize(width: 400, height: 300))
        assertTrue(panel.level.rawValue > FocusedWindowBorderPanel.shared.level.rawValue)

        _ = target.focusWindow()
        await refreshAlwaysOnTopPanels()
        assertTrue(panel.ignoresMouseEvents)
        try await Task.sleep(for: .milliseconds(300))
        assertFalse(panel.isVisible)
    }

    @Test func testPanelClosesWhenTurnedOffOrWorkspaceIsHidden() async {
        defer { AlwaysOnTopPanel.closeAll() }
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top on")
        _ = other.focusWindow()
        await refreshAlwaysOnTopPanels()
        assertNotNil(AlwaysOnTopPanel.panels[1])

        let workspace = globalFocus.workspace
        _ = Workspace.get(byName: "another").focusWorkspace()
        await refreshAlwaysOnTopPanels()
        assertNil(AlwaysOnTopPanel.panels[1])

        _ = workspace.focusWorkspace()
        await refreshAlwaysOnTopPanels()
        assertNotNil(AlwaysOnTopPanel.panels[1])

        _ = await run("always-on-top --window-id 1 off")
        await refreshAlwaysOnTopPanels()
        assertNil(AlwaysOnTopPanel.panels[1])
    }
    @Test func testPanelFollowsNativeTabSwitch() async throws {
        defer { AlwaysOnTopPanel.closeAll() }
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top on")
        _ = other.focusWindow()
        await refreshAlwaysOnTopPanels()
        let oldPanel = try #require(AlwaysOnTopPanel.panels[1])

        target.nativeWindowIdForTest = 100
        await refreshAlwaysOnTopPanels()
        let newPanel = try #require(AlwaysOnTopPanel.panels[1])
        assertTrue(newPanel !== oldPanel)
        assertFalse(oldPanel.isVisible)
        assertTrue(newPanel.isVisible)
    }
}
