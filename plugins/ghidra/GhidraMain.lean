import GhidraPlugin.Export
import GhidraPlugin.Translate
import GhidraPlugin.Agree
import Noema.Pe.Parse
import Noema.Pe.Map
/-!
# `noema-ghidra`: the Ghidra P-code export, decoded, checked and translated (WG-6578)

    noema-ghidra roundtrip EXPORT              decode, check the digest, re-encode: the bytes must be identical
    noema-ghidra check EXPORT EXE MAP          every instruction's bytes against the PE image, the binary digest,
                                               the sections, the function entries against the link map
    noema-ghidra census EXPORT EXE MAP OUT.tsv every function translated or refused with a named reason

Exit 1 when the export is not canonical, does not match the image, or a translated definition does not type check.
-/
open GhidraPlugin.Export GhidraPlugin.Translate GhidraPlugin.Agree

def hexNib (n : Nat) : Char := Nat.digitChar n

def loadDoc (path : String) : IO (Except String Doc) := do
  pure (decode (← IO.FS.readFile path))

def decodeHex (s : String) : Option ByteArray := Id.run do
  let cs := s.toList.toArray
  if cs.size % 2 != 0 then return none
  let mut out := ByteArray.empty
  for i in [0:cs.size / 2] do
    match cs[2 * i]?, cs[2 * i + 1]? with
    | some a, some b =>
      match hexVal a, hexVal b with
      | some x, some y => out := out.push (UInt8.ofNat (16 * x + y))
      | _, _ => return none
    | _, _ => return none
  return some out

