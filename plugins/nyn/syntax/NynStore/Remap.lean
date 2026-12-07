import NynPlugin.NMIR
import NynSyntax.Lex
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# NMIR of the canonical sources against NMIR of the originals (WG-6480)

The oracle's check that the canonical form means the same: nyn's compiler exports the NMIR of the original
sources and of the canonical sources.  They differ in source positions (lines and columns in instructions,
terminators, blocks, inline sites, variables, function spans, and the trap sites the program's own runtime messages
print) and in the root path of the source files.  `remap` rewrites every position of the canonical NMIR through the
token map (the n-th token of the canonical file is the n-th token of the original) and the root path, then encodes;
the check is that this is byte for byte the NMIR of the originals.  Whatever still differs is reported by function.
-/
namespace NynStore.Remap

open NynPlugin.NMIR NynSyntax

/-- Line and column (1-based, bytes) of the start of each non-trivia token, and the position just after the last byte. -/
def tokenStarts (b : ByteArray) : Array (Nat × Nat) × (Nat × Nat) := Id.run do
  let mut res : Array (Nat × Nat) := #[]
  let mut line := 1
  let mut col := 1
  for t in lex b do
    if !isTrivia t.kind then res := res.push (line, col)
    for c in t.text.data do
      if c == 10 then
        line := line + 1
        col := 1
      else col := col + 1
  return (res, (line, col))

/-- Resolve `.` and `..` segments. -/
def normPath (p : String) : String :=
  let segs := p.splitOn "/"
  let out := segs.foldl (fun (acc : List String) s =>
    if s == "." then acc
    else if s == ".." then (match acc with | _ :: r => r | [] => [])
    else s :: acc) []
  "/".intercalate out.reverse

structure Stats where
  spans : Nat := 0
  mapped : Nat := 0
  unmapped : Nat := 0
  samples : Array String := #[]
  traps : Nat := 0
  synthetic : Nat := 0

/-- Position map of one file: canonical (line, column) to original. -/
abbrev FileMap := Std.HashMap (Nat × Nat) (Nat × Nat)

structure Ctx where
  origRoot : String
  canonRoot : String
  progPre : String
  maps : Array (Option FileMap)
  paths : Array String
  ids : Array Nat
  eofs : Array (Nat × Nat)

def mapSpan (c : Ctx) (st : IO.Ref Stats) (s : Span) : BaseIO Span := do
  st.modify fun x => { x with spans := x.spans + 1 }
  let pos := (c.ids.findIdx? (· == s.file)).getD 0
  match (c.maps[pos]?).bind id with
  | some fm =>
    match fm.get? (s.line, s.column) with
    | some (l, k) =>
      st.modify fun x => { x with mapped := x.mapped + 1 }
      return { s with line := l, column := k }
    | none =>
      let (ce, oe) := (c.eofs[pos]?).getD (0, 0)
      if ce > 0 && s.line ≥ ce then
        -- a position after the end of the file: generated code, counted from the end of the file
        st.modify fun x => { x with synthetic := x.synthetic + 1 }
        return { s with line := s.line - ce + oe }
      st.modify fun x => { x with unmapped := x.unmapped + 1, samples :=
        if x.samples.size < 12 then x.samples.push s!"{c.paths[pos]?.getD "?"}:{s.line}:{s.column}" else x.samples }
      return s
  | none =>
    st.modify fun x => { x with unmapped := x.unmapped + 1 }
    return s

def replacePrefix (s from_ to : String) : String :=
  if s.startsWith from_ then to ++ (s.drop from_.length).toString else s

/-- `path:line:col` -/
def mapSpanText (c : Ctx) (st : IO.Ref Stats) (s : String) : BaseIO String := do
  match s.splitOn ":" |>.reverse with
  | cs :: ls :: rest =>
    match cs.toNat?, ls.toNat? with
    | some col, some line =>
      let path := ":".intercalate rest.reverse
      let idx := c.paths.findIdx? (· == (replacePrefix path c.progPre ""))
      let np := replacePrefix path c.canonRoot c.origRoot
      match idx with
      | some i =>
        let sp ← mapSpan c st { file := c.ids.getD i 0, line, column := col }
        return s!"{np}:{sp.line}:{sp.column}"
      | none => return s
    | _, _ => return s
  | _ => return s

def u32At (b : ByteArray) (i : Nat) : Nat :=
  (b[i]?.getD 0).toNat ||| ((b[i + 1]?.getD 0).toNat <<< 8) ||| ((b[i + 2]?.getD 0).toNat <<< 16) ||| ((b[i + 3]?.getD 0).toNat <<< 24)

def setU32 (b : ByteArray) (i v : Nat) : ByteArray :=
  (List.range 4).foldl (fun b k =>
    if h : i + k < b.size then b.set (i + k) ((v >>> (8 * k)) &&& 255).toUInt8 h else b) b

