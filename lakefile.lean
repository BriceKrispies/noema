import Lake
open Lake DSL System

package noema where
  -- Attach the journal to every Lake executable, including future plugin roots.
  moreLinkArgs := #["-Wl,--wrap=lean_run_main", "-Wl,--wrap=lean_io_mark_end_initialization",
                    "-Wl,--wrap=lean_alloc_object", "-Wl,--wrap=lean_alloc_small_object_core"]
  -- Proof integrity: refuse `sorry` warnings as errors at build time.
  moreLeanArgs := #["-DwarningAsError=true"]

/-- The pure semantic core.  Must not import any `Noema.Shell` module (audited). -/
@[default_target]
lean_lib Noema where
  globs := #[.andSubmodules `Noema]

/-- The imperative shell: the only place `IO` effects are interpreted. -/
lean_lib NoemaShell where
  globs := #[.andSubmodules `NoemaShell]

lean_lib NoemaTests where
  globs := #[.andSubmodules `NoemaTests]

/-- Keep buildO's source, platform and argument traces. Add a fingerprint of
the actual compiler, recorder and preprocessor inputs before cache lookup. -/
private def recordedObject (dir obj : FilePath) (src : Job FilePath)
    (args : Array String) : SpawnM (Job FilePath) :=
  src.mapM fun source => do
    let run := fun mode => ({
      cmd := if System.Platform.isWindows then "python" else "python3"
      cwd := some dir
      args := #["-I", "-B", (dir / "scripts" / "inventory_cc.py").toString,
                mode, obj.toString, source.toString] ++ args } : IO.Process.SpawnArgs)
    let stamp ← captureProc (run "--scan")
    addPlatformTrace
    addPureTrace args "traceArgs"
    addPureTrace stamp "native"
    let art ← buildArtifactUnlessUpToDate obj (ext := "o") do
      proc (run stamp)
    return art.path

target sqlite3.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "third_party" / "sqlite" / "sqlite3.c")
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "sqlite3.o") src
    #["-O2", "-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION", "-DSQLITE_DEFAULT_FOREIGN_KEYS=1"]

target noema_sqlite.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_sqlite.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_sqlite.o") src
    #["-I", lean.includeDir.toString, "-I", (pkg.dir / "third_party" / "sqlite").toString, "-O2"]

target noema_sandbox.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_sandbox.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_sandbox.o") src
    #["-I", lean.includeDir.toString, "-O2"]

target noema_checkout.o pkg : FilePath := do
  -- On Windows recordedObject also pins ffi/noema_checkout_win.h by
  -- content in the pre-cache scan and checks the production depfile.
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_checkout.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_checkout.o") src
    #["-I", lean.includeDir.toString, "-O2"]

target noema_bench.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_bench.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_bench.o") src
    #["-I", lean.includeDir.toString, "-O2"]

/-- Telemetry runtime (WG-6265): per-thread rings drained to a file by a background thread. -/
target noema_telemetry.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_telemetry.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_telemetry.o") src
    #["-I", lean.includeDir.toString, "-O2"]

target noema_entry.o pkg : FilePath := do
  let src ← inputTextFile (pkg.dir / "ffi" / "noema_entry.c")
  let lean ← getLeanInstall
  recordedObject pkg.dir (pkg.buildDir / "ffi" / "noema_entry.o") src
    #["-I", lean.includeDir.toString, "-O2"]

extern_lib noemasqlite pkg := do
  let a ← sqlite3.o.fetch
  let b ← noema_sqlite.o.fetch
  let c ← noema_sandbox.o.fetch
  let d ← noema_bench.o.fetch
  let e ← noema_telemetry.o.fetch
  let entry ← noema_entry.o.fetch
  let checkout ← noema_checkout.o.fetch
  let mut objects := #[a, b, c, d, e, entry, checkout]
  for name in [`Noema.Api.Json, `NoemaShell.Journal, `NoemaShell.Telemetry, `NoemaShell.AutoTelemetry] do
    let some m ← findModule? name | error s!"missing journal module {name}"
    objects := objects.push (← m.oNoExport.fetch)
  buildStaticLib (pkg.staticLibDir / nameToStaticLib "noemasqlite") objects

