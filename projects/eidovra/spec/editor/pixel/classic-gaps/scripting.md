# Parity gaps: scripting (pixel editor Lua scripting API, Scripts menu, CLI script flags)

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-1000 to REQ-PXL-1019 and TEST-PXL-1000 to TEST-PXL-1019. Decisions: ADR-1237, ADR-1238, ADR-1244. Closes audit rows M18, F23 and F27 of `docs/pixel-editor-coverage.md`; the extension rows are in `extensions.md`.
Commands are in the new namespace `script` (owner PXL, `architecture/contracts.md` §9.1) and in `cel` (§3.4). The owner decisions of 2026-12-12 on the engine, the permissions, what scripts may touch, the public names and the exposure by actor are the rules of §1.

Sources, fetched 2026-12-12. The pixel editor API index (https://www.pixel-editor.org/api/) lists the global `app` namespace (`app.clipboard`, `app.command`, `app.fs`, `app.os`, `app.pixelColor`, `app.theme`, `json`), 18 constant sets and the classes Brush, Cel, Color,
ColorSpace, Dialog, Editor, Events, Frame, GraphicsContext, Grid, Image, ImageSpec, KeyEvent, Layer, MouseEvent, Palette, Plugin, Point, Properties, Range, Rectangle, Selection, Site, Size, Slice, Sprite, Tag, Tile, Tileset, Timer, Tool, TouchEvent, Version, Uuid, WebSocket and Window.
The member lists of §5 were read from the API repository pages (app, sprite, layer, cel, image, dialog, plugin, timer, events, websocket, palette, selection, tileset, color, range, site, editor, tag, slice, frame, properties, graphicscontext, brush, app_command, app_fs, app_os, app_clipboard, app_theme, app_preferences, json).
The Scripting page (https://www.pixel-editor.org/docs/scripting/) says only that scripts live in a user scripts folder, opened by File > Scripts > Open Scripts Folder, and that scripting arrived in 1.2.10-beta2. The CLI page (https://www.pixel-editor.org/docs/cli/) describes `--script <filename>` ("runs the given script"), `--script-param name=value`
(filled into the `app.params` table) and `--shell` (a REPL for the scripting API); it documents no exit codes and no error output. The release notes (https://www.pixel-editor.org/release-notes/) record: 1.3.7 asks permission for `io.popen`, `lines`, `input` and `output`, and fixed errors inside `app.transaction()`;
1.3.16 stops property changes outside a transaction from creating undo steps; 1.3.17 fixed a script inheriting another script's access. The pages do not state how a script run is grouped for undo, what `app.apiVersion` is, how errors are shown, or what the Scripts menu contains beyond Open Scripts Folder;
those points are Eidovra decisions here (ADR-1238). Everything that executes code, the permission model and the public names are decided in §1 (ADR-1237).

## 1. Decisions of the owner (2026-12-12)

The owner decided the points below as recommended (ADR-1237, ADR-1238, ADR-1244). Each is a rule of this file; the sections that use it cite it as §1.1 to §1.6.

| Decision | Rule | Used by |
|---|---|---|
| §1.1 The engine | Lua 5.4 compiled to one WebAssembly module, hosted by a wasm runtime, host functions as imports | §2 to §5, §7, REQ-PXL-1001, REQ-PXL-1013, REQ-PXL-1016, REQ-PXL-1017, REQ-PXL-1019 |
| §1.2 Permissions | Grants declared in the extension manifest and stored at install; loose scripts prompt on first use per capability class and are remembered; headless runs deny everything not granted on the command line | REQ-PXL-1003, REQ-PXL-1014, REQ-PXL-1035 |
| §1.3 What scripts may touch | The closed list of §1.3 | §5.3, §5.10, REQ-PXL-1007, REQ-PXL-1014, REQ-PXL-1019 |
| §1.4 The public names | pixel editor names exactly, deprecated aliases omitted, `app.apiVersion` = 41 | §5, REQ-PXL-1017 |
| §1.5 Exposure by actor | CLI and SDK actors may run scripts; agent sessions only by explicit user grant; the two folder-reveal commands are host-only | the Surfaces lines, `mcp/tool-generation.md` §8 |

### 1.1 The engine: Lua 5.4 in WebAssembly

1. **Artifact.** The interpreter is the reference Lua 5.4 source, compiled to one WebAssembly module, the **Lua module** (`eidovra-lua.wasm`), by the build. The module's bytes and their SHA-256 are recorded in the build manifest; start-up compares the digest and a mismatch is an application fault (`err:app.internal`), never a script error. Native and browser hosts run the same bytes.
2. **Hosting.** The native host runs the module in the pinned wasm runtime `wasmi` (`platforms/technology-baseline.md` §2.2, `architecture/crate-graph.md` §4); the browser host runs it through the browser's own `WebAssembly` API (`js-sys`). Each activation uses a fresh instance of the module unless the session keeps globals (REQ-PXL-1016, `@` rows of Run Command), in which case the instance lives with the session.
3. **Imports.** The module imports exactly two functions, both of the module name `eidovra`: `host_call(request_ptr: i32, request_len: i32) -> i64` and `tick(consumed: i64)`. `host_call` takes a request of the canonical encoding of ADR-0006 (`HostCall`, one variant per binding row of §5, in the order of the rows) and returns a pointer and a length packed as `(ptr << 32) | len` of the reply (`HostReply`: a value, or an `err:` code with its details); the module releases the reply with its exported `free`. The module has no file, network, clock, process, environment or random-number import: every such call is a `HostCall` and passes through the checks of REQ-PXL-1003. The import list is recorded in the build manifest and checked on each build.
4. **Standard libraries.** `base`, `coroutine`, `table`, `string`, `utf8` and `math` are those of Lua 5.4. `io` and `os` are shims over `host_call` and offer only the calls of §5.10 (`io.popen`, `os.execute`, `os.exit` and `os.setlocale` are `nil`; `os.getenv` returns `nil` for every name). `require`, `dofile` and `loadfile` read only scripts of the scripts folder and of the running extension's folder, through `host_call`. `package.loadlib` and the `debug` library are not present, except that `debug.traceback` is.
5. **Limits are the module's.** Memory: the module declares a maximum of `limit.script_memory_bytes_max / 65536` pages (8192) and a growth beyond it is a trap reported as `err:script.limit_exceeded` with `details.limit == "memory"`. Time and abort: the build inserts a fuel counter into the module (a global that every loop back-edge and function entry decrements), and when it reaches zero the module calls `tick(consumed)`, which refills it with 1048576 units; the host checks the abort request (`cmd:script.abort`, `Escape`, SIGINT) and the clock against `limit.script_run_ms_max` at each `tick`, and a call of `host_call` does the same. The counter is part of the artifact, so both hosts meter alike and no fuel feature of the runtime is needed.
6. **Availability.** Every build of the application contains the Lua module and both hosts can run it, so there is no build without a script engine: the "engine unavailable" and "code unavailable" errors of the earlier draft do not exist, and no row of any table is conditional on an engine.

### 1.2 The permission model

A script's authority is the floor of REQ-PXL-1003 (never more than the actor that started it) and the capabilities below, which are an additional gate on the calls of §5.10.

```rust
pub enum ScriptCapability {
    Files,                       // text `files`: app.fs and io on a path outside the allowed set of §1.3
    Network { host: HostName },  // text `network:<host>`: a WebSocket to that host name, any port, ws or wss
    Clipboard,                   // text `clipboard`: app.clipboard
}
pub struct HostName(pub SmolStr);       // 1 to 253 bytes of lower-case ASCII letters, digits, `-` and `.`
pub struct ScriptGrantRecord { pub script: ScriptPath, pub digest: [u8; 32], pub capability: ScriptCapability }
```

The text form of a capability is the `details.capability` of `err:script.permission_denied` and the form used in manifests and on the command line.

1. **Extensions (declared, granted at install).** The manifest of an extension has the field `capabilities` (§3.2 of `extensions.md`, at most 16 entries). `cmd:extension.install` takes the user's consent as the list of capabilities in its payload; it is refused with `err:extension.consent_required` (`details.capabilities`) unless every capability of the manifest is in the consent. The consented capabilities of the manifest are stored with the extension (`extensions.md` §3.1) and are the grants of every script and handler of that extension while it is enabled; an update replaces them by the consent of the update.
2. **Loose scripts (prompt on first use, remembered, revocable).** A script of the scripts folder, a picked file or a `Text` source holds no capability at the start of a run. The first call that needs a capability class (`files`, `network:<host>`, `clipboard`) raises the modal `ui:dialog.script_permission` (the script's name, the capability, the buttons Allow and Deny) and the activation waits. Allow stores a `ScriptGrantRecord` whose `script` is the script's path and `digest` the SHA-256 of its text, so a changed script asks again and one script never inherits another's grant (the case fixed in pixel editor 1.3.17); Deny refuses the call and is remembered for the rest of the run only. The records are the user preference `scripts.grants` (a list of `ScriptGrantRecord`, at most 1024, no default); the Scripts group of Preferences lists them with a Revoke button, which is `cmd:prefs.set` of the list without the record. `Text` sources have no path and no remembered grant: they ask on every run.
3. **Headless runs (command line only).** A run with no interface never prompts and ignores stored and remembered grants: every capability is denied unless the command line names it with `--script-grant <capability>` (repeatable, text form above, §7). A denied call raises `err:script.permission_denied`.
4. **The order of checks** is REQ-PXL-1003: the capability, then `authorize`, then the command's decision table. A refusal changes no state.

### 1.3 What a script may touch (the closed list)

| Surface | Rule |
|---|---|
| Files | With no grant: the scripts folder (read and write), the folder of the running extension (read only) and a file the user picked in a dialog during the run (read and write that file only); `app.fs` and `io` act only on these. Any other path needs the capability `files`; in the browser host a `files` grant still reaches only paths the user picked, because the browser has no ambient path. `os.rename`, `os.remove` and `os.tmpname` follow the same rule; `os.tmpname` names a file of the run's temporary folder |
| Network | `WebSocket` only, to a host name granted as `network:<host>`; no other network call exists. None in headless runs unless granted on the command line |
| Processes | None. `io.popen` and `os.execute` are not offered (§1.1 item 4) and no capability can grant them |
| Other documents | Any open document of the project (`app.sprites`); a script cannot open a document that is not already open except through `app.open` under the file rule |
| Command registry | Every command that the actor may issue, except the namespaces `permission` and `agent` and host-only commands; the actor's own grants still apply (REQ-PXL-1003) |
| Resources | The limits of the table of §3.3 and REQ-PXL-1019 (run time, memory, commands per document, output lines, source size); their numbers stand |

### 1.4 The public names and the API version

1. The names are the pixel editor's, exactly: `sprite:newLayer()`, `app.command.NewLayer`, the members of every table of §5. The deprecated aliases `app.activeSprite`, `app.activeLayer`, `app.activeFrame`, `app.activeCel`, `app.activeImage`, `app.activeTag`, `app.activeTool` and `app.activeBrush` are not provided (they are `nil`).
2. `app.apiVersion` is **41**, the API level of pixel editor 1.3.18.2 (release notes of 2026-08-11, "Update API version to 41"; the API repository's change page lists up to 39 at the time of reading, so the release notes are the source of the number). The value is a constant of the build; it changes only by an ADR, and only by adding members.
3. Stability promise: a name of §5 present in version 1 is never removed or changed in meaning, and the numeric values of the constants of §5.2 are those of pixel editor at that API level.

### 1.5 Exposure by actor

`cmd:script.run`, `cmd:script.abort`, `cmd:script.rescan`, `qry:script.list`, `qry:script.status` and every command and query of `extension` are ordinary commands of the namespaces `script` and `extension`: the `cli` and `sdk` actors hold the Human base rights and may issue them; an agent session holds neither `write.script` nor `write.extension` unless a user grants it (`security/capabilities.md`), and the tool list is filtered by grants (`mcp/tool-generation.md` §3). `cmd:script.open_folder` and `cmd:extension.open_folder` are host-only (`mcp/tool-generation.md` §8). A script started by an agent session holds at most that agent's authority (REQ-PXL-1003), so it cannot start another script without `write.script` either.

### 1.6 Fonts

A script cannot load a font; theme fonts are decided in `extensions.md` (themes choose among the four bundled fonts).

## 2. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1000 | The script API is a thin binding over the command registry |
| Requirement | REQ-PXL-1001 | `cmd:script.run`: one activation, one history entry per changed document |
| Requirement | REQ-PXL-1002 | Failed activations change no document; script error codes |
| Requirement | REQ-PXL-1003 | Authority of a script and the order of checks |
| Requirement | REQ-PXL-1004 | Scripts menu, scripts folder, rescan and open folder |
| Requirement | REQ-PXL-1005 | Script parameters (`app.params`) |
| Requirement | REQ-PXL-1006 | The `app` object: properties and functions |
| Requirement | REQ-PXL-1007 | `app.command`: the table of pixel editor command names |
| Requirement | REQ-PXL-1008 | Document objects: Sprite, Layer, Cel, Frame, Tag, Slice, Tileset, Palette, Selection, Properties |
| Requirement | REQ-PXL-1009 | Image, Color and value objects; `cmd:cel.write_image` |
| Requirement | REQ-PXL-1010 | Dialog |
| Requirement | REQ-PXL-1011 | Timer |
| Requirement | REQ-PXL-1012 | Events |
| Requirement | REQ-PXL-1013 | Plugin: commands, menu groups, preferences and lifecycle |
| Requirement | REQ-PXL-1014 | Libraries that reach outside the document: app.fs, app.os, io, os, WebSocket, clipboard, json |
| Requirement | REQ-PXL-1015 | CLI `--script` and `--script-param` and their exit codes |
| Requirement | REQ-PXL-1016 | CLI `--shell` |
| Requirement | REQ-PXL-1017 | Engine availability, API version and the conformance corpus |
| Requirement | REQ-PXL-1018 | Runs with no user interface |
| Requirement | REQ-PXL-1019 | Abort and resource limits |
| Command | cmd:script.run | Run a script (one activation) |
| Command | cmd:script.abort | Abort a running script |
| Command | cmd:script.rescan | Reread the scripts folder |
| Command | cmd:script.open_folder | Reveal the scripts folder |
| Command | cmd:cel.write_image | Write an image into a cel |
| Query | qry:script.list | List the scripts of the scripts folder |
| Query | qry:script.status | The running activation, if any |

## 3. Model and commands

### 3.1 The host session and the activation

A **script session** is the host object that holds one script's engine instance, its parameters and its registered callbacks. An **activation** is one entry of script code into the host: the main chunk of a run, one event handler call, one timer tick, one dialog callback,
one plugin command, one `--shell` chunk. The engine is the Lua module of §1.1, behind the session.

An activation works on a **draft**: a copy of the application state at the activation's start. Every API call that changes a document is a command applied by `cmd.apply` to the draft, so later reads in the same activation see earlier writes. At the end of a successful activation the host commits:
for each document the activation changed, in the order of its first command, one `cmd:txn.apply` holding that document's commands in the order issued (ARCH commands.md §4); each is one history entry and one revision (PER rule history-grouping). The commit replays commands that the draft already accepted, so it cannot fail except by a store error (`err:store.*`).
Commands that carry no document (tool, colour, clipboard, viewport, preferences: the session-state commands) are applied to the real state when issued and are not rolled back by a failed activation (ledger R3). A transaction holds at most `limit.script_commands_max` commands per document (the ARCH limit of `cmd:txn.apply`, 4096);
more is `err:script.too_many_commands`. Pixel work therefore goes through `Image` objects and one `cmd:cel.write_image` per cel (§3.4), not through one command per pixel.

An activation may start another through `app.command.RunScript` or a callback; a nested run joins the activation that started it (one draft, one commit). `app.transaction(label, fn)` names the history entry of the activation (the first label wins) and, when `fn` raises, restores the draft to its state at the call and re-raises (ledger R4).

### 3.2 Types

### type:ScriptCommand — Payload enum of the `script` namespace

- **Owner:** PXL

One variant per `cmd:script.*` command, in the order of §3.3 (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ScriptCommand {
    Run { source: ScriptSource, params: ScriptParams, document: Option<Id<Document>> },
    Abort { run: ScriptRunId },
    Rescan {},
    OpenFolder {},
}

pub enum ScriptSource {
    File { path: ScriptPath },                                  // a file of the scripts folder or a picked file (§1.3 lists the paths a run may read)
    Text { name: ScriptName, text: ScriptText },                // `--shell` chunks and scripts sent by the SDK
    Extension { extension: ExtensionId, script: ScriptName },   // a script contributed by an installed extension (extensions.md §3)
}

pub struct ScriptRunId(pub u64);
pub struct ScriptName(pub SmolStr);        // 1 to 128 bytes, no control character
pub struct ScriptPath(pub SmolStr);        // relative to the scripts folder, `/` separated, no `..` segment
pub struct ScriptText(pub String);         // at most limit.script_source_bytes_max bytes of UTF-8
pub struct ScriptParams(pub Vec<(ParamName, ParamValue)>);   // sorted by name; at most 256 entries
pub struct ParamName(pub SmolStr);         // [A-Za-z_][A-Za-z0-9_.-]{0,63}
pub struct ParamValue(pub String);         // 0 to 4096 bytes of UTF-8, any content
```

### type:ScriptOutcome

- **Owner:** PXL

```rust
pub struct ScriptRunReceipt {
    pub run: ScriptRunId,
    pub changed: Vec<ScriptChange>,       // one per changed document, in commit order
    pub output: Vec<ScriptLine>,          // print() lines of the run, in order, at most 10000 lines of 4096 bytes
    pub returned: Option<ParamValue>,     // the text of the chunk's return value, when it returned a string, number or boolean
}
pub struct ScriptChange { pub document: Id<Document>, pub commands: u32, pub revision: RevisionRef }
pub struct ScriptLine(pub String);
```

### type:ScriptListing

- **Owner:** PXL

```rust
pub struct ScriptEntry { pub path: ScriptPath, pub name: ScriptName, pub kind: ScriptEntryKind }
pub enum ScriptEntryKind { Script, Folder }
pub struct ScriptListing { pub entries: Vec<ScriptEntry>, pub rescanned_at: u64 }   // entries sorted by path (byte order); folders before the scripts they hold
```

### 3.3 Commands

**Decision predicates of §3.** `script.source_missing(State, Source)` holds when a `File` path names no file of the scripts folder, a `Text` source is empty,
or an `Extension` source names no enabled script. `script.source_bytes(Source)` is the size in bytes of the text or file. `script.params_invalid(Params)` holds when a name does not match `ParamName`, a name repeats, a value is over 4096 bytes or there are more than 256 entries.
`script.busy(State)` holds when an activation that is not nested in the caller is running. `script.max_document_commands` is the largest number of commands one activation issued for one document; `script.run_ms`, `script.engine_memory` and `script.output_lines` are the measured time, engine memory and printed lines of the activation.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.script_commands_max` | `4096` | commands per document per activation | `REQ-PXL-1001` |
| `limit.script_source_bytes_max` | `4194304` | bytes | `REQ-PXL-1001` |
| `limit.script_run_ms_max` | `600000` | milliseconds of one activation | `REQ-PXL-1019` |
| `limit.script_memory_bytes_max` | `536870912` | bytes of engine memory | `REQ-PXL-1019` |
| `limit.script_output_lines_max` | `10000` | lines | `REQ-PXL-1001` |

### cmd:script.run — Run a script as one activation

- **Satisfies:** REQ-PXL-1001, REQ-PXL-1002, REQ-PXL-1003, REQ-PXL-1005
- **Gating:** REQ-PXL-1001, REQ-PXL-1002, REQ-PXL-1003, REQ-PXL-1005, REQ-PXL-1017, REQ-PXL-1019
- **Effects:** eff:Store
- **Limits:** limit.script_commands_max, limit.script_source_bytes_max, limit.script_run_ms_max, limit.script_memory_bytes_max, limit.script_output_lines_max
- **Payload:** `ScriptRun { source: ScriptSource, params: ScriptParams, document: Option<Id<Document>> }`. `document` is the document that is active for the run (`app.sprite`); `None` keeps the session's active document.
- **Result:** `ScriptRunReceipt` (§3.2).
- **Errors:** err:document.not_found, err:script.not_found, err:script.too_large, err:script.invalid_param, err:script.busy, err:script.syntax_error, err:script.runtime_error, err:script.too_many_commands, err:script.permission_denied, err:script.limit_exceeded, err:script.aborted, err:store.write_failed
- **Undo:** Undoable: each changed document gets one history entry (REQ-PXL-1001); `cmd:history.undo` on that document restores it as before the run. Files written by the script are not undone.
- **Surfaces:** UI: the File > Scripts submenu (§6) and the `ui:menu.file.scripts_run_last` row; MCP: the tool `script_run`, listed only for a session that holds `write.script` (§1.5); CLI: `eidovra-headless script --script <file>` (§7); SDK: the `Command` variant `Script(ScriptCommand::Run { .. })`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `holds(option.is_some(Document)) and (\+ open_document.exists(State, option.get(Document)))` | `err:document.not_found` | `REQ-PXL-1001` |
| 2 | `script.source_missing(State, Source)` | `err:script.not_found` | `REQ-PXL-1001` |
| 3 | `script.source_bytes(Source) > limit.script_source_bytes_max` | `err:script.too_large` | `REQ-PXL-1001` |
| 4 | `script.params_invalid(Params)` | `err:script.invalid_param` | `REQ-PXL-1005` |
| 5 | `script.busy(State)` | `err:script.busy` | `REQ-PXL-1001` |
| 6 | `script.activation_error(State, Source, Params, Document) == SyntaxError()` | `err:script.syntax_error` | `REQ-PXL-1002` |
| 7 | `script.max_document_commands(State, Source, Params, Document) > limit.script_commands_max` | `err:script.too_many_commands` | `REQ-PXL-1001`, `REQ-PXL-1002` |
| 8 | `script.activation_error(State, Source, Params, Document) == PermissionDenied()` | `err:script.permission_denied` | `REQ-PXL-1003` |
| 9 | `script.run_ms(State, Source, Params, Document) > limit.script_run_ms_max or script.engine_memory(State, Source, Params, Document) > limit.script_memory_bytes_max or script.output_lines(State, Source, Params, Document) > limit.script_output_lines_max` | `err:script.limit_exceeded` | `REQ-PXL-1019` |
| 10 | `script.activation_error(State, Source, Params, Document) == Aborted()` | `err:script.aborted` | `REQ-PXL-1019` |
| 11 | `script.activation_error(State, Source, Params, Document) == RuntimeError()` | `err:script.runtime_error` | `REQ-PXL-1002` |
| 12 | `script.commit_failed(State, Source, Params, Document)` | `err:store.write_failed` | `REQ-PXL-1001` |
| 13 | `true` | `ok(script.committed_state(State, Source, Params, Document), script.run_receipt(State, Source, Params, Document), [Store()])` | `REQ-PXL-1001` |

Rows 6 to 11 are the outcomes of the engine run, which is not a pure function of the table's inputs (the Lua module reads the host clock and the file system through `host_call`); `script.activation_error` is the engine's verdict, a function of the source, the parameters and the state, and is named only so the table is total. Row 2 precedes row 6 because the source must exist before it is parsed. The first
five rows are checked before the engine starts.

### cmd:script.abort — Abort a running script

- **Satisfies:** REQ-PXL-1019
- **Gating:** REQ-PXL-1019
- **Effects:** none
- **Limits:** none
- **Payload:** `ScriptAbort { run: ScriptRunId }`
- **Result:** `ScriptAbortReceipt { run: ScriptRunId }`
- **Errors:** err:script.run_not_found
- **Undo:** NoEntry: the run being aborted ends with `err:script.aborted` and changes no document (REQ-PXL-1002).
- **Surfaces:** UI: `Escape` while the script-running overlay is shown (`ui:overlay.script_running`, a status-bar item with an Abort button); CLI: SIGINT during `script` (exit 5, §7); MCP: the tool `script_abort`, listed only for a session that holds `write.script` (§1.5).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ script.run_exists(State, Run))` | `err:script.run_not_found` | `REQ-PXL-1019` |
| 2 | `true` | `ok(script.abort_requested_state(State, Run), script.abort_receipt(Run), [])` | `REQ-PXL-1019` |

### cmd:script.rescan — Reread the scripts folder

- **Satisfies:** REQ-PXL-1004
- **Gating:** REQ-PXL-1004
- **Effects:** none
- **Limits:** none
- **Payload:** `ScriptRescan {}`
- **Result:** `ScriptListing`
- **Errors:** err:script.folder_unreadable
- **Undo:** NoEntry (session state).
- **Surfaces:** UI: File > Scripts > Rescan Scripts Folder (`ui:menu.file.scripts_rescan`); MCP: `script_rescan`; CLI: `eidovra-headless script rescan`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `script.folder_unreadable(State)` | `err:script.folder_unreadable` | `REQ-PXL-1004` |
| 2 | `true` | `ok(script.rescanned_state(State), script.listing(State), [])` | `REQ-PXL-1004` |

### cmd:script.open_folder — Reveal the scripts folder

- **Satisfies:** REQ-PXL-1004
- **Gating:** REQ-PXL-1004
- **Effects:** eff:OpenExternal
- **Limits:** none
- **Payload:** `ScriptOpenFolder {}`
- **Result:** `ScriptFolderOpened { path_display: SmolStr }` (a display text, never a path the sandbox would honour).
- **Errors:** err:platform.external_unsupported
- **Undo:** NoEntry.
- **Surfaces:** UI: File > Scripts > Open Scripts Folder (`ui:menu.file.scripts_open_folder`); MCP: none (host-only, it reveals the host's file system); CLI: none.

On the native host the effect is `Effect::OpenExternal` with a `RevealFile` target on the scripts folder (`platforms/native-host.md` section on `open`); the browser cannot reveal a folder, so the row returns `err:platform.external_unsupported` and the Scripts submenu offers Import Script instead (`ui:menu.file.scripts_import`, which stores a picked `.lua` file into the scripts folder).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `platform.cannot_reveal(State)` | `err:platform.external_unsupported` | `REQ-PXL-1004` |
| 2 | `true` | `ok(State, script.folder_opened_receipt(State), [OpenExternal()])` | `REQ-PXL-1004` |

### qry:script.list — List the scripts of the scripts folder

- **Satisfies:** REQ-PXL-1004
- **Gating:** REQ-PXL-1004
- **Limits:** none
- **Parameters:** `{}`
- **Result:** `ScriptListing`. Entries ending in `.lua` are scripts; every directory is a folder entry; hidden files (a name starting with `.`) are skipped.
- **Errors:** none
- **Surfaces:** UI: the File > Scripts submenu; MCP: `script_list`; CLI: `eidovra-headless query script.list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(script.listing(State))` | `REQ-PXL-1004` |

### qry:script.status — The running activation

- **Satisfies:** REQ-PXL-1019
- **Gating:** REQ-PXL-1019
- **Limits:** none
- **Parameters:** `{}`
- **Result:** `ScriptStatus { running: Option<ScriptRunId>, started_ms: Option<u64>, commands: u32 }`
- **Errors:** none
- **Surfaces:** UI: `ui:overlay.script_running`; MCP: `script_status`; CLI: `eidovra-headless query script.status`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(script.status(State))` | `REQ-PXL-1019` |

### 3.4 The `cel` command added for scripts

`CelCommand` (`structure/cels.md`) gains the variant `WriteImage { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, image: ImageData, position: Position }`. `ImageData` is the staged-pixels value of `cmd:cel.create`'s `NewCelContent` in the color mode of the sprite; `position` is the new top-left of the cel.
It is the one command through which a script (`cel.image = img`, `image:drawImage` on a cel image, `sprite:newCel(layer, frame, image, position)`) replaces cel pixels, and any other tool may call it.

### cmd:cel.write_image — Replace the pixels and position of an image cel

- **Satisfies:** REQ-PXL-1009
- **Gating:** REQ-PXL-497, REQ-PXL-1009
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Payload:** `CelWriteImage { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, image: ImageData, position: Position }`
- **Result:** `CelWriteReceipt { cel: Id<Cel>, rehomed: Vec<Id<Cel>> }` (`rehomed` lists the cels of the link group that kept the old pixels, `structure/cels.md` §5.3).
- **Errors:** err:sprite.not_found, err:document.not_found, err:cel.not_found, err:layer.locked, err:layer.not_image, err:draw.color_mode_mismatch, err:sprite.pixel_budget_exceeded
- **Undo:** Undoable as one history entry.
- **Surfaces:** UI: none (used by scripts and by pixel-writing commands); MCP: `cel_write_image`; CLI: `eidovra-headless cel write-image`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-497` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-PXL-497` |
| 3 | `(\+ cel.exists(State, Document, Sprite, Cel))` | `err:cel.not_found` | `REQ-PXL-1009` |
| 4 | `cel.is_tilemap(State, Document, Sprite, Cel)` | `err:layer.not_image` | `REQ-PXL-1009` |
| 5 | `layer.locked_for_cel(State, Document, Sprite, Cel)` | `err:layer.locked` | `REQ-PXL-1009` |
| 6 | `image.mode(Image) \== sprite.colour_mode(State, Document, Sprite)` | `err:draw.color_mode_mismatch` | `REQ-PXL-1009` |
| 7 | `cel.write_authored(State, Document, Sprite, Cel, Image) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 8 | `true` | `ok(cel.written_state(State, Document, Sprite, Cel, Image, Position), cel.write_receipt(State, Document, Sprite, Cel), [])` | `REQ-PXL-1009` |

## 4. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:script.not_found` | The script path names no file of the scripts folder, an extension script is not installed or enabled, or the text is empty. `details.path` | `cmd:script.run` |
| `err:script.too_large` | The source is over `limit.script_source_bytes_max`. | `cmd:script.run` |
| `err:script.invalid_param` | A parameter name or value is invalid, a name repeats, or there are more than 256. `details.name` | `cmd:script.run` |
| `err:script.busy` | An activation of another run is in progress. | `cmd:script.run` |
| `err:script.syntax_error` | The source does not parse. `details.line`, `details.message` | `cmd:script.run` |
| `err:script.runtime_error` | The script raised an error that nothing caught, or a command it issued returned an error that nothing caught. `details.message`, `details.line`, `details.cause` (the `err:` code of the command, when there is one) | `cmd:script.run` |
| `err:script.too_many_commands` | One activation issued more than `limit.script_commands_max` commands for one document. `details.document`, `details.limit` | `cmd:script.run` |
| `err:script.permission_denied` | A call needed a capability the script does not hold (§1.2). `details.capability` is its text form | `cmd:script.run`, every API call |
| `err:script.limit_exceeded` | Time, memory or output limit of REQ-PXL-1019. `details.limit` | `cmd:script.run` |
| `err:script.aborted` | `cmd:script.abort`, `Escape` or SIGINT ended the run. | `cmd:script.run` |
| `err:script.run_not_found` | No run with that id is active. | `cmd:script.abort` |
| `err:script.unknown_command` | `app.command.<Name>` names no row of §5.3. `details.name` | the API call `app.command` |
| `err:script.command_cancelled` | A `beforecommand` handler cancelled the command (§5.8). | the cancelled command |
| `err:script.ui_unavailable` | A call needs the user interface and the run has none (§5.11). | the API call, not a command |
| `err:script.folder_unreadable` | The scripts folder cannot be read. | `cmd:script.rescan` |
| `err:script.invalid_argument` | An API call received arguments its table does not allow. `details.function`, `details.argument` | the API call, not a command |

The codes marked "the API call" are raised as script errors inside the engine; they become `err:script.runtime_error` with `details.cause` set to the code when nothing catches them.

## 5. The API surface

The tables list what the product must provide. A row is binding code that translates one API call to one command or query and a result back; it holds no behaviour of its own (REQ-PXL-1000). The pixel editor names are the vocabulary; the product exposes exactly these names (§1.4). Indexes are 1-based as in pixel editor.
"read" means the host answers from the draft; no row reads outside the draft except where the table says so.

### 5.1 The `app` object

| pixel editor member | Meaning | Eidovra binding |
|---|---|---|
| `app.site`, `app.sprite`, `app.layer`, `app.frame`, `app.cel`, `app.image`, `app.tag` | The active sprite, layer, frame, cel, image and the tag at the active frame | read `SessionState.active_document`, the active sprite, layer, frame (`structure/types.md`), `qry:cel.get`, `qry:tag.list` |
| `app.frame = f`, `app.cel = c` | Change the active frame or cel | `cmd:frame.seek`; the cel assignment sets the active layer and frame by the cel's `CellRef` |
| `app.range` | The timeline selection as frames, cels, layers or colours | read of the timeline selection state (`timeline/` selection), kinds `cels`, `frames`, `layers`, `colors` |
| `app.editor`, `app.window`, `app.uiScale` | The active editor, the main window, the UI scale | read of the viewport state; `qry:prefs.get` `general.ui_scaling` |
| `app.tool` (get, set), `app.brush` (get) | The active tool and brush | `qry:tool.state`; `cmd:tool.select` for assignment; `qry:brush.get` |
| `app.fgColor`, `app.bgColor` (get, set) | Foreground and background colour | `qry:color.sample` state; `cmd:color.set_foreground`, `cmd:color.set_background` |
| `app.fgTile`, `app.bgTile` (get, set) | Foreground and background tile | `cmd:tilemap.set_edit_mode` state with the selected tile index; set through `cmd:tool.set_settings` (`tile` field) |
| `app.sprites` | The open sprites | `qry:sprite.closed_documents` is not it; read `SessionState.documents` in tab order, one entry per open sprite |
| `app.defaultPalette` | The user's default palette | read `prefs` default palette (`color.default_palette`) |
| `app.params` | Script parameters | REQ-PXL-1005 |
| `app.version`, `app.apiVersion` | Application version, API level | `eidovra-headless version` data; `app.apiVersion` is the constant 41 (§1.4) |
| `app.isUIAvailable` | True when the UI exists | false in `eidovra-headless` runs (REQ-PXL-1018) |
| `app.events` | Application events | §5.8 |
| `app.preferences`, `app.preferences.tool(tool)`, `app.preferences.document(sprite)` | Read and write preferences, per tool and per document | `qry:prefs.get`, `cmd:prefs.set`; per tool `qry:tool.state` and `cmd:tool.set_settings`; per document the document's grid, onion and background keys |
| `app.clipboard`, `app.command`, `app.fs`, `app.os`, `app.pixelColor`, `app.theme`, `json` | Sub-namespaces | §5.3, §5.10, §5.5 and §5.9 |

| pixel editor function | Meaning | Eidovra binding |
|---|---|---|
| `app.alert(text)`, `app.alert{title, text, buttons}` | Message box; returns the 1-based button index | modal `ui:dialog.script_alert` (§5.6); with no UI returns `nil` (REQ-PXL-1018) |
| `app.tip(text, duration)` | Status-bar tip, 0.5 to 30 s, default 2 | status bar message, `ui:statusbar.app` text row with the script's text; an out-of-range duration is clamped |
| `app.open(filename)` | Open a file as a sprite; returns the sprite or `nil` | `cmd:sprite.import` with the file the path names (the file rule of §1.3) |
| `app.exit()` | Close the application | `cmd:app.quit`, after the unsaved-changes check; in a headless run it ends the run with exit 0 |
| `app.transaction(label, fn)` | One history entry for `fn`, rolled back on error | §3.1 |
| `app.refresh()` | Redraw | no state change; a viewport redraw request |
| `app.undo()`, `app.redo()` | Undo or redo in the active sprite | `cmd:history.undo`, `cmd:history.redo` on the active document, applied to the draft's history of the activation: it removes or restores the draft's entries of earlier activations only; within an activation it is `err:script.invalid_argument` (the entry of the activation does not exist yet) |
| `app.useTool{tool, color, points, brush, ink, button, opacity, layer, frame, cel, freehandAlgorithm, selection, tilemapMode, tilesetMode}` | Simulate a tool stroke | `cmd:draw.stroke` (or `draw.fill`, `draw.gradient`, or the `mask.select_*` command for a selection tool) built from the same tool settings and points; the target layer, frame and cel default to the active ones |

### 5.2 Constants

`Align`, `AniDir`, `BlendMode`, `BrushPattern`, `BrushType`, `ColorMode`, `FilterChannels`, `FlipType`, `Ink`, `MouseButton`, `MouseCursor`, `RangeType`, `SelectionMode`, `SpriteSheetDataFormat`, `SpriteSheetType`, `TilemapMode`, `TilesetMode` and `WebSocketMessageType` are enumerations whose members map one to one to the enums of the spec they name:
`AniDir` to `AniDir`, `BlendMode` to the 19 `BlendMode` values, `ColorMode` to `ColourMode`, `Ink` to the inks of `tools/`, `RangeType` to the timeline selection kinds, `SelectionMode` to `MaskCombine`, `SpriteSheetType` and `SpriteSheetDataFormat` to the `sheet.export` options, `TilemapMode` and `TilesetMode` to `cmd:tilemap.set_edit_mode`.
The numeric values are a public interface and are those of pixel editor at API level 41 (§1.4); the member names are those of the pixel editor pages.

### 5.3 `app.command` — the table of pixel editor command names

`app.command.Name()` and `app.command.Name{ param = value }` run one command. The call returns `false` without raising when the command is not enabled in the current state (`app.command.Name.enabled` reports it) and raises the error of the command otherwise. Names of two words
that pixel editor spells with a hyphen use the bracket form. The set is closed: a name not in the table is `err:script.unknown_command`. The commands a script may run are these rows, minus the commands of the namespaces `permission` and `agent` and the host-only commands (§1.3, command registry), under the actor's own grants.

| pixel editor name | Parameters | Command or query | pixel editor name | Parameters | Command or query |
|---|---|---|---|---|---|
| `NewFile` | `width, height, colorMode, ui` | `cmd:sprite.create` | `OpenFile` | `filename, ui` | `cmd:sprite.import` |
| `SaveFile` | `ui` | `cmd:project.save` | `SaveFileAs` | `filename, filenameFormat, ui` | `cmd:project.save_as` |
| `SaveFileCopyAs` | `filename, ui` | `cmd:sprite.export_file` | `CloseFile` | none | `cmd:document.close` |
| `DuplicateSprite` | none | `cmd:sprite.duplicate` | `SpriteSize` | `width, height, scale, method` | `cmd:image.sprite_size` |
| `CanvasSize` | `left, right, top, bottom, bounds, trimOutside` | `cmd:image.canvas_size` | `CropSprite` | none | `cmd:image.crop` |
| `AutocropSprite` | none | `cmd:image.trim` | `FlattenLayers` | none | `cmd:image.flatten` |
| `ChangePixelFormat` | `format, dithering, ditheringMatrix, toGray` | `cmd:image.convert_mode` | `Undo` | none | `cmd:history.undo` |
| `Redo` | none | `cmd:history.redo` | `Copy` | none | `cmd:clipboard.copy` |
| `Cut` | none | `cmd:clipboard.cut` | `Paste` | `x, y` | `cmd:clipboard.paste` |
| `NewLayer` | `name, group, reference, tilemap, fromClipboard, fromFile, gridBounds` | `cmd:layer.create` | `RemoveLayer` | none | `cmd:layer.delete` |
| `DuplicateLayer` | none | `cmd:layer.duplicate` | `MergeDownLayer` | none | `cmd:layer.merge_down` |
| `GroupLayers` | none | `cmd:layer.group` | `UngroupLayers` | none | `cmd:layer.ungroup` |
| `LayerProperties` | `name, opacity, blendMode` | `cmd:layer.set_properties` | `LayerOpacity` | `opacity` | `cmd:layer.set_properties` |
| `BackgroundFromLayer` | none | `cmd:layer.convert_background` (`to: Background`) | `LayerFromBackground` | none | `cmd:layer.convert_background` (`to: Layer`) |
| `NewFrame` | `content` | `cmd:frame.create`, or `cmd:frame.duplicate` for `content = "frame"` | `RemoveFrame` | none | `cmd:frame.delete` |
| `FrameProperties` | `frame, duration` | `cmd:frame.set_duration` | `ReverseFrames` | none | `cmd:frame.reverse` |
| `GotoFirstFrame`, `GotoPreviousFrame`, `GotoNextFrame`, `GotoLastFrame` | none | `cmd:frame.seek` | `PlayAnimation` | none | `cmd:frame.play` |
| `NewFrameTag` | `name, from, to, color, aniDir, repeats` | `cmd:tag.create` | `RemoveFrameTag` | `name` or `id` | `cmd:tag.delete` |
| `FrameTagProperties` | `name, ...` | `cmd:tag.set_properties` | `SetLoopSection` | `from, to` | `cmd:tag.create` of the loop section (`animation/`) |
| `RemoveSlice` | `name` or `id` | `cmd:slice.delete` | `SliceProperties` | `name` or `id` | `cmd:slice.set_properties` |
| `CelOpacity` | `opacity` | `cmd:cel.set_properties` | `RemoveCel` | none | `cmd:cel.delete` |
| `LinkCels` | none | `cmd:cel.link` | `UnlinkCel` | none | `cmd:cel.unlink` |
| `MoveCel` | `fromLayer, fromFrame, toLayer, toFrame` | `cmd:cel.move` | `Clear` | none | `cmd:image.clear` |
| `SelectAll` | none | `cmd:mask.select_all` | `DeselectMask` | none | `cmd:mask.deselect` |
| `ReselectMask` | none | `cmd:mask.reselect` | `InvertMask` | none | `cmd:mask.invert` |
| `MaskByColor` | `color, tolerance, fuzziness` | `cmd:mask.select_by_color` | `ModifySelection` | `modifier, quantity, brush, expand` | `cmd:mask.modify` |
| `MoveMask` | `target, direction, units` | `cmd:mask.move` | `LoadMask` | `filename` | `cmd:mask.load` |
| `SaveMask` | `filename` | `cmd:mask.save` | `SelectTile` | `mode` | `cmd:mask.select_layer_content` (tile selection of a tilemap layer, `mode` a `SelectionMode`) |
| `Flip` | `target, orientation` | `cmd:transform.flip` | `Rotate` | `target, angle` | `cmd:transform.rotate_quarter` for 90, 180 and 270 and `cmd:transform.apply` for other angles |
| `BrightnessContrast` | `brightness, contrast, channels` | `cmd:image.brightness_contrast` | `HueSaturation` | `mode, hue, saturation, lightness, alpha` | `cmd:image.hue_saturation` |
| `ColorCurve` | `channel, points` | `cmd:image.color_curve` | `ColorQuantization` | `ui, withAlpha, maxColors, useRange, algorithm` | `cmd:image.quantize` |
| `ConvolutionMatrix` | `fromResource` | `cmd:image.convolution` | `Despeckle` | `width, height` | `cmd:image.despeckle` |
| `InvertColor` | `channels` | `cmd:image.invert` | `Outline` | `place, matrix, bgColor, fgColor` | `cmd:image.outline` |
| `ReplaceColor` | `from, to, tolerance, channels` | `cmd:image.replace_color` | `ExportSpriteSheet` | the options of `cmd:sheet.export` | `cmd:sheet.export` |
| `ImportSpriteSheet` | the options of `cmd:sheet.import` | `cmd:sheet.import` | `ExportTileset` | the export options | `cmd:sheet.export` with tilesets |
| `AddColor` | `color` | `cmd:palette.add` | `ChangeColor` | `color` | `cmd:palette.edit` |
| `PaletteSize` | `size` | `cmd:palette.resize` | `LoadPalette` | `filename`, `preset` | `cmd:palette.import` |
| `SavePalette` | `filename` | `qry:palette.export` written to the picked file with `eff:WriteFiles` | `MoveColors`, `CopyColors` | `from, to` | `cmd:palette.move`, `cmd:palette.add` of the copied entries |
| `SwitchColors` | none | `cmd:color.swap` | `ChangeBrush` | `change, slot, size, angle` | `cmd:brush.set_active`, `cmd:tool.set_settings` |
| `SetInkType` | `type` | `cmd:tool.set_settings` (`ink`) | `SymmetryMode` | `orientation` | `cmd:tool.set_symmetry` |
| `TiledMode` | `axis` | `cmd:tool.set_tiled_mode` | `Zoom` | `action, focus, percentage` | `cmd:viewport.set_zoom` |
| `Scroll` | `x, y, direction, units` | viewport scroll state of the viewport (`frontend/viewport/`); no command | `FitScreen` | none | `cmd:viewport.fit` |
| `SetColorSelector`, `SetPaletteEntrySize`, `Timeline`, `Options`, `KeyboardShortcuts`, `About`, `Launch`, `OpenBrowser` | per the pixel editor page | interface-only: the `ui:` row of the same menu entry; `err:script.ui_unavailable` with no UI | `RunScript` | `filename` and any parameters | `cmd:script.run` nested (§3.1); the extra parameters become `app.params` of the nested run |

A row that names a command parameter list, such as the options of `cmd:sheet.export`, takes exactly the fields of that command's payload, spelled in the pixel editor camel case. `SavePalette` bytes come from `qry:palette.export` (`raster/palette.md`); the file write goes through the Files adapter like every script write (§5.10).

### 5.4 Document objects

| Object | Members (pixel editor) | Eidovra binding |
|---|---|---|
| `Sprite` | `Sprite(width, height[, colorMode])`, `Sprite(spec)`, `Sprite(otherSprite)`, `Sprite{fromFile, oneFrame}` | `cmd:sprite.create`, `cmd:sprite.duplicate`, `cmd:sprite.import` (`oneFrame` maps to the `--oneframe` option of `sprite.import`) |
| | `width`, `height`, `bounds`, `gridBounds`, `pixelRatio`, `selection`, `filename`, `id`, `isModified`, `isValid`, `hasAssociatedFile`, `colorSpace`, `colorMode`, `spec`, `useLayerUuids`, `backgroundLayer`, `transparentColor`, `color`, `data`, `properties`, `events`, `undoHistory`, `frames`, `palettes`, `layers`, `cels`, `tags`, `slices`, `tilesets` | read `qry:sprite.info`, `qry:layer.tree`, `qry:frame.list`, `qry:tag.list`, `qry:slice.list`, `qry:tileset.list`, `qry:grid.get`, `qry:mask.get`; set `width`/`height`: `cmd:sprite.resize_canvas`; `gridBounds`: `cmd:grid.set`; `pixelRatio`, `filename`, `transparentColor`, `color`, `data`: `cmd:sprite.set_properties`; `colorSpace`: `cmd:sprite.assign_profile` |
| | `resize`, `crop`, `saveAs`, `saveCopyAs`, `close`, `loadPalette`, `setPalette`, `assignColorSpace`, `convertColorSpace`, `flatten` | `cmd:image.sprite_size`, `cmd:image.crop`, `cmd:project.save_as`, `cmd:sprite.export_file`, `cmd:document.close` (no prompt), `cmd:palette.import`, `cmd:palette.edit`, `cmd:sprite.assign_profile`, `cmd:sprite.convert_profile`, `cmd:image.flatten` |
| | `newLayer`, `newGroup`, `deleteLayer`, `newFrame`, `newEmptyFrame`, `deleteFrame`, `newCel`, `deleteCel`, `newTag`, `deleteTag`, `newSlice`, `deleteSlice`, `newTileset`, `deleteTileset`, `newTile`, `deleteTile` | `cmd:layer.create`, `cmd:layer.create` (group), `cmd:layer.delete`, `cmd:frame.duplicate`, `cmd:frame.create`, `cmd:frame.delete`, `cmd:cel.create` and `cmd:cel.write_image`, `cmd:cel.delete`, `cmd:tag.create`, `cmd:tag.delete`, `cmd:slice.create`, `cmd:slice.delete`, `cmd:tileset.create`, `cmd:tileset.delete`, `cmd:tileset.write_tile` |
| `Layer` | `sprite`, `name`, `opacity`, `blendMode`, `layers`, `parent`, `stackIndex`, `uuid`, `isImage`, `isGroup`, `isTilemap`, `isTransparent`, `isBackground`, `isEditable`, `isVisible`, `isContinuous`, `isCollapsed`, `isExpanded`, `isReference`, `cels`, `color`, `data`, `properties`, `tileset`, `cel(frameNumber)` | read `qry:layer.get`, `qry:layer.tree`, `qry:cel.list`; set name, opacity, blend, flags, colour, data: `cmd:layer.set_properties`; `parent`, `stackIndex`: `cmd:layer.move`; `tileset`: `cmd:layer.convert_to_tilemap` |
| `Cel` | `sprite`, `layer`, `frame`, `frameNumber`, `image`, `bounds`, `position`, `opacity`, `zIndex`, `color`, `data`, `properties` | read `qry:cel.get`; set `position`, `opacity`, `zIndex`, `color`, `data`: `cmd:cel.set_properties`; `frame`, `frameNumber`: `cmd:cel.move`; `image`: `cmd:cel.write_image` |
| `Frame` | `sprite`, `frameNumber`, `duration`, `previous`, `next` | read `qry:frame.list`; set `duration`: `cmd:frame.set_duration` (seconds, converted to the millisecond of `FrameDuration`) |
| `Tag` | `sprite`, `fromFrame`, `toFrame`, `frames`, `name`, `aniDir`, `color`, `repeats`, `data`, `properties` | read `qry:tag.get`; set: `cmd:tag.set_properties` |
| `Slice` | `sprite`, `bounds`, `center`, `color`, `data`, `properties`, `name`, `pivot` | read `qry:slice.list`; set: `cmd:slice.set_properties`, `cmd:slice.set_key` |
| `Tileset`, `Tile` | `name`, `baseIndex`, `color`, `data`, `properties`, `grid`, `tile(index)`, `getTile(index)`; the tile's `image`, `index`, `data`, `color`, `properties` | read `qry:tileset.get`, `qry:tileset.tile`; set: `cmd:tileset.set_properties`, `cmd:tileset.write_tile` |
| `Palette` | `Palette()`, `Palette(n)`, `Palette(other)`, `Palette{fromFile}`, `Palette{fromResource}`; `#palette`, `frame`; `resize`, `getColor`, `setColor`, `saveAs` | a script-local palette value; `sprite:setPalette` applies it through `cmd:palette.edit` and `cmd:palette.resize`; `fromResource` reads an extension palette (`extensions.md` REQ-PXL-1029) |
| `Selection` | `Selection()`, `Selection(rect)`; `bounds`, `origin`, `isEmpty`; `deselect`, `select`, `selectAll`, `add`, `subtract`, `intersect`, `contains` | `sprite.selection` is `qry:mask.get` and its edits are `cmd:mask.deselect`, `cmd:mask.select_rect`, `cmd:mask.select_all` with `MaskCombine` Replace, Add, Subtract, Intersect; `origin` is `cmd:mask.move`; a detached `Selection()` is a script value |
| `Grid`, `Rectangle`, `Point`, `Size`, `Range`, `Site`, `Version`, `Uuid`, `ImageSpec`, `ColorSpace` | value types | script values; `Range` and `Site` are snapshots of the draft at creation |
| `Properties` | `object.properties.key = value`, `object.properties(pluginKey)`, `object.properties(pluginKey, {...})` | user and extension properties of sprite, layer, cel, tag, slice, tileset and tile: the `UserData` property map of each (`structure/types.md`), written through the owner's `set_properties` command; the key space `publisher/extension-name` is `extensions.md` REQ-PXL-1034 |

### 5.5 Image, Color and value objects

| Object | Meaning | Eidovra binding |
|---|---|---|
| `Image` | A pixel buffer: `Image(w, h[, mode])`, `Image(spec)`, `Image(sprite)`, `Image(other[, rect])`, `Image{fromFile}`; `width`, `height`, `bounds`, `colorMode`, `spec`, `cel`, `bytes`, `rowStride`, `bytesPerPixel`; `clone`, `clear`, `drawPixel`, `getPixel`, `drawImage`, `drawSprite`, `isEqual`, `isEmpty`, `isPlain`, `pixels`, `saveAs`, `resize`, `shrinkBounds`, `flip` | A script-local RAS buffer (`raster/buffers.md`). Changing it changes no document. Only `cel.image = image` and `sprite:newCel` write pixels into a cel, through `cmd:cel.write_image`. `drawImage` uses `composite_buffer` (`raster/compositing.md` §7). `resize` accepts the methods `nearest`, `bilinear` and `rotsprite` (ADR-1237 does not change ADR-0479; the method set is that of `cmd:image.sprite_size`). `Image` objects whose `cel` is set read the cel's pixels in the draft at access time. |
| `Color` | `Color{r,g,b,a}`, HSV, HSL, gray, index, tile, `Color(integer)`; channel and component properties; `rgbaPixel`, `grayPixel` | the colour values of `colour.md`; `app.pixelColor.rgba(r, g, b, a)`, `rgbaR`, `rgbaG`, `rgbaB`, `rgbaA`, `graya`, `grayaV`, `grayaA` are the pure packing functions of `Rgba8` and gray-alpha |
| `Brush`, `Tool`, `Editor`, `GraphicsContext`, `Window` | `Brush(size)`, `Brush(image)`, `Brush{type, size, angle, image, center, pattern, patternOrigin}`; the tool object; `Editor.sprite`, `spritePos`, `mousePos`, `zoom`, `scroll`, `askPoint`, `cancel`; the canvas drawing API | `cmd:brush.create_custom` and `cmd:tool.set_settings`; `qry:tool.state`; viewport state and `qry:viewport.hit_test`; `GraphicsContext` is the drawing surface of a Dialog canvas widget (§5.6) |
| `json` | `json.decode`, `json.encode` | pure functions over script values; no host access |

### 5.6 Dialog

A dialog is described by the script and drawn by the application as the modal or non-modal surface `ui:dialog.script` (frontend/components); its widgets are the controls of the design system, so it follows the theme and keyboard rules of `frontend/`.

| pixel editor function | Widget or action | Notes |
|---|---|---|
| `Dialog()`, `Dialog(title)`, `Dialog{title, autofit, notitlebar, resizeable, parent, onclose}` | Create a hidden dialog; `nil` when `app.isUIAvailable` is false | |
| `:button`, `:check`, `:radio`, `:entry`, `:number`, `:label`, `:separator`, `:combobox`, `:slider`, `:color`, `:shades`, `:file`, `:tab`, `:endtabs`, `:canvas`, `:newrow` | Add a widget; the options of the pixel editor page (`id`, `label`, `text`, `selected`, `focus`, `onclick`, `onchange`, `option`, `options`, `min`, `max`, `value`, `decimals`, `mode`, `colors`, `filetypes`, `open`, `save`, `width`, `height`, `autoscaling`, `onpaint` and the mouse, key, wheel and touch handlers) | `:file` opens the platform file picker through the Files adapter; it returns a token-backed path text, so a script can read the picked file whatever the sandbox policy says (the closed list of section 1.3) |
| `:show{wait, bounds, autoscrollbars, hand}`, `:close()`, `:modify{...}`, `:repaint()` | Display, close, change a widget (`visible`, `enabled`, `text`) or the title, redraw canvases | `wait = true` (default) suspends the activation until the dialog closes; the callbacks run as activations of the same session (§3.1), so each callback is one history entry per changed document |
| `dialog.data`, `dialog.bounds`, `dialog.sizeHint`, `dialog.autofit` | The widget values keyed by `id`; the position and size | read and write the dialog state |

### 5.7 Timer

`Timer{ interval = seconds, ontick = fn }`, `timer:start()`, `timer:stop()`, `timer.interval`, `timer.isRunning`. A timer ticks on the application clock (`cmd:app.tick`, `host.clock` of the host, never a script): the tick queues one activation `ontick` per elapsed interval, at most one queued per timer
(a late tick is not repeated), and the activation runs when no other activation of the session is running. A timer stops when its session ends (the script finished and no timer, dialog or plugin registration remains) and when the application quits. A session with a running timer or an open dialog stays alive. In a headless run a timer ticks while the run has not ended; the run ends when the
session has no running timer, dialog or registered command.

### 5.8 Events

`events:on(name, fn)` returns a listener code; `events:off(fnOrCode)` removes it. Handlers run as activations after the commit of the activation or user command that caused them, in registration order, one activation per event. An event raised by an undo or redo carries `fromUndo = true`.

| Object | Event | Raised when | Argument |
|---|---|---|---|
| `app.events` | `sitechange` | the active document, layer or frame changes (`cmd:frame.seek`, a layer or document activation) | none |
| `app.events` | `beforesitechange` | just before the same change, from the user interface only | none |
| `app.events` | `fgcolorchange`, `bgcolorchange` | `cmd:color.set_foreground`, `cmd:color.set_background`, `cmd:color.swap` | none |
| `app.events` | `beforecommand`, `aftercommand` | before and after every command the application or the user issues (not the commands of the script's own draft) | `ev.name` (the pixel editor name of §5.3 when the command has one), `ev.params`; `beforecommand` has `ev.stopPropagation()`, which refuses the command with `err:script.command_cancelled` |
| `sprite.events` | `change` | the document of the sprite gained a history entry, or an undo or redo moved it | `ev.fromUndo` |
| `sprite.events` | `filenamechange` | `cmd:document.rename` or a save under another name | none |
| `sprite.events` | `layername`, `layeropacity`, `layerblendmode`, `layervisibility` | `cmd:layer.set_properties` changed that property | none |

`err:script.command_cancelled` is returned by the cancelled command to its caller; it changes no state. A handler that raises prints its error to the run's output and is removed after three consecutive errors; it never ends other activations.

### 5.9 Plugin

A script that runs as the `init(plugin)` entry of an installed extension receives a `Plugin` object (REQ-PXL-1013): `plugin.name`, `displayName`, `version`, `path`, `preferences`; `plugin:newCommand{id, title, group, onclick, onenabled, onchecked}`, `plugin:newMenuGroup{id, title, group}`, `plugin:newMenuSeparator{group}`, `plugin:deleteCommand(id)`, `plugin:newFileFormat{...}`;
`exit(plugin)` runs when the extension is disabled, uninstalled or the application quits. `app.theme` is the read of the active theme (`color`, `dimension`, `styleMetrics`) over the resolved `ThemeTokens` (`extensions.md` §4).

### 5.10 Libraries that reach outside the document

| Library | Calls | What the host does | Gate |
|---|---|---|---|
| `app.fs` | path functions (`filePath`, `fileName`, `fileExtension`, `fileTitle`, `filePathAndTitle`, `normalizePath`, `joinPath`, `pathSeparator`) | pure text functions | none |
| `app.fs` | `isFile`, `isDirectory`, `fileSize`, `listFiles`, `makeDirectory`, `makeAllDirectories`, `removeDirectory`, `currentPath`, `appPath`, `tempPath`, `userDocsPath`, `userConfigPath` | file-system calls through the Files adapter; a path outside the allowed set of §1.3 needs the capability `files` | `files` |
| `app.os` | `name`, `version`, `fullName`, `windows`, `macos`, `linux`, `x64`, `x86`, `arm64` | read of the platform information of `platforms/` | none |
| `app.clipboard` | `text`, `image`, `content`, `hasText`, `hasImage`, `clear` | the clipboard adapter; images are `cmd:clipboard.import_system` data | `clipboard` |
| `io`, `os` | `io.open`, `lines`, `input`, `output`, `popen`; `os.execute`, `os.rename`, `os.remove`, `os.getenv`, `os.time`, `os.date`, `os.clock`, `os.tmpname` | file and process access of the engine's standard library; `os.time`, `os.date` and `os.clock` read the host clock; `io.popen`, `os.execute` and `os.exit` are `nil` and `os.getenv` returns `nil` (§1.1 item 4) | files: `files` outside the allowed set of §1.3; processes: not offered, no capability exists |
| `WebSocket` | `WebSocket{url, onreceive, deflate, minreconnectwait, maxreconnectwait}`, `connect`, `close`, `sendText`, `sendBinary`, `sendPing`, message types OPEN, TEXT, CLOSE | network access | `network:<host>` |

Every call of a row with a capability in the Gate column is refused with `err:script.permission_denied` (`details.capability` the capability's text form) unless the script holds that capability (§1.2); a call on a path of the allowed set of §1.3 needs no capability. The rows with Gate `none` need none.

### 5.11 Runs with no interface

`app.isUIAvailable` is false in `eidovra-headless` and in an SDK run with no UI. `Dialog(...)` returns `nil`, `app.alert` returns `nil`, `app.tip` and `app.refresh` do nothing, the interface-only commands of §5.3 raise `err:script.ui_unavailable`, `Timer` works as in §5.7 and `Editor` members read from the draft's active site with `zoom = 1.0` and `scroll = {x = 0, y = 0}`.

## 6. The Scripts menu and the scripts folder

The scripts folder is the `scripts` directory of the user content store (the same store as the extensions, `extensions.md` §2). Its path is shown in the status line of the menu and reveals through `cmd:script.open_folder`. Files and directories beginning with `.` are ignored. Scripts of installed extensions are not in this folder.

| ID | Label | Action | Shortcut | Enabled | Description |
|---|---|---|---|---|---|
| `ui:menu.file.scripts` | Scripts | submenu | none | `always` | The submenu of the File menu, after Import palette and before Save. Its rows are below |
| `ui:menu.file.scripts_entries` | the script names | `cmd:script.run { source: File { path }, params: [], document: None }` | none | `always` | One row per script of `qry:script.list`, a submenu per folder, labels without the `.lua` suffix, in the order of the listing. Disabled while `script.busy` |
| `ui:menu.file.scripts_run_last` | Run Last Script | `cmd:script.run` with the source and parameters of the previous run of the session | none | `last_script_exists` | |
| `ui:menu.file.scripts_open_folder` | Open Scripts Folder | `cmd:script.open_folder` | none | `native_host` | the pixel editor's File > Scripts > Open Scripts Folder |
| `ui:menu.file.scripts_rescan` | Rescan Scripts Folder | `cmd:script.rescan` | none | `always` | An Eidovra decision (the Scripting page does not describe it) |
| `ui:menu.file.scripts_import` | Import Script… | picks a `.lua` file, stores it in the scripts folder, then `cmd:script.rescan` | none | `browser_host` | The browser has no folder to open (§3.3) |

| ID | Surface | Description |
|---|---|---|
| `ui:overlay.script_running` | Script-running overlay | A status-bar item with the script's name, the elapsed time and an Abort button (`cmd:script.abort`), shown while an activation runs |
| `ui:dialog.script` | Script dialog | The surface of a script `Dialog` (§5.6), modal when `wait` is true |
| `ui:dialog.script_alert` | Script alert | The message box of `app.alert`, with the script's title, text and buttons |
| `ui:dialog.script_permission` | Script permission | The modal of §1.2 item 2: the script's name, the capability (`files`, `network:<host>`, `clipboard`) and the buttons Allow and Deny; shown only in a run with an interface and only for a loose script |

The rows are requested from the UI owner for `frontend/application-shell/menus-file-edit-view-image-layer-select.md` §1 with the labels above; the order in the File menu and the menu predicate names (`last_script_exists`, `native_host`, `browser_host`) are UI's. No script command has a default chord (`shortcuts/index.md` §5); every row can be bound with `cmd:prefs.keymap_bind`, since a menu row is a command with arguments.
Plugin commands (REQ-PXL-1013) appear in the menu group they name, in the order the plugin registered them; a plugin command also appears in the keyboard-shortcut list and the command palette.

## 7. The command line

Rows of `automation/cli.md` §5 replaced by this file (ADR-1244): `--script <file>`, `--script-param <name=value>` and `--shell` take the form `script`. The `script` subcommand is added to `cli.md` §4.5.

| pixel editor option | Eidovra form | Semantics |
|---|---|---|
| `--script <file>` | `script --script <file>`, repeatable | Runs `cmd:script.run` with `source: File`, for each file in the order given, after the project is opened (`--project`). A path is read relative to the working directory for this subcommand only, and goes through the Files adapter's token for the run |
| `--script-param <name>=<value>` | `script --script-param <name>=<value>`, repeatable | Sets `app.params[name] = value` for every script of the run; the text before the first `=` is the name, the rest is the value; a name without `=` has the value `"true"`; a repeated name keeps the last value |
| `--shell` | `script --shell` | The interactive session of REQ-PXL-1016 |
| `-b`, `--batch` | accepted, the default | `app.isUIAvailable` is false |
| none (Eidovra) | `script --script-grant <capability>`, repeatable | Grants the capability of the text form of §1.2 (`files`, `network:<host>`, `clipboard`) to every script of the run; with no flag every capability is denied (§1.2 item 3). An unknown text is `err:script.invalid_param` with `details.name == "script-grant"` |

`script` is also accepted as a global spelling of the flags: `eidovra-headless --script f.lua --script-param a=1` is `script --script f.lua --script-param a=1`. Exit codes (REQ-PXL-1015) use `automation/cli.md` §3 with its precedence rule:

| Outcome of the run | Exit | Code |
|---|---|---|
| every script ended without an error | 0 | none |
| a script file is not found, a parameter or a grant is malformed | 1 | `err:script.not_found`, `err:script.invalid_param` |
| a script raised an error or a command inside it was refused | 2 | `err:script.runtime_error`, `err:script.syntax_error`, `err:script.too_many_commands`, `err:script.limit_exceeded`, and every typed error not named here |
| a script's file or store write failed | 4 | `err:store.*` |
| interrupted (SIGINT) | 5 | `err:script.aborted` |
| a call was refused for a missing capability | 6 | `err:script.permission_denied`, `err:permission.denied` |
| internal fault | 8 | `err:app.internal` |

`print()` output goes to standard output, one line per call; with `--json` the run prints one JSON value: the `ScriptRunReceipt` of each script in an array. Error messages go to standard error with the file, line and message of `details`. The scripts of one run stop at the first failing script (`--stop-on-error`, as batch files do, `cli.md` §6.2 BF-2).

## 8. Requirements

### REQ-PXL-1000 — The script API is a thin binding over the command registry

- **Statement:** Every API call that changes a document, a preference or the session is one `cmd:` of the registry (or a documented fixed sequence of them) issued under the actor that started the run, and every API call that reads state is a `qry:` or a read of the draft; the binding adds no mutation path of its own.
- **Priority:** must

#### AC-PXL-1000.1 — Every mutating row names registry commands

- **Criterion:** Every row of §5.1, §5.3 and §5.4 whose action changes state names at least one `cmd:` identifier that exists in the specification (an exception: the interface-only rows of §5.3, which name a `ui:` row), and no row names a command that does not exist, checked by a static search of the tables against the registry. Zero rows without a command.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, pxl.script_binding_row,
        holds(array.all(commands_named(R), C => registry.has_command(C)))).
evidence := static("rows of scripting.md section 5 against the command registry").
```

#### AC-PXL-1000.2 — Document changes are visible in the history

- **Criterion:** For 300 generated scripts that issue 1 to 40 document-changing API calls, the document after the run equals the document obtained by applying the issued commands, in order, with `cmd.apply` to the document before the run, and the run has no other effect on the document. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_run_case,
        holds(pxl.document_of(script.run_after(K), document(K)) == pxl.apply_all(pxl.document_of(state(K), document(K)), script.issued_commands(K, document(K))))).
evidence := sampled(gen.ScriptRun, 300).
```

### REQ-PXL-1001 — `cmd:script.run`: one activation, one history entry per changed document

- **Statement:** A successful activation commits, for each document it changed, one `cmd:txn.apply` holding that document's commands in issue order; each such document gains exactly one history entry, and `cmd:history.undo` on it restores the document as before the activation. An activation that issues more than `limit.script_commands_max` commands for one document is refused with `err:script.too_many_commands`.
- **Priority:** must

#### AC-PXL-1001.1 — One history entry per changed document

- **Criterion:** For 300 generated successful activations that change 1 to 3 documents with 1 to 200 commands each, the history length of each changed document grows by exactly 1, the history of an unchanged document does not change, and one `cmd:history.undo` on a changed document restores a document equal by `PartialEq` to the one before the activation. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_run_case,
        all(D, id(document),
            holds(script.document_changed(K, D))
            => holds(history.length(script.run_after(K), D) == history.length(state(K), D) + 1
                     and pxl.document_of(history.undo_after(script.run_after(K), D), D) == pxl.document_of(state(K), D)))
        & all(D, id(document),
            (holds(\+ script.document_changed(K, D))) => holds(history.length(script.run_after(K), D) == history.length(state(K), D)))).
evidence := sampled(gen.ScriptRun, 300).
```

#### AC-PXL-1001.2 — The command limit

- **Criterion:** An activation that issues 4097 commands for one document returns `err:script.too_many_commands` with `details.limit == 4096`, and changes no document; an activation of exactly 4096 commands succeeds.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd.apply(state(script.commands_fixture(4097)), command(script.commands_fixture(4097))) == Err("script.too_many_commands")
              and pxl.documents_hash(cmd.after(state(script.commands_fixture(4097)), command(script.commands_fixture(4097)))) == pxl.documents_hash(state(script.commands_fixture(4097)))
              and result.is_ok(cmd.apply(state(script.commands_fixture(4096)), command(script.commands_fixture(4096))))).
evidence := concrete.
```

#### AC-PXL-1001.3 — `app.transaction` and activations

- **Criterion:** In an activation that wraps two document-changing calls in `app.transaction("Label", fn)` and raises inside `fn` after the first call and catches the error outside it, the document equals the document before the two calls, and the history entry of a successful variant has the label `"Label"`. Callbacks (a timer tick, a dialog callback) that change a document each create their own history entry. 100 of 100 runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100, script_with_transaction_label_and_raise), fixture("script-timer-and-dialog-callbacks", 1)].
do := [cmd("cmd:script.run"), tick_timer(2), click_dialog_button("ok")].
expect := [document_after_caught_raise == document_before_transaction, history_label_of_successful_variant == "Label", history_entries_per_callback == 1].
```

### REQ-PXL-1002 — Failed activations change no document; script error codes

- **Statement:** An activation that ends in any error of §4 changes no document and adds no history entry; the session-state commands it issued (tool, colour, clipboard, viewport, preferences) are not undone; files it wrote are not removed; the error carries the code of §4, the message, the line and, when a command caused it, the `err:` code of that command in `details.cause`.
- **Priority:** must

#### AC-PXL-1002.1 — A failure leaves every document equal

- **Criterion:** For 300 generated activations that issue 1 to 100 document-changing commands and then raise, exceed a limit, are aborted or are refused by a capability, every document is equal by `PartialEq` to its value before the activation, no history grows, and the code is the one that §4 names for the cause. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_run_case,
        holds(script.run_failed(K))
        => holds(pxl.documents_hash(script.run_after(K)) == pxl.documents_hash(state(K))
                 and history.total_length(script.run_after(K)) == history.total_length(state(K))
                 and script.run_error_code(K) == script.expected_error_code(K))).
evidence := sampled(gen.FailingScriptRun, 300).
```

#### AC-PXL-1002.2 — Causes are carried

- **Criterion:** A script that calls `layer:delete` on a locked layer and does not catch the error ends with `err:script.runtime_error` whose `details.cause` is `err:layer.locked`; with `pcall` around the call the run succeeds and the document is unchanged. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(script.run_error(script.locked_delete_fixture(False())) == Err("script.runtime_error")
              and script.run_error_cause(script.locked_delete_fixture(False())) == "layer.locked"
              and result.is_ok(script.run_result(script.locked_delete_fixture(True())))
              and pxl.documents_hash(script.run_after(script.locked_delete_fixture(True()))) == pxl.documents_hash(state(script.locked_delete_fixture(True())))).
evidence := concrete.
```

### REQ-PXL-1003 — Authority of a script and the order of checks

- **Statement:** A script holds at most the authority of the actor that started it: every command a script issues is authorised for that actor by `authorize` (`security/grants.md` §4) exactly as if the actor had issued it, and a script cannot widen the actor's grants, open an agent session, or issue a host-only command. A call that needs a capability the script was not given is refused with `err:script.permission_denied` and changes nothing. The checks of a call run in this order: the capability of the library call (§1.2), then `authorize` of the command, then the command's decision table.
- **Priority:** must

#### AC-PXL-1003.1 — No more than the starter

- **Criterion:** For 300 generated runs started by an actor with a random set of grants, each command the script issues is accepted only if `authorize` accepts it for that actor, and the run never issues a `host.*`-capability command, a `cmd:agent.*` command or a `cmd:permission.*` command. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_run_case,
        all(C, command,
            holds(array.any(script.issued_commands_all(K), Same(C)))
            => holds(authz.authorize(state(K), actor(K), C) == Ok()
                     and (\+ authz.requires_host_capability(C))
                     and (\+ authz.is_agent_or_permission_command(C))))).
evidence := sampled(gen.ScriptRunWithGrants, 300).
```

#### AC-PXL-1003.2 — Refusal changes nothing

- **Criterion:** For each row of §5.10 that is gated, a script that makes the call in a configuration that does not grant it receives `err:script.permission_denied` with `details.capability` equal to the capability text of the row's Gate column (`files`, `network:<host>` or `clipboard`), and the documents, the files and the network are unchanged. One case per row.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, pxl.gated_library_row,
        holds(script.call_result(R, script.no_grant_config()) == Err("script.permission_denied")
              and script.error_detail(R, script.no_grant_config(), "capability") == row_capability(R)
              and pxl.documents_hash(script.run_after(script.refusal_case(R))) == pxl.documents_hash(state(script.refusal_case(R))))).
evidence := exhaustive.
```

#### AC-PXL-1003.3 — Grants: install, prompt, revoke, headless

- **Criterion:** (a) An extension whose manifest lists `network:example.org` installs only when the consent holds it, and its scripts then connect to `example.org` and to no other host; (b) a loose script's first `app.clipboard.text` raises `ui:dialog.script_permission`, Allow stores one `ScriptGrantRecord` (script path, SHA-256 of the text, capability) and the next run does not ask, a changed script asks again, another script does not inherit the grant, and removing the record from `scripts.grants` makes the next run ask again; (c) a headless run denies every capability unless `--script-grant` names it and never prompts. 300 generated cases, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_grant_case,
        holds(script.capability_result(K) == script.expected_capability_result(K))
        & holds(script.grant_records(script.after(K)) == script.expected_grant_records(K))).
evidence := sampled(gen.ScriptGrantCase, 300).
```

#### AC-PXL-1003.4 — Exposure by actor

- **Criterion:** For each of the commands `cmd:script.run`, `cmd:script.abort`, `cmd:script.rescan`, `cmd:extension.install`, `cmd:extension.set_enabled`, `cmd:extension.uninstall` the `cli` and `sdk` actors are authorised and an agent session is refused (`err:permission.denied`) until a user grants `write.script` or `write.extension`; `cmd:script.open_folder` and `cmd:extension.open_folder` are refused for every actor but the host. 8 commands times 3 actors.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pxl.script_or_extension_command, all(A, pxl.actor_kind,
        holds(authz.authorize(script.exposure_state(), A, C) == script.expected_exposure(C, A)))).
evidence := exhaustive.
```

### REQ-PXL-1004 — Scripts menu, scripts folder, rescan and open folder

- **Statement:** The File > Scripts submenu lists exactly the entries of `qry:script.list` (scripts of the scripts folder, a submenu per folder), runs the chosen script with `cmd:script.run`, offers Open Scripts Folder (native host), Rescan Scripts Folder and Run Last Script; `cmd:script.rescan` rereads the folder and the listing reflects every added, removed or renamed file; `cmd:script.open_folder` reveals the folder on the native host and returns `err:platform.external_unsupported` in the browser host.
- **Priority:** must

#### AC-PXL-1004.1 — The listing equals the folder

- **Criterion:** For 200 generated folders with 0 to 60 entries in 0 to 4 levels, mixed case, hidden files and non-`.lua` files, `qry:script.list` after `cmd:script.rescan` holds exactly the `.lua` files and the directories that are not hidden, sorted by path in byte order with each folder before its contents, and adding or removing a file and rescanning changes the listing by exactly that file. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl.script_folder_case,
        holds(script.listing_paths(cmd.after(state(F), script.rescan_command()))
              == script.expected_listing_paths(folder(F)))).
evidence := sampled(gen.ScriptFolder, 200).
```

#### AC-PXL-1004.2 — Menu rows and open folder

- **Criterion:** The Scripts submenu has the rows of §6 in that order, each entry row runs `cmd:script.run` with `source: File { path }` and no parameters, rows are disabled while a run is active, and Open Scripts Folder is enabled on the native host only; in the browser host `cmd:script.open_folder` returns `err:platform.external_unsupported` and Import Script stores the picked file and rescans.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("script-folder-3-files", 1), host("native"), host("browser")].
do := [click("ui:menu.file.scripts"), click("ui:menu.file.scripts_entries"), click("ui:menu.file.scripts_open_folder"), click("ui:menu.file.scripts_import")].
expect := [rows_in_order_of_section_6 == true, command_run == "cmd:script.run", params_empty == true, open_folder_enabled_native == true, open_folder_error_browser == "platform.external_unsupported", import_then_rescan_lists_file == true].
```

### REQ-PXL-1005 — Script parameters (`app.params`)

- **Statement:** The parameters of `cmd:script.run` appear in the script as the table `app.params` (name to text); `--script-param name=value` supplies them; a nested `app.command.RunScript{ filename, ... }` passes its extra parameters as `app.params` of the nested run; names and values are validated as in §3.2.
- **Priority:** must

#### AC-PXL-1005.1 — Parse and validate

- **Criterion:** For 500 generated `--script-param` arguments (names and values with `=`, empty values, repeated names, names outside the pattern, 4097-byte values), the parameters of the run are the text before the first `=` and the rest, a name without `=` is `"true"`, a repeated name keeps the last value, and a bad name or an over-long value or a count above 256 gives `err:script.invalid_param` with `details.name`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, cli.script_param_args,
        holds(cli.parse_script_params(A) == script.expected_params(A))).
evidence := sampled(gen.ScriptParamArgs, 500).
```

