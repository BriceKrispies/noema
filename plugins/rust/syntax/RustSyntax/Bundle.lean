import RustSyntax.Tree
/-!
# Bundles of exported files (WG-6418)

`RSYB` v1: `"RSYB" version(=1) count (path blob)*`, every `path` a length-prefixed UTF-8 string and every `blob`
a length-prefixed `RSYN` blob (`RustSyntax.decode`).  Entries are sorted by path bytes.
-/
namespace RustSyntax

def bundleMagic : ByteArray := ⟨#[0x52, 0x53, 0x59, 0x42]⟩

structure Entry where
  path : String
  blob : ByteArray

def readEntries : Nat → ByteArray → Nat → Nat → Array Entry → Except String (Array Entry × Nat)
  | 0, _, pos, 0, acc => .ok (acc, pos)
  | 0, _, _, _, _ => .error "entry count too large"
  | fuel + 1, b, pos, left, acc =>
    if left == 0 then .ok (acc, pos)
    else
      match readBytes b pos with
      | .error e => .error e
      | .ok (p, p1) =>
        match String.fromUTF8? p with
        | none => .error "path is not UTF-8"
        | some path =>
          match readBytes b p1 with
          | .error e => .error e
          | .ok (blob, p2) => readEntries fuel b p2 (left - 1) (acc.push ⟨path, blob⟩)

def decodeBundle (b : ByteArray) : Except String (Array Entry) :=
  if b.extract 0 4 != bundleMagic then .error "bad bundle magic" else
  match readNum b 4 with
  | .error e => .error e
  | .ok (v, p1) =>
    if v != 1 then .error s!"unsupported bundle version {v}" else
    match readNum b p1 with
    | .error e => .error e
    | .ok (n, p2) =>
      match readEntries (b.size + 1) b p2 n #[] with
      | .error e => .error e
      | .ok (es, p3) => if p3 != b.size then .error "trailing bytes" else .ok es

def encodeBundle (es : Array Entry) : ByteArray :=
  let o := putNum es.size (putNum 1 bundleMagic)
  es.foldl (fun o e => putBytes e.blob (putBytes e.path.toUTF8 o)) o

end RustSyntax
