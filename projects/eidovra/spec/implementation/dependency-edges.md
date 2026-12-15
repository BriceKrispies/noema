# Implementation dependency edges

Owner: IMPL (integration round 3, fixer `fix-r3-impl`). This file holds the edge list of the dependency graph
and the layer check. The packages and their tables are in [dependency-graph.md](dependency-graph.md); the
packages are defined in [work-packages.md](work-packages.md), [work-packages-2.md](work-packages-2.md) and
[work-packages-3.md](work-packages-3.md).

Every edge below is one `Depends on` entry of a work package. An edge `A --> B` reads "B depends on A", so A is
needed by B. Noema tasks (`WG-…`) are external nodes. The edges were regenerated from the `Depends on` fields;
no edge is listed here that a package does not name, and no `Depends on` entry is missing.

## 1. Edge list

| Package | Depends on (packages) | Noema tasks |
|---|---|---|
| WP-01 | none | WG-6584, WG-6288 |
| WP-02 | WP-01, WP-50 | WG-6291, WG-6579 |
| WP-03 | WP-02, WP-04, WP-50, WP-02 | WG-6579, WG-6581 |
| WP-04 | WP-01, WP-50 | WG-6291 |
| WP-05 | WP-02, WP-04, WP-50 | WG-6584, WG-6291 |
| WP-06 | WP-04, WP-50 | WG-6582, WG-6291 |
| WP-07 | WP-05, WP-06, WP-50 | WG-6579 |
| WP-08 | WP-05, WP-07, WP-50 | none |
| WP-09 | WP-03, WP-06, WP-07, WP-08, WP-11, WP-14, WP-16, WP-17, WP-50 | WG-6291 |
| WP-10 | WP-03, WP-09, WP-50 | WG-6580, WG-6581, WG-6583 |
| WP-11 | WP-05, WP-06, WP-07, WP-08, WP-14, WP-50 | WG-6582, WG-6584 |
| WP-12 | WP-09, WP-11, WP-14, WP-50 | WG-6584 |
| WP-13 | WP-09, WP-11, WP-12, WP-50 | WG-6584 |
| WP-14 | WP-04, WP-05, WP-06, WP-50 | none |
| WP-15 | WP-03, WP-05, WP-06, WP-14, WP-50 | WG-6582 |
| WP-16 | WP-03, WP-05, WP-14, WP-15, WP-50 | WG-6582 |
| WP-17 | WP-05, WP-06, WP-07, WP-08, WP-11, WP-50 | none |
| WP-18 | WP-03, WP-09, WP-17, WP-50 | none |
| WP-19 | WP-05, WP-07, WP-11, WP-20, WP-50 | none |
| WP-20 | WP-03, WP-05, WP-07, WP-50 | WG-6579 |
| WP-21 | WP-16, WP-20, WP-50 | none |
| WP-22 | WP-03, WP-07, WP-20, WP-39, WP-50 | none |
| WP-23 | WP-07, WP-20, WP-50 | none |
| WP-24 | WP-07, WP-08, WP-20, WP-50 | none |
| WP-25 | WP-07, WP-20, WP-24, WP-44, WP-50 | none |
| WP-26 | WP-20, WP-25, WP-44, WP-50 | none |
| WP-27 | WP-03, WP-20, WP-29, WP-37, WP-50 | none |
| WP-28 | WP-01, WP-50 | none |
| WP-29 | WP-02, WP-03, WP-28, WP-38, WP-39, WP-50 | WG-6581, WG-6583 |
| WP-30 | WP-28, WP-29, WP-50 | none |
| WP-31 | WP-09, WP-10, WP-29, WP-30, WP-50 | WG-6583 |
| WP-32 | WP-05, WP-09, WP-11, WP-14, WP-15, WP-17, WP-18, WP-19, WP-29, WP-30, WP-50 | none |
| WP-33 | WP-03, WP-07, WP-08, WP-09, WP-16, WP-20, WP-22, WP-24, WP-29, WP-30, WP-37, WP-41, WP-44, WP-50 | none |
| WP-34 | WP-11, WP-14, WP-15, WP-16, WP-21, WP-31, WP-32, WP-33, WP-50 | none |
| WP-35 | WP-08, WP-17, WP-31, WP-32, WP-33, WP-34, WP-42, WP-44, WP-50 | none |
| WP-36 | WP-02, WP-03, WP-04, WP-05, WP-50 | WG-6581 |
| WP-37 | WP-05, WP-36, WP-50 | none |
| WP-38 | WP-03, WP-05, WP-36, WP-37, WP-50 | none |
| WP-39 | WP-01, WP-02, WP-03, WP-50 | WG-6581 |
| WP-40 | WP-01, WP-02, WP-04, WP-50 | none |
| WP-41 | WP-02, WP-39, WP-40, WP-50 | none |
| WP-42 | WP-37, WP-40, WP-41, WP-50 | none |
| WP-43 | WP-03, WP-10, WP-25, WP-26, WP-29, WP-36, WP-39, WP-41, WP-42, WP-50 | none |
| WP-44 | WP-03, WP-06, WP-07, WP-08, WP-09, WP-50 | none |
| WP-45 | WP-14, WP-15, WP-16, WP-17, WP-44, WP-50 | none |
| WP-46 | WP-03, WP-09, WP-10, WP-18, WP-36, WP-50 | none |
| WP-47 | WP-03, WP-18, WP-46, WP-50 | none |
| WP-48 | WP-01, WP-02, WP-50 | WG-6579 |
| WP-49 | WP-48 | none |
| WP-50 | WP-01 | WG-6291 |
| WP-51 | WP-02, WP-03, WP-04, WP-05, WP-36, WP-50 | none |
| WP-52 | WP-41, WP-42, WP-51, WP-50 | none |
| WP-53 | WP-46, WP-47, WP-51, WP-50 | none |
| WP-54 | WP-16, WP-07, WP-09, WP-51, WP-50 | none |
| WP-55 | WP-14, WP-16, WP-54, WP-51, WP-50 | none |
| WP-56 | WP-19, WP-07, WP-20, WP-51, WP-50 | none |
| WP-57 | WP-07, WP-24, WP-50 | none |
| WP-58 | WP-06, WP-09, WP-10, WP-11, WP-15, WP-51, WP-50 | none |
| WP-59 | WP-17, WP-16, WP-21, WP-51, WP-54, WP-50 | none |
| WP-60 | WP-36, WP-37, WP-38, WP-51, WP-50 | none |
| WP-61 | WP-43, WP-44, WP-45, WP-59, WP-60, WP-50 | none |
| WP-62 | WP-29, WP-30, WP-31, WP-32, WP-33, WP-34, WP-35, WP-51, WP-54, WP-55, WP-56, WP-57, WP-58, WP-59, WP-60, WP-61, WP-50 | none |
| WP-63 | WP-02, WP-03, WP-36, WP-37, WP-38, WP-39, WP-41, WP-60, WP-50 | none |
| WP-64 | WP-36, WP-37, WP-39, WP-41, WP-42, WP-60, WP-63, WP-50 | none |