### REQ-PXL-1006 — The `app` object: properties and functions

- **Statement:** Every property and function of §5.1 is provided with the binding of its row, including the read of the active site, the active tool, brush and colours, `app.sprites`, `app.preferences`, `app.alert`, `app.tip`, `app.open`, `app.exit`, `app.refresh`, `app.undo`, `app.redo` and `app.useTool`.
- **Priority:** must

#### AC-PXL-1006.1 — Binding table coverage

- **Criterion:** An inspection compares the members of the pixel editor `app` page (properties `site`, `range`, `cel`, `frame`, `image`, `layer`, `sprite`, `tag`, `tool`, `brush`, `editor`, `window`, `pixelColor`, `version`, `apiVersion`, `fgColor`, `bgColor`, `fgTile`, `bgTile`, `isUIAvailable`, `sprites`, `params`, `clipboard`, `command`, `preferences`, `fs`, `theme`, `os`, `uiScale`, `defaultPalette`, `events`; functions `alert`, `tip`, `open`, `exit`, `transaction`, `refresh`, `undo`, `redo`, `useTool`) with the rows of §5.1: every member has a row. Zero members without a row.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["Reviewer lists the members of https://www.pixel-editor.org/api/app/ and of the pages app_clipboard, app_command, app_fs, app_os, app_theme, app_preferences", "Reviewer finds the row of scripting.md section 5.1 or 5.3 or 5.10 for each member"].
expect := [members_without_row == 0].
```

#### AC-PXL-1006.2 — `app.useTool` equals the tool command

- **Criterion:** For 300 generated `app.useTool{ tool, color, points, brush, ink, opacity }` calls for each stroke tool (pencil, line, rectangle, ellipse, contour, polygon, paint bucket, spray, eraser) the draft after the call equals the draft after the `cmd:draw.*` command built from the same arguments. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_use_tool_case,
        holds(pxl.document_of(script.use_tool_after(K), document(K)) == pxl.document_of(cmd.after(state(K), script.use_tool_command(K)), document(K)))).
evidence := sampled(gen.UseToolCall, 300).
```

