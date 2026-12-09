import Noema.Layer1.Model
/-!
# Data inputs as layer-1 objects (WG-6645)

The files the valley's programs read at run time (scenes, cameras, art looks, floor tables, the bake chain's products
and its textures) are held beside the nyn sources, one object per file, by the file's class (`DATA-INPUTS.tsv`):

```
data.Json  = Json rel length root        -- a JSON file: its token tree; every leaf holds the whitespace before it
data.Text  = Text format reason bytes    -- a text file with no parser yet: exact bytes, format named, reason given
data.Bin   = Bin format bytes            -- a binary file: exact bytes, format named
data.Blob  = Blob format size sha256     -- a file over the store limit: its size and hash, its bytes stay on disk
data.Link  = Link reason entries         -- the nyn items that read the file: (item id, rule, literal count)
```

A JSON tree is `JN`: `leaf kind bytes` (kind 0 gap, 1 string, 2 number, 3 literal, 4 punctuation) or
`branch kind kids` (5 object, 6 array, 7 file: the value and the trailing gap).  Printing is the concatenation of the
leaves, so a tree that parses prints back to the file's bytes (checked when the file is stored).
-/
namespace NynStore
open Noema

def tJson : TypeId := "data.Json"
def tJNode : TypeId := "data.JNode"
def tJList : TypeId := "data.JList"
def tText : TypeId := "data.Text"
def tBin : TypeId := "data.Bin"
def tBlob : TypeId := "data.Blob"
def tDLink : TypeId := "data.Link"
def tDEntries : TypeId := "data.LinkEntries"

def jnodeTy : Ty := .adt tJNode []
def jlistTy : Ty := .adt tJList []
def dentriesTy : Ty := .adt tDEntries []

def dataTypeObjects : List (ObjId × SemObject) :=
  [(tJNode, .type ⟨0, [⟨"Leaf", [.int, .bytes]⟩, ⟨"Branch", [.int, jlistTy]⟩]⟩),
   (tJList, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [jnodeTy, jlistTy]⟩]⟩),
   (tJson, .type ⟨0, [⟨"Json", [.str, .int, jnodeTy]⟩]⟩),
   (tText, .type ⟨0, [⟨"Text", [.str, .str, .bytes]⟩]⟩),
   (tBin, .type ⟨0, [⟨"Bin", [.str, .bytes]⟩]⟩),
   (tBlob, .type ⟨0, [⟨"Blob", [.str, .int, .str]⟩]⟩),
   (tDLink, .type ⟨0, [⟨"Link", [.str, dentriesTy]⟩]⟩),
   (tDEntries, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, .int, .int, dentriesTy]⟩]⟩)]

/-! ## Object ids: `<kind>:<root>:<rel>`; the root is a census name (`rho`, `nemora`, `target`, `inputs`, `plugin`) -/

def dataJsonId (root rel : String) : ObjId := "data.json:" ++ root ++ ":" ++ rel
def dataTextId (root rel : String) : ObjId := "data.text:" ++ root ++ ":" ++ rel
def dataBinId (root rel : String) : ObjId := "data.bin:" ++ root ++ ":" ++ rel
def dataBlobId (root rel : String) : ObjId := "data.blob:" ++ root ++ ":" ++ rel
def dataLinkId (root rel : String) : ObjId := "data.link:" ++ root ++ ":" ++ rel

/-! ## JSON as a token tree -/

/-- A JSON token tree.  `leaf kind bytes`: `bytes` is the whitespace before the token, then the token. -/
inductive JN where
  | leaf (kind : Nat) (bytes : ByteArray)
  | branch (kind : Nat) (kids : List JN)
  deriving Inhabited

def jWs (x : UInt8) : Bool := x == 32 || x == 9 || x == 10 || x == 13

def jSkip (b : ByteArray) (i : Nat) : Nat := Id.run do
  let mut j := i
  while j < b.size && jWs (b.get! j) do
    j := j + 1
  return j

