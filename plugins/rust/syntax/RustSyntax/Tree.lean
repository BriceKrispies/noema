/-!
# Lossless Rust syntax trees (WG-6418)

`RSYN` v1 (`plugins/rust/syntax/FORMAT.md`) is the binary tree the exporter writes for one `.rs` file: every
token, comment and run of whitespace, in source order, so that printing the tree gives the file's bytes.

The tree is held flat, in pre-order, as an array of `Item`s.  A `branch` item states how many children follow it
(each child's subtree directly after the previous one); a `token`, `gap` or `missing` item is a leaf.  The
flat form needs no recursion to decode, encode or print, and a pre-order array with child counts is a complete
tree (`Tree.children` walks it).

The module depends on `Init` only.  `decode` is total and accepts exactly the canonical encoding
(shortest LEB128, every byte consumed, the item stream closed), so `encode (decode b) = b` whenever
`decode b` succeeds; `noema-rust-syntax` checks that on real files.
-/
namespace RustSyntax

/-- How an item is stored: a source token with text, a branch with children, a gap (the bytes no token covers,
normally whitespace) or a zero-width token the parser inserted to recover (`MISSING`). -/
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

/-- One node.  `kind` is the grammar's node-kind code (0 for a gap), `count` the number of children of a
branch, `text` the bytes of a token or gap (empty otherwise). -/
structure Item where
  kind : Nat
  form : Form
  count : Nat
  text : ByteArray

/-- A decoded file: the grammar's ABI version and node-kind count, the source length, and the pre-order items. -/
structure Tree where
  abi : Nat
  kindCount : Nat
  sourceLen : Nat
  items : Array Item

def magic : ByteArray := ⟨#[0x52, 0x53, 0x59, 0x4E]⟩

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

/-- Decode one file's blob. -/
def decode (b : ByteArray) : Except String Tree :=
  if b.extract 0 4 != magic then .error "bad magic" else
  match readNum b 4 with
  | .error e => .error e
  | .ok (v, p1) =>
    if v != version then .error s!"unsupported version {v}" else
    match readNum b p1 with
    | .error e => .error e
    | .ok (abi, p2) =>
      match readNum b p2 with
      | .error e => .error e
      | .ok (kc, p3) =>
        match readNum b p3 with
        | .error e => .error e
        | .ok (len, p4) =>
          match readItems (b.size + 1) b p4 1 #[] with
          | .error e => .error e
          | .ok (items, p5) =>
            if p5 != b.size then .error "trailing bytes"
            else if (items[0]?.map (·.form)) != some .branch then .error "root is not a branch"
            else .ok ⟨abi, kc, len, items⟩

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
  let o := putNum t.sourceLen (putNum t.kindCount (putNum t.abi (putNum version magic)))
  t.items.foldl putItem o

/-! ## Printing -/

/-- The file's bytes: the text of every token and gap in source order. -/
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

def Counts.add (a b : Counts) : Counts :=
  ⟨a.nodes + b.nodes, a.tokens + b.tokens, a.branches + b.branches, a.gaps + b.gaps, a.missing + b.missing⟩

def Tree.counts (t : Tree) : Counts :=
  t.items.foldl (fun c it =>
    let c := { c with nodes := c.nodes + 1 }
    match it.form with
    | .token => { c with tokens := c.tokens + 1 }
    | .branch => { c with branches := c.branches + 1 }
    | .gap => { c with gaps := c.gaps + 1 }
    | .missing => { c with missing := c.missing + 1 }) {}

/-- The index just past the subtree that starts at `i` (a pre-order walk: a branch's children follow it). -/
def subtreeEndF : Nat → Array Item → Nat → Nat → Nat
  | 0, _, i, _ => i
  | fuel + 1, items, i, pending =>
    if pending == 0 then i
    else
      match items[i]? with
      | none => i
      | some it => subtreeEndF fuel items (i + 1) (pending - 1 + it.count)

def Tree.subtreeEnd (t : Tree) (i : Nat) : Nat := subtreeEndF (t.items.size + 1) t.items i 1

/-- Indices of the children of the branch at `i`. -/
def childrenF : Nat → Array Item → Nat → Nat → Array Nat → Array Nat
  | 0, _, _, _, acc => acc
  | fuel + 1, items, i, left, acc =>
    if left == 0 then acc
    else childrenF fuel items (subtreeEndF (items.size + 1) items i 1) (left - 1) (acc.push i)

def Tree.children (t : Tree) (i : Nat) : Array Nat :=
  match t.items[i]? with
  | some it => childrenF (it.count + 1) t.items (i + 1) it.count #[]
  | none => #[]

end RustSyntax