### REQ-PXL-1007 — `app.command`: the table of pixel editor command names

- **Statement:** `app.command.<Name>` runs the command of §5.3 with the parameters mapped by the table, returns `false` without a change when the command is not enabled, raises the command's error otherwise, and raises `err:script.unknown_command` for a name not in the table; the set of runnable commands is §5.3 minus the namespaces `permission` and `agent` and the host-only commands (§1.3).
- **Priority:** must

#### AC-PXL-1007.1 — Every named command runs its mapped command

- **Criterion:** For each row of §5.3 other than the interface-only rows and `RunScript`, a script that calls the pixel editor name with generated parameters produces the draft that the mapped command produces from the mapped payload, 20 generated parameter sets per row, zero differences; a name outside the table raises `err:script.unknown_command` with `details.name`; a command not enabled returns `false` and leaves the draft unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl.app_command_row,
        all(K, pxl_app_command_case,
            holds(pxl.document_of(script.app_command_after(R, K), document(K)) == pxl.document_of(cmd.after(state(K), script.mapped_command(R, K)), document(K)))))
    & all(N, pxl.unknown_command_name,
        holds(script.app_command_result(N) == Err("script.unknown_command"))).
evidence := [sampled(gen.AppCommandCase, 20), sampled(gen.UnknownCommandName, 100)].
```

#### AC-PXL-1007.2 — The registry is closed to permission and agent commands

- **Criterion:** A script that calls `app.command` with a name whose mapped command is in the namespace `permission` or `agent`, or is host-only, never reaches the command: the call raises `err:script.unknown_command` (no such name is in §5.3) and a direct attempt through the object API returns `err:script.permission_denied`; every other command the actor may issue is reachable. One case per excluded namespace and 20 generated reachable commands.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pxl.script_reachable_command_case,
        holds(script.command_reachable(C) == script.expected_reachable(C))).
evidence := exhaustive.
```

