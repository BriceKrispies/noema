# Frontend — architecture and directory map

Owner area: UI (`frontend/`), with the design system under DS (`frontend/design-system/`). This index
fixes the architecture every frontend document follows. The application shell is specified in full in
[application-shell/index.md](application-shell/index.md). Other subdirectories are written by other
frontend specialists under the same rules and link back here.

## 1. Directory map and owners

| Directory | Area code | Subject | Document entry point |
|---|---|---|---|
| `application-shell/` | UI | Window, title bar, menus, docking, workspaces, palette, dialogs, notifications, focus, toolbars, status bar, shell commands | [application-shell/index.md](application-shell/index.md) |
| `panels/` | UI | Each inspector and browser panel: layout, data source, controls, states | `panels/index.md` |
| `viewport/` | UI | The interactive canvas: navigation, overlays, gizmos, multi-view, pixel inspection | `viewport/index.md` |
| `workspaces/` | UI | The fifteen editing workspaces' panel arrangements and task tools | `workspaces/index.md` |
| `interactions/` | UI | Pointer, keyboard, stylus, trackpad and touch behaviour across surfaces | `interactions/index.md` |
| `accessibility/` | UI | Focus visibility, contrast, reduced motion, screen-reader labels | `accessibility/index.md` |
| `components/` | UI | Reusable widgets: fields, lists, tree views, colour pickers | `components/index.md` |
| `mockups/` | UI | Annotated wireframes of the workspaces | `mockups/index.md` |
| `design-system/` | DS | Tokens, typography, iconography, themes, dimensions | `design-system/index.md` |

Identifier ranges: UI uses the `REQ-UI` range 001 to 199 for the shell and `REQ-UI-200` onward for other frontend
directories, as assigned by the coordinator. DS uses the `DS` code. `ui:` element identifiers and
`cmd:ui.*`, `cmd:workspace.*`, `cmd:panel.*`, `cmd:prefs.*` namespaces are owned by UI; a directory that
needs a new namespace requests it through its `_interfaces.md`.

## 2. Architecture

The frontend has three layers, fixed by ADR-0983 and placed in crates by rulings-r1 R1.2 (`architecture/crate-graph.md`):

| Layer | Crate | Class | Contents | Reads | Writes |
|---|---|---|---|---|---|
| State | `eidovra-ui-model` | core | `UiState`, `DockTree`, `Preferences`, `Notification`, `CommandRef` and the other plain-data types of the shell | nothing; a value of this crate is a field of `AppState` | nothing (pure data) |
| View model | `eidovra-view` | core | the pure functions `view_*(&AppState) -> ViewModel`, `MenuContext` derivation, palette search | `&AppState` and the explicit inputs of application-shell/view-models.md §1 | nothing (pure) |
| Rendering and input | `eidovra-ui` | boundary (trusted Rust runtime) | egui and eframe widgets built from view models; egui responses translated into commands; `UiTransient` presentation state (rule 3) | view models, `qry:*` results, the PLAT `PointerSample` stream for strokes | `CommandEnvelope` values submitted to the runtime inbox |
| Host | `eidovra-app-native`, `eidovra-app-web` | boundary | eframe hosting, window and page integration, effect execution | effects, platform events | runtime inbox |

Under ADR-0015 the state and view crates are emitted by Noema from Noema definitions, and `eidovra-ui` is the trusted runtime that
renders the view model with egui and turns input into commands. The Rust-level types of this specification are the shape of the emitted
code. The boundary depends on `eidovra-view`; no boundary type is named by the core.

Rules every frontend document follows:

1. A frame is built from `AppState` through the view-model functions only. Widgets hold no domain data.
2. Every persistent, observable or undoable change is a command in a UI-owned or other-owned namespace.
   A widget never mutates `AppState`.
3. A viewport gesture (a manipulation, a rubber band) has its running state in `UiState.interaction` (rulings-r1 R4.3,
   application-shell/types.md section 1). The gestures of the panels (the drag of a tab, a panel or a tab group, a splitter drag, a field scrub) are `UiState.interaction` too (rulings-r1 R11.1, ADR-0070). Presentation state that no other area reads (hover, palette text, scroll position) and raw platform handles (pointer capture, IME composition) are `UiTransient` in the boundary. The keyboard-modality flag of the focus ring is `UiState.keyboard_modality` (a pure view function reads it, DEF-UI-R7-940), not boundary state. A gesture commits by exactly one command on release (ADR-0956, as
   amended by rulings-r1 R4.3).
