import Noema.Layer1.Nsyn
/-!
# Bundles of exported files (layer 1, WG-6475)

`NSYB` v1: `"NSYB" version(=1) count (path blob)*`, every `path` a length-prefixed UTF-8 string and every `blob`
a length-prefixed NSYN blob (`Noema.Layer1.decode`).  Entries are sorted by path bytes.  `nsyn-export bundle`
writes it; a file whose tree has parse errors is left out of the bundle and named in the refusal list instead.
-/
namespace Noema.Layer1

def bundleMagic : ByteArray := ⟨#[0x4E, 0x53, 0x59, 0x42]⟩

structure Entry where
  path : String
  blob : ByteArray

def readEntries : Nat → ByteArray → Nat → Nat → Array Entry → Except String (Array Entry × Nat)
  | 0, _, pos, 0, acc => .ok (acc, pos)
  | 0, _, _, _, _ => .error "entry count too large"
  | fuel + 1, b, pos, left, acc =>
    if left == 0 then .ok (acc, pos)
    else
      match readString b pos with
      | .error e => .error e
      | .ok (path, p1) =>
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

/-- Where each entry's blob lies in the bundle bytes: path ↦ (offset, length), without copying any blob, so a reader
can take one entry at a time (`entryBlob`) instead of holding a second copy of every tree. -/
def indexEntries : Nat → ByteArray → Nat → Nat → Array (String × Nat × Nat) → Except String (Array (String × Nat × Nat) × Nat)
  | 0, _, pos, 0, acc => .ok (acc, pos)
  | 0, _, _, _, _ => .error "entry count too large"
  | fuel + 1, b, pos, left, acc =>
    if left == 0 then .ok (acc, pos)
    else
      match readString b pos with
      | .error e => .error e
      | .ok (path, p1) =>
        match readNum b p1 with
        | .error e => .error e
        | .ok (n, p2) =>
          if p2 + n ≤ b.size then indexEntries fuel b (p2 + n) (left - 1) (acc.push (path, p2, n))
          else .error "truncated bytes"

/-- The index of a bundle (`indexEntries`), with the same checks as `decodeBundle`. -/
def indexBundle (b : ByteArray) : Except String (Array (String × Nat × Nat)) :=
  if b.extract 0 4 != bundleMagic then .error "bad bundle magic" else
  match readNum b 4 with
  | .error e => .error e
  | .ok (v, p1) =>
    if v != 1 then .error s!"unsupported bundle version {v}" else
    match readNum b p1 with
    | .error e => .error e
    | .ok (n, p2) =>
      match indexEntries (b.size + 1) b p2 n #[] with
      | .error e => .error e
      | .ok (es, p3) => if p3 != b.size then .error "trailing bytes" else .ok es

/-- One entry's blob, cut from the bundle bytes at its indexed place. -/
def entryBlob (b : ByteArray) (at_ : Nat × Nat) : ByteArray := b.extract at_.1 (at_.1 + at_.2)

def encodeBundle (es : Array Entry) : ByteArray :=
  let o := putNum es.size (putNum 1 bundleMagic)
  es.foldl (fun o e => putBytes e.blob (putBytes e.path.toUTF8 o)) o

end Noema.Layer1
