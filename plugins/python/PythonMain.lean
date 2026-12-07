import PythonPlugin.Blob
/-!
# The Python plugin's tool (WG-6551)

`noema-python roundtrip BUNDLE`: decodes a `PYXB` bundle exported by the pinned CPython (`plugins/python/exporter`),
re-encodes every blob and the bundle, and reports whether the bytes are identical.  Reads a file only; run it under the
sandbox like any built program.
-/
open PythonPlugin

/-- Number of values in a constant, an AST node or a code object (fuel bounds the nesting). -/
def countF : Nat → PVal → Nat
  | 0, _ => 0
  | f + 1, v =>
    match v with
    | .tuple xs | .list xs | .frozenset xs | .code xs => 1 + (xs.map (countF f)).foldl (· + ·) 0
    | .node _ fs as => 1 + (fs.map (fun p => countF f p.2)).foldl (· + ·) 0 + (as.map (fun p => countF f p.2)).foldl (· + ·) 0
    | _ => 1

def textOf (b : ByteArray) : String := (String.fromUTF8? b).getD "?"

def roundtrip (path : System.FilePath) : IO UInt32 := do
  let raw ← IO.FS.readBinFile path
  match decodeBundle raw with
  | .error e => IO.eprintln s!"bundle: {e}"; return 1
  | .ok bundle =>
    let mut bad := 0
    let mut values := 0
    for e in bundle.entries do
      match decodeBlob e.blob with
      | .error err =>
        IO.eprintln s!"{textOf e.path}: {err}"; bad := bad + 1
      | .ok b =>
        values := values + countF (b.sourceLen + 1000000) b.tree + countF (b.sourceLen + 1000000) b.code
        if (putBlob b).data != e.blob.data then
          IO.eprintln s!"{textOf e.path}: re-encoding differs"; bad := bad + 1
    let bundleSame := (putBundle bundle).data == raw.data
    IO.println s!"files {bundle.entries.length}, values {values}, blobs identical {bundle.entries.length - bad}, bundle identical {bundleSame}"
    return if bad == 0 && bundleSame then 0 else 1

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", p] => roundtrip p
  | _ => IO.eprintln "usage: noema-python roundtrip BUNDLE"; return 2