7. Stroke input (pen and mouse drawing on a canvas) is the `PointerSample` stream of PLAT, with `PointerKind`
   (`platforms/types.md`), produced by the host's pointer source. The UI consumes that stream for strokes and its pressure, tilt and
   eraser fields (rulings-r1 R5.4 and R5.5). egui pointer events serve widgets only and carry no stroke data. The Diagnostics panel
   shows the three pen capability rows `CAP-PLAT-PEN`, `CAP-PLAT-PEN-TILT` and `CAP-PLAT-PEN-ERASER` (platforms/capability-matrix.md)
   with their `Available`, `Degraded` or `Unavailable` state.
4. Time enters only through `Tick` commands and the `now` value supplied by the host. Frame timing never
   changes a visible state that is not explained by `AppState` plus `now` (ADR-0972).
5. Native and browser builds render the same widget tree from the same view models. Differences are
   limited to the window and file-access adapters and are listed in the platform column of each document.
6. The viewport's pixels come from the canonical integer pipeline (ADR-0016). The shell and every frontend document compare
   viewport output with the canonical output exactly; no tolerance is set for a viewport image.

## 3. Event-to-command mapping

Every input event belongs to exactly one of four classes. The mapping is the same for pointer, keyboard,
stylus, trackpad and touch.

| Class | Examples | Handling |
|---|---|---|
| Presentation only | hover, tooltip, focus ring, scroll position of a list | boundary state, no command |
| Gesture | drag of a panel, splitter, a rubber band | `UiState.interaction` until release; one command on commit; cancel issues none |
| Command | menu click, shortcut, toolbar button, palette execute, `Enter` on a list row | exactly one `CommandEnvelope` (or a `txn.apply` for a batch) |
| Host | window close, resize, device lost, file dropped | boundary translates to a command or an effect request; the shell never handles domain logic |

A UI event handler that needs domain knowledge (for example, whether a layer may be deleted) reads the
`MenuContext` or a query result. It submits the command and reports the `CommandError` the core returns.
It never decides the outcome itself.

## 4. Subdirectory rules

- Each directory's `index.md` covers the 20 sections of the subsystem template in order, linking to focused
  documents.
- A panel document defines layout, data source, controls, interaction, selection synchronisation, empty,
  loading and error states, contextual actions, and keyboard navigation (source brief §14). Its panel
  identifier is registered in `application-shell/panel-registry.md`; the panel document does not redefine it.
- A workspace document only arranges panels that already exist in the registry and may name task tools
  as menu items of the shell. It defines no command namespace.
- A design-system value is never written as a literal in another directory; it is a `DS` token reference.

## 5. Cross-directory decisions

| Decision | Where | ADR |
|---|---|---|
| View models are pure, egui is the rendering boundary | this index §2 | ADR-0983 |
| Native keeps OS decorations; egui menu bar on both hosts | application-shell/window-and-chrome.md | ADR-0984 |
| Menus are static data validated against the registry | application-shell/menus-predicates.md | ADR-0985 |
| Palette search algorithm | application-shell/command-palette.md | ADR-0971 |
| Notification and modal state, tick-based expiry | application-shell/dialogs-notifications-progress.md | ADR-0972 |
| Presets and layouts are preferences | application-shell/workspaces-presets.md | ADR-0973 |
| Transient gestures commit once | application-shell/docking.md | ADR-0956 |
| Focus regions and Escape order | application-shell/focus-and-keyboard.md | ADR-0957 |
| Docking library and tree persistence | application-shell/docking.md | ADR-0901 (PLAT) |
| Browser reserved chords and alternatives | application-shell/menus-predicates.md | ADR-0903 (PLAT) |
| Core authored as Noema definitions; trusted Rust runtime for egui, eframe and wgpu | this index §2 | ADR-0015 |
| Integer canonical pixel pipeline; CPU canonical, exact GPU paths, GPU previews | this index §2, rule 6 | ADR-0016, ADR-1561 |

## 6. Verification of the frontend

The shell's tests are listed in [application-shell/testing.md](application-shell/testing.md). The UI-wide
rules are: the view-model functions agree with Noema's reference machine on the same inputs (ADR-0015) and satisfy
the property tests of their acceptance criteria; every menu row has a command-registry test; each gesture has a replay
test that the preview equals the committed result; egui rendering is covered by interaction tests driven through the
`ui-interaction` method and by golden images of the shell chrome at three window sizes. Golden images of the viewport
are compared exactly (ADR-0016). Rendering acceptance uses the canonical DS tokens, so a token change changes the
golden images in one place.

## 7. Glossary for the frontend

- **View model** (`term:view-model`): A plain data value that a pure function computes from `AppState` and
  an explicit time, from which the boundary builds one frame of egui widgets.
- **Gesture** (`term:gesture`): An input sequence from press or drag start to release or cancel, which
  changes layout or values only when it is committed on release.
- **Focus region** (`term:focus-region`): The single shell-level area that receives keyboard input at a time.
