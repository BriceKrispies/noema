import Noema
import Codegen.Spirv
import NynPlugin.SpirvKir
import NynPlugin.SpirvPorts
/-!
# `noema-spirv`: nyn's SPIR-V modules from Noema definitions, and the byte comparison (WG-6399)

* `noema-spirv khir DUMP`: decodes nyn's kernel HIR dump, encodes it again and requires the same
  bytes (the decoder check); prints the sha256 of the file and what it holds.

No generated program is run; the tool reads and writes files only.
-/
open Noema.Hash

def hexOfBA (b : ByteArray) : String := sha256Hex b.data.toList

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

def main (args : List String) : IO UInt32 := do
  match args with
  | ["khir", dump] => khirCmd dump
  | _ =>
    IO.println "usage: noema-spirv khir DUMP"
    return 2