target syntaxExporter pkg : FilePath := do
  let dir := pkg.dir / "plugins" / "syntax" / "exporter"
  let files := #["Cargo.toml", "Cargo.lock", "src/main.rs", "src/serve.rs", "src/tel.rs", "src/inputs.rs",
    "src/embedded.rs", "src/clang.rs"]
  let deps := Job.collectArray (← files.mapM fun (f : String) => inputTextFile (dir / f))
  let name := (FilePath.mk "nsyn-export").addExtension FilePath.exeExtension
  let dest := pkg.binDir / name
  buildFileAfterDep dest deps fun _ => do
    proc {cmd := "cargo", cwd := dir, args := #["build", "--locked", "--release", "--target-dir", "target"]}
    IO.FS.createDirAll pkg.binDir
    IO.FS.writeBinFile dest (← IO.FS.readBinFile (dir / "target" / "release" / name))

/-- From the package root, `lake -R -KlinkEvidence=true build ...` asks MinGW
LLD for a section map beside each observed PE and member loads in its Lake log.
Lake remembers the option until the next reconfiguration. -/
private def linkEvidenceArgs (name : String) : Array String :=
  if System.Platform.isWindows && (get_config? linkEvidence) == some "true" then
    #["-Wl,--Map=.lake/build/bin/" ++ name ++ ".exe.map", "-Wl,--verbose"]
  else #[]

/-- `noema-lean-index`: the Lean compiler side of the Lean plugin (WG-7048): declaration index, checked sources and the
audit fixture. It links the toolchain runtime, which `noema` must not; the plugin launches it with that environment. -/
lean_exe noemaleanindex where
  exeName := "noema-lean-index"
  root := `LeanElab.Exporter
  srcDir := "plugins/lean"
  supportInterpreter := true
  moreLinkArgs := #["-lLeanExport"] ++ linkEvidenceArgs "noema-lean-index"

input_file pythonSourceExporter where
  path := "plugins/python/exporter/export.py"

input_dir tsExporter where
  path := "plugins/typescript/export"

input_file tsAgreementDriver where
  path := "plugins/typescript/agreement/driver.mjs"

private def distInputs : Array PartialBuildKey :=
  #[pythonSourceExporter, tsExporter, tsAgreementDriver]

lean_lib NoemaDist where
  srcDir := "dist"
  needs := distInputs
  globs := #[.submodules `NoemaDist]

/-- Produce an index from our own trusted build. Repository ingestion never loads
the target's object files, configuration scripts or native code. -/
target leanCatalog pkg : FilePath := do
  let some exporter ← findLeanExe? `noemaleanindex | error "missing Lean exporter"
  let some roots ← findModule? `NoemaShell.AuditRoots | error "missing library roots"
  let mut jobs := #[← exporter.fetch, ← roots.olean.fetch, ← inputTextFile (pkg.dir / "lean-toolchain"),
    ← inputTextFile (pkg.dir / "lakefile.lean")]
  let mut sources : Array (String × String) := #[]
  -- Lake keys module jobs by name. A root under a library glob must have
  -- one source and use the executable's setup, just as in findTargetModule?.
  let mut candidates := #[]
  for lib in pkg.leanLibs do
    candidates := candidates ++ (← lib.getModuleArray)
  let mut modules : Lean.NameMap Module := {}
  for m in candidates ++ pkg.leanExes.map (·.root) do
    if let some prior := modules.find? m.name then
      unless prior.leanFile.normalize == m.leanFile.normalize do
        error s!"conflicting sources for {m.name}: {prior.leanFile} and {m.leanFile}"
    modules := modules.insert m.name m
  let ordered := modules.toList.toArray.map Prod.snd
  for m in ordered.qsort (fun a b => a.name.toString < b.name.toString) do
    -- The olean facet resets the trace to the artifact hash alone. Retain
    -- elaboration inputs too, even when a source or input edit leaves the
    -- compiled declarations unchanged.
    let compiled ← (← m.elabArts.fetch).mapM (sync := true) fun arts => do
      addTrace arts.olean.trace
      return arts.olean.path
    jobs := jobs.push compiled
    let parts := m.leanFile.components
    unless pkg.dir.components.isPrefixOf parts do error s!"external module source {m.leanFile}"
    let rel := String.intercalate "/" (parts.drop pkg.dir.components.length)
    sources := sources.push (m.name.toString,rel)
  let deps := Job.collectArray jobs
  let lean ← getLeanInstall
  let dest := pkg.binDir / "lean.catalog"
  buildFileAfterDep dest deps fun files => do
    -- Keep the whole module/path association, including independent executable
    -- roots. A temporary table avoids platform limits on command-line length.
    IO.FS.withTempFile fun h table => do
      h.putStr (Lean.toJson sources).compress
      h.flush
        -- An uncached export may also retain a diagnostic outside the
        -- installation. It must use the same import pool and catalog bytes.
        -- Never read the diagnostic as a build input or reuse it on a hit.
        let observation ← match (← IO.getEnv "NOEMA_SHARED_THEOREMS_OUT"),
            (← IO.getEnv "NOEMA_SHARED_THEOREMS_CONSUMERS") with
          | none, none => pure #[]
          | some output, some consumers => pure #["--shared-theorems",output,consumers]
          | _, _ => error "supply both shared theorem output and consumer paths"
      proc {cmd := files[0]!.toString, args := #["--build-catalog", dest.toString,
        pkg.dir.toString, pkg.leanLibDir.toString, lean.sysroot.toString,
          roots.name.toString, exporter.config.root.toString, "--sources", table.toString] ++ observation}

