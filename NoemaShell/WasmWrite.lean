import Noema.Wasm.Binary
import Noema.Wasm.Gen
/-!
# Writing Wasm modules to files

The only I/O of the Wasm backend: the bytes are computed by the pure encoder
(`Noema.Wasm.encodeBytes`) and written unchanged.
-/
namespace NoemaShell.WasmWrite

open Noema

/-- Write the binary encoding of `m` to `path` (a `.wasm` file). -/
def writeModule (path : System.FilePath) (m : Wasm.Module) : IO Unit :=
  IO.FS.writeBinFile path (Wasm.encodeBytes m)

/-- Generate the Wasm module of an IR program and write it to `path`. -/
def writeProgram (path : System.FilePath) (prog : Compile.IRProgram) : IO Unit :=
  match Wasm.Gen.genWasmChecked prog with
  | .ok (m, _) => writeModule path m
  | .error why => throw (IO.userError why)

end NoemaShell.WasmWrite
