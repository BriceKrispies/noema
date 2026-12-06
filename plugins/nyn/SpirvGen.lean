import Noema
import Codegen.Spirv
import NynPlugin.SpirvLower
import NynPlugin.SpirvPorts
import NynPlugin.SpirvManifest
/-!
# `noema-spirv`: nyn's SPIR-V modules from Noema definitions, and the byte comparison (WG-6399)

* `noema-spirv khir DUMP`: decodes nyn's kernel HIR dump, encodes it again and requires the same
  bytes (the decoder check); prints the sha256 of the file and what it holds.
* `noema-spirv gen DUMP OUTDIR`: lowers every kernel of the dump with the Noema emitter and writes
  `<published file>` for each module it can lower; names what it cannot (the refusals and the forms
  not yet ported).
* `noema-spirv table REFDIR GENDIR`: the comparison.  One line per module of nyn's directory
  (`ports`): published file, nyn's sha256, Noema's sha256 (`-` when none), and `equal`,
  `different` or `missing`; then the counts.  Exit status 0 only when every module is `equal`.
* `noema-spirv manifest DIR`: writes `DIR/manifest.json` from the modules in `DIR` (`spv_dir.py`'s derivation).
* `noema-spirv inventory REFDIR`: file, size, instruction count and sha256 of nyn's modules.
* `noema-spirv roundtrip REFDIR`: decodes every module of nyn's directory with the Noema reader
  and prints it again with the Noema printer; each must equal its input.

No generated program is run; the tool reads and writes files only.
-/
open Noema.Hash

def hexOfBA (b : ByteArray) : String := sha256Hex b.data.toList
def hexOfBytes (bs : List Nat) : String := sha256Hex (bs.map fun n => n.toUInt8)

def readBytes (path : String) : IO (Option (List Nat)) := do
  if ← System.FilePath.pathExists path then
    let b ← IO.FS.readBinFile path
    return some (b.toList.map fun x => x.toNat)
  else return none

def khirCmd (path : String) : IO UInt32 := do
  let bytes ← IO.FS.readBinFile path
  IO.println s!"file {path}: {bytes.size} bytes, sha256 {hexOfBA bytes}"
  match NynPlugin.Spv.decode bytes with
  | .error e => IO.println s!"decode refused: {e}"; return 1
  | .ok f =>
    let bodies := f.kernels.foldl (fun n k => n + k.functions.size) 0
    let exprs := f.kernels.foldl (fun n k => k.functions.foldl (fun m b => m + b.exprs.size) n) 0
    IO.println s!"producer {f.producer}: {f.types.size} types, {f.kernels.size} kernels, {bodies} bodies, {exprs} expressions"
    let again := NynPlugin.Spv.encode f
    if again == bytes then
      IO.println "re-encoding is byte-identical to the input"
      return 0
    else
      IO.println s!"re-encoding differs: {again.size} bytes against {bytes.size}"
      return 1

def portFile (kernel : String) : Option String :=
  (NynPlugin.Spv.ports.find? fun p => p.2 == kernel).map (·.1)

def genCmd (dump out : String) : IO UInt32 := do
  let bytes ← IO.FS.readBinFile dump
  match NynPlugin.Spv.decode bytes with
  | .error e => IO.println s!"decode refused: {e}"; return 1
  | .ok f =>
    IO.FS.createDirAll out
    let mut ok := 0
    let mut bad := 0
    let mut skipped := 0
    for k in f.kernels do
      match portFile k.name with
      | none => skipped := skipped + 1
      | some file =>
        let (bs, refused, unported) := NynPlugin.Spv.lowerKernel f.types k
        match bs with
        | some b =>
          IO.FS.writeBinFile (out ++ "/" ++ file) ⟨(b.map fun n => n.toUInt8).toArray⟩
          ok := ok + 1
        | none =>
          IO.println s!"{file}: refused {refused.take 2} unported {unported.take 2}"
          bad := bad + 1
    IO.println s!"generated {ok}, not generated {bad}, not published {skipped}, of {f.kernels.size} kernels in the dump"
    return (if bad == 0 then 0 else 1)

def tableCmd (ref gen : String) : IO UInt32 := do
  let mut eq := 0
  let mut diff := 0
  let mut miss := 0
  for (f, _) in NynPlugin.Spv.ports do
    let r ← readBytes (ref ++ "/" ++ f)
    let g ← readBytes (gen ++ "/" ++ f)
    let rh := match r with | some b => hexOfBytes b | none => "-"
    let gh := match g with | some b => hexOfBytes b | none => "-"
    let st := match g with
      | none => "missing"
      | some gb => match r with
        | some rb => if rb == gb then "equal" else "different"
        | none => "no-reference"
    if st == "equal" then eq := eq + 1 else if st == "missing" then miss := miss + 1 else diff := diff + 1
    IO.println s!"{f}\t{rh}\t{gh}\t{st}"
  let total := NynPlugin.Spv.ports.length
  let rm ← readBytes (ref ++ "/manifest.json")
  let gm ← readBytes (gen ++ "/manifest.json")
  let ms := match rm, gm with
    | some a, some b => if a == b then "equal" else "different"
    | _, none => "missing"
    | none, _ => "no-reference"
  let rh := match rm with | some b => hexOfBytes b | none => "-"
  let gh := match gm with | some b => hexOfBytes b | none => "-"
  IO.println s!"manifest.json	{rh}	{gh}	{ms}"
  IO.println s!"equal {eq} / {total}; different {diff}; missing {miss}; manifest {ms}"
  return (if eq == total && ms == "equal" then 0 else 1)

def inventoryCmd (ref : String) : IO UInt32 := do
  for (f, k) in NynPlugin.Spv.ports do
    match ← readBytes (ref ++ "/" ++ f) with
    | none => IO.println s!"{f}\t{k}\tmissing"
    | some b =>
      let n := match Codegen.Spirv.wordsOfBytes b with
        | some ws => match Codegen.Spirv.decode ws with | some d => d.insts.length | none => 0
        | none => 0
      IO.println s!"{f}\t{k}\t{b.length}\t{n}\t{hexOfBytes b}"
  return 0

def roundtripCmd (ref : String) : IO UInt32 := do
  let mut ok := 0
  let mut bad := 0
  for (f, _) in NynPlugin.Spv.ports do
    match ← readBytes (ref ++ "/" ++ f) with
    | none => IO.println s!"{f}: missing"; bad := bad + 1
    | some b =>
      match Codegen.Spirv.wordsOfBytes b with
      | none => IO.println s!"{f}: not whole words"; bad := bad + 1
      | some ws =>
        match Codegen.Spirv.decode ws with
        | none => IO.println s!"{f}: not decodable"; bad := bad + 1
        | some d =>
          if Codegen.Spirv.bytesOfWords d.words == b then ok := ok + 1
          else IO.println s!"{f}: printed differently"; bad := bad + 1
  IO.println s!"round trip: {ok} equal, {bad} not"
  return (if bad == 0 then 0 else 1)

def manifestOf (dir : String) : IO (Option String) := do
  let mut mods : List (String × Codegen.Spirv.Decoded) := []
  for (f, _) in (NynPlugin.Spv.ports.mergeSort fun a b => a.1 ≤ b.1) do
    match ← readBytes (dir ++ "/" ++ f) with
    | none => IO.println s!"{f}: missing"; return none
    | some b =>
      match Codegen.Spirv.wordsOfBytes b >>= Codegen.Spirv.decode with
      | none => IO.println s!"{f}: not decodable"; return none
      | some d => mods := mods ++ [(f, d)]
  return NynPlugin.Spv.manifestText mods

def manifestCmd (dir : String) : IO UInt32 := do
  match ← manifestOf dir with
  | none => return 1
  | some t =>
    IO.FS.writeFile (dir ++ "/manifest.json") t
    IO.println s!"wrote manifest.json: {t.utf8ByteSize} bytes, sha256 {hexOfBA t.toUTF8}"
    return 0

def main (args : List String) : IO UInt32 := do
  match args with
  | ["khir", dump] => khirCmd dump
  | ["gen", dump, out] => genCmd dump out
  | ["manifest", dir] => manifestCmd dir
  | ["table", ref, gen] => tableCmd ref gen
  | ["inventory", ref] => inventoryCmd ref
  | ["roundtrip", ref] => roundtripCmd ref
  | _ =>
    IO.println "usage: noema-spirv khir DUMP | gen DUMP OUTDIR | manifest DIR | table REFDIR GENDIR | inventory REFDIR | roundtrip REFDIR"
    return 2
