# pixel editor parity, part D: preferences, multiple documents, undo and redo

Owner: PXL (part D). Identifiers: REQ-PXL-720..727 and TEST-PXL-720..727 for preferences (§2; the per-option table is in `classic/part-d-preferences.md`), REQ-PXL-740..773 and TEST-PXL-740..773 for documents and undo (§3, §4). Decisions: ADR-0498 (preference mapping and defaults), ADR-0499 (document set and undo policy). The parts of this file that mirror the command set of other owners are in their owners' files; this file states what part D requires of them.

Sources: the pixel editor preferences page (S-PREFS, https://www.pixel-editor.org/docs/preferences/, fetched 2026-12-07) gives the category and option names used in §2. The pixel editor documentation index lists the workspace and basics pages (S-BASICS, S-WORKFLOW), which were not fetched for this part. Document and undo behaviour in §3 and §4 is therefore an Eidovra definition, not a statement of pixel editor behaviour, and it is marked so in each row.

## 1. Owners of the state

| State | Owner | Persisted | Undoable |
|---|---|---|---|
| Preference values | UI (`Preferences`, contracts §9.2) | yes, the preferences file | no |
| Keymap | PXL part D (`Keymap`, `shortcuts/index.md`) | yes, in preferences | no |
| Open documents, tab order, titles, untitled indexes, active document | PXL type `OpenDocuments` (§3.1), stored in the session field `SessionState.tabs` (ARCH, requested by DEF-ARCH-R11-790) | no, except the list of recent files in preferences | no |
| Dirty flags | derived, never stored: `OpenDocument::is_dirty` (`architecture/state-model.md` §2, type OpenDocument) over `SessionState.documents` | no | no |
| Document content, history | PER (`UndoStack`, `Revision`, `Branch`) | yes | yes |
| Brush library | project (`ProjectState`), part A consumer | yes | yes (entries of the issuing document) |
| Clipboard | `ClipboardState` (part B), stored in the session field `SessionState.clipboard` (ARCH, requested by DEF-ARCH-R11-791); excluded from undo and from every document hash | no | no |

## 2. Preferences

### 2.1 Category mapping

Each row is one pixel editor category from S-PREFS, the Eidovra group that holds it, its owner, and the
status. The preference key is `prefs.<group>.<key>` in the UI preferences file.

| pixel editor category | Eidovra group | Owner | Options (pixel editor names) | Status |
|---|---|---|---|---|
| General | `general` | UI | user interface mode (one window, multi-window); light or dark; screen scaling (default 200 %); UI element scaling (default 100 %); language (default English); show menu bar (macOS only); show file dialog; show home tab at start; expand menu items on mouseover (default off); draw separation between palette entries; share crash data (default off) | specified; the macOS-only option exists only on macOS and is stored but inert elsewhere |
| Tablet | `tablet` | UI, PLAT | the tablet section (no named options on the page) | specified; pressure and pen-button settings are PLAT input (`navigation-picking.md` §4) |
| Files | `files` | PER, UI | default extensions; recent items; recover files options | specified; recent items limit 16 (decision, ADR-1150) |
| Color | `color` | RAS, PLAT | alpha and opacity ranges; colour management | specified (`classic-gaps/colour-management.md`; ICC handling in the core, the host supplies the monitor profile) |
| Alerts | `alerts` | UI | "don't show again" per alert | specified; stored per alert id |
| Editor | `editor` | UI | zoom with scroll wheel (default on); zoom from centre with wheel; zoom from centre with keys; show scroll bars; auto-scroll on edges; auto-fit on open (default off); preview straight line on Pencil; discard custom brush on eyedropper; downsampling (default bilinear mipmapping); right-click behaviour; Stabilizer and its factor (`classic-gaps/stabilizer.md`) | specified; zoom and pan are viewport state (UI) |
| Selection | `selection` | part B, UI | adjust opaque or transparent mode automatically; keep selection after delete; show selection edges when modified; allow moving selection edges; disable handles when modifiers pressed; move selection in Add mode; select a grid tile with double-click; snap to grid; force RotSprite on right angles; transform cels in selected layers or frames on timeline | specified; the behaviours belong to part B, the preference values are UI-stored |
| Timeline | `timeline` | part C, UI | show automatically; rewind on stop; default first frame; keep selection; select on click, shift-click, drag; drag and drop from edges | specified; the behaviours belong to part C |
| Cursors | `cursors` | UI | native mouse cursors; cursor scale; crosshair type; brush preview style and tile preview style (`classic-gaps/brush-cursor.md`); crosshair and brush edge colour | specified |
| Background | `background` | part C, UI | background for new documents; background for the active document (size, colours) | specified |
| Grid | `grid` | part C, UI | grid for new and for the active document (x, y, colour, opacity); visible pixel grid (colour, opacity) | specified; grid model is part C |
| Guides & Slices | `guides_slices` | part C, UI | layer edge colour; auto guides colour; default slice colour | specified |
| Undo | `undo` | PER, UI | undo limit; go to modified frame or layer; allow non-linear history; show undo tooltip | specified; §4 |
| Theme | `theme` | DS (design system) | font; mini font | specified; fonts are DS tokens (`ThemeTokens`) |
| Extensions | `extensions` | none | add, disable, uninstall, open folder | specified: the group runs `cmd:extension.*` and holds no preference keys (REQ-PXL-724, REQ-PXL-1023, ADR-1244) |
| pixel editor Format | `pixel-editor_format` | PXL part D | cel content format | specified; see §2.2 |
| Experimental | `experimental` | UI | no named options | specified as an empty group; feature flags are UI's |

### 2.2 pixel editor Format group

`prefs.pixel-editor_format.cel_content` has two values: `compressed` (default) and `raw`. `compressed`
writes every cel as cel type 2 (`formats/pxl-chunks.md` §5.3). `raw` writes type 0. The page gives
no description of the option, so the mapping and its default are decided here (ADR-0498). Linked
cels follow the layer flag, not this preference.

### 2.3 Defaults

Defaults that the pixel editor page states are copied; the rest are Eidovra decisions, marked.

| Key | Default | Basis |
|---|---|---|
| `general.screen_scaling` | 200 % | S-PREFS |
| `general.ui_scaling` | 100 % | S-PREFS |
| `general.language` | English | S-PREFS |
| `general.expand_menu_on_hover` | off | S-PREFS |
| `general.share_crash_data` | off | S-PREFS |
| `editor.zoom_with_wheel` | on | S-PREFS |
| `editor.auto_fit_on_open` | off | S-PREFS |
| `editor.downsampling` | bilinear mipmapping | S-PREFS |
| `editor.preview_straight_line` | on | S-PREFS (ADR-1245) |
| `undo.limit` | 100 | decision (not on the page) |
| `undo.go_to_modified` | off | decision |
| `undo.non_linear` | off | decision (linear is the common model) |
| `undo.show_tooltip` | on | decision |
| `files.recent_limit` | 16 | decision (ADR-1150) |
| `files.closed_retention_min` | 15 | decision (ADR-1150; equals the documented Data Recovery default) |
| `files.recover_interval_s` | 60 | decision (`part-d-preferences.md` §1.3; pixel editor documents 2 minutes) |
| `pixel-editor_format.cel_content` | `compressed` | decision |

### 2.4 Requirements

### REQ-PXL-720 — Category coverage

- **Statement:** Every category of the pixel editor preferences page has a row in §2.1, and every row has an owner and a status. Reset is an operation on the groups of §2.1 and is specified by REQ-PXL-722.
- **Priority:** must

#### AC-PXL-720.1 — Complete mapping

- **Criterion:** The set of 17 categories named on the fetched page equals the set of Eidovra groups in §2.1 with the pixel editor name (set equality), with zero rows lacking owner or status. Reset is not a category: it is an operation on each group (REQ-PXL-722), so it has no row.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["take the 17 categories named on the fetched page", "compare the set of categories with the set of Eidovra groups of section 2.1 by pixel editor name", "check that every row has an owner and a status"].
expect := [categories_on_page == groups_of_section_2_1, rows_lacking_owner_or_status == 0].
```

### REQ-PXL-721 — Defaults

- **Statement:** Every key in §2.3 has the default stated there when the preference file is absent.
- **Priority:** must

#### AC-PXL-721.1 — Fresh profile

- **Criterion:** On 100 fresh profiles, every key of §2.3 reads its default. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, pxl_fresh_profile_case, all(K, pxl_preference_key,
        holds(pxl.preference(state(P), K) == map.get(pxl.preference_table(), K)))).
evidence := sampled(gen.FreshProfile, 100).
```

### REQ-PXL-722 — Reset

- **Statement:** Reset of a group restores exactly the defaults of §2.3 for that group and changes no other group.
- **Priority:** must

#### AC-PXL-722.1 — Scoped reset

- **Criterion:** For 200 generated preference sets, reset of each group yields the defaults for that group and the other groups' values are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_preference_set_case, all(G, pxl_preference_group, all(K, pxl_preference_key,
        (holds(array.any(pxl.group_keys(G), Same(K)))
         => holds(pxl.preference(pxl.reset_group(state(P), G), K) == map.get(pxl.preference_table(), K)))
        & (holds((\+ array.any(pxl.group_keys(G), Same(K))))
           => holds(pxl.preference(pxl.reset_group(state(P), G), K) == pxl.preference(state(P), K)))))).
