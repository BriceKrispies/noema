# A bare ingest root from a strict render (WG-7198)

`scripts/rendered_root.py` takes the exact selection used by strict checkout,
a separately authenticated boundary document, and one rendered directory.
It has no argument for a predecessor repository, store, index or revision.
The coordinator must freeze the boundary SHA-256 independently of the
renderer. Keep both metadata files outside the render.

```sh
python -I -B scripts/rendered_root.py plan boundary.json "$PIN" selection.json
python -I -B scripts/rendered_root.py build boundary.json "$PIN" selection.json "$RENDER" "$FRESH"
noema --db "$NEW_DB" ingest "$FRESH"
```

Use absolute local paths for the render and the absent output. The output's
existing parent and the render must be outside repositories. Give the output
the predecessor's repository name. The ordinary ingest resolver uses this
basename for source identity. It recognizes the explicit bare root by
`HEAD` and `objects`, so no working tree, enclosing Git repository or
Git executable is needed.

## Inputs

The selection is the UTF-8 JSON byte sequence pinned by
`checkout --selection-sha256`. Its fields are `snapshot`, `root`,
`rootContent`, `toolHashes` and `entries`. Each entry carries `path`,
`mode`, `gitBlob`, `sha256`, `writer` and `step`. The bridge checks
the full-repository root identity and the writer step identity where
present. The trusted upstream checkout establishes writer provenance.
The bridge can check agreement with those outputs but cannot establish
how an arbitrary directory was produced.

The boundary is a UTF-8 JSON object with exactly these fields.

| Field | Meaning |
| --- | --- |
| `repo` | The predecessor's repository basename |
| `tree` | Its full root Git tree SHA-1, without a subtree suffix |
| `scope` | `census` for every included path or `release` for a separately determined projection |
| `selectionSha256` | SHA-256 of the exact selection document |
| `includedSha256` | Independent digest of all required paths, modes and content hashes in this scope |
| `exclusions` | Sorted unique literal rules from the pinned root `.noemaignore`, with optional leading slash removed and directory slash retained |
| `frontier` | Array of omitted Git entries, each with `path`, six-digit `mode` and SHA-1 `oid` |

For the included digest, sort paths by UTF-8 bytes and concatenate
`path NUL mode NUL sha256 LF` for each file. Hash that byte sequence
with SHA-256. Use lowercase hexadecimal and Git modes `100644` and
`100755`. Never case-fold or normalize the stored path spelling.

Supply a non-overlapping frontier of omitted entries. Stop at every
directory excluded by a rule. For example, an ignored `docs/` contributes its
`docs` tree entry with mode `040000` and its Git object name.
No excluded object is fetched. A census permits only omissions covered
by the rendered policy. For separate file rules within an included
directory, supply each excluded file. A normalized rule beginning with
`#` or `!` is a literal path anchored with `/` in the policy file.
A release may also omit other entries, reported separately in `omitted`.
Prefer a single tree entry for a wholly omitted release directory.
The report lists the pinned frontier, so listing descendants instead
can change the reported paths while preserving both tree identities.
Include the root policy file whenever present.
The release selection authority determines which files the release needs.

## What the receipt measures

`plan` recomputes the predecessor Git tree from the selection and
frontier. It also computes `projectedTree` from the selected paths
alone. It reports the predicted tree comparison and leaves
`modesCertified` false. A changed included blob cannot be explained
by an omitted directory because the full tree must still match and the
independent included digest must also match.

`build` additionally checks every directory entry, exact mode, SHA-256,
Git blob and the literal exclusion policy against the render. It writes
only selected blobs, their trees, a fixed parentless commit, a detached
`HEAD` and empty `refs` into a new private directory. It reopens the
loose objects and publishes the directory by rename. Compare `tree`,
`commit` and `observedIncludedSha256` across renders. `sameGitTree`
compares with the full predecessor tree. A matching included digest
covers only the declared scope. The ingest root ID also depends on the
full tree and active ingest tools. This comparison establishes neither
snapshot equality nor a build or behavior result.

The coordinator supplies trusted Python and a local POSIX filesystem
with meaningful Unix modes, no-follow opens and stable directory
descriptors. Reserve the inputs and output parent against concurrent
modification. The bridge rejects links, unknown Unicode scalars, portable
name collisions, ambient Git object redirects and enclosing repositories.
Windows supports metadata planning and refuses construction. The script
does not enforce process isolation or establish the trustworthiness of
its pins. Run `python -B scripts/check-rendered-root.py` against the built
stack for the Git oracle, scope controls and host-specific checks.
