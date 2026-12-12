import TypeScriptPlugin.Export
import TypeScriptPlugin.Census
import TypeScriptPlugin.NumStr
import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.JsRegexAgree
import TypeScriptPlugin.JsHeapVectors
import TypeScriptPlugin.Query
import NoemaShell.FactStore
import NoemaShell.Telemetry
/-!
# `noema-ts`: the TypeScript checker export, decoded and checked (WG-6541)

    noema-ts roundtrip EXPORT    decode, check the references, re-encode: the bytes must be identical
    noema-ts census EXPORT PROJECT
                                 the census: every node classified by the layer-3 verdict, every refusal with its
                                 JavaScript name and location
    noema-ts numbers FIXTURE     the JavaScript number and string fixture checked against the kernel's binary64 model
    noema-ts js-census EXPORT PROJECT OUT.tsv
                                 the JavaScript layer-3 census of the checked program; the l2.up rows go to OUT.tsv
    noema-ts js-agree EXPORT PROJECT CASES EXPECTED
    noema-ts js-regex CASES EXPECTED PFX  (regex.cases.tsv: the RegExp agreement, WG-6621; PREFIX regex or mut)
                                 per-function agreement: the reference machine against the expectations (WG-6576)
    noema-ts js-literals NODE.tsv the numeric literal bits of Node against the translation's decimal reading

Both exit 1 when the export is not canonical or not well formed.
-/
open TypeScriptPlugin.Export TypeScriptPlugin.Census
open TypeScriptPlugin.JsTree TypeScriptPlugin.JsTranslate TypeScriptPlugin.JsCensus TypeScriptPlugin.JsAgree

namespace TsTel
open NoemaShell

/-- The probe that records the translation's phases as telemetry spans (WG-6711); off, the pure value alone. -/
def ioProbe : Probe IO where
  span := fun name attrs f => do
    if Telemetry.enabledRaw () then
      let id ← Telemetry.beginRaw name
      for (k, v) in attrs () do
        match v with
        | .s x => Telemetry.attrRaw k x
        | .n x => Telemetry.attrNumRaw k x.toUInt64
      let r := f ()
      Telemetry.endRaw id
      pure r
    else pure (f ())

/-- The translation of a tree, timed; the refusals counted by name (`ts.refusal <name>` counters). -/
def runTimed (t : Tree) : IO Run := do
  let r ← Telemetry.stage "ts.translate" (runM ioProbe t)
  if Telemetry.enabledRaw () then
    Telemetry.count "ts.constructs" r.rows.length
    for (_, o) in r.rows do
      match o with
      | .ok _ => Telemetry.count "ts.translated" 1
      | .error e => Telemetry.count ("ts.refusal " ++ e.name) 1
  pure r

/-- The sizes of a decoded export as attributes of the open span. -/
def docAttrs (d : Doc) : IO Unit := do
  Telemetry.attrNat "files" (fun _ => d.files.length)
  Telemetry.attrNat "nodes" (fun _ => d.nodes.length)
  Telemetry.attrNat "types" (fun _ => d.types.length)
  Telemetry.attrNat "symbols" (fun _ => d.syms.length)

end TsTel

/-- A decoded export as a tree, with the source text of each file read from the project directory. -/
def treeOf (d : Doc) (projectDir : String) : IO Tree := NoemaShell.Telemetry.stage "ts.tree" do
  let mut srcs : Array (Array UInt16) := #[]
  for f in d.files do
    let s ← NoemaShell.Telemetry.span "ts.source" do
      NoemaShell.Telemetry.attr "path" (fun _ => unitsStr f.path)
      let s ← IO.FS.readFile (projectDir ++ "/" ++ unitsStr f.path)
      NoemaShell.Telemetry.attrNat "bytes" (fun _ => s.utf8ByteSize)
      pure s
    srcs := srcs.push (utf16Units s)
  NoemaShell.Telemetry.stagePure "ts.tree.index" fun _ => TypeScriptPlugin.JsModules.withAliasMemo { Tree.ofDoc d with srcs := srcs }