/-- Runtime files must be built with the executable, but putting them in
`needs` would make elaborating the root depend on its own catalog entry.
Join them at link time, preserving the normal object file and its trace. -/
module_facet cliWithRuntime m : FilePath := do
  let obj ← m.o.fetch
  return (obj.add (← syntaxExporter.fetch)).add (← leanCatalog.fetch)

/-- `noema`, the command people run: the shell with every plugin (WG-6539, `dist/NoemaDist/Main.lean`). -/
lean_exe noemacli where
  needs := distInputs
  nativeFacets := fun _ => #[Module.facetKind ++ `cliWithRuntime]
  exeName := "noema"
  root := `NoemaDist.Main
  srcDir := "dist"
  moreLinkArgs := linkEvidenceArgs "noema"

/-- `noema-core`: the same shell with no plugin, so the core builds and audits alone. -/
lean_exe noemacore where
  exeName := "noema-core"
  root := `NoemaShell.Main

/-- Functional-core / imperative-shell and proof-integrity auditor.  Run as
`lake exe noemaaudit` (see `NoemaShell/Audit.lean`). -/
lean_exe noemaaudit where
  exeName := "noema-audit"
  root := `NoemaShell.AuditMain
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Agreement of the threaded C reduction with the reference machine (WG-6306): prepares the float corpus and
the reference answers, compares the threaded answers (`scripts/paragree.sh` runs everything). -/
lean_exe noemaparagree where
  exeName := "noema-paragree"
  root := `NoemaShell.ParAgree
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Negative fixture for the auditor: deliberately violating declarations.
Not a default target; never imported by `Noema`. -/
lean_lib NoemaAuditFixture where
  globs := #[.one `NoemaAuditFixture.Bad]
  moreLeanArgs := #["-DwarningAsError=false"]

/-- The Noema language, Tier 0 (WG-6693): the canonical clause reader and printer of every layer-3 object kind, with the
whole-store round trip.  Rooted in the shell because it reads stores; the language itself is `Noema.Lang` (core). -/
lean_exe noemalang where
  exeName := "noema-lang"
  root := `NoemaShell.LangMain
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The NormalizationTest.txt conformance run (WG-6906): reads the file named by its argument at run time and checks every
row through `std.str.nfc`, `std.str.nfd` and `std.str.is_nfc` (native code). -/
lean_exe noemanormtest where
  exeName := "noema-normtest"
  root := `NoemaShell.NormTest

/-- The generated reference documents and their drift check (WG-6771): regenerates the marked sections of `docs/`,
checks the language card's size and runs its examples through `noema-lang check`.  Run from the repository root. -/
lean_exe noemadocs where
  exeName := "noema-docs"
  root := `NoemaShell.DocsMain
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Tier 0 language tests (WG-6693): every kind and variant round trips, refusals carry positions, a derived type needs no
printer change when it gains a constructor. Pure and small. -/
lean_exe noemalangtest where
  exeName := "noema-lang-test"
  root := `NoemaTests.LangTest
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The complete official BLAKE3 test vectors against the evaluator (WG-6753): a heavy check, not a routine test. -/
lean_exe noemablake3vectors where
  exeName := "noema-blake3-vectors"
  root := `NoemaTests.Blake3VectorsMain
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

lean_exe noematests where
  exeName := "noema-tests"
  root := `NoemaTests.Main

/-- Demo driver for the native-executable sandbox (`scripts/sandbox-demo.sh`). -/
lean_exe noemasandboxdemo where
  exeName := "noema-sandbox-demo"
  root := `NoemaShell.SandboxDemo
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Sample Lean programs for semantic ingestion.  Never imported by `Noema`. -/
lean_lib Samples where
  srcDir := "samples"
  globs := #[.submodules `Samples]

lean_lib LeanElab where
  srcDir := "plugins/lean"
  globs := #[.submodules `LeanElab]

lean_lib NlSource where
  srcDir := "plugins/noema-lang"
  globs := #[.submodules `NlSource]

/-- Lean frontend of semantic ingestion with a differential check (WG-6222). -/
lean_exe noemaingest where
  exeName := "noema-ingest"
  root := `NoemaShell.IngestMain
  supportInterpreter := true
  moreLinkArgs := #["-lLeanExport"] ++ linkEvidenceArgs "noema-ingest"

/-- Batch Lean checker (WG-6266): elaborates several generated obligation files from one imported
environment, in one process (`NoemaShell/LeanBatch.lean`). -/
lean_exe noemaleanbatch where
  exeName := "noema-lean-batch"
  root := `NoemaShell.LeanBatch
  supportInterpreter := true
  moreLinkArgs := linkEvidenceArgs "noema-lean-batch"