evidence := sampled(gen.PreferenceSet, 200).
```

### REQ-PXL-723 — Preferences never change documents

- **Statement:** A preference change changes no document, and no history entry is created.
- **Priority:** must

#### AC-PXL-723.1 — No document change

- **Criterion:** For 500 generated preference changes, the document hash and the undo history length before and after are equal. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case, all(D, id(document),
        holds(map.has(documents(session(state(K))), D))
        => holds(document.object_hash(document_of(cmd.after(state(K), command(K)), D)) == document.object_hash(document_of(state(K), D))
                 and history.length(cmd.after(state(K), command(K)), D) == history.length(state(K), D)))).
evidence := sampled(gen.PreferenceChange, 500).
```

### REQ-PXL-724 — Extensions group

- **Statement:** The Extensions group offers add, disable, enable, uninstall and open-folder, each by the command of `classic-gaps/extensions.md` §3.3 (`cmd:extension.install`, `cmd:extension.set_enabled`, `cmd:extension.uninstall`, `cmd:extension.open_folder`), and holds no preference key; `cmd:prefs.set` addressed to a key of the group is refused with `err:prefs.value_out_of_range` (ADR-1244).
- **Priority:** must

#### AC-PXL-724.1 — No preference keys

- **Criterion:** For 100 generated `cmd:prefs.set` commands that address a key of the group `extensions`, each is refused with `err:prefs.value_out_of_range` and no preference or extension state changes. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("prefs.value_out_of_range"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K)))).
evidence := sampled(gen.ExtensionsGroupCommand, 100).
```

### REQ-PXL-725 — Cel content format

- **Statement:** `pixel-editor_format.cel_content` selects the cel type of §2.2 for export.
- **Priority:** must

#### AC-PXL-725.1 — Cel types

- **Criterion:** For 200 sprites exported with each value, every cel's type equals §2.2 (type 2 for compressed, type 0 for raw, linked cels only where the layer flag applies). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_export_cel_case,
        all(E, cel, holds(array.any(pxl.exported_cels(C), Same(E)))
            => holds(pxl.exported_cel_type(C, E) == pxl.expected_cel_type(C, E)))).
evidence := sampled(gen.SpriteExport, 200).
```

