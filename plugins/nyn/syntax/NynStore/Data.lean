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

Every recursion here is bounded by a `Nat` fuel that shrinks at each call: a file whose parse needs more fuel than
its size allows is refused, never truncated.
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

/-- A JSON token tree.  `leaf kind bytes`: `bytes` is the whitespace before the token, then the token. -/
inductive JN where
  | leaf (kind : Nat) (bytes : ByteArray)
  | branch (kind : Nat) (kids : List JN)
  deriving Inhabited

/-! ## Bytes and runs (fuel bounds every loop) -/

/-- The byte at `i`, 0 past the end. -/
def bAt (b : ByteArray) (i : Nat) : UInt8 := b[i]?.getD 0

def jWs (c : UInt8) : Bool := c == 32 || c == 9 || c == 10 || c == 13
def isDigitB (c : UInt8) : Bool := c ≥ 48 && c ≤ 57

/-- The end of the run of bytes from `i` that satisfy `p`. -/
def runF (p : UInt8 → Bool) : Nat → ByteArray → Nat → Nat
  | 0, _, i => i
  | f + 1, b, i => if i < b.size && p (bAt b i) then runF p f b (i + 1) else i

def jSkip (b : ByteArray) (i : Nat) : Nat := runF jWs (b.size - i) b i
def digitsEnd (b : ByteArray) (j : Nat) : Nat := runF isDigitB (b.size - j) b j

/-- End of a JSON number starting at `s`, or `none`. -/
def numberEnd? (b : ByteArray) (s : Nat) : Option Nat := do
  let i := if s < b.size && bAt b s == 45 then s + 1 else s
  let d := digitsEnd b i
  guard (d > i)
  let f ← if d < b.size && bAt b d == 46 then
      let d2 := digitsEnd b (d + 1)
      guard (d2 > d + 1)
      pure d2
    else pure d
  let e ← if f < b.size && (bAt b f == 101 || bAt b f == 69) then
      let k := if f + 1 < b.size && (bAt b (f + 1) == 43 || bAt b (f + 1) == 45) then f + 2 else f + 1
      let d3 := digitsEnd b k
      guard (d3 > k)
      pure d3
    else pure f
  pure e

/-- End of the string literal whose opening quote is at `s`, or `none` when it is not closed. -/
def strEndF : Nat → ByteArray → Nat → Option Nat
  | 0, _, _ => none
  | f + 1, b, i =>
    if i ≥ b.size then none
    else if bAt b i == 34 then some (i + 1)
    else if bAt b i == 92 then strEndF f b (i + 2)
    else strEndF f b (i + 1)

def stringEnd? (b : ByteArray) (s : Nat) : Option Nat := strEndF (b.size + 1) b (s + 1)

def matchesAt (b : ByteArray) (s : Nat) (w : String) : Bool :=
  let u := w.toUTF8.toList
  s + u.length ≤ b.size && (((List.range u.length).zip u).all fun (k, c) => bAt b (s + k) == c)

def optErr (o : Option α) (msg : String) : Except String α :=
  match o with
  | some a => .ok a
  | none => .error msg

/-! ## JSON parse (fuel: four units per byte, enough for any file the parser accepts) -/

mutual
/-- A value whose leading whitespace starts at byte `i`; returns its tree and the byte after it. -/
def valueAtF : Nat → ByteArray → Nat → Except String (JN × Nat)
  | 0, _, _ => .error "JSON file too deep or too long for the parser"
  | f + 1, b, i =>
    let s := jSkip b i
    if s ≥ b.size then .error "unexpected end of file"
    else
      let c := bAt b s
      if c == 123 then objectF f b i
      else if c == 91 then arrayF f b i
      else if c == 34 then do
        let e ← optErr (stringEnd? b s) s!"unterminated string at byte {s}"
        pure (.leaf 1 (b.extract i e), e)
      else if c == 45 || isDigitB c then do
        let e ← optErr (numberEnd? b s) s!"malformed number at byte {s}"
        pure (.leaf 2 (b.extract i e), e)
      else if matchesAt b s "true" then .ok (.leaf 3 (b.extract i (s + 4)), s + 4)
      else if matchesAt b s "false" then .ok (.leaf 3 (b.extract i (s + 5)), s + 5)
      else if matchesAt b s "null" then .ok (.leaf 3 (b.extract i (s + 4)), s + 4)
      else .error s!"unexpected byte {c} at {s}"

