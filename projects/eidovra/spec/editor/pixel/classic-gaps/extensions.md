# Parity gaps: extensions (themes, languages, palettes, dithering matrices, key sets, scripts, custom file formats)

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-1020 to REQ-PXL-1039 and TEST-PXL-1020 to TEST-PXL-1039. Decisions: ADR-1239, ADR-1240, ADR-1241, ADR-1242, ADR-1243, ADR-1244. Closes audit rows F10, F28, F29 and F30 of `docs/pixel-editor-coverage.md` (row M18 and F23 and F27 are in `scripting.md`).
Commands and queries are in the new namespace `extension` (owner PXL, `architecture/contracts.md` §9.1). The owner decisions of 2026-12-12 are the rules of §1.

Sources, fetched 2026-12-12. The Extensions page (https://www.pixel-editor.org/docs/extensions/) says an extension is a ZIP archive renamed `.pixel-editor-extension` that must hold at least a `package.json`, installed with Add Extension in Edit > Preferences > Extensions into the `extensions` folder of the configuration directory
(drop-in install since 1.2-beta10; double-click and drag-and-drop since later releases, per the release notes of 1.3.14.2 and 1.3.17.1), and lists the kinds Keys, Palettes, Languages, Themes, Dithering Matrices and Plugins with Scripts. The pages of each kind give: themes (`contributes.themes` entries with `id` and `path`, category `Themes`; a `theme.xml` with `theme`,
`authors`, `fonts` (which must define `default` and `mini`), `dimensions`, `colors`, `parts` and `styles`, and a `sheet.png` that holds the part sprites; `screenscaling` and `uiscaling` defaults), languages (`contributes.languages` with `id` an ISO 639-1 code, `path` and, since 1.3-rc5, `displayName`),
palettes (`contributes.palettes` with `id` and `path` of a palette file; the page lists no format), dithering matrices (`contributes.ditheringMatrices` with `id`, `name` and `path` of a PNG; the page does not describe the image), keys (`contributes.keys` with `id` and `path` of a `.pixel-editor-keys` XML file, root `keyboard version="1"`,
`<key command shortcut>` rows; custom commands must first exist as plugin commands). The Plugin page (https://github.com/pixel-editor/api/blob/main/api/plugin.md) lists `name`, `displayName`, `version`, `path`, `preferences`, `newCommand`, `newMenuGroup`, `newMenuSeparator`, `newFileFormat` and the `init` and `exit` entry points; the release notes record custom file formats in
1.3.18-beta2 and detection by extension in 1.3.18-beta3 (the pages give no more than that). The Properties page says extensions store properties under the key `publisher/extension-name` from `package.json`. Where a page is silent (the format of a matrix image, the languages' string files, how key sets show in the preferences, disable and uninstall behaviour)
the text here is an Eidovra decision, marked "decision".

## 1. Decisions of the owner (2026-12-12)

The owner decided the points below as recommended (ADR-1239, ADR-1240, ADR-1242, ADR-1243, ADR-1244). Each is a rule of this file.

| Decision | Rule | Where |
|---|---|---|
| Package container | the pixel editor's ZIP with `package.json` is the import format; the installed form is the Eidovra stored form of §3.4 (K3) | §3.4, REQ-PXL-1038 |
| Trust | Install from a local file only; no signing; the SHA-256 and the source path of every package are recorded | §3.4, REQ-PXL-1038 |
| Updates | An installed id is replaced only by a strictly higher version with `replace = true` | REQ-PXL-1038 |
| Code engine | Script and handler code run in the Lua module of `scripting.md` §1.1 on every build | §7, REQ-PXL-1021 |
| Permissions | The manifest field `capabilities`, consented at install and stored; the authority rule of `scripting.md` REQ-PXL-1003 applies to extension code | §3.2, `scripting.md` §1.2 |
| Exposure | The CLI and SDK actors may install, enable, disable and uninstall; agent sessions only by explicit user grant of `write.extension`; `cmd:extension.open_folder` is host-only | the Surfaces lines |
| Fonts | A theme may only choose among the four bundled fonts through the preferences `theme.font` and `theme.mini_font`; a package holds no font file and REQ-DS-002 stands | §4.1, REQ-PXL-1025 |

## 2. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1020 | The extension model: id, logical manifest, content kinds |
| Requirement | REQ-PXL-1021 | `cmd:extension.install`: validation, atomicity, code content |
| Requirement | REQ-PXL-1022 | Enable, disable and uninstall |
| Requirement | REQ-PXL-1023 | Listing, the Extensions preferences group and the extensions folder |
| Requirement | REQ-PXL-1024 | Data-only content never runs code |
| Requirement | REQ-PXL-1025 | Theme contribution: schema and validation |
| Requirement | REQ-PXL-1026 | Theme resolution and selection |
| Requirement | REQ-PXL-1027 | Language contribution: schema and validation |
| Requirement | REQ-PXL-1028 | Language selection, fallback and plural rules |
| Requirement | REQ-PXL-1029 | Palette contribution |
| Requirement | REQ-PXL-1030 | Dithering matrix contribution and its use |
| Requirement | REQ-PXL-1031 | Key set contribution |
| Requirement | REQ-PXL-1032 | File-format registration record |
| Requirement | REQ-PXL-1033 | File-format dispatch and the handler contract |
| Requirement | REQ-PXL-1034 | Extension properties namespaces |
| Requirement | REQ-PXL-1035 | Extension preferences storage |
| Requirement | REQ-PXL-1036 | Limits |
| Requirement | REQ-PXL-1037 | Removing content that is in use |
| Requirement | REQ-PXL-1038 | Package decoding, versions and updates |
| Requirement | REQ-PXL-1039 | Every pixel editor extension kind is covered |
| Command | cmd:extension.install | Install an extension from a staged package |
| Command | cmd:extension.set_enabled | Enable or disable an installed extension |
| Command | cmd:extension.uninstall | Remove an installed extension |
| Command | cmd:extension.open_folder | Reveal the extensions folder |
| Query | qry:extension.list | List the installed extensions |
| Query | qry:extension.get | One installed extension with its contributions |

## 3. Model

### 3.1 Where extensions live

Installed extensions are user-level data: an `ExtensionStore` in the user content store of the host, next to the scripts folder of `scripting.md` §6, never inside a project file or a document. A project that is shared therefore installs nothing on the person who opens it, and a document never embeds extension code.
A document refers to extension content only by data it already holds (a palette is copied into the sprite on import, a theme or a language is a preference, a dithering matrix is an operation parameter), so removing an extension never makes a document unreadable (REQ-PXL-1037). The stored encoding and the placement of the store are §3.4.

### 3.2 Types

### type:ExtensionManifest

- **Owner:** PXL

```rust
pub struct ExtensionId(pub SmolStr);       // "publisher/name": publisher and name each [a-z0-9][a-z0-9_-]{0,63}, one "/" between; at most 128 bytes
pub struct ContentId(pub SmolStr);         // [a-z0-9][a-z0-9_-]{0,63}, unique within one kind inside one extension
pub struct ExtensionVersion { pub major: u32, pub minor: u32, pub patch: u32 }   // "major.minor.patch", each at most 999999999; ordered lexicographically
pub struct ExtensionManifest {
    pub id: ExtensionId,
    pub display_name: SmolStr,             // 1 to 128 bytes, no control character
    pub version: ExtensionVersion,
    pub description: String,               // 0 to 4096 bytes
    pub authors: Vec<SmolStr>,             // at most 16, each 1 to 128 bytes
    pub url: Option<SmolStr>,              // an https URL of at most 512 bytes; it is shown, never fetched
    pub capabilities: Vec<ScriptCapability>,   // at most 16, no repeat; the capabilities the extension's code asks for (`scripting.md` §1.2); empty when there is no code
    pub contributes: Contributions,
}
pub struct Contributions {
    pub themes: Vec<ThemeContribution>,
    pub languages: Vec<LanguageContribution>,
    pub palettes: Vec<PaletteContribution>,
    pub dithering_matrices: Vec<MatrixContribution>,
    pub key_sets: Vec<KeySetContribution>,
    pub scripts: Vec<ScriptContribution>,            // code
    pub file_formats: Vec<FormatContribution>,       // data record plus code handlers
}
pub struct ScriptContribution { pub id: ContentId, pub name: SmolStr, pub entry: ScriptName, pub text: ScriptText }   // an `init(plugin)` script when `entry` is "init"; other scripts are listed in the Scripts menu under the extension's name
pub struct ContentRef { pub extension: ExtensionId, pub content: ContentId }       // written "publisher/name#content"
```

`Contributions` is a closed record: the kinds are the six of the pixel editor Extensions page plus file formats; a package that names another kind is refused (`err:extension.manifest_invalid`, `details.field`).

### type:InstalledExtension

- **Owner:** PXL

```rust
pub struct InstalledExtension {
    pub manifest: ExtensionManifest,
    pub enabled: bool,                    // data content is active only when enabled; code runs only when enabled
    pub installed_at: u64,                // milliseconds, the host clock at install
    pub source_digest: [u8; 32],          // SHA-256 of the package bytes that were installed
    pub source_name: SmolStr,             // the file name the user picked, display only
    pub source_path: String,              // the path text the user picked, display only (§3.4)
    pub grants: Vec<ScriptCapability>,    // the consented capabilities of the manifest, which are the grants of the extension's code
    pub warnings: Vec<ExtensionWarning>,  // from validation (REQ-PXL-1025, REQ-PXL-1031)
}
pub enum ExtensionWarning {
    LowContrast { theme: ContentId, text: SmolStr, surface: SmolStr, ratio_milli: u32 },
    UnknownKey { language: ContentId, key: SmolStr },
    UnknownCommand { key_set: ContentId, command: SmolStr },
}
pub struct ExtensionListing { pub extensions: Vec<InstalledSummary>, pub unreadable: Vec<SmolStr> }   // extensions sorted by id; unreadable: relative paths of store files that failed the checks of §3.4, sorted
pub struct InstalledSummary { pub id: ExtensionId, pub display_name: SmolStr, pub version: ExtensionVersion, pub enabled: bool, pub kinds: Vec<SmolStr>, pub warnings: u32 }
```

### type:ExtensionCommand — Payload enum of the `extension` namespace

- **Owner:** PXL

```rust
pub enum ExtensionCommand {
    Install { package: ContentHash, replace: bool, consent: Vec<ScriptCapability> },
    SetEnabled { extension: ExtensionId, enabled: bool },
    Uninstall { extension: ExtensionId, confirmed: bool },
    OpenFolder {},
}
```

### 3.3 Commands

| ID | Surface | Description |
|---|---|---|
| `ui:panel.preferences.extensions` | Extensions group of Preferences | The list of `qry:extension.list` with the buttons Add Extension (`cmd:extension.install`), Disable or Enable (`cmd:extension.set_enabled`), Uninstall (`cmd:extension.uninstall`, after a confirm modal) and Open Extensions Folder (`cmd:extension.open_folder`, native host only); a package file dropped on the group or on the Preferences dialog installs it |

**Decision predicates of §3.3.** `extension.package_missing(State, Package)` holds when the staged blob is absent. `extension.package_bytes(State, Package)` is the blob's size in bytes. `extension.package_undecodable(State, Package)` holds when the decoder of §3.4 refuses the bytes (not a ZIP archive, no `package.json`, a path escaping the package, a link member, a member over the limits, an unsafe or duplicate member name, an unsupported compression method). `extension.consent_missing(State, Package, Consent)` holds when a capability of the package's manifest is not in the consent.
`extension.manifest_error(State, Package)` is the first manifest violation of REQ-PXL-1020 (an id, a version, a field outside its bound, a closed record with an unknown field). `extension.content_error(State, Package)` is the first violation of the schemas of §4 to §6, with the kind. `extension.installed(State, Id)` holds when an extension with that id is installed.
`extension.version_not_newer(State, Package)` holds when the id is installed and the package version is lower than or equal to the installed one. `extension.has_code(Package)` holds when `scripts` or `file_formats` is not empty. `extension.count_after(State, Package)` is the number of installed extensions after the install.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.extension_count_max` | `256` | installed extensions | `REQ-PXL-1036` |
| `limit.extension_package_bytes_max` | `67108864` | bytes of one package | `REQ-PXL-1036` |
| `limit.extension_content_bytes_max` | `16777216` | bytes of one data contribution | `REQ-PXL-1036` |
| `limit.extension_contributions_max` | `64` | contributions of one kind in one extension | `REQ-PXL-1036` |

### cmd:extension.install — Install an extension from a staged package

- **Satisfies:** REQ-PXL-1021, REQ-PXL-1024, REQ-PXL-1038
- **Gating:** REQ-PXL-1020, REQ-PXL-1021, REQ-PXL-1024, REQ-PXL-1036, REQ-PXL-1038
- **Effects:** eff:Store
- **Limits:** limit.extension_count_max, limit.extension_package_bytes_max
- **Payload:** `ExtensionInstall { package: ContentHash, replace: bool, consent: Vec<ScriptCapability> }`. `package` is a blob placed by a boundary (a picked file or a dropped file, `contracts.md` §5); `replace` is true to install over an installed extension with the same id and a higher version; `consent` is the list of capabilities the user accepted on the consent screen of the install (the CLI passes them with `--grant <capability>`, repeatable).
- **Result:** `ExtensionInstalled { id: ExtensionId, version: ExtensionVersion, replaced: Option<ExtensionVersion>, enabled: bool, warnings: Vec<ExtensionWarning> }`
- **Errors:** err:extension.package_missing, err:extension.package_too_large, err:extension.package_invalid, err:extension.manifest_invalid, err:extension.invalid_theme, err:extension.invalid_language, err:extension.invalid_palette, err:extension.invalid_matrix, err:extension.invalid_key_set, err:extension.invalid_format, err:extension.consent_required, err:extension.already_installed, err:extension.version_not_newer, err:extension.limit_exceeded
- **Undo:** NoEntry (user-level state, not a document).
- **Surfaces:** UI: the Add Extension button of the Extensions group of Preferences, and a package file dropped on the window or on the Preferences dialog; MCP: the tool `extension_install`, listed only for a session that holds `write.extension` (`scripting.md` §1.5); CLI: `eidovra-headless extension install <file> [--grant <capability>]...`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `extension.package_missing(State, Package)` | `err:extension.package_missing` | `REQ-PXL-1021` |
| 2 | `extension.package_bytes(State, Package) > limit.extension_package_bytes_max` | `err:extension.package_too_large` | `REQ-PXL-1036` |
| 3 | `extension.package_undecodable(State, Package)` | `err:extension.package_invalid` | `REQ-PXL-1038` |
| 4 | `extension.manifest_error(State, Package) \== None()` | `err:extension.manifest_invalid` | `REQ-PXL-1020` |
| 5 | `extension.content_error(State, Package) == Theme()` | `err:extension.invalid_theme` | `REQ-PXL-1025` |
| 6 | `extension.content_error(State, Package) == Language()` | `err:extension.invalid_language` | `REQ-PXL-1027` |
| 7 | `extension.content_error(State, Package) == Palette()` | `err:extension.invalid_palette` | `REQ-PXL-1029` |
| 8 | `extension.content_error(State, Package) == Matrix()` | `err:extension.invalid_matrix` | `REQ-PXL-1030` |
| 9 | `extension.content_error(State, Package) == KeySet()` | `err:extension.invalid_key_set` | `REQ-PXL-1031` |
| 10 | `extension.content_error(State, Package) == Format()` | `err:extension.invalid_format` | `REQ-PXL-1032` |
| 11 | `extension.consent_missing(State, Package, Consent)` | `err:extension.consent_required` | `REQ-PXL-1021` |
| 12 | `extension.installed(State, extension.package_id(State, Package)) and (\+ Replace)` | `err:extension.already_installed` | `REQ-PXL-1038` |
| 13 | `extension.installed(State, extension.package_id(State, Package)) and extension.version_not_newer(State, Package)` | `err:extension.version_not_newer` | `REQ-PXL-1038` |
| 14 | `extension.count_after(State, Package) > limit.extension_count_max` | `err:extension.limit_exceeded` | `REQ-PXL-1036` |
| 15 | `true` | `ok(extension.installed_state(State, Package), extension.install_receipt(State, Package), [Store()])` | `REQ-PXL-1021` |

Rows 5 to 10 are checked in the order of the kinds in `Contributions`; a package with several invalid contributions returns the code of the first. A package with code (`extension.has_code`) installs as `enabled = true` and its code runs in the Lua module (`scripting.md` §1.1) with the consented capabilities as grants; the consent row (11) precedes the version rows so that a refused consent changes nothing. The install changes no document. The install order of checks is the table's.

### cmd:extension.set_enabled — Enable or disable an installed extension

- **Satisfies:** REQ-PXL-1022
- **Gating:** REQ-PXL-1022, REQ-PXL-1037
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `ExtensionSetEnabled { extension: ExtensionId, enabled: bool }`
- **Result:** `ExtensionStateReceipt { extension: ExtensionId, enabled: bool, selection_reset: Vec<SmolStr> }` (`selection_reset` names the preferences that fell back, REQ-PXL-1037).
- **Errors:** err:extension.not_found
- **Undo:** NoEntry.
- **Surfaces:** UI: the Disable or Enable button of the extension's row in the Extensions group; MCP: the tool `extension_set_enabled`, listed only for a session that holds `write.extension`; CLI: `eidovra-headless extension enable|disable <id>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ extension.installed(State, Extension))` | `err:extension.not_found` | `REQ-PXL-1022` |
| 2 | `extension.enabled(State, Extension) == Enabled` | `ok(State, extension.state_receipt(State, Extension, Enabled), [])` | `REQ-PXL-1022` |
| 3 | `true` | `ok(extension.enabled_state(State, Extension, Enabled), extension.state_receipt(State, Extension, Enabled), [Store()])` | `REQ-PXL-1022`, `REQ-PXL-1037` |

### cmd:extension.uninstall — Remove an installed extension

- **Satisfies:** REQ-PXL-1022, REQ-PXL-1037
- **Gating:** REQ-PXL-1022, REQ-PXL-1037
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `ExtensionUninstall { extension: ExtensionId, confirmed: bool }`
- **Result:** `ExtensionStateReceipt { extension: ExtensionId, enabled: bool, selection_reset: Vec<SmolStr> }` with `enabled = false`.
- **Errors:** err:extension.not_found, err:store.confirmation_required
- **Undo:** NoEntry. The extension's stored preferences (REQ-PXL-1035) are deleted with it; extension properties that documents hold are kept (REQ-PXL-1034, REQ-PXL-1037).
- **Surfaces:** UI: the Uninstall button, after a confirm dialog; MCP: the tool `extension_uninstall`, listed only for a session that holds `write.extension`; CLI: `eidovra-headless extension uninstall <id> --confirmed`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ extension.installed(State, Extension))` | `err:extension.not_found` | `REQ-PXL-1022` |
| 2 | `(\+ Confirmed)` | `err:store.confirmation_required` | `REQ-PXL-1022` |
| 3 | `true` | `ok(extension.removed_state(State, Extension), extension.state_receipt(State, Extension, false), [Store()])` | `REQ-PXL-1022`, `REQ-PXL-1037` |

### cmd:extension.open_folder — Reveal the extensions folder

- **Satisfies:** REQ-PXL-1023
- **Gating:** REQ-PXL-1023
- **Effects:** eff:OpenExternal
- **Limits:** none
- **Payload:** `ExtensionOpenFolder {}`
- **Result:** `ExtensionFolderOpened { path_display: SmolStr }`
- **Errors:** err:platform.external_unsupported
- **Undo:** NoEntry.
- **Surfaces:** UI: the Open Extensions Folder button of the Extensions group (native host only); MCP: none (host-only); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `platform.cannot_reveal(State)` | `err:platform.external_unsupported` | `REQ-PXL-1023` |
| 2 | `true` | `ok(State, extension.folder_receipt(State), [OpenExternal()])` | `REQ-PXL-1023` |

### qry:extension.list — List the installed extensions

- **Satisfies:** REQ-PXL-1023
- **Gating:** REQ-PXL-1023
- **Limits:** none
- **Parameters:** `{}`
- **Result:** `ExtensionListing`
- **Errors:** none
- **Surfaces:** UI: the Extensions group; MCP: `extension_list`; CLI: `eidovra-headless query extension.list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(extension.listing(State))` | `REQ-PXL-1023` |

### qry:extension.get — One installed extension with its contributions

- **Satisfies:** REQ-PXL-1023
- **Gating:** REQ-PXL-1023
- **Limits:** none
- **Parameters:** `{ extension: ExtensionId }`
- **Result:** `InstalledExtension` (the manifest without script text and without file-format handler text)
- **Errors:** err:extension.not_found
- **Surfaces:** UI: the detail view of an extension row; MCP: `extension_get`; CLI: `eidovra-headless query extension.get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ extension.installed(State, Extension))` | `err:extension.not_found` | `REQ-PXL-1023` |
| 2 | `true` | `ok(extension.installed_value(State, Extension))` | `REQ-PXL-1023` |

### 3.4 The package, the import and the stored form

**Import (K1).** A package is a ZIP archive (the pixel editor's `.pixel-editor-extension`). The decoder is an in-tree reader of the ZIP central directory that inflates with `miniz_oxide` (no new dependency). It accepts only compression methods 0 (stored) and 8 (deflate) and refuses, with `err:extension.package_invalid`: ZIP64, encryption, multi-disk archives, a member whose external attributes mark a symbolic link, an absolute path, a path with a `..` segment, a backslash or a drive prefix, a duplicate member name (compared after NFC), a name over 255 bytes or a member whose expansion exceeds `limit.extension_content_bytes_max`, and a total expansion above `limit.extension_package_bytes_max`. The archive must hold `package.json` at its root.

`package.json` maps to the logical manifest of §3.2: `publisher` and `name` give `id` as `publisher/name` exactly as written (a value outside the pattern of `ExtensionId` is `err:extension.manifest_invalid`, `details.field`); `displayName` (default: `name`), `version` (`major.minor.patch`, digits only), `description` (default empty), `categories` (read and ignored) and `contributes`. `contributes` has the keys `themes`, `languages`, `palettes`, `ditheringMatrices`, `keys` and `scripts` of the pixel editor page, and the Eidovra key `fileFormats`; each is an array of objects with `id`, `path` and the extra fields the pixel editor page names for that kind (`name` for a matrix, `displayName` for a language). `path` names a member of the archive. For palettes, matrices and keys the member is the pixel editor file the page describes (§4.4, §5.1, §5.2); for themes, languages, file formats the member is a JSON file holding the contribution record of §4.1, §4.3 or §7 in its field names (snake case); for scripts the member is a `.lua` file (its stem is the `entry` name and its text the script text). An pixel editor theme (`theme.xml` with `sheet.png`) is not a theme here and is refused with `err:extension.invalid_theme` (ADR-1240). The Eidovra key `capabilities` of `package.json` is an array of at most 16 capability texts of `scripting.md` §1.2. Any other top-level key is ignored.

**Trust (decided).** Installation is from a local file only (a pick, a drop, or the CLI path); there is no catalogue, no network fetch and no signature. The SHA-256 of the package bytes and the path text the user picked are recorded in the stored form. The consent of `scripting.md` §1.2 item 1 is the only gate on code.

**The stored form.** The installed form is not the ZIP. Each installed extension is one file of the extension store, `extensions/<publisher>/<name>.eidx` under the user content store (in the browser host, the same relative path under `eidovra/` in OPFS), written atomically through the Files adapter (a temporary file in the same folder, then a rename). The bytes are:

| Offset | Size | Content |
|---|---|---|
| 0 | 4 | the magic `EIDX` |
| 4 | 1 | the format version, `1` |
| 5 | n | `StoredExtension` in the canonical encoding of ADR-0006 (the postcard profile of DATA `serialization.md` §2: fields in declaration order, enums by variant index from 0, minimal varints, strings in NFC UTF-8) |
| 5 + n | 32 | the BLAKE3 hash of every preceding byte |

```rust
pub struct StoredExtension {
    pub manifest: ExtensionManifest,        // with every contribution record and script text inline
    pub enabled: bool,
    pub installed_at: u64,                  // milliseconds, the host clock at install
    pub source_digest: [u8; 32],            // SHA-256 of the package bytes
    pub source_name: SmolStr,               // the file name picked
    pub source_path: String,                // the path text picked, 0 to 1024 bytes, display only; empty in the browser host
    pub grants: Vec<ScriptCapability>,      // the consented capabilities of the manifest (`scripting.md` §1.2), sorted by text form
    pub warnings: Vec<ExtensionWarning>,
    pub members: Vec<StoredMember>,         // every non-directory member of the package except `package.json`, sorted by path in byte order
}
pub struct StoredMember { pub path: SmolStr, pub bytes: Vec<u8> }
```

Variant order is part of the format: `ScriptCapability` is `Files` 0, `Network` 1, `Clipboard` 2; `ExtensionWarning` is `LowContrast` 0, `UnknownKey` 1, `UnknownCommand` 2; a new variant is appended at the end and the format version is bumped. A reader refuses a file with another magic, another version, a hash that does not match, a count that exceeds the remaining bytes, or trailing bytes; the file is then not loaded and its relative path appears in `ExtensionListing.unreadable`. The encoding of a value is unique, so two equal `StoredExtension` values give equal bytes. The `members` are what a script of the extension reads as "the extension's own folder" (`scripting.md` §1.3). The extension's preferences are a separate record (REQ-PXL-1035) and are not part of this file.

## 4. Themes, languages and palettes (data)

### 4.1 Theme contribution

```rust
pub struct ThemeContribution {
    pub id: ContentId,
    pub name: SmolStr,                                  // 1 to 64 bytes, no control character
    pub base: ThemeId,                                  // Dark or Light (design-system/tokens.md): every token not named below is the base theme's
    pub colors: Vec<(ThemeColorName, HexColor)>,        // at most 40; names are the fields of ThemeColors (design-system/color.md §2), each at most once
    pub icon_palette: Vec<IconPaletteEntry>,            // at most 24 (4 states x 6 slots)
    pub strokes: Vec<(SmolStr, u16)>,                   // names are the fields of Strokes, values in tenths of a point, 0 to 160
    pub radii: Vec<(SmolStr, u16)>,                     // names are the fields of Radii, values in tenths of a point, 0 to 160
    pub metrics: Vec<(SmolStr, u16)>,                   // names are the f32 fields of Metrics, values in tenths of a point, 1 to 2000
    pub default_density: Option<DensityMode>,
    pub glyphs: Vec<GlyphReplacement>,                  // at most 256: a replacement icon grid for an existing icon id
}
pub struct HexColor(pub u32);                            // "#rrggbb" (alpha 255) or "#rrggbbaa", upper or lower case; straight alpha, converted to the premultiplied Color32 when resolved
pub struct IconPaletteEntry { pub state: IconState, pub slot: u8, pub color: HexColor }   // IconState: Rest, Hover, Pressed, Disabled; slot 1 to 6
pub struct GlyphReplacement { pub icon: SmolStr, pub glyph: Glyph }                       // `icon` is an `ui:icon.*` id of icons.md; `glyph` has the same width and height as the icon and cells 0 to 6
```

Theme validity (`extension.theme_error(Theme)` is `None()` when all hold): every name is a field of its struct; no name repeats; values are in range; each `GlyphReplacement` names an existing icon, has that icon's size, and has cells in `0..=6`; and the resolved tokens (§4.2) satisfy the structural invariants `ds.structure_invariants_hold`
(hit rectangles of `design-system/tokens.md` §5.2, positive metrics, icon grids). Contrast is not a validity rule: a resolved theme whose text colours fall below INV-DS-001 (4.5:1 for normal text, `color.md` §4.1) on a placement surface installs with the warning `LowContrast`, which the Extensions group and the theme selector show; the selector marks the theme (decision: pixel editor themes carry no such rule).
A theme carries no font file and no image sheet: fonts are the four bundled files of REQ-DS-002 (the preferences `theme.font` and `theme.mini_font` choose among them), and the pixel editor's `sheet.png` parts correspond here to the colours, the icon palette, the stroke and radius tokens and the glyph replacements, which are what the egui-drawn chrome of `design-system/chrome.md` reads (ADR-1240).

### 4.2 Theme resolution

`theme.resolve(Theme, Density)` is the `ThemeTokens` of the base theme at `Density` with each override applied by field name: a colour replaces the `ThemeColors` field (premultiplied: `c * a / 255` rounded half to even per channel); an icon palette entry replaces the slot of the state; strokes, radii and metrics replace their field (tenths of a point divided by 10 as `f32`); `default_density` is used when the user has not chosen a density.
The icon palette fields not named, and the derived colours of `color.md` §2.2 (`selection_overlay`, `drop_target_fill`) are derived from the resolved colours by the rules of those sections, so that a theme that changes `accent` changes them. Resolution is a pure function.

### 4.3 Language contribution

```rust
pub struct LanguageContribution {
    pub id: LanguageTag,                                 // two lower-case letters (ISO 639-1), optionally "-" and two upper-case letters (a region): "es", "pt-BR"
    pub display_name: SmolStr,                           // 1 to 64 bytes: the name shown in the language list, in that language
    pub plural: PluralRule,                              // OneOther (the rule `en-1` of mechanical-forms §4), OtherOnly, OneFewManyOther
    pub strings: Vec<(StringKey, Template)>,             // at most 20000
}
pub struct StringKey(pub SmolStr);                       // "ui:<id>" for the label of a control or menu row, "ui:<id>#<n>" for row n of the text table of that ui id
pub struct Template(pub String);                         // 0 to 1024 bytes; placeholders `{name}` and `{count, plural, one {..} other {..}}` as in mechanical-forms §4
```

A language is valid when: the tag matches; the display name is in bounds; no key repeats; each template has exactly the placeholder names and plural placeholders of the English template of the same key (extra or missing names are `err:extension.invalid_language`, `details.key`), the plural placeholder of a template lists exactly the categories of `plural`, and every template is within bounds.
A key that names no translatable string of this specification version is kept and gives the warning `UnknownKey` (a pack written for another version keeps working for the strings it still has).

| Rule | Categories, for a count `n` (integer, never negative) |
|---|---|
| `OneOther` | `one` when `n == 1`, else `other` (the rule `en-1`) |
| `OtherOnly` | `other` for every `n` (Japanese, Chinese, Korean) |
| `OneFewManyOther` | `one` when `n rem 10 == 1` and `n rem 100 \== 11`; `few` when `n rem 10` is 2 to 4 and `n rem 100` is not 12 to 14; `many` when `n rem 10` is 0 or 5 to 9, or `n rem 100` is 11 to 14; else `other` (Russian, Polish, Ukrainian; the fractional categories do not occur because counts are integers) |

The set of rules is closed and grows only by a decision of this specification; a language whose rule is not in the set uses the nearest of the three and notes it in `display_name`'s pack description (decision).

### 4.4 Palette contribution

```rust
pub struct PaletteContribution {
    pub id: ContentId,
    pub name: SmolStr,                     // 1 to 64 bytes
    pub format: PaletteFormat,             // Gpl, JascPal, Act, Hex, PxlPalette (raster/palette-formats.md §6)
    pub bytes: Vec<u8>,                    // at most PaletteFileLimits::MAX_FILE_BYTES
}
```

A palette is valid when the parser of `palette-formats.md` for `format` accepts `bytes` (`palette.parse` is `Ok`), the entry count is within `limit.palette_max_entries` and the name is in bounds. The pixel editor page lists no format; the five formats the importer reads are the accepted set (decision), and a `.png` palette is accepted as `format` by decoding it to the colour list of `palette-formats.md` §8.6 before storing.

## 5. Dithering matrices and key sets (data)

### 5.1 Dithering matrix contribution

```rust
pub struct MatrixContribution {
    pub id: ContentId,
    pub name: SmolStr,                     // 1 to 64 bytes
    pub cols: u8,                          // 1 to 16
    pub rows: u8,                          // 1 to 16
    pub values: Vec<u8>,                   // cols * rows thresholds, row-major, each 0 to 255
}
```

A matrix is valid when `cols` and `rows` are in 1..=16 and `values` has exactly `cols * rows` entries. The pixel editor page gives only the path of a PNG; a package in the PNG form is read as a grayscale image of `cols` by `rows` pixels whose luma is `values` (decision, since the page does not describe the image), and `cols * rows` is at most 256.
The **rank matrix** `dither.rank(Matrix)` replaces each value by its rank among all values, ties broken by row-major position, so it holds each of `0..N-1` exactly once for `N = cols * rows`; the ordered dithering of `raster/dithering.md` §8.2 then runs with `M = rank[y rem rows][x rem cols]` and this `N` (the Bayer matrices are the square cases, and a Bayer-shaped matrix gives the Bayer result). RAS gains the variant
`DitherMode::OrderedMatrix { matrix: ContentRef, strength: u8 }` beside `Ordered { matrix: BayerSize, strength }` (RAS owner request recorded here; the arithmetic of §8.2 is unchanged because it reads `M` and `N` only).

### 5.2 Key set contribution

```rust
pub struct KeySetContribution {
    pub id: ContentId,
    pub name: SmolStr,                     // 1 to 64 bytes
    pub keymap: Keymap,                    // shortcuts/index.md section 1: binds and unbinds
}
```

A key set is valid when every chord uses a key of `shortcuts/index.md` §1 (otherwise `err:keymap.unsupported_key` is the cause in `details`), no chord is reserved (§4 of that file), and no (context, chord) pair is bound twice. A command that is not registered is kept and gives the warning `UnknownCommand` (a plugin command registers when its extension loads, as the Keys page says a command must exist first).
The selected key set is a layer of the effective keymap between the default table and the user's own records: the fold order of `shortcuts/index.md` §2.3 becomes (1) the default table, (2) the key set's `bind` records, (3) its `unbind` records, (4) the user's `bind` records, (5) the user's `unbind` records, each in file order; the user's own edits therefore always win. The selection is the preference `keymap.key_set` (`ContentRef` or none, default none); selecting a key set changes no stored user record.

## 6. Selection, fallback and preferences

| Preference | Type | Range | Default | Effect | Basis |
|---|---|---|---|---|---|
| `theme.custom` | `Option<ContentRef>` | an enabled theme contribution, or none | none | the active theme is `theme.resolve` of that contribution; with none, `general.theme_mode` chooses the built-in theme | decision |
| `general.language` | enum | `en`, and the `id` of every enabled language contribution (as `ContentRef`) | `en` | the language of every label and text table row | S-PREFS, decision |
| `keymap.key_set` | `Option<ContentRef>` | an enabled key set, or none | none | §5.2 | decision |

The three rows are added to `classic/part-d-preferences.md` (§1.1, §1.12 and the keymap group). A selection that names content that is not installed or not enabled falls back at once to its default and is reported in `selection_reset` of the command that removed it (REQ-PXL-1037). The Extensions group (`extensions`) holds no preference keys: its state is the extension store (`ui:panel.preferences.extensions`, REQ-PXL-1023).
**Language fallback.** A label or text row is looked up in the selected language by its `StringKey`; a missing key uses the English text of this specification. The look-up is a pure function `lang.text(Language, Key, Bindings)`.

## 7. File formats registered by extensions

```rust
pub struct FormatContribution {
    pub id: ContentId,
    pub name: SmolStr,                     // 1 to 64 bytes: the name in file dialogs
    pub extensions: Vec<FileExt>,          // 1 to 8, each [a-z0-9]{1,8}, lower case
    pub binary: bool,                      // true: the file is bytes; false: UTF-8 text with any line ending
    pub supports: FormatSupports,
    pub load: Option<ScriptName>,          // the function in the extension's scripts that decodes a file; code
    pub save: Option<ScriptName>,          // the function that encodes a sprite; code
}
pub struct FormatSupports { pub load: bool, pub save: bool, pub animation: bool }   // `load` is true only with a `load` function, `save` only with a `save` function (decision: the Plugin page lists `supports` without its values)
pub struct FileExt(pub SmolStr);
```

The same record is produced by `plugin:newFileFormat{...}` during `init(plugin)` (`scripting.md` §5.9); both forms are checked by the same rules: the id and name are in bounds, each extension is lower case and 1 to 8 characters, **no extension equals a built-in format's extension** (`FormatId::from_extension` is `Some`, so the pixel editor rule that custom extensions cannot overlap built-in ones holds) **and no extension is registered by another enabled extension**, `supports.load` holds exactly when a `load` function is named and `supports.save` exactly when a `save` function is named.
A conflict is `err:extension.format_extension_taken` at runtime registration and `err:extension.invalid_format` at install. A registration lives while its extension is enabled.

**Dispatch.** The file-type of a name is: the built-in `FormatId::from_extension` when it is `Some`; otherwise the registration that lists the extension; otherwise none (the CLI exit 2 of `classic/part-d.md` §3.4). `FormatRef` is `Builtin(FormatId)` or `Custom(ContentRef)`; `cmd:sprite.import`, `cmd:sprite.export_file`, `qry:sprite.probe` and the file dialogs take a `FormatRef` where they took a `FormatId` (an additive widening, requested from the owners of `formats/`). The dialogs list each registration's `name` and extensions with the built-in formats.
The magic-byte probe of `qry:sprite.probe` runs first and only for built-in formats; a custom format is chosen by extension alone (the release notes of 1.3.18-beta3 describe the same), and the user can override it in the open dialog.

**The handler contract** (the Lua module of `scripting.md` §1.1 with the grants of §1.2 and §1.3): a load handler receives the file's bytes and name and must build the sprite by the object API of `scripting.md` §5.4 in one activation on a fresh draft; the commit creates one new document whose first state is that draft and whose history is empty (the open is not undoable). A save handler receives a read-only view of the sprite and the target name and returns the bytes to write;
the host writes them through the Files adapter as `cmd:sprite.export_file` does, atomically (`formats/pxl-chunks.md` §8). A handler gets no file access beyond its input bytes and its output bytes; the pixel editor's `onload(filename)` that reads the file itself is served by an `io.open` limited to that file (the picked-file rule of `scripting.md` §1.3). A handler error is `err:extension.format_handler_failed` (`details.stage` is `load` or `save`, `details.message`) and creates no document and writes no file.
Limits of the loaded sprite are those of `cmd:sprite.create` (`err:sprite.invalid_size`, `err:sprite.pixel_budget_exceeded`).

## 8. Requirements

### REQ-PXL-1020 — The extension model: id, logical manifest, content kinds

- **Statement:** An extension has a validated id `publisher/name`, a version, a display name, and a closed set of contributions (themes, languages, palettes, dithering matrices, key sets, scripts, file formats); the manifest is checked against the bounds of §3.2 after the decoder of §3.4, and a manifest that violates a bound or names another kind is refused with `err:extension.manifest_invalid` and `details.field`.
- **Priority:** must

#### AC-PXL-1020.1 — Manifest bounds

- **Criterion:** For 500 generated manifests that break one bound each (id pattern, a 129-byte id, version component 1000000000, display name 0 or 129 bytes, 17 authors, a non-https url, 65 contributions of one kind, an unknown kind) the install is refused with `err:extension.manifest_invalid` and the broken field in `details.field`; 500 valid manifests pass. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, pxl.manifest_case,
        holds(pxl.manifest_error(M) \== None())
        => holds(extension.install_result(M) == Err("extension.manifest_invalid")
                 and extension.error_detail(M, "field") == pxl.manifest_error_field(M)))
    & all(M, pxl.manifest_case,
        holds(pxl.manifest_error(M) == None())
        => holds(not_err(extension.install_result(M), "extension.manifest_invalid"))).
evidence := [sampled(gen.ManifestCase, 500), sampled(gen.ManifestCase, 500)].
```

### REQ-PXL-1021 — `cmd:extension.install`: validation, atomicity, code content

- **Statement:** An install validates the whole package before it changes anything and either installs every contribution or none; a package with any invalid contribution is refused with the code of the first invalid kind (§3.3 rows 5 to 10); a package with code (`scripts`, `file_formats` handlers) installs enabled, its code runs in the Lua module with the consented capabilities as grants, and the install is refused with `err:extension.consent_required` when a capability of the manifest is not in the consent; the install changes no document and no preference.
- **Priority:** must

#### AC-PXL-1021.1 — All or nothing

- **Criterion:** For 300 generated packages of 1 to 12 contributions with one invalid contribution at a random place, the install returns the code of the first invalid kind in the order of `Contributions`, the extension store is equal to its value before, and no preference or document changes; the same package with the invalid contribution removed installs every contribution. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_extension_install_case,
        holds(extension.has_invalid_contribution(K))
        => holds(extension.install_result(K) == Err(extension.first_invalid_code(K))
                 and extension.store_hash(extension.after(K)) == extension.store_hash(extension.before(K))
                 and pxl.documents_hash(extension.after(K)) == pxl.documents_hash(extension.before(K))))
    & all(K, pxl_extension_install_case,
        holds(\+ extension.has_invalid_contribution(K))
        => holds(extension.installed_contributions(extension.after(K)) == extension.package_contributions(K))).
evidence := [sampled(gen.ExtensionInstall, 300), sampled(gen.ExtensionInstall, 300)].
```

#### AC-PXL-1021.2 — Code content runs, with consent

- **Criterion:** Installing a package that holds a theme and a script whose manifest lists `clipboard`: with the consent `[]` the install returns `err:extension.consent_required` with `details.capabilities == ["clipboard"]` and the store is unchanged; with the consent `["clipboard"]` it installs both enabled, stores the grant, and `cmd:script.run` of the extension's script runs and reads the clipboard; a script of the same extension that asks for `files` is refused with `err:script.permission_denied`. 20 of 20 runs on each host.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("extension-theme-and-script", 1), host("native"), host("browser")].
do := [cmd("cmd:extension.install"), cmd("cmd:script.run")].
expect := [consent_missing_error == "extension.consent_required", store_unchanged_on_refusal == true, theme_installed == true, script_runs == true, grant_stored == true, ungranted_capability_refused == true].
```

### REQ-PXL-1022 — Enable, disable and uninstall

- **Statement:** `cmd:extension.set_enabled` activates or deactivates an extension's contributions (data content and code; its registered commands, menu groups and file formats are removed when disabled and `exit(plugin)` runs once), is idempotent, and resets any preference that named its content; `cmd:extension.uninstall` requires `confirmed = true`, removes the extension and its stored preferences, and keeps documents unchanged.
- **Priority:** must

#### AC-PXL-1022.1 — State transitions

- **Criterion:** For 300 generated stores and operations, enabling an enabled extension and disabling a disabled one return the unchanged store and no effect; disabling removes the contributions of the extension from the active set; uninstalling without `confirmed` returns `err:store.confirmation_required` and changes nothing; after uninstalling, `qry:extension.get` returns `err:extension.not_found`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_extension_state_case,
        holds(extension.state_result(K) == extension.expected_state_result(K))
        & holds(extension.active_contributions(extension.after(K)) == extension.expected_active_contributions(K))).
evidence := sampled(gen.ExtensionStateOp, 300).
```

### REQ-PXL-1023 — Listing, the Extensions preferences group and the extensions folder

- **Statement:** The Extensions group of Preferences (`ui:panel.preferences.extensions`) lists `qry:extension.list` (name, version, kinds, enabled, warnings), offers Add Extension, Disable or Enable, Uninstall (confirm) and, on the native host, Open Extensions Folder; a dropped package file runs `cmd:extension.install`; the group has no preference keys.
- **Priority:** must

#### AC-PXL-1023.1 — The group

- **Criterion:** The Extensions group shows one row per installed extension in id order with the fields above, the four buttons run the commands of §3.3, Open Extensions Folder is enabled on the native host only, a package dropped on the Preferences dialog installs it, and an install error shows its code's message in the group. 30 of 30 interaction runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("extensions-three-installed", 1), host("native"), host("browser")].
do := [open("ui:panel.preferences.extensions"), click_add_extension(), click_disable("a/b"), click_uninstall("a/b"), drop_package_file(), click_open_folder()].
expect := [rows_in_id_order == true, buttons_run_commands_of_section_3_3 == true, open_folder_enabled_native_only == true, dropped_package_installed == true, error_message_shown == true].
```

### REQ-PXL-1024 — Data-only content never runs code

- **Statement:** The kinds themes, languages, palettes, dithering matrices and key sets are data: their schemas hold no script, expression, path to read or URL to fetch, installing and using them runs no extension code, and they work with no script engine, under every permission option.
- **Priority:** must

#### AC-PXL-1024.1 — No execution path

- **Criterion:** A static check of the types of §4 and §5 finds no field that is a script, a function name, a path or a URL to be read; and a run of every data kind (install, select, use) in a build with the script engine removed completes with no `err:script.*` and no call into extension code (counted by an instrumented engine stub that fails on first call). Zero calls.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, pxl.data_contribution_type,
        all(F, pxl.contribution_field,
            holds(array.any(fields_of(T), Same(F))) => holds(field_kind(F) \== Script() and field_kind(F) \== FunctionName() and field_kind(F) \== ReadPath() and field_kind(F) \== FetchUrl()))).
evidence := static("types of extensions.md sections 4 and 5, and an instrumented run with the engine stubbed").
```

### REQ-PXL-1025 — Theme contribution: schema and validation

- **Statement:** A theme contribution has the fields of §4.1 and is valid exactly when every override names a field of its struct, no name repeats, values are in range, glyph replacements match their icon's size with cells 0 to 6, and the resolved tokens satisfy `ds.structure_invariants_hold`; a resolved theme below the text contrast of INV-DS-001 installs with the warning `LowContrast` and is marked in the selector; no theme holds a font file.
- **Priority:** must

#### AC-PXL-1025.1 — Validity

- **Criterion:** For 500 generated themes (valid; unknown colour name; repeated name; stroke 161; metric 0; glyph of the wrong size; cell value 7; a metric that breaks a hit rectangle) the install returns `err:extension.invalid_theme` for exactly the invalid ones, and valid ones with a text colour below 4.5:1 on a placement surface install with `LowContrast` in `warnings`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl.theme_contribution_case,
        holds(extension.theme_install_result(T) == (pxl.theme_valid(T) -> Ok() ; Err("extension.invalid_theme")))
        & (holds(pxl.theme_valid(T) and ds.has_low_contrast(theme.resolve(T)))
           => holds(array.any(extension.theme_warnings(T), Same(LowContrast()))))).
evidence := sampled(gen.ThemeContribution, 500).
```

### REQ-PXL-1026 — Theme resolution and selection

- **Statement:** `theme.resolve` returns the base theme's tokens with each override applied (colours premultiplied, derived colours recomputed), is a pure function, and `theme.custom` selects the active theme; with the selection removed or disabled the base theme named by `general.theme_mode` is active; the four built-in tokens values are unchanged by the existence of custom themes.
- **Priority:** must

#### AC-PXL-1026.1 — Resolution

- **Criterion:** For 300 generated valid themes, `theme.resolve(T, d)` equals the base tokens at density `d` with exactly the named fields replaced, the derived colours equal the rules of `color.md` §2.2 applied to the resolved colours, a theme with no overrides resolves to the base tokens bit for bit, and the four built-in `ThemeTokens` values are equal before and after the install. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl.theme_contribution_case,
        holds(pxl.theme_valid(T))
        => holds(theme.resolve(T, Compact()) == pxl.apply_theme_overrides(ds.base_tokens(base(T), Compact()), T)
                 and ds.derived_colours_hold(theme.resolve(T, Compact()))
                 and (holds(pxl.theme_has_no_overrides(T)) => holds(theme.resolve(T, Compact()) == ds.base_tokens(base(T), Compact()))))).
evidence := sampled(gen.ThemeContribution, 300).
```

### REQ-PXL-1027 — Language contribution: schema and validation

- **Statement:** A language contribution has a tag, a display name, a plural rule and a map from string keys to templates; it is valid exactly when the tag matches, no key repeats, every template is within 1024 bytes, each template's placeholder names and plural categories equal the English template's for the same key and the rule, and keys unknown to this version install with the warning `UnknownKey`.
- **Priority:** must

#### AC-PXL-1027.1 — Validity

- **Criterion:** For 500 generated language packs (valid; bad tag; repeated key; a template missing a `{name}`; an extra `{name}`; a plural placeholder with a category the rule lacks; a 1025-byte template; an unknown key) the install returns `err:extension.invalid_language` with `details.key` for exactly the invalid ones, and the unknown-key pack installs with `UnknownKey` listing each unknown key. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, pxl.language_contribution_case,
        holds(extension.language_install_result(L) == (pxl.language_valid(L) -> Ok() ; Err("extension.invalid_language")))
        & holds(extension.unknown_key_warnings(L) == pxl.unknown_keys(L))).