def digitAt (b : ByteArray) (j : Nat) : Bool := j < b.size && b.get! j ≥ 48 && b.get! j ≤ 57

def digitsEnd (b : ByteArray) (j : Nat) : Nat := Id.run do
  let mut k := j
  while digitAt b k do
    k := k + 1
  return k

/-- End of a JSON number starting at `s`, or `none`. -/
def numberEnd? (b : ByteArray) (s : Nat) : Option Nat := Id.run do
  let mut i := s
  if i < b.size && b.get! i == 45 then i := i + 1
  let d := digitsEnd b i
  if d == i then return none
  i := d
  if i < b.size && b.get! i == 46 then
    let d2 := digitsEnd b (i + 1)
    if d2 == i + 1 then return none
    i := d2
  if i < b.size && (b.get! i == 101 || b.get! i == 69) then
    let mut k := i + 1
    if k < b.size && (b.get! k == 43 || b.get! k == 45) then k := k + 1
    let d3 := digitsEnd b k
    if d3 == k then return none
    i := d3
  return some i

/-- End of the string literal whose opening quote is at `s`, or `none` when it is not closed. -/
def stringEnd? (b : ByteArray) (s : Nat) : Option Nat := Id.run do
  let mut i := s + 1
  while i < b.size do
    let c := b.get! i
    if c == 34 then return some (i + 1)
    if c == 92 then i := i + 2 else i := i + 1
  return none

def matchesAt (b : ByteArray) (s : Nat) (w : String) : Bool := Id.run do
  let u := w.toUTF8
  if s + u.size > b.size then return false
  for k in [0:u.size] do
    if b.get! (s + k) != u.get! k then return false
  return true

def optErr (o : Option α) (msg : String) : Except String α :=
  match o with
  | some a => .ok a
  | none => .error msg

mutual
/-- A value whose leading whitespace starts at byte `i`; returns its tree and the byte after it. -/
partial def valueAt (b : ByteArray) (i : Nat) : Except String (JN × Nat) := do
  let s := jSkip b i
  if s ≥ b.size then throw "unexpected end of file"
  let c := b.get! s
  if c == 123 then
    objectAt b i
  else if c == 91 then
    arrayAt b i
  else if c == 34 then
    let e ← optErr (stringEnd? b s) s!"unterminated string at byte {s}"
    pure (.leaf 1 (b.extract i e), e)
  else if c == 45 || digitAt b s then
    let e ← optErr (numberEnd? b s) s!"malformed number at byte {s}"
    pure (.leaf 2 (b.extract i e), e)
  else if matchesAt b s "true" then pure (.leaf 3 (b.extract i (s + 4)), s + 4)
  else if matchesAt b s "false" then pure (.leaf 3 (b.extract i (s + 5)), s + 5)
  else if matchesAt b s "null" then pure (.leaf 3 (b.extract i (s + 4)), s + 4)
  else throw s!"unexpected byte {c} at {s}"

/-- The members of an object, from byte `j` (just after `{` or a `,`): key, colon, value, then `,` or `}`. -/
partial def memberLoop (b : ByteArray) (j : Nat) (acc : Array JN) : Except String (Array JN × Nat) := do
  let t := jSkip b j
  if t ≥ b.size || b.get! t != 34 then throw s!"expected a key string at byte {t}"
  let ke ← optErr (stringEnd? b t) s!"unterminated key at byte {t}"
  let acc := acc.push (.leaf 1 (b.extract j ke))
  let c := jSkip b ke
  if c ≥ b.size || b.get! c != 58 then throw s!"expected a colon at byte {c}"
  let acc := acc.push (.leaf 4 (b.extract ke (c + 1)))
  let (v, e) ← valueAt b (c + 1)
  let acc := acc.push v
  let d := jSkip b e
  if d ≥ b.size then throw "unexpected end of object"
  if b.get! d == 125 then
    return (acc.push (.leaf 4 (b.extract e (d + 1))), d + 1)
  if b.get! d == 44 then
    return (← memberLoop b (d + 1) (acc.push (.leaf 4 (b.extract e (d + 1)))))
  throw s!"expected a comma or a close brace at byte {d}"