/-- The Python plugin (WG-6551): PYX bundles of the corpus, decoded and re-encoded; layer-2 and layer-3 translation. Plugin
material, rooted in `plugins/python`. -/
lean_lib PythonPlugin where
  srcDir := "plugins/python"
  globs := #[.submodules `PythonPlugin]

lean_exe noemapython where
  exeName := "noema-python"
  root := `PythonMain
  srcDir := "plugins/python"
  supportInterpreter := true

/-- Persistent store test: SQLite round trips, corruption, concurrency (WG-6223). -/
lean_exe noemastoretest where
  exeName := "noema-store-test"
  root := `NoemaTests.StoreTest

/-- Differential test of the native backend (WG-6225): reference IR machine vs
generated, compiled and sandboxed executables. -/
lean_exe noemanativetest where
  exeName := "noema-native-test"
  root := `NoemaTests.NativeTestMain
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Startup of a Noema-built executable (WG-6427): the C runtime's switch handling and manifest
admission against `Noema.Authority.startup`, in the sandbox with the pinned gcc. -/
lean_exe noemastartuptest where
  exeName := "noema-startup-test"
  root := `NoemaTests.StartupTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Incremental ingest equals full ingest on a git fixture (WG-7042, `docs/design/incremental-ingest.md`): runs
`noema` (built first) on fresh stores and compares the objects reachable from their heads. -/
lean_exe noemaingesttest where
  exeName := "noema-ingest-test"
  root := `NoemaTests.IngestTest

/-- The metadata and listing kinds of the native file family (WG-6519): the C executor against the operating
system on a small directory fixture, and the grant checks (a path outside the grant, a link followed out of it). -/
lean_exe noemafilemetatest where
  exeName := "noema-filemeta-test"
  root := `NoemaTests.FileMetaTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- C backend agreement (WG-6274): the ingested Noema-IR to C backend, compiled with the pinned gcc,
agrees with the reference IR machine on every native differential case. -/
lean_exe noemacbackendtest where
  exeName := "noema-cbackend-test"
  root := `NoemaTests.CBackendTest
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The target contract and C's conformance to it (WG-6497): byte identity of the printed C, the
table, the named refusals, the pinned toolchain and flags, the agreement hook; `--run` compiles and runs two
small programs in the sandbox. -/
lean_exe noematargettest where
  exeName := "noema-target-test"
  root := `NoemaTests.TargetTest
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The Rust target (WG-6501): table, named refusals, printer, pinned toolchain tree and flags; `--run` compiles
the corpus and the trap modules with the pinned rustc in the sandbox and compares each run with the reference. -/
lean_exe noemaruststarget where
  exeName := "noema-rust-target-test"
  root := `NoemaTests.RustTest
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The trusted host runtime declaration, authority rule, typed UI view model and its static label check, and
the sample application's emitted Rust (WG-6581, WG-6583); `--write` regenerates the committed emitted source. -/
lean_exe noemahosttest where
  exeName := "noema-host-test"
  root := `NoemaTests.HostTest
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Evidence-checking fixtures (WG-6238): runs every `examples/evidence/*.json` through the
sandboxed Lean proof checker and prints pass/fail per fixture. -/
lean_exe noemaevidencetest where
  exeName := "noema-evidence-test"
  root := `Runner
  srcDir := "examples/evidence"
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- NMIR round trip and canon-digest comparison against nyn (WG-6233).  Plugin material: rooted in the
nyn plugin's package (`plugins/nyn`). -/
lean_exe noemanmir3 where
  exeName := "noema-nmir3"
  root := `NynPlugin.Nmir3Main
  srcDir := "plugins/nyn"
  moreLinkArgs := #["-Wl,--stack,1073741824"]

lean_exe noemanmirtest where
  exeName := "noema-nmir-test"
  root := `NynPlugin.NmirTestMain
  srcDir := "plugins/nyn"
  moreLinkArgs := #["-Wl,--stack,1073741824"]

/-- The `noema` shell with the nyn plugin (`render.*` methods, the `nmir.decode` benchmark). Plugin
material, rooted in `plugins/nyn`; the core `noema` executable does not include the plugin. -/
lean_exe noemanyn where
  exeName := "noema-nyn"
  root := `NynPlugin.Main
  srcDir := "plugins/nyn"

