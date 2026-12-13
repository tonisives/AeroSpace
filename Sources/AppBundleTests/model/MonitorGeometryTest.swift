@testable import AppBundle
import AppKit
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct MonitorGeometryTest {
    init() { setUpWorkspacesForTests() }

    @Test func testGeometryRefreshesWhenDisplaySizeChangesAtSameOrigin() {
        let workspace = globalFocus.workspace
        let monitor = workspace.nodeMonitorInfo.orDie().toMonitorOrRearrangeMonitors()
        let resizedMonitor = ResizedMonitorInfo(
            rect: Rect(topLeftX: 0, topLeftY: 0, width: 1728, height: 1117),
        )
        defer { gcMonitors() }

        gcMonitors([resizedMonitor])

        assertTrue(workspace.nodeMonitorInfo.orDie().toMonitorOrRearrangeMonitors() === monitor)
        assertEquals(workspace.workspaceMonitorInfo.rect.width, 1728)
        assertEquals(workspace.rootTilingContainer.hWeight, 1728)
    }

    @Test func testTilesFitScreenAfterSwitchingToSmallerDisplay() async throws {
        let workspace = globalFocus.workspace
        defer { gcMonitors() }

        gcMonitors([ResizedMonitorInfo(rect: Rect(topLeftX: 0, topLeftY: 0, width: 3008, height: 1692))])
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer, adaptiveWeight: 1566)
        let right = TestWindow.new(id: 2, parent: workspace.rootTilingContainer, adaptiveWeight: 1442)
        try await workspace.layoutWorkspace()
        assertEquals(try await right.getAxRect(.cancellable)?.maxX, 3008)

        gcMonitors([ResizedMonitorInfo(rect: Rect(topLeftX: 0, topLeftY: 0, width: 2056, height: 1329))])
        try await workspace.layoutWorkspace()
        assertEquals(try await right.getAxRect(.cancellable)?.maxX, 2056)
    }

    @Test func testMonitorIsKeptWhenNoScreensAreReported() {
        let monitor = globalFocus.workspace.nodeMonitorInfo.orDie().toMonitorOrRearrangeMonitors()

        gcMonitors([])

        assertTrue(globalFocus.workspace.nodeMonitorInfo.orDie().toMonitorOrRearrangeMonitors() === monitor)
    }
}

private struct ResizedMonitorInfo: MonitorInfo {
    let monitorAppKitNsScreenScreensId = 1
    let name = "Test Monitor"
    let rect: Rect
    var visibleRect: Rect { rect }
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    let isMain = true
}
