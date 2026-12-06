import Noema
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
import NoemaShell.WasmWrite
import NoemaShell.ToolRun
import NoemaShell.Telemetry
/-!
# Shell-provided API methods: native compilation and sandboxed execution

These methods need the file system and processes, so they live in the shell.
Every decision is still made by pure code: lowering (`Noema.Compile.lower`,
proven to simulate the reference machine), code generation
(`Noema.Backend.genLean`), the effective authority
(`Noema.Authority.effective`: requested ∩ permitted ∩ granted) and every
runtime effect decision (`Noema.Backend.hostPlan` → `authorize`).

* requested: the latent effects of the entry definition's type;
* permitted: the operator's compilation policy (`--permit`, default empty);
* granted: the caller's `grants` for this execution.

With the defaults the effective authority is empty and every host request is
denied, by `Noema.Authority.default_deny`.

**Run-time inputs** (WG-6261).  An entry `unit -[E]-> τ` takes no input.  An entry `A -[E]-> τ`
with `A ≠ unit` is a function of a data value of type `A` that the caller supplies to
`exec.native` as `input` (`{value: <value object id>}` or `{ty, hex}`), checked against `A`
(`Noema.DataVal.check`).  The generated program does not contain the input
(`Noema.Backend.genLean` with `input := true`), so its build is cached independently of it; the
shell writes the input's compact encoding, as hex, on the first line of the program's standard
input (`NoemaShell.Rt.runMainInput`).  Supplying an input is not a capability: it adds nothing to
requested, permitted, granted or enforced authority, and the program cannot choose what it reads.
-/
namespace NoemaShell.Exec
open Noema Noema.Json Noema.Api Noema.Compile Noema.Authority Noema.Backend NoemaShell

def kindName (k : Kind) : String := k.op

def decKind (s : String) : D Kind :=
  match Kind.all.find? (fun k => k.op == s) with
  | some k => .ok k
  | none => .error s!"unknown capability kind '{s}' (use a host effect id such as host.console.write)"

def decScope : J → D Scope
  | .str "any" => .ok .any
  | .str "unscoped" => .ok .unscoped
  | .obj [("path", .str p)] => match parsePath p with
    | .ok cs => .ok (.path cs)
    | .error e => .error s!"bad path scope: {e}"
  | _ => .error "scope must be \"any\", \"unscoped\" or {\"path\": \"a/b\"} (network scopes: not available for native execution)"

def decCap (j : J) : D Capability := do
  let k ← decKind (← fieldStr j "kind")
  let sc ← match j.get? "scope" with
    | some s => decScope s
    | none => .ok .unscoped
  .ok ⟨k, sc⟩

def decPolicy (j : J) : D Policy := decList decCap j

def encScope : Scope → J
  | .any => .str "any"
  | .unscoped => .str "unscoped"
  | .path cs => .obj [("path", .str ("/".intercalate cs))]
  | .net _ lo hi => .obj [("net", .arr [.num lo, .num hi])]

def encPolicy (p : Policy) : J :=
  .arr (p.map fun c => .obj [("kind", .str (kindName c.kind)), ("scope", encScope c.scope)])

abbrev IOR := IO (Except (Int × String × J) J)

def failJ (code : Int) (msg : String) (d : J := .null) : IOR := pure (.error (code, msg, d))

/-- The run-time input type of an entry: none for `unit -[E]-> τ`, `A` for `A -[E]-> τ` (`A ≠ unit`). -/
def entryInput? (rv : Revision) (entryId : String) : Option Ty :=
  match rv.snapshot.toProgram.def? entryId with
  | some d => match d.ty with
    | .arrow dom _ _ => if dom = .unit then none else some dom
    | _ => none
  | none => none