### REQ-PXL-726 — Keymap storage

- **Statement:** Keymap changes are stored as the file of `shortcuts/index.md` §4 and take effect without restart.
- **Priority:** must

#### AC-PXL-726.1 — Effective after save

- **Criterion:** For 200 generated keymap edits, the resolution of 1,000 key events after each edit equals the new effective keymap. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "keymap edits")].
do := ["apply the keymap edit", "resolve 1000 key events"].
expect := [resolved_commands == commands_of_new_effective_keymap, mismatches == 0].
```

## 3. Multiple open documents

### 3.1 The document set

#### type:DocumentTab

- **Owner:** PXL (it defines the content of the tab list; ARCH owns only the field `SessionState.tabs: OpenDocuments` that stores it, and `SessionState.documents` keeps the per-document `OpenDocument` records, one per tab: the key set of `documents` equals the set of `tabs[i].document`)

```rust
/// One tab of the document set. Stored in SessionState.tabs (ARCH); never in a document.
pub struct DocumentTab {
    pub document: Id<Document>,
    pub title: SmolStr,              // file name, or "Untitled-N" (§3.3)
    pub untitled_index: Option<u32>, // N of Untitled-N, None once saved
}

/// Session view of the document set. Order is tab order.
pub struct OpenDocuments {
    pub tabs: Vec<DocumentTab>,      // at most MAX_OPEN_DOCUMENTS
    pub active: Option<Id<Document>>, // the one active document; SessionState carries no second active-document field
}

pub const MAX_OPEN_DOCUMENTS: usize = 64;       // decision
```

A tab has no `dirty` member. The dirty flag of a tab is `OpenDocument::is_dirty` of `SessionState.documents[tab.document]`, computed on read (REQ-PXL-745), so it cannot disagree with PER's head and saved revisions.

### 3.2 Rules

| Rule | Statement |
|---|---|
| Tab order | New and opened documents are appended. Closing removes the tab; the order of the others is kept. |
| Activation | Activating a tab sets `active`; it changes no document and creates no history entry. |
| Targeting | Commands carry the target document id. The core has no implicit "active document": the UI resolves the active tab to an id before it builds the envelope, and an agent names the id. |
| Scratch project | Each session has one scratch project, created at session start. It owns every untitled document until that document is saved into a project. Commands that need a project (`cmd:sprite.import`, `cmd:sheet.import`) name it explicitly; a new untitled document uses the scratch project. |
| Limit | Opening or creating a 65th document is refused by PER with `err:document.too_many_open` (PER's code; decision: the limit is 64). |
| Shared session state | Tool settings, colour state (foreground, background) and the clipboard are session-wide, so a copy in one document pastes into another. |
| Project state | The brush library and the palettes in the project's shared libraries are shared by the documents of one project. A sprite's own palette is in the document. |
| Dirty | A document is dirty when its head revision is not the saved revision. Closing a dirty document without `confirmed` returns `err:document.unsaved_changes` (PER). The UI confirms and resubmits with `confirmed` true, which discards the unsaved edits (`persistence/closed-documents.md`). |
| Recent files | Each save or open adds the path to the recent list (preferences `files.recent_limit`, §2.3); the list is preference data and carries no content. |

### 3.3 Untitled names

- A new unsaved document is named `Untitled-N`, where `N` is one greater than the largest `N` used
  in the session so far, starting at 1. A number is never reused in one session, even after the
  document closes (ADR-0499). Because no number is reused, two open tabs never share a title, including
  a saved tab and an untitled one.
- The uniqueness rule is session-wide, which is stricter than "unique among untitled tabs"; the stricter
  form is the one ADR-0499 accepted, so it is kept.
- Saving a new document gives it the file name and clears `untitled_index`.

### 3.4 Requirements

### REQ-PXL-740 — Tab order and activation

- **Statement:** Tab order is the order of `SessionState.tabs.tabs` and the active document is `SessionState.tabs.active`; both follow §3.2 and change no document.
- **Priority:** must

#### AC-PXL-740.1 — Order

- **Criterion:** For 1,000 generated sequences of open, close and activate, the tab order equals the reference list, and the active document equals the reference. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(array.map(tabs(tabs(session(pxl.run(state(Q), commands(Q))))), T => document(T)) == pxl.reference_tab_order(Q)
              and active(tabs(session(pxl.run(state(Q), commands(Q))))) == pxl.reference_active(Q))).
evidence := sampled(gen.TabSequence, 1000).
```

### REQ-PXL-741 — Untitled names

- **Statement:** The title and the untitled index of a tab are the fields `DocumentTab.title` and `DocumentTab.untitled_index` of `SessionState.tabs`, and follow §3.3.
- **Priority:** must

#### AC-PXL-741.1 — Sequence

- **Criterion:** For 500 generated sessions of create, save and close, every name equals the rule of §3.3 and no two open tabs share a title. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(pxl.untitled_indexes_created(Q) == array.tabulate(array.len(pxl.untitled_indexes_created(Q)), I => I + 1))
        & all(J, int, holds(0 =< J and J =< array.len(commands(Q)))
            => holds((\+ array.has_repeat(array.map(tabs(tabs(session(pxl.run(state(Q), array.take(commands(Q), J))))), T => title(T))))))).
evidence := sampled(gen.CreateSaveCloseSession, 500).
```

### REQ-PXL-742 — Document limit

- **Statement:** The 65th open document is refused with PER's code, and no state changes.
- **Priority:** must

#### AC-PXL-742.1 — Refusal

- **Criterion:** For 100 generated sessions reaching 64 documents, the 65th open returns `err:document.too_many_open` and the tab list is unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("document.too_many_open")
              and tabs(tabs(session(cmd.after(state(K), command(K))))) == tabs(tabs(session(state(K)))))).
evidence := sampled(gen.SixtyFourDocumentSession, 100).
```

