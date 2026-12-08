/-!
# The PYX encoding of CPython's AST and code objects (WG-6551)

The bytes the pinned exporter (`plugins/python/exporter/export.py`) writes, read as values and written back.  A bundle
`PYXB` holds one `PYX1` blob per corpus file; a blob holds the file's `ast.Module` tree and the module's code object
with every nested code object.  The decoder accepts only the canonical encoding, so `encodeBundle (decodeBundle b) = b`
is the check that Noema holds exactly what CPython exported (`plugins/python/FORMAT.md`).

Plugin material: depends on `Init` only.  Values are plain data; no `Repr` is derived (the value is nested).
-/
namespace PythonPlugin

/-- A Python constant or AST value, as exported.  Numbers and texts keep their exact bytes (`int` is sign and
big-endian magnitude, `float` and `complex` are CPython's `repr` text). -/
inductive PVal where
  | none
  | bool (b : Bool)
  | ellipsis
  | int (neg : Bool) (mag : ByteArray)
  | float (text : ByteArray)
  | complex (text : ByteArray)
  | str (text : ByteArray)
  | bytes (b : ByteArray)
  | tuple (xs : List PVal)
  | list (xs : List PVal)
  | frozenset (xs : List PVal)
  /-- An AST node: class name, its fields in `_fields` order, then its attributes in `_attributes` order. -/
  | node (cls : ByteArray) (fields : List (ByteArray × PVal)) (attrs : List (ByteArray × PVal))
  /-- A code object: the 17 values of `CODE_ORDER` in the exporter's order. -/
  | code (fields : List PVal)

/-- Tags, as in the exporter (`TAG_*`). -/
def tagNone : UInt8 := 0
def tagFalse : UInt8 := 1
def tagTrue : UInt8 := 2
def tagEllipsis : UInt8 := 3
def tagInt : UInt8 := 4
def tagFloat : UInt8 := 5
def tagComplex : UInt8 := 6
def tagStr : UInt8 := 7
def tagBytes : UInt8 := 8
def tagTuple : UInt8 := 9
def tagList : UInt8 := 10
def tagFrozenset : UInt8 := 11
def tagNode : UInt8 := 12
def tagCode : UInt8 := 13

/-- The exporter's code-object fields, in order: six counts and flags, the bytecode, the constants, the names, the
variable names, the free and cell variable names, the file name, the object name, the first line, and the two line
tables.  Seventeen values. -/
def codeFieldCount : Nat := 17

def magicBlob : ByteArray := ⟨#[0x50, 0x59, 0x58, 0x31]⟩    -- "PYX1"
def magicBundle : ByteArray := ⟨#[0x50, 0x59, 0x58, 0x42]⟩  -- "PYXB"
def formatVersion : Nat := 1

/-! ## Writing -/

/-- Unsigned LEB128 of `n` in shortest form. -/
def lebF : Nat → Nat → ByteArray → ByteArray
  | 0, _, o => o
  | fuel + 1, n, o =>
    if n < 128 then o.push n.toUInt8
    else lebF fuel (n / 128) (o.push (n % 128 + 128).toUInt8)

def putLen (n : Nat) (o : ByteArray) : ByteArray := lebF (n + 1) n o

def putBytes (t : ByteArray) (o : ByteArray) : ByteArray := (putLen t.size o) ++ t

mutual
/-- The exporter's encoding of a value, appended to `o`. -/
def putVal (v : PVal) (o : ByteArray) : ByteArray :=
  match v with
  | .none => o.push tagNone
  | .bool false => o.push tagFalse
  | .bool true => o.push tagTrue
  | .ellipsis => o.push tagEllipsis
  | .int neg mag => putBytes mag ((o.push tagInt).push (if neg then 1 else 0))
  | .float t => putBytes t (o.push tagFloat)
  | .complex t => putBytes t (o.push tagComplex)
  | .str t => putBytes t (o.push tagStr)
  | .bytes b => putBytes b (o.push tagBytes)
  | .tuple xs => putVals xs (putLen xs.length (o.push tagTuple))
  | .list xs => putVals xs (putLen xs.length (o.push tagList))
  | .frozenset xs => putVals xs (putLen xs.length (o.push tagFrozenset))
  | .node cls fs as =>
    let o := putAttrs as (putLen as.length (putFields fs (putLen fs.length (putBytes cls (o.push tagNode)))))
    o
  | .code fs => putVals fs (o.push tagCode)

/-- Values, each in turn (no count). -/
def putVals : List PVal → ByteArray → ByteArray
  | [], o => o
  | x :: xs, o => putVals xs (putVal x o)

/-- Named fields: name, then value. -/
def putFields : List (ByteArray × PVal) → ByteArray → ByteArray
  | [], o => o
  | (n, x) :: rest, o => putFields rest (putVal x (putBytes n o))

/-- Attributes have the same layout as fields. -/
def putAttrs : List (ByteArray × PVal) → ByteArray → ByteArray
  | [], o => o
  | (n, x) :: rest, o => putAttrs rest (putVal x (putBytes n o))
end

/-! ## Reading -/

/-- Unsigned LEB128 at `pos`, shortest form only.  `(value, next position)`. -/
def getLenF : Nat → ByteArray → Nat → Nat → Nat → Except String (Nat × Nat)
  | 0, _, _, _, _ => .error "number too long"
  | fuel + 1, b, pos, acc, shift =>
    match b[pos]? with
    | none => .error "truncated number"
    | some byte =>
      let v := byte.toNat
      let acc' := acc + (v % 128) * 2 ^ shift
      if v < 128 then
        if v == 0 && shift > 0 then .error "non-canonical number" else .ok (acc', pos + 1)
      else getLenF fuel b (pos + 1) acc' (shift + 7)

def getLen (b : ByteArray) (pos : Nat) : Except String (Nat × Nat) := getLenF (b.size + 1) b pos 0 0

def getBytes (b : ByteArray) (pos : Nat) : Except String (ByteArray × Nat) :=
  match getLen b pos with
  | .error e => .error e
  | .ok (n, p) =>
    if p + n ≤ b.size then .ok (b.extract p (p + n), p + n) else .error "truncated bytes"

def getTag (b : ByteArray) (pos : Nat) : Except String (UInt8 × Nat) :=
  match b[pos]? with
  | none => .error "truncated value"
  | some t => .ok (t, pos + 1)

mutual
/-- One value at `pos`.  `fuel` bounds the nesting (every value takes at least one byte). -/
def getVal : Nat → ByteArray → Nat → Except String (PVal × Nat)
  | 0, _, _ => .error "value nesting exceeds the input"
  | fuel + 1, b, pos => do
    let (t, p) ← getTag b pos
    if t == tagNone then pure (.none, p)
    else if t == tagFalse then pure (.bool false, p)
    else if t == tagTrue then pure (.bool true, p)
    else if t == tagEllipsis then pure (.ellipsis, p)
    else if t == tagInt then do
      let (sign, q) ← getTag b p
      if sign > 1 then throw "bad sign byte"
      let (mag, r) ← getBytes b q
      pure (.int (sign == 1) mag, r)
    else if t == tagFloat then do
      let (x, r) ← getBytes b p
      pure (.float x, r)
    else if t == tagComplex then do
      let (x, r) ← getBytes b p
      pure (.complex x, r)
    else if t == tagStr then do
      let (x, r) ← getBytes b p
      pure (.str x, r)
    else if t == tagBytes then do
      let (x, r) ← getBytes b p
      pure (.bytes x, r)
    else if t == tagTuple then do
      let (xs, r) ← getVals fuel b p
      pure (.tuple xs, r)
    else if t == tagList then do
      let (xs, r) ← getVals fuel b p
      pure (.list xs, r)
    else if t == tagFrozenset then do
      let (xs, r) ← getVals fuel b p
      pure (.frozenset xs, r)
    else if t == tagNode then do
      let (cls, q) ← getBytes b p
      let (nf, q) ← getLen b q
      let (fs, q) ← getFields fuel nf b q
      let (na, q) ← getLen b q
      let (as, q) ← getFields fuel na b q
      pure (.node cls fs as, q)
    else if t == tagCode then do
      let (xs, r) ← getValsN fuel codeFieldCount b p
      pure (.code xs, r)
    else .error s!"unknown tag {t}"

/-- A count of values (the count is written before them). -/
def getVals : Nat → ByteArray → Nat → Except String (List PVal × Nat)
  | 0, _, _ => .error "value nesting exceeds the input"
  | fuel + 1, b, pos => do
    let (n, p) ← getLen b pos
    getValsN fuel n b p

/-- Exactly `n` values. -/
def getValsN : Nat → Nat → ByteArray → Nat → Except String (List PVal × Nat)
  | 0, _, _, _ => .error "value nesting exceeds the input"
  | _, 0, _, pos => pure ([], pos)
  | fuel + 1, n + 1, b, pos => do
    let (x, p) ← getVal fuel b pos
    let (xs, q) ← getValsN fuel n b p
    pure (x :: xs, q)

/-- `n` named values. -/
def getFields : Nat → Nat → ByteArray → Nat → Except String (List (ByteArray × PVal) × Nat)
  | 0, _, _, _ => .error "value nesting exceeds the input"
  | _, 0, _, pos => pure ([], pos)
  | fuel + 1, n + 1, b, pos => do
    let (name, p) ← getBytes b pos
    let (x, q) ← getVal fuel b p
    let (rest, r) ← getFields fuel n b q
    pure ((name, x) :: rest, r)
end

/-! ## Blobs and bundles -/

/-- One file's export: the exporter's version and Python version, the file's path (relative, forward slashes), its
source length, the AST module tree and the module's code object. -/
structure Blob where
  version : Nat
  pyVersion : ByteArray
  path : ByteArray
  sourceLen : Nat
  tree : PVal
  code : PVal

structure Entry where
  path : ByteArray
  blob : ByteArray

structure Bundle where
  version : Nat
  entries : List Entry

def putBlob (x : Blob) : ByteArray :=
  let o := magicBlob
  let o := putLen x.version o
  let o := putBytes x.pyVersion o
  let o := putBytes x.path o
  let o := putLen x.sourceLen o
  putVal x.code (putVal x.tree o)

def decodeBlob (b : ByteArray) : Except String Blob := do
  if b.extract 0 4 != magicBlob then throw "not a PYX1 blob"
  let (version, p) ← getLen b 4
  if version != formatVersion then throw s!"unsupported blob version {version}"
  let (pyVersion, p) ← getBytes b p
  let (path, p) ← getBytes b p
  let (sourceLen, p) ← getLen b p
  let (tree, p) ← getVal (b.size + 1) b p
  let (code, p) ← getVal (b.size + 1) b p
  if p != b.size then throw "trailing bytes after the blob"
  pure { version, pyVersion, path, sourceLen, tree, code }

def putBundle (x : Bundle) : ByteArray :=
  let o := magicBundle
  let o := putLen x.version o
  let o := putLen x.entries.length o
  x.entries.foldl (fun o e => putBytes e.blob (putBytes e.path o)) o

def decodeBundle (b : ByteArray) : Except String Bundle := do
  if b.extract 0 4 != magicBundle then throw "not a PYXB bundle"
  let (version, p) ← getLen b 4
  if version != formatVersion then throw s!"unsupported bundle version {version}"
  let (n, p) ← getLen b p
  let rec go : Nat → Nat → Array Entry → Except String (Array Entry × Nat)
    | 0, q, acc => pure (acc, q)
    | k + 1, q, acc => do
      let (path, q) ← getBytes b q
      let (blob, q) ← getBytes b q
      go k q (acc.push { path, blob })
  let (es, p) ← go n p #[]
  if p != b.size then throw "trailing bytes after the bundle"
  pure { version, entries := es.toList }

end PythonPlugin
