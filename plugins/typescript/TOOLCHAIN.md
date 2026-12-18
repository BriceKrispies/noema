# The TypeScript compiler of a repository (WG-6726)

The checker export (`export/tsexport.cjs`) checks a program with the TypeScript compiler the repository declares, in
exactly that version. A repository built with TypeScript 6.0.3 is checked by 6.0.3, not by the version Noema pins. The
pinned compiler (5.0.2, `pins.json`) is the fallback for a repository that declares none.

`export/toolchain.cjs` finds the version and supplies the compiler. It belongs to the TypeScript plugin; Noema's core
knows nothing of it. `scripts/ts-ingest.sh` runs it as its `toolchain` step, before the stages over the codebase.

```
node plugins/typescript/export/toolchain.cjs resolve --repo DIR --project DIR --pinned DIR --out FILE [--telemetry=PATH]
node plugins/typescript/export/toolchain.cjs list
node plugins/typescript/export/toolchain.cjs clear [VERSION]
```

## The declared version

It walks from the project directory up to the repository root and uses the first declaration it can read exactly:

1. the nearest lockfile:
   * `pnpm-lock.yaml`: the importer of the project's package (else the root importer `.`), its resolved
     `typescript` version, and that package's `integrity`;
   * `package-lock.json`: `packages["node_modules/typescript"]`, with its `version` and `integrity`;
   * `yarn.lock`: the `typescript@` entries, which must name one version, with a sha512 integrity;
   * `bun.lock` (text form): the workspace's own `"<name>/typescript"` entry of `packages`, else the hoisted
     `"typescript"` entry, its version and sha512 integrity;
2. else the nearest `package.json` whose `devDependencies` or `dependencies` names `typescript` with an exact version.

Some declarations are refused by name, never guessed:

* a range with no lockfile to fix it (`ts.toolchain.range-without-lockfile`);
* a lockfile naming several versions (`ts.toolchain.ambiguous`);
* an entry without integrity (`ts.toolchain.lockfile-unreadable`).

With no declaration at all, the pinned compiler is used and the export is exactly what it was before.

The export records a declared compiler. `TOOL` gives its version as before. A `TOOLCHAIN` line follows it with:

* the file the version was declared in;
* the package's integrity;
* the registry tarball it came from.

A pinned export has no `TOOLCHAIN` line.

## The store

Verified compilers live under `%LOCALAPPDATA%\Noema\toolchains\npm\typescript\<version>+<first 16 hex digits of the
sha512>`. An entry holds `package/` (the unpacked tarball) and `entry.json`, which records:

* the name, version, integrity, sha1 shasum and tarball URL;
* where the version was declared;
* the registry signature's key id;
* the provenance attestation's URL, when the registry offers one;
* the Defender results;
* the SHA-256 of every file.

An entry is immutable. Every use rehashes every file of the entry and compares the hashes with that record. A
difference is refused by name (`ts.toolchain.store-changed`), and nothing repairs the entry: clear it and let the
next run fetch it again.

A hit makes no network request. Telemetry shows this: the `ts.toolchain.resolve` span carries `store hit` and
`network_requests 0`.

## A miss: downloading once

Only the official registry (`https://registry.npmjs.org`) is asked, and only over HTTPS. A redirect elsewhere is
refused. The download is refused by name unless every check passes:

* the registry's `dist.integrity` for that version equals the lockfile's (`ts.toolchain.integrity-mismatch`);
* the tarball's sha512 equals that integrity, and its sha1 equals the registry's `shasum`;
* at least one of the registry's ECDSA signatures over `typescript@<version>:<integrity>` verifies with the keys the
  registry publishes at `/-/npm/v1/keys` (`ts.toolchain.unsigned`, `ts.toolchain.bad-signature`);
* Windows Defender (`MpCmdRun -Scan -ScanType 3 -File`) reports no threat in the tarball, and none in the unpacked
  package (`ts.toolchain.defender-threat`).