/-- The members of an object, from byte `j` (just after `{` or a `,`): key, colon, value, then `,` or `}`. -/
def memberF : Nat → ByteArray → Nat → Array JN → Except String (Array JN × Nat)
  | 0, _, _, _ => .error "JSON file too deep or too long for the parser"
  | f + 1, b, j, acc => do
    let t := jSkip b j
    if t ≥ b.size || bAt b t != 34 then throw s!"expected a key string at byte {t}"
    let ke ← optErr (stringEnd? b t) s!"unterminated key at byte {t}"
    let acc := acc.push (.leaf 1 (b.extract j ke))
    let c := jSkip b ke
    if c ≥ b.size || bAt b c != 58 then throw s!"expected a colon at byte {c}"
    let acc := acc.push (.leaf 4 (b.extract ke (c + 1)))
    let (v, e) ← valueAtF f b (c + 1)
    let acc := acc.push v
    let d := jSkip b e
    if d ≥ b.size then throw "unexpected end of object"
    if bAt b d == 125 then return (acc.push (.leaf 4 (b.extract e (d + 1))), d + 1)
    if bAt b d == 44 then return (← memberF f b (d + 1) (acc.push (.leaf 4 (b.extract e (d + 1)))))
    throw s!"expected a comma or a close brace at byte {d}"

def objectF : Nat → ByteArray → Nat → Except String (JN × Nat)
  | 0, _, _ => .error "JSON file too deep or too long for the parser"
  | f + 1, b, i => do
    let s := jSkip b i
    if s ≥ b.size || bAt b s != 123 then throw s!"expected an object at byte {s}"
    let open_ := JN.leaf 4 (b.extract i (s + 1))
    let t := jSkip b (s + 1)
    if t < b.size && bAt b t == 125 then
      return (.branch 5 [open_, .leaf 4 (b.extract (s + 1) (t + 1))], t + 1)
    let (kids, e) ← memberF f b (s + 1) #[]
    return (.branch 5 (open_ :: kids.toList), e)

/-- The elements of an array, from byte `j` (just after `[` or a `,`): value, then `,` or `]`. -/
def elemF : Nat → ByteArray → Nat → Array JN → Except String (Array JN × Nat)
  | 0, _, _, _ => .error "JSON file too deep or too long for the parser"
  | f + 1, b, j, acc => do
    let (v, e) ← valueAtF f b j
    let acc := acc.push v
    let d := jSkip b e
    if d ≥ b.size then throw "unexpected end of array"
    if bAt b d == 93 then return (acc.push (.leaf 4 (b.extract e (d + 1))), d + 1)
    if bAt b d == 44 then return (← elemF f b (d + 1) (acc.push (.leaf 4 (b.extract e (d + 1)))))
    throw s!"expected a comma or a close bracket at byte {d}"

def arrayF : Nat → ByteArray → Nat → Except String (JN × Nat)
  | 0, _, _ => .error "JSON file too deep or too long for the parser"
  | f + 1, b, i => do
    let s := jSkip b i
    if s ≥ b.size || bAt b s != 91 then throw s!"expected an array at byte {s}"
    let open_ := JN.leaf 4 (b.extract i (s + 1))
    let t := jSkip b (s + 1)
    if t < b.size && bAt b t == 93 then
      return (.branch 6 [open_, .leaf 4 (b.extract (s + 1) (t + 1))], t + 1)
    let (kids, e) ← elemF f b (s + 1) #[]
    return (.branch 6 (open_ :: kids.toList), e)
end

/-- A whole file as a tree: its one value, then a gap leaf holding the trailing whitespace.  Errors name the byte. -/
def parseJsonFile (b : ByteArray) : Except String JN := do
  let (v, e) ← valueAtF (4 * b.size + 16) b 0
  if jSkip b e < b.size then throw s!"trailing bytes at {jSkip b e}"
  return .branch 7 [v, .leaf 0 (b.extract e b.size)]

/-! ## Printing (fuel: the depth of the tree, bounded by the size of the value that holds it) -/

def printNodeF : Nat → ByteArray → JN → Option ByteArray
  | 0, _, _ => none
  | _ + 1, acc, .leaf _ b => some (acc ++ b)
  | f + 1, acc, .branch _ ks => ks.foldlM (fun a k => printNodeF f a k) acc

/-- The bytes of a tree, `none` when the fuel does not cover its depth. -/
def printTreeOf (n : JN) (fuel : Nat) : Option ByteArray := printNodeF fuel ByteArray.empty n

/-! ## Values -/

def dListD (xs : List DataVal) : DataVal := xs.foldr (fun x acc => .con tJList 1 [x, acc]) (.con tJList 0 [])

def jnDF : Nat → JN → Option DataVal
  | 0, _ => none
  | _f + 1, .leaf k b => some (.con tJNode 0 [Layer1.natD k, .lit (.bytes b)])
  | f + 1, .branch k ks => (ks.mapM (jnDF f)).map fun ds => .con tJNode 1 [Layer1.natD k, dListD ds]