evidence := sampled(gen.LanguageContribution, 500).
```

### REQ-PXL-1028 — Language selection, fallback and plural rules

- **Statement:** `general.language` accepts `en` and the id of every enabled language; the text of a control or text-table row is the selected language's template for its key with the bindings substituted, or the English text when the key is missing; the plural category of a count follows the rule of §4.3; a selection that names a removed or disabled language falls back to `en`.
- **Priority:** must

#### AC-PXL-1028.1 — Text and plurals

- **Criterion:** For 500 generated languages, keys and bindings, the text equals the substituted template when the key exists and the English text otherwise, and for each rule of §4.3 and each count 0 to 200 the plural category equals the table's category (3 rules, 201 counts, exhaustive). Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, plural_rule, all(N, pxl.count_0_200,
        holds(lang.plural_category(R, N) == lang.expected_plural_category(R, N))))
    & all(Q, pxl.language_text_case,
        holds(lang.text(language(Q), key(Q), bindings(Q)) == lang.expected_text(Q))).
evidence := [exhaustive, sampled(gen.LanguageTextCase, 500)].
```

### REQ-PXL-1029 — Palette contribution

- **Statement:** A palette contribution is a palette file in a format RAS reads, valid when the parser accepts it within `limit.palette_max_entries`; each enabled palette is offered in the palette panel's library menu and in `Palette{ fromResource = "<id>" }` of scripts, and applying it runs `cmd:palette.import` with the stored bytes and format, so the result is identical to importing the same file.
- **Priority:** must

