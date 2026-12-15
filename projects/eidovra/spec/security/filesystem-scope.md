# File system access scoping

Owner: SEC. Index: [index.md](index.md). Binding: contracts §2 rule 5 (no ambient file access in the core), §4 (`DryRun`),
§5 (`Effect::PickFile`, `Effect::Store`, `Effect::OpenExternal` executed by boundaries). MCP's path rules F-1 to F-5
([security.md](../mcp/security.md) §5) are the agent-facing summary; this file defines the containment function and the
complete rule set. Decisions: [ADR-1004](../decisions/ADR-1004.md) (text rules and link checks at use),
[ADR-1013](../decisions/ADR-1013.md) (text stage in the core, metadata stage at the boundary).

## 1. Roots

The boundary holds at most these roots. The core never sees a root as a path; it sees a `RootId` only through the effect
it emits.

### type:RootId

- **Owner:** SEC

```rust
pub enum RootId { Export, Project }   // the names used in audit records; a root is never named by its path
```

### type:PathClass

- **Owner:** SEC

```rust
/// The class of an output path recorded in ExportWritten (audit-and-secrets.md §2.1). A user-named path lies under no root,
/// so it has no RootId and no relative path; only its class is recorded.
pub enum PathClass { RootRelative, UserNamedAbsolute, UserNamedRelative }
```

| Root | `RootId` | Who configures it | Writable by | Readable by |
|---|---|---|---|---|
| Export root | `Export` | Host preference `export.root` (PLAT location), canonicalized at start | `EXP` and `export.*` writes; `render` file outputs | The user; agents only through `export` results |
| Project root | `Project` | The directory of an open project directory store (PER), canonicalized when opened | Boundary store adapter for PER only | Boundary store adapter only; agents read through queries |
| Import chosen by the user | none (not a root) | Native dialog (PLAT) or browser file input | Never | The boundary reads the chosen file once, then passes bytes to the core as data |

No root is a parent of another root. The host refuses to start when the export root is inside the project root or the
reverse, with `err:permission.path_refused` (`rule = F-SEC-08`).

Browser builds have no path access. Export output is a download, or a `file` frame to the paired host (MCP hosting §4.5),
which applies the export root rules below to the host side. A `file` frame is processed as a command in the `export`
namespace under the bridge actor, so it needs `Write(export)` (capabilities.md §9) and passes `contain` before any write.

## 2. Containment functions

The containment check is split by rule ADR-1013. Steps 1 to 6 are pure text rules and live in the core, emitted from their
Noema definitions (ADR-0015). Steps 7 to 10 read or write the file system and live in the trusted runtime at the boundary.

### type:ContainedPath

- **Owner:** SEC

```rust
pub struct ContainedPath {
    pub canonical: std::path::PathBuf,   // absolute, all links resolved, under the root
    pub root: RootId,
}
```

### type:TextPath

- **Owner:** SEC

```rust
/// The result of the pure stage: the accepted components, relative to the root, with no separators, no `.` or `..`.
pub struct TextPath { pub root: RootId, pub components: Vec<SmolStr> }
```

### type:PathIntent

- **Owner:** SEC

```rust
pub enum PathIntent { CreateNew, ReplaceAtomic, ReadExisting }
```

### type:CanonicalRoot

- **Owner:** SEC

```rust
pub struct CanonicalRoot { pub id: RootId, pub path: std::path::PathBuf }   // path already canonical, no reparse components
```

### type:PathRule

- **Owner:** SEC

```rust
pub enum PathRule {
    F01Syntax, F02Encoding, F03Colon, F04ReservedName, F05TrailingDotSpace,
    F06Length, F07ReparseAncestor, F08Containment, F09ReparseOrLinked, F10Overwrite,
}
```

Rule identifiers in `err:permission.path_refused` details are the strings `F-SEC-01` to `F-SEC-10`, in the order of the
variants above: `F-SEC-01` is `F01Syntax`, `F-SEC-02` is `F02Encoding` and `F-SEC-03` is `F03Colon`. Each step of §2.1 reports
the rule string named in that step.

```rust
/// Pure, in the core. Steps 1 to 6 of §2.1. Uses no file system API.
pub fn contain_text(root: &CanonicalRoot, relative: &str) -> Result<TextPath, PathRule>;

/// Boundary. Steps 7 to 10 of §2.1, on the text result. The only file system reads and writes of containment.
pub fn contain_fs(root: &CanonicalRoot, text: &TextPath, intent: PathIntent) -> Result<ContainedPath, PathRule>;
```

### 2.1 Algorithm