### REQ-PXL-743 — Explicit targeting

- **Statement:** Every document command names its target document; no command reads an implicit active document.
- **Priority:** must

#### AC-PXL-743.1 — No implicit target

- **Criterion:** A static check over the command registry finds zero document commands whose payload lacks a document id. Zero findings.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, pxl_registered_command,
        holds(pxl.is_document_command(C)) => holds(pxl.payload_has_field(C, "document"))).
evidence := static("the command registry, static check over document commands").
```

### REQ-PXL-744 — Shared session state

- **Statement:** Tool settings (`SessionState.tool_settings`), colour (`SessionState.colour`) and the clipboard (`SessionState.clipboard`) are visible to every document of the session; the clipboard is in no undo entry and in no document hash.
- **Priority:** must

#### AC-PXL-744.1 — Cross-document paste

- **Criterion:** For 500 generated copy in document A and paste in document B sequences, the pasted pixels equal the copied pixels and the session colour is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_cross_paste_case,
        holds(pxl.pasted_pixels(P) == pxl.copied_pixels(P)
              and colour.state(pxl.run(state(P), commands(P))) == colour.state(state(P)))).
evidence := sampled(gen.CrossDocumentPaste, 500).
```

### REQ-PXL-745 — Dirty state

- **Statement:** Dirty is not a stored field: it is `OpenDocument::is_dirty` over `SessionState.documents` (head revision differs from `saved_at`, the rule of §3.2), and closing a dirty document needs `confirmed`.
- **Priority:** must

#### AC-PXL-745.1 — Dirty rule

- **Criterion:** For 1,000 generated edit and save sequences, the dirty flag equals (head ≠ saved revision). Zero differences; a close without `confirmed` on a dirty document returns `err:document.unsaved_changes` in 100 of 100 cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case, all(D, id(document), holds(map.has(documents(session(pxl.run(state(Q), commands(Q)))), D))
        => holds(document_is_dirty(pxl.run(state(Q), commands(Q)), D) == (pxl.head_revision(pxl.run(state(Q), commands(Q)), D) \== pxl.saved_revision(pxl.run(state(Q), commands(Q)), D)))))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("document.unsaved_changes"))).
evidence := [sampled(gen.EditSaveSequence, 1000), sampled(gen.DirtyDocumentClose, 100)].
```

### REQ-PXL-746 — Project-shared libraries

- **Statement:** Brush and project palettes are shared by the documents of a project, and sprite palettes are not.
- **Priority:** must

#### AC-PXL-746.1 — Sharing

- **Criterion:** For 500 generated projects with two documents, a brush created in one is listed in the other, and a sprite palette change in one leaves the other unchanged. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, pxl_two_document_case,
        holds(array.any(pxl.listed_brushes(cmd.after(state(P), brush_command(P)), other(P)), Same(pxl.created_brush(P)))
              and palette(sprite_of(cmd.after(state(P), palette_command(P)), other(P), other_sprite(P)))
                  == palette(sprite_of(state(P), other(P), other_sprite(P))))).
evidence := sampled(gen.TwoDocumentProject, 500).
```

## 4. Undo and redo

### 4.1 Operation classes

Every command belongs to one class. The class decides whether it creates a history entry.

#### type:UndoClass

- **Owner:** PXL

```rust
pub enum UndoClass {
    /// One history entry per command. Pixel and structure edits.
    Edit,
    /// One entry for the whole transaction (Command::Transaction, contracts §4).
    Transaction,
    /// No entry. Changes session or project-library state only, or no state at all.
    NoEntry,
}
```

| Operation | Class | Entry label (command label) | Notes |
|---|---|---|---|
| Stroke, fill, gradient (`draw.*`) | Edit | "Stroke", "Fill", "Gradient" | ADR-0450 of part A |
| Brush library create, recolour, delete (`brush.*`) | Edit | "New Brush", "Recolour Brush", "Delete Brush" | recorded in the issuing document's history |
| Selection and mask (`mask.*`, part B) | Edit | "Select", "Deselect", "Move Selection" and the other part B labels | selection changes are document changes in Eidovra |
| Clipboard paste and cut | Edit | "Paste", "Cut" | copy is NoEntry |
| Layer, cel, frame, tag, slice, tileset, tilemap structure (part C) | Edit | the part C label | |
| Palette edits (`palette.*`, owned by RAS, `raster/palette.md`) | Edit | "Palette" | RAS's commands, classed here by the default rule of §4.1 |
| Colour mode change | Edit | "Color Mode" | |
| Multiple commands in one transaction | Transaction | the transaction label | one entry, atomic (contracts §4) |
| Tool select, tool settings (`tool.*`) | NoEntry | none | session state |
| Colour set, swap, reset (`color.*`) | NoEntry | none | session state |
| Object selection (`selection.*`) | NoEntry | none | session state, not a mask |
| Zoom, pan, view, onion skin toggles | NoEntry | none | viewport and session |
| Activate tab, open, close, save, save as | NoEntry | none | PER lifecycle, not undoable |
| Export, sheet export | NoEntry | none | no document change |
| Import (new document) | NoEntry | none | creates a document |
| Preferences, keymap | NoEntry | none | REQ-PXL-723 |
| Undo, redo | NoEntry | none | moves the cursor, creates no entry |
| Layer visibility | Edit | "Layer Visibility" | a document change (saved in the file) |
| Layer properties (name, opacity, blend mode, flags) | Edit | "Layer Properties" | |
| Canvas size | Edit | "Canvas Size" | |
| Colour profile | Edit | "Color Profile" | |
| Pixel ratio | Edit | "Pixel Ratio" | |
| Grid and guide edits | Edit | "Grid", "Guide" | |
| User data edits (text, colour, properties) | Edit | "User Data" | |
| Palette loaded from a file | Edit | "Palette" | |
| Tilemap and tileset property edits | Edit | "Tileset", "Tilemap" | |
| Document rename | NoEntry | none | metadata of the tab, not content (ADR-0499) |