#### AC-PXL-1029.1 — Same as importing the file

- **Criterion:** For 200 generated palette files in each of the five formats, installing them as contributions and applying each equals `cmd:palette.import` of the same bytes by `PartialEq` on the document, and an unparsable file or one above `limit.palette_max_entries` is refused at install with `err:extension.invalid_palette`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl.palette_contribution_case,
        holds(pxl.palette_valid(P))
        => holds(pxl.document_of(extension.apply_palette_after(P), document(P)) == pxl.document_of(cmd.after(state(P), palette.import_command(P)), document(P))))
    & all(P, pxl.palette_contribution_case,
        holds(\+ pxl.palette_valid(P))
        => holds(extension.palette_install_result(P) == Err("extension.invalid_palette"))).
evidence := [sampled(gen.PaletteContribution, 200), sampled(gen.PaletteContribution, 200)].
```

### REQ-PXL-1030 — Dithering matrix contribution and its use

- **Statement:** A matrix contribution of 1 to 16 columns and rows is valid when it holds exactly `cols * rows` thresholds; enabled matrices are offered wherever ordered dithering is chosen (Color Mode conversion, `DitherMode::OrderedMatrix`) and as `--dithering-matrix publisher/name#id` of the CLI; the dithering uses the rank matrix, so a matrix equal to a Bayer matrix gives the Bayer result.
- **Priority:** must