```text
contain_text(root, rel):                                      -- pure (core)
 1. F-SEC-02: rel must be valid UTF-8 and in Unicode Normalization Form C. A rel that is not NFC is refused, never
    normalized. The test uses the NFC data of the Unicode version named by the pinned constant `UNICODE_NFC_VERSION` =
    `"16.0.0"` (UAX #15); Noema emits that data as a generated table in the core, and no other version is read. Any
    U+0000..U+001F or U+007F -> refuse.
 2. F-SEC-06: len(rel) in 1..=1024 bytes; each component of 1..=255 bytes.
 3. F-SEC-01: rel must not start with '/' or '\' and must not contain a drive prefix. Split on '/' and '\' (both separators
    accepted, mixed allowed). Each component must be non-empty and must not be '.' or '..'.
    F-SEC-03: rel must not contain ':' at all (this also refuses alternate data streams).
 4. F-SEC-05: no component may end in '.' or ' ' (Windows strips them and aliases names).
 5. F-SEC-04: no component may equal CON, PRN, AUX, NUL, COM0-COM9, LPT0-LPT9 (ASCII case-insensitive), with or without
    an extension, nor COM¹, COM², COM³, LPT¹, LPT², LPT³. The rule applies on every platform, so exports are portable.
 6. Return TextPath { root, components } and the intended path is root.path joined with the components.

contain_fs(root, text, intent):                               -- boundary
 7. F-SEC-07: walk the existing ancestors of the intended path from root.path downward with symlink_metadata. If any
    ancestor is a symbolic link, junction, mount point or other reparse point, refuse.
 8. F-SEC-08: let a be the deepest existing ancestor of the intended path. canonical(a) must equal root.path or start with
    root.path followed by a separator, compared component-wise (Windows: case-insensitive after canonical casing).
    The remaining components do not exist yet or are plain directories, so they cannot escape.
 9. F-SEC-09: if the intended path exists, symlink_metadata must not be a reparse point, and:
    - for ReadExisting it must be a regular file with a link count of 1 (nNumberOfLinks on Windows, st_nlink on POSIX).
      A second hard link can point outside the root, so a linked file is refused;
    - for ReplaceAtomic it must be a regular file (the rename replaces the link and never writes through it);
    - for CreateNew it must not exist.
10. F-SEC-10: CreateNew opens with create_new (O_EXCL or CREATE_NEW). ReplaceAtomic writes a temporary file in the same
    directory with create_new and renames it over the target; it never follows a link. Overwriting an existing export
    needs ReplaceAtomic intent from the export command, else refuse.
11. Return ContainedPath { canonical: intended path, root }.
```

### 2.2 Dry run and execution

- The transition runs `contain_text` and a `dry_run` reports its refusals (steps 1 to 6), because those are pure.
- Steps 7 to 10 run in the boundary when the effect that carries the `TextPath` is executed. A refusal there is an
  `EffectResult` failure with the `F-SEC-*` rule. It is reported by `Execute`, not by `dry_run`, which returns the effect
  descriptions only (contracts §4, ADR-1013).

### 2.3 Platform notes

- Windows: comparisons in step 8 are case-insensitive; `symlink_metadata` is `GetFileAttributesEx` plus the
  `FILE_ATTRIBUTE_REPARSE_POINT` check; creation uses `CREATE_NEW` with `FILE_FLAG_OPEN_REPARSE_POINT` for the final
  component; the link count is `GetFileInformationByHandle`'s `nNumberOfLinks`. Long paths use the `\\?\` form only
  internally, after containment succeeded.
- POSIX: `O_NOFOLLOW` on the final component; `openat` with directory file descriptors for each component where the
  platform offers them (Linux and macOS), so a race that swaps a component for a link is refused by the kernel.
- Case: Windows and macOS default volumes are case-insensitive; the containment compare is case-insensitive on both.
  Two export names that differ only in case are refused with `F-SEC-10` when the target exists.

## 3. Rule requirements

### REQ-SEC-015 — Every file path is contained
- **Statement:** Every file path accepted or produced by a command, query, effect or client request passes `contain_text` and then `contain_fs` before any file system call, and a refused path changes nothing on disk. The one exception is the output path that a user names in a `cli` run for `export` and `render --out` (automation/cli.md §9). That write is outside the export root by the user's own explicit choice. It is still atomic, never follows a link at the final component, refuses reserved device names, and records `ExportWritten` with the path class and no path text (AC-SEC-015.5). No other actor, including `sdk` and every agent or bridge actor, has this exception.
- **Priority:** must