### REQ-PXL-1008 — Document objects

- **Statement:** The objects Sprite, Layer, Cel, Frame, Tag, Slice, Tileset, Tile, Palette, Selection and Properties provide every member of §5.4: reads return the draft's values (1-based frame numbers, opacity 0 to 255, durations in seconds), writes issue the command of the row, and an object whose target no longer exists reports `isValid = false` and raises `err:script.invalid_argument` on use.
- **Priority:** must

#### AC-PXL-1008.1 — Reads equal the document, writes equal the command

- **Criterion:** For 300 generated sprites and 20 generated assignments per writable member of §5.4, a read returns the value of the model field (frame numbers shifted by one, durations in seconds as `ms / 1000`), and a write leaves the draft equal to the mapped command's result; after a layer is deleted a held `Layer` object reports `isValid = false` and any use of it raises `err:script.invalid_argument`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_member_case,
        holds(script.member_read(K) == script.expected_member_value(K))
        & holds(pxl.document_of(script.member_write_after(K), document(K)) == pxl.document_of(cmd.after(state(K), script.member_write_command(K)), document(K)))).
evidence := sampled(gen.ScriptMemberCase, 300).
```

#### AC-PXL-1008.2 — Properties namespaces

- **Criterion:** `object.properties.k = v` sets a user property, `object.properties("publisher/name").k = v` an extension property of that key, `object.properties = {...}` replaces only user properties, each change is one history entry within the activation's entry, and reading an absent key returns `nil`; 200 of 200 generated cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_properties_case,
        holds(script.properties_after(K) == script.expected_properties(K))).
evidence := sampled(gen.PropertiesCase, 200).
```