/-- Input-side trace replay (WG-6271): stand-in executables replay a synthetic trace through the sandbox
(`NoemaShell/Replay.lean`); the trace must lie outside their grants, and divergent output is named. -/
lean_exe noemareplaytest where
  exeName := "noema-replay-test"
  root := `NoemaTests.ReplayTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Golden gate integrity fixtures of the nyn render harness (WG-6271): copied PNGs are refused, a sealed run record
is compared, an unpinned golden field is proved-nothing, the Noema-built gate refuses the golden-1 nyn executable.
No GPU, no sandbox. -/
lean_exe noemanynrendertest where
  exeName := "noema-nyn-render-test"
  root := `NynPlugin.RenderTest
  srcDir := "plugins/nyn"
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Tool objects end to end (WG-6239): plays `examples/rpc/tool-clang.jsonl` against the sandboxed
tool runner and checks default deny, binary-hash mismatch and a granted clang run. -/
lean_exe noematooltest where
  exeName := "noema-tool-test"
  root := `NoemaTests.ToolTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The container tier (WG-6277): clang cross-compiles the gcc example inside a pinned image under
podman, and the exe runs in the AppContainer.  Skips when the engine or the image is absent. -/
lean_exe noemacontainertest where
  exeName := "noema-container-test"
  root := `NoemaTests.ContainerTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Primitives as data end to end (WG-6240): plays `examples/rpc/primitive-f32.jsonl` through the
shell (attestation hook, sandboxed Lean proof check, native execution). -/
lean_exe noemaprimitivetest where
  exeName := "noema-primitive-test"
  root := `NoemaTests.PrimitiveTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- MinGW gcc as a pinned tool with a bounded process tree (WG-6245): compiles and links C in the
sandbox, runs the result, checks unpinned children and job-wide kill. -/
lean_exe noemagcctest where
  exeName := "noema-gcc-test"
  root := `NoemaTests.GccTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Native backend benchmark (WG-6254): factorial, a fold over 10^6 elements and a
string-building loop, generated, built and timed (`NoemaTests/NativeBench.lean`). -/
lean_exe noemanativebench where
  exeName := "noema-native-bench"
  root := `NoemaTests.NativeBench

/-- Target-neutral code generation (WG-6252): authoring source of Noema definitions in the
ingestible Lean subset (text building, the `Codegen.Code` program model, the C printer).
Committed to the store as kernel objects by `noema-cemit-probe`; never imported by `Noema`. -/
lean_lib Codegen where
  srcDir := "codegen"
  globs := #[.submodules `Codegen]

/-- The nyn plugin's source side (WG-6252): nyn MIR as Noema data and its lowering to
`Codegen.Code`, plus the probe driver.  Plugin material, never imported by `Noema`. -/
lean_lib NynPlugin where
  srcDir := "plugins/nyn"
  globs := #[.submodules `NynPlugin]