#### AC-PXL-1030.1 — Rank matrix and Bayer equality

- **Criterion:** For 300 generated matrices, `dither.rank` holds each of `0..N-1` exactly once and orders ties by row-major position; for each of the Bayer sizes 2, 4 and 8 the matrix `M_n` installed as a contribution gives ordered dithering results equal to `Ordered { matrix: B<n> }` on 100 generated images each, zero differing pixels; an invalid matrix is refused with `err:extension.invalid_matrix`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, pxl.matrix_contribution_case,
        holds(pxl.matrix_valid(M))
        => holds(dither.is_permutation(dither.rank(M)) and dither.rank_ties_row_major(M)))
    & all(B, pxl.bayer_equality_case,
        holds(image.dither_ordered_matrix(image(B), matrix_of(B), strength(B)) == image.dither_ordered_bayer(image(B), size(B), strength(B)))).
evidence := [sampled(gen.MatrixContribution, 300), sampled(gen.BayerEqualityCase, 300)].
```

### REQ-PXL-1031 — Key set contribution

- **Statement:** A key set contribution is a `Keymap` valid when every key is supported, no chord is reserved and no (context, chord) pair repeats; the selected key set is a layer of the effective keymap between the default table and the user's records (fold order of §5.2); unknown commands install with the warning `UnknownCommand`; selecting a key set changes no stored user record.
- **Priority:** must

#### AC-PXL-1031.1 — Fold order

- **Criterion:** For 300 generated default tables, key sets and user records, the effective keymap equals the fold in the order default, key set binds, key set unbinds, user binds, user unbinds; a user bind on a chord of the key set wins; an unbind in the user records removes a key set entry; the stored user records are equal before and after selecting a key set. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl.keymap_layer_case,
        holds(keymap.effective(K) == keymap.expected_fold(K))
        & holds(keymap.user_records(keymap.after_select(K)) == keymap.user_records(K))).
evidence := sampled(gen.KeymapLayerCase, 300).
```