/-- The image bytes at a virtual address, through the PE sections. -/
def imageBytes (img : Noema.Pe.Image) (file : ByteArray) (va n : Nat) : Option ByteArray :=
  if va < img.imageBase then none else
  match Noema.Pe.rvaToOff img.sections (va - img.imageBase) with
  | some o => if o + n ≤ file.size then some (file.extract o (o + n)) else none
  | none => none

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", path] =>
    let text ← IO.FS.readFile path
    match decode text with
    | .error e => IO.eprintln s!"ROUNDTRIP-FAIL decode: {e}"; pure 1
    | .ok d =>
      let dg := bodyDigest d
      if dg != d.digest then
        IO.eprintln s!"ROUNDTRIP-FAIL digest: stated {d.digest} computed {dg}"; pure 1
      else
        let insns := d.funcs.foldl (fun n f => n + f.insns.size) 0
        IO.println s!"ROUNDTRIP-OK bytes={text.utf8ByteSize} funcs={d.funcs.size} insns={insns} digest={dg}"
        pure 0
  | ["check", path, exe, mapPath] =>
    let .ok d ← loadDoc path | IO.eprintln "CHECK-FAIL decode"; pure 1
    let file ← IO.FS.readBinFile exe
    let .ok img := Noema.Pe.parse file | IO.eprintln "CHECK-FAIL pe parse"; pure 1
    let mut bad := 0
    if Noema.Hash.sha256HexBA file != d.binary then
      IO.eprintln "CHECK binary digest differs"; bad := bad + 1
    if d.base != img.imageBase then IO.eprintln "CHECK image base differs"; bad := bad + 1
    let mut insns := 0
    for f in d.funcs do
      for i in f.insns do
        insns := insns + 1
        match imageBytes img file i.addr i.len, decodeHex i.bytes with
        | some a, some b =>
          if a != b then
            if bad < 20 then IO.eprintln s!"CHECK bytes differ at {hexStr i.addr}"
            bad := bad + 1
        | _, _ =>
          if bad < 20 then IO.eprintln s!"CHECK no image bytes at {hexStr i.addr}"
          bad := bad + 1
    let lm := Noema.Pe.parseMap (← IO.FS.readFile mapPath)
    let entries : Std.HashSet Nat := d.funcs.foldl (fun s f => s.insert f.entry) {}
    let textLo := 0x140001000
    let nsyms := lm.syms.filter fun (p : String × Nat) => p.2 ≥ textLo && p.2 < textLo + 0x2000000
    let found := nsyms.filter fun (p : String × Nat) => entries.contains p.2
    let valley := lm.syms.filter fun (p : String × Nat) => p.1.startsWith "nyn."
    let valleyFound := valley.filter fun (p : String × Nat) => entries.contains p.2
    IO.println s!"CHECK instructions={insns} byte-mismatches={bad} functions={d.funcs.size} linkmap-symbols={nsyms.length} entries-found={found.length} valley-symbols={valley.length} valley-entries-found={valleyFound.length}"
    pure (if bad == 0 then 0 else 1)
  | ["census", path, exe, mapPath, outPath] =>
    let .ok d ← loadDoc path | IO.eprintln "CENSUS-FAIL decode"; pure 1
    let _ := exe
    let lm := Noema.Pe.parseMap (← IO.FS.readFile mapPath)
    let symAt : Std.HashMap Nat String := lm.syms.foldl (fun m p => if m.contains p.2 then m else m.insert p.2 p.1) {}
    let entries : Std.HashSet Nat := d.funcs.foldl (fun s f => s.insert f.entry) {}
    let allInsns : Std.HashSet Nat := d.funcs.foldl (fun s f => f.insns.foldl (fun s i => s.insert i.addr) s) {}
    -- pass 1: which functions translate (a call to a function not translated is the effect, so success does not
    -- depend on the others)
    let mut ok : Std.HashSet Nat := {}
    let mut why : Std.HashMap Nat String := {}
    for f in d.funcs do
      match translateFn entries entries d.userops d.sections d.sectionData f with
      | .ok _ => ok := ok.insert f.entry
      | .error e => why := why.insert f.entry e
    -- pass 2: the final definitions, calls to untranslated functions as effects
    let mut defs : List (Noema.DefId × Noema.DefDecl) := []
    let mut rows : Array String := #[]
    let mut nValley := 0
    let mut nValleyOk := 0
    let mut reasons : Std.HashMap String Nat := {}
    for f in d.funcs do
      let sym := (symAt.get? f.entry).getD "-"
      let isV := sym.startsWith "nyn."
      if isV then nValley := nValley + 1
      match why.get? f.entry with
      | some e =>
        let key := (e.splitOn ":").headD e
        reasons := reasons.insert key ((reasons.getD key 0) + 1)
        rows := rows.push s!"{hexStr f.entry}\t{sym}\t{f.insns.size}\trefused\t{e}\t{GhidraPlugin.Translate.Flow.explainRefusal entries allInsns d.userops d.sections d.sectionData f e}"
      | none =>
        match translateFn entries ok d.userops d.sections d.sectionData f with
        | .ok (ds, _, rs) =>
          defs := ds ++ defs
          if isV then nValleyOk := nValleyOk + 1
          rows := rows.push s!"{hexStr f.entry}\t{sym}\t{f.insns.size}\ttranslated\t{String.intercalate "," rs}\t-"
        | .error e => rows := rows.push s!"{hexStr f.entry}\t{sym}\t{f.insns.size}\trefused\t{e}\t{GhidraPlugin.Translate.Flow.explainRefusal entries allInsns d.userops d.sections d.sectionData f e}"
    -- orphan blocks (`GPX3`, WG-6664): each block translated through `translateFn` as a Func-shaped record, keeping
    -- only its instruction definitions: the pseudo-entry alias `ghidra.fn:<start>` is dropped, because an orphan
    -- block claims no function entry. A block that refuses (for example a branch out of the block, which
    -- `translateFn`'s own-instruction boundary rejects) contributes no definitions and is named on stderr; the
    -- census TSV rows and counts above are about functions and are unchanged.
    let mut nOrphRefused := 0
    for b in d.orphans do
      let pf : Func := { entry := b.start, name := "orphan", thunk := false, body := b.insns.foldl (fun a i => a + i.len) 0, insns := b.insns }
      match translateFn entries ok d.userops d.sections d.sectionData pf with
      | .ok (ds, _, _) => defs := (ds.filter (fun p => p.1 != fnId b.start)) ++ defs
      | .error e =>
        nOrphRefused := nOrphRefused + 1
        IO.eprintln s!"ORPHAN-REFUSED {hexStr b.start} {e}"
    IO.eprintln s!"ORPHANS blocks={d.orphans.size} refused={nOrphRefused}"
    let lay : Layout := { regs := 0x2000, regions := [] }
    let P := program lay defs
    let mut untyped := 0
    for p in defs do
      if !typeChecks P p.2 then
        if untyped < 10 then IO.eprintln s!"UNTYPED {p.1}"
        untyped := untyped + 1
    IO.FS.writeFile outPath ("entry\tsymbol\tinsns\tstatus\tdetail\texplanation\n" ++ String.intercalate "\n" rows.toList ++ "\n")
    let rs := reasons.toList.toArray.qsort (fun a b => a.2 > b.2)
    IO.println s!"CENSUS functions={d.funcs.size} translated={ok.size} refused={d.funcs.size - ok.size} valley={nValley} valley-translated={nValleyOk} definitions={defs.length} untyped={untyped}"
    for (r, n) in rs do IO.println s!"REASON {r}\t{n}"
    pure (if untyped == 0 then 0 else 1)
  | "agree" :: path :: exe :: mapPath :: casesPath :: nativePath :: outPath :: rest =>
    let .ok d ← loadDoc path | IO.eprintln "AGREE-FAIL decode"; pure 1
    let file ← IO.FS.readBinFile exe
    let .ok img := Noema.Pe.parse file | IO.eprintln "AGREE-FAIL pe parse"; pure 1
    let lm := Noema.Pe.parseMap (← IO.FS.readFile mapPath)
    let cases := ((← IO.FS.readFile casesPath).splitOn "\n").filterMap parseCase |>.toArray
    let native := ((← IO.FS.readFile nativePath).splitOn "\n").filterMap (fun l => if l.isEmpty then none else
      match l.splitOn " " with
      | [_, v] => parseHex v
      | _ => none) |>.toArray
    if native.size != cases.size then
      IO.eprintln s!"AGREE-FAIL {cases.size} cases but {native.size} native results"; return 1
    let mutate := rest == ["--mutate"]
    let (lines, ran, bad, notRun) := agree d img file lm.syms cases native mutate
    IO.FS.writeFile outPath (String.intercalate "\n" lines.toList ++ "\n")
    IO.println s!"AGREE cases={cases.size} ran={ran} agree={ran - bad} disagree={bad} not-run={notRun} mutated={mutate}"
    pure (if bad == 0 then 0 else 1)
  | _ => IO.eprintln "usage: noema-ghidra roundtrip|check|census|agree ..."; pure 2
