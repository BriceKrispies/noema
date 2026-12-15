# DOM interfaces: what DOM provides, what it consumes, and contract issues

Owner: DOM. DOM defines no Rust data types (index.md §6). It defines the two names below, which exist only in
DOM's own text, and it consumes the names of the other areas it states meanings for.

## Provides

| Name | Used by | Defined in |
|---|---|---|
| `ContentCategory`, `LayerOfCategory`, `IdentityKind`, `InvalidationRule` | DOM tests, PERF, PER (to classify stored and cached values) | lifecycle.md §1.1 |
| The run key `(SimRunKey, u64)` (the u64 is the step count of contracts §7.1) for a live simulation and `ContentHash` for a recorded run | PHY, ANI, UI | lifecycle.md §1.2; physics/recording-modes.md §2.5 |

## Consumes

| Owner | Identifier or name | What DOM needs from it |
|---|---|---|
| DATA | `Project`, `Document`, `DocumentKind` (ten variants), `Asset`, `Node`, `Component`, `Provenance`, `DerivationKey`, `Id<T>`, `Id::<T>::derived` (kind-separated, ADR-0209) | Every concept of concepts.md and every example of examples.md. |
| DATA | `AssetLocator`, `build_asset_locator`, `locate` (project-document.md §1.3) | The cross-document resolution of REQ-DOM-011 and the scene examples. Replaces `asset_index` (ADR-0210). |
| DATA | `term:asset` (data-model/components.md §7) | The one definition of asset. domain/concepts.md refers to it and does not restate it (DEF-DOM-R1-008). |
| DATA | `DocumentMetadata`, `ModelError`, the validator | The examples' validation (REQ-DOM-010). |
| SYN | `GeneratorInstance` (id, generator, version, overrides, seed, label), `GenNodeKey` (a `SmolStr` newtype), the mount rule that an instance is mounted by `Asset::generator_mounts`, not by a field of the instance | examples.md §3. |
| ENV | `Scene`, `SceneObject`, `ObjectContent`, `AssetRef` (environments/model-scene.md §3) | examples.md §4.2 and §4.3. The ENV values of the forest scene (`climate`, `atmosphere`, `layers`, `chunking`, `lod`, `wind`, the `Terrain` of `ter_…H`) are written there in full, from ENV's canonical fixture (`environments/canonical-fixture.md`); ENV's fixture must use the JSON form of serialization.md §6 (raised with this change). ENV must also cite the DATA rows R27 to R33 and `AssetLocator`, not `asset_index`. |
| RIG, GEO, RAS, ART, ANI | Not consumed by the examples. The owner component payloads of a real hound are not written in examples.md (§2.2), which lists their keys and owners. | examples.md §2.2 |
| PHY | `SimRecording` (no prefix; content-addressed), `SimRunKey`, the step rule and the reset rule; the owner of the run key | physics/recording-modes.md §2.5; lifecycle.md §1.2 (DEF-DOM-R1-007, DEF-DOM-R3-420). |
| PER | The open set is a session preference; the `Document` object embeds its assets (ADR-0211) | concepts.md §4; lifecycle.md C1 persistence. |
| ARCH | `SessionState::open_projects`; `Seed`, `StreamKey`; `ActorId`; the `DerivedStore` slot for `AssetLocator` | concepts.md §4; examples.md §3.1 (seed); data-model/project-document.md §1.2. |
| ART | `ColorRamp`, `Material`, the `ArtDirection` value (no id; prefix row removed, DATA prefixes.md) | examples.md (MaterialRef) and lifecycle C4 inputs. |
| EDIT | `OverrideLayer` (`ovl`), the bake closure rule (asset-node.md §7) | examples.md §3.2; lifecycle C2 to C1. |

## Contract issues

1. **`contracts.md` §3 and the category table.** DOM follows contracts §3 exactly. No change is requested. The
   classification of simulation state (C5) has two layers (session for the live state, derived for recorded runs);
   lifecycle.md §1 has one row for each of the two, and `ContentCategory` has one variant for each row
   (DEF-DOM-R7-126).
2. **Examples use ids that cannot be computed by hand.** Derived ids are BLAKE3 outputs. examples.md §0 defines them
   by `Id::<T>::derived(key)` and the test computes them. The coordinator should accept this as the form of
   a derived id in examples.