/-- The data value supplied for an entry's run-time input (`input`), checked against the entry's
input type; `none` for entries without input. -/
def inputOf (rv : Revision) (entryId : String) (p : J) : Except (Int × String × J) (Option DataVal) :=
  match entryInput? rv entryId, p.get? "input" with
  | none, none => .ok none
  | none, some _ => fail eParams s!"entry '{entryId}' takes no run-time input (its type is unit -[E]-> τ)"
  | some ty, none =>
    fail eParams s!"entry '{entryId}' takes a run-time input of type {ty}: pass 'input' (value: a value object id, or ty and hex)"
  | some ty, some j => do
    let (ty', d) ← decDataArg rv j
    if ty' = ty then .ok (some d)
    else fail eType s!"input of type {ty'} given to entry '{entryId}', which takes {ty}"

abbrev PrepT := ExceptT (Int × String × J) IO

def ofExcept {α : Type} (x : Except (Int × String × J) α) : PrepT α :=
  match x with
  | .ok a => pure a
  | .error e => throw e

/-- Prepare: the program, its manifest and effective authority.  Each pure step runs inside its own
telemetry span (`check.entry`, `check.snapshot`, `specialize`, `lower`), so a summary shows where
preparation time goes; the results are those of the pure steps. -/
def prepare (sv : Server) (permitted : Policy) (p : J) (wasm : Bool := false) :
    IO (Except (Int × String × J) (IRProgram × AuthorityManifest × Revision × String × J)) := do
  let r : PrepT (IRProgram × AuthorityManifest × Revision × String × J) := do
    let rv ← ofExcept (revOf sv.api p)
    let entryId := match p.get? "entry" with | some (.str e) => e | _ => "main"
    let granted ← ofExcept (match p.get? "grants" with
      | some j => liftD (decPolicy j)
      | none => .ok [])
    let d ← match rv.snapshot.toProgram.def? entryId with
      | some d => pure d
      | none => throw (eNotFound, s!"no definition '{entryId}'", .null)
    let takesInput := (entryInput? rv entryId).isSome
    if wasm && takesInput then
      throw (eRejected, s!"entry '{entryId}' takes a run-time input: not supported by the Wasm backend yet", .null)
    -- an entry with a run-time input is lowered as the function itself; the program applies it to
    -- the input it reads at start (`NoemaShell.Rt.runMainInput`)
    let entry : Expr := if takesInput then .ref entryId [] else .app (.ref entryId []) (.lit .unit)
    let inferred : Except Check.Diag Ty ← ExceptT.lift (Telemetry.spanPure (fun _ => "check.entry")
        (fun _ => Check.infer rv.snapshot.toProgram [] (latentEffects d.ty) entry))
    match inferred with
    | .error dg => throw (eType, s!"entry '{entryId}' must have type unit -[effects]-> τ, or A -[effects]-> τ for a run-time input of type A", encDiag dg)
    | .ok _ => pure ()
    let snapOk : Except (List (ObjId × Check.Diag)) Unit ← ExceptT.lift (Telemetry.spanPure (fun _ => "check.snapshot")
        (fun _ => Check.checkSnapshot rv.snapshot))
    match snapOk with
    | .error es => throw (eType, s!"revision {rv.id} does not type check ({es.length} objects)", .null)
    | .ok () => pure ()
    -- primitives: the fast path only under the operator's policy (never for Wasm); every choice is reported
    let pol : Primitive.Policy := if wasm then ⟨[], false, [], []⟩ else sv.api.primPolicy
    let compiled : Snapshot ← ExceptT.lift (Telemetry.spanPure (fun _ => "specialize")
        (fun _ => Primitive.specializeChecked pol rv.snapshot))
    let primRep := encPrimReport pol rv.snapshot
    let lowered : Except Diag IRProgram ← ExceptT.lift (Telemetry.spanPure (fun _ => "lower")
        (fun _ => lower compiled entry))
    let prog ← match lowered with
      | .ok prog => pure prog
      | .error _ => throw (eRejected, "lowering failed", .null)
    let man : AuthorityManifest :=
      { defaultManifest with requested := requestedOfEntry d.ty, permitted, granted, enforced := granted,
                             executionPolicy := "api", semanticRevision := rv.snapId.hex,
                             artifactId := entryId }
    pure (prog, man, rv, entryId, primRep)
  r.run

def manifestJ (man : AuthorityManifest) : J :=
  .obj [("requested", encPolicy man.requested), ("permitted", encPolicy man.permitted),
        ("granted", encPolicy man.granted),
        ("effective", encPolicy (effective man.requested man.permitted man.granted)),
        ("semanticRevision", .str man.semanticRevision)]

def compileNative (repo : System.FilePath) (sv : Server) (permitted : Policy) (p : J) : IOR := do
  match ← prepare sv permitted p with
  | .error e => pure (.error e)
  | .ok (prog, man, rv, entryId, primRep) =>
    let input? := entryInput? rv entryId
    match ← Telemetry.spanPure (fun _ => "codegen") (fun _ => genLeanChecked prog man (snapshotTypes rv.snapshot prog (entryInput? rv entryId).toList) (input := input?.isSome)) with
    | .error why => failJ eRejected why (.obj [("stage", .str "generate")])
    | .ok src =>
    match ← NativeBuild.buildNative repo src with
    | .error f => failJ eRejected f.render (.obj [("stage", .str f.stage)])
    | .ok b => pure (.ok (.obj [("artifact", .str b.hash), ("exe", .str b.exe.toString), ("cached", .bool b.cached),
                               ("input", match input? with | some t => encTy t | none => .null),
                               ("manifest", manifestJ man), ("primitives", primRep),
                               ("kernelChecked", .str "generated definitions elaborated by the Lean kernel"),
                               ("next", .arr [.str "exec.native"])]))

def safeName (s : String) : String := String.ofList (s.toList.map fun c => if c.isAlphanum then c else '-')

def execNative (repo : System.FilePath) (sv : Server) (permitted : Policy) (p : J) : IOR := do
  match ← prepare sv permitted p with
  | .error e => pure (.error e)
  | .ok (prog, man, rv, entryId, primRep) =>
    match inputOf rv entryId p with
    | .error e => pure (.error e)
    | .ok input? =>
    if ToolRun.mentionsTool man.requested && input?.isSome then
      failJ eRejected "a run-time input together with host.tool.run (brokered execution) is not supported yet"
    else
    if ToolRun.mentionsTool man.requested then
      -- host.tool.run: brokered by the shell (a sandboxed executable cannot start processes)
      let (o, h, log) ← Telemetry.span "exec.broker" (ToolRun.brokerRun repo rv.snapshot prog man.authority 50000000 1000)
      pure (.ok (.obj [("brokered", .bool true), ("manifest", manifestJ man),
                       ("outcome", match parse o.json with | .ok j => j | .error _ => .str o.json),
                       ("console", .str h.console), ("toolRuns", .arr log)]))
    else
    match ← Telemetry.spanPure (fun _ => "codegen") (fun _ => genLeanChecked prog man (snapshotTypes rv.snapshot prog (entryInput? rv entryId).toList) (input := input?.isSome)) with
    | .error why => failJ eRejected why (.obj [("stage", .str "generate")])
    | .ok src =>
    match ← NativeBuild.buildNative repo src with
    | .error f => failJ eRejected f.render (.obj [("stage", .str f.stage)])
    | .ok b =>
      let ws := match p.get? "workspace" with | some (.str w) => safeName w | _ => safeName entryId
      let root := repo / "out" / "workspaces" / ws
      IO.FS.createDirAll root
      let eff := man.authority
      for (d, _) in NativeRun.fsGrants (effective eff.requested eff.permitted eff.granted) do
        IO.FS.createDirAll (d.foldl (fun (acc : System.FilePath) (c : String) => acc / c) root)
      -- the run-time input, if any: its compact encoding as hex, the first line of stdin
      let stdin := match input? with
        | some d => Noema.Persist.hexStr (DataVal.encode d) ++ "\n"
        | none => ""
      let r ← Telemetry.span "exec.run" (NativeRun.runNative b.exe eff root (stdin := stdin))
      let outcome := match parse r.outcome with | .ok j => j | .error _ => .str r.outcome
      let reference := if (match p.get? "compare" with | some (.bool true) => true | _ => false) then
          let start := match input? with
            | some d => Noema.Compile.IRConfig.eval (.app prog.entry (.var 0)) [d.toIR] []
            | none => prog.start
          let (ro, rh) := refRun prog eff 50000000 1000 {} start
          J.obj [("outcome", match parse ro.json with | .ok j => j | .error _ => .str ro.json), ("console", .str rh.console),
                 ("agrees", .bool (ro.json == r.outcome && rh.console == r.console))]
        else .null
      pure (.ok (.obj [("artifact", .str b.hash), ("manifest", manifestJ man), ("primitives", primRep), ("outcome", outcome),
                       ("exitCode", .num r.exitCode.toNat), ("console", .str r.console),
                       ("workspace", .str root.toString),
                       ("limits", .obj [("timedOut", .bool r.timedOut), ("memory", .bool r.memoryLimitHit), ("cpu", .bool r.cpuLimitHit)]),
                       ("reference", reference)]))

/-- Write the WebAssembly module of the entry to `out/wasm/<entry>-<snapshot>.wasm`. -/
def compileWasm (repo : System.FilePath) (sv : Server) (permitted : Policy) (p : J) : IOR := do
  match ← prepare sv permitted p (wasm := true) with
  | .error e => pure (.error e)
  | .ok (prog, man, _, entryId, primRep) =>
    match Wasm.Gen.genWasmChecked prog with
    | .error why => failJ eRejected why
    | .ok (m, _) =>
    let dir := repo / "out" / "wasm"
    IO.FS.createDirAll dir
    let path := dir / s!"{safeName entryId}-{man.semanticRevision.take 16}.wasm"
    NoemaShell.WasmWrite.writeModule path m
    pure (.ok (.obj [("path", .str path.toString), ("primitives", primRep), ("bytes", .num (Wasm.encodeBytes m).size),
                     ("valid", .bool (Wasm.validate m).isEmpty),
                     ("imports", .arr ((Wasm.Gen.requiredImports prog).map .str))]))

/-- `tool.run`: run a `tool` object under `host.tool.run` (requested for any tool; permitted by
the operator's `--permit`; granted by the caller's `grants`).  The decision and the run are
`ToolRun.runRequest`. -/
def toolRun (repo : System.FilePath) (sv : Server) (permitted : Policy) (p : J) : IOR := do
  let parsed : Except (Int × String × J) (Revision × String × String × String × Policy) := do
    let rv ← revOf sv.api p
    let tool ← liftD (fieldStr p "tool")
    let granted ← match p.get? "grants" with
      | some j => liftD (decPolicy j)
      | none => .ok []
    let values := match p.get? "values" with | some j => j.render | none => "[]"
    let inputs := match p.get? "inputs" with | some j => j.render | none => "{}"
    .ok (rv, tool, values, inputs, granted)
  match parsed with
  | .error e => pure (.error e)
  | .ok (rv, tool, values, inputs, granted) =>
    let eff : EffectiveAuthority := ⟨[⟨.toolRun, .any⟩], permitted, granted⟩
    let reply ← Telemetry.span "tool.run" (ToolRun.runRequest repo rv.snapshot eff tool values inputs)
    pure (.ok (reply.toJ true))

def descriptions : List (String × String) :=
  [("tool.run", "Run a `tool` object (an external binary pinned by sha256) in the OS sandbox. Params: tool (object id), rev|branch, values (array of strings: one per hole of the tool's argument templates, in order), inputs ({name: text | {hex}} input blobs), grants [{kind: \"host.tool.run\", scope: {path: <tool id>} | \"any\"}]. Authority: requested ∩ operator --permit ∩ grants; default deny. Refuses (outcome refused, code binaryMismatch) unless the binary on disk hashes to the object's sha256. Result: {outcome: ran|denied|refused|malformed, exitCode, stdout, stderr, argv, outputs [{path, sha256, size, blob, hex}]}."),
   ("compile.wasm", "Write the entry's WebAssembly module (validated) to out/wasm/. Its only imports are noema.perform.<op> for the effects it uses; hosts must grant each one."),
   ("compile.native", "Lower the entry definition (unit -[E]-> τ, or A -[E]-> τ for a run-time input of type A) of a revision to IR, generate Lean, elaborate, compile and link a native executable. The input is not part of the program: the build does not depend on it. Params: entry, rev|branch, grants."),
   ("exec.native", "Compile (cached by content) and run the entry under the OS sandbox (AppContainer, Job Object, no network). Effective authority = requested ∩ permitted ∩ granted; default deny. Params: entry, grants [{kind: host effect id, scope: \"unscoped\" | {path}}], workspace, compare, input ({value: <value object id>} or {ty, hex}: the run-time input of an entry A -[E]-> τ, checked against A and passed to the program on stdin; no capability involved).")]

end NoemaShell.Exec