### REQ-PXL-1009 — Image, Color and value objects; `cmd:cel.write_image`

- **Statement:** `Image` objects are script-local pixel buffers; only `cel.image = image`, `sprite:newCel(layer, frame, image, position)` and a tool command change a document, and the former two issue `cmd:cel.write_image`, which replaces the pixels and position of an image cel in the sprite's colour mode (linked cels re-homed), is refused for locked layers, tilemap cels and mode mismatches, and is one history entry. `Color` and `app.pixelColor` equal the colour values of `colour.md`.
- **Priority:** must

#### AC-PXL-1009.1 — Detached images change nothing

- **Criterion:** For 300 generated scripts that draw into `Image` objects (`drawPixel`, `drawImage`, `clear`, `flip`, `resize`) without assigning them to a cel, the documents are equal before and after. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_script_run_case,
        holds(script.assigns_no_cel(K))
        => holds(pxl.documents_hash(script.run_after(K)) == pxl.documents_hash(state(K)))).
evidence := sampled(gen.ImageOnlyScript, 300).
```

#### AC-PXL-1009.2 — Write refusals and result

- **Criterion:** A table of one row per error of `cmd:cel.write_image` returns the code and leaves the sprite equal; a success on 300 generated sprites leaves the cel with the written pixels and position, the other cels of its link group with their old pixels, and `INV-PXL-402` holding. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K)))
              => (image.cel_image(pxl.cel_at(cmd.after(state(K), command(K)), layer(command(K)), frame(command(K)))) == image(command(K))
                  and cel.links_valid(cmd.after(state(K), command(K)))))).
evidence := sampled(gen.CelWriteImage, 300).
```

