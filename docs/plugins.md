# Plugins

Noema's core (`Noema`, `NoemaShell`) holds only general capabilities. Code for one codebase or one
toolchain lives in a plugin: a directory with its own Lean libraries, executables and data. The
proposal for language plugins is `docs/proposals/codebase-plugins.md`; the first plugin is the
nyn plugin in `plugins/nyn`.

The core never imports a plugin. A plugin imports the core. `lake build Noema NoemaShell noemacli
noemaaudit` builds and audits the core alone.

## What a plugin contributes

1. **Lean modules.** A plugin adds a `lean_lib` whose `srcDir` is the plugin directory, for example
   `lean_lib NynPlugin where srcDir := "plugins/nyn"; globs := #[.submodules `NynPlugin]`. Its modules
   import the core's modules (and other libraries of the package) freely. Its names live under its own
   namespace (`NynPlugin.*`).
2. **Shell methods.** A `NoemaShell.Plugin` (`NoemaShell/Plugin.lean`) lists RPC methods as
   `methods : FilePath → List ShellMethod`, given the repository root the shell runs in. Core methods
   are registered by the core; plugin methods are only added by the plugin's executable.
3. **Benchmarks.** `Plugin.bench : Bench.Extension` adds a benchmark backend (a `backend` name and a
   function from a benchmark spec to a measurement), suite entries committed by `bench.init` (from its
   parameters), and CLI flags (`--flag VALUE` sets a parameter).
4. **Executables.** A plugin executable is the shell's `main` with the plugin list:
   `def main (args : List String) : IO UInt32 := mainWith [NynPlugin.plugin] args`, where `mainWith` is the shell's entry point in `NoemaShell/Shell.lean` (`NoemaShell/Main.lean` is the core executable: `mainWith []`)
   (`plugins/nyn/NynPlugin/Main.lean`, built as `noema-nyn`). Tools that are not shell commands
   (`noema-nmir-test`) are ordinary `lean_exe`s rooted in the plugin.
5. **Scripts and data.** Plugin-only files (PowerShell supervisors, golden manifests, example requests)
   live under the plugin directory. Its paths are passed to the core as parameters, never assumed.

## The general harness

`NoemaShell/Harness.lean` is the core's part of an equivalence harness: a run of a pinned executable
in the sandbox, with the inputs copied into a fresh directory, a fresh run directory that is never
reused, the GPU lock wrapper, the sandbox driver's `EXIT` line, the `SHUTDOWN` convention of
supervisor scripts, file hashes, manifest parsing and checks, and a contact sheet. A plugin describes a
run with a `Harness.Config` (the executable, grants, inputs, limits, driver, answer rules, environment
record) and calls `Harness.run`. The nyn plugin's `render.poses` is the first user
(`plugins/nyn/NynPlugin/Render.lean`).

## Trace replay (WG-6271)

`NoemaShell/Replay.lean` replays a recorded host trace through a pinned executable: the executable gets the
recorded host responses and its emitted commands are compared with the recorded command stream. A plugin converts
its own trace to the format below and calls `NoemaShell.Replay.replay`.

- **Trace file** (`trace.jsonl`, UTF-8): one JSON object per line, one line per step, in order:
  `{"in": "<the step's host responses, one line>", "out": ["<command>", ...]}`. `in` has no line break; each
  command is one non-empty line, not `END`.
- **Protocol to the executable**: stdin carries one line per step (the `in` text, then a line break), all steps,
  then end of input. stdout carries, per step, its commands one per line and then one line `END`, and nothing else.
  Exit code 0 and no sandbox limit hit are required.
- **Verdicts**: `refused` (the trace lies inside a read grant, which is checked before launch; the run ended
  abnormally), `divergent` (the first differing command, or a different step count, or output after the last
  `END`; the step, command index, expected and actual line are reported), `replayed` (every step equal; the
  command count and the SHA-256 stream hash are computed by the harness from the bytes received and from the trace).
- **Limits**: the executable is never granted the trace and never sees it except through stdin; stdout is capped at
  16 MiB by the sandbox, so a larger stream is divergent (its `END` markers are lost) and must be split into steps
  per run. The comparison covers the recorded trace only.

Stand-ins for tests: `tools/replay/*.c`, run by `noema-replay-test`.

## Adding a plugin

1. Create `plugins/<name>/<Name>Plugin/` with its modules, and a `lean_lib <Name>Plugin` in
   `lakefile.lean` with `srcDir := "plugins/<name>"`.
2. Write `<Name>Plugin.plugin : NoemaShell.Plugin` with the methods and benchmark contributions.
3. Add a `lean_exe` whose root is a `Main` module calling `mainWith [...]` from `NoemaShell.Shell`, if the plugin
   needs the shell.
4. Keep the core free of the plugin's names. Check with
   `grep -ri "<name>" Noema/ NoemaShell/`; a comment that names a plugin as an example is the only
   allowed hit.
5. Register the plugin's theorems and capabilities in `manifest/` as for the core. The audit covers
   the `Noema` modules only; a plugin's own checks are its own.