/-- The export file decoded (`ts.export.read`, `ts.export.decode`, with the sizes). -/
def loadDoc (path : String) : IO (Except String Doc) := do
  let text ← NoemaShell.Telemetry.stage "ts.export.read" do
    let t ← IO.FS.readFile path
    NoemaShell.Telemetry.attrNat "bytes" (fun _ => t.utf8ByteSize)
    pure t
  NoemaShell.Telemetry.stage "ts.export.decode" do
    let r ← NoemaShell.Telemetry.spanPure (fun _ => "ts.export.decode.parse") fun _ => decode text
    if let .ok d := r then TsTel.docAttrs d
    pure r

/-- The checked program as a tree, with the source text of each file read from the project directory. -/
def loadTree (exportPath projectDir : String) : IO (Except String Tree) := do
  match ← loadDoc exportPath with
  | .error e => return .error e
  | .ok d => return .ok (← treeOf d projectDir)

/-- The definitions that do not have their declared type under the program: named, or none. -/
def untyped (P : Noema.Program) (defs : List (Noema.DefId × Noema.DefDecl)) : List String :=
  defs.filterMap fun (p : Noema.DefId × Noema.DefDecl) => if typeChecks P p.2 then none else some s!"UNTYPED {p.1}"

/-!
# `noema-ts query-l2` and `noema-ts query-facts` (WG-6596)

    noema-ts query-l2 --db DB --repo NAME       commit the constructs of the stored TypeScript files, with their l2.link
    noema-ts query-facts --db DB --repo NAME    print the facts, for `noema-query commit-facts`

Both read the layer-1 trees of the `typescript` and `tsx` files of the repository from the store.
-/
namespace TsQueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