def mapFunction (c : Ctx) (st : IO.Ref Stats) (f : Function) : BaseIO Function := do
  let span ← mapSpanText c st f.span
  let insts ← f.instructions.mapM fun x => do pure { x with span := ← mapSpan c st x.span }
  let terms ← f.terminators.mapM fun x => do pure { x with span := ← mapSpan c st x.span }
  let blocks ← f.blocks.mapM fun x => do pure { x with span := ← mapSpan c st x.span }
  let sites ← f.debug.sites.mapM fun x => do pure { x with call := ← mapSpan c st x.call }
  let vars ← f.debug.variables.mapM fun x => do pure { x with span := ← mapSpan c st x.span }
  let dspan ← mapSpan c st f.debug.span
  -- trap sites: five little-endian words (line, column, name offset, name length, fault), the inline frames, the file name
  -- the positions this function's own instructions and inline calls carry, to tell files of one base name apart
  let posOf (id : Nat) : Nat := (c.ids.findIdx? (· == id)).getD 0
  let mut known : Std.HashSet (Nat × Nat × Nat) := {}
  for x in f.instructions do known := known.insert (posOf x.span.file, x.span.line, x.span.column)
  for x in f.terminators do known := known.insert (posOf x.span.file, x.span.line, x.span.column)
  for x in f.debug.sites do known := known.insert (posOf x.call.file, x.call.line, x.call.column)
  let pick (cands : List Nat) (key : Nat × Nat) : Option (Nat × Nat) :=
    let hit := cands.find? fun i => known.contains (i, key.1, key.2) && (((c.maps[i]?).bind id).bind (·.get? key)).isSome
    match hit with
    | some i => ((c.maps[i]?).bind id).bind (·.get? key)
    | none => cands.findSome? fun i => ((c.maps[i]?).bind id).bind (·.get? key)
  let mut statics := f.statics
  for di in [0:f.statics.size] do
    if true then
      if true then
        match statics[di]? with
        | some s =>
          if s.bytes.size ≥ 20 && u32At s.bytes 8 ≥ 20 && u32At s.bytes 8 + u32At s.bytes 12 == s.bytes.size && s.bytes.extract (s.bytes.size - 4) s.bytes.size == ".nyn".toUTF8 then
            let mut bytes := s.bytes
            let mut ok := true
            -- the site itself: in the file whose base name the record carries
            let nOff := u32At s.bytes 8
            let nLen := u32At s.bytes 12
            let hname := (String.fromUTF8? (s.bytes.extract nOff (nOff + nLen))).getD ""
            let hc := (List.range c.paths.size).filter fun i => (((c.paths.getD i "").splitOn "/").getLast? == some hname)
            let hkey := (u32At bytes 0, u32At bytes 4)
            match pick hc hkey with
            | some (l, k) => bytes := setU32 (setU32 bytes 0 l) 4 k
            | none => ok := false
            -- the inline frames between the header and the name: (line, column, function length, file length), names
            let mut fp := 20
            for _ in [0:64] do
              if fp + 16 ≤ u32At s.bytes 8 then
                let fl := u32At s.bytes (fp + 8)
                let nl := u32At s.bytes (fp + 12)
                let fname := (String.fromUTF8? (s.bytes.extract (fp + 16 + fl) (fp + 16 + fl + nl))).getD ""
                let cands := (List.range c.paths.size).filter fun i =>
                  (((c.paths.getD i "").splitOn "/").getLast? == some fname)
                let key := (u32At bytes fp, u32At bytes (fp + 4))
                match pick cands key with
                | some (l, k) => bytes := setU32 (setU32 bytes fp l) (fp + 4) k
                | none => ok := false
                fp := fp + 16 + fl + nl + ((4 - (fl + nl) % 4) % 4)
            if ok then
              statics := statics.setIfInBounds di { s with bytes }
              st.modify fun x => { x with traps := x.traps + 1 }
            else st.modify fun x => { x with unmapped := x.unmapped + 1 }
        | none => pure ()
  return { f with span, instructions := insts, terminators := terms, blocks, statics,
                  debug := { span := dspan, sites, variables := vars } }

def readOpt (p : String) : IO (Option ByteArray) := do
  try pure (some (← IO.FS.readBinFile p)) catch _ => pure none

