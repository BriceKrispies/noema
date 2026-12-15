# Interfaces of the accessibility area (UI)

Owner: UI. Viewport and interaction interfaces are in `viewport/_interfaces.md` and
`interactions/_interfaces.md`.

## Consumes

| Owner | Identifier | What is needed |
|---|---|---|
| PLAT | AccessKit adapter for native hosts, eframe `web_screen_reader` feature, `matchMedia` reduced-motion signal, `devicePixelRatio` | platforms/native-host.md, browser-host.md |
| PLAT | `CapabilityId` row `CAP-PLAT-SCREEN-READER` (new) | platforms/capability-matrix.md (CI-UI-04) |
| PLAT | Browser reserved-chord list and alternatives (ADR-0903) | platforms/browser-host.md §9.1 |
| ARCH | Command registry descriptions and enablement | labels and the palette (architecture/commands.md) |
| ARCH | `Effect::Notify` text and severity | announcements (screen-readers.md §5) |
| DS | `ThemeTokens` (ADR-0950), accent focus token, surfaces | contrast checks (requirements AC-UI-609.1) |
| DS | Size tokens and minimum sizes | ui-scaling.md §2 |
| UI shell | `FocusRegion`, `UiState::focus`, `UiScale`, `Preferences.reduced_motion` (CI-UI-11), `DockTree` | focus, scale, motion preference, and the Escape order (application-shell focus-and-keyboard.md §6) |
| ASE | Tool names and layer names | canvas description (screen-readers.md §2.1) |

## Provides

| Identifier | Consumers |
|---|---|
| `CanvasCursor`, `cursor_raster`, `cursor_point` (keyboard-focus.md §3.1), `ui:` ids of the focus rules (keyboard-focus.md) | UI shell, viewport |
| `CanvasDescription` (screen-readers.md §2.1) | UI shell, PLAT (AccessKit node) |
| `ReducedMotion`, `effective_reduced_motion` (reduced-motion.md §1) | Viewport, shell, DS |
| `scale_factor(UiScale)` (ui-scaling.md §1) | Shell layout, DS, viewport overlays |
| Colour palette of `colour-blind.md` §2 | Viewport overlays, DS (overlay tokens) |
| Keyboard reach guarantee (`keyboard-focus.md` §6) | Tests, MCP documentation |

## Contract issues

1. **Browser screen reader.** ADR-0979 declares browser screen reader support `Degraded` because no verified
   AccessKit web adapter exists in the pinned egui 0.38 / eframe 0.38 versions (ADR-0900). If PLAT pins a
   version with a verified adapter, ADR-0979 is superseded.
2. **`ui.palette_open` owner.** The shortcut table names `ui.palette_open` (ASE shortcuts
   §5.3, owner UI). The palette is the reach guarantee of `keyboard-focus.md` §6; the shell must provide it
   in every workspace.