### REQ-PXL-1032 — File-format registration record

- **Statement:** A file-format registration (from a manifest or from `plugin:newFileFormat`) has an id, a name, 1 to 8 lower-case extensions of 1 to 8 characters, a binary flag and supports flags consistent with its handlers; it is refused when an extension equals a built-in format's extension or another enabled extension's, with `err:extension.invalid_format` at install and `err:extension.format_extension_taken` at registration, and it is removed with its extension.
- **Priority:** must

#### AC-PXL-1032.1 — Registration rules

- **Criterion:** For 300 generated registrations (valid; a built-in extension such as `png`; an extension registered by another extension; upper-case; nine extensions; `supports.save` with no save handler), exactly the valid ones register; the built-in set is never shadowed; disabling the extension unregisters its formats; a runtime registration that conflicts returns `err:extension.format_extension_taken` and an install that conflicts `err:extension.invalid_format`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl.format_registration_case,
        holds(extension.format_register_result(R) == (pxl.registration_valid(R) -> Ok() ; Err(pxl.registration_error_code(R))))
        & holds(extension.registered_extensions_avoid_builtin(extension.after(R)))).
evidence := sampled(gen.FormatRegistration, 300).
```

### REQ-PXL-1033 — File-format dispatch and the handler contract

- **Statement:** A file name whose extension is not built in and is registered by an enabled extension is opened and saved through that extension's handlers under the contract of §7 (bytes in, one new document with an empty history out; read-only sprite in, bytes out; no other file access; atomic write); a handler error creates no document, writes no file and returns `err:extension.format_handler_failed`; the built-in formats and their detection are unchanged.
- **Priority:** must

#### AC-PXL-1033.1 — Open and save through a handler

- **Criterion:** With a fixture extension that registers the format `fix` with a load handler that builds a 4 by 4 two-frame sprite and a save handler that returns the sprite's size as text, opening `a.fix` creates one document of that sprite with an empty history, saving it writes exactly the returned bytes atomically, a handler that raises creates no document and returns `err:extension.format_handler_failed` with `details.stage`, and opening every built-in format's file gives the same result as without the extension. 20 of 20 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("extension-format-fix", 1), engine_available(), builtin_format_files(all)].
do := [cmd("cmd:sprite.import"), cmd("cmd:sprite.export_file"), cmd("cmd:sprite.import")].
expect := [documents_created == 1, history_length == 0, written_bytes_equal_handler_output == true, failing_handler_error == "extension.format_handler_failed", failing_handler_documents_created == 0, builtin_results_unchanged == true].
```