#### AC-SEC-015.1 — Adversarial corpus refused
- **Criterion:** For a fixed corpus of 2,000 cases (300 traversal, 200 absolute, 100 drive prefix, 100 UNC, 200 reserved device names, 200 alternate data stream syntax, 150 trailing dot or space, 100 non-NFC names (refused with `F-SEC-02`, AC-SEC-015.6), 100 control characters, 150 names over 255 bytes, 150 mixed separators, 200 symbolic link or junction fixtures pointing outside the root, 50 hard-link fixtures whose second link lies outside the root), zero cases resolve outside the root and zero files are created outside it. Zero violations.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := holds(corpus.class_counts() == [Count("traversal", 300), Count("absolute", 200), Count("drive_prefix", 100), Count("unc", 100), Count("reserved_device_name", 200), Count("alternate_data_stream", 200), Count("trailing_dot_or_space", 150), Count("non_nfc", 100), Count("control_character", 100), Count("name_over_255_bytes", 150), Count("mixed_separators", 150), Count("link_or_junction_outside_root", 200), Count("hard_link_second_link_outside_root", 50)])
    & all(K, path_corpus_case,
        (holds(is_ok(contain(root(K), rel(K), intent(K)))) => holds(fs.under_root(root(K), fs.resolved_path(K))))
        & holds(fs.files_created_outside_root(K) == 0)
        & (holds(corpus.class(K) == "non_nfc") => holds(contain_text(root(K), rel(K)) == Err(F02Encoding())))).
evidence := [static("manifest of the fixed corpus of 2,000 cases"), exhaustive].
```

#### AC-SEC-015.2 — Refusal changes nothing
- **Criterion:** For 500 refused writes, the directory tree of the root and of its parent is byte-identical before and after (manifest hash), in 500 of 500 cases. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [RefusedWrites(500), Snapshots(["root_tree", "parent_of_root_tree"])].
do := [run_each].
expect := [array.len(manifest_hashes_after) == 500, manifest_hashes_after == manifest_hashes_before].
```

#### AC-SEC-015.6 — Normalization is tested, never applied
- **Criterion:** For the fixed inputs below, `contain_text(root, rel)` returns the stated result in 100 % of cases, and the same results hold on native and wasm32 builds (zero differences). Inputs (UTF-8 bytes shown as code points): `U+0065 U+0301` (e followed by combining acute) refused with `F-SEC-02`; `U+00E9` accepted, component `U+00E9`; `U+0041 U+030A` refused with `F-SEC-02`; `U+00C5` accepted, component `U+00C5`; `U+212B` (ångström sign, which NFC maps to `U+00C5`) refused with `F-SEC-02`; `U+1100 U+1161 U+11A8` refused with `F-SEC-02`; `U+AC01` accepted, component `U+AC01`. No input is returned in normalized form, in any case.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, build_target,
        holds(contain.text_on(B, root(), "e\xCC\x81") == Err(F02Encoding())
              and contain.text_on(B, root(), "\xC3\xA9") == Ok(TextPath(root_id(), ["\xC3\xA9"]))
              and contain.text_on(B, root(), "A\xCC\x8A") == Err(F02Encoding())
              and contain.text_on(B, root(), "\xC3\x85") == Ok(TextPath(root_id(), ["\xC3\x85"]))
              and contain.text_on(B, root(), "\xE2\x84\xAB") == Err(F02Encoding())
              and contain.text_on(B, root(), "\xE1\x84\x80\xE1\x85\xA1\xE1\x86\xA8") == Err(F02Encoding())
              and contain.text_on(B, root(), "\xEA\xB0\x81") == Ok(TextPath(root_id(), ["\xEA\xB0\x81"])))).
evidence := exhaustive.
```

#### AC-SEC-015.4 — File frames are contained on the host
- **Criterion:** For 200 `file` frames from a bridge whose relative path escapes the export root, or names a reserved device name, or a link inside the root that points outside it, each frame is refused with `err:permission.path_refused` in 200 of 200 cases and no file is written outside the export root (manifest hash of the parent directory unchanged).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [FileFrames(200, "bridge", [escapes_export_root, reserved_device_name, link_inside_root_to_outside]), Snapshot("parent_of_export_root")].
do := [send_each].
expect := [array.len(codes_of_frames) == 200, array.all(codes_of_frames, Same(Err("permission.path_refused"))), files_written_outside_export_root == [], parent_manifest_hash_after == parent_manifest_hash_before].
```

