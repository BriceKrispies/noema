# Design system (DS)

Area code `DS` (owner directory `frontend/design-system/`). Identifier range: requirements numbered from 001 to 999 within the DS area.
Component visual specification (area `UI`, requirement numbers 200 to 299) is in `../components/`.

The 20 template sections of `spec/README.md` follow, in order. Detailed content is in the linked
focused documents.

| File | Content |
|---|---|
| `tokens.md` | `type:ThemeTokens`, density modes, typography, spacing scale, panel and control dimensions, radii, border weights, motion |
| `color.md` | Dark and light palettes, surface hierarchy, state colours, WCAG contrast table, theme rules |
| `icons.md` | 16 px and 12 px pixel grids, stroke rules, icon inventory (`ui:icon.*`) |
| `chrome.md` | Tooltip, menu, tab, scrollbar, inspector and timeline styling |
| `egui-mapping.md` | Exact mapping of `ThemeTokens` onto `egui::Style`, `Visuals`, `Spacing`, `FontDefinitions`; apply and switch operations |
| `_interfaces.md` | Consumes, Provides, Contract issues |
| `decisions` | ADR-0950 to ADR-0959 in `spec/decisions/` (ADR-0958 and ADR-0959 amend ADR-0951, ADR-0952, ADR-0953 and ADR-0954) |

## 1. Purpose

The design system is the single source of visual values for every Eidovra application surface on
native and browser hosts. It fixes fonts, sizes, spacing, dimensions, colours, borders, radii,
icons and the state appearance of every chrome element, so that no implementation agent chooses a
visual value. Behaviour of components is in `../components/`; the application shell layout is in
the frontend shell subsystem.

## 2. Scope

In scope: every visual constant used by `eidovra-ui` (egui widgets and painted chrome); the
`ThemeTokens` value set for dark and light themes; density modes; the icon set; fonts; and the
mapping onto egui 0.38.0 style structures (ADR-0900).

Out of scope: the content of canvases and pixel buffers (RAS, REN), colour of rendered sprites
(ART), and layout of workspaces and panels (other frontend documents). Colours shown in the viewport
are domain outputs and are not theme tokens, except the viewport backdrop checkerboard, which is a
theme token.

## 3. Responsibilities

- Define `type:ThemeTokens` and every token value, for `ThemeId::Dark` and `ThemeId::Light` and for
  both `DensityMode` values.
- Define the mapping from tokens to egui style fields, exhaustively, so that the egui style is a pure
  function of `(ThemeTokens, UI scale, InputMode)`, where `ThemeTokens` already fixes `ThemeId` and
  `DensityMode`, and the host `pixels_per_point` is applied by egui itself.
- Define the icon grid, stroke rules and the full icon inventory.
- Compute contrast ratios for every text colour pair and every non-text state pair that must meet
  a threshold (WCAG 2.2 success criteria 1.4.3 and 1.4.11, see References).

## 4. Explicit non-responsibilities

- No command, query, or error namespace is owned here (contracts.md section 9.1 assigns DS none).
- Preferences storage of the chosen theme and density belongs to the UI preferences owner
  (`prefs.*` in contracts.md section 9.1). DS defines the values only.
- Domain colour types (`Rgba8`, `Palette`, `ColorMode`) belong to RAS.
- Font rasterisation and GPU text pipeline belong to the platform and renderer owners.

## 5. Dependencies

- Consumes `prefs` values (theme, density, scale factor) from the UI preferences owner.
- Consumes egui 0.38.0 and eframe 0.38.0 (ADR-0900), egui_dock 0.23.0 (ADR-0901) for dock chrome.
- Consumes ADR-0497 for the keymap-dependent tooltip text (chord display) only.
- Provides `type:ThemeTokens`, `type:DensityMode`, `type:ThemeId`, `type:IconId` and `ui:icon.*`
  identifiers to the component specification and to all frontend documents.

## 6. Data structures

See `tokens.md` section 1 (`type:ThemeTokens`), `icons.md` section 2 (`type:IconId`), and
`tokens.md` section 2 (`type:DensityMode`, `type:ThemeId`). All are Rust types owned by DS.

## 7. Public interfaces

| Function | Signature | Purpose |
|---|---|---|
| `theme_tokens` | `fn theme_tokens(theme: ThemeId, density: DensityMode) -> &'static ThemeTokens` | Returns the constant token set; no allocation, no state |
| `apply_to_egui` | `fn apply_to_egui(ctx: &egui::Context, active: &ThemeTokens, ui_scale: f64, input: InputMode)` | Writes both egui styles (`egui-mapping.md` section 1.2) |
| `icon_texture` | `fn icon_texture(id: IconId) -> IconRasterRef` | Returns the 1x atlas region of an icon and the device multiple `k` (`icons.md` sections 2.1 and 3.1) |

`theme_tokens` is a pure lookup over compile-time constants. `apply_to_egui` is the only writer of
egui style and is called by the UI runtime at start and on any change of `ThemeId`, `DensityMode`,
UI scale or `InputMode` (`egui-mapping.md` section 1.2). It is not called per frame.

## 8. Functional transformations

- Token set selection: `(ThemeId, DensityMode)` selects one of four constant `ThemeTokens` values.
  Only colour and sizes differ between themes and densities; typography and spacing scale are the
  same for both themes.
