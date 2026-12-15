# Eidovra specification ingestion into Noema (WG-6671)

These tools live in the Eidovra repository, not in Noema: Noema stays
project-agnostic and provides only the generic mechanisms (repository
ingest, the transaction API, the reference machine). Everything
Eidovra-specific — the specval census, the Rust-declaration subset
rules, the slice definitions — is here. Parent task: WG-6579.
Authority: ADR-0015 and `spec/implementation/noema-build-route.md`.

## Pipeline (one command, agent-controllable)

```
python tools/eidovra-spec/build.py [--db DB] [--workdir DIR] [--noema EXE] [--eidovra DIR]
```

Every stage is scriptable with an exit code and a JSON report; nothing
writes a Noema store directly — all objects enter through
`txn.commit` over JSON-RPC, repository trees through `noema ingest`.
Pass `--db`/`--workdir` outside this repository (defaults write under
`out/eidovra-spec/` here).

1. **Repository ingest.** `noema --db DB ingest <this repo>` stores
   every tracked file as an exact-bytes source object plus a census
   (measured at `bed5b34`: 2,457 files). Core ingest is bytes-level;
   Markdown syntax trees via the `nsyn-export` bundle recipe are the
   named next step.
2. **Semantic export.** `export_spec.py` imports this repo's own
   `tools/specval.py` parser and emits every definition with the
   fields the committed `traceability/registry.json` drops: prose
   body (by hash), Rust blocks, reference context, `#[user_authored]`
   fields. Measured: 14,009 definitions (REQ 2,229; AC 4,356;
   TEST 2,751; type 1,114; cmd 486; qry 176; err 1,040; ui 704;
   ADR 623; INV 331; WP 50; …), 2,935 deficiencies, 1 validation
   error (`ADR-0520` missing `Consequences` — the spec's own defect,
   carried as data).
3. **Load.** `load_store.py` commits, per kind: every definition and
   deficiency as a `note` object `eid.spec.<slug>` (record JSON;
   full prose is the Layer-1 source object at `file:line`); `type:`
   records whose Rust declaration is a plain struct/enum over
   translatable field types as ADT objects `eid.type.<Name>`,
   pruned to the closed subset the Noema commit checker accepts;
   `cmd:`/`qry:` records whose Payload maps wholly onto int/str/path
   fields into `eid.cmdschema`. Measured at `bed5b34`: 16,944 notes,
   480 type ADTs, 185 schema commands; refusals counted
   (dangling-dependency 442, payload-field-type 216,
   payload-field-shape 187, interior/map 56, fixed-array/tuple 47,
   lifetimes 22 — full table in the load report).
4. **Slice.** `slice.py` authors the WG-6579 vertical slice as
   slice-local Noema definitions: `eid.Rgba8`, `eid.PaletteIndex`,
   `eid.ColorMode`, `eid.PaletteName`, `eid.PaletteEntry`,
   `eid.Palette`, `eid.PaletteResult`, minimal sprite records, and
   the definitions `eid.colour.canonicalise`, `eid.palette.new`
   (1..=256, canonicalising), `eid.palette.default` (16-entry `17i`
   ramp; `Indexed{t}` rule), `eid.palette.len`, and
   `eid.sprite.create` (size validation, counter allocation, default
   palette, 100 ms frame, Layer 1 or background layer+cel). Checks:
   `expr.check` per definition, 12/12 agreement cases on the
   reference machine.
5. **Integrity.** `noema --db DB integrity` re-validates the store.

Fresh-database end-to-end run (measured): 175 revisions, head
snapshot `a09b6087…`, 19,984 objects, integrity ok.

## Boundaries and blockers

- Rust/WGSL **source** emission of the slice is refused by name until
  Noema has a Rust emitter (WG-6291 over WG-6288) and a WGSL target
  (WG-6580). Direct compilation from Noema **is** available today:
  `slice.py --native` compiles the `eid.slice.demo` entry with
  `compile.native` (IR → generated Lean → native executable, arrays
  supported) and runs it sandboxed with `exec.native` `compare`
  against the reference machine. Run it from a Noema checkout
  directory so the toolchain/artifacts resolve
  (`out/workspaces/<name>/` under the process cwd).
- Authoring at scale is generated API JSON (`slice.py` is the
  pattern) pending Noema's authoring surface (WG-6584).
- Type translation covers a closed subset only: `Id<T>`
  phantom/trait shape, `OrdMap`, `ContentHash`, fixed arrays/tuples
  and lifetimes are named refusals in the load report.
- Slice-local simplifications, recorded: the cel is a minimal record
  (no `PixelBuffer`); the background layer's name is slice-local
  ("Background" — the spec does not state it); `PaletteName` grammar
  validation is not modelled; full `Document`/`Sprite` shapes belong
  to WP-02/WP-20.
