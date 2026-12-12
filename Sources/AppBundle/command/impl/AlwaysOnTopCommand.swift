import AppKit
import Common

struct AlwaysOnTopCommand: Command {
    let args: AlwaysOnTopCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        guard let window = target.windowOrNil else {
            return .fail(io.err(noWindowIsFocused))
        }
        let oldState = window.isAlwaysOnTop && window.isFloating // The window could be tiled since then
        let newState: Bool = switch args.toggle {
            case .on: true
            case .off: false
            case .toggle: !oldState
        }
        if newState == oldState {
            switch args.failIfNoop {
                case true: return .fail
                case false:
                    let msg = newState
                        ? "Already always on top. Tip: use --fail-if-noop to exit with non-zero code"
                        : "Already not always on top. Tip: use --fail-if-noop to exit with non-zero code"
                    return .succ(io.err(msg))
            }
        }
        if !newState {
            window.isAlwaysOnTop = false
            return .succ
        }
        // Requesting access shows the system prompt only the first time
        if !isUnitTest && !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            return .fail(io.err(
                "always-on-top needs the Screen Recording permission. " +
                    "Allow AeroSpace in System Settings -> Privacy & Security -> Screen Recording, then restart AeroSpace",
            ))
        }
        switch window.windowParentCases {
            case .floatingWindowsContainer: break
            case .tilingContainer:
                window.bindAsFloatingWindow(to: target.workspace)
                if let size = window.lastFloatingSize { window.setAxFrame(nil, size) }
            case .macosFullscreenWindowsContainer, .macosHiddenAppsWindowsContainer, .macosMinimizedWindowsContainer:
                return .fail(io.err("Can't keep macOS fullscreen, minimized or hidden windows on top"))
            case .unbound, .macosPopupWindowsContainer:
                return .fail(io.err(bugPrompt()))
        }
        window.isAlwaysOnTop = true
        return .succ
    }
}
