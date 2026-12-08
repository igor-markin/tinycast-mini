# Backup

Export and import of Tinycast Mini's own data as a single `.tinycast` file. The feature lives in
`Features/Backup/`.

A backup carries one independently selectable category per kind of data, ticked on export and again
on import: **Settings & Shortcuts**, **Clipboard History** and **Launcher Learning**.

## Invariants

- **`SettingsBackup`'s mirror is hand-written, and reflection is never the fix.** `AppSettingsKey` owns
  every key `AppSettings` persists; `SettingsBackupCoverage` says which of them `SettingsData` carries,
  which are sourced from somewhere other than `UserDefaults`, and which are excluded **with a reason**.
  `SettingsBackupTests` fails when a key is none of those. Adding a setting means editing
  `SettingsBackupCoverage` in the same commit.
- **A flag that grants a capability is never carried by a backup.** `SettingsBackupCoverage` lists
  `clipboardTextSearchEnabled`, `allowedDeepLinks` and `settingsFileEnabled` as excluded, each with its
  reason: importing a config must not be able to grant something the user never granted. A `Mirror`
  or a macro is the wrong answer: neither can be read to check what is covered.
- **A ticked category applies only its own fields.** Import reads every JSON file back through
  `slice(for:)`, so a crafted `settings.json` can only apply the fields its own category owns.
  `BackupArchiveTests` writes one file holding every field under each category's name and checks what
  each reads back.
- **No absolute path may enter a `.tinycast`.** A clip's `imagePath` names a file on the Mac that wrote
  it, so `BackupClipboardItem` carries a bundle-relative `imageName` instead. `BackupArchiveTests`
  asserts the produced file contains neither `/Users` nor `/Library`: this file gets sent to
  people.
- **The file carries a format version and a reader accepts only its own.** That is a guard, not a
  migration: the comparison is `==`, so an older and a newer file fail identically and by the same
  statement. Writing it any other way is the first line of a backup-format migration, and there is none.
- **Anything in `Caches` never travels.** A cache regenerates on its own.
- **`BackupCategory` names every category, and its `descriptor` switch is exhaustive.** A new case
  fails to build until it names a label, a symbol, a tint, a bundle subpath (its JSON file or its
  directory) and a count noun, the same bargain `AppEntry.Kind` makes, and why the bundle layout is
  never spelled out twice.

## Layout

| File                                                      | Role                                                                                   |
| --------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `Model/BackupCategory.swift`                              | The categories and the descriptor every one of them must name                          |
| `Model/BackupManifest.swift`                              | The table of contents, the format constant and its guard                               |
| `Model/BackupBundle.swift`                                | The payload directory's layout and part-by-part encode/decode                          |
| `Model/BackupArchive.swift`                               | Directory ⇄ `.tinycast`; the only file importing `AppleArchive`                        |
| `Model/BackupClipboardItem.swift`                         | The portable clip, with no path in it                                                  |
| `Model/SettingsBackup.swift`                              | The settings, hotkey payloads, one slice per JSON category, and their `Codable` shape  |
| `Model/SettingsBackupCoverage.swift`                      | The coverage declaration checked by `SettingsBackupTests`                                            |
| `Service/BackupStaging.swift`                             | One scratch tree, created on init and removed on discard                               |
| `Service/BackupComposer.swift`                            | Stores → staging; `plan` on main, `write` off it                                       |
| `Service/BackupApplier.swift`                             | Staging → stores, returning a per-category summary                                     |
| `Service/SettingsBackup+Stores.swift`                     | Live stores ⇄ `SettingsBackup`: `gather` and the field-by-field `apply`                |
| `Service/BackupActions.swift`                             | The effectful half: file pickers, the archive calls, dialogs, the settings-file switch |
| `Settings/BackupCategorySelection.swift`                  | The category checkboxes, on both halves of the pane                                    |
| `Settings/BackupSettingsView.swift`                       | The pane, which also holds the [settings file](settings-file.md) switch                |

## Inside the file