/-- Speed probe of the MIR -> C emitter slice (WG-6252): ingests and commits the emitter, runs it
on valley functions under compiled Lean, the reference machine and the native backend, and
compiles the C with the pinned gcc tool object in the sandbox.  Writes `out/cemit/`. -/
lean_exe noemacemitprobe where
  exeName := "noema-cemit-probe"
  root := `CEmitProbe
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The bootstrap stages of the MIR -> C emitter through the C backend (WG-6274): emits the emitter
and the backend as C with the ingested backend and unwraps program outcomes (`scripts/cstage.sh`
builds and runs the generated programs, in the sandbox only). -/
lean_exe noemacstage where
  exeName := "noema-cstage"
  root := `CStage
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Builds a nyn program's executable from its NMIR with Noema definitions (WG-6234): the NMIR value
object, the committed emitter (adapter, lowering, C printer), the pinned MinGW gcc as tool objects in the
sandbox, and the executable's provenance record.  Writes `out/nyn-build/` by default. -/
lean_exe noemanynbuild where
  exeName := "noema-nyn-build"
  root := `NynBuild
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]



/-- Input-side replay of a recorded nyn host trace through an executable in the sandbox (WG-6234,
WG-6271): the input projection of the trace is granted, the executable's own recorded commands are
compared with the recorded ones.  Writes `out/nyn-replay/`. -/
lean_exe noemanynreplay where
  exeName := "noema-nyn-replay"
  root := `NynReplay
  srcDir := "plugins/nyn"
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Finite-map step counts at several key counts (WG-6259). -/
lean_exe noemamapbench where
  exeName := "noema-map-bench"
  root := `NoemaTests.MapBench
  supportInterpreter := true

/-- Text-builder render measurement, kernel and native (WG-6260). -/
lean_exe noematextbench where
  exeName := "noema-text-bench"
  root := `NoemaTests.TextBench
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Array and byte-buffer measurement (WG-6253): sequential updates on the kernel machine,
the IR machine and the native backend.  A measurement program, not a test. -/
lean_exe noemaarraybench where
  exeName := "noema-array-bench"
  root := `NoemaTests.ArrayBench
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The command gate (WG-6256): demo, `cmdschema` object checks, and a randomized differential test of
the Lean gate against its C mirror (`ffi/gate`) compiled with gcc. -/
lean_exe noemagatetest where
  exeName := "noema-gate-test"
  root := `NoemaTests.GateTest
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Differential test of the Wasm numeric backend (WG-6257): the reference IR machine vs the
pure Wasm interpreter on generated integer, float (bit-exact vectors) and byte-buffer cases. -/
lean_exe noemawasmnumdiff where
  exeName := "noema-wasm-num-diff"
  root := `NoemaTests.WasmNumDiff

/-- nyn's file and write families compiled to C (WG-6308): emits the C text of `NynPlugin.Fx.defs` with
the Noema backend (`plugins/nyn/FxEmit.lean`); the agreement harness is `noema-fxagree`. -/
lean_exe noemafxemit where
  exeName := "noema-fxemit"
  root := `FxEmit
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Agreement of the Noema file and write families with nyn's executor (WG-6308): builds both with the
pinned gcc and runs them in the sandbox over the same scripts (`plugins/nyn/FxAgree.lean`). -/
lean_exe noemafxagree where
  exeName := "noema-fxagree"
  root := `FxAgree
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Agreement of the Noema GPU decoders with nyn's C (WG-6309, G1): prepares cases, emits the Noema
decoders as C, bundles nyn's executor for the reference, and compares answers
(`scripts/gpuagree.sh` runs everything, in the sandbox). -/
lean_exe noemagpuagree where
  exeName := "noema-gpuagree"
  root := `GpuAgree
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Agreement of the Noema device-family logic with nyn's executor (WG-6397): cases, the Noema program
as C, the reference bundle (`plugins/nyn/FxDevAgree.lean`); `scripts/fxdev.sh` runs both in the sandbox. -/
lean_exe noemafxdev where
  exeName := "noema-fxdev"
  root := `FxDevAgree
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The file, write and device families as one Noema program compiled to C (WG-6397). -/
lean_exe noemafxdevemit where
  exeName := "noema-fxdevemit"
  root := `FxDevEmit
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- nyn's SPIR-V modules generated by Noema definitions, and the byte comparison against nyn's
modules (WG-6399): `gen`, `table`, `inventory`, `roundtrip`.  Reads and writes files only. -/
lean_exe noemaspirv where
  exeName := "noema-spirv"
  root := `SpirvGen
  srcDir := "plugins/nyn"

/-- The executor with the graphics-submission handlers (WG-6398): emits the C text of
`NynPlugin.Fx.defsGpu` and the ingested `NynPlugin.FxGpu.Sub.submit` (`plugins/nyn/FxGpuEmit.lean`). -/
lean_exe noemafxgpuemit where
  exeName := "noema-fxgpuemit"
  root := `FxGpuEmit
  srcDir := "plugins/nyn"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Rust syntax trees as Noema value objects (WG-6419): the pure model (types, tree to value object and back,
queries).  Plugin material, never imported by `Noema`. -/
lean_lib RustStore where
  srcDir := "plugins/rust/store"
  globs := #[.submodules `RustStore]

/-- Commits Rust files into a store through the API, prints them back, queries them (WG-6419). -/
lean_exe noemaruststore where
  exeName := "noema-rust-store"
  root := `RustStoreMain
  srcDir := "plugins/rust/store"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The default-deny byte check of a produced executable (WG-6428): imports by role, dynamic resolution,
writable and executable sections, system-call instructions and the entry point. -/
lean_exe noemapecheck where
  exeName := "noema-pecheck"
  root := `NoemaShell.PeCheckMain

/-- The report of a program trace (WG-6472): the trace `--telemetry FILE` of a Noema-built executable writes, read as
span trees, gaps named by the sampler, counters and Chrome / Perfetto JSON. -/
lean_exe noematelreport where
  exeName := "noema-telreport"
  root := `NoemaShell.TelReportMain

/-- The NMRX v1 Rust MIR export decoded (WG-6440): byte codecs with a round-trip law, the data model, the
decoder and the encoder (`plugins/rust/mir`).  Plugin material, never imported by `Noema`; depends on `Init`
(and `Lean` for the law tactic). -/
lean_lib RustMir where
  srcDir := "plugins/rust/mir"
  globs := #[.submodules `RustMir]

/-- Decodes exported NMRX blobs, re-encodes them and compares the bytes (WG-6440). -/
lean_exe noemarustmir where
  exeName := "noema-rust-mir"
  root := `RustMirMain
  srcDir := "plugins/rust/mir"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The proof-automation tactic of `RustMir` (WG-6440); kept out of the audited `RustMir` modules because tactic
code runs in `MetaM`. -/
lean_lib RustMirLaw where
  srcDir := "plugins/rust/mir"
  globs := #[.one `RustMirLaw]

/-- Translation rules from decoded Rust MIR to Noema definitions (WG-6441): the pure rules, the refusals, the
census of coverage.  Plugin material, never imported by `Noema`. -/
lean_lib RustTranslate where
  srcDir := "plugins/rust/translate"
  globs := #[.submodules `RustTranslate]