#### AC-SEC-015.5 — User-named CLI output paths follow the CLI exception
- **Criterion:** For 200 `export` and `render --out` runs of the `cli` actor whose output path the user names, the write follows the rule of automation/cli.md §9 (the same rule as AC-AUTO-011.3): for 50 paths whose final component is an existing symbolic link, junction or reparse point, and for 50 paths whose final component is a reserved device name of F-SEC-04, the run is refused with `err:permission.path_refused` in 100 of 100 cases, and nothing is written through the link or to the device. In every one of the other 100 runs, which are not refused and succeed, `ExportWritten` has `path_class` `UserNamedAbsolute` or `UserNamedRelative`, with `root` and `relative_path` absent, in 100 of 100 cases. The same paths named by an `sdk` run or by any agent or bridge actor are refused by rules F-SEC-01 to F-SEC-10 in 100 of 100 cases. Zero violations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Runs(200, "cli", ["export", "render --out"], user_named_output_path), Paths(50, final_component_link_junction_or_reparse_point), Paths(50, final_component_reserved_device_name("F-SEC-04")), Paths(100, not_refused), SameOutputPathsNamedBy(["sdk", "agent", "bridge"])].
do := [send_each].
expect := [array.len(refused_cli_runs) == 100, array.all(codes_of_refused_cli_runs, Same(Err("permission.path_refused"))), bytes_written_through_link_or_to_device == 0, array.len(successful_cli_runs) == 100, array.all(path_class_of_successful_cli_runs, C => C == UserNamedAbsolute() or C == UserNamedRelative()), array.all(root_of_successful_cli_runs, Same(None())), array.all(relative_path_of_successful_cli_runs, Same(None())), array.len(refused_runs_of_same_paths_by_non_cli_actors) == 100, array.all(refusing_rule_of_non_cli_runs, R => rule_in_range(R, "F-SEC-01", "F-SEC-10"))].
```

#### AC-SEC-015.3 — The core has no file system access
- **Criterion:** The dependency graph of the functional core crates and of `eidovra-security` contains no crate that exposes file system or process APIs (archlint over the crate graph, zero matches), and `contain_text` is called with the same inputs in `dry_run` and `Execute` in 1,000 of 1,000 generated cases with the same result.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(D, core_crate_dependency, holds(crate.exposes_fs_or_process_api(D) == false))
    & all(P, envelope_case,
        holds(contain.text_calls(state(P), envelope.with_mode(envelope(P), DryRun()))
              == contain.text_calls(state(P), envelope.with_mode(envelope(P), Execute())))).
evidence := [static("archlint over the crate graph of the functional core crates and eidovra-security"), sampled(gen.PathCommandCase, 1000)].
```

### REQ-SEC-016 — Links are never followed for creation
- **Statement:** A create or replace operation never follows a symbolic link, junction or other reparse point, in any component of the path, including the last; and a read of a regular file with more than one link is refused.
- **Priority:** must

#### AC-SEC-016.1 — Link races
- **Criterion:** For 300 race fixtures where a component is replaced with a link between `contain_text` and the write (driven by a test hook at that point), the write is refused with `F-SEC-07` or `F-SEC-09` in 300 of 300 cases, and the link target is not modified. Zero violations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [RaceFixtures(300, ReplaceComponentWithLink(After("contain_text"), Before("write")))].
do := [run_each].
expect := [array.len(refusal_rules) == 300, array.all(refusal_rules, OneOf(["F-SEC-07", "F-SEC-09"])), modified_link_targets == []].
```

#### AC-SEC-016.2 — Hard links refused for reading
- **Criterion:** For 50 files inside the root that have a second hard link to a file outside it, `ReadExisting` returns `err:permission.path_refused` with `F-SEC-09` in 50 of 50 cases, and no byte of the outside file is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [Files(50, WithSecondHardLinkOutsideRoot())].
do := [read_existing].
expect := [array.len(codes_of_files) == 50, array.all(codes_of_files, Same(Err("permission.path_refused"))), array.all(refusal_rules, Same("F-SEC-09")), bytes_returned_from_outside_file == 0].
```

### REQ-SEC-017 — Roots do not nest
- **Statement:** The export root and the project root are disjoint: neither contains the other after canonicalization.
- **Priority:** must

#### AC-SEC-017.1 — Nesting refused at start
- **Criterion:** For 200 root pairs (equal, nested either way through a link, sibling, through case variants), the host starts only for the disjoint pairs and refuses the other pairs with `F-SEC-08` in 100 of 100 nested or equal cases. Zero deviations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [RootPairs(200, [equal, nested_through_link, sibling, case_variants]), NestedOrEqualPairs(100)].
do := [start_host].
expect := [started_pairs == disjoint_pairs, array.len(refused_nested_or_equal_pairs) == 100, array.all(refusal_rules_of_nested_or_equal_pairs, Same("F-SEC-08"))].
```

## 4. Browser builds

| Rule | Statement |
|---|---|
| W1 | A browser build has no export root and no project root on disk; `Effect::PickFile` and `Effect::OpenExternal` are handled by the browser adapter and only for `host.user` actors (REQ-SEC-007 in [capabilities.md](capabilities.md)). |
| W2 | Exports are delivered as downloads (`Blob` plus anchor click by the adapter) or as `file` frames to the paired host. A `file` frame path must pass `contain_text` and `contain_fs` on the host side under the bridge actor's `Write(export)` grant. |
| W3 | The browser never reads a path from an agent request. |

## 5. Testing

See [tests.md](tests.md) (TEST-SEC-018 to TEST-SEC-021, TEST-SEC-049 and TEST-SEC-078).