- Known Noema defect found while re-ingesting Noema itself: a second
  shell ingest of a different commit into a populated store
  stack-overflows (fresh-store ingest works) — WG-6672.
- Agent control: this pipeline (exit codes + JSON reports), the
  Noema JSON-RPC API for all store/sample operations, and on the
  application side Eidovra's own `cmd:`/`qry:` vocabulary ingested
  as notes + `eid.cmdschema` behind Noema's default-deny gate. The
  MCP/CLI transports are trusted runtime work (WG-6581), outside the
  pure core per ADR-0015.

## Translation to the Noema language (WG-6705)

`translate.py` turns the mechanical forms of the specification (ADR-1116, `spec/traceability/mechanical-forms.md`) into
Noema language files (Tier 1 of `docs/design/noema-lang-tier1.md` in Noema), one `.nl` per specification file, using the
parser of `tools/noema_forms.py` and the section index of `tools/specval.py`.

```
python tools/eidovra-spec/translate.py translate --out OUT [--only spec-path-prefix]...   # writes OUT/nl/**/*.nl, manifest.json, report.json, holes.json
python tools/eidovra-spec/translate.py report    --out OUT                                # OUT/report.md: per-area counts, holes by reason and class
python tools/eidovra-spec/translate.py check     --out OUT --db DB --noema noema-lang.exe [--root FILE]...
python tools/eidovra-spec/translate.py commit    --out OUT --db DB --base BASE.db --noema noema-lang.exe [--root FILE]...
```

`BASE.db` is a store loaded by `export_spec.py` and `load_store.py` (the spec notes the `Gating`/`Satisfies` links point at).
`commit` copies it to `DB` and commits the files in dependency order (a dependency cycle is committed as one joined unit);
every `noema-lang` run is under a job object with an 8 GB memory cap.

Rules of the translation:

- Spec integer arithmetic is exact (mechanical-forms section 2): `+ - * / rem` are `int` operations, a fixed-width value is
  widened with `iToInt` and narrowed with `iOfInt` where it enters a field, an argument or a result of fixed width; bitwise
  operators keep the operand width; floats are binary64 operations (ADR-1160).
- `A and B` and `A or B` are conditional chains (they evaluate no operand the guard excludes).
- A definition whose body cannot be translated keeps its signature and has the body `hole(Ty, "slug")`; a definition whose
  signature cannot be typed is `unit` with a hole body. Nothing is guessed.
- Hole slugs start with `lang.` (the Noema language or kernel cannot say it), `spec.` (the specification does not state it)
  or `tr.` (the translator does not translate it yet).
- Each decision-table row is its own definition (`cmd.x.when.N`, `qry.x.out.N`); the section's `cmd:x` or `qry:x` definition
  is the ordered chain over them. AC and INV ids become `property` claims (`hole`: the criterion is prose), `TEST` ids become
  `verifies` notes, `Gating` becomes the `gate` note, `Satisfies` the `satisfies` note, `Surfaces` the `surface` note.
- A type is declared when its Rust shape translates through the kernel images (`Id<T>` is `Id(hi, lo)` with `T` erased, `[T; N]`
  and `Vec<T>` are arrays); a type declared in a Rust block outside any `type:` section is `$'Name'`.
- The Noema standard library (`noema-lang std`, WG-6706) supplies the rest (WG-6709). Types: `OrdMap`/`BTreeMap`/`HashMap`/`IndexMap<K, V>` and
  the spec's `map(K, V)` are `std.Map`, the set types are `std.Set`, a Rust or spec tuple of 2 to 8 members is `std.TupleN`
  (constructor `Mk`); `pub type Name = T;` of a Rust block is the name of `T`, a trait bound on a type parameter is erased, and a
  `/* sealed */` struct body is a boundary value without fields. Every declared type carries `derive T :: [eq, cmp]`, so `==` on a
  record or sum and the key order of a map are `eq(T)` and `cmp(T)`. Operations: `map.*` and `set.*` pass `cmp(K)` of the key,
  `array.tabulate` and `array.range` are `std.array.*`, bitwise operators on `int` are `std.int.*`, `math.*`/`f64.*` functions
  are `std.f64.*`, `char.is_whitespace`, `str.is_nfc` and `str.printable_ascii` are `std.char.*` and `std.str.*`.
  `set.elements(S)` is the elements of a set in ascending key order (`std.set.elements`, the canonical order of an `OrdSet`), and
  `set.union`, `set.inter`, `set.diff` are the library's. `f64.bits` and `f32.bits` are the kernel's bit casts (`fToBits`).