Default class rule: any command that changes document content and is not listed in the table is `Edit`,
so a new document-changing command cannot silently skip the history. Operations that do not change
document content are NoEntry. Save does not clear history (§4.2).

### 4.2 Behaviour

| Rule | Statement |
|---|---|
| Cursor | Each document has a cursor into its history. Undo moves it back one entry; redo moves it forward one. |
| Exact state | Undo restores the exact document state before the entry (the content-addressed root of PER, contracts §15). Redo restores the exact state after it. Redo does not replay the command, so it is O(1) in content. |
| New edit after undo | In linear mode (default), a new edit discards the redo entries of the current branch. In non-linear mode, the discarded entries are kept on a PER branch (§4.4). |
| Save | Saving does not clear history. The dirty flag follows §3.2. |
| Limit | At most `undo.limit` entries are kept (default 100, §2.3), counted across all branches of §4.4 together. Beyond that the oldest entry on the cursor's path is dropped first; the dropped entry cannot be undone, and PER releases the objects only it referenced. |
| Per document | Each document has its own history. Undo acts on the active document only. |
| Affected targets | Each entry records the set of layers and frames it changed (`AffectedRefs`, PER). |

#### type:AffectedRefs

- **Owner:** PXL

```rust
/// Recorded per history entry by PER. Names only what the entry changed.
/// `layers` is in depth-first order, bottom to top within each level, each layer once;
/// `frames` is ascending with no duplicates; `cels` is sorted by layer order then frame.
pub struct AffectedRefs {
    pub layers: Vec<Id<Layer>>,
    pub frames: Vec<u32>,
    pub cels: Vec<(Id<Layer>, u32)>,
}
```

The canonical encoding of `AffectedRefs` is its three fields in declaration order (`data-model/serialization.md` §2, struct row): `layers` as a list of ids, `frames` as a list of varints, `cels` as a list of pairs, each id then varint (WG-6781).

```noema affected_refs.encoding
def affected_refs.bytes :: affected_refs -> array(u8).
affected_refs.bytes(A) :=
    canon.join([ canon.list(array.map(affected.layer_bytes, layers(A))),
                 canon.list(array.map(affected.frame_bytes, frames(A))),
                 canon.list(array.map(affected.cel_bytes, cels(A))) ]).

def affected.layer_bytes :: id(layer) -> array(u8).
affected.layer_bytes(L) := canon.id(L).

def affected.frame_bytes :: u32 -> array(u8).
affected.frame_bytes(F) := canon.varint(F).

def affected.cel_bytes :: (id(layer), u32) -> array(u8).
affected.cel_bytes(P) := canon.join([ canon.id(fst(P)), canon.varint(snd(P)) ]).
```

### 4.3 Undo history panel

- The panel lists the entries of the active document from oldest to newest, each with its label
  and its time (metadata only, contracts §8).
- The current cursor position is marked. Clicking an entry moves the cursor to it, by repeated
  undo or redo with each step applied once.
- In linear mode the panel shows one path. In non-linear mode it shows the branches of §4.4.
- Panel commands are PER's `history.*` commands; the panel contains no domain logic (contracts §2 rule 9).

### 4.4 Non-linear history

With `undo.non_linear` on, an edit made after an undo starts a new PER branch from the cursor, and
the previous redo path is kept as its sibling branch. The panel shows both. Undo follows the
branch the cursor is on. Choosing an entry of the other branch switches the branch. No entry is
ever lost in non-linear mode while the limit of §4.2 is not reached.

### 4.5 Go to modified and tooltip

- With `undo.go_to_modified` on, after undo or redo the UI selects the first layer and frame of
  `AffectedRefs` (layer first, then the lowest frame). Default off.
- With `undo.show_tooltip` on, hovering the undo or redo control shows the label of the entry it
  would undo or redo.

### 4.6 Requirements

### REQ-PXL-760 — One entry per document-changing command

- **Statement:** Each Edit command creates exactly one history entry, and each Transaction creates one entry for all its commands.
- **Priority:** must

#### AC-PXL-760.1 — Entry count

- **Criterion:** For 2,000 generated command sequences mixing Edit, Transaction and NoEntry commands, the history length increases by exactly the number of Edit commands plus the number of Transactions. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(history.length(pxl.run(state(Q), commands(Q)), document(Q)) == history.length(state(Q), document(Q))
              + array.count(commands(Q), X => pxl.command_class(X) == Some(Edit()))
              + array.count(commands(Q), X => pxl.command_class(X) == Some(Transaction())))).
evidence := sampled(gen.MixedCommandSequence, 2000).
```

#### AC-PXL-760.2 — Every registered command has a class

- **Criterion:** Every command identifier registered under the namespaces `cmd:sprite.`, `cmd:layer.`, `cmd:cel.`, `cmd:frame.`, `cmd:tag.`, `cmd:slice.`, `cmd:tileset.`, `cmd:palette.` and `cmd:document.` has a class in the rules of §4.1: either a row of its operation group in the table, or the default class `Edit` by the default rule of §4.1 when it changes document content. For each such command, the class is one of `Edit`, `Transaction` or `NoEntry`, and every command that changes document content is `Edit` or `Transaction`. Zero registered commands without a class and zero document-changing commands classed `NoEntry`, checked against the command registry.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, pxl_registered_command,
        holds(pxl.in_class_namespace(C))
        => (holds(option.is_some(pxl.command_class(C))
                  and (option.value(pxl.command_class(C)) == Edit() or option.value(pxl.command_class(C)) == Transaction()
                       or option.value(pxl.command_class(C)) == NoEntry()))
            & (holds(pxl.changes_document_content(C))
               => holds(option.value(pxl.command_class(C)) == Edit() or option.value(pxl.command_class(C)) == Transaction())))).
evidence := static("the command registry, checked against the class rules of section 4.1").
```

