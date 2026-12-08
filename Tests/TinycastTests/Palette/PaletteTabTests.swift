import Testing

@testable import Tinycast

struct PaletteTabTests {
    struct Press: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let mode: PaletteMode
        var clipboardEnabled = true
        let expected: PaletteTabAction

        var action: PaletteTabAction {
            PaletteTabAction.resolve(mode: mode, clipboardEnabled: clipboardEnabled)
        }
    }

    @Test(arguments: [
        Press(
            testDescription: "the launcher hands on to the clipboard, carrying the typed text",
            mode: .launcher, expected: .carryQuery(.clipboard)),
        Press(
            testDescription: "the clipboard closes the ring, and one search narrows both lists",
            mode: .clipboard, expected: .carryQuery(.launcher))
    ])
    func theRingStepsFromTheLauncherToTheClipboard(_ press: Press) {
        #expect(press.action == press.expected)
    }

    @Test(arguments: [
        Press(
            testDescription: "clipboard off: the launcher rings back onto itself",
            mode: .launcher, clipboardEnabled: false, expected: .carryQuery(.launcher)),
        Press(
            testDescription: "clipboard off: a stranded clipboard still returns to the launcher",
            mode: .clipboard, clipboardEnabled: false, expected: .carryQuery(.launcher))
    ])
    func aStopThatIsOffIsSkipped(_ press: Press) {
        #expect(press.action == press.expected)
    }

    /// A sub-screen is reached by a command or a hotkey, so Tab leaves rather than ringing on.
    @Test(arguments: [PaletteMode.emoji, .fileSearch, .uninstall])
    func aSubScreenExitsToTheLauncher(_ mode: PaletteMode) {
        #expect(
            PaletteTabAction.resolve(mode: mode, clipboardEnabled: true) == .carryQuery(.launcher))
    }

    /// One press per stop from the launcher has to land back on it, or the ring is a dead end.
    @Test(arguments: [
        (true, [PaletteMode.clipboard, .launcher]),
        (false, [PaletteMode.launcher])
    ])
    func pressingThroughTheRingReturnsToTheLauncher(_ clipboardEnabled: Bool, _ stops: [PaletteMode]) {
        var mode = PaletteMode.launcher
        var visited: [PaletteMode] = []
        for _ in stops {
            mode = Self.destination(
                of: PaletteTabAction.resolve(mode: mode, clipboardEnabled: clipboardEnabled))
            visited.append(mode)
        }
        #expect(visited == stops)
    }

    private static func destination(of action: PaletteTabAction) -> PaletteMode {
        switch action {
        case .carryQuery(let next): next
        }
    }
}
