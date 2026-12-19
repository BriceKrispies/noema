import NoemaShell.Shell
import NoemaShell.LangCli
import Noema.Lang.Store
import Noema.Lang.Gate
import Noema.Api.Handle
/-!
# `noema-lang`: the Noema language, Tier 0 (WG-6693)

```
noema-lang print     --db DB [--out FILE]       the head snapshot of a store as canonical clauses
noema-lang parse     --in FILE                  read a text; counts per kind and the snapshot id, or line:col and exit 1
noema-lang fmt       --in FILE [--out FILE]     the normal form of a text (objects in id order, one clause a line)
noema-lang roundtrip --db DB [--out FILE]       print the head snapshot, read the text back and compare:
                                                every object, every content id, the snapshot id, and the text itself
```

Tier 1 and the spec vocabulary (WG-6694, `docs/design/noema-lang-tier1.md`):

```
noema-lang check  --in FILE [--db DB]           read a file; with --db also the kernel check, the gates and holes
noema-lang fmt    --in FILE [--out FILE] [--db DB] [--tier0]
                                                the canonical Tier 1 text (every object printed by a candidate that reads
                                                back to it, else as a Tier 0 clause); --tier0: the Tier 0 normal form
noema-lang commit --in FILE --db DB --author A [--message M] [--authorize ID]...
                                                commit a file as one transaction (`txn.commit`) with the computed requiredProps
noema-lang show   --db DB --prefix P [--home H] [--out FILE]   stored objects as Tier 1 text
noema-lang gates  --db DB                       the Datalog gate audit of the whole store
noema-lang holes  --db DB --root ID...          the emission check: refuse when a hole or refusal is reachable from a root
noema-lang std    [--out FILE]                  the standard library (`Noema.Stdlib`, WG-6706) as Tier 1 text, checked to read
                                                back to the same objects
```

The standard library is visible to every file: its types resolve without a store, and `check` and `commit` add the
library objects that the file's objects reach and the store does not have yet to the snapshot and the transaction.

Everything pure is `Noema.Lang.Store`; this file reads a store, writes a file and reports.  Nothing is
committed to any store: a refusal writes nothing.
-/
open Noema Noema.Lang NoemaShell

def langHead? (sv : Api.Server) : Option Snapshot := do
  let r ← sv.api.store.head Store.mainBranch
  let rv ← sv.api.store.getRev r
  some rv.snapshot

structure Cfg where
  db : String := ""
  inp : String := ""
  out : String := ""
  author : String := ""
  message : String := ""
  authorize : List String := []
  tier0 : Bool := false
  prefix_ : String := ""
  home : String := ""
  roots : List String := []
  batch : String := ""
  fuel : Nat := 10000000

def parseArgs : List String → Cfg → Except String Cfg
  | [], c => .ok c
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--in" :: v :: r, c => parseArgs r { c with inp := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--author" :: v :: r, c => parseArgs r { c with author := v }
  | "--message" :: v :: r, c => parseArgs r { c with message := v }
  | "--authorize" :: v :: r, c => parseArgs r { c with authorize := c.authorize ++ [v] }
  | "--tier0" :: r, c => parseArgs r { c with tier0 := true }
  | "--prefix" :: v :: r, c => parseArgs r { c with prefix_ := v }
  | "--home" :: v :: r, c => parseArgs r { c with home := v }
  | "--root" :: v :: r, c => parseArgs r { c with roots := c.roots ++ [v] }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v }
  | "--fuel" :: v :: r, c =>
    match v.toNat? with
    | some n => parseArgs r { c with fuel := n }
    | none => .error s!"--fuel takes a number, found {v}"
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def langUsage : String := NoemaShell.LangCli.usage

def kindCounts (objs : Array (ObjId × SemObject)) : List (String × Nat) :=
  let m : Std.HashMap String Nat := objs.foldl (init := {}) fun m (_, o) => m.insert o.kind (m.getD o.kind 0 + 1)
  m.toList.toArray.qsort (fun a b => a.1 < b.1) |>.toList

