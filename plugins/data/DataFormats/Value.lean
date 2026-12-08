/-!
# Config values and their canonical dump (WG-6552)

A config file's meaning is its value tree. The tree is the same for every format: null, boolean, number, string, array
and object (ordered pairs). Numbers are carried as their source text, so the tree says what the file wrote, not a
machine conversion of it; the reference parsers are run with the same convention.

The canonical dump is one line per node in document order: `PATH|KIND`, with the payload after the kind. A path is the
segments from the root, each `/` then `k` + lowercase hex of the key's UTF-8 bytes (object member) or `i` + index
(array element); the root path is empty. Kinds: `n` null, `t`/`f` true/false, `d` + hex of a number's text, `s` + hex
of a string, `a` array, `o` object. Hex is lowercase, two digits per byte. Reference dumps use the same format, so a
file's dump is compared byte for byte.
-/
namespace DataFormats

/-- A mapping key: a string, or a scalar key as YAML 1.1 resolves it (`on` is the boolean true, `1` a number). -/
inductive Key where
  | str (s : String)
  | bool (b : Bool)
  | null
  | num (text : String)
  deriving BEq

inductive Value where
  | null
  | bool (b : Bool)
  | num (text : String)
  | str (s : String)
  | arr (items : List Value)
  | obj (pairs : List (Key × Value))

/-- Two lowercase hex digits for one byte. -/
def hexByte (b : UInt8) : String :=
  let digits := Nat.toDigits 16 b.toNat
  match digits with
  | [d] => "0" ++ String.ofList [d]
  | ds => String.ofList ds

/-- Lowercase hex of the UTF-8 bytes of a string. -/
def hexOf (s : String) : String :=
  String.join (s.toUTF8.toList.map hexByte)

/-- The path segment of a mapping key: `k` and the hex of a string key; `kt`, `kf`, `kn` for the boolean and null keys;
`kd` and the hex of the text for a number key. -/
def keySeg : Key → String
  | .str s => "k" ++ hexOf s
  | .bool true => "kt"
  | .bool false => "kf"
  | .null => "kn"
  | .num t => "kd" ++ hexOf t

/-- The canonical dump of a value. `fuel` bounds the nesting depth, so the recursion is structural on it. -/
def dumpAt : Nat → String → Value → List String
  | 0, _, _ => ["REFUSED depth"]
  | n + 1, path, v =>
    match v with
    | .null => [path ++ "|n"]
    | .bool true => [path ++ "|t"]
    | .bool false => [path ++ "|f"]
    | .num text => [path ++ "|d" ++ hexOf text]
    | .str s => [path ++ "|s" ++ hexOf s]
    | .arr items =>
      (path ++ "|a") :: (items.zipIdx.flatMap fun (x, i) => dumpAt n (path ++ "/i" ++ toString i) x)
    | .obj pairs =>
      (path ++ "|o") :: (pairs.flatMap fun (k, x) => dumpAt n (path ++ "/" ++ keySeg k) x)

/-- The canonical dump of a whole value, as lines. -/
def dump (v : Value) : List String := dumpAt 4096 "" v

end DataFormats