def run (origNmir canonNmir origRoot canonRoot prog : String) : IO UInt32 := do
  let ob ← IO.FS.readBinFile origNmir
  let cb ← IO.FS.readBinFile canonNmir
  let om ← match decode ob with | .ok m => pure m | .error e => do IO.eprintln s!"original NMIR: {e}"; return 1
  let cm ← match decode cb with | .ok m => pure m | .error e => do IO.eprintln s!"canonical NMIR: {e}"; return 1
  IO.println s!"original NMIR {ob.size} bytes, {om.functions.size} functions; canonical NMIR {cb.size} bytes, {cm.functions.size} functions"
  IO.println s!"original NMIR re-encodes to its own bytes: {(encode om).data == ob.data}"
  let origFiles := om.files.map (·.2)
  let canonFiles := cm.files.map (·.2)
  IO.println s!"file tables: {om.files.size} and {cm.files.size} entries, equal: {canonFiles == origFiles}"
  let mut maps : Array (Option FileMap) := #[]
  let mut eofs : Array (Nat × Nat) := #[]
  for p in canonFiles do
    let oPath := normPath (origRoot ++ "/" ++ prog ++ "/" ++ p)
    let cPath := normPath (canonRoot ++ "/" ++ prog ++ "/" ++ p)
    match ← readOpt oPath, ← readOpt cPath with
    | some o, some k =>
      let (os, oeof) := tokenStarts o
      let (ks, keof) := tokenStarts k
      eofs := eofs.push (keof.1, oeof.1)
      if os.size != ks.size then
        IO.println s!"  {p}: {os.size} original tokens, {ks.size} canonical"
        maps := maps.push none
      else
        let mut fm : FileMap := {}
        for (k, o) in ks.zip os do fm := fm.insert k o
        maps := maps.push (some fm)
    | _, _ => do IO.println s!"  {p}: cannot read"; maps := maps.push none; eofs := eofs.push (0, 0)
  let st ← IO.mkRef ({} : Stats)
  let ctx : Ctx := { origRoot, canonRoot, progPre := canonRoot ++ "/" ++ prog ++ "/", maps, paths := canonFiles, ids := cm.files.map (·.1), eofs }
  let mut fns : Array Function := #[]
  for f in cm.functions do fns := fns.push (← mapFunction ctx st f)
  let m' : Module := { cm with functions := fns, files := cm.files }
  let s ← st.get
  IO.println s!"positions visited {s.spans}, mapped through the token map {s.mapped}, unmapped {s.unmapped}, trap sites rewritten {s.traps}, positions after the end of a file shifted {s.synthetic}"
  for x in s.samples do IO.println s!"  unmapped: {x}"
  let nb := encode m'
  let same := nb.data == ob.data
  IO.println s!"canonical NMIR with positions mapped back is byte-identical to the original NMIR: {same}"
  if !same then
    let mut diffs : Array String := #[]
    let n := min om.functions.size m'.functions.size
    let mut nd := 0
    for (fa, fb) in om.functions.toList.zip m'.functions.toList do
      let a := putFunction fa ByteArray.empty
      let b := putFunction fb ByteArray.empty
      if a.data != b.data then
        nd := nd + 1
        if diffs.size < 15 then diffs := diffs.push fa.symbol
        if nd ≤ 4 then
          let cnt {α : Type} (enc : α → ByteArray → ByteArray) (xs ys : Array α) : Nat :=
            (xs.toList.zip ys.toList).foldl (fun n (x, y) => if (enc x ByteArray.empty).data == (enc y ByteArray.empty).data then n else n + 1) 0
          IO.println s!"  detail {fa.symbol}: span {fa.span == fb.span}, instructions differ {cnt putInst fa.instructions fb.instructions} of {fa.instructions.size}/{fb.instructions.size}, terminators {cnt putTerm fa.terminators fb.terminators}, blocks {cnt putBlock fa.blocks fb.blocks}, sites {cnt putSite fa.debug.sites fb.debug.sites}, variables {cnt putVariable fa.debug.variables fb.debug.variables}, statics {cnt putStatic fa.statics fb.statics}, symbols {cnt putSymbol fa.symbols fb.symbols}, blobs {fa.blobs.size}/{fb.blobs.size} equal {(fa.blobs.map (·.2)) == (fb.blobs.map (·.2))}, debug span {fa.debug.span.line == fb.debug.span.line}"
          for (x, y) in fa.statics.toList.zip fb.statics.toList do
            if x.bytes.data != y.bytes.data && x.bytes.size < 200 then
              IO.println s!"    static {x.bytes.data.toList} vs {y.bytes.data.toList}"
          for (x, y) in fa.instructions.toList.zip fb.instructions.toList do
            if (putInst x ByteArray.empty).data != (putInst y ByteArray.empty).data then
              IO.println s!"    inst op {x.op}/{y.op} span {x.span.line}:{x.span.column} vs {y.span.line}:{y.span.column} imm {x.immediate == y.immediate} dest {x.dest == y.dest} aux {x.aux == y.aux}"
              break
    IO.println s!"functions whose encoding differs: {nd} of {n}"
    for d in diffs do IO.println s!"  {d}"
    let ko := om.kernels.size
    IO.println s!"kernels {ko} vs {m'.kernels.size}, externals equal {om.externals == m'.externals}, vocabulary equal {om.vocabulary.map (·.1) == m'.vocabulary.map (·.1)}"
  return if same then 0 else 1

end NynStore.Remap