/-- The stored files of the repository whose grammar is TypeScript or TSX. -/
def loadFiles (snap : Snapshot) (repo : String) : List TypeScriptPlugin.Query.File := Id.run do
  let pre := "syn.file:" ++ repo ++ ":"
  let mut out : List TypeScriptPlugin.Query.File := []
  let mut kindsOf : Std.HashMap String (Array String) := {}
  for g in ["typescript", "tsx", "javascript"] do
    match snap.get? (kindsId g) with
    | some (.value vd) =>
      match namesOf (vd.val.size + 1) vd.val [] with
      | some ns => kindsOf := kindsOf.insert g ns.toArray
      | none => pure ()
    | _ => pure ()
  for (id, o) in snap.entries do
    if id.startsWith pre then
      match o with
      | .value vd =>
        match dataToTree vd.val with
        | some t =>
          if t.grammar == "typescript" || t.grammar == "tsx" || t.grammar == "javascript" then
            out := out ++ [TypeScriptPlugin.Query.File.ofTree (kindsOf.getD t.grammar #[]) (id.drop pre.length).toString t]
        | none => pure ()
      | _ => pure ()
  return out

def run (args : List String) (commit : Bool) : IO UInt32 := do
  let some db := flagOf args "--db" | do IO.eprintln "--db DB"; return 2
  let repo := (flagOf args "--repo").getD "quarry"
  let (dbh, sv) ← Telemetry.stage "ts.l2.store.open" (openServer db)
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let files ← Telemetry.stagePure "ts.l2.files" fun _ => loadFiles snap repo
  -- the checker's export of the project (`--export FILE`, with `--prefix` the project's directory in the repository)
  let checker ← match flagOf args "--export" with
    | none => pure none
    | some ep =>
      match ← loadDoc ep with
      | .ok d => Telemetry.stagePure "ts.l2.checker" fun _ => some (TypeScriptPlugin.Query.Checker.ofDoc d ((flagOf args "--prefix").getD ""))
      | .error e => do IO.eprintln s!"export: {e}"; return 1
  let (specs, lines) ← Telemetry.stagePure "ts.l2.analyse" fun _ => TypeScriptPlugin.Query.analyse files checker
  Telemetry.count "ts.l2.constructs" specs.length
  if commit then
    let fetch (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
    let objs ← Telemetry.stagePure "ts.l2.objects" fun _ => Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) specs
    let all := Noema.Layer2.typeObjects ++ TypeScriptPlugin.Query.typeObjects ++ objs
    match ← Telemetry.stage "ts.l2.commit" (commitObjects (dbHooks dbh) sv all "WG-6596: TypeScript constructs and links") with
    | .error e => do IO.eprintln e; Sqlite.close dbh; return 1
    | .ok _ => pure ()
    IO.println s!"committed {specs.length} constructs of {files.length} files"
  else
    for l in lines do IO.println l
  Sqlite.close dbh
  return 0

/-- What marks an export as done: its prefix, size and modification time. A changed export is redone. -/
def stamp (path prefix_ : String) : IO String := do
  let m ← System.FilePath.metadata path
  return s!"{prefix_}\t{m.byteSize}\t{m.modified.sec}.{m.modified.nsec}"

/-- `query-batch --db DB --repo R --list LIST --out DIR`: `query-l2` and `query-facts` for every line of LIST
(`name TAB export TAB prefix`), the stored files read once. Each export commits its constructs, then writes
`DIR/<name>.tsv` (its facts), `DIR/<name>.ids` (the object ids it committed) and `DIR/<name>.done`; a rerun skips
the exports whose `.done` still matches. `DIR/committed.ids` is the union of the `.ids` of the last run's list: an id
in it that no export of this list holds (a construct that is gone, an export dropped from the list) is removed. -/
def batch (args : List String) : IO UInt32 := do
  let some db := flagOf args "--db" | do IO.eprintln "--db DB"; return 2
  let some list := flagOf args "--list" | do IO.eprintln "--list LIST"; return 2
  let some out := flagOf args "--out" | do IO.eprintln "--out DIR"; return 2
  let repo := (flagOf args "--repo").getD "quarry"
  let items := ((← IO.FS.readFile list).splitOn "\n").filterMap fun l =>
    match ((l.replace "\r" "").splitOn "\t") with
    | [n, e, p] => some (n, e, p)
    | _ => none
  IO.FS.createDirAll out
  let mut todo : List (String × String × String) := []
  for (n, e, p) in items do
    let done := s!"{out}/{n}.done"
    let finished ← if ← System.FilePath.pathExists done then pure ((← IO.FS.readFile done) == (← stamp e p)) else pure false
    if finished then IO.println s!"skip {n}: done" else todo := todo ++ [(n, e, p)]
  let (dbh, sv0) ← openServer db
  let some snap := head? sv0 | do IO.eprintln "no head revision"; return 1
  let files := loadFiles snap repo
  let fetch (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
  IO.println s!"loaded {files.length} files; {todo.length} of {items.length} exports to do"
  let mut sv := sv0
  for (n, e, p) in todo do
    let t0 ← IO.monoMsNow
    let d ← match TypeScriptPlugin.Export.decode (← IO.FS.readFile e) with
      | .ok d => pure d
      | .error err => do IO.eprintln s!"{n}: export: {err}"; Sqlite.close dbh; return 1
    let (specs, lines) := TypeScriptPlugin.Query.analyse files (some (TypeScriptPlugin.Query.Checker.ofDoc d p))
    let objs := Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) specs
    let all := Noema.Layer2.typeObjects ++ TypeScriptPlugin.Query.typeObjects ++ objs
    match ← commitObjects (dbHooks dbh) sv all "WG-6596: TypeScript constructs and links" (authorize := true) with
    | .error err => do IO.eprintln s!"{n}: {err}"; Sqlite.close dbh; return 1
    | .ok sv' => sv := sv'
    IO.FS.writeFile s!"{out}/{n}.tsv.tmp" (String.join (lines.map (· ++ "\n")))
    IO.FS.rename s!"{out}/{n}.tsv.tmp" s!"{out}/{n}.tsv"
    IO.FS.writeFile s!"{out}/{n}.ids" (String.join (objs.map (·.1 ++ "\n")))
    IO.FS.writeFile s!"{out}/{n}.done" (← stamp e p)
    IO.println s!"{n}: {specs.length} constructs, {lines.length} facts, {(← IO.monoMsNow) - t0} ms"
  -- the constructs no export of the list holds any more
  let mut held : Std.HashSet ObjId := {}
  let mut complete := true
  for (n, _, _) in items do
    let f := s!"{out}/{n}.ids"
    if ← System.FilePath.pathExists f then
      for l in (← IO.FS.readFile f).splitOn "\n" do
        if !l.isEmpty then held := held.insert l
    else complete := false
  let prevFile := s!"{out}/committed.ids"
  if !complete then
    IO.println "some exports have no .ids (committed by an older query-batch): stale constructs are not removed"
  else
    let prevText ← if ← System.FilePath.pathExists prevFile then IO.FS.readFile prevFile else pure ""
    let prev : List String := (prevText.splitOn "\n").filter (!·.isEmpty)
    let some snap1 := head? sv | do IO.eprintln "no head revision"; Sqlite.close dbh; return 1
    let stale := prev.filter fun id => !held.contains id && (snap1.get? id).isSome
    match ← removeObjects (dbHooks dbh) sv stale "TypeScript constructs no export holds" with
    | .error err => do IO.eprintln err; Sqlite.close dbh; return 1
    | .ok _ => pure ()
    IO.FS.writeFile prevFile (String.join ((held.toArray.qsort (· < ·)).toList.map (· ++ "\n")))
    IO.println s!"removed {stale.length} constructs and links no export holds"
  Sqlite.close dbh
  return 0

end TsQueryCmd

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  match args with
  | ["roundtrip", path] =>
    match ← loadDoc path with
    | .error e =>
      IO.eprintln s!"ROUNDTRIP-FAIL decode: {e}"
      pure 1
    | .ok d =>
      let problems := d.check
      if !problems.isEmpty then
        for p in problems do IO.eprintln s!"CHECK {p}"
        IO.eprintln s!"ROUNDTRIP-FAIL {problems.length} reference problem(s)"
        pure 1
      else
        let text ← IO.FS.readFile path
        if d.encode == text then
          IO.println s!"ROUNDTRIP-OK bytes={text.utf8ByteSize} files={d.files.length} nodes={d.nodes.length} types={d.types.length} symbols={d.syms.length} imports={d.imports.length} diags={d.diags.length}"
          pure 0
        else
          IO.eprintln "ROUNDTRIP-FAIL re-encoding differs from the input"
          pure 1
  | ["census", path, proj] =>
    match ← loadDoc path with
    | .error e =>
      IO.eprintln s!"CENSUS-FAIL decode: {e}"
      pure 1
    | .ok d =>
      let problems ← NoemaShell.Telemetry.stagePure "ts.export.check" fun _ => d.check
      if !problems.isEmpty then
        for p in problems do IO.eprintln s!"CHECK {p}"
        pure 1
      else
        let t ← treeOf d proj
        let r ← TsTel.runTimed t
        let vmap ← NoemaShell.Telemetry.stagePure "ts.verdicts" fun _ => verdictMap t r
        let verdictOf (n : NodeRec) : Verdict := (vmap.get? n.id).getD { cls := .lexical }
        let lines ← NoemaShell.Telemetry.stagePure "ts.census.report" fun _ => TypeScriptPlugin.Census.report path d verdictOf
        for l in lines do IO.println l
        pure 0
  | ["numbers", path] =>
    let text ← IO.FS.readFile path
    match TypeScriptPlugin.NumStr.check text with
    | .error e =>
      IO.eprintln s!"NUMBERS-FAIL {e}"
      pure 1
    | .ok (n, s) =>
      IO.println s!"NUMBERS-OK numbers={n} strings={s} selftest=ok"
      pure 0
  | ["js-census", exp, proj, out] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-CENSUS-FAIL {e}"
      pure 1
    | .ok t =>
      let r ← TsTel.runTimed t
      let rows := r.rows
      let defs := defsOf r
      let P := program defs
      let vmap ← NoemaShell.Telemetry.stagePure "ts.verdicts" fun _ => verdictMap t r
      let lines ← NoemaShell.Telemetry.stagePure "ts.jscensus.report" fun _ => TypeScriptPlugin.JsCensus.report exp t rows vmap
      for l in lines do IO.println l
      let unty ← NoemaShell.Telemetry.stagePure "ts.typecheck" fun _ => untyped P defs
      for l in unty do IO.println l
      IO.FS.writeFile out (String.join (upRows rows |>.map (· ++ "
")))
      IO.println s!"JS-CENSUS-OK upRows={rows.length} wrote {out}"
      pure (if unty.isEmpty then 0 else 1)
  | ["host-boundary", exp, proj, out] =>
    -- the host boundary the program compiles against (WG-6643): the globals and host-module bindings it refers to, from
    -- which the Node driver generates its recording stub host
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"HOST-BOUNDARY-FAIL {e}"
      pure 1
    | .ok t =>
      let lines := TypeScriptPlugin.JsHost.listing t (TypeScriptPlugin.JsHost.Boundary.of t)
      IO.FS.writeFile out (String.join (lines.map (· ++ "
")))
      IO.println s!"HOST-BOUNDARY-OK entries={lines.length} wrote {out}"
      pure 0
  | ["js-defs", exp, proj, out] =>
    -- the generated definitions of the translated functions, one per line: the byte-identity check (WG-6633)
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-DEFS-FAIL {e}"
      pure 1
    | .ok t =>
      let defs := defsOf (← TsTel.runTimed t)
      let lines := defs.map fun (id, d) => s!"{id}\t{(repr d).pretty 1000000000}"
      IO.FS.writeFile out (String.join (lines.map (· ++ "\n")))
      IO.println s!"JS-DEFS-OK definitions={defs.length} wrote {out}"
      pure 0
  | ["js-agree", exp, proj, cases, expected] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-AGREE-FAIL {e}"
      pure 1
    | .ok t =>
      let defs := defsOf (← TsTel.runTimed t)
      let P := program defs
      let lines := caseLines (← IO.FS.readFile cases)
      let (n, bad) := agreeAll P lines (parseExpected (← IO.FS.readFile expected))
      for b in bad do IO.println b
      IO.println s!"AGREE {n} of {lines.length} cases; disagreements {bad.length}"
      pure (if bad.isEmpty then 0 else 1)
  | ["js-regex", cases, expected, pfx] => do
      let lines := TypeScriptPlugin.JsRegexAgree.regexCaseLines (← IO.FS.readFile cases)
      let (n, bad, refused) := TypeScriptPlugin.JsRegexAgree.regexAgreeAll pfx lines
        (parseExpected (← IO.FS.readFile expected))
      for b in bad do IO.println b
      for r in refused do IO.println r
      IO.println s!"AGREE {n} of {lines.length} regex cases; disagreements {bad.length}; refused {refused.length}"
      pure (if bad.isEmpty && refused.isEmpty then 0 else 1)
  | ["js-dump", exp, proj, name] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-DUMP-FAIL {e}"
      pure 1
    | .ok t =>
      for n in t.nodes do
        if (n.kind == "FunctionDeclaration" || n.kind == "VariableDeclaration" || n.kind == "EnumDeclaration") && (t.nameSym? n.id).map t.symName == some name then
          for l in dump t n.id 0 do IO.println l
      pure 0
  | ["js-literals", nodeFile] =>
    let (n, bad) := literalCheck (caseLines (← IO.FS.readFile nodeFile))
    for b in bad do IO.println b
    IO.println s!"LITERALS {n} agree; disagreements {bad.length}"
    pure (if bad.isEmpty then 0 else 1)
  | "query-l2" :: r => TsQueryCmd.run r true
  | "query-facts" :: r => TsQueryCmd.run r false
  | "query-batch" :: r => TsQueryCmd.batch r
  | _ =>
    IO.eprintln "usage: noema-ts roundtrip EXPORT | census EXPORT PROJECT | numbers FIXTURE | js-census EXPORT PROJECT OUT.tsv | js-agree EXPORT PROJECT CASES EXPECTED | host-boundary EXPORT PROJECT OUT | js-literals NODE.tsv | query-l2/query-facts --db DB --repo R --export E --prefix P | query-batch --db DB --repo R --list LIST --out DIR"
    pure 2