### 1.1 Noema task edges

Each Noema task is an external node. An edge `A --> B` reads "B starts after A completes". The first three rows
are the build order of ADR-0015 steps 1 to 4; the last column is the first gate that has a package depending on the task
(dependency-graph section 10.1). The slice WG-6579 completes before WP-02 and uses no Eidovra package.

| Noema task | Starts after | Packages that depend on it | First gate |
|---|---|---|---|
| WG-6584 native authoring | none | WP-01, WP-05, WP-11, WP-12, WP-13 | G0 |
| WG-6288 target contract | none | WP-01 | G0 |
| WG-6291 Rust emitter | WG-6288 | WP-02, WP-04, WP-05, WP-06, WP-09, WP-50 | G0 |
| WG-6579 vertical slice | WG-6584, WG-6291 | WP-02, WP-03 (through WP-02), WP-07, WP-20, WP-48 | G1 |
| WG-6581 trusted runtime interface | WG-6579 | WP-03, WP-10, WP-29, WP-36, WP-39 | G1 |
| WG-6582 elementary float functions | WG-6581 | WP-06, WP-11, WP-15, WP-16 | G2 |
| WG-6580 WGSL target | WG-6581 | WP-10 | G4 |
| WG-6583 typed UI view model | WG-6581 | WP-10, WP-29, WP-31 | G4 |

## 2. Layer check

Layers are the labels of the table in [dependency-graph.md](dependency-graph.md) section 5: L0 (WP-01, WP-48, WP-49, WP-50),
L1 (WP-02, WP-03, WP-04), L2 (WP-05 to WP-08), L3 (WP-09 to WP-18), L4 (WP-19 to WP-27), L5 (WP-28 to WP-35),
L6 (WP-36 to WP-40), L7 (WP-41 to WP-47).

Layers do not order the work. An edge that points from a lower layer to a higher-numbered one is allowed; the
gate table of dependency-graph section 10 orders the work. Thirteen edges point to a higher-numbered layer:

| Edge (dependency to package) | Layers |
|---|---|
| WP-39 to WP-22 | L6 to L4 |
| WP-44 to WP-25 | L7 to L4 |
| WP-44 to WP-26 | L7 to L4 |
| WP-29 to WP-27 | L5 to L4 |
| WP-37 to WP-27 | L6 to L4 |
| WP-38 to WP-29 | L6 to L5 |
| WP-39 to WP-29 | L6 to L5 |
| WP-37 to WP-33 | L6 to L5 |
| WP-41 to WP-33 | L7 to L5 |
| WP-44 to WP-33 | L7 to L5 |
| WP-42 to WP-35 | L7 to L5 |
| WP-44 to WP-35 | L7 to L5 |
| WP-02 to WP-48 | L1 to L0 |

Every other edge points from a layer to the same or a lower-numbered layer.

## 3. Acyclicity

The graph is acyclic. The check was made on the edges of section 1 by ordering the packages so that every
package comes after all of its dependencies; the ordering is the gate table of dependency-graph section 10, which
places every package in a gate no later than the gates of its dependencies.

## 4. Graph

Arrows read "is needed by". Noema tasks are external nodes.

```mermaid
flowchart TD
  WG6584["WG-6584 authoring"]
  WG6288["WG-6288 target contract"]
  WG6291["WG-6291 Rust emitter"]
  WG6579["WG-6579 vertical slice"]
  WG6580["WG-6580 WGSL target"]
  WG6581["WG-6581 trusted runtime"]
  WG6582["WG-6582 float functions"]
  WG6583["WG-6583 UI view model"]

  WG6584 --> WP01
  WG6288 --> WP01
  WG6291 --> WP02
  WG6579 --> WP02
  WP01 --> WP02
  WP50 --> WP02
  WG6579 --> WP03
  WG6581 --> WP03
  WP02 --> WP03
  WP04 --> WP03
  WP50 --> WP03
  WP02 --> WP03
  WG6291 --> WP04
  WP01 --> WP04
  WP50 --> WP04
  WG6584 --> WP05
  WG6291 --> WP05
  WP02 --> WP05
  WP04 --> WP05
  WP50 --> WP05
  WG6582 --> WP06
  WG6291 --> WP06
  WP04 --> WP06
  WP50 --> WP06
  WG6579 --> WP07
  WP05 --> WP07
  WP06 --> WP07
  WP50 --> WP07
  WP05 --> WP08
  WP07 --> WP08
  WP50 --> WP08
  WG6291 --> WP09
  WP06 --> WP09
  WP07 --> WP09
  WP08 --> WP09
  WP14 --> WP09
  WP16 --> WP09
  WP17 --> WP09
  WP50 --> WP09
  WG6580 --> WP10
  WG6581 --> WP10
  WG6583 --> WP10
  WP03 --> WP10
  WP09 --> WP10
  WP50 --> WP10
  WG6582 --> WP11
  WG6584 --> WP11
  WP05 --> WP11
  WP06 --> WP11
  WP07 --> WP11
  WP08 --> WP11
  WP14 --> WP11
  WP50 --> WP11
  WG6584 --> WP12
  WP09 --> WP12
  WP11 --> WP12
  WP14 --> WP12
  WP50 --> WP12
  WG6584 --> WP13
  WP09 --> WP13
  WP11 --> WP13
  WP12 --> WP13
  WP50 --> WP13
  WP04 --> WP14
  WP05 --> WP14
  WP06 --> WP14
  WP50 --> WP14
  WG6582 --> WP15
  WP03 --> WP15
  WP05 --> WP15
  WP06 --> WP15
  WP14 --> WP15
  WP50 --> WP15
  WG6582 --> WP16
  WP03 --> WP16
  WP05 --> WP16
  WP14 --> WP16
  WP15 --> WP16
  WP50 --> WP16
  WP05 --> WP17
  WP06 --> WP17
  WP07 --> WP17
  WP08 --> WP17
  WP11 --> WP17
  WP50 --> WP17
  WP03 --> WP18
  WP09 --> WP18
  WP17 --> WP18
  WP50 --> WP18
  WP05 --> WP19
  WP07 --> WP19
  WP11 --> WP19
  WP20 --> WP19
  WP50 --> WP19
  WG6579 --> WP20
  WP03 --> WP20
  WP05 --> WP20
  WP07 --> WP20
  WP50 --> WP20
  WP16 --> WP21
  WP20 --> WP21
  WP50 --> WP21
  WP03 --> WP22
  WP07 --> WP22
  WP20 --> WP22
  WP39 --> WP22
  WP50 --> WP22
  WP07 --> WP23
  WP20 --> WP23
  WP50 --> WP23
  WP07 --> WP24
  WP08 --> WP24
  WP20 --> WP24
  WP50 --> WP24
  WP07 --> WP25
  WP20 --> WP25
  WP24 --> WP25
  WP44 --> WP25
  WP50 --> WP25
  WP20 --> WP26
  WP25 --> WP26
  WP44 --> WP26
  WP50 --> WP26
  WP03 --> WP27
  WP20 --> WP27
  WP29 --> WP27
  WP37 --> WP27
  WP50 --> WP27
  WP01 --> WP28
  WP50 --> WP28
  WG6581 --> WP29
  WG6583 --> WP29
  WP02 --> WP29
  WP03 --> WP29
  WP28 --> WP29
  WP38 --> WP29
  WP39 --> WP29
  WP50 --> WP29
  WP28 --> WP30
  WP29 --> WP30
  WP50 --> WP30
  WG6583 --> WP31
  WP09 --> WP31
  WP10 --> WP31
  WP29 --> WP31
  WP30 --> WP31
  WP50 --> WP31
  WP05 --> WP32
  WP09 --> WP32
  WP11 --> WP32
  WP14 --> WP32
  WP15 --> WP32
  WP17 --> WP32
  WP18 --> WP32
  WP19 --> WP32
  WP29 --> WP32
  WP30 --> WP32
  WP50 --> WP32
  WP03 --> WP33
  WP07 --> WP33
  WP08 --> WP33
  WP09 --> WP33
  WP16 --> WP33
  WP20 --> WP33
  WP22 --> WP33
  WP24 --> WP33
  WP29 --> WP33
  WP30 --> WP33
  WP37 --> WP33
  WP41 --> WP33
  WP44 --> WP33
  WP50 --> WP33
  WP11 --> WP34
  WP14 --> WP34
  WP15 --> WP34
  WP16 --> WP34
  WP21 --> WP34
  WP31 --> WP34
  WP32 --> WP34
  WP33 --> WP34
  WP50 --> WP34
  WP08 --> WP35
  WP17 --> WP35
  WP31 --> WP35
  WP32 --> WP35
  WP33 --> WP35
  WP34 --> WP35
  WP42 --> WP35
  WP44 --> WP35
  WP50 --> WP35
  WG6581 --> WP36
  WP02 --> WP36
  WP03 --> WP36
  WP04 --> WP36
  WP05 --> WP36
  WP50 --> WP36
  WP05 --> WP37
  WP36 --> WP37
  WP50 --> WP37
  WP03 --> WP38
  WP05 --> WP38
  WP36 --> WP38
  WP37 --> WP38
  WP50 --> WP38
  WG6581 --> WP39
  WP01 --> WP39
  WP02 --> WP39
  WP03 --> WP39
  WP50 --> WP39
  WP01 --> WP40
  WP02 --> WP40
  WP04 --> WP40
  WP50 --> WP40
  WP02 --> WP41
  WP39 --> WP41
  WP40 --> WP41
  WP50 --> WP41
  WP37 --> WP42
  WP40 --> WP42
  WP41 --> WP42
  WP50 --> WP42
  WP25 --> WP43
  WP26 --> WP43
  WP39 --> WP43
  WP41 --> WP43
  WP42 --> WP43
  WP50 --> WP43
  WP03 --> WP44
  WP06 --> WP44
  WP07 --> WP44
  WP08 --> WP44
  WP09 --> WP44
  WP50 --> WP44
  WP14 --> WP45
  WP15 --> WP45
  WP16 --> WP45
  WP17 --> WP45
  WP44 --> WP45
  WP50 --> WP45
  WP03 --> WP46
  WP09 --> WP46
  WP10 --> WP46
  WP18 --> WP46
  WP36 --> WP46
  WP50 --> WP46
  WP03 --> WP47
  WP18 --> WP47
  WP46 --> WP47
  WP50 --> WP47
  WG6579 --> WP48
  WP01 --> WP48
  WP02 --> WP48
  WP50 --> WP48
  WP48 --> WP49
  WG6291 --> WP50
  WP01 --> WP50
```

## Generated vectors in the gates (rulings-r1 R13.1)

| Vector file | Producing work package | Command run once by the coordinator at that gate |
|---|---|---|
| `vectors/limb-hashes.tsv` (`V-LIMB-SEM`, `V-LIMB-GRAPH`) | WP-11, on top of the encoding and hashing of WP-04 | `conformance vectors limb-hashes` |
| `vectors/token-digest.tsv` (`V-TOKEN-DIGEST`) | WP-41 | `conformance vectors token-digest` |
| `vectors/cache-key.tsv` (`V-CACHE-KEY`) | WP-03, from `memo_key` (incremental-computation.md section 1.1; consumed by TEST-ARCH-138, AC-ARCH-093.2) | `conformance vectors cache-key` |
| `vectors/env-fingerprint.tsv` (`V-ENV-FINGERPRINT`) | WP-18, from `MemberFingerprint` (environments/scatter.md section 6.1; consumed by TEST-ENV-119) | `conformance vectors env-fingerprint` |