partial def objectAt (b : ByteArray) (i : Nat) : Except String (JN × Nat) := do
  let s := jSkip b i
  if s ≥ b.size || b.get! s != 123 then throw s!"expected an object at byte {s}"
  let open_ := JN.leaf 4 (b.extract i (s + 1))
  let t := jSkip b (s + 1)
  if t < b.size && b.get! t == 125 then
    return (.branch 5 [open_, .leaf 4 (b.extract (s + 1) (t + 1))], t + 1)
  let (kids, e) ← memberLoop b (s + 1) #[]
  return (.branch 5 (open_ :: kids.toList), e)

/-- The elements of an array, from byte `j` (just after `[` or a `,`): value, then `,` or `]`. -/
partial def elemLoop (b : ByteArray) (j : Nat) (acc : Array JN) : Except String (Array JN × Nat) := do
  let (v, e) ← valueAt b j
  let acc := acc.push v
  let d := jSkip b e
  if d ≥ b.size then throw "unexpected end of array"
  if b.get! d == 93 then
    return (acc.push (.leaf 4 (b.extract e (d + 1))), d + 1)
  if b.get! d == 44 then
    return (← elemLoop b (d + 1) (acc.push (.leaf 4 (b.extract e (d + 1)))))
  throw s!"expected a comma or a close bracket at byte {d}"

partial def arrayAt (b : ByteArray) (i : Nat) : Except String (JN × Nat) := do
  let s := jSkip b i
  if s ≥ b.size || b.get! s != 91 then throw s!"expected an array at byte {s}"
  let open_ := JN.leaf 4 (b.extract i (s + 1))
  let t := jSkip b (s + 1)
  if t < b.size && b.get! t == 93 then
    return (.branch 6 [open_, .leaf 4 (b.extract (s + 1) (t + 1))], t + 1)
  let (kids, e) ← elemLoop b (s + 1) #[]
  return (.branch 6 (open_ :: kids.toList), e)
end

/-- A whole file as a tree: its one value, then a gap leaf holding the trailing whitespace.  Errors name the byte. -/
def parseJsonFile (b : ByteArray) : Except String JN := do
  let (v, e) ← valueAt b 0
  if jSkip b e < b.size then throw s!"trailing bytes at {jSkip b e}"
  return .branch 7 [v, .leaf 0 (b.extract e b.size)]

partial def printJN (acc : ByteArray) : JN → ByteArray
  | .leaf _ b => acc ++ b
  | .branch _ ks => ks.foldl printJN acc

/-- The bytes of a tree (for a tree from `parseJsonFile`, the bytes of the file). -/
def printTree (n : JN) : ByteArray := printJN ByteArray.empty n

/-! ## Values -/

mutual
partial def jnD : JN → DataVal
  | .leaf k b => .con tJNode 0 [Layer1.natD k, .lit (.bytes b)]
  | .branch k ks => .con tJNode 1 [Layer1.natD k, jlistD ks]

partial def jlistD : List JN → DataVal
  | [] => .con tJList 0 []
  | k :: ks => .con tJList 1 [jnD k, jlistD ks]
end

mutual
partial def jnOf? (d : DataVal) : Option JN :=
  match d with
  | .con t 0 [kd, .lit (.bytes b)] =>
    if t == tJNode then (Layer1.natOf? kd).map (fun k => JN.leaf k b) else none
  | .con t 1 [kd, kids] =>
    if t == tJNode then
      match Layer1.natOf? kd, jlistOf? kids with
      | some k, some ks => some (JN.branch k ks)
      | _, _ => none
    else none
  | _ => none

partial def jlistOf? (d : DataVal) : Option (List JN) :=
  match d with
  | .con t 0 [] => if t == tJList then some [] else none
  | .con t 1 [h, tl] =>
    if t == tJList then
      match jnOf? h, jlistOf? tl with
      | some a, some bs => some (a :: bs)
      | _, _ => none
    else none
  | _ => none