```
manifest.json              format, app version, createdAt, per-category counts
settings.json              settings, shortcuts, favorites, hidden items, aliases, pinned emoji
clipboard/items.jsonl      one clip per line
clipboard/images/<uuid>.png
learning/{ranking,emoji}.json
```

A category the user didn't tick has no key in `counts` and no files in the archive, which is how the
import picker greys a row out instead of importing nothing and saying nothing.

**Each JSON file is a slice of one `SettingsBackup`.** Export gathers it once and writes
`slice(for:)` per ticked category. Import reads each ticked file back through `slice(for:)` and
applies it through the same field-by-field merge, adding into one summary.

**Clipboard history is JSONL, everything else is JSON.** A single JSON array of 200,000 clips has to be
built in memory to encode and again to decode; a line per clip is one small encode through an open
`FileHandle` on the way out and one mapped read on the way back. Splitting on `\n` is legal precisely
because a newline inside a clip is escaped as `\n` by the encoder and can never appear raw;
`BackupArchiveTests` asserts the line count equals the clip count for exactly that reason.

**AppleArchive, LZFSE, and a deliberately narrow keyset.** `"TYP,PAT,DAT,MOD,MTM"` rather than
`.defaultForArchive`: no `UID`/`GID`, which would restore another Mac's numeric owner, and no `IDX`,
whose hardlink dedup would record a link to a blob outside the staged tree. `MTM` keeps modification times. LZFSE rather than LZMA because clipboard PNGs dominate the
payload and are already compressed.

**Extraction is filtered, not trusted.** `BackupArchive.open` passes an `ArchiveHeader.EntryFilter`
that returns `.skip` for any entry whose path is absolute or contains `..`, and then refuses an extract
holding a symbolic link: a link entry names no `..` at all, so the path filter passes it, and reading
through one would leave the tree the caller chose. `BackupArchiveTests` builds both hostile archives header-by-header
and asserts nothing escapes.

**Staging lives in `Caches`, not `temporaryDirectory`.** It has to sit on the same volume as
Application Support for a clipboard PNG to cross into the bundle as a hardlink rather than a copy.
The main app stages, reads and applies a backup against its live stores. Settings picks the file and
categories, confirms executable imports, and displays the result. Leaving the pane or closing
Settings discards an unused preview. Once the main app starts an import, it keeps the staging tree
until the import finishes. `BackupStaging` sweeps trees left by crashes after a day.

## Coverage, and why it is spelled out

`SettingsBackupCoverage` holds three tables:

- `mirrored`: each `SettingsData` field paired with the `AppSettings` key it carries.
- `externallySourced`: fields no `AppSettings` key stands behind, each saying what it reads instead.
  `launchAtLogin` comes from `LaunchAtLogin`, which owns the login item.
- `deliberatelyExcluded`: keys kept out on purpose, each with its reason as a string.

`SettingsBackupTests` asserts that every `AppSettingsKey` appears in exactly one table, that no field
claims a key twice, and that every exclusion names a real key and carries a non-empty reason. The
duplication between `AppSettings` and this file is the point: it forces a decision about every new
setting rather than defaulting it into a backup.

## Importing

Applying an import writes through `AppSettings` like any other change, so feature switches reproject into
the launcher through the normal observation path. An import reports a summary of what it applied; it is
not silent, because a settings file that quietly changes hotkeys is hostile.

Per category:

- **Settings & Shortcuts** merge field by field.
- **Clipboard** streams through `ClipboardStore.importStoredItems`, off the main actor and on its own
  connection: a restored history runs past the memory window and must never sit in memory or freeze the
  UI. A row is deduped on its text, or on the path its image takes; the blob keeps the name the bundle
  gave it, so importing one file twice lands on the same path and adds nothing. Only a file inside
  `imagesDir` is one retention can ever reclaim, which is why the blob moves there before the row lands.
- **Learning** replaces. Merging two Macs' frecency tables produces a table describing neither.

An `id` never travels with a clip: `items.id` is `UNIQUE`, so a re-import minting fresh identities is
what keeps a second pass from silently failing its inserts.