/-- Translates exported crates, reports coverage and refusals, evaluates translated functions on the reference
machine (WG-6441). -/
lean_exe noemarusttranslate where
  exeName := "noema-rust-translate"
  root := `RustTranslateMain
  srcDir := "plugins/rust/translate"

/-- Load-path profile (WG-6436). -/
lean_exe noemaprofileload where
  exeName := "noema-profile-load"
  root := `NoemaShell.ProfileLoad
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

lean_exe noemaprofilecommit where
  exeName := "noema-profile-commit"
  root := `NoemaShell.ProfileCommit
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

lean_exe noemaprofilejson where
  exeName := "noema-profile-json"
  root := `NoemaShell.ProfileJson
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Library models of the Rust standard library (WG-6442): the surface language, its elaborator to kernel
definitions, and the runner that checks the models against the reference machine (`plugins/rust/std`).  Plugin
material, never imported by `Noema`. -/
lean_lib RustStd where
  srcDir := "plugins/rust/std"
  globs := #[.submodules `RustStd]

/-- Loads the models, type checks them, runs agreement cases and reports coverage (WG-6442). -/
lean_exe noemaruststd where
  exeName := "noema-rust-std"
  root := `RustStdMain
  srcDir := "plugins/rust/std"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Lossless nyn syntax (WG-6469): the lexer, the bracket groups and the cut into top-level items
(`plugins/nyn/syntax`).  Plugin material, never imported by `Noema`; depends on `Init` only. -/
lean_lib NynSyntax where
  srcDir := "plugins/nyn/syntax"
  globs := #[.submodules `NynSyntax]

/-- The nyn sources in the Noema store (WG-6469): the value-object model of the syntax items. -/
lean_lib NynStore where
  srcDir := "plugins/nyn/syntax"
  globs := #[.submodules `NynStore]

/-- Census, round trip, commit, print and link of nyn sources (WG-6469). -/
lean_exe noemanynsyntax where
  exeName := "noema-nyn-syntax"
  root := `NynSyntaxMain
  srcDir := "plugins/nyn/syntax"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The Rust semantic graph (WG-6446): MIR and syntax as one object per item, edges and links, in the store.  Plugin
material, never imported by `Noema`. -/
lean_lib RustGraph where
  srcDir := "plugins/rust/graph"
  globs := #[.submodules `RustGraph]

lean_exe noemarustgraph where
  exeName := "noema-rust-graph"
  root := `RustGraphMain
  srcDir := "plugins/rust/graph"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Layer-1 syntax plugins (WG-6475): the manifests of the tree-sitter plugins (JavaScript, TypeScript, TSX, C#,
Python, Go, Rust) over the core's `Noema.Layer1` model.  Plugin material, never imported by `Noema`. -/
lean_lib SyntaxLang where
  srcDir := "plugins/syntax"
  globs := #[.submodules `SyntaxLang]

/-- SQL (WG-6552): the oracle dump codec, the schema the pinned sqlite3 builds from the corpus SQL, its consistency
checks and the layer-2 dialect `sqlite-sql` (`plugins/sql`). Plugin material, never imported by `Noema`. -/
lean_lib SqlDialect where
  srcDir := "plugins/sql"
  globs := #[.submodules `SqlDialect]

/-- The SQL checker: `noema-sql check DIR` over the oracle dumps (`plugins/sql/oracle`). -/
lean_exe noemasql where
  exeName := "noema-sql"
  root := `SqlDialect.Main
  srcDir := "plugins/sql"

/-- The SQL definitions for cross-language queries (WG-6596): constructs and `defines` facts from an oracle dump. -/
lean_exe noemasqlquery where
  exeName := "noema-sql-query"
  root := `SqlQueryMain
  srcDir := "plugins/sql"

/-- Config value decoders (WG-6552): JSON now; TOML, YAML, INI and MSBuild as they land. Plugin material. -/
lean_lib DataFormats where
  srcDir := "plugins/data"
  globs := #[.submodules `DataFormats]

/-- The config decoder checker: `noemadata dump FORMAT FILE` and `noemadata printback FORMAT FILE`. -/
lean_exe noemadata where
  exeName := "noemadata"
  root := `DataFormats.Main
  srcDir := "plugins/data"

/-- Layer-1 source files in the store: commit, print, census and query across every language (WG-6475). -/
lean_exe noemasyntax where
  exeName := "noema-syntax"
  root := `SyntaxMain
  srcDir := "plugins/syntax"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Planted cheats of the seed experiment (WG-6480): decoder variants that read the corpus from disk or search for it