### REQ-PXL-1034 — Extension properties namespaces

- **Statement:** The properties of a sprite, layer, cel, tag, slice, tileset or tile hold a user namespace and one namespace per extension id; a script of extension `E` may read every namespace and write namespace `E` and the user namespace, a loose script (not part of an extension) may write every namespace, and properties are kept in the document when the extension is removed.
- **Priority:** must

#### AC-PXL-1034.1 — Namespaces

- **Criterion:** For 300 generated property writes by scripts of extensions and loose scripts, a write to a namespace the writer may not write is refused with `err:script.permission_denied` and `details.capability == "properties:<namespace>"`, an allowed write is stored in its namespace only, reads return any namespace, and uninstalling the extension leaves its namespace and values in the document. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, pxl.property_write_case,
        holds(extension.property_write_result(W) == (pxl.property_write_allowed(W) -> Ok() ; Err("script.permission_denied")))
        & holds(extension.other_namespaces(extension.after(W), namespace(W)) == extension.other_namespaces(extension.before(W), namespace(W)))
        & holds(extension.namespace_values(extension.after_uninstall(W), namespace(W)) == extension.namespace_values(extension.after(W), namespace(W)))).
evidence := sampled(gen.PropertyWrite, 300).
```

### REQ-PXL-1035 — Extension preferences storage

- **Statement:** `plugin.preferences` of an extension is a table of script values stored per extension id in the user store, restored when the extension loads, saved when the application quits and on every change, limited to `limit.extension_content_bytes_max` bytes; it is deleted by `cmd:extension.uninstall` and kept by disabling; one extension cannot read another's.
- **Priority:** must

#### AC-PXL-1035.1 — Persistence

- **Criterion:** For 100 generated preference tables of nested maps, arrays, strings, numbers and booleans, saving and restoring returns an equal table; a table over the limit makes the write fail with `err:extension.limit_exceeded`; disabling keeps the stored table; uninstalling deletes it; another extension's table is not readable. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(100, plugin_preferences_table)].
forward := [save_preferences(), restart_application()].
backward := [restore_preferences()].
expect := [restored_equals_saved == true, over_limit_error == "extension.limit_exceeded", disable_keeps_table == true, uninstall_deletes_table == true, other_extension_cannot_read == true].
```