The tarball is unpacked by `toolchain.cjs` itself. Nothing is installed and no script of the package runs. Only
regular files and directories under `package/` are accepted; a link or a path that leaves the package is refused
(`ts.toolchain.bad-tarball`).

The entry is built in a staging directory next to its final name and renamed into place only after every check
passed. A refused download leaves nothing behind.

Nothing in the repository's own `node_modules` is executed. The export reads the repository's dependencies only as
declaration files, through the compiler from the store.

The exporter runs under the sandbox and reads the store entry's `lib` directory through a read-only grant. Only the
`toolchain` step reaches the network, and it runs outside the sandbox, inside the ingest's job object.

Not verified: the Sigstore provenance attestations the registry may offer. Their URL is recorded in `entry.json` with
`verified: false`.

## Clearing the store

* `node toolchain.cjs list` prints every entry.
* `node toolchain.cjs clear VERSION` removes the entries of one version.
* `node toolchain.cjs clear` removes them all.

You can also delete the directory above by hand. The next ingest that needs a removed version fetches and verifies
it again.

## The programs of a repository (WG-6725, WG-6733)

The export checks the programs the repository's build declares, each as its own program with the compiler its
directory declares, not the project as one program. `tsexport.cjs --units-out` reports the build units (WG-6772, `docs/design/build-units.md`) and `noema units plan` makes the plan. These are the owner's
choices (WG-6733, options (i) and (ii)): they are reversible, and none needs knowledge of a build system (Bazel, Nx,
tsc -b). A reader per build system can replace them if they assign files wrongly.

* **Candidates:**
  * the project's own `tsconfig.json`;
  * every tracked `tsconfig*.json` under the project's directory, outside `node_modules` (NM-52). The list is the
    tracked files of the ingest (`files.txt`), the same input every other stage reads, so an untracked or generated
    configuration is never a candidate. Package-manager workspace declarations are not read: they can sit in any
    enclosing directory (a project inside a larger checkout declares its own), and they need not name every
    directory that has a configuration;
  * every project reference.

  A package often checks its sources and its tests with different configurations (`tsconfig-build.json`,
  `tsconfig-test.json`). A project may also keep the test configuration of all its packages beside its own (Angular's
  `packages/tsconfig-test.json`).
* **Order:** each source file is tried with the configurations that include it, the most specific first. The deepest
  directory comes first; among configurations in one directory, the one that includes the fewest files comes first.
* **Ties:** configurations equal on both counts are tried in name order.
* **Fall-back:** a file a configuration rejects is passed to the next one (`<export>.retry.tsv`), which checks only
  those files. When every configuration of the most specific level rejects it, the next less specific level is tried,
  and so on up to the project's directory (the owner's choice, WG-6733; reversible). Files with the same chain of
  configurations form a group. Each configuration of a group is its own export (`export-<program>.tsx1`); a configuration
  is run once (`--unit N`), its program created once and checking only the files offered to it, and a later one whose earlier
  ones accepted every file is not built. A configuration with the same fingerprint (roots, options, references) as an earlier one
  of its chain is planned as its alias and reads that unit's check.
* **Provenance:** an export of a plan records the configuration that checked and accepted all its files, and that
  configuration's place in its group: `PROGRAM <u16 tsconfig> <rank> <ranks>` (`FORMAT` table in
  `TypeScriptPlugin/Export.lean`).
* **Paths:** `scripts/ts-ingest.sh` takes the project from git (`rev-parse --show-toplevel` plus `--show-prefix`), so a junction or symlink on the way to the project is resolved the same way for the checkout root and the project; the tracked paths are relative to the root, and only those inside the project are candidates (WG-6782, NM-52).
* **Refusals:** a file every configuration of its chain rejects, at every level, is refused by name. It is left out of the export, and
  its errors from every configuration it was checked with go to `<export>.refused.tsv`. The columns are path, line,
  column, code, message and configuration. Errors of a configuration's program itself (an option, a type library: no
  file) are listed under path `-` in that configuration's own `<export>.refused.tsv` and are not passed on. Every other file
  is exported and goes on to census, translation and l2.
