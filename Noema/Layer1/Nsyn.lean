/-!
# NSYN: the lossless syntax tree of one region (layer 1, WG-6475)

`NSYN` v1 (`plugins/syntax/FORMAT.md`) is the one binary encoding of a syntax tree for every grammar.  A blob names
its grammar and the pinned grammar version, then holds the tree's items in pre-order: every token, comment and run
of whitespace in source order, so that printing the tree gives the region's bytes.

The tree is held flat: an array of `Item`s in pre-order.  A `branch` item states how many children follow it (each
child's subtree directly after the previous one); a `token`, `gap` or `missing` item is a leaf.  The flat form needs
no recursion to decode, encode or print.

`decode` is total and accepts exactly the canonical encoding (shortest LEB128 numbers, every byte consumed, the item
stream closed), so `encode t = b` whenever `decode b = .ok t` (checked on real files by the tools of
`plugins/syntax`).  Everything here is pure; the module depends on `Init` only.
-/
namespace Noema.Layer1

/-- How an item is stored: a source token with text, a branch with children, a gap (the bytes no child covers:
whitespace, the text of a line comment) or a zero-width token the parser inserted to recover (`MISSING`). -/
inductive Form where
  | token | branch | gap | missing
  deriving BEq, Repr, Inhabited

def Form.code : Form → Nat
  | .token => 0
  | .branch => 1
  | .gap => 2
  | .missing => 3

def Form.ofCode : Nat → Form
  | 0 => .token
  | 1 => .branch
  | 2 => .gap
  | _ => .missing

/-- One node.  `kind` is the grammar's node-kind code (0 for a gap), `count` the number of children of a branch,
`text` the bytes of a token or gap (empty otherwise). -/
structure Item where
  kind : Nat
  form : Form
  count : Nat
  text : ByteArray

/-- A decoded blob: the grammar tag and its pin, the grammar's ABI version and node-kind count, the absolute byte
offset where the region starts in its host file (`base`, 0 for a whole file), the region's length, and the items. -/
structure Tree where
  grammar : String
  pin : String
  abi : Nat
  kindCount : Nat
  base : Nat
  length : Nat
  items : Array Item

def magic : ByteArray := ⟨#[0x4E, 0x53, 0x59, 0x4E]⟩

def version : Nat := 1

/-! ## Reading -/

/-- Unsigned LEB128, shortest form, at most ten bytes.  `(value, next position)`. -/
def readNumF : Nat → ByteArray → Nat → Nat → Nat → Except String (Nat × Nat)
  | 0, _, _, _, _ => .error "number too long"
  | fuel + 1, b, pos, acc, shift =>
    match b[pos]? with
    | none => .error "truncated number"
    | some byte =>
      let v := byte.toNat
      let acc' := acc + (v % 128) * 2 ^ shift
      if v < 128 then
        if v == 0 && shift > 0 then .error "non-canonical number" else .ok (acc', pos + 1)
      else readNumF fuel b (pos + 1) acc' (shift + 7)

def readNum (b : ByteArray) (pos : Nat) : Except String (Nat × Nat) := readNumF 10 b pos 0 0

def readBytes (b : ByteArray) (pos : Nat) : Except String (ByteArray × Nat) :=
  match readNum b pos with
  | .error e => .error e
  | .ok (n, p) =>
    if p + n ≤ b.size then .ok (b.extract p (p + n), p + n) else .error "truncated bytes"

def readString (b : ByteArray) (pos : Nat) : Except String (String × Nat) :=
  match readBytes b pos with
  | .error e => .error e
  | .ok (t, p) =>
    match String.fromUTF8? t with
    | some s => .ok (s, p)
    | none => .error "text is not UTF-8"

/-- Items until every promised child has been read.  Each item takes at least one byte, so `fuel = size + 1`
suffices. -/
def readItems : Nat → ByteArray → Nat → Nat → Array Item → Except String (Array Item × Nat)
  | 0, _, _, _, _ => .error "item stream too long"
  | fuel + 1, b, pos, pending, acc =>
    if pending == 0 then .ok (acc, pos)
    else
      match readNum b pos with
      | .error e => .error e
      | .ok (h, p) =>
        let kind := h / 4
        let form := Form.ofCode (h % 4)
        match form with
        | .token | .gap =>
          if form == .gap && kind != 0 then .error "gap with a kind" else
          match readBytes b p with
          | .error e => .error e
          | .ok (t, p') => readItems fuel b p' (pending - 1) (acc.push ⟨kind, form, 0, t⟩)
        | .missing => readItems fuel b p (pending - 1) (acc.push ⟨kind, form, 0, ByteArray.empty⟩)
        | .branch =>
          match readNum b p with
          | .error e => .error e
          | .ok (c, p') => readItems fuel b p' (pending - 1 + c) (acc.push ⟨kind, form, c, ByteArray.empty⟩)

/-- Decode one blob. -/
def decode (b : ByteArray) : Except String Tree :=
  if b.extract 0 4 != magic then .error "bad magic" else
  match readNum b 4 with
  | .error e => .error e
  | .ok (v, p1) =>
    if v != version then .error s!"unsupported version {v}" else
    match readString b p1 with
    | .error e => .error e
    | .ok (grammar, p2) =>
    match readString b p2 with
    | .error e => .error e
    | .ok (pin, p3) =>
    match readNum b p3 with
    | .error e => .error e
    | .ok (abi, p4) =>
    match readNum b p4 with
    | .error e => .error e
    | .ok (kc, p5) =>
    match readNum b p5 with
    | .error e => .error e
    | .ok (base, p6) =>
    match readNum b p6 with
    | .error e => .error e
    | .ok (len, p7) =>
      match readItems (b.size + 1) b p7 1 #[] with
      | .error e => .error e
      | .ok (items, p8) =>
        if p8 != b.size then .error "trailing bytes"
        else if (items[0]?.map (·.form)) != some .branch then .error "root is not a branch"
        else .ok ⟨grammar, pin, abi, kc, base, len, items⟩

/-! ## Writing -/

def putNumF : Nat → Nat → ByteArray → ByteArray
  | 0, _, o => o
  | fuel + 1, n, o =>
    if n < 128 then o.push n.toUInt8
    else putNumF fuel (n / 128) (o.push (n % 128 + 128).toUInt8)

def putNum (n : Nat) (o : ByteArray) : ByteArray := putNumF 10 n o

def putBytes (t : ByteArray) (o : ByteArray) : ByteArray := (putNum t.size o).append t

def putItem (o : ByteArray) (it : Item) : ByteArray :=
  let o := putNum (it.kind * 4 + it.form.code) o
  match it.form with
  | .token | .gap => putBytes it.text o
  | .missing => o
  | .branch => putNum it.count o

/-- The canonical encoding of a tree. -/
def encode (t : Tree) : ByteArray :=
  let o := putNum version magic
  let o := putBytes t.grammar.toUTF8 o
  let o := putBytes t.pin.toUTF8 o
  let o := putNum t.length (putNum t.base (putNum t.kindCount (putNum t.abi o)))
  t.items.foldl putItem o

/-! ## Printing -/

/-- The region's bytes: the text of every token and gap in source order. -/
def print (t : Tree) : ByteArray :=
  t.items.foldl (fun o it => match it.form with
    | .token | .gap => o.append it.text
    | _ => o) ByteArray.empty

/-! ## Measures -/

structure Counts where
  nodes : Nat := 0
  tokens : Nat := 0
  branches : Nat := 0
  gaps : Nat := 0
  missing : Nat := 0

def Tree.counts (t : Tree) : Counts :=
  t.items.foldl (fun c it =>
    let c := { c with nodes := c.nodes + 1 }
    match it.form with
    | .token => { c with tokens := c.tokens + 1 }
    | .branch => { c with branches := c.branches + 1 }
    | .gap => { c with gaps := c.gaps + 1 }
    | .missing => { c with missing := c.missing + 1 }) {}

end Noema.Layer1