### REQ-PXL-1036 — Limits

- **Statement:** At most `limit.extension_count_max` extensions are installed, a package is at most `limit.extension_package_bytes_max` bytes, a data contribution at most `limit.extension_content_bytes_max` bytes, and an extension has at most `limit.extension_contributions_max` contributions of each kind; a violation is refused with the code of §3.3 before any content is parsed in full.
- **Priority:** must

#### AC-PXL-1036.1 — Boundaries

- **Criterion:** At each limit, the value equal to the limit installs and the value one above is refused (`err:extension.limit_exceeded`, or `err:extension.package_too_large` for the package size), checked for the four limits. 8 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, pxl.extension_limit_case,
        holds(extension.install_result(at_limit(L)) == extension.expected_at_limit(L)
              and extension.install_result(above_limit(L)) == Err(extension.limit_error_code(L)))).
evidence := exhaustive.
```

### REQ-PXL-1037 — Removing content that is in use

- **Statement:** Disabling or uninstalling an extension resets each preference that named its content (`theme.custom`, `general.language`, `keymap.key_set`) to its default and lists it in `selection_reset`; documents, palettes already imported, and extension properties are unchanged; sessions that registered commands, menu groups, file formats and handlers lose them, and the files an open document came from stay open.
- **Priority:** must

#### AC-PXL-1037.1 — Fallbacks

- **Criterion:** For 200 generated states with a selected theme, language and key set from one extension, disabling and uninstalling that extension each set the three preferences to none, `en`, none, name them in `selection_reset`, and leave every document equal by `PartialEq`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_extension_state_case,
        holds(extension.selection_after_removal(K) == extension.default_selection())
        & holds(array.all(extension.selected_kinds(K), N => array.any(extension.selection_reset(K), Same(N))))
        & holds(pxl.documents_hash(extension.after(K)) == pxl.documents_hash(extension.before(K)))).
evidence := sampled(gen.ExtensionRemovalCase, 200).
```

### REQ-PXL-1038 — Package decoding, versions and updates

- **Statement:** The package decoder of §3.4 (the pixel editor's ZIP with `package.json`) turns the staged bytes into the logical manifest of §3.2 or fails with `err:extension.package_invalid`; the decoder never reads or writes outside its own result (no member path escapes, no link is followed), bounds expansion by `limit.extension_package_bytes_max` and `limit.extension_content_bytes_max`, and records the SHA-256 of the bytes and the picked path; the installed form is the `.eidx` file of §3.4, and an install is from a local file only with no signature; installing an id that is installed requires `replace = true` and a strictly higher version, otherwise `err:extension.already_installed` or `err:extension.version_not_newer`.
- **Priority:** must

#### AC-PXL-1038.1 — Versions and hostile packages

- **Criterion:** For 300 generated installs of an installed id (lower, equal, higher version; `replace` true and false) the result is `err:extension.already_installed` when `replace` is false, `err:extension.version_not_newer` when the version is not higher, and a replacement otherwise; and for 200 generated hostile packages (member path with `..`, an absolute path, a symbolic-link member, a duplicate member name, a decompression bomb above the limits) the decoder returns `err:extension.package_invalid` or `err:extension.package_too_large` with no write outside the store. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, pxl.extension_version_case,
        holds(extension.install_result(V) == pxl.expected_version_result(V)))
    & all(H, pxl.hostile_package,
        holds(extension.decode_result(H) == Err(pxl.expected_hostile_code(H)) and pxl.writes_outside_store(extension.after(H)) == 0)).