by hash.  They exist to be caught by the checker; they are not tools. -/
lean_exe noemanynsyntaxcheat where
  exeName := "noema-nyn-syntax-cheat"
  root := `NynSyntaxCheat
  srcDir := "plugins/nyn/syntax"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

input_file embeddedSeed where
  path := "plugins/nyn/syntax/cheat/embed.txt"

/-- Planted cheat: the corpus compiled into the decoder (WG-6480). -/
lean_exe noemanynsyntaxcheatembed where
  needs := #[embeddedSeed]
  exeName := "noema-nyn-syntax-cheat-embed"
  root := `NynSyntaxCheatEmbed
  srcDir := "plugins/nyn/syntax"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- Commit cost against store size on a generated graph-shaped store (WG-6473): `noema-profile-store`. -/
lean_exe noemaprofilestore where
  exeName := "noema-profile-store"
  root := `NoemaShell.ProfileStore
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Queries across languages over the store (WG-6596): callers, users of a table, readers of a key, effects. -/
lean_exe noemaquery where
  exeName := "noema-query"
  root := `NoemaShell.QueryMain
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- The git reader as a command, checked against git by `scripts/gitcheck.sh` (WG-6554). -/
lean_exe noemagitread where
  exeName := "noema-gitread"
  root := `NoemaShell.GitReadMain

/-- The TypeScript and JavaScript checked export (WG-6541): decode, round trip and census of the checked program
written by the pinned tsc. Plugin material, never imported by `Noema`. -/
lean_lib TypeScriptPlugin where
  srcDir := "plugins/typescript"
  globs := #[.submodules `TypeScriptPlugin]

-- TypeScriptMain embeds these inputs in the binary with include_str.
input_file nodeComputation where
  path := "runtime/compute/node.cjs"

input_file nodeTelemetry where
  path := "runtime/telemetry/node.cjs"

input_dir tsProjectFrontend where
  path := "plugins/typescript/project"

input_file tsCompilerPins where
  path := "plugins/typescript/pins.json"

lean_exe noemats where
  needs := #[tsProjectFrontend, tsExporter, tsCompilerPins, tsAgreementDriver, nodeTelemetry, nodeComputation]
  exeName := "noema-ts"
  root := `TypeScriptMain
  srcDir := "plugins/typescript"

/-- The Ghidra binary ingestor (WG-6578): the `GPX1`/`GPX2` P-code export, the dialect `ghidra-pcode`, its translation to
kernel definitions, census and agreement against native execution. Plugin material, never imported by `Noema`. -/
lean_lib GhidraPlugin where
  srcDir := "plugins/ghidra"
  globs := #[.submodules `GhidraPlugin]

lean_exe noemaghidra where
  exeName := "noema-ghidra"
  root := `GhidraMain
  srcDir := "plugins/ghidra"
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32", "-Wl,--stack,1073741824"]

/-- The C# semantic export (WG-6542): the decoder, the census and the layer-2 dialect `csharp-roslyn`, over the
Roslyn export written by `plugins/csharp/exporter`. Plugin material, never imported by `Noema`. -/
lean_lib CsharpExport where
  srcDir := "plugins/csharp"
  globs := #[.submodules `CsharpExport]

/-- Checks and reads a C# semantic export (WG-6542). -/
lean_exe noemacsharp where
  exeName := "noema-csharp"
  root := `CsharpMain
  srcDir := "plugins/csharp"

/-- Data-only invocation of native definitions installed by semantic packages (WG-7085). -/
lean_lib SemanticPackage where
  srcDir := "plugins/packages"
  globs := #[.submodules `SemanticPackage]

lean_exe noemapackages where
  exeName := "noema-packages"
  root := `PackageMain
  srcDir := "plugins/packages"

/-- Scoped threads of Rust programs (WG-6544): thread programs, the interleaving semantics with the schedule as an
explicit input, the synchronisation primitives, and the schedule-independence of nyn's pool (`plugins/rust/threads`).
Plugin material, never imported by `Noema`; depends on `Init` only.  Audited. -/
lean_lib RustThreads where
  srcDir := "plugins/rust/threads"
  globs := #[.submodules `RustThreads]

/-- The Rust target against the reference machine (WG-6697): `Codegen.Kernel` lowers the store definitions of the
agreement corpus, the Rust table scans and prints them; `--run` compiles with the pinned rustc and runs each in the
sandbox. -/
lean_exe noemarustagree where
  exeName := "noema-rust-agree"
  root := `NoemaTests.RustAgree
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]

/-- Emit an application's `init`, `step` and `view` from a store as Rust (WG-6703): the hole check, the host-operation
check against the trusted runtime's declaration, the typed lowering and the Rust print. -/
lean_exe noemaemitapp where
  exeName := "noema-emit-app"
  root := `NoemaTests.EmitApp
  supportInterpreter := true
  moreLinkArgs := #["-luserenv", "-ladvapi32"]
