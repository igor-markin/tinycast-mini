# Testing and verification

How to check that a change holds up. The automated half is the `TinycastTests` target, Swift Testing
suites hosted by the Debug app; the manual half is the sweep at the bottom of this file. There are no
UI tests.

## Definition of done

The mechanical bar, in one place so it cannot drift. All four pass before a change is finished.

| Check                                                               | Command                                                                            |
| ------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| The test suite                                                      | `xcodebuild test -scheme Tinycast …` (below)                                       |
| Lint, `Model/` purity, settings search, translations and migrations | `./Scripts/lint.sh`                                                                |
| A clean build                                                       | `xcodebuild … -configuration Debug CODE_SIGNING_ALLOWED=NO`, zero **new** warnings |
| Docs still true                                                     | any doc your change made wrong, fixed in the same commit                           |

There is no CI: every item is on you, run locally. Each is expanded below; the manual sweep at the
end of this file is the fifth, judged by what you touched.

## The test suite

The suites run with Apple's own command, on the `Tinycast` scheme, whose test action is the
`TinycastTests` target:

```sh
# every suite
xcodebuild test -project Tinycast.xcodeproj -scheme Tinycast -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build/DerivedData -quiet

# one suite, or one test: append to the same command
    -only-testing:TinycastTests/CalcTests
    -only-testing:'TinycastTests/CalcTests/tooDeepAnExpressionHasNoResult()'
```