evidence := [sampled(gen.ExtensionVersionCase, 300), sampled(gen.HostilePackage, 200)].
```

#### AC-PXL-1038.2 — The stored form

- **Criterion:** For 300 generated installed extensions (each kind, script text, members, grants, warnings), writing the `.eidx` file and reading it returns an equal `StoredExtension` and re-encoding returns identical bytes; the file starts with `EIDX` and the version byte 1 and ends with the BLAKE3 hash of the preceding bytes; and each of 500 mutated files (another magic, version 2, a flipped byte, a truncated file, a trailing byte, a variant index above the last of `ScriptCapability`) is not loaded and is listed in `ExtensionListing.unreadable`. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(300, installed_extension(all_kinds)), generated(500, mutated_eidx_file)].
forward := [encode_stored_extension(), write_atomically()].
backward := [read_store_file(), decode_stored_extension()].
expect := [restored_equals_original == true, reencoded_bytes_identical == true, header_and_hash_correct == true, mutated_files_unreadable == true].
```

### REQ-PXL-1039 — Every pixel editor extension kind is covered

- **Statement:** Every kind on the pixel editor Extensions page (Keys, Palettes, Languages, Themes, Dithering Matrices, Plugins with Scripts) and the custom file formats of the Plugin page has a contribution schema, an install path, an activation path and acceptance criteria in this specification.
- **Priority:** must

#### AC-PXL-1039.1 — Coverage inspection

- **Criterion:** An inspection of https://www.pixel-editor.org/docs/extensions/ and its subpages and of the Plugin page lists the extension kinds and the Plugin members, and finds for each a type of §3.2 to §7 and a requirement of this file or of `scripting.md`. Zero kinds without a requirement.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["Reviewer lists the kinds of https://www.pixel-editor.org/docs/extensions/ and the members of https://github.com/pixel-editor/api/blob/main/api/plugin.md", "Reviewer finds the contribution type and the requirement for each kind"].
expect := [kinds_without_requirement == 0].
```

## 9. Tests

### TEST-PXL-1020 — Verification of the manifest
- **Verifies:** AC-PXL-1020.1
- **Method:** property test of manifests that break one bound each.

### TEST-PXL-1021 — Verification of install
- **Verifies:** AC-PXL-1021.1, AC-PXL-1021.2
- **Method:** property test of all-or-nothing installs, and an integration test of the consent and of code that runs on both hosts.

### TEST-PXL-1022 — Verification of enable, disable and uninstall
- **Verifies:** AC-PXL-1022.1
- **Method:** property test of the state transitions.

### TEST-PXL-1023 — Verification of the Extensions group
- **Verifies:** AC-PXL-1023.1
- **Method:** UI interaction test on both hosts.

### TEST-PXL-1024 — Verification of data-only content
- **Verifies:** AC-PXL-1024.1
- **Method:** static check of the types and a run with an instrumented engine stub.

### TEST-PXL-1025 — Verification of themes
- **Verifies:** AC-PXL-1025.1
- **Method:** property test of theme validity and contrast warnings.

### TEST-PXL-1026 — Verification of theme resolution
- **Verifies:** AC-PXL-1026.1
- **Method:** property test against the token tables.

### TEST-PXL-1027 — Verification of language packs
- **Verifies:** AC-PXL-1027.1
- **Method:** property test of generated packs.

### TEST-PXL-1028 — Verification of language selection
- **Verifies:** AC-PXL-1028.1
- **Method:** exhaustive test of the plural rules and a property test of text look-up.

### TEST-PXL-1029 — Verification of palettes
- **Verifies:** AC-PXL-1029.1
- **Method:** property test against `cmd:palette.import`.

### TEST-PXL-1030 — Verification of dithering matrices
- **Verifies:** AC-PXL-1030.1
- **Method:** property tests of the rank matrix and of Bayer equality.

### TEST-PXL-1031 — Verification of key sets
- **Verifies:** AC-PXL-1031.1
- **Method:** property test of the keymap fold.

### TEST-PXL-1032 — Verification of format registration
- **Verifies:** AC-PXL-1032.1
- **Method:** property test of registrations against the built-in extension set.

### TEST-PXL-1033 — Verification of format handlers
- **Verifies:** AC-PXL-1033.1
- **Method:** integration test with a fixture extension.

### TEST-PXL-1034 — Verification of properties namespaces
- **Verifies:** AC-PXL-1034.1
- **Method:** property test of writes by extension and loose scripts.

### TEST-PXL-1035 — Verification of extension preferences
- **Verifies:** AC-PXL-1035.1
- **Method:** round-trip test across restarts.

### TEST-PXL-1036 — Verification of limits
- **Verifies:** AC-PXL-1036.1
- **Method:** unit test at and above each limit.

### TEST-PXL-1037 — Verification of removal
- **Verifies:** AC-PXL-1037.1
- **Method:** property test of preference fallbacks and document equality.

### TEST-PXL-1038 — Verification of package decoding and versions
- **Verifies:** AC-PXL-1038.1, AC-PXL-1038.2
- **Method:** property tests of version rules and hostile packages, and a round-trip test of the stored form with mutated files.

### TEST-PXL-1039 — Verification of coverage
- **Verifies:** AC-PXL-1039.1
- **Method:** inspection against the pixel editor pages.

## 10. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:extension.package_missing` | The staged package blob is absent. | `cmd:extension.install` |
| `err:extension.package_too_large` | The package is over `limit.extension_package_bytes_max`. | `cmd:extension.install` |
| `err:extension.package_invalid` | The decoder refused the bytes. `details.reason` | `cmd:extension.install` |
| `err:extension.manifest_invalid` | The manifest breaks a bound or names an unknown kind. `details.field` | `cmd:extension.install` |
| `err:extension.invalid_theme` | A theme contribution is invalid. `details.content`, `details.field` | `cmd:extension.install` |
| `err:extension.invalid_language` | A language contribution is invalid. `details.content`, `details.key` | `cmd:extension.install` |
| `err:extension.invalid_palette` | A palette contribution is invalid. `details.content` | `cmd:extension.install` |
| `err:extension.invalid_matrix` | A matrix contribution is invalid. `details.content` | `cmd:extension.install` |
| `err:extension.invalid_key_set` | A key set contribution is invalid. `details.content` | `cmd:extension.install` |
| `err:extension.invalid_format` | A file-format registration is invalid. `details.content` | `cmd:extension.install` |
| `err:extension.already_installed` | The id is installed and `replace` is false. | `cmd:extension.install` |
| `err:extension.version_not_newer` | The id is installed and the version is not higher. | `cmd:extension.install` |
| `err:extension.limit_exceeded` | More than `limit.extension_count_max` extensions, more than `limit.extension_contributions_max` contributions of a kind, or a stored table over the limit. | `cmd:extension.install`, the preferences store |
| `err:extension.not_found` | No extension with that id is installed. | `cmd:extension.set_enabled`, `cmd:extension.uninstall`, `qry:extension.get` |
| `err:extension.consent_required` | A capability of the manifest is not in the consent of the install. `details.capabilities` lists the manifest's capabilities | `cmd:extension.install` |
| `err:extension.format_extension_taken` | A runtime format registration names a built-in or already registered extension. | `plugin:newFileFormat` |
| `err:extension.format_handler_failed` | A load or save handler raised an error. `details.stage`, `details.message` | `cmd:sprite.import`, `cmd:sprite.export_file` |

## 11. Changes to other tables

| Owner file | Change |
|---|---|
| `architecture/contracts.md` §9.1 | the PXL row gains `script` and `extension` |
| `classic/part-d-session.md` §2.1 and REQ-PXL-724 | the Extensions group has operations (ADR-1244) |
| `classic/part-d-preferences.md` | rows `theme.custom`, `general.language` (extended), `keymap.key_set` (§6) and `scripts.grants` (`scripting.md` §1.2) |
| `shortcuts/index.md` §2.3 | the key-set layer of §5.2 |
| `raster/dithering.md` §6 | `DitherMode::OrderedMatrix` (§5.1) |
| `formats/types.md`, `formats/pxl-chunks.md` | `FormatRef` in place of `FormatId` where a file is opened, probed or exported (§7) |
| `frontend/application-shell/menus-predicates.md` | the localisation sentence (ADR-1243) |
| `frontend/design-system/tokens.md` | `theme.resolve` reads `ThemeTokens` and the overrides of §4.1 |
