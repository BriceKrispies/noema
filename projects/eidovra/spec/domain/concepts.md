# Concepts: project, document, asset, sprite, scene and render binding

Owner: DOM. Types and their fields: `data-model/project-document.md` and `data-model/asset-node.md`. This file states
what the concepts mean, how they contain and reference one another, and which relations are allowed.

## 1. Definitions

- **Project** (`term:project`): The top-level container of content in one application state. It holds documents, one
  project-level art direction, shared libraries (palettes, materials, brushes, generator definitions, colour ramps,
  patterns) and project-wide export profiles. A project is open or closed in the session; its data persists either way.
- **Document** (`term:document`): The unit that is opened in a tab, versioned on branches and saved. It holds assets,
  sprites, generator instances, scenes, clips, render bindings, overrides, conflicts, an optional
  document-level art direction, and export profiles. Its kind is a hint.
- **Asset**: the concept is the one defined by `term:asset` in `data-model/components.md` §7; DOM
  does not restate it. In DOM's use, an asset is the semantic unit of a creature, a character, a plant, a terrain
  patch, a structure, an object, an effect or an environment part, and an asset is not an image.
- **Sprite**: the concept is the one defined by `term:sprite` in `editor/pixel-editor/structure/types.md` §14; DOM does not
  restate it. In DOM's use, a sprite can be a plain pixel-art document or the target of render bindings.
- **Scene** (`term:scene`): A set of placed asset instances in world space. A placement names an asset of the same project.
- **Render binding** (`term:render-binding`): The connection of one asset view (asset, view, camera, clip, frame range) to
  one sprite of the same document. Its derived layers are rendered and read-only; its override layers hold manual edits.
- **Stored tree** (`term:stored-tree`): The nodes of an asset that the project persists: authored and baked nodes.
- **Effective tree** (`term:effective-tree`): The tree a query or render sees: the stored tree composed with generator
  output and override layers. Never persisted.

## 2. Containment and reference

| From | Contains | Referenced by id from | Scope of the reference |
|---|---|---|---|
| Project | documents, libraries, project art direction, project export profiles | scenes and exports in any of its documents | the same project |
| Document | assets, sprites, generator instances, scenes, clips, render bindings, overrides, conflicts, document art direction, export profiles | render bindings, scene placements of the same document | the same document, except scene placements (project scope) |
| Asset | nodes (stored tree) and their components, generator mounts (`generator_mounts`) | render bindings (`asset`), scene placements (other documents of the project), export profile roots | the document, or the project for placements and exports |
| Node | components (by key), children (by id) | overrides, conflicts, animation channels, colliders, constraints | the asset |
| Sprite | frames, layers, cels, tags, slices, tilesets | render bindings, surface payloads | the document |
| Library entry (palette, material, ramp, pattern, generator) | nothing | assets, sprites, generator instances, art direction | the project |

Allowed relations, stated as rules:

- A render binding never crosses a document (INV-DATA-023). A binding that needs an asset elsewhere is not a binding: it is
  a scene placement.
- A scene placement may name an asset of any document of the same project, resolved through the derived `AssetLocator`
  (project-document.md §1.3; ADR-0210, which supersedes the index of ADR-0152). It never names an asset of another project.
- A library entry is referenced by id; deleting a library entry in use is refused (R05, R18, R22 are `Reject`).
- No concept contains another project or document.

### REQ-DOM-009 — Containment and references follow the relation table

- **Statement:** Every reference between concepts is an id whose target lies in the scope stated in §2, and no concept contains a concept of a broader container.
- **Priority:** must

#### AC-DOM-009.1 — Scope conformance

- **Criterion:** For 10,000 random project states, every reference field resolves inside its scope in §2 (scene placements inside the project, all other references inside the document or asset named), and `validate.project` reports zero scope violations, in 100% of states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, project_state,
        all(R, reference_field,
            holds(array.any(domain.reference_fields(P), Same(R)))
            => holds(domain.resolves_in_scope(P, R))))
    & all(P, project_state, holds(validate.project_scope_violations(P) == 0)).