### REQ-PXL-761 — No entry for non-document commands

- **Statement:** NoEntry commands in §4.1 create no entry and change no document content.
- **Priority:** must

#### AC-PXL-761.1 — Document hash

- **Criterion:** For 2,000 generated NoEntry sequences, the document content hash and the history length are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(document.object_hash(document_of(pxl.run(state(Q), commands(Q)), document(Q))) == document.object_hash(document_of(state(Q), document(Q))) and history.length(pxl.run(state(Q), commands(Q)), document(Q)) == history.length(state(Q), document(Q)))).
evidence := sampled(gen.NoEntrySequence, 2000).
```

### REQ-PXL-762 — Exact undo and redo

- **Statement:** Undo and redo restore the exact before and after states of §4.2.
- **Priority:** must

#### AC-PXL-762.1 — Identity

- **Criterion:** For 10,000 generated edit sequences of up to 50 commands, undoing all and redoing all reproduces each intermediate state hash exactly. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case, all(J, int,
        holds(0 =< J and J =< array.len(commands(Q)))
        => holds(document.object_hash(document_of(pxl.redo_n(pxl.undo_n(pxl.run(state(Q), commands(Q)), document(Q), array.len(commands(Q))), document(Q), J), document(Q))) == document.object_hash(document_of(pxl.run(state(Q), array.take(commands(Q), J)), document(Q)))))).
evidence := sampled(gen.EditSequence, 10000).
```

### REQ-PXL-763 — Linear discard

- **Statement:** In linear mode a new edit after undo discards the redo entries.
- **Priority:** must

#### AC-PXL-763.1 — Discard

- **Criterion:** For 1,000 generated sequences with undo followed by an edit, the redo count after the edit is zero. Zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_undo_then_edit_case,
        holds(pxl.redo_depth(pxl.after_undo_then_edit(Q), document(Q)) == 0)).
evidence := sampled(gen.UndoThenEdit, 1000).
```

### REQ-PXL-764 — Limit

- **Statement:** At most `undo.limit` entries are kept and the oldest are dropped first.
- **Priority:** must

#### AC-PXL-764.1 — Limit enforcement

- **Criterion:** For 500 generated sessions with limits 1 to 200 and 1,000 edits, the history length never exceeds the limit and the retained entries are the newest. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_limited_session_case, all(J, int,
        holds(0 =< J and J =< array.len(commands(Q)))
        => holds(history.length(pxl.run(state(Q), array.take(commands(Q), J)), document(Q)) =< history_limit(Q)
                 and pxl.history_entries(pxl.run(state(Q), array.take(commands(Q), J)), document(Q)) == array.take(pxl.newest_first(pxl.entries_created(Q, J)), history_limit(Q))))).
evidence := sampled(gen.LimitedSession, 500).
```

### REQ-PXL-765 — Save keeps history

- **Statement:** Saving does not change the history length or cursor.
- **Priority:** must

#### AC-PXL-765.1 — Save

- **Criterion:** For 500 generated edit and save sequences, the history length and cursor before and after each save are equal. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case, all(J, int,
        holds(0 =< J and J < array.len(commands(Q)) and pxl.is_save(array.at(commands(Q), J)))
        => holds(history.length(pxl.run(state(Q), array.take(commands(Q), J + 1)), document(Q)) == history.length(pxl.run(state(Q), array.take(commands(Q), J)), document(Q))
                 and pxl.history_cursor(pxl.run(state(Q), array.take(commands(Q), J + 1)), document(Q)) == pxl.history_cursor(pxl.run(state(Q), array.take(commands(Q), J)), document(Q))))).
evidence := sampled(gen.EditSaveSequence, 500).
```

### REQ-PXL-766 — Per-document history

- **Statement:** Undo in one document never changes another document's history.
- **Priority:** must

#### AC-PXL-766.1 — Isolation

- **Criterion:** For 500 generated two-document sequences, the history of the document not targeted by an undo is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_two_document_history_case,
        holds(pxl.history_entries(cmd.next(cmd:history.undo(document(Q), actor(Q), state(Q))), other(Q)) == pxl.history_entries(state(Q), other(Q)))).
evidence := sampled(gen.TwoDocumentHistory, 500).
```

### REQ-PXL-767 — History panel order and cursor

- **Statement:** The panel lists entries oldest to newest with the cursor marked, and jumping to an entry applies undo or redo once per step.
- **Priority:** must

#### AC-PXL-767.1 — Jump

- **Criterion:** For 1,000 generated jumps, the document state after the jump equals the state recorded at that entry. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, "history jumps")].
do := ["jump to the history entry"].
expect := [document_state_after_jump == recorded_state_at_entry, mismatches == 0].
```

### REQ-PXL-768 — Undo creates no entry

- **Statement:** Undo and redo create no history entry.
- **Priority:** must

#### AC-PXL-768.1 — Length

- **Criterion:** For 1,000 generated undo and redo sequences, the history length is unchanged by each undo or redo. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case, all(J, int,
        holds(0 =< J and J < array.len(commands(Q)))
        => holds(history.length(pxl.run(state(Q), array.take(commands(Q), J + 1)), document(Q)) == history.length(pxl.run(state(Q), array.take(commands(Q), J)), document(Q))))).
evidence := sampled(gen.UndoRedoSequence, 1000).
```

### REQ-PXL-770 — Non-linear branches

- **Statement:** With non-linear history on, an edit after undo keeps the former redo path as a branch, and no entry is lost below the limit.
- **Priority:** should