#### AC-PXL-1009.3 — Pixel colour packing

- **Criterion:** For 1000 generated colour values, `app.pixelColor.rgba(r, g, b, a)` packs and `rgbaR`, `rgbaG`, `rgbaB`, `rgbaA` unpack the `Rgba8` value of `colour.md` exactly, and `graya`, `grayaV`, `grayaA` do the same for gray-alpha. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl.rgba8_value,
        holds(script.pixel_color_unpack(script.pixel_color_pack(C)) == C)).
evidence := sampled(gen.Rgba8Value, 1000).
```

### REQ-PXL-1010 — Dialog

- **Statement:** `Dialog` provides the creation options, every widget of §5.6 with its options and callbacks, `show`, `close`, `modify`, `repaint`, and `data`, `bounds`, `sizeHint` and `autofit`; a dialog is drawn with the design system's controls; `show{ wait = true }` suspends the activation until the dialog closes; each callback is its own activation (REQ-PXL-1001); `Dialog(...)` returns `nil` when no interface is available.
- **Priority:** must

#### AC-PXL-1010.1 — Widgets and data

- **Criterion:** For a generated dialog of 1 to 30 widgets covering each widget kind of §5.6 and each option, `dialog.data` after the widgets are set by the user equals the values keyed by `id`, `modify` changes exactly the named property, and closing the dialog from `onclick` returns control to the script. 100 of 100 generated dialogs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, script_dialog(widgets(1, 30), all_kinds)), fixture("script-dialog-every-widget", 1)].
do := [cmd("cmd:script.run"), set_each_widget_value(), click_button("ok")].
expect := [dialog_data_equals_widget_values == true, modify_changes_only_named_property == true, close_from_onclick_resumes_script == true, callbacks_are_separate_activations == true].
```

