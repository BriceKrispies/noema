import Noema
import Codegen.Spirv
import NynPlugin.SpirvLower
import NynPlugin.SpirvModules
import NynPlugin.SpirvPorts
/-!
# `noema-spirv`: nyn's SPIR-V modules from Noema definitions, and the byte comparison (WG-6399)

* `noema-spirv gen OUTDIR`: lowers every kernel of `NynPlugin.Spv.modules` with the Noema emitter
  and writes `<published file>.spv` for each module it can lower; names what it cannot (with the
  forms it has not ported).
* `noema-spirv table REFDIR GENDIR`: the comparison.  One line per module of nyn's directory
  (`ports`): published file, nyn's sha256, Noema's sha256 (`-` when none), and `equal`,
  `different` or `missing`; then the counts.  Exit status 0 only when every module is `equal`.
* `noema-spirv inventory REFDIR`: file, size, instruction count and sha256 of nyn's modules.
* `noema-spirv roundtrip REFDIR`: decodes every module of nyn's directory with the Noema reader
  and prints it again with the Noema printer; each must equal its input.

No generated program is run; the tool reads and writes files only.
-/
open Noema.Hash

def hexOfBytes (bs : List Nat) : String := sha256Hex (bs.map fun n => n.toUInt8)

def readBytes (path : String) : IO (Option (List Nat)) := do
  if ← System.FilePath.pathExists path then
    let b ← IO.FS.readBinFile path
    return some (b.toList.map fun x => x.toNat)
  else return none

def portFile (kernel : String) : Option String :=
  (NynPlugin.Spv.ports.find? fun p => p.2 == kernel).map (·.1)

def genCmd (out : String) : IO UInt32 := do
  IO.FS.createDirAll out
  let mut ok := 0
  let mut bad := 0
  for k in NynPlugin.Spv.modules do
    let r := NynPlugin.Spv.lower k
    match portFile k.name with
    | none => IO.println s!"{k.name}: no published file in ports"; bad := bad + 1
    | some f =>
      if r.refused.isEmpty && r.unported.isEmpty then
        match r.m.bytes with
        | some bs =>
          IO.FS.writeBinFile (out ++ "/" ++ f) ⟨(bs.map fun n => n.toUInt8).toArray⟩
          ok := ok + 1
        | none => IO.println s!"{f}: no encoding (an instruction is too long)"; bad := bad + 1
      else
        IO.println s!"{f}: refused {r.refused} unported {r.unported}"
        bad := bad + 1
  IO.println s!"generated {ok}, not generated {bad}, of {NynPlugin.Spv.modules.length} kernels in the table"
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
  IO.println s!"equal {eq} / {total}; different {diff}; missing {miss}"
  return (if eq == total then 0 else 1)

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

def main (args : List String) : IO UInt32 := do
  match args with
  | ["gen", out] => genCmd out
  | ["table", ref, gen] => tableCmd ref gen
  | ["inventory", ref] => inventoryCmd ref
  | ["roundtrip", ref] => roundtripCmd ref
  | _ =>
    IO.println "usage: noema-spirv gen OUTDIR | table REFDIR GENDIR | inventory REFDIR | roundtrip REFDIR"
    return 2