#### AC-PXL-770.1 — No loss

- **Criterion:** For 500 generated non-linear sequences below the limit, every created entry remains reachable through the panel's branches. Zero lost entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_non_linear_case,
        holds(array.len(pxl.entries_created(Q, array.len(commands(Q)))) =< history_limit(Q))
        => holds(array.all(pxl.entries_created(Q, array.len(commands(Q))), E => array.any(pxl.reachable_entries(pxl.run(state(Q), commands(Q)), document(Q)), Same(E))))).
evidence := sampled(gen.NonLinearSequence, 500).
```

### REQ-PXL-771 — Non-linear default

- **Statement:** Non-linear history is off by default.
- **Priority:** must

#### AC-PXL-771.1 — Default

- **Criterion:** On 100 fresh profiles, `undo.non_linear` is off and edits after undo discard redo entries. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, pxl_undo_then_edit_case,
        holds(pxl.preference(state(Q), "undo.non_linear") == false
              and pxl.redo_depth(pxl.after_undo_then_edit(Q), document(Q)) == 0)).
evidence := sampled(gen.FreshProfile, 100).
```

### REQ-PXL-772 — Go to modified

- **Statement:** With the option on, undo and redo select the first affected layer and frame of §4.5.
- **Priority:** should

#### AC-PXL-772.1 — Selection

- **Criterion:** For 1,000 generated undo steps with non-empty `AffectedRefs`, the selected layer and frame equal the rule of §4.5. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, "undo steps with non-empty AffectedRefs")].
do := ["undo the step"].
expect := [selected_layer_after_undo == layer_of_rule_4_5, selected_frame_after_undo == frame_of_rule_4_5, mismatches == 0].
```

### REQ-PXL-773 — Undo tooltip

- **Statement:** With the option on, the control shows the label of the entry it would undo or redo.
- **Priority:** should

#### AC-PXL-773.1 — Label

- **Criterion:** For 500 generated histories, the tooltip text equals the entry label of §4.1 at the cursor. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(500, "histories")].
do := ["hover the history entry at the cursor"].
expect := [tooltip_text == entry_label_of_4_1_at_cursor, mismatches == 0].
```

## 5. Testing

### TEST-PXL-720 — Verification of AC-PXL-720.1
- **Verifies:** AC-PXL-720.1
- **Method:** inspection against the fetched page.

### TEST-PXL-721 — Verification of AC-PXL-721.1
- **Verifies:** AC-PXL-721.1
- **Method:** unit test on fresh profiles.

### TEST-PXL-722 — Verification of AC-PXL-722.1
- **Verifies:** AC-PXL-722.1
- **Method:** property test on group resets.

### TEST-PXL-723 — Verification of AC-PXL-723.1
- **Verifies:** AC-PXL-723.1
- **Method:** property test with document hash comparison.

### TEST-PXL-724 — Verification of AC-PXL-724.1
- **Verifies:** AC-PXL-724.1
- **Method:** unit tests on refusals of keys in the group.

### TEST-PXL-725 — Verification of AC-PXL-725.1
- **Verifies:** AC-PXL-725.1
- **Method:** unit tests on exported cel types.

### TEST-PXL-726 — Verification of AC-PXL-726.1
- **Verifies:** AC-PXL-726.1
- **Method:** ui-interaction scripts.

### TEST-PXL-740 — Verification of AC-PXL-740.1
- **Verifies:** AC-PXL-740.1
- **Method:** property test on tab sequences.

### TEST-PXL-741 — Verification of AC-PXL-741.1
- **Verifies:** AC-PXL-741.1
- **Method:** property test on naming sessions.

### TEST-PXL-742 — Verification of AC-PXL-742.1
- **Verifies:** AC-PXL-742.1
- **Method:** unit test at the limit.

### TEST-PXL-743 — Verification of AC-PXL-743.1
- **Verifies:** AC-PXL-743.1
- **Method:** static check of the command registry.

### TEST-PXL-744 — Verification of AC-PXL-744.1
- **Verifies:** AC-PXL-744.1
- **Method:** property test on cross-document copy and paste.

### TEST-PXL-745 — Verification of AC-PXL-745.1
- **Verifies:** AC-PXL-745.1
- **Method:** property test on the dirty rule.

### TEST-PXL-746 — Verification of AC-PXL-746.1
- **Verifies:** AC-PXL-746.1
- **Method:** unit test on project sharing.

### TEST-PXL-760 — Verification of AC-PXL-760.1 and AC-PXL-760.2
- **Verifies:** AC-PXL-760.1, AC-PXL-760.2
- **Method:** property test on entry counts; static check of the command registry against the class table.

### TEST-PXL-761 — Verification of AC-PXL-761.1
- **Verifies:** AC-PXL-761.1
- **Method:** property test on document hashes.

### TEST-PXL-762 — Verification of AC-PXL-762.1
- **Verifies:** AC-PXL-762.1, INV-PXL-604, INV-PXL-605
- **Method:** property test on state identity.

### TEST-PXL-763 — Verification of AC-PXL-763.1
- **Verifies:** AC-PXL-763.1
- **Method:** property test on redo discard.

### TEST-PXL-764 — Verification of AC-PXL-764.1
- **Verifies:** AC-PXL-764.1
- **Method:** property test on the limit.

### TEST-PXL-765 — Verification of AC-PXL-765.1
- **Verifies:** AC-PXL-765.1
- **Method:** unit test on save.

### TEST-PXL-766 — Verification of AC-PXL-766.1
- **Verifies:** AC-PXL-766.1
- **Method:** property test on two documents.

### TEST-PXL-767 — Verification of AC-PXL-767.1
- **Verifies:** AC-PXL-767.1
- **Method:** ui-interaction jump tests.