/-- The value of a whole JSON file tree (`fuel` covers its depth). -/
def jsonD (rel : String) (length : Nat) (root : JN) : Option DataVal :=
  (jnDF (length + 1) root).map fun dv => .con tJson 0 [.lit (.str rel), Layer1.natD length, dv]

def textD (format reason : String) (b : ByteArray) : DataVal :=
  .con tText 0 [.lit (.str format), .lit (.str reason), .lit (.bytes b)]

def binD (format : String) (b : ByteArray) : DataVal :=
  .con tBin 0 [.lit (.str format), .lit (.bytes b)]

def blobD (format : String) (size : Nat) (sha : String) : DataVal :=
  .con tBlob 0 [.lit (.str format), Layer1.natD size, .lit (.str sha)]

mutual
/-- A stored node back to a tree; the fuel covers the value's size. -/
def jnOfF : Nat → DataVal → Option JN
  | 0, _ => none
  | f + 1, d =>
    match d with
    | .con t 0 [kd, .lit (.bytes b)] => if t == tJNode then (Layer1.natOf? kd).map (fun k => JN.leaf k b) else none
    | .con t 1 [kd, kids] =>
      if t == tJNode then
        match Layer1.natOf? kd, jlistOfF f kids with
        | some k, some ks => some (JN.branch k ks)
        | _, _ => none
      else none
    | _ => none

def jlistOfF : Nat → DataVal → Option (List JN)
  | 0, _ => none
  | f + 1, d =>
    match d with
    | .con t 0 [] => if t == tJList then some [] else none
    | .con t 1 [h, tl] =>
      if t == tJList then
        match jnOfF f h, jlistOfF f tl with
        | some a, some bs => some (a :: bs)
        | _, _ => none
      else none
    | _ => none
end

/-- The tree of a stored `data.Json` value. -/
def jsonTreeOf? (d : DataVal) : Option JN :=
  match d with
  | .con t 0 [_, _, root] => if t == tJson then jnOfF (d.size + 1) root else none
  | _ => none

/-! ## Structured queries -/

def wsStrip (b : ByteArray) : ByteArray := b.extract (jSkip b 0) b.size

/-- The text of a string token, quotes removed (the keys and values the valley's files use carry no escapes). -/
def innerOf (b : ByteArray) : String :=
  let t := wsStrip b
  (String.fromUTF8? (t.extract 1 (t.size - 1))).getD ""

/-- The value of key `key` among the kids of an object (the kids after `{`): key, colon, value. -/
def memberOf? (kids : List JN) (key : String) : Option JN :=
  let a := kids.toArray
  (List.range a.size).findSome? fun i =>
    match (a[i]? : Option JN), (a[i + 1]? : Option JN), (a[i + 2]? : Option JN) with
    | some (.leaf 1 kb), some (.leaf 4 cb), some v =>
      if innerOf kb == key && String.fromUTF8? (wsStrip cb) == some ":" then some v else none
    | _, _, _ => none

/-- The node at a path of object keys below a value. -/
def nodeAt? : JN → List String → Option JN
  | n, [] => some n
  | .branch 5 (_ :: kids), k :: ks => (memberOf? kids k).bind fun v => nodeAt? v ks
  | _, _ => none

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

def quoteEndF : Nat → ByteArray → Nat → Nat
  | 0, _, j => j
  | f + 1, b, j => if j < b.size && bAt b j != 34 && bAt b j != 10 then quoteEndF f b (j + 1) else j

/-- The string literals of a source text: the contents between quotes on one line (nyn strings carry no escapes in
the paths they name). -/
def litsF : Nat → ByteArray → Nat → List String → List String
  | 0, _, _, acc => acc
  | f + 1, b, i, acc =>
    if i ≥ b.size then acc
    else if bAt b i == 34 then
      let j := quoteEndF b.size b (i + 1)
      let acc' := if j < b.size && bAt b j == 34 then (String.fromUTF8? (b.extract (i + 1) j)).getD "" :: acc else acc
      litsF f b (j + 1) acc'
    else litsF f b (i + 1) acc

def stringLiterals (b : ByteArray) : List String := (litsF (2 * b.size + 2) b 0 []).reverse

def dataBaseName (p : String) : String := (p.splitOn "/").getLastD p

def dEntries (es : List (String × Nat × Nat)) : DataVal :=
  es.foldr (fun (i, h, c) acc => .con tDEntries 1 [.lit (.str i), Layer1.natD h, Layer1.natD c, acc])
    (.con tDEntries 0 [])

def dLink (reason : String) (es : List (String × Nat × Nat)) : DataVal :=
  .con tDLink 0 [.lit (.str reason), dEntries es]

end NynStore
