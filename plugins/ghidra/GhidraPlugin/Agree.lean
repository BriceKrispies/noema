import GhidraPlugin.Translate
import Noema.Pe.Parse
import Noema.Pe.Map
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# Agreement of the translated P-code with native execution (WG-6578)

For each recorded case (a function at its link-map address, arguments as bit patterns) the translated definitions
run on the reference machine from an initial state (registers per the Windows x64 calling convention, a stack
region, the image's data the function reads) and the result is compared with the native result of the same function
in the same executable image. A case whose function is refused, or whose run ends in a failure or an effect, is
reported as not run, with its reason; it is never counted as agreeing. A function that dispatches or branches
into a `GPX3` orphan block (WG-6664) runs with that block's definitions in the program: the closure below
discovers every unit the root can reach (calls, branch targets and switch targets, from functions and from
orphan blocks alike), computes their joint fixpoint (`jointSucc`) over that discovered universe, and the run
assembles the surviving functions' and orphan blocks' definitions, so a landing on an orphan instruction finds
its definition exactly as in the census.
-/
namespace GhidraPlugin.Agree

open Noema GhidraPlugin.Export GhidraPlugin.Translate

def stackBase : Nat := 0x7ff000000000
def stackSize : Nat := 0x1000
def regBytes : Nat := 0x2000

def setLE (b : ByteArray) (off size v : Nat) : ByteArray := Id.run do
  let mut a := b.data
  for i in [0:size] do
    a := a.setIfInBounds (off + i) (UInt8.ofNat ((v >>> (8 * i)) % 256))
  return ByteArray.mk a

def getLE (b : ByteArray) (off size : Nat) : Nat := Id.run do
  let mut v := 0
  for i in [0:size] do
    v := v + ((b.data[off + i]?).getD 0).toNat * 2 ^ (8 * i)
  return v

def intSlots : Array Nat := #[0x8, 0x10, 0x80, 0x88]
def xmmOff (i : Nat) : Nat := 0x1200 + 0x40 * i

def letterSize : Char → Nat
  | 'q' => 8 | 'd' => 4 | 'b' => 1 | 'f' => 4 | 'D' => 8 | _ => 0

/-- The reference-machine value of `10^k` (the probe's `refPow`): wrapping u64 multiplication, or binary64 /
binary32 round-to-nearest, as a bit pattern. -/
def refPow (w : String) (k : Nat) : Option Nat :=
  let (one, ten, p) : Lit × Lit × Prim := match w with
    | "u64" => (.u64 1, .u64 10, .iBin .mul .u64)
    | "f64" => (.f64 0x3FF0000000000000, .f64 0x4024000000000000, .fBin .mul .f64)
    | _ => (.f32 0x3F800000, .f32 0x41200000, .fBin .mul .f32)
  let e := (List.range k).foldl (fun acc _ => Noema.Expr.prim p [acc, .lit ten]) (.lit one)
  let P : Program := { type? := fun _ => none, eff? := fun _ => none, def? := fun _ => none }
  match (Noema.run P 100000 (Noema.Config.start e)).1 with
  | .value (.lit (.u64 v)) => some v.toNat
  | .value (.lit (.f64 v)) => some v.toNat
  | .value (.lit (.f32 v)) => some v.toNat
  | _ => none

def refOf (sym : String) (args : List Nat) : Option Nat :=
  match args with
  | [k] =>
    if sym.endsWith ".ncam.pow10_u64" then refPow "u64" k
    else if sym.endsWith ".ncam.pow10_exact" then refPow "f64" k
    else if sym.endsWith ".bindings_text.pow10_f32" then refPow "f32" k
    else none
  | _ => none

structure Case where
  sym : String
  sig : String
  args : List Nat

def parseCase (line : String) : Option Case :=
  match line.splitOn " " with
  | sym :: sig :: rest =>
    match rest.mapM parseHex with
    | some args => some { sym := sym, sig := sig, args := args }
    | none => none
  | _ => none

structure Ctx where
  doc : Doc
  byEntry : Std.HashMap Nat Func
  entries : Std.HashSet Nat
  img : Pe.Image
  file : ByteArray
  /-- the orphan blocks by their start, and the instruction-to-block / instruction-to-function maps, all built
  once over the document for the dependency discovery in `discover` -/
  orphanByStart : Std.HashMap Nat OrphanBlock
  orphanStartOf : Std.HashMap Nat Nat
  funcOwnerOf : Std.HashMap Nat Nat
  allOrphans : Std.HashSet Nat
  allInsns : Std.HashSet Nat

/-- Classify a branch or switch target `t` for dependency discovery: the function entries and orphan block
starts whose units must be in the discovered universe for a unit landing on `t`. An orphan instruction start
leads to its block; a function instruction leads to its owner function exactly when the landing unit is an
orphan pseudo-function (a function landing on another function's interior instruction refuses regardless, and
landing on its entry is the entry itself, listed either way); anything else leads to the entry `t` itself when
`t` is an exported entry. -/
def scanClassify (c : Ctx) (pseudo : Bool) (t : Nat) : List Nat × List Nat :=
  match c.orphanStartOf.get? t with
  | some st => ([], [st])
  | none =>
    match c.funcOwnerOf.get? t with
    | some e => if pseudo then ([e], []) else if c.entries.contains t then ([t], []) else ([], [])
    | none => if c.entries.contains t then ([t], []) else ([], [])

/-- The dependency units of one unit for discovery: call targets that are exported entries, branch and const
`BRANCHIND` targets classified by `scanClassify`, and switch-dispatch targets enumerated under the
all-candidate context (a superset of the targets under any smaller landable set, as in `unitDeps`). -/
def scanUnitDeps (c : Ctx) (pseudo : Bool) (f : Func) : List Nat × List Nat :=
  let addT (acc : List Nat × List Nat) (t : Nat) : List Nat × List Nat :=
    let (es, os) := scanClassify c pseudo t
    (es ++ acc.1, os ++ acc.2)
  let branchAcc : List Nat × List Nat :=
    f.insns.foldl (fun acc i =>
      i.ops.foldl (fun acc op =>
        match op.name with
        | "CALL" =>
          match op.ins[0]? with
          | some v =>
            if v.space == .ram && c.entries.contains v.off then (v.off :: acc.1, acc.2) else acc
          | none => acc
        | "BRANCH" | "CBRANCH" =>
          match op.ins[0]? with
          | some v => if v.space == .ram then addT acc v.off else acc
          | none => acc
        | "BRANCHIND" =>
          match op.ins[0]? with
          | some v => if v.space == .const then addT acc v.off else acc
          | none => acc
        | _ => acc) acc) ([], [])
  let own : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
  let extra : Std.HashSet Nat := if pseudo then c.allInsns else c.allOrphans
  let ctxDisc : GhidraPlugin.Translate.Ctx := { next := none, insns := own, entries := c.entries, callable := c.entries, userops := c.doc.userops, sections := c.doc.sections, sectionBytes := c.doc.sectionData, orphans := extra, switchTargets := [] }
  (GhidraPlugin.Translate.Flow.switchDispatch ctxDisc f).foldl
    (fun acc p => p.2.foldl addT acc) branchAcc

/-- The worklist step of `discover` (fuel-bounded recursion): pop one queued unit, mark it seen and queue its
dependency units. The queued sets hold every unit ever queued, so each unit is queued at most once and the
number of steps is at most the number of units in the document plus the root - the fuel `discover` supplies. -/
def discoverGo (c : Ctx) : Nat →
    Std.HashSet Nat → Std.HashSet Nat → Std.HashSet Nat → Std.HashSet Nat → List Nat → List Nat →
    Std.HashSet Nat × Std.HashSet Nat
  | 0, seenF, seenO, _, _, _, _ => (seenF, seenO)
  | fuel + 1, seenF, seenO, queuedF, queuedO, workF, workO =>
    match workF with
    | e :: rest =>
      if seenF.contains e then discoverGo c fuel seenF seenO queuedF queuedO rest workO
      else
        match c.byEntry.get? e with
        | none => discoverGo c fuel (seenF.insert e) seenO queuedF queuedO rest workO
        | some f =>
          let (es, os) := scanUnitDeps c false f
          let workF' := es.foldl (fun w x => if queuedF.contains x then w else x :: w) rest
          let workO' := os.foldl (fun w x => if queuedO.contains x then w else x :: w) workO
          let queuedF' := es.foldl (fun q x => q.insert x) queuedF
          let queuedO' := os.foldl (fun q x => q.insert x) queuedO
          discoverGo c fuel (seenF.insert e) seenO queuedF' queuedO' workF' workO'
    | [] =>
      match workO with
      | st :: rest =>
        if seenO.contains st then discoverGo c fuel seenF seenO queuedF queuedO [] rest
        else
          match c.orphanByStart.get? st with
          | none => discoverGo c fuel seenF (seenO.insert st) queuedF queuedO [] rest
          | some b =>
            let (es, os) := scanUnitDeps c true (orphanFunc b)
            let workF' := es.foldl (fun w x => if queuedF.contains x then w else x :: w) []
            let workO' := os.foldl (fun w x => if queuedO.contains x then w else x :: w) rest
            let queuedF' := es.foldl (fun q x => q.insert x) queuedF
            let queuedO' := os.foldl (fun q x => q.insert x) queuedO
            discoverGo c fuel seenF (seenO.insert st) queuedF' queuedO' workF' workO'
      | [] => (seenF, seenO)

/-- Every unit reachable from `root` by syntactic dependency (`scanUnitDeps`), the functions by entry and the
orphan blocks by start: the universe `closure` runs the joint fixpoint over. Reachability here is syntactic
over every operation of every discovered unit, an over-approximation of the calls and landings a translation
actually makes (which is the safe direction: no unit a translation can reach is outside the universe). -/
def discover (c : Ctx) (root : Nat) : Std.HashSet Nat × Std.HashSet Nat :=
  discoverGo c (c.doc.funcs.size + c.doc.orphans.size + 3) {} {} (({} : Std.HashSet Nat).insert root) {} [root] []

/-- The functions reachable from `root`, which of them translate, and the surviving orphan block starts:
the joint fixpoint (`jointSucc`) over the discovered universe (`discover`), whose units' translation outcomes
depend only on units inside the universe (every syntactic dependency is discovered), so the fixpoint there is
the restriction of the document-wide one. A missing root keeps the refusal `no-such-function`. -/
def closure (c : Ctx) (root : Nat) :
    Std.HashMap Nat (Except String Unit) × Std.HashSet Nat := Id.run do
  match c.byEntry.get? root with
  | none =>
    let mut seen : Std.HashMap Nat (Except String Unit) := {}
    seen := seen.insert root (.error "no-such-function")
    return (seen, {})
  | some _ =>
    let (seenF, seenO) := discover c root
    let funcs : List Func := seenF.toList.filterMap c.byEntry.get?
    let blocks : List OrphanBlock := seenO.toList.filterMap c.orphanByStart.get?
    let (succF, succO) :=
      jointSucc c.entries c.doc.userops c.doc.sections c.doc.sectionData funcs blocks
    let candO : Std.HashSet Nat := orphanInsnAddrs blocks succO
    let mut seen : Std.HashMap Nat (Except String Unit) := {}
    for f in funcs do
      if succF.contains f.entry then
        seen := seen.insert f.entry (.ok ())
      else
        match translateFn c.entries c.entries c.doc.userops c.doc.sections c.doc.sectionData candO f with
        | .error r => seen := seen.insert f.entry (.error r)
        | .ok _ => seen := seen.insert f.entry (.ok ())
    return (seen, succO)

/-- The constants of the functions that point into the image: their data regions (a window of the image's bytes). -/
def dataRegions (c : Ctx) (fs : List Func) : List (Nat × ByteArray) := Id.run do
  let lo := c.img.imageBase
  let hi := c.img.imageBase + c.img.sizeOfImage
  let mut seen : Std.HashSet Nat := {}
  let mut out : List (Nat × ByteArray) := []
  for f in fs do
    for i in f.insns do
      for o in i.ops do
        if o.name == "BRANCH" || o.name == "CBRANCH" || o.name == "CALL" then continue
        for v in o.ins do
          let isAddr := (v.space == .const && v.size == 8) || v.space == .ram
          if isAddr && v.off ≥ lo && v.off < hi && !seen.contains v.off then
            seen := seen.insert v.off
            let want := if v.space == .ram then max 16 v.size else 256
            -- clip to the section's raw data
            let mut n := want
            while n > 0 && (Pe.rvaToOff c.img.sections (v.off - lo + n - 1)).isNone do n := n - 1
            if n > 0 then
              match Pe.rvaToOff c.img.sections (v.off - lo) with
              | some fo => if fo + n ≤ c.file.size then out := (v.off, c.file.extract fo (fo + n)) :: out
              | none => pure ()
  return out

structure Outcome' where
  status : String
  value : Option Nat := none

def runCase (c : Ctx) (entry : Nat) (cs : Case) : Outcome' := Id.run do
  let (cl, succO) := closure c entry
  match cl.get? entry with
  | some (.ok ()) => pure ()
  | some (.error r) => return { status := s!"not-run:refused:{r}" }
  | none => return { status := "not-run:no-function" }
  let okSet : Std.HashSet Nat := cl.fold (fun s k v => match v with | .ok () => s.insert k | .error _ => s) {}
  let fs := okSet.toList.filterMap c.byEntry.get?
  let succBlocks : List OrphanBlock := succO.toList.filterMap c.orphanByStart.get?
  let candO : Std.HashSet Nat := orphanInsnAddrs succBlocks succO
  let candAll : Std.HashSet Nat := candO.union (funcInsnAddrs fs okSet)
  let mut defs : List (DefId × DefDecl) := []
  for f in fs do
    match translateFn c.entries okSet c.doc.userops c.doc.sections c.doc.sectionData candO f with
    | .ok (ds, _, _) => defs := ds ++ defs
    | .error r => return { status := s!"not-run:refused:{r}" }
  for b in succBlocks do
    match translateFn c.entries okSet c.doc.userops c.doc.sections c.doc.sectionData candAll (orphanFunc b) with
    | .ok (ds, _, _) => defs := (ds.filter (fun p => p.1 != fnId b.start)) ++ defs
    | .error r => return { status := s!"not-run:refused:{r}" }
  -- layout: registers, the stack, the data the functions read (the functions and the orphan blocks run)
  let data := dataRegions c (fs ++ succBlocks.map orphanFunc)
  let mut regions : List Region := [{ base := stackBase, size := stackSize, stOff := regBytes }]
  let mut at_ := regBytes + stackSize
  for (v, b) in data do
    regions := regions ++ [{ base := v, size := b.size, stOff := at_ }]
    at_ := at_ + b.size
  let lay : Layout := { regs := regBytes, regions := regions }
  let mut st := ByteArray.mk (Array.replicate at_ 0)
  for (v, b) in data do
    let r := (regions.find? (fun r => r.base == v)).getD { base := 0, size := 0, stOff := 0 }
    let mut a := st.data
    for i in [0:b.size] do a := a.setIfInBounds (r.stOff + i) ((b.data[i]?).getD 0)
    st := ByteArray.mk a
  st := setLE st 0x20 8 (stackBase + 0xF00)
  let sigs := cs.sig.splitOn ">"
  let argL := (sigs.headD "").toList
  let mut ints := 0
  let mut i := 0
  for (ch, v) in argL.zip cs.args do
    if ch == 'f' || ch == 'D' then st := setLE st (xmmOff i) (letterSize ch) v
    else
      st := setLE st (intSlots.getD ints 0) 8 v
      ints := ints + 1
    i := i + 1
  let retCh := ((sigs.getD 1 "").toList.headD 'q')
  let P := program lay defs
  let e : Expr := .app (.ref (fnId entry) []) (.lit (.bytes st))
  match (Noema.run P 20000000 (Noema.Config.start e)).1 with
  | .value (.lit (.bytes b)) =>
    let off := if retCh == 'f' || retCh == 'D' then xmmOff 0 else 0
    return { status := "ran", value := some (getLE b off (letterSize retCh)) }
  | .value _ => return { status := "not-run:result-not-bytes" }
  | .failed m => return { status := s!"not-run:failed:{m.replace " " "_"}" }
  | .request op _ _ => return { status := s!"not-run:effect:{op}" }
  | .stuck w => return { status := s!"not-run:stuck:{w.replace " " "_"}" }
  | .exhausted _ => return { status := "not-run:fuel" }

/-- The agreement run; `mutate` flips the lowest bit of the native result of the first and the last case, which the
comparison must then report. Returns the report lines and the number of disagreements. -/
def agree (doc : Doc) (img : Pe.Image) (file : ByteArray) (syms : List (String × Nat)) (cases : Array Case)
    (native : Array Nat) (mutate : Bool) : Array String × Nat × Nat × Nat := Id.run do
  let symAt : Std.HashMap String Nat := syms.foldl (fun m p => if m.contains p.1 then m else m.insert p.1 p.2) {}
  let orphanStartOf : Std.HashMap Nat Nat :=
    doc.orphans.foldl (fun m b => b.insns.foldl (fun m i => m.insert i.addr b.start) m) {}
  let funcOwnerOf : Std.HashMap Nat Nat :=
    doc.funcs.foldl (fun m f => f.insns.foldl (fun m i => m.insert i.addr f.entry) m) {}
  let allOrphans : Std.HashSet Nat :=
    doc.orphans.foldl (fun s b => b.insns.foldl (fun s i => s.insert i.addr) s) {}
  let allInsnAddrs : Std.HashSet Nat :=
    allOrphans.union (doc.funcs.foldl (fun s f => f.insns.foldl (fun s i => s.insert i.addr) s) {})
  let c : Ctx := { doc := doc, byEntry := doc.funcs.foldl (fun m f => m.insert f.entry f) {},
                   entries := doc.funcs.foldl (fun s f => s.insert f.entry) {}, img := img, file := file,
                   orphanByStart := doc.orphans.foldl (fun m b => m.insert b.start b) {},
                   orphanStartOf := orphanStartOf, funcOwnerOf := funcOwnerOf,
                   allOrphans := allOrphans, allInsns := allInsnAddrs }
  let mut lines : Array String := #[]
  let mut ran := 0
  let mut bad := 0
  let mut notRun := 0
  for h : idx in [0:cases.size] do
    let cs := cases[idx]
    let nat0 := native.getD idx 0
    let nat := if mutate && (idx == 0 || idx + 1 == cases.size) then nat0 ^^^ 1 else nat0
    let args := " ".intercalate (cs.args.map hexStr)
    match symAt.get? cs.sym with
    | none => lines := lines.push s!"{idx} {cs.sym} {cs.sig} {args} native={hexStr nat} NOT-RUN no-link-map-symbol"; notRun := notRun + 1
    | some va =>
      let o := runCase c va cs
      match o.value with
      | some v =>
        ran := ran + 1
        let rf := refOf cs.sym cs.args
        let refTxt := match rf with | some r => s!" reference={hexStr r}" | none => ""
        let refBad := match rf with | some r => r != nat0 || r != v | none => false
        let ok := v == nat && !refBad
        if !ok then bad := bad + 1
        lines := lines.push s!"{idx} {cs.sym} {cs.sig} {args} native={hexStr nat} translated={hexStr v}{refTxt} {if ok then "AGREE" else "DISAGREE"}"
      | none =>
        notRun := notRun + 1
        lines := lines.push s!"{idx} {cs.sym} {cs.sig} {args} native={hexStr nat} NOT-RUN {o.status}"
  return (lines, ran, bad, notRun)

end GhidraPlugin.Agree