### TEST-PXL-768 — Verification of AC-PXL-768.1
- **Verifies:** AC-PXL-768.1
- **Method:** property test on lengths.

### TEST-PXL-770 — Verification of AC-PXL-770.1
- **Verifies:** AC-PXL-770.1
- **Method:** property test on branch reachability.

### TEST-PXL-771 — Verification of AC-PXL-771.1
- **Verifies:** AC-PXL-771.1
- **Method:** unit test on defaults.

### TEST-PXL-772 — Verification of AC-PXL-772.1
- **Verifies:** AC-PXL-772.1
- **Method:** ui-interaction tests.

### TEST-PXL-773 — Verification of AC-PXL-773.1
- **Verifies:** AC-PXL-773.1
- **Method:** ui-interaction tooltip tests.

## 6. Invariants

### INV-PXL-604 — The undo cursor is inside the history

- **Statement:** The undo cursor is always within the history: 0 ≤ cursor ≤ history length.
- **Verification:** property (REQ-PXL-762)

```formal
statement := all(H, pxl_history_state,
        holds(0 =< cursor(H) and cursor(H) =< array.len(entries(H)))).
evidence := universal.
```

### INV-PXL-605 — Redo restores the recorded post-state

- **Statement:** For every entry, redo of its predecessor's state returns the entry's post-state hash.
- **Verification:** property (REQ-PXL-762)

```formal
statement := all(H, pxl_history_state, all(E, pxl_history_entry,
        holds(array.any(entries(H), Same(E))) => holds(pxl.redo_from_predecessor(H, E) == post_state_hash(E)))).
evidence := universal.
```
## 7. Template coverage for this file

Purpose, scope, responsibilities and non-responsibilities (§1, §2, §3, §4) are stated in the
section headings. Data structures: `DocumentTab`, `OpenDocuments`, `UndoClass`, `AffectedRefs`.
Errors: `err:document.too_many_open`, `err:document.unsaved_changes` (PER). Testing and acceptance:
§5 and the AC blocks. Platform: preferences files are written by PLAT. Security: preferences hold
no secrets; the keymap cannot name a path. Interaction: panels in §2 and §4.3.

## 8. References

- S-PREFS: https://www.pixel-editor.org/docs/preferences/ (fetched 2026-12-07; categories and option names)
- S-DRAW: https://www.pixel-editor.org/docs/drawing/ (fetched 2026-12-07; tool actions that create history entries)
- `formats/_interfaces.md` (what part D consumes from PER, UI and ARCH)
- `contracts.md` §3, §4, §15 (session layers, transaction, persistence)

## Generated cases of the criteria

The generated cases of the criteria of this file.

### type:PxlPreferenceGroup

- **Owner:** PXL

```rust
/// The 17 Eidovra preference groups of section 2.1.
pub enum PxlPreferenceGroup {
    General,
    Tablet,
    Files,
    Color,
    Alerts,
    Editor,
    Selection,
    Timeline,
    Cursors,
    Background,
    Grid,
    GuidesSlices,
    Undo,
    Theme,
    Extensions,
    pixel editorFormat,
    Experimental,
}
```


### type:PxlCrossPasteCase

- **Owner:** PXL

```rust
/// A copy in one document followed by a paste in another.
pub struct PxlCrossPasteCase {
    pub state: AppState,
    pub commands: Vec<Command>,
}
```


### type:PxlExportCelCase

- **Owner:** PXL

```rust
/// A sprite exported with the cel content format on or off.
pub struct PxlExportCelCase {
    pub sprite: Sprite,
    pub compressed: bool,
}
```


### type:PxlFreshProfileCase

- **Owner:** PXL

```rust
/// A state with a fresh preference profile.
pub struct PxlFreshProfileCase {
    pub state: AppState,
}
```


### type:PxlHistoryEntry

- **Owner:** PXL

```rust
/// One history entry: its name and the hash of the state it leaves.
pub struct PxlHistoryEntry {
    pub name: String,
    pub post_state_hash: ContentHash,
}
```


### type:PxlHistoryState

- **Owner:** PXL

```rust
/// The history of a document: the entries and the cursor.
pub struct PxlHistoryState {
    pub cursor: u32,
    pub entries: Vec<PxlHistoryEntry>,
}
```


### type:PxlLimitedSessionCase

- **Owner:** PXL

```rust
/// A command sequence run under a history limit.
pub struct PxlLimitedSessionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub commands: Vec<Command>,
    pub history_limit: u32,
}
```


### type:PxlNonLinearCase

- **Owner:** PXL

```rust
/// A non-linear command sequence run under a history limit.
pub struct PxlNonLinearCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub commands: Vec<Command>,
    pub history_limit: u32,
}
```


### type:PxlPreferenceSetCase

- **Owner:** PXL

```rust
/// A state with generated preference values.
pub struct PxlPreferenceSetCase {
    pub state: AppState,
}
```


### type:PxlRegisteredCommand

- **Owner:** PXL

```rust
/// A command identifier of the command registry.
pub struct PxlRegisteredCommand {
    pub name: String,
}
```


### type:PxlTwoDocumentCase

- **Owner:** PXL

```rust
/// A project with two documents and one brush and one palette command.
pub struct PxlTwoDocumentCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub other: Id<Document>,
    pub other_sprite: Id<Sprite>,
    pub brush_command: Command,
    pub palette_command: Command,
}
```


### type:PxlTwoDocumentHistoryCase

- **Owner:** PXL

```rust
/// Two documents of one session, one of them targeted by an undo.
pub struct PxlTwoDocumentHistoryCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub other: Id<Document>,
    pub actor: ActorId,
}
```


### type:PxlUndoThenEditCase

- **Owner:** PXL

```rust
/// A command sequence in which an undo is followed by an edit.
pub struct PxlUndoThenEditCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub commands: Vec<Command>,
}
```
