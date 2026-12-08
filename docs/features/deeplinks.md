# Deeplinks

Every launcher row that can take a hotkey can also be run by URL. Karabiner-Elements, a script, a
Stream Deck or a web page can drive Tinycast Mini without a chord of its own:

```sh
open -g "tinycast-mini://command/clipboard-history"
open -g "tinycast-mini://command/search-files?fallbackText=~/Downloads/"
```

A link can carry text for a search screen. **Copy Deeplink** gives the exact link, so nobody has to
build one by hand.

`Features/DeepLinks/` holds:

- `DeepLink`: the parsed link, and the URL builders (`Model/`).
- `DeepLinkInput` (`fallbackText`, `arguments` and `context`): decoded, size-checked, encoded back
  (`Model/`). Only `fallbackText` reaches a target today.
- `DeepLinkConsentPolicy`: which links ask, and the key Always Allow stores (`Model/`).
- `DeepLinkCoordinator`: on `AppCore`. It parses, gates, asks, and hands the target to its feature
  (`UI/`).
- `AllowedDeepLinksSection`: Settings → General → Deeplinks, where an Always Allow is removed
  (`Settings/`).

`ShortcutDeepLink` (`HotKeys/UI/`) is the environment value that puts Copy Deeplink on every
Settings shortcut field; only the Settings window sets it.

## Invariants

- **A link is a hotkey press plus input.** A link with no input resolves to the same `HotKeyAction`
  a recorded shortcut fires and goes to `HotKeyManager.perform`. It toggles where a shortcut
  toggles. Input only reaches a target through that feature's own coordinator.
- **One gate for hotkeys and links.** `AppCore.allowsHotKeyAction(_:)` is the category check for
  both. A link it refuses shows a HUD that names the command; it never fails silently.
- **One mapping from row to action.** `HotKeyAction(entryID:)` turns a row ID into an action, and
  `HotKeyAction.entryID` turns it back. `DeepLink.url(forEntryID:scheme:input:)` returns nil for a
  row no link can run, so a copied link always resolves.
- **The index is never consulted.** A link works from the ID alone, so a command hidden from search,
  or a link opened at login before the first scan, still runs.
- **A link that launches the app waits for `start`.** `AppCore.handleOpenURL` queues until every
  handler is wired, then runs the queue in order.
- **The scheme is the channel's own.** Release answers `tinycast-mini://`, Debug
  `tinycast-mini-dev://`, set by `TINYCAST_URL_SCHEME` in `project.yml` and read through
  `AppURLScheme`.
- **Quit has no link, and any link from outside that carries input asks first**, so typed text is
  never one Return from running something.
- **Consent never travels.** `allowedDeepLinks` is excluded from backups and from
  `settings.json`, since each entry lets any app or web page run a command unasked.

## Links

| Link                                        | Does                                         |
| ------------------------------------------- | -------------------------------------------- |
| `tinycast-mini://`                          | Opens the launcher                           |
| `tinycast-mini://search?fallbackText=2%2B2` | Opens the launcher with the text typed       |
| `tinycast-mini://command/<slug>`            | Runs a built-in command                      |
| `tinycast-mini://settings/<tab>`            | Opens Settings on a tab (`SettingsTab.slug`) |

A row's path is its `AppEntry.id` with the first `:` turned into `/`: `command:clipboard-history`
becomes `tinycast-mini://command/clipboard-history`. Built-in commands use their `CommandID` slug.

Applications and System Settings panes have no link: `open -a` and `x-apple.systempreferences:`
already cover them.

## Input

The parameter names are case-insensitive:

- **`fallbackText`**: text for the target's first field.
- **`arguments`**: URL-encoded JSON. An object fills fields by name, an array fills them in order.
- **`context`**: URL-encoded JSON, one object or a list of them.

Values are coerced to the text a field would hold: numbers and booleans become their text, `null`
becomes empty. **Malformed JSON, a nested value or a parameter over 64 KB (UTF-8 bytes) refuses the
whole link** with a HUD; a link never runs without the input it asked for. Other parameters are
ignored. `arguments` and `context` are parsed and checked, and they count as input for consent, but
no built-in target reads them yet.

| Target                       | Input                                                                 |
| ---------------------------- | --------------------------------------------------------------------- |
| `search`                     | `fallbackText` is typed into the launcher                             |
| A search screen (list below) | `fallbackText` opens it searching; a seeded screen never toggles shut |

The search screens are `clipboard-history`, `search-emoji` and `search-files`. Any other target
ignores its input.

## Consent

`DeepLinkConsentPolicy.requiresConsent(_:input:)` decides. **A link from outside asks first when it
carries input, or when its target acts outside Tinycast Mini.** The second half is an exhaustive switch,
so a new command fails to build until it is classed:

- **Never asks without input**: anything that only opens a Tinycast Mini screen: search screens,
  Settings, About, Export Backup and Import Backup.
- **Always asks**: Paste Sequentially.

Input always asks because a page chose it.

The question names the target, shows the input (`DeepLinkInput.summary`, cut at 160 characters) and
offers **Always Allow**, **Run Once** and **Cancel**. **Cancel is the default**, because the dialog
takes key and a stray Return must not run anything. A target that does not exist is reported as an
unknown link before any question, so a page cannot learn what exists by asking.

Always Allow stores `DeepLinkConsentPolicy.key(entryID:input:)`: the row alone, or the row with its
exact input, the row's ID percent-encoded so a `?` in an ID cannot fake the split. A grant
never covers different input, so a Karabiner key with fixed text asks once and an attacker's text
still asks. A search link's row is `search`. One question shows at a time: a
link that arrives meanwhile is logged and dropped. The gate is checked again after the answer, so a
feature turned off during the question still wins.

## Copy Deeplink

- **Launcher rows**: ⇧⌘C, or ⌘K on the row.
- **Settings**: right-click any shortcut field. The link is the row's.

## Focus

A plain `open` (without `-g`) activates Tinycast before the link arrives. Tinycast is an accessory
app, so it does not take the menu bar, and the menu-bar owner is still the app the reader was in.
`FrontmostApp.current` returns that app when Tinycast itself is frontmost with no window of its own
in key. `PaletteCoordinator.targetApp` and the palette's record of the app it covered use it, so a
paste from a palette a link opened reaches the right app. Pasting with the palette closed still needs
the target app active, so Paste Sequentially wants `open -g`.

## Karabiner-Elements

```json
{
  "description": "Hyper+V opens Tinycast Mini clipboard history",
  "manipulators": [
    {
      "type": "basic",
      "from": {
        "key_code": "v",
        "modifiers": {
          "mandatory": [
            "left_command",
            "left_control",
            "left_option",
            "left_shift"
          ]
        }
      },
      "to": [
        { "shell_command": "open -g 'tinycast-mini://command/clipboard-history'" }
      ]
    }
  ]
}
```