- Scale: all dimensions are in egui points (logical pixels). Physical pixels = points x
  `pixels_per_point`. Icons are drawn on the integer point grid (`icons.md` section 5).

## 9. Algorithms

- Contrast ratio: WCAG relative luminance and ratio, `(L1 + 0.05) / (L2 + 0.05)` with the lighter
  luminance as L1. Computed values are in `color.md` section 4.
- Icon masks: each `IconId` mask is generated at build time from its primitive list (`icons.md`
  section 1.1) and packed into one 1x atlas (`icons.md` section 4). At draw time it is replicated
  `k = round_half_even(clamp(pixels_per_point, 1, 4))` times (`icons.md` section 3.1).

## 10. State transitions

The design system has no state. Theme or density changes are transitions of the `ui` layer owned by
the UI preferences owner; DS defines the effect of each value, applied by `apply_to_egui`. A change
takes effect within one frame; no tween animation is used (`tokens.md` section 9).

## 11. Mathematical semantics

- Relative luminance: `L = 0.2126 R + 0.7152 G + 0.0722 B`, with each channel linearised by the
  sRGB transfer function (`color.md` section 4.1).
- Contrast ratio `CR = (L_lighter + 0.05) / (L_darker + 0.05)`, reported to two decimals.
- Icon grid: integer pixel coordinates, origin at the top-left of the icon cell, pixel `(x, y)`
  covers `[x, x+1) x [y, y+1)` (contracts.md section 7.2 raster convention).

## 12. Invariants

- INV-DS-001: every colour token used as text on a surface meets its listed contrast ratio.
- INV-DS-002: no token is a gradient, shadow with non-zero blur or spread, or glow; shadows are none.
- INV-DS-003: every corner radius is in `{0, 4, 6}` egui points (ADR-1646).

Defined in `tokens.md` and `color.md`.

## 13. Error behaviour

DS defines no runtime errors. A token lookup cannot fail. A missing font file at start is an error of
the platform bootstrap, reported by the platform layer as a build failure; DS requires the bundled fonts to be compiled in (`tokens.md` section 3.1), so the
file cannot be missing at runtime in a correctly built binary.

## 14. Edge cases

- `pixels_per_point` values below 1.0 or above 4.0 are clamped to `[1.0, 4.0]` before use.
- Density switch while a popup is open: the popup is closed and reopened by the component's owner
  with new metrics (`../components/controls.md`).
- Theme switch with a saved layout: layout data holds no colours, so no migration is needed.

## 15. Resource constraints

- Font files bundled: exactly 4 font files plus `OFL.txt` and `MANIFEST.toml`, total at most 1.2 MiB
  uncompressed for the font files (`tokens.md` section 11, AC-DS-002.3).
- Icon atlas: 1x masks only, 16 x 16 texels per 16 px key and 12 x 12 per 12 px key, RGBA8, at most
  2048 x 2048 texels (`icons.md` section 12).
- Token lookup: constant time, zero heap allocation.

## 16. Platform considerations

- Native and browser use identical tokens and fonts. The browser bundles the same font files in the
  wasm module's static data; no network font fetch is used.
- Windows 10 and later, macOS 13 and later and Linux use the same point sizes. Scale factor comes
  from the host (winit scale factor on native, `devicePixelRatio` in the browser).
- The GPU backend does not change any visual value (contracts section 13).

## 17. Security considerations

- No remote font, stylesheet or icon is loaded. Fonts are bundled, so no third-party request is
  made at render time.
- Theme and density values come from preferences. Invalid preference values fall back to the
  defaults (`ThemeId::Dark`, `DensityMode::Compact`) and do not error.

## 18. Interaction behaviour

Interaction states (hover, pressed, focused, disabled, error, mixed) are defined per token in
`tokens.md` section 10 and `color.md` section 3. Focus visibility is in `color.md` section 5.
Component-level interaction is in `../components/`.

## 19. Testing requirements

Test ids are defined in `tokens.md`, `color.md`, `icons.md` and `egui-mapping.md`. Summary:
TEST-DS-016 and TEST-DS-017 (contrast and theme token checks computed from the constants),
TEST-DS-011 and TEST-DS-018 (golden rendering of control rows and contrast in both themes and densities),
TEST-DS-025 (mapping determinism and completeness of every egui field listed in `egui-mapping.md`).

## 20. Acceptance criteria

Acceptance criteria are the `AC-DS-*` headings in `tokens.md`, `color.md`, `icons.md`,
`chrome.md` and `egui-mapping.md`.

## References

- WCAG 2.2, 1.4.3 Contrast (Minimum) and 1.4.11 Non-text Contrast, W3C Recommendation,
  https://www.w3.org/TR/WCAG22/
- WCAG 2.2, 2.5.8 Target Size (Minimum), https://www.w3.org/TR/WCAG22/#target-size-minimum
- Inter, SIL Open Font License 1.1, https://github.com/rsms/inter
- JetBrains Mono, SIL Open Font License 1.1, https://github.com/JetBrains/JetBrainsMono
- egui 0.38.0 `Visuals`, https://docs.rs/egui/0.38.0/egui/style/struct.Visuals.html
- egui 0.38.0 `Spacing`, https://docs.rs/egui/0.38.0/egui/style/struct.Spacing.html
