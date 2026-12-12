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
directory declares, not the project as one program. `tsexport.cjs --plan-out` writes the plan.

* **Candidates:** every `tsconfig*.json` in the directory of a workspace package inside the project, plus every
  project reference. Workspace packages come from `pnpm-workspace.yaml` `packages:` or `package.json` `workspaces`.
* **Why every `tsconfig*.json`:** a package often checks its sources and its tests with different configurations
  (`tsconfig-build.json`, `tsconfig-test.json`). Taking all of them needs no knowledge of the build system (Bazel,
  Nx, tsc -b). This is the owner's choice (WG-6733): it is reversible, and a per-build-system reader can replace it
  if it assigns files wrongly.
* **Which program a file belongs to:** each source file goes to the most specific configuration that includes it. A
  deeper directory comes first; within one directory, the configuration that includes fewer files comes first.
* **Ties:** when two configurations of one directory include the same files, neither is more specific, so the plan
  takes them in name order. Angular is an example: its `tsconfig-build.json` and `tsconfig-test.json` include the
  same files and differ only in types. This order is a placeholder, not a decision (see WG-6733).
* **The rest:** the project's own `tsconfig.json` takes every file no other program claimed. A configuration left
  with no files is dropped.
* **Refusals:** a file its checker rejects is refused by name. It is left out of the export, and its errors are
  written to `<export>.refused.tsv` (path, line, column, code, message). Errors of the program itself are listed
  under path `-`. Every other file is exported and goes on to census, translation and l2.
