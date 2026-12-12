import AppKit
import Common
import ScreenCaptureKit

/// Shows a live picture of an always-on-top window while another window is focused.
///
/// macOS doesn't let an app change the level of another app's window, and AXRaise leaves a background window
/// under the active app's window. A floating panel is the only way to stay on top without stealing focus.
final class AlwaysOnTopPanel: NSPanel {
    @MainActor private(set) static var panels: [OpaqueWindowId: AlwaysOnTopPanel] = [:]

    let targetWindowId: OpaqueWindowId
    private let nativeWindowId: UInt32
    private let picture = AlwaysOnTopPictureView()
    private var capture: WindowCapture?
    private var hideTask: Task<(), any Error>?

    private init(windowId: OpaqueWindowId, nativeWindowId: UInt32) {
        targetWindowId = windowId
        self.nativeWindowId = nativeWindowId
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Above the focused window border
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        contentView = picture
        picture.onClick = { focusAlwaysOnTopWindow(windowId) }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// nativeWindowId changes when the user switches between macOS native tabs
    @MainActor static func get(_ windowId: OpaqueWindowId, nativeWindowId: UInt32) -> AlwaysOnTopPanel {
        if let existing = panels[windowId] {
            if existing.nativeWindowId == nativeWindowId { return existing }
            existing.close(windowId)
        }
        let panel = AlwaysOnTopPanel(windowId: windowId, nativeWindowId: nativeWindowId)
        panels[windowId] = panel
        return panel
    }

    @MainActor static func closeAll(except windowIds: Set<OpaqueWindowId> = []) {
        for (windowId, panel) in panels where !windowIds.contains(windowId) {
            panel.close(windowId)
        }
    }

    @MainActor private func close(_ windowId: OpaqueWindowId) {
        AlwaysOnTopPanel.panels[windowId] = nil
        hideTask?.cancel()
        capture?.stop()
        orderOut(nil)
    }

    /// Capture also runs while the real window is focused, so that the picture is ready when focus moves away
    @MainActor func update(rect: Rect, isFocused: Bool) {
        let frame = NSRect(
            x: rect.topLeftX,
            y: mainMonitorInfo.height - rect.topLeftY - rect.height,
            width: rect.width,
            height: rect.height,
        )
        if self.frame != frame { setFrame(frame, display: true) }
        if !isUnitTest { updateCapture(size: frame.size) }

        ignoresMouseEvents = isFocused
        if !isFocused {
            hideTask?.cancel()
            hideTask = nil
            if !isVisible { orderFrontRegardless() }
        } else if isVisible && hideTask == nil {
            // Wait until macOS raises the real window. Otherwise, the window under it flashes
            hideTask = Task { @MainActor [weak self] in
                try await Task.sleep(for: .milliseconds(120))
                self?.orderOut(nil)
                self?.hideTask = nil
            }
        }
    }

    @MainActor private func updateCapture(size: CGSize) {
        let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        if let capture, !capture.isStopped {
            capture.resize(size, scale: scale)
            return
        }
        let windowId = targetWindowId
        capture = WindowCapture(
            nativeWindowId: nativeWindowId,
            size: size,
            scale: scale,
            onFrame: { [weak picture] surface in picture?.layer?.contents = surface },
            onStoppedByUser: {
                Window.get(byId: windowId)?.isAlwaysOnTop = false
                scheduleCancellableCompleteRefreshSession(.menuBarButton)
            },
        )
    }
}

private final class AlwaysOnTopPictureView: NSView {
    var onClick: @MainActor () -> () = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { die("Not implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }
}

/// Streams one window. It works for covered windows too.
@MainActor private final class WindowCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private(set) var isStopped = false
    private var stream: SCStream?
    private var size: CGSize
    private var scale: CGFloat
    private let onFrame: @MainActor (IOSurface) -> ()
    private let onStoppedByUser: @MainActor () -> ()

    init(
        nativeWindowId: UInt32,
        size: CGSize,
        scale: CGFloat,
        onFrame: @escaping @MainActor (IOSurface) -> (),
        onStoppedByUser: @escaping @MainActor () -> (),
    ) {
        self.size = size
        self.scale = scale
        self.onFrame = onFrame
        self.onStoppedByUser = onStoppedByUser
        super.init()
        Task { @MainActor in
            do { try await start(nativeWindowId) } catch { isStopped = true }
        }
    }

    private func start(_ nativeWindowId: UInt32) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard !isStopped, let window = content.windows.first(where: { $0.windowID == nativeWindowId }) else {
            isStopped = true
            return
        }
        let stream = SCStream(
            filter: SCContentFilter(desktopIndependentWindow: window),
            configuration: configuration(),
            delegate: self,
        )
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
        self.stream = stream
        try await stream.startCapture()
        if isStopped { try? await stream.stopCapture() } // stop() was called while the stream was starting
    }

    private func configuration() -> SCStreamConfiguration {
        let result = SCStreamConfiguration()
        result.width = max(1, Int(size.width * scale))
        result.height = max(1, Int(size.height * scale))
        result.pixelFormat = kCVPixelFormatType_32BGRA // The default format has no alpha, so rounded corners turn black
        result.showsCursor = false
        result.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        if #available(macOS 14.0, *) { result.ignoreShadowsSingleWindow = true }
        return result
    }

    func resize(_ size: CGSize, scale: CGFloat) {
        if self.size == size && self.scale == scale { return }
        self.size = size
        self.scale = scale
        guard let stream else { return }
        let configuration = configuration()
        Task { @MainActor in try? await stream.updateConfiguration(configuration) }
    }

    func stop() {
        isStopped = true
        guard let stream else { return }
        self.stream = nil
        Task { @MainActor in try? await stream.stopCapture() }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Frames without a picture mean that the window content didn't change
        guard let surface = buffer.imageBuffer.flatMap({ unsafe CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() }) else { return }
        let frame = unsafe unsafeBitCast(surface, to: IOSurface.self)
        MainActor.assumeIsolated { // sampleHandlerQueue is .main
            if !isStopped { onFrame(frame) }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let stoppedByUser = (error as? SCStreamError)?.code == .userStopped
        Task { @MainActor in
            isStopped = true
            self.stream = nil
            if stoppedByUser { onStoppedByUser() }
        }
    }
}

@MainActor private func focusAlwaysOnTopWindow(_ windowId: OpaqueWindowId) {
    Task.startUnstructured { @MainActor in
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        try await runLightSession(.menuBarButton, token) {
            _ = Window.get(byId: windowId)?.focusWindow()
        }
    }
}

/// Update the panels to match the current focus, visible workspaces and window positions
@MainActor func refreshAlwaysOnTopPanels() async {
    guard !Task.isCancelled else { return }
    let windows = Workspace.all.filter(\.isVisible)
        .flatMap { $0.floatingWindowsContainer.children }
        .compactMap { $0 as? Window }
        .filter(\.isAlwaysOnTop)
    AlwaysOnTopPanel.closeAll(except: windows.map(\.windowId).toSet())
    for window in windows {
        let rect = try? await window.getAxRect(.cancellable)
        // A newer refresh owns the panels once focus changes or this task is cancelled
        guard !Task.isCancelled else { return }
        guard let rect, rect.width > 0, rect.height > 0, window.isAlwaysOnTop else { continue }
        guard let nativeWindowId = window.nativeWindowId else { continue }
        AlwaysOnTopPanel.get(window.windowId, nativeWindowId: nativeWindowId)
            .update(rect: rect, isFocused: globalFocus.windowOrNil?.windowId == window.windowId)
    }
}