### REQ-PXL-1011 — Timer

- **Statement:** `Timer{ interval, ontick }` ticks on the application clock, queues at most one tick per timer, runs each tick as an activation when no other activation of the session runs, supports `start`, `stop`, `interval` and `isRunning`, and ends with its session.
- **Priority:** must

#### AC-PXL-1011.1 — Tick rules

- **Criterion:** In a replay with `cmd:app.tick` advancing the clock, a timer of interval 0.5 s started at t = 0 has `ontick` called once per elapsed interval, never twice for one late tick, never while another activation runs, stops after `stop()`, and does not tick after the session ended. 100 of 100 generated clock traces.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100, clock_trace(timer_interval(0.5), late_ticks, overlapping_activation))].
do := [cmd("cmd:script.run"), cmd("cmd:app.tick")].
expect := [ontick_calls_equal_elapsed_intervals == true, late_tick_called_once == true, no_overlap_with_running_activation == true, no_tick_after_stop == true, no_tick_after_session_end == true].
```

### REQ-PXL-1012 — Events

- **Statement:** `events:on` and `events:off` register and remove listeners on `app.events` and `sprite.events` with the events of §5.8; handlers run after the commit that caused them; `beforecommand` can cancel a command with `ev.stopPropagation()`; `fromUndo` is true for events raised by undo and redo.
- **Priority:** must

#### AC-PXL-1012.1 — Events follow commands

- **Criterion:** For 200 generated command sequences with listeners for every event of §5.8, each event fires once per matching command, in registration order, after the commit, with `fromUndo = true` exactly for the events of `cmd:history.undo` and `cmd:history.redo`; a `beforecommand` handler that calls `stopPropagation` makes the command return `err:script.command_cancelled` and change nothing. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, command_sequence_with_listeners(all_events))].
do := [register_listeners(), apply_sequence(), apply_undo_redo()].
expect := [each_event_once_per_matching_command == true, registration_order == true, fired_after_commit == true, fromUndo_only_for_undo_redo == true, cancelled_command_changes_nothing == true].
```

### REQ-PXL-1013 — Plugin: commands, menu groups, preferences and lifecycle

- **Statement:** An extension script receives a `Plugin` with `newCommand`, `newMenuGroup`, `newMenuSeparator`, `deleteCommand`, `preferences` (a table saved and restored per extension), `name`, `displayName`, `version`, `path`; `init(plugin)` runs when the extension is enabled and at start, `exit(plugin)` when it is disabled, uninstalled or the application quits; a registered command appears in its menu group, with its `onenabled` and `onchecked` state, in the keyboard-shortcut list and in the command palette, and runs as one activation; commands and groups of an extension are removed when it is disabled. `init` and every handler run in the Lua module of §1.1.
- **Priority:** must

#### AC-PXL-1013.1 — Registration and removal

- **Criterion:** With a fixture extension whose `init` registers one group, one separator and two commands (one with `onenabled`, one with `onchecked`), the menu holds them in registration order, disabling the extension removes them and calls `exit` once, enabling restores them, the command's chord can be bound and runs it, and `plugin.preferences` survives a restart. 20 of 20 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("plugin-extension-group-and-commands", 1)].
do := [cmd("cmd:extension.set_enabled"), open_menu(), bind_chord(), restart_application()].
expect := [menu_has_group_separator_commands_in_order == true, disable_removes_all == true, exit_called_once == true, chord_runs_command == true, preferences_survive_restart == true].
```

### REQ-PXL-1014 — Libraries that reach outside the document

- **Statement:** `app.fs`, `app.os`, `app.clipboard`, `io`, `os`, `WebSocket` and `json` provide the calls of §5.10; the pure calls (path text, `json`, `app.os`) work with no grant; every call that reads or writes a file, the clipboard, the network or starts a process is gated by the capabilities and the allowed set of §1.2 and §1.3 and, when refused, raises `err:script.permission_denied`.
- **Priority:** must

#### AC-PXL-1014.1 — Pure calls and `json`

- **Criterion:** For 500 generated path strings, `app.fs.fileName`, `filePath`, `fileExtension`, `fileTitle`, `filePathAndTitle`, `normalizePath` and `joinPath` give the results of the path rules of `platforms/` for the host, and for 500 generated JSON values `json.decode(json.encode(v))` equals `v` (maps with string keys, arrays, strings, numbers, booleans and null). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl.script_path_case,
        holds(script.fs_path_result(P) == script.expected_fs_path_result(P)))
    & all(V, pxl.json_value,
        holds(script.json_decode(script.json_encode(V)) == V)).
evidence := [sampled(gen.ScriptPathCase, 500), sampled(gen.JsonValue, 500)].
```