end

/-- The tree of a stored `data.Json` value. -/
def jsonTreeOf? (d : DataVal) : Option JN :=
  match d with
  | .con t 0 [_, _, root] => if t == tJson then jnOf? root else none
  | _ => none

def jsonD (rel : String) (length : Nat) (root : JN) : DataVal :=
  .con tJson 0 [.lit (.str rel), Layer1.natD length, jnD root]

def textD (format reason : String) (b : ByteArray) : DataVal :=
  .con tText 0 [.lit (.str format), .lit (.str reason), .lit (.bytes b)]

def binD (format : String) (b : ByteArray) : DataVal :=
  .con tBin 0 [.lit (.str format), .lit (.bytes b)]

def blobD (format : String) (size : Nat) (sha : String) : DataVal :=
  .con tBlob 0 [.lit (.str format), Layer1.natD size, .lit (.str sha)]

/-! ## Structured queries -/

def wsStrip (b : ByteArray) : ByteArray := b.extract (jSkip b 0) b.size

/-- The text of a string token, quotes removed (the keys and values the valley's files use carry no escapes). -/
def innerOf (b : ByteArray) : String :=
  let t := wsStrip b
  (String.fromUTF8? (t.extract 1 (t.size - 1))).getD ""

/-- The value of key `key` among the kids of an object (the kids after `{`): key, colon, value. -/
partial def memberOf? (kids : List JN) (key : String) : Option JN :=
  match kids with
  | .leaf 1 kb :: .leaf 4 cb :: v :: rest =>
    if innerOf kb == key && String.fromUTF8? (wsStrip cb) == some ":" then some v
    else memberOf? rest key
  | _ :: rest => memberOf? rest key
  | [] => none

/-- The node at a path of object keys below a value. -/
partial def nodeAt? (n : JN) : List String → Option JN
  | [] => some n
  | k :: ks =>
    match n with
    | .branch 5 (_ :: kids) =>
      match memberOf? kids k with
      | some v => nodeAt? v ks
      | none => none
    | _ => none

/-- The value of a file tree at a path of keys (`palette`, `foliage`); the whole value for an empty path. -/
def valueAtPath? (root : JN) (path : List String) : Option JN :=
  match root with
  | .branch 7 (v :: _) => nodeAt? v path
  | _ => none

/-- The JSON type word of a node. -/
def kindWord : JN → String
  | .leaf 1 _ => "string"
  | .leaf 2 _ => "number"
  | .leaf 3 _ => "literal"
  | .branch 5 _ => "object"
  | .branch 6 _ => "array"
  | _ => "other"

/-- The top-level `id` member of a file tree, when it is a string. -/
def topIdOf? (root : JN) : Option String :=
  match valueAtPath? root ["id"] with
  | some (.leaf 1 kb) => some (innerOf kb)
  | _ => none

/-! ## Links -/

/-- The string literals of a source text: the contents between quotes on one line (nyn strings carry no escapes in
the paths they name). -/
def stringLiterals (b : ByteArray) : List String := Id.run do
  let mut res : List String := []
  let mut i := 0
  while i < b.size do
    if b.get! i == 34 then
      let mut j := i + 1
      while j < b.size && b.get! j != 34 && b.get! j != 10 do
        j := j + 1
      if j < b.size && b.get! j == 34 then
        res := (String.fromUTF8? (b.extract (i + 1) j)).getD "" :: res
      i := j + 1
    else
      i := i + 1
  return res

def dataBaseName (p : String) : String := (p.splitOn "/").getLastD p

def dEntries (es : List (String × Nat × Nat)) : DataVal :=
  es.foldr (fun (i, h, c) acc => .con tDEntries 1 [.lit (.str i), Layer1.natD h, Layer1.natD c, acc])
    (.con tDEntries 0 [])

def dLink (reason : String) (es : List (String × Nat × Nat)) : DataVal :=
  .con tDLink 0 [.lit (.str reason), dEntries es]

end NynStore
