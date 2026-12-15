# Ledger WG-6707: decision-table context and typed payloads

Every `cmd:` payload and `qry:` parameter list is a typed record, a named struct type, `none`, or an alias. The context a
decision table may use is declared once in `traceability/mechanical-forms.md` section 3.2 and ADR-1116 item 7, and
`tools/noema_forms.py` check 10 refuses a table variable that is not context, a payload field or bound in its own row.

## Open questions for the owner

- **OQ-6707-1** (`qry:sheet.export` plan, `editor/pixel-editor/sheets/index.md`): the query reads `base_name: SmolStr` only to refuse
  a filename conflict; the specification does not say whether the name is a typed `SheetBaseName`. Options: keep `SmolStr`; add a
  validated name type. Recommendation: keep `SmolStr` until a second use appears.
- **OQ-6707-2** (`cmd:export.profile_*`, `export/compile-pipeline.md`): the export profile commands carry `project` as a payload
  field although the profile lives in the document. Options: keep `project` as the gate field like every other command; derive it
  from the profile id. Recommendation: keep it, which matches the other commands.
- **OQ-6707-3** (context `McpHost: HostState`, `mcp/hosting.md`): `HostState` is named by the tables of host-answered units but no
  section defines its fields. Options: define it in `mcp/hosting.md` as a record of the host's session table; leave it opaque.
  Recommendation: define it when the host section is next edited; until then it is an unknown-type hole on 9 definitions.

## Part 3 gaps

- Duplicate definition names (16): resolved; each stub was removed from the files that do not own it.
- `signature-type-any`: 48 of 127 stubs typed from their use in decision tables; 79 remain because no table fixes a unique type.
- `rust-lifetime-in-type`: `&'static str`, `&'static [T]` now have a stated image (forms document section 8); `Input<'a>` bundles stay
  unrepresentable by design.
- `colour.canonicalise`: noema block added in `raster/colour-modes.md`.
- Remaining and not resolved here: `unknown-type` for `v3`, `Curve3`, `rigid`, `ColliderValue`, `ConstraintAuthored*`,
  `StoreFolderName` (names used in signatures that no section defines; the owner of each area defines them), `no-rust-declaration`
  (rows whose Rust type is not in a fence), and `lang.no-map-type` (a language gap, not a specification gap).