def showCounts (objs : Array (ObjId × SemObject)) : String :=
  ", ".intercalate ((kindCounts objs).map fun (k, n) => s!"{k} {n}")

def loadHead (db : String) : IO Snapshot := do
  let (h, sv) ← Telemetry.stage "lang.store" (openServer db)
  Sqlite.close h
  match langHead? sv with
  | some s => pure s
  | none => throw (IO.userError "no head revision")

def snapId (entries : List (ObjId × SemObject)) : String :=
  (Hash.snapshotId (Snapshot.ofList entries)).hex

def doPrint (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let s ← loadHead c.db
  let text := printSnapshot s
  if c.out.isEmpty then IO.print text else IO.FS.writeFile c.out text
  IO.eprintln s!"printed {s.entries.length} objects, {text.utf8ByteSize} bytes"
  return 0

def readText (p : String) : IO String := do
  match String.fromUTF8? (← IO.FS.readBinFile p) with
  | some t => pure t
  | none => throw (IO.userError s!"{p}: not UTF-8")

def doParse (c : Cfg) : IO UInt32 := do
  if c.inp.isEmpty then IO.eprintln langUsage; return 2
  let text ← readText c.inp
  match parseObjects text with
  | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return 1
  | .ok objs =>
    IO.println s!"{objs.size} objects ({showCounts objs}); snapshot id {snapId objs.toList}"
    return 0

def doFmt0 (c : Cfg) : IO UInt32 := do
  if c.inp.isEmpty then IO.eprintln langUsage; return 2
  match fmtText (← readText c.inp) with
  | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return 1
  | .ok t =>
    if c.out.isEmpty then IO.print t else IO.FS.writeFile c.out t
    return 0

def doRoundtrip (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let t0 ← IO.monoMsNow
  let s ← loadHead c.db
  let entries := s.entries
  let t1 ← IO.monoMsNow
  let text := printObjects entries
  if !c.out.isEmpty then IO.FS.writeFile c.out text
  let t2 ← IO.monoMsNow
  match parseObjects text with
  | .error e =>
    IO.eprintln s!"REFUSED at {e.render}"
    return 1
  | .ok objs =>
    let t3 ← IO.monoMsNow
    let mut idMismatch := 0
    let mut objMismatch := 0
    let mut cidMismatch := 0
    let n := entries.length
    if objs.size != n then
      IO.eprintln s!"object count differs: stored {n}, read {objs.size}"
    for (a, b) in entries.zip objs.toList do
      if a.1 != b.1 then idMismatch := idMismatch + 1
      else if a.2 != b.2 then
        objMismatch := objMismatch + 1
        if objMismatch ≤ 5 then IO.eprintln s!"object differs: {a.1}"
      else if (Hash.contentIdOf a.2).hex != (Hash.contentIdOf b.2).hex then
        cidMismatch := cidMismatch + 1
    let snapA := (Hash.snapshotId s).hex
    let snapB := snapId objs.toList
    let text2 := printObjects (Snapshot.ofList objs.toList).entries
    let t4 ← IO.monoMsNow
    let fixed := text2 == text
    IO.println s!"objects: {n} ({showCounts objs})"
    IO.println s!"text: {text.utf8ByteSize} bytes"
    IO.println s!"order mismatches: {idMismatch}; objects not equal: {objMismatch}; content ids not equal: {cidMismatch}"
    IO.println s!"snapshot id: stored {snapA}, read {snapB}, {if snapA == snapB then "identical" else "DIFFERENT"}"
    IO.println s!"print(parse(text)) = text: {fixed}"
    IO.println s!"ms: load {t1 - t0}, print {t2 - t1}, parse {t3 - t2}, compare {t4 - t3}"
    return if idMismatch == 0 && objMismatch == 0 && cidMismatch == 0 && snapA == snapB && fixed && objs.size == n then 0 else 1


/-! ## Tier 1 -/

def overlay (base : Option Snapshot) (objs : List (ObjId × SemObject)) : Snapshot :=
  Snapshot.ofList ((base.map (·.entries)).getD [] ++ objs)

def sortObjs (l : List (ObjId × SemObject)) : List (ObjId × SemObject) := (l.toArray.qsort (fun a b => a.1 < b.1)).toList

def writeOut (c : Cfg) (text : String) : IO Unit :=
  if c.out.isEmpty then IO.print text else IO.FS.writeFile c.out text

def doFmt (c : Cfg) : IO UInt32 := do
  if c.tier0 then return ← doFmt0 c
  if c.inp.isEmpty then IO.eprintln langUsage; return 2
  let text ← readText c.inp
  let base ← if c.db.isEmpty then pure none else some <$> loadHead c.db
  let env : Env := { store := base, checkSpec := false }
  match elabFile env text with
  | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return 1
  | .ok p =>
    let objs := sortObjs p.objs.toList
    let ctx : Ctx := { home := p.home, snap := overlay base objs }
    let (out, sug, fb) := printFile ctx objs
    -- the text is a fixed point: it reads back to the same objects and prints to itself
    let again ← match elabFile env out with
      | .error e => IO.eprintln s!"the printed text does not read back: {e.render}"; pure none
      | .ok p2 => pure (some p2)
    let same := match again with
      | some p2 => sortObjs p2.objs.toList == objs
      | none => false
    let fixed := match again with
      | some p2 =>
        let o2 := sortObjs p2.objs.toList
        (printFile { home := p2.home, snap := overlay base o2 } o2).1 == out
      | none => false
    writeOut c out
    IO.eprintln s!"{objs.length} objects: {sug} printed in Tier 1 form, {fb} as Tier 0 clauses; reads back to the same objects: {same}; print(parse(text)) = text: {fixed}"
    return if same && fixed then 0 else 1

def describeKinds (objs : List (ObjId × SemObject)) : String :=
  showCounts objs.toArray

def statusCounts (pv : Preview) : String :=
  let ks := pv.verified.map fun v => reprStr v.status
  let m : Std.HashMap String Nat := ks.foldl (init := {}) fun m k => m.insert k (m.getD k 0 + 1)
  ", ".intercalate (m.toList.map fun (k, n) => s!"{k} {n}")

/-- The standard library objects reachable from `objs` that `base` does not have. -/
def stdNeeded (base : Option Snapshot) (objs : List (ObjId × SemObject)) : List (ObjId × SemObject) := Id.run do
  let lib := Noema.Stdlib.snapshot
  let mut seen : Std.HashSet String := {}
  let mut todo : List String := objs.flatMap (·.2.deps)
  let mut out : Array (ObjId × SemObject) := #[]
  -- every step pops one id; at most the initial ids plus the deps of each library object (pushed once, when it is
  -- first reached) are ever pushed, so this bound is never reached before the list is empty
  let fuel := todo.length + lib.entries.foldl (fun n (_, o) => n + o.deps.length) 0 + 1
  for _ in [0:fuel] do
    match todo with
    | [] => break
    | x :: rest =>
      todo := rest
      if seen.contains x then continue
      seen := seen.insert x
      match lib.get? x with
      | some o =>
        if !((base.bind (·.get? x)).isSome) && !(objs.any (·.1 == x)) then out := out.push (x, o)
        todo := o.deps.filter (fun d => !seen.contains d) ++ todo
      | none => pure ()
  return out.toList

/-- A file read against the head of an open store: the objects, the head overlaid with them (and the library objects
they reach), the gates, and the transaction that commits them. -/
def prepareIn (c : Cfg) (inp msg text : String) (sv : Api.Server) : IO (Except String (Prog × Snapshot × Gates × Txn)) := do
  let st := sv.api.store
  let some hd := st.head Store.mainBranch | return .error "no head"
  let some rv := st.getRev hd | return .error "no head revision"
  let base := rv.snapshot
  Telemetry.attrNat "store.objects" (fun _ => base.entries.length)
  match ← Telemetry.stagePure "lang.elab" (fun _ => elabFile { store := some base } text) with
  | .error e => return .error s!"{inp}:{e.render}"
  | .ok p =>
    Telemetry.attrNat "objects" (fun _ => p.objs.size)
    let lib ← Telemetry.stagePure "lang.std" (fun _ => stdNeeded (some base) p.objs.toList)
    let merged0 := overlay (some base) (lib ++ p.objs.toList)
    -- the entity families whose types this file changes are re-derived in the same transaction (WG-6797); their members
    -- are authorized together with the type change that caused them, never on their own
    let (reObjs, reIds, causes) := rederiveAffected merged0 (p.objs.toList.map (·.1))
    let merged := if reObjs.isEmpty then merged0 else overlay (some base) (lib ++ p.objs.toList ++ reObjs)
    let authorize := if causes.any (c.authorize.contains ·) then c.authorize ++ reIds else c.authorize
    let defs := p.objs.toList.filterMap fun (i, o) => match o with | .defn _ => some i | _ => none
    let g ← Telemetry.stagePure "lang.gates" (fun _ => requiredPropsOf merged defs)
    let t : Txn := { branch := Store.mainBranch, base := hd, ops := (lib ++ p.objs.toList ++ reObjs).map fun (i, o) => Op.put i o,
                     author := if c.author.isEmpty then "noema-lang" else c.author, role := "agent",
                     message := if msg.isEmpty then s!"noema-lang: {inp}" else msg,
                     authorizedChanges := authorize, requiredProps := g.required }
    return .ok (p, merged, g, t)

/-- Everything `check` and `commit` share: the file read against the store, the transaction, its gates. -/
def prepare (c : Cfg) : IO (Option (Option (Sqlite.Db × Api.Server) × Prog × Snapshot × Gates × Txn)) := do
  if c.inp.isEmpty then IO.eprintln langUsage; return none
  let text ← Telemetry.stage "lang.read" (readText c.inp)
  Telemetry.attrNat "bytes" (fun _ => text.utf8ByteSize)
  if c.db.isEmpty then
    match ← Telemetry.stagePure "lang.elab" (fun _ => elabFile { checkSpec := false } text) with
    | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return none
    | .ok p =>
      let snap := Snapshot.ofList (stdNeeded none p.objs.toList ++ p.objs.toList)
      let defs := p.objs.toList.filterMap fun (i, o) => match o with | .defn _ => some i | _ => none
      let g := requiredPropsOf snap defs
      return some (none, p, snap, g, default)
  let (h, sv) ← Telemetry.stage "lang.store" (openServer c.db)
  match ← prepareIn c c.inp c.message text sv with
  | .error m => Sqlite.close h; IO.eprintln m; return none
  | .ok (p, merged, g, t) => return some (some (h, sv), p, merged, g, t)

def reportGates (g : Gates) : IO Unit := do
  for r in g.rows do IO.println s!"gate {r.def_} / {r.test} / {r.ac}: {r.status}"
  for (d, t) in g.unverified do IO.println s!"gate {d} / {t}: the test verifies no AC (unresolved)"
  IO.println s!"requiredProps ({g.required.length}): {", ".intercalate g.required}"

def doCheck (c : Cfg) : IO UInt32 := do
  let some (srv?, p, merged, g, t) ← prepare c | return 1
  IO.println s!"{p.objs.size} objects ({showCounts p.objs})"
  let defs := p.objs.toList.filterMap fun (i, o) => match o with | .defn _ => some i | _ => none
  let holes ← Telemetry.stagePure "lang.holes" (fun _ => reachableHoles merged defs)
  IO.println s!"holes and refusals in {holes.length} of {defs.length} definitions: {holes.map (fun (d, ms) => s!"{d} {ms}")}"
  reportGates g
  let mut bad := g.problems
  match srv? with
  | none => IO.println "kernel check skipped (no --db)"
  | some (h, sv) =>
    match ← Telemetry.stagePure "lang.preview" (fun _ => Txn.previewIn Api.verifier sv.api.store t) with
    | .error r => bad := bad ++ [s!"preview rejected: {(Api.encRejection r).render}"]
    | .ok pv =>
      IO.println s!"kernel preview: {pv.problems.length} problems; obligations {pv.obligations.length}: {statusCounts pv}"
      for pr in pv.problems do bad := bad ++ [reprStr pr]
      for v in pv.verified do
        if reprStr v.status != "Noema.VStatus.proven" then IO.println s!"obligation {v.ob.key}: {reprStr v.status} {v.msg}"
    Sqlite.close h
  for b in bad do IO.eprintln s!"REFUSED: {b}"
  return if bad.isEmpty then 0 else 1

/-- Evaluation reads one validated store image without creating a database,
initializing a branch or running migrations. -/
private def evalSnapshot (c : Cfg) : IO (Option Snapshot) := do
  if c.db.isEmpty then
    let some (_, _, merged, _, _) ← prepare c | return none
    return some merged
  if c.inp.isEmpty then IO.eprintln langUsage; return none
  let text ← Telemetry.stage "lang.read" (readText c.inp)
  let st ← Telemetry.stage "lang.store" do
    let db ← Sqlite.openReadOnly c.db
    try orFail (Store.loadStore db)
    finally Sqlite.close db
  let sv : Api.Server := { api := { store := st, policy := Api.defaultPolicy } }
  match ← prepareIn c c.inp c.message text sv with
  | .error m => IO.eprintln m; return none
  | .ok (_, merged, _, _) => return some merged

/-- Evaluate closed unit roots without committing or migrating the input store.
SQLite may manage its own shared-memory files for WAL databases. The reference
machine reports effect requests without performing them. -/
def doEval (c : Cfg) : IO UInt32 := do
  if c.roots.isEmpty then IO.eprintln "eval needs --root ID"; return 2
  let some merged ← (try evalSnapshot c catch e => do IO.eprintln e; pure none) | return 1
  let P := merged.toProgram
  let mut checked : Std.HashSet ObjId := {}
  let line := fun (s : String) => (s.replace "\r" "\\r").replace "\n" "\\n"
  let mut bad := 0
  for r in c.roots do
    let some d := P.def? r | do
      IO.println s!"{line r} MISSING: no such definition"
      bad := bad + 1
      continue
    let ⟨0, .arrow .unit _ _, _⟩ := d | do
      IO.println s!"{line r} INVALID: expected a monomorphic function of unit"
      bad := bad + 1
      continue
    let mut invalid := false
    for id in merged.closure [r] do
      if checked.contains id then continue
      let some obj := merged.get? id | invalid := true; break
      unless (Check.wfObject P obj).isEmpty do
        invalid := true
        break
      if let .error _ := Check.checkObject P id obj then
        invalid := true
        break
      checked := checked.insert id
    if invalid then
      IO.println s!"{line r} INVALID: ill-typed definition or dependency"
      bad := bad + 1
      continue
    let e := Expr.app (.ref r []) (.lit .unit)
    match ← Telemetry.stagePure "lang.eval" (fun _ => runFast P c.fuel (Config.start e)) with
    | (.value v, _) => IO.println s!"{line r} = {line v.fmt}"
    | (.failed m, n) => IO.println s!"{line r} FAILED after {n} steps: {line m}"; bad := bad + 1
    | (.stuck w, n) => IO.println s!"{line r} STUCK after {n} steps: {w}"; bad := bad + 1
    | (.exhausted _, n) => IO.println s!"{line r} EXHAUSTED after {n} steps"; bad := bad + 1
    | (.request op _ _, n) => IO.println s!"{line r} REQUESTED effect {line op} after {n} steps"; bad := bad + 1
  return if bad == 0 then 0 else 1

def doCommit (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln "commit needs --db"; return 2
  let some (srv?, p, _, g, t) ← prepare c | return 1
  let some (h, sv) := srv? | return 1
  IO.println s!"{p.objs.size} objects ({showCounts p.objs})"
  reportGates g
  if !g.problems.isEmpty then
    for b in g.problems do IO.eprintln s!"REFUSED (gate): {b}"
    Sqlite.close h
    return 1
  match ← Telemetry.stagePure "lang.txn" (fun _ => Txn.commit Api.verifier sv.api.policy sv.api.store t) with
  | .error r =>
    IO.eprintln s!"REJECTED: {(Api.encRejection r).render}"
    Sqlite.close h
    return 1
  | .ok (st', rid) =>
    match ← Telemetry.stage "lang.persist" (Store.appendCommit h sv.api.store st').run with
    | .ok _ =>
      Sqlite.close h
      let n := (st'.getRev rid).map (·.snapshot.entries.length) |>.getD 0
      IO.println s!"committed revision {rid}: snapshot has {n} objects"
      return 0
    | .error e =>
      Sqlite.close h
      IO.eprintln s!"NOT PERSISTED: {e.describe}"
      return 1

/-- One commit session over many files (`commit --batch LIST`): the store is loaded once, and each line of LIST
(`PATH` or `PATH<TAB>MESSAGE`) is read against the head left by the lines before it and committed as its own
transaction, persisted before the next line is read.  A line that is refused leaves the store as it was and the
session goes on.  One line of output per file: `ok PATH ...` or `FAIL PATH: reason`.  Exit 0 when every file
committed, 1 otherwise. -/
def doCommitBatch (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln "commit needs --db"; return 2
  let lines := ((← readText c.batch).splitOn "\n").map (fun l => String.ofList (l.toList.filter (· != Char.ofNat 13))) |>.filter (!·.isEmpty)
  let (h, sv0) ← Telemetry.stage "lang.store" (openServer c.db)
  let out ← IO.getStdout
  let mut sv := sv0
  let mut bad := 0
  for l in lines do
    let (inp, msg) := match l.splitOn "\t" with
      | [a, b] => (a, b)
      | _ => (l, "")
    let r : Except String (String × Noema.Store) ← Telemetry.stage "lang.unit" do
      Telemetry.attr "path" (fun _ => inp)
      let text ← Telemetry.stage "lang.read" (readText inp)
      match ← prepareIn c inp msg text sv with
      | .error m => pure (.error m)
      | .ok (p, _, g, t) =>
        if !g.problems.isEmpty then pure (.error s!"REFUSED (gate): {"; ".intercalate g.problems}")
        else match ← Telemetry.stagePure "lang.txn" (fun _ => Txn.commit Api.verifier sv.api.policy sv.api.store t) with
          | .error rj => pure (.error s!"REJECTED: {(Api.encRejection rj).render}")
          | .ok (st', rid) =>
            match ← Telemetry.stage "lang.persist" (Store.appendCommit h sv.api.store st').run with
            | .error e => pure (.error s!"NOT PERSISTED: {e.describe}")
            | .ok _ =>
              let n := (st'.getRev rid).map (·.snapshot.entries.length) |>.getD 0
              pure (.ok (s!"{p.objs.size} objects, revision {rid}, snapshot {n} objects", st'))
    match r with
    | .ok (m, st') =>
      sv := { sv with api := { sv.api with store := st' } }
      out.putStrLn s!"ok {inp}: {m}"
    | .error m =>
      bad := bad + 1
      out.putStrLn s!"FAIL {inp}: {m}"
    out.flush
  Sqlite.close h
  out.putStrLn s!"committed {lines.length - bad} of {lines.length} files"
  return if bad == 0 then 0 else 1

def doShow (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let s ← loadHead c.db
  let objs := s.entries.filter fun (i, _) => i.startsWith c.prefix_
  let (out, sug, fb) := printFile { home := c.home, snap := s } objs
  writeOut c out
  IO.eprintln s!"{objs.length} objects: {sug} in Tier 1 form, {fb} as Tier 0 clauses"
  return 0

def doGates (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let s ← loadHead c.db
  match auditStore s with
  | .error e => IO.eprintln s!"audit failed: {e}"; return 1
  | .ok a =>
    let gated := (a.rows.map (·.1)).eraseDups
    let allGates := s.entries.filterMap fun (i, o) => match o with
      | .note t _ => if i.endsWith "#gate" then some t else none
      | _ => none
    IO.println s!"gated definitions: {allGates.length}; gated (definition, AC) pairs: {a.rows.length}"
    for (d, ac, st) in a.rows do IO.println s!"{d}\t{ac}\t{st}"
    for (d, t) in a.unverified do IO.println s!"{d}\t{t}\tunverified test"
    for (d, ac) in a.missed do IO.println s!"{d}\t{ac}\trequired by the spec's Gating field, not reached by the authored gate"
    for (m, why) in a.stale do IO.println s!"{m}\t{why}"
    -- the builder and the audit must agree
    let (rows, bad) := gateRows s allGates
    let key3 := fun (x : String × String × String) => x.1 ++ "|" ++ x.2.1 ++ "|" ++ x.2.2
    let mine := (rows.map fun r => (r.def_, r.ac, r.status)).toArray.qsort (fun x y => key3 x < key3 y) |>.toList
    let theirs := a.rows.toArray.qsort (fun x y => key3 x < key3 y) |>.toList
    let agree := mine == theirs && bad.length == a.unverified.length
    IO.println s!"unresolved: {(a.rows.filter (·.2.2 == "unresolved")).length}; hole: {(a.rows.filter (·.2.2 == "hole")).length}; evidenced: {(a.rows.filter (·.2.2 == "evidenced")).length}; claimed: {(a.rows.filter (·.2.2 == "claimed")).length}; tests verifying nothing: {a.unverified.length}; spec-required ACs missed: {a.missed.length}"
    IO.println s!"the audit and the requiredProps builder agree: {agree} (gated definitions {gated.length})"
    IO.println s!"stale entity members: {a.stale.length}"
    return if agree && a.stale.isEmpty then 0 else 1

def doHoles (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty || c.roots.isEmpty then IO.eprintln langUsage; return 2
  let s ← loadHead c.db
  let hs := reachableHoles s c.roots
  if hs.isEmpty then
    IO.println s!"emission allowed: no hole or refusal is reachable from {c.roots}"
    return 0
  else
    for (d, ms) in hs do IO.eprintln s!"EMISSION REFUSED: {d} holds {ms}"
    -- the frontier by reason: each distinct message, the number of definitions holding it, largest first
    let mut byReason : Std.HashMap String Nat := {}
    for (_, ms) in hs do
      for m in ms.eraseDups do byReason := byReason.insert m (byReason.getD m 0 + 1)
    let rows := byReason.toList.toArray.qsort (fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1))
    IO.println s!"frontier: {hs.length} definitions hold {rows.size} distinct holes or refusals"
    for (m, n) in rows do IO.println s!"{n}\t{m}"
    return 1

def doStd (c : Cfg) : IO UInt32 := do
  let objs := sortObjs Noema.Stdlib.objects
  let ctx : Ctx := { snap := Noema.Stdlib.snapshot }
  let (out, sug, fb) := printFile ctx objs
  let same ← match elabFile { checkSpec := false } out with
    | .ok p2 => pure (sortObjs p2.objs.toList == objs)
    | .error e => IO.eprintln s!"the library text does not read back: {e.render}"; pure false
  writeOut c out
  IO.eprintln s!"{objs.length} library objects: {sug} printed in Tier 1 form, {fb} as Tier 0 clauses; reads back to the same objects: {same}"
  return if same then 0 else 1

def main (args : List String) : IO UInt32 := Telemetry.withSwitch args fun args => do
  match args with
  | cmd :: rest => Telemetry.stage ("lang." ++ cmd) do
    match parseArgs rest {} with
    | .error e => IO.eprintln e; IO.eprintln langUsage; return 2
    | .ok c =>
      match cmd with
      | "print" => doPrint c
      | "parse" => doParse c
      | "fmt" => doFmt c
      | "roundtrip" => doRoundtrip c
      | "check" => doCheck c
      | "commit" => if c.batch.isEmpty then doCommit c else doCommitBatch c
      | "show" => doShow c
      | "gates" => doGates c
      | "holes" => doHoles c
      | "eval" => doEval c
      | "std" => doStd c
      | _ => IO.eprintln langUsage; return 2
  | [] => IO.eprintln langUsage; return 2