#### AC-PXL-1014.2 — The closed list

- **Criterion:** For each row of the table of §1.3: with no grant a script reads and writes the scripts folder, reads the extension's folder and writes none of it, reads and writes a picked file and no other; a path outside is refused with `capability == "files"`; `io.popen`, `os.execute` and `os.exit` are `nil`; `os.getenv("PATH")` is `nil`; `WebSocket` to a host without `network:<host>` is refused; any open document is reachable through `app.sprites`. 30 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("script-closed-list-probe", 1), host("native"), host("browser")].
do := [run_script("probe.lua")].
expect := [folder_rules_hold == true, outside_path_refused_files == true, process_calls_nil == true, getenv_nil == true, network_refused_without_grant == true, all_open_documents_reachable == true].
```

### REQ-PXL-1015 — CLI `--script` and `--script-param` and their exit codes

- **Statement:** `eidovra-headless script --script <file> [--script-param <name>=<value>]...` runs each script with `cmd:script.run` in the order given, prints the script's output to standard output, and exits with the code of §7 (precedence of `automation/cli.md` §3); the pixel editor spellings `--script` and `--script-param` are accepted as global options of the same subcommand; `--batch` is accepted.
- **Priority:** must

#### AC-PXL-1015.1 — Exit codes

- **Criterion:** One run per row of the exit table of §7 (success; file not found; malformed parameter; syntax error; runtime error; a refused command; a store write failure; SIGINT; a missing capability; an internal fault) returns the stated exit code and the stated `err:` code; with two failing scripts the run stops at the first and its code is the run's code. 100 of 100 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("cli-script-exit-table", 1), generated(100, script_run(one_row_of_exit_table))].
do := [run_cli("script --script f.lua --script-param a=1")].
expect := [exit_code == row_exit_code, error_code == row_error_code, stops_at_first_failing_script == true, stdout_has_print_lines == true].
```

### REQ-PXL-1016 — CLI `--shell`

- **Statement:** `eidovra-headless script --shell` reads chunks from standard input (a chunk ends at a line that completes a statement, or at a blank line in a multi-line chunk), runs each as one activation in one session that keeps its globals, prints returned values and errors, never ends the session on an error, and exits 0 at end of input; the engine is the Lua module of §1.1, and the session keeps one instance of it.
- **Priority:** must

#### AC-PXL-1016.1 — Chunks and state

- **Criterion:** A session fed 30 generated chunks (definitions, document changes, an error, a multi-line function) keeps the definitions across chunks, creates one history entry per document-changing chunk, prints an error for the failing chunk and runs the next one, and exits 0. 50 of 50 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(50, shell_input(chunks(30)))].
do := [run_cli("script --shell")].
expect := [definitions_persist == true, history_entries_per_changing_chunk == 1, error_printed_session_continues == true, exit_code == 0].
```

### REQ-PXL-1017 — Engine availability, API version and the conformance corpus

- **Statement:** Every build runs scripts in the Lua module of §1.1, whose bytes are the same on the native and the browser host and whose import list is exactly `eidovra.host_call` and `eidovra.tick`; the build passes a conformance corpus of scripts, one per row of §5, whose results are the results stated by the rows; `app.apiVersion` is 41 and the names are the pixel editor's with the deprecated aliases omitted (§1.4).
- **Priority:** must

#### AC-PXL-1017.1 — Corpus

- **Criterion:** A corpus holds at least one script per row of §5.1, §5.3, §5.4, §5.5, §5.6, §5.7, §5.8 and §5.9 (about 230 scripts), each with the expected document hash or output; on the native host and on the browser host every script passes with the same document hash or output. 100% of the corpus on each host.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("script-conformance-corpus", 1), host("native"), host("browser")].
reference := pixel-editor("1.3.18").
expect := [corpus_scripts_passing_native == corpus_scripts_total, corpus_scripts_passing_browser == corpus_scripts_total, results_equal_across_hosts == true].
```

#### AC-PXL-1017.2 — The API version and the names

- **Criterion:** `app.apiVersion` equals 41 in a script run on each host; `app.activeSprite`, `app.activeLayer`, `app.activeFrame`, `app.activeCel`, `app.activeImage`, `app.activeTag`, `app.activeTool` and `app.activeBrush` are `nil`; every member name of the tables of §5 is the pixel editor spelling (an inspection against the API pages). Zero differences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("script-api-names", 1), host("native"), host("browser")].
reference := pixel-editor("1.3.18").
expect := [api_version == 41, deprecated_aliases_nil == true, member_names_equal_pixel-editor == true].
```

#### AC-PXL-1017.3 — One artifact and a closed import list

- **Criterion:** The SHA-256 of `eidovra-lua.wasm` recorded in the build manifest equals the digest of the bytes the native host and the browser host load; the module's import section holds exactly the functions `eidovra.host_call` and `eidovra.tick`; a module whose digest differs stops start-up with `err:app.internal` and runs no script. 3 cases.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(script.module_digest(native_host()) == script.module_digest(browser_host())
        and script.module_digest(native_host()) == manifest.recorded_lua_module_digest()
        and script.module_imports() == ["eidovra.host_call", "eidovra.tick"]).
evidence := static("the build manifest, the import section of the Lua module and the bytes loaded by each host").
```

### REQ-PXL-1018 — Runs with no user interface

- **Statement:** In a run with no interface `app.isUIAvailable` is false, `Dialog` returns `nil`, `app.alert` returns `nil`, interface-only commands raise `err:script.ui_unavailable`, and every other call behaves as with an interface.
- **Priority:** must

#### AC-PXL-1018.1 — Headless behaviour

- **Criterion:** A script that prints `app.isUIAvailable`, the result of `Dialog("x")`, the result of `app.alert("x")` and the result of `app.command.Options()` in a headless run prints `false`, `nil`, `nil` and an `err:script.ui_unavailable` error, and a script of 50 document-changing calls gives the same document as the same script with a user interface. 100 of 100 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("script-headless-probe", 1), generated(100, script_run(document_changing_calls(50)))].
do := [run_cli("script --script probe.lua"), run_with_ui(), run_headless()].
expect := [printed_values == ["false", "nil", "nil", "script.ui_unavailable"], headless_document == ui_document].
```

### REQ-PXL-1019 — Abort and resource limits

- **Statement:** `cmd:script.abort`, `Escape` on the running overlay and SIGINT end the run with `err:script.aborted`; an activation that runs longer than `limit.script_run_ms_max`, uses more than `limit.script_memory_bytes_max` of engine memory or prints more than `limit.script_output_lines_max` lines ends with `err:script.limit_exceeded` and `details.limit`; every ended run changes no document (REQ-PXL-1002). The numbers are reversible; the enforcement is the memory maximum and the fuel counter of the Lua module (§1.1 item 5) and the set of limits is the Resources row of §1.3.
- **Priority:** must

#### AC-PXL-1019.1 — Ending a run

- **Criterion:** For 50 generated runs that loop forever, allocate without bound or print without end, the run ends with the stated code within the limit plus 1 second of the clock (the fuel counter calls `tick` at least every 1048576 units, so a loop is stopped on both hosts), memory growth beyond 8192 pages traps as `err:script.limit_exceeded` with `details.limit == "memory"`, and the documents are equal to their values before; `cmd:script.abort` on an unknown run returns `err:script.run_not_found`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(50, script_run(runaway_loop_or_allocation_or_output))].
do := [cmd("cmd:script.run"), cmd("cmd:script.abort")].
expect := [ended_with_limit_or_aborted_code == true, ended_within_limit_plus_1000_ms == true, documents_unchanged == true, abort_unknown_run_error == "script.run_not_found"].
```

## 9. Tests

### TEST-PXL-1000 — Verification of the binding rule
- **Verifies:** AC-PXL-1000.1, AC-PXL-1000.2
- **Method:** a static comparison of the tables of §5 with the registry, and a property test that applies the issued commands to the pre-run document with `cmd.apply`.

### TEST-PXL-1001 — Verification of the activation and its history entry
- **Verifies:** AC-PXL-1001.1, AC-PXL-1001.2, AC-PXL-1001.3
- **Method:** property test over generated runs with undo, a boundary test at 4096 and 4097 commands, and a replay of callbacks and transactions.

### TEST-PXL-1002 — Verification of failure behaviour
- **Verifies:** AC-PXL-1002.1, AC-PXL-1002.2
- **Method:** property test over failing runs with document hashes, and a unit test with and without `pcall`.

### TEST-PXL-1003 — Verification of authority
- **Verifies:** AC-PXL-1003.1, AC-PXL-1003.2, AC-PXL-1003.3, AC-PXL-1003.4
- **Method:** property test of issued commands against `authorize`, one refusal case per gated library row, a property test of grants (install, prompt, revoke, headless) and an exhaustive check of the exposure table.

### TEST-PXL-1004 — Verification of the Scripts menu and folder
- **Verifies:** AC-PXL-1004.1, AC-PXL-1004.2
- **Method:** property test over generated folders and a UI interaction test on both hosts.

### TEST-PXL-1005 — Verification of parameters
- **Verifies:** AC-PXL-1005.1
- **Method:** property test of the parameter parser.

### TEST-PXL-1006 — Verification of the app object
- **Verifies:** AC-PXL-1006.1, AC-PXL-1006.2
- **Method:** an inspection of the member lists, and a property test of `app.useTool` against the draw commands.

### TEST-PXL-1007 — Verification of app.command
- **Verifies:** AC-PXL-1007.1, AC-PXL-1007.2
- **Method:** property test, 20 parameter sets per row of §5.3, a test of unknown names and one case per excluded namespace.

### TEST-PXL-1008 — Verification of the document objects
- **Verifies:** AC-PXL-1008.1, AC-PXL-1008.2
- **Method:** property test of reads and writes per member, and a unit test of the properties namespaces.

### TEST-PXL-1009 — Verification of images and the cel write
- **Verifies:** AC-PXL-1009.1, AC-PXL-1009.2, AC-PXL-1009.3
- **Method:** property tests of detached images, of the write command with `INV-PXL-402`, and of the pixel packing.

### TEST-PXL-1010 — Verification of Dialog
- **Verifies:** AC-PXL-1010.1
- **Method:** UI interaction test with a dialog fixture that holds every widget kind.

### TEST-PXL-1011 — Verification of Timer
- **Verifies:** AC-PXL-1011.1
- **Method:** replay of clock traces through `cmd:app.tick`.

### TEST-PXL-1012 — Verification of Events
- **Verifies:** AC-PXL-1012.1
- **Method:** replay of command sequences with listeners.

### TEST-PXL-1013 — Verification of Plugin
- **Verifies:** AC-PXL-1013.1
- **Method:** integration test with the fixture extension.

### TEST-PXL-1014 — Verification of the libraries
- **Verifies:** AC-PXL-1014.1, AC-PXL-1014.2
- **Method:** property tests of path functions and the JSON round trip, and one case per row of the closed list of §1.3.

### TEST-PXL-1015 — Verification of the CLI flags
- **Verifies:** AC-PXL-1015.1
- **Method:** integration test, one run per exit row.

### TEST-PXL-1016 — Verification of the shell
- **Verifies:** AC-PXL-1016.1
- **Method:** integration test with scripted standard input.

### TEST-PXL-1017 — Verification of availability and the corpus
- **Verifies:** AC-PXL-1017.1, AC-PXL-1017.2, AC-PXL-1017.3
- **Method:** the conformance corpus run on the native and the browser host, an inspection of the names, and a static check of the module digest and import list.

### TEST-PXL-1018 — Verification of headless behaviour
- **Verifies:** AC-PXL-1018.1
- **Method:** integration test with a probe script and a document comparison.

### TEST-PXL-1019 — Verification of abort and limits
- **Verifies:** AC-PXL-1019.1
- **Method:** integration test of runaway scripts with a wall-clock bound.

## 10. Changes to other tables

| Owner file | Change |
|---|---|
| `architecture/contracts.md` §9.1 | the PXL row gains the namespaces `script` and `extension` |
| `automation/cli.md` §4.5 and §5 | the `script` subcommand; the rows of `--script`, `--script-param` and `--shell` (ADR-1244) |
| `mcp/agent-sessions.md` | `err:agent.unsupported_option` no longer names Lua |
| `frontend/application-shell/menus-file-edit-view-image-layer-select.md` §1 | the rows of §6 (requested from UI) |
| `structure/cels.md` | `CelCommand::WriteImage` and `cmd:cel.write_image` (§3.4), error rows |
| `architecture/effects-jobs.md` | `cmd:script.run` is a hosted command: the engine runs in the host between the command and its result, and calls of §5.10 use the adapters during the activation. Modelling it as a job-backed command (a job kind `ScriptRun` that completes through `cmd:effect.result`) is requested from ARCH; the criteria of this file hold for either modelling |
| `security/capabilities.md` | the namespaces `script` and `extension` get the rights `read.script`, `write.script`, `read.extension`, `write.extension` by the ordinary rule of §2 (`Namespace`); the script capabilities of §1.2 are not actor capabilities and are not in that file: they are `ScriptCapability` grants of the extension store and of the preference `scripts.grants` |