`-quiet` leaves the build's errors and each failed check with its values. Xcode's test navigator
runs the same target, down to a single test (editor setup:
[development.md](development.md#tests-in-the-editor)). There is no test script: nothing wraps
`xcodebuild`.

The Test action runs the host in English so assertions on localized text use the same language
on every Mac. The Run action uses the system language.

The target is hosted by `Tinycast Mini Dev.app` and reaches the app's code with `@testable import Tinycast`.
A source only a helper compiles, such as `ClipboardTextExtractor`, is listed by path in the target's
`project.yml` sources, so a suite reaches it while the app never links Vision, PDFKit or Core ML.
A host launched for tests does not start the app: `TinycastLaunch` sees the test session and runs a
bare `NSApplication`, so no hotkey, menu-bar item, monitor or preference load runs underneath a suite.

Swift Testing runs tests in parallel, within a suite and across suites. That is safe because each test
roots its scratch state somewhere of its own (see [Isolation](#isolation)). `.serialized` is for a suite
whose tests share something none of them can own alone, such as the process-wide caches `IconCacheTests` exercises, and
carries a one-line comment naming it.

Suites test the **shipped sources**, never a copy. The pure layer's boundary is held by
`./Scripts/lint.sh`, which fails when a `Model/` file imports AppKit, SwiftUI or Cocoa, and by the
injected environment: a `Model/` type handed its clock and filesystem is one a suite can test
deterministically. A `Model/` type a suite cannot build without the running app is the signal that an
effect leaked into a decision.

### Opt-in checks

A check that needs something a machine may not have stays off unless its `TINYCAST_TEST_*` variable is
set. In a suite that is `.enabled(if:)` on the variable. `xcodebuild` hands a test process only the
variables prefixed `TEST_RUNNER_`, with the prefix removed, so set it under that prefix:

```sh
TEST_RUNNER_TINYCAST_TEST_<NAME>=1 xcodebuild test -project Tinycast.xcodeproj \
    -scheme Tinycast -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData -quiet \
    -only-testing:TinycastTests/<Suite>
```

No suite is opt-in at the moment.

### Writing a suite

```swift
import Foundation
import Testing

@testable import Tinycast

struct CalcTests {
    @Test(arguments: [("2+2", "4"), ("2^3^2", "512"), ("5!", "120")])
    func display(_ query: String, _ expected: String) throws {
        let display = try #require(Self.display(of: query))
        #expect(display == expected)
    }

    @Test func tooDeepAnExpressionHasNoResult() {
        #expect(Self.display(of: String(repeating: "1+", count: 128) + "1") == nil)
    }

    private static func display(of query: String) -> String? { … }
}
```

- **Where.** `Tests/TinycastTests/<Area>/<Subject>Tests.swift`. `<Area>` is the feature folder of what
  it guards (`Calculator`, `Clipboard`, …) or its top-level folder (`App`, `Platform`, `Palette`,
  `DesignSystem`). The type has the file's name. A file extending a suite is
  `<Suite>+<Topic>.swift`; helpers shared by suites live in `Support/`, fixture files in `Fixtures/`,
  which the bundle carries as a folder and `Fixture.url("Platform/process-link-peer.js")` reads. The target takes
  the whole folder, so a new file needs only `xcodegen generate`.
- **Shape.** A `struct` of `@Test` functions is a suite; write `@Suite` only to attach a trait. Make it
  `@MainActor` when what it tests is. Per-test setup goes in `init`; a suite that must clean up is a
  `final class` with a `deinit`, or holds a helper from `Support/` that cleans up after itself.
- **Names.** A test's name says the behaviour it pins: `tooDeepAnExpressionHasNoResult`. Add a
  display string only when a name cannot carry it.
- **Tables.** A list of cases is `@Test(arguments:)`, one argument per case, so a failure names its
  input. Two parallel lists go through `zip`.
- **Checks.** `#expect` for every check; `#require` where the rest of the test cannot run without it,
  such as unwrapping. `#expect(throws:)` for errors.
- **Waiting.** An `async` test awaits its subject. A callback is awaited with `confirmation`, and a
  state change on an `@Observable` subject with `for await … in Observations { … }` under a
  `.timeLimit`. A bounded wait is for a subject that itself has a deadline; never `sleep` until
  something is probably done. A fake standing in for a blocking system call may hold its caller's
  thread on a `Pipe` read the test writes to, as `CommandEscapeTapTests`' `Gate` does; the test awaits.
- **Traits, not code paths.** An environment gate is `.enabled(if:)` and a hang guard `.timeLimit`.
  A test body never reads `ProcessInfo` to decide whether to run. Fix or delete a failing test; one that
  must wait is `.disabled("reason")` or `withKnownIssue("reason")`, with `.bug` where one is filed.
- **Crashes.** Code meant to stop the process is an exit test, `#expect(processExitsWith:)`.

#### What a suite never does

A suite is written for Swift Testing, never as a script of checks that a `main()` runs in order.

- **One test per behaviour.** Tests are independent and run in parallel, so the order they are
  written in means nothing. Never one `@Test` that runs everything.
- **The check sits in the test.** A helper builds an input or reads a result, such as `display(of:)`
  above. One that must check takes `sourceLocation: SourceLocation = #_sourceLocation` and passes it to
  `#expect`, so a failure still points at the test's own line.
- **Helpers throw.** An error in a fixture reaches the test; `try?` with a default would hide it.
- **No mutable `static` state.** Shared, immutable fixtures are `static let`. Anything a test changes is
  its own, created in `init`; a value scoped to one test is a `@TaskLocal`.
- **No hand-rolled waiting.** A test waits with `async`/`await` or `confirmation`, never a
  semaphore, a `RunLoop` spin or a sleep.
- **`Issue.record`** only where no expression can state the check.

SwiftLint enforces what the compiler cannot with custom rules in `.swiftlint.yml`, scoped to
`Tests/TinycastTests/`:

- stopping the host outside an exit test: `exit`, `fatalError`, `precondition`, `assert` and their
  `…Failure` forms;
- shared mutable state: a stored `static var`, or a `var` at file scope, attributes such as
  `@MainActor` included, `@TaskLocal` aside;
- blocking waits: `DispatchSemaphore`, a `RunLoop` or `CFRunLoop` spin,
  `Thread.sleep`, `sleep`, `usleep`;
- shared system state: `UserDefaults.standard`, `UserDefaults()`, the general pasteboard;
- a skip without a reason: `.disabled()`, a bare `withKnownIssue`;
- `XCTest`.

A test that passed before a change passes after it. There is no "I'll fix it next commit". If a change genuinely invalidates a check, the check is rewritten in the same commit
with the reason in the message.

### Isolation

The suites run inside a real app process, in your own login session, against the real system: no
sandbox and no fixture world. `Bundle.main` is `Tinycast Mini Dev.app`, so anything keyed by it is the dev
channel's real state. A test must never mutate state the machine shares with the apps you use:

- **Preferences:** a `UserDefaults(suiteName:)` unique to the test, removed afterwards: a
  `ScratchDefaults` from `Support/`, held for as long as the test uses it. Never `UserDefaults.standard`.
- **Files:** a UUID-named directory under `temporaryDirectory`, removed afterwards: a
  `ScratchDirectory` from `Support/`, held for as long as the test uses it. Never the real `AppPaths`
  or Application Support.
- **Process environment:** never `setenv`. Suites run in parallel in one process, so a variable a test
  needs travels in what it launches. The host inherits
  `xcodebuild`'s environment, not your shell's, so it has no shell `PATH`: a `NodeScript` from
  `Support/` installs a Node stub with the shell's `node` linked beside it.
- **Peers:** a suite never relaunches the host to play the other side of a pipe. A stub script in
  `Fixtures/` stands in, as `PipeFramingTests`' Node peer does.
- **Pasteboard:** `NSPasteboard.withUniqueName()`. Never `NSPasteboard.general`.

`PasteboardTests` uses a private pasteboard, `NSPasteboard.withUniqueName()`: the general
pasteboard is where a running Tinycast Mini would record test data as a genuine copy. `ClipboardManager.fileURLs(on:volatileRoots:)` and
`Paster.write(_:store:to:)` each take the thing they act on as a parameter: a seam that exists so the
test never has to reach for the shared board. Its scratch tree lives under `temporaryDirectory`, which
is itself a volatile root, so the cases about _reading_ files inject an empty root list and the
durability cases run against the shipped roots, with a staged file in `/private/tmp` (a
`ScratchDirectory(_:in:)`) and one in `temporaryDirectory`. File URL boards also cover the capture
cap, exact ordering, rejected prefixes, duplicates and symlinks using private fixtures. The reader cases
add the limit boundaries and the predicate call counts. `Paster.copy(_:store:to:)` and
`copyPlainText(_:to:)` take a board the same way, and `ClipboardEditRunner(pasteboard:)` passes its
own, so `ClipboardCoordinatorTests` reads Edit Entry's copy off a private board.

When a test needs to control an effect (a quit, a Trash move, a Carbon registration), the type under
test takes that effect as an injected dependency. A test never redeclares an app type to stand in for
it, and app code never branches on whether it is under test.

### What to run when

If a change touches anything in the right column, the suite on the left is mandatory.

| Suite                       | Guards                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `FuzzTests`                 | `Launcher/Model/LauncherMatch.swift`, `LauncherOrder.swift`, `LauncherSuggestions.swift`, `EntryNaming.swift`, `ScriptRomanization.swift`, `SearchRelevance.swift`, `LauncherRankingStore.swift`: **a new ranking complaint is a new case in its `denseIndex`**                                                                                                                                                                                                                                                                                                                              |
| `FileSearchTests`           | `FileSearch/Model/`: folding, masks, scoring, ignore rules, priors, scopes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `FileIndexTests`            | `FileIndexCrawler`, `FileIndexSnapshot`, `FileIndex`: a real fixture crawled, written, mapped, searched and live-updated                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `FileSearchSessionTests`    | serialized query execution, coalescing, cancellation and refresh                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `ActionMenuSearchTests`     | Action-menu query normalization and shared fuzzy matching                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `AppInstallationTests`      | Multiple app copies, app-wide preferences and system-language names and search terms; file-favorite persistence, mixed ordering, hidden slots and restoration through the existing favorite key list                                                                                                                                                                                                                                                                                                                                                                                         |
| `RankingTests`              | `Launcher/Model/LauncherRankingStore.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `ScopesTests`               | `Launcher/Model/SearchScopes.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `AppNameTests`              | `Platform/AppDisplayName.swift`: every path that names a scanned bundle                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `LanguageTests`             | `AppLanguage` and both string catalogs: every language's compiled tables, privacy prompts, and plural forms and independent counts selected at runtime                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `LocalizedResourceTests`    | `Platform/LocalizedResource.swift`: `resolved()` matches `String(localized:)` in every language, for plain, contextual, interpolated, plural and missing keys                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `CalcTests`                 | all of `Calculator/Model/`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `ClipboardSearchTests`      | Ordinary and OCR result ordering, opt-in lifecycle, cancellation, pins and type filters                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `ClipboardTextTests`        | Apple Vision/PDF extraction, scheduling, retry backoff and recovery                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `PasteSequenceTests`        | `Clipboard/Model/PasteSequence.swift`: the walk's order, its end, and what starts it over                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `ClipboardRunTests`         | `Clipboard/Model/ClipboardRun.swift`, `Paster.write` for several entries, and `ClipboardStore.landingIndex` |
| `ClipboardTests`            | `Clipboard/Model/ClipboardStore.swift`, `ClipboardFilter.swift`, `ClipboardFileKind.swift`, the colour trio                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `ClipboardCoordinatorTests` | Edit Entry selection across query/type changes and pins, failed writes, deletion during editing and cancellation; `ClipboardEditRunner` on an isolated database and a private pasteboard                                                                                                                                                                                                                                                                                                                                                                                                     |
| `ClipboardThumbnailTests`   | `Platform/Images/ImageThumbnail.swift` copies against the real store: a remove or clear mid-copy leaves none, same-named JPEG/PNG copies stay apart, a timeout or cancel frees the queue, and a failed or unreadable copy falls back to the original; a stand-in script plays the helper                                                                                                                                                                                                                                                                                                     |
| `PasteboardTests`           | `Clipboard/Service/ClipboardManager.swift` capture and `Paster.write`: what a Finder copy reads as, and what a file or image entry writes back                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `EmojiTests`                | `Emoji/Model/EmojiCatalog.swift`, `EmojiGridGeometry.swift`, the generated data and keyword packs                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `EmojiSearchTests`          | `Emoji/Service/EmojiIndex.swift`, `FrequentEmojiStore.swift`, `Scripts/gen-emoji.js`'s keyword format, multilingual search                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `CommandEscapeTapTests`     | `Palette/CommandEscapeTap.swift`: worker run-loop dispatch that never waits for main, timeout recovery, stale actions, installation cancellation and teardown; an injected `Installer` hands out private ports, and no event is posted                                                                                                                                                                                                                                                                                                                                                       |
| `PaletteNavigationTests`    | `Palette/PaletteState.swift`'s screen motions (`prepare`, `replace`, `push`, `pop`) and hover arming, pointer drift, scroll disarming and highlight tokens                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `CompactBarTests`           | Compact shortcut order, selection boundaries, zero-to-four slots, identifiers, isolated preferences and invalid settings-file rejection                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `PaletteEscapeTests`        | `Palette/PaletteEscapeAction.swift`, `CommandEscapeTap.isChord`: what each Escape press undoes, under both Escape preferences and the compact root                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `PaletteFilterTests`        | `Palette/PaletteFilterAction.swift`: which header menu ⌘P opens on each screen, collapsed or not                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `PaletteShortcutTests`      | `Palette/PaletteShortcut.swift`: every row chord, which need the expanded palette and which close an open menu                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `PaletteTabTests`           | `Palette/PaletteTabAction.swift`: the Tab ring, with the clipboard turned off, and sub-screens exiting it |
| `PaletteRangeSelectionTests` | `Palette/PaletteState.swift`: the ⇧ range, its anchor and what drops it |
| `ASCIILayoutTests`          | `Platform/ASCIIKeyboardLayout.swift`: named keys keep SwiftUI's key; letters recover from an ASCII layout                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `PaletteSelectionTests`     | `Features/PaletteRowIndex.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `InterfaceSizeTests`        | `DesignSystem/InterfaceMetrics.swift`, `Features/Settings/InterfaceSize.swift` |
| `AppearanceTests`           | `DesignSystem/Theme.swift`'s colours, `Settings/AppAppearance.swift`, `Platform/Images/SystemIconTheme.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `FormInputTests`            | Native textarea sizing, Unicode selection, undo and code fonts                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `PalettePlacementTests`     | `DesignSystem/Theme.swift`, `Palette/PalettePlacement.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `ScrollRevealTests`         | `DesignSystem/Scrolling/SelectionReveal.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `RedactionTests`            | `DesignSystem/RedactedPlaceholder.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `KeyboardFocusTests`        | `DesignSystem/Interaction/KeyboardFocus.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `PaletteMenuClickTests`     | `Palette/PalettePanel.swift`: complete click-away presses and subsequent control activation, scroll dismissal on native forms, the cursor policy and header-field boundary arrows                                                                                                                                                                                                                                                                                                                                                                                                            |
| `HyperKeyEngineTests`       | Hyper chord transitions for every physical key, device-bit holds, own-bit and other-Shift residue, released modifiers, the Quick Press rule, repeats and interruption recovery                                                                                                                                                                                                                                                                                                                                                                                                               |
| `HotKeyTests`               | `HotKeys/Model/DoubleTapModifier.swift`, `DoubleTapDetector.swift`, `ModifierKey.swift`, `ModifierKeyDetector.swift`, `HotKeyBinding.swift`, `HotKeySpelling.swift`, `HyperKey.swift`, `HIDKeyMapping.swift`, `HotKeyAction.swift`, `Service/KeyShortcut.swift`, and the command→action mapping in `Launcher/Model/CommandID.swift`                                                                                                                                                                                                                                                          |
| `HyperKeyTests`             | `HotKeys/Model/HIDKeyMapping.swift`, `HyperKeyConflictPolicy.swift`, `Service/KeyboardRemapper.swift`, `RemapInstanceLock.swift`: mapping ownership, refused writes, crash recovery, device reconnection, conflict severities, Modifier Keys and Karabiner parsing, another app taking over Caps Lock, one process per Hyper Key; fake keyboards behind `KeyboardMappingSystem`                                                                                                                                                                                                              |
| `HotKeyDispatchTests`       | `HotKeys/Service/HotKeyManager.swift`, `ModifierTapMonitor.swift`. Secure Input side isolation, shared Control registrations, press and release routing, action allowance, binding reload, Settings recording and onboarding conflicts. Uses scratch preferences, fake Carbon registrations and a private Mach port.                                                                                                                                                                                                                                                                         |
| `DeepLinkTests`             | `DeepLinks/Model/`, `HotKeys/Model/HotKeyAction+EntryID.swift`, `Settings/SettingsTab.swift`: every bindable command round-trips through its link and its entry ID, case folding, the channel's scheme, the links that must not resolve, input decoding, encoding and its refusals (bytes, not characters), batches, field filling, consent classes and keys, and every Settings tab slug |
| `PipeFramingTests`          | `Platform/PipeFraming.swift`, `ProcessLink.swift`, `LaunchedExecutable.swift`: a frame round-trips, both size bounds hold, a clean end of stream reads nil, a link to a Node peer (`Fixtures/Platform/process-link-peer.js`) delivers large frames in order and closes once, an oversized message to a stalled peer closes it, and an executable rewritten or swapped is replaced                                                                                                                                                                                                            |
| `SharedStateMirrorTests`    | `App/SharedStateMirror.swift`: Settings' defaults edits keep pending input, merge dictionary entries, converge in the main app's order and never echo                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `CalloutTests`              | `DesignSystem/Theme.swift`, `HotKeys/UI/CalloutPlacement.swift`, the recorder instructions in `Localizable.xcstrings`                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `UninstallTests`            | all five pure files in `Uninstall/Model/`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `UninstallCoordinatorTests` | Confirmation, the exact installation quit gate, success and refusal feedback, and busy-state release through recorded effects                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `IconCacheTests`            | `Platform/Images/IconCache.swift`: row sizing at 1×/2×, warm reuse, stamp and style invalidation, bitmap release, fitted geometry across all 256 alpha values, and that a row icon draws identically to the 96px one                                                                                                                                                                                                                                                                                                                                                                         |
| `EntryIconTests`            | `EntryIcon`: that each case draws, caches and prints apart from the others, and that a moved `FileIconStamp` retires the bitmap decoded before it                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `QuickLookPolicyTests`      | `Platform/QuickLookPolicy.swift`: the types the system previews, the ones it draws as an icon, and a folder named like a file                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `SettingsBackupTests`       | `Settings/AppSettingsKey.swift`, `Backup/Model/SettingsBackupCoverage.swift` |
| `SettingsFileTests`         | Settings keys and value tokens, JSON round trips and issues, import and replace, debounced saves and flush, real file monitoring and symlinks, and per-channel paths on scratch storage                                                                                                                                                                                                                                                                                                                                                                                                      |
| `LauncherSettingsFileTests` | Launcher settings application: invalid records, partial edits, deferred bundles, shortcut moves and records outside search scopes; isolated preferences, injected installed entries and a `HotKeyManager` never activated                                                                                                                                                                                                                                                                                                                                                                    |
| `BackupArchiveTests`        | all of `Backup/Model/`, plus `Backup/Service/BackupStaging.swift`: the bundle, the archive, and every `SettingsBackup` field in exactly one slice that a crafted file cannot widen                                                                                                                                                                                                                                                                                                                                                                                                           |
| `SettingsHistoryTests`      | Settings Back and Forward, sidebar and search identities, result ranking, section reveal requests and highlights                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |

### Purity checks

The layering rule is a SwiftLint custom rule in `.swiftlint.yml`: an `import AppKit`, `SwiftUI` or
`Cocoa` in any `Tinycast/Features/*/Model/` file is a lint error.

Beyond the imports, the injected-environment half is not mechanically checkable, so it is worth an eye
when touching a pure file:

- `Calculator/Model/` still takes its clock via `now`/`calendar`, its rates via `rates` and its
  separators via `format`
- `Uninstall/Model/`'s deciding half still receives directory **names** and a `PathFacts`, never URLs
- `HotKeys/Model/DoubleTap*` still take the clock as a parameter
- `FileSearch/Model/` is still handed the home directory rather than reading it

## Build and size checks

A clean build is part of the bar; nothing builds the app for you, so this is on you.

```sh
xcodegen generate                 # only after editing project.yml
xcodebuild build -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  CODE_SIGNING_ALLOWED=NO
xcodebuild build -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
  CODE_SIGNING_ALLOWED=NO
find ~/Library/Developer/Xcode/DerivedData -name "Tinycast*.app" -maxdepth 6 -print -quit
```

- Zero **new** warnings. Pre-existing ones are not your problem; new ones are.
- No `@unchecked Sendable`, `nonisolated(unsafe)` or `assumeIsolated` added without a stated reason.
- The type-checker did not time out. `LauncherList.rows` already carries an explicit annotation for
  this reason; the fix for a timeout is an annotation, not a restructure.
- Release binary growth under **2%** for an ordinary change.

### Lint

```sh
./Scripts/lint.sh
```

SwiftLint owns the rules that catch defects, including the two checkable comment rules: the
100-character cap and the ban on stacked comment lines. Errors block; warnings do not. There is no
formatter, deliberately; the configuration and the measurements behind that are in
[development.md](development.md#formatting).

Its custom rules guard the architecture: a `Model/` file (and `Features/PaletteRowIndex.swift`) may
not import AppKit, SwiftUI or Cocoa in any spelling ([Purity checks](#purity-checks)), and a suite
may not touch shared state, block or stop the host ([What a suite never does](#what-a-suite-never-does)).
Where a rule is wrong, switch it off for that line and say why:
`// swiftlint:disable:next <rule> - <reason>`. A disable left open for the rest of a file is an error.

The script then runs `Scripts/check-settings-search.js`, one check SwiftLint can't: every
`SettingsAnchor` must be claimed by a section, and every row in `SettingsSearchCatalog` must be
marked by a `SettingsRowTitle`. Either gap compiles and reads fine, and fails only at runtime as a
search result that navigates and then sits there.

Last, `Scripts/check-migrations.sh` fails once a stable release has shipped a migration, which is the
cue to delete it. See [migrations.md](migrations.md).

## Performance measurement

`Platform/Signposts.swift` emits seven intervals on the `com.tinycast.perf` subsystem: `AppCore.start`,
`AppIndex.scan`, `AppIndex.rank`, `PaletteWindowController.show`, `UninstallScanner.discover`,
`UninstallScanner.measure` and `FileIndexer.update`. Open the Time Profiler or
`os_signpost` instrument in Instruments and filter to that subsystem; nothing needs recompiling.

There are no benchmark tools in the repository. Measure a change with Instruments and these signposts,
on the build that ships it.

`Signposts.interval` owns an explicit `defer` around the wrapped work on purpose. The obvious spelling
leaks the interval when the work throws, because the `.end` emit is skipped on the throw path and the
instrument then shows an interval that never closes.

Measure before optimising, and measure the same way twice. For cold launch: quit fully, relaunch, time
it three times, take the median.

### Recorded baselines

Measured at the end of the 2026 refactor, on `main`. Useful as orders of magnitude, not as contracts.

|                                           | Value                                                                                                                                                                |
| ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Release binary                            | 3,655,736 B (from 3,471,592 B at the start of the refactor)                                                                                                          |
| Resident memory                           | 40–80 MB in normal use; the hard ceiling is 100 MB                                                                                                                   |
| `SettingsPaneScanner` warm scan           | 0.014 ms (16.5 ms cold), 52 panes                                                                                                                                    |
| Largest view / owner                      | `RootPaletteView` 662 lines, `AppCore` 284 lines                                                                                                                     |
| Comment density                           | 1,653 of 27,289 source lines (6.1%)                                                                                                                                  |
| The old harness suite                     | ~15 s wall clock, 11-way parallel (~98 s serial, ~140 s before either)                                                                                               |
| `PaletteSelectionTests`                   | 4,902 cases in 39 tests (a tripwire: a change in this count means a modelled screen shape moved)                                                                     |
| `ClipboardStore.pinnedItems`              | 27–127 µs per uncached search, 1,000-row window; no cache earns its invalidation yet                                                                                 |

The `PaletteSelectionTests` count was taken after the Swift Testing migration, from the result bundle:
`xcrun xcresulttool get test-results tests --path <bundle>` lists each argument case.

Launch time, allocation counts and RSS have never been captured as numbers. The signposts are in place,
so any of them can be taken from `main` whenever a change makes it worth knowing.

## Manual regression sweep

There is no UI test suite, so this is it. Run the core sweep for any change that touches the palette;
run the scoped section for whatever feature you touched. Budget about five minutes plus three per
section.

Run against the **Debug channel** (`Tinycast Mini Dev.app`, `dev.markin.tinycast-mini.dev`). It has its own
prefs, caches, TCC grants and login item, so this cannot disturb an installed copy.

### Core

- Palette hotkey opens the launcher; pressing it again closes it; Escape clears a non-empty query,
  then hides on a second press; clicking away closes it
- Search a mode command (Clipboard History, Search Emoji, Search Files)
  and run it: Escape returns to the launcher **with the query still typed and the row still
  selected**, and the next press clears it. The same screen from its own global hotkey hides the
  palette instead, and shows its own header icon rather than a back chevron
- ⌘esc from any depth lands on an empty root search with the window still open; **must be checked
  on a real keyboard**: macOS claims the chord, so `CommandEscapeTap` is the only thing that
  delivers it and it needs Accessibility granted to the running build. With the palette closed, ⌘esc
  still does whatever macOS does with it. Open a menu or dialog over the palette and verify ⌘esc
  passes through while the palette is not key; after dismissing it, the palette chord works again
- A bare ⌫ in an empty field walks the same path Escape does
- General ▸ Escape Key Behavior set to `Close window and pop to root`: Escape on sub-screens closes
  the window, and reopening lands on the root search whatever Pop to Root Search says
- Reopening focuses the search field with an empty query, in the same position and at the same size
- Compact mode: typing expands it, and the search bar does **not** shift vertically during the swap
- Compact mode: the opening frames show no shortcut fill beneath the query before the buttons emerge
- Compact mode: configure zero through four unique shortcuts, replace/remove them and move them up/down;
  disabling a feature hides its button without losing its configured position, and Settings marks
  it Off in the list and lists it under Off in both menus
- Compact mode: Left/Right traverses Search and the visible buttons without wrapping; Down expands
  Search or opens a selected shortcut, Return opens only a shortcut, and typing/pasting starts Search
- Compact mode: Escape at expanded root clears text and collapses in one press, then closes, under
  both preferences
- Compact mode: a round button per enabled configured shortcut; the
  capsule fills the rest, the whole width with none on. Each summon and each cleared query buds them out
  of the capsule's end, the last one never clipped at the window's edge; with Show animations off they
  appear in place. Mouse and keyboard activation open the command immediately, without a fuse,
  delayed reveal or shortcut shapes beneath the expanded panel
- Compact mode: arrow navigation tints the selected glass circle and uses a white monochrome glyph;
  inspect its native contour at actual size in both appearances, without a second fill or stroke;
  the left capsule and rightmost button must remain whole through opening, hovering, and selection,
  and expanding/collapsing after a drag must preserve the visible bar’s top-left position;
  Emoji & Symbols uses the same outlined glyph as the launcher in both Light and Dark
- Verify compact selection in the live glass compositor in both appearances; an offscreen view bitmap
  omits the material and cannot prove selection contrast
- Compact Shortcuts settings: command names sit beside their icons; replacement menus and borderless
  move/remove controls work without stretching the labels across the row
- The expanded header leaves even room above the query and below it, before the first section
- With a CJK IME: the placeholder clears as soon as composition starts and the composing text never
  overlaps it; cancelling composition brings the placeholder back, and the list filters only once the
  candidate is committed; check on a second summon too, where first responder never moved
- Typing filters instantly; ↑/↓ move the highlight and scroll it into view without yanking the list
- ⌃N/⌃P move the highlight as ↓/↑ do; ⌃F/⌃B step compact shortcuts or the emoji grid's selection, and the caret elsewhere
- In the emoji grid, ⇧←, ⌥←, ⌘← and ⌘⇧← edit the query while the selection stays put; with one
  result or none, bare ←/→ move the caret
- The highlight always sits on the row the footer pill describes
- With a calculation typed, the calculator card is first and is selected first
- ⌘↵ on a number, unit or money card puts the answer in the search bar with the caret after it, so
  ` * 2` typed straight away extends it (from ⌘K too); a date or time card offers neither
- With macOS set to a decimal-comma region (Italian), `2,3 + 1,5` answers `3,8`, `max(2,5; 3)`
  answers `3`, and ↵ pastes `3,8`; General ▸ Calculator ▸ Number format `English` restores `2.3 + 1.5`
- Section headers appear in order: Favorites, Suggestions, Results, Applications, System Settings,
  Commands, Files
- With a non-ASCII input source active, ⌘K opens Actions; ↑/↓ move it, ↵ activates, Escape closes it
- In either ⌘K Actions panel, typing filters immediately in the bottom search band without changing
  the palette query; sections survive filtering, **No Results** is centred, and no dissolve covers the
  last row. The native caret blinks; mouse drag and ⌘A select text; ←/→ move through it; ↑/↓ still
  move the menu highlight. Escape clears a non-empty query, then closes the menu on the next press
- The bottom-left app menu also searches from its bottom band; every header menu (including Emoji
  categories and File Search filters) searches from its top band
- The app menu lists About, Settings and, after a separator, Quit; Settings and Quit are reachable
  with the pointer or arrow keys. Filtering to fewer rows shrinks the menu
- A long menu opens with unchanged row insets; while scrolling, rows can reach the panel edges
- A click in the palette but outside its menu closes only the menu; a click outside the palette
  closes both, regardless of the menu query; the next summon accepts typing immediately
- Click the menu search field, pause, then dismiss by clicking the other footer control. The next
  click opens that control's menu once and leaves it open, including when the clicks form a double click
- Footer menus are about 30pt wider; their row hover keeps the shared 10pt menu-row corner
- Tab toggles launcher ↔ clipboard; bare Backspace on an empty query backs out of a sub-screen
- Launching an app focuses it; escaping the palette returns focus to the app you came from
- Paste from clipboard history lands in that app, not in Tinycast
- No flash, flicker or reflow on open, and row metrics unchanged

### Clipboard

- A copy appears at the top within about a second; an image copy records a thumbnail
- Search is correct both under and over three characters
- The type filter searches from its top band, retains its active checkmark when matched, and shows
  centred **No Results** without changing the clipboard query; its native field supports selection
- ⌘. pins and the highlight follows the row into Pinned; ⌘⌫ deletes; ⌘↵ copies without pasting
- With pins, opening it (the first show after launch too) highlights the first pin; clearing a
  query or the filter lands there again
- ⌃X deletes the selected entry and ⌃⇧X clears the history, from the list and from an open ⌘K menu
- ⌃⇧X asks first, through Tinycast's own dialog; Cancel and Esc both leave every entry in place
- ↵ pastes into the previous app; ⌥↵ pastes without closing the palette
- ⌃⌘↵ pastes as plain text: a text entry as typed, a file entry as its path rather than the file
- Default action ▸ Paste as Plain Text: ↵ pastes plain, ⌃⌘↵ pastes, ⌘↵ still copies; an image
  entry's ↵ still pastes the image and its ⌘K menu has no plain row
- ⇧⌘T on an image row and on an image-file row copies the recognized text, and the ⌘K menu carries
  the same Copy Text row
- The "Reading text…" progress pill appears while the helper runs and is replaced by the outcome:
  **Copied text**, or **No text found** when nothing was recognized
- Copy Text on a vanished row reports by kind: "That file has moved or been deleted." for a
  referenced file, "That image is no longer available." for a pruned blob
- Copy Text works with clipboard text search off: the helper is bundled either way
- Copying something else while "Reading text…" shows leaves that copy on the pasteboard, and the
  pill says **Clipboard changed, text not copied**
- A tall phone screenshot and a full-width Retina screenshot copy each line once, whole, in order
- ⌘Y and ⌘K → Quick Look open a captured image, titled **Image**, and a copied PDF; a text entry, a ZIP and a
  folder have no row and ⌘Y does nothing; Escape and ⌘Y close it onto the same row, and holding ⌘Y keeps it open
- With Quick Look open, deleting the entry from its right-click menu closes the panel
- A copy from an excluded app (Settings ▸ Clipboard ▸ Excluded Applications) is **not** recorded
- Password-manager copies are still not recorded
- Off (Settings ▸ Clipboard ▸ Enable Clipboard History): nothing new is recorded, the launcher rows
  and their shortcuts are gone, the menu-bar row is gone, and Tab rings straight past the screen
- Off then on again: existing clips come back; Clear history erases them while it is still off
- Paste Sequentially, bound to a shortcut: copy A, B, C, and three presses paste C, B, A into
  the field in front; a fourth says **Nothing left to paste**; a new copy or a minute's pause
  starts over from the newest; the history's order is unchanged afterwards; holding the shortcut
  or double-pressing it fast never pastes one entry twice
- A text, link, image and file row each drag into another app; a click still selects, a double
  click still pastes, and a right click still opens ⌘K

### Launcher and icons

- Every installed app appears; Settings panes appear under System Settings; running apps show the dot
- Icons render with no placeholder flash on reopen, and Settings ▸ Applications scrolls without hitching,
  even with the scrollbar thumb dragged from end to end in under a second
- An app removed since the last open drops out after a reopen
- Learned ranking still surfaces your habitual result for a short query
- An application row drags onto the Dock and into a Finder window as a copy, never a move, and a
  landed drop hides the palette; a click still launches; no other kind of row drags
- With two copies of one app indexed (same bundle ID, different folders), ↵ on each opens that
  copy, even while the other runs, and only the copy that runs shows the dot. ↵ on a running copy
  reopens it rather than starting a second process
- Quit, Restart and Force Quit act on the selected copy and leave its sibling running. Restart
  waits for an app that takes a moment to exit, then reopens that copy; an app that refuses to quit
  (a save sheet left standing) stays open, and Restart relaunches nothing

### Hotkeys

- The palette, clipboard, emoji and File Search shortcuts fire; a per-app shortcut
  toggles that app
- Recording captures a shortcut, and the old binding does not fire while recording
- A conflicting binding is rejected and names its current owner
- A double-tap binding fires; Hyper Key remaps and its status dot is green
- Each Hyper Key choice (Caps Lock and all eight Left/Right modifiers) sends the chord.
  Quick Press is offered for Caps Lock only, with original-key and Escape actions. Hyper Key never
  requests Input Monitoring
- Plug in a second keyboard: Caps Lock is Hyper there too. Change Hyper Key to a modifier while
  disconnected, then reconnect: Caps Lock works normally again
- An unused Escape action still fires after a long hold; Caps Lock ignores very brief accidental
  presses while off, yet any press turns it off. A combo never triggers Quick Press. With Caps Lock
  input-source switching on, a short press switches sources only while Caps Lock is off
- Right Command as Hyper with Left Command held keeps the chord; Left Shift as Hyper with Include
  Shift off sends ⌃⌥⇧⌘K when Right Shift is held with K
- Run Tinycast Mini Dev next to Tinycast Mini: the second reads Blocked and names the first; quitting the
  first hands the Hyper Key over without a relaunch
- Revoke Accessibility while Hyper is live: the key goes back to normal. Grant it again: Hyper
  returns within a couple of seconds without a relaunch
- Lock the screen: Caps Lock types capitals in the password field; unlocking restores Hyper. Sleep
  and wake do the same
- With Raycast running, Diagnostics… lists it as a warning and Hyper keeps working. Turn on Raycast's
  Hyper Key on Caps Lock: Settings reads Taken Over in red, names the keyboards and Raycast, and
  Diagnostics… lists it under Apps Changing Keys
- With Hyperkey running, the status reads Blocked and a HUD names it; quitting Hyperkey restores
  Hyper without a relaunch. Diagnostics… lists BetterTouchTool as a warning when it runs
- Remap Caps Lock in Keyboard ▸ Modifier Keys: Diagnostics… reports it with the keyboard's name
- In a password field, Hyper with Caps Lock shows the Secure Input HUD at once. Turn on Secure Input
  Compatibility: a Hyper shortcut now fires there, and Diagnostics… names the Secure Input holder
- With Secure Input held, record Hyper+J with and without Secure Input Compatibility: both save ✦J,
  never F18 or ⌃J, and a quick Hyper+J leaves Caps Lock off
- Quit Tinycast: Caps Lock types capitals again on every keyboard, the built-in one included
- With Karabiner-Elements running and Caps Lock left alone there, Hyper with Caps Lock still works;
  quit Tinycast and Karabiner's own remaps keep working. Remap Caps Lock in Karabiner instead:
  Diagnostics… reports a Karabiner conflict
- Every binding survives quit and relaunch

### Uninstall

- The launcher's Uninstall action opens the scan screen; the bundle is first, leftovers sorted by path
- Rows appear with no loading copy at any point; folder sizes fill in behind them and totals climb
- Locked rows cannot be checked; filtering by name works
- Confirming moves items to the Trash and they are **recoverable from it**
- A running app exits before any files move, including a menu-bar app or one launched during confirmation
- An app that refuses to quit leaves every item in place after the grace period
- Full Disk Access appears in both Permissions and File Search, and both open the correct privacy pane
- With Full Disk Access granted, protected leftovers become selectable; administrator-only items stay locked
- Escaping mid-scan cancels promptly with no spinner left behind
- Hiding and immediately restoring the screen never strands an in-flight file icon as a placeholder

### File Search

- With File Search **off**: Search Files is absent, its shortcut no-ops, and no index folder exists
- Without Full Disk Access the pane shows **Required** with the hint, the palette says so, and ↵ and the
  button both open Privacy & Security › Full Disk Access; granting it starts a build with no relaunch
- The first build shows a rising item count in Settings and the palette, then a final count and date;
  Activity Monitor shows the helper's memory, and Tinycast's own footprint is back at its baseline after
- Enabling in Settings exposes Search Files immediately; it persists across relaunch and backup import
- Disabling during a query cancels it, returns the open screen to the launcher and deletes the index
- An empty query lists recent files under home; a filename query returns only entries beneath the scopes
- Files under home rank above system, hidden and bundle files with the same name
- Creating, renaming and deleting a file in `~/Desktop` shows in results within a second
- **Rebuild Index** rebuilds while the old index keeps answering
- Return opens, Command-Return reveals in Finder, and Copy Path keeps the palette open with a HUD
- ⌘Y and ⌘K → Quick Look open an image, PDF, text file and movie, and the movie plays; a `.yml`, `.zip` or
  folder has no row and ⌘Y does nothing
- Escape, Space and ⌘Y close Quick Look onto the same row, and typing reaches the search field
- With Quick Look open, clicking another app closes it and the palette; it also opens over a full-screen app
- A file and a folder drag into Finder as copies and into a browser's upload field; a cancelled drag
  flies back and leaves the palette up, a landed one hides it
- Replacing a query quickly never lets an older result list overwrite the current query
- A broad `.` search can be scrolled end to end; leaving it releases its fitted icons, and repeating the
  cycle does not raise the post-close memory floor
- Replacing the whole disk with one folder narrows results to it after the rebuild; restoring the default
  brings them back
- A cleared scope list returns nothing and never hangs
- A missing scope shows the warning triangle without failing the rest of the index
- The pattern field takes a click; **Add** and Return add `*.log`, which takes effect after the rebuild
- **Add Folder…** adds a `~/…` pattern, and that folder's files leave the results after the rebuild
- Built-in ignore rows carry no remove button; user rows do, and a duplicate or blank is refused
- Recording a shortcut opens the palette straight into File Search, hidden from the launcher or not
- Export, clear both lists and the shortcut, re-import: all three return, defaults undo not duplicated
- **Show in launcher** off (the default): a typed filename lists no Files section
- **Show in launcher** on: three or more characters list up to five files after Results;
  two do not. ↵ opens, ⌘↵ reveals, the copy, paste and ⌃X chords act
  on the row, and a row drags out as a copy
- With Pop to Root Search delayed, close and reopen before the timeout: the launcher keeps its query
  and file results. Let the timeout expire, or use Immediately: reopening starts with an empty query

### Calculator and currency

- `2+2` shows a card; ↵ copies; unit and date conversions work
- `100 usd to eur` shows “Exchange rates unavailable”: the app fetches no rates
- A bare amount (`1 usd`) answers in the Mac's region currency, and follows a change to
  System Settings ▸ General ▸ Language & Region without a relaunch, and nothing prompts for location
- `100km/h in m/s / 2` retains the compound target

### File favorites

- In Search Files, use ⌘K → Add to Favorites on a folder and ⇧⌘F on a file. Open root search with an
  empty query: both appear with app favorites in insertion order, including after relaunch.
- Move files and apps across each other with ⌥⌘↑/↓ and the matching menu actions; selection follows
  the moved row. Remove a favorite through either path; selection stays within Favorites.
- Hold ⌘ and check that each displayed ⌘1–⌘0 opens that favorite, including from the compact palette. The chords slide in from the trailing edge and
  vanish at once on release; ⌘, never shows them before Settings opens, even with ⌘ held past the delay.
- Search for a saved filename, including a short query and accented text: the favorite appears once.
  Turn Show in launcher off: saved files remain available; disable File Search: they disappear.
  Re-enable it: their order returns.
- Export and import settings: the mixed order survives. Move or remove a saved file: opening reports
  the failure and Remove from Favorites still works.

### Deeplinks

Debug answers `tinycast-mini-dev://`; use that scheme for every link below.

- ⇧⌘C on a command row says Deeplink copied; ⌘K lists Copy Deeplink there, and not on an application
  or a System Settings pane. The link starts `tinycast-mini-dev://`
- Right-click a shortcut field in Settings: Copy Deeplink copies its link. The onboarding shortcut
  keys and General's App Launcher field offer no menu
- `open -g` each copied link with the palette closed: it runs what the row's shortcut runs
- Quit Tinycast Mini, then `open -g` a command link: the app starts and runs it
- Open a command's link twice: it toggles, as its shortcut does. Turn the feature off: the link shows
  a HUD naming it and runs nothing
- Hide a command from launcher search: its link still runs. Open a mistyped link: a HUD says it can't
  open it, and nothing asks
- `command/paste-sequentially` asks first. Return chooses Cancel. Run Once runs it and asks again next
  time; Always Allow runs it and never asks again. Settings → General → Deeplinks lists it; remove it
  there and the next link asks again. A clipboard-history link with no input never asks. Export a
  backup: the allowed list is not in it
- `search?fallbackText=echo%20hi` asks first and shows `echo hi`; Cancel leaves the launcher closed.
  Always Allow it: the same link no longer asks, `search?fallbackText=echo%20bye` still does
- Open two asking links back to back: only the first asks; the second runs nothing
- `command/search-files?fallbackText=~/Downloads/`, `command/clipboard-history?fallbackText=a` and
  `search?fallbackText=2%2B2` (after allowing) open their screen already searching
- `?arguments=nope` on any link: a HUD says it can't open it, and nothing runs
- `settings/permissions` opens Settings on Permissions; `settings/nope` shows the HUD

### Settings and backup

- Every pane renders and the sidebar switches without flicker
- Activity Monitor shows a Tinycast Mini Dev (Settings) row while Settings is open, and it is gone a moment
  after the window closes; the main app's own footprint stays flat after visiting every pane
- Settings comes to the front from the menu bar, ⌘, in the palette, the launcher's Settings command,
  About, `tinycast-mini-dev://settings/<pane>` sent from another app, and the Dock icon's reopen
- ⌘Q in Settings closes only Settings; quitting or killing the main app closes Settings too
- Close Settings and immediately open it on another pane. The new process lands on the requested
  pane. Repeat after saving a shortcut and verify the shortcut is still bound.
- Rebuild the Debug app while it runs, then open Settings: a relaunch dialog appears instead, and
  Relaunch brings back a Tinycast whose Settings opens
- Relaunch from the rebuild dialog brings back one responsive Tinycast Mini after the old one has
  gone, and the relaunch opens the palette; opening it again from Finder shows it too
- While a shortcut records in Settings, the main app's shortcuts stay silent (⌃Space opens nothing and
  the recorder reports the conflict); `kill -9` the Settings process mid-recording and they work again
- Favorite a launcher item while a Settings deletion confirmation is open for a different favorite.
  Confirm the deletion and verify the new favorite survives.
- Mirrored status updates live: File Search indexing, Hyper Key status and diagnostics
- A feature switch takes effect in the launcher immediately; every setting survives relaunch
- Export produces a `.tinycast`; import applies it and reports a per-category summary, and the
  launcher shows the imported ranking, frequent emoji, pins and clips at once
- Untick a category on export, and the import picker greys that row out rather than offering it
- Untick a category on **import** and confirm it did not arrive, while the ticked ones did
- An image clip round-trips and still renders; the archive can then be deleted without breaking it
- A file whose `manifest.json` `format` was hand-edited is refused **with a message naming it**
- Cancelling the save panel leaves nothing in `~/Library/Caches/dev.markin.tinycast-mini.dev/backup-staging/`
- Export only Clipboard history: the file holds the clips alone, and importing it restores them
  without touching settings; every Not Included row shows its reason on hover

### Clean install

The realistic storage failure is a store that crashes on an absent file rather than starting empty.
Wipe the Dev channel and check that path directly:

```sh
rm -rf ~/Library/Caches/dev.markin.tinycast-mini.dev
rm -rf "$HOME/Library/Application Support/dev.markin.tinycast-mini.dev"
rm -rf ~/.config/tinycast-mini-dev
defaults delete dev.markin.tinycast-mini.dev 2>/dev/null || true
tccutil reset Accessibility dev.markin.tinycast-mini.dev 2>/dev/null || true
```

- Launches with every store directory absent: no crash, no hang; onboarding runs
- With no saved app language, onboarding uses the primary system language if supported, otherwise
  English; a saved language stays unchanged on relaunch
- The onboarding intro dims only the display where the wizard opens. The window is revealed from
  the logo, at the launcher's default position on that display. The soft circular edge is the only
  part of the window that fades. The logo stays visible throughout. The menu bar and the desktop
  brighten together, and the native shadow becomes visible as the dimming clears. With Reduce
  Motion or Tinycast animations disabled, the wizard appears directly with its shadow
- Welcome leads straight to the pasting step. Without Accessibility, Skip continues to the shortcut step, and
  Grant Access or Return opens System Settings. Once access is granted, Skip goes away and the button
  becomes Next. Each short page is centered between the top of the window and the footer. Next and
  Back slide the pages in opposite directions.
  Escape leaves the wizard open on every step. Closing the wizard opens the launcher, as Get
  Started does, and onboarding does not return on relaunch. Quit Tinycast partway, during the intro
  or on any step: the next launch shows onboarding again from the intro. Settings › General ›
  Welcome guide › Show Again replays it from the intro, in front of the Settings window.
- On the last step, check Launch at login reflects the current setting.
  Without clicking anything, hold modifiers: the keys follow them. Type a shortcut: it is saved at
  once and survives Back and Next. Type one Tinycast already uses: the card names its owner. A lone
  modifier tap records nothing; a double tap does. Without Accessibility, a double tap shows the
  Grant Access notice and pressing it again does not finish onboarding; granting clears the notice.
  Press the saved shortcut and verify the keys respond before the palette opens, ready for typing.
  Onboarding has no Dock entry.
  With no binding, check that ⌘ Space is offered when available. With Spotlight on ⌘ Space, Replace
  Spotlight binds ⌘ Space and unticks Spotlight in System Settings › Keyboard › Keyboard Shortcuts;
  it stays off after logging out and back in. Undo ticks it again and clears the binding. With
  another app using ⌘ Space, Replace Spotlight leaves Spotlight on and shows the warning below the
  keys; record a different shortcut. Return activates the violet Get Started button even without a
  binding.
  Settings still adds a Dock entry while open and removes it when the last ordinary window closes
- Palette opens and lists apps; clipboard history is empty and accepts a first entry
- **Every setting shows its intended default.** Walk the panes: this is what catches a broken
  absence-versus-`false` read
- Quit and relaunch: everything created above persisted
- Nothing was written outside `dev.markin.tinycast-mini.dev/`. Channel isolation is not negotiable: a
  Dev build writing into the stable app's directory is a defect even though the data is disposable