evidence := [sampled(gen.ProjectState, 10000), sampled(gen.ProjectState, 10000)].
```

#### AC-DOM-009.2 — Cross-project rejection

- **Criterion:** For 10,000 random attempts to place an asset of project A in a scene of project B, the placement is rejected by validation (the asset id is absent from the `AssetLocator` of project B), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(X, cross_project_placement,
        holds(domain.placement_rejected(X))
        & holds((\+ domain.locator_contains(domain.target_locator(X), domain.asset_id(X))))).
evidence := sampled(gen.CrossProjectPlacement, 10000).
```

### REQ-DOM-011 — Scenes resolve assets of other documents through the project index

- **Statement:** A scene placement in document D resolves its asset through the `AssetLocator` of the project (`locate`, project-document.md §1.3), in time logarithmic in the number of assets of the project, and the resolution equals the document that holds the asset.
- **Priority:** must

#### AC-DOM-011.1 — Resolution equals ownership

- **Criterion:** For 10,000 random projects with 10 documents and 1,000 assets, every placement's resolved document equals the document whose `assets` map contains the asset, in 100% of placements.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, project_state,
        all(Pl, scene_placement,
            holds(array.any(domain.placements(P), domain.same_placement(Pl)))
            => holds(domain.locate_document(Pl) == domain.owner_document(P, domain.placed_asset(Pl))))).
evidence := sampled(gen.ProjectSized(10, 1000), 10000).
```

#### AC-DOM-011.2 — Lookup cost

- **Criterion:** The `AssetLocator` is a sorted vector searched by binary search (project-document.md §1.3). The number of key comparisons of one `locate` in a project of 1,000,000 assets is at most floor(log2(1,000,000)) + 1 = 20, in 100% of 10,000 lookups measured by a counting comparator in the test build.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, locator_of_size_1000000, all(A, id(asset),
        holds(domain.locate_comparisons(L, A) =< 20))).
evidence := sampled(gen.LocatorLookup(1000000), 10000).
```

#### AC-DOM-011.3 — Deleting a document that another document's placement names is refused

- **Criterion:** For 10,000 generated projects in which a scene placement of document F names an asset of another document T, `cmd:document.delete` of T is refused with `err:document.referenced` whose `referrers` detail equals {F} and leaves the state unchanged, and the same deletion succeeds once the placement is removed, in 100% of cases (DEF-DATA-R7-120; references.md AC-DATA-020.3).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, cross_document_placement_case,
        holds(document.delete_result(holder(C)) == Err("document.referenced")
              and array.as_set(document.delete_referrers(holder(C))) == array.as_set([referrer(C)])
              and state.content_hash(document.state_after_delete(C)) == state.content_hash(state_of(C))
              and is_ok(document.delete_result(document.after_placement_removed(C))))).
evidence := sampled(gen.CrossDocumentPlacement, 10000).
```

## 3. Authoring rules

- A new project starts with one empty document of kind `Mixed` and the project art direction preset of ART.
- A document may contain any combination of sprites and assets. A document with sprites and no assets is a pixel-art document;
  a document with assets and no sprites is a model document; a document with both is valid and common.
- The asset's category is its root's `category.*` tag. Assets without a category tag are valid (they are, for example, helper
  groups).
- Every name is a bounded NFC string with no control characters (DATA). Names are display text; ids are identity.

Documents of every kind validate under the same rules; that requirement is REQ-DOM-010 in `examples.md`.

## 4. Relations under change

| Change | Effect on relations |
|---|---|
| Asset deleted | Its render bindings are removed; its scene placements block the deletion (`asset.in_use`). |
| Document deleted | Its assets, sprites and bindings go with it; placements in other documents that name its assets block the deletion (the rule applies per asset, R17). |
| Asset duplicated | The copy has new ids and no bindings, scene placements or overrides. |
| Document kind changed | No relation changes; only the hint changes. |
| Project closed | Relations are unchanged; commands on the project are refused until it is reopened. |

## Testing requirements

TEST-DOM-009 and TEST-DOM-011 in `tests.md`.
