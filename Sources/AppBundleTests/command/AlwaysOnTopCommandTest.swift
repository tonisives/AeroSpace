@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class AlwaysOnTopCommandTest: XCTestCase {
    override func setUp() async throws {
        _ = NSApplication.shared
        setUpWorkspacesForTests()
        AlwaysOnTopPanel.closeAll()
    }

    override func tearDown() async throws { AlwaysOnTopPanel.closeAll() }

    private func window(_ id: UInt32) -> TestWindow {
        TestWindow.new(
            id: id,
            parent: focus.workspace.rootTilingContainer,
            rect: Rect(topLeftX: CGFloat(id) * 50, topLeftY: 100, width: 400, height: 300),
        )
    }

    private func run(_ command: String) async -> Int32 {
        await parseCommand(command).cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue
    }

    func testParse() {
        assertNil(parseCommand("always-on-top").errorOrNil)
        assertNil(parseCommand("always-on-top --window-id 1 on --fail-if-noop").errorOrNil)
        testParseCommandFail("always-on-top --fail-if-noop", msg: "--fail-if-noop requires 'on' or 'off' argument", exitCode: 2)
    }

    func testToggleMakesTilingWindowFloating() async {
        let target = window(1)
        _ = target.focusWindow()
        assertEquals(await run("always-on-top"), 0)
        XCTAssertTrue(target.isAlwaysOnTop)
        XCTAssertTrue(target.isFloating)
        let noopExitCode = await run("always-on-top on --fail-if-noop")
        XCTAssertNotEqual(noopExitCode, 0)
        assertEquals(await run("always-on-top"), 0)
        XCTAssertFalse(target.isAlwaysOnTop)
        XCTAssertTrue(target.isFloating)
    }

    func testMenuBarFollowsFocusedWindow() async {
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

    func testPanelShowsOnlyWhileAnotherWindowIsFocused() async throws {
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top on")
        await refreshAlwaysOnTopPanels()
        let panel = try XCTUnwrap(AlwaysOnTopPanel.panels[1])
        XCTAssertFalse(panel.isVisible)

        _ = other.focusWindow()
        await refreshAlwaysOnTopPanels()
        XCTAssertTrue(panel.isVisible)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertEqual(panel.frame.size, CGSize(width: 400, height: 300))
        XCTAssertGreaterThan(panel.level.rawValue, FocusedWindowBorderPanel.shared.level.rawValue)

        _ = target.focusWindow()
        await refreshAlwaysOnTopPanels()
        XCTAssertTrue(panel.ignoresMouseEvents)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(panel.isVisible)
    }

    func testPanelClosesWhenTurnedOffOrWorkspaceIsHidden() async {
        let target = window(1), other = window(2)
        _ = target.focusWindow()
        _ = await run("always-on-top on")
        _ = other.focusWindow()
        await refreshAlwaysOnTopPanels()
        XCTAssertNotNil(AlwaysOnTopPanel.panels[1])

        let workspace = focus.workspace
        _ = Workspace.get(byName: "another").focusWorkspace()
        await refreshAlwaysOnTopPanels()
        XCTAssertNil(AlwaysOnTopPanel.panels[1])

        _ = workspace.focusWorkspace()
        await refreshAlwaysOnTopPanels()
        XCTAssertNotNil(AlwaysOnTopPanel.panels[1])

        _ = await run("always-on-top --window-id 1 off")
        await refreshAlwaysOnTopPanels()
        XCTAssertNil(AlwaysOnTopPanel.panels[1])
    }
}