- A `case` alternative names a constructor with its parentheses (`Image() => ...`). A bare name that is a constructor of the
  scrutinee's type is refused as `spec.bare-constructor-pattern`: read as a variable it would be a fallback that takes every
  value and silently drops the alternatives after it.
- A text table (mechanical-forms section 4) is a function of its variables in first-occurrence order: `State` is the application
  state, and a view-model variable takes the parameter type of the first typed definition it is passed to. A variable no call
  types is `spec.view-model-variable-untyped:<V>`; a template with a placeholder is still `tr.template-placeholder`, because the
  binding of a placeholder to a view-model value is prose.
- Canonical encoders (serialization.md section 2.5, WG-6781): every declared type `T` gets `canon.encode.T :: T -> array(u8)`,
  derived from its shape by the rows of section 2 (struct fields in order, enum index then payload, `canon.list` for `Vec`,
  sets and maps, the `Option` rule). The derivation is declared only where the rows are stated (the `canon.*` blocks of
  section 2.3 and 2.4). A block of that name in the specification overrides it. A field the derivation cannot state is one
  hole with a named reason (`spec.canon-*`, `tr.canon-*`), so nothing is guessed. `translate.py selftest` checks the emitted
  text of fixture types and their bytes against `worked_bytes.py` (the `der_*` encoders, written from the rules, not the text).
- Randomness is `std.rand.*` over the `u64` of a seed. The spec's `Seed` stays the declared `Seed(pub u64)` type: `seed.derive`
  returns a `Seed`, the `std.rand.*` functions read its field, and a generator parameter typed `u64` takes it through the one
  coercion between `Seed` and `u64`.
- `(A, B)` is a tuple, except in a boolean position (a condition, an operand of `and`, `or` or `\+`), where it is the Prolog
  conjunction.
- Images of types the kernel lacks are stated once in `traceability/mechanical-forms.md` section 8 (`[T]` behind `Box`/`Arc`/`Rc`,
  `PathBuf`, `'static` borrows, `Id<T>`, the ordered collections).

## The landing check: the application roots must translate (WG-6860)

```
python tools/landing.py                                      # the whole landing check (about 1.5 minutes)
python -I tools/eidovra-spec/translate.py roots-check        # only the roots check (about 45 seconds)
```

`roots-check` translates the specification into a temporary directory (or `--out DIR`), then walks the translated units from
`$app.init`, `$app.step` and `$app.view` over every `$name` and `type:Name` they use. It exits 1 and names each hole
(`ROOTS HOLE <definition>: <reason>`) and each referenced name no unit and no entity clause defines (`ROOTS UNDECLARED`).
It needs no store and no base, so it runs on every landing, unlike `commit` and `holes`, which need the base store and the
Noema build. A root that is itself a hole (an undeclared type in `AppState`, for example) shows the first reason only;
`translate` also writes `type-holes.json` (every type that did not translate, its first reason, and the types its fields use)
to find the rest. Agents run `python tools/landing.py` before they commit a change to `spec/` or `tools/`, and the
coordinator runs it on the stack.

## The Noema commit this repository is checked against (WG-6973)

`noema-pin.txt` holds `noema-commit: <sha>`, a commit of the Noema `master`. The translation emits Noema language text (note kinds
such as `bounded(depth(N))`) and is made against the std frame types of `std-ui-types.txt`; both are only true against a Noema that
has them. `translate.py check` and `commit` default `--noema` to the `noema-lang` built from the pinned commit, and the landing
check runs `noema_pin.py --check`, which refuses by a named finding (`REFUSED noema-pin.<finding>`, listed in the tool's help) when
the pin is missing or not on the Noema master, no `noema-lang` is built from it, `std-ui-types.txt` differs from the std types it prints,
or a note kind the translation emits is refused by it. Moving the pin is one commit that changes `noema-pin.txt` and, when the std
types changed, `std-ui-types.txt` (`translate.py std-ui --noema <the pinned noema-lang>`); a spec change that needs a newer Noema moves it
in the same commit, after the Noema change has landed.

## Formal and test forms of criteria (WG-6789, ADR-1173)

`translate.py` turns the `formal` block of an `AC-`/`INV-` section into a `property` and an `$evidence.<id>` row, and a `test` block into a
`property` over `$test.<id>` plus its `$test.<id>.row`; a name the specification does not define is a hole of that name
(`spec.unknown-function:<name>`, `spec.unknown-type:<name>`). `--promote-concrete` emits `concrete` statements as `contract`s. Writers
use `formalise-guide.md`; `formalise_batches.py` (`status`, `batches`, `list`, `defs`) lists what is left and the names a block may use.
