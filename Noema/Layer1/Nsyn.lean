/-!
# NSYN: the lossless syntax tree of one region (layer 1, WG-6475)

`NSYN` (`plugins/syntax/FORMAT.md`) is the one binary encoding of a syntax tree for every grammar.  A blob names
its grammar and the pinned grammar version, then holds the tree's items in pre-order: every token, comment and run
of whitespace in source order, so that printing the tree gives the region's bytes.

Version 1 holds four forms (token, branch, gap, missing) with item headers `kind * 4 + form`.  Version 2 (WG-6540)
adds the region form 4, a host node whose bytes another plugin parsed: its body names the child plugin, the host
byte range `[lo, hi)`, a decoding map (`Seg`) and the child's own NSYN blob.  Its headers are `kind * 8 + form`.
A tree with no region is written as version 1, so existing blobs keep their bytes.

The tree is held flat: an array of `Item`s in pre-order.  A `branch` item states how many children follow it (each
child's subtree directly after the previous one); a `token`, `gap`, `missing` or `region` item is a leaf.  The flat
form needs no recursion to decode, encode or print, except printing a region, which prints its child (fuel-bounded).

`decode` is total and accepts exactly the canonical encoding (shortest LEB128 numbers, every byte consumed, the item
stream closed), so `encode t = b` whenever `decode b = .ok t` (checked on real files by the tools of
`plugins/syntax`).  Everything here is pure; the module depends on `Init` only.
-/
namespace Noema.Layer1

/-- How an item is stored: a source token with text, a branch with children, a gap (the bytes no child covers:
whitespace, the text of a line comment), a zero-width token the parser inserted to recover (`MISSING`), or a
region of another plugin's tree (version 2). -/
inductive Form where
  | token | branch | gap | missing | region
  deriving BEq, Repr, Inhabited

def Form.code : Form → Nat
  | .token => 0
  | .branch => 1
  | .gap => 2
  | .missing => 3
  | .region => 4

def Form.ofCode : Nat → Option Form
  | 0 => some .token
  | 1 => some .branch
  | 2 => some .gap
  | 3 => some .missing
  | 4 => some .region
  | _ => none

/-- One node.  `kind` is the grammar's node-kind code (0 for a gap and a region), `count` the number of children of a
branch, `text` the bytes of a token or gap, and the body of a region (see `RegionBody`), empty otherwise. -/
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

/-- One segment of a decoding map: `plain n` is `n` bytes the host and the decoded text share; `esc d host` is a host
span of `host.size` bytes that the decoded text shows as `d` bytes (an entity, an escape, a substitution placeholder,
or a synthetic wrapper with no host bytes). -/
inductive Seg where
  | plain (n : Nat)
  | esc (d : Nat) (host : ByteArray)

/-- The body of a region item: the child's plugin, the host range it replaces, the decoding map and the child's
NSYN blob (whose tree prints the decoded text). -/
structure RegionBody where
  plugin : String
  lo : Nat
  hi : Nat
  map : List Seg
  child : ByteArray

def magic : ByteArray := ⟨#[0x4E, 0x53, 0x59, 0x4E]⟩

/-- The version of a tree: 2 when it holds a region, else 1. -/
def versionOf (t : Tree) : Nat := if t.items.any (fun it => it.form == .region) then 2 else 1

/-- The number of bits of an item header that hold the form. -/
def formBits (version : Nat) : Nat := if version == 2 then 3 else 2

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

/-- The end of a region body that starts at `pos`: plugin, `lo`, `hi`, the map and the child blob. -/
def readRegionEnd (b : ByteArray) (pos : Nat) : Except String Nat :=
  match readBytes b pos with
  | .error e => .error e
  | .ok (_, p1) =>
    match readNum b p1 with
    | .error e => .error e
    | .ok (_, p2) =>
      match readNum b p2 with
      | .error e => .error e
      | .ok (_, p3) =>
        match readBytes b p3 with
        | .error e => .error e
        | .ok (_, p4) =>
          match readBytes b p4 with
          | .error e => .error e
          | .ok (_, p5) => .ok p5

/-- Items until every promised child has been read.  Each item takes at least one byte, so `fuel = size + 1`
suffices.  `shift` is the form width of the version (`formBits`). -/
def readItems : Nat → Nat → ByteArray → Nat → Nat → Array Item → Except String (Array Item × Nat)
  | 0, _, _, _, _, _ => .error "item stream too long"
  | fuel + 1, shift, b, pos, pending, acc =>
    if pending == 0 then .ok (acc, pos)
    else
      match readNum b pos with
      | .error e => .error e
      | .ok (h, p) =>
        let kind := h / 2 ^ shift
        match Form.ofCode (h % 2 ^ shift) with
        | none => .error s!"form {h % 2 ^ shift} is not in this version"
        | some form =>
        match form with
        | .token | .gap =>
          if form == .gap && kind != 0 then .error "gap with a kind" else
          match readBytes b p with
          | .error e => .error e
          | .ok (t, p') => readItems fuel shift b p' (pending - 1) (acc.push ⟨kind, form, 0, t⟩)
        | .missing => readItems fuel shift b p (pending - 1) (acc.push ⟨kind, form, 0, ByteArray.empty⟩)
        | .branch =>
          match readNum b p with
          | .error e => .error e
          | .ok (c, p') => readItems fuel shift b p' (pending - 1 + c) (acc.push ⟨kind, form, c, ByteArray.empty⟩)
        | .region =>
          if kind != 0 then .error "region with a kind" else
          match readRegionEnd b p with
          | .error e => .error e
          | .ok p' => readItems fuel shift b p' (pending - 1) (acc.push ⟨0, form, 0, b.extract p p'⟩)

/-- Decode one blob. -/
def decode (b : ByteArray) : Except String Tree :=
  if b.extract 0 4 != magic then .error "bad magic" else
  match readNum b 4 with
  | .error e => .error e
  | .ok (v, p1) =>
    if v != 1 && v != 2 then .error s!"unsupported version {v}" else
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
      match readItems (b.size + 1) (formBits v) b p7 1 #[] with
      | .error e => .error e
      | .ok (items, p8) =>
        if p8 != b.size then .error "trailing bytes"
        else if (items[0]?.map (·.form)) != some .branch then .error "root is not a branch"
        else .ok ⟨grammar, pin, abi, kc, base, len, items⟩

/-- The decoding map of a region body (`put`: count, then `0 n` or `1 d host` per segment). -/
def decodeMapF : Nat → ByteArray → Nat → Nat → List Seg → Except String (List Seg)
  | 0, _, _, _, _ => .error "decoding map too long"
  | fuel + 1, b, pos, left, acc =>
    if left == 0 then .ok acc.reverse
    else
      match readNum b pos with
      | .error e => .error e
      | .ok (t, p) =>
        match t with
        | 0 =>
          match readNum b p with
          | .error e => .error e
          | .ok (n, p') => decodeMapF fuel b p' (left - 1) (.plain n :: acc)
        | 1 =>
          match readNum b p with
          | .error e => .error e
          | .ok (d, p') =>
            match readBytes b p' with
            | .error e => .error e
            | .ok (host, p'') => decodeMapF fuel b p'' (left - 1) (.esc d host :: acc)
        | _ => .error s!"decoding map segment {t} is unknown"

/-- A decoding map from its encoding; the whole input must be the map. -/
def decodeMap (b : ByteArray) : Except String (List Seg) :=
  match readNum b 0 with
  | .error e => .error e
  | .ok (n, p) =>
    match decodeMapF (b.size + 1) b p n [] with
    | .error e => .error e
    | .ok segs => if segs.length == n then .ok segs else .error "decoding map count"

/-- A region body from the bytes of its item (`readRegionEnd` has checked its shape). -/
def parseRegionBody (t : ByteArray) : Except String RegionBody :=
  match readBytes t 0 with
  | .error e => .error e
  | .ok (pluginB, p1) =>
    match String.fromUTF8? pluginB with
    | none => .error "region plugin is not UTF-8"
    | some plugin =>
      match readNum t p1 with
      | .error e => .error e
      | .ok (lo, p2) =>
        match readNum t p2 with
        | .error e => .error e
        | .ok (hi, p3) =>
          match readBytes t p3 with
          | .error e => .error e
          | .ok (mapB, p4) =>
            match readBytes t p4 with
            | .error e => .error e
            | .ok (child, p5) =>
              if p5 != t.size then .error "trailing bytes after a region body"
              else
                match decodeMap mapB with
                | .error e => .error e
                | .ok map => .ok ⟨plugin, lo, hi, map, child⟩

/-! ## Writing -/

def putNumF : Nat → Nat → ByteArray → ByteArray
  | 0, _, o => o
  | fuel + 1, n, o =>
    if n < 128 then o.push n.toUInt8
    else putNumF fuel (n / 128) (o.push (n % 128 + 128).toUInt8)

def putNum (n : Nat) (o : ByteArray) : ByteArray := putNumF 10 n o

def putBytes (t : ByteArray) (o : ByteArray) : ByteArray := (putNum t.size o).append t

/-- One item of a tree of the given version: its header, then its body (a region's body is kept as its bytes). -/
def putItem (shift : Nat) (o : ByteArray) (it : Item) : ByteArray :=
  let o := putNum (it.kind * 2 ^ shift + it.form.code) o
  match it.form with
  | .token | .gap => putBytes it.text o
  | .missing => o
  | .branch => putNum it.count o
  | .region => o.append it.text

/-- The canonical encoding of a tree. -/
def encode (t : Tree) : ByteArray :=
  let v := versionOf t
  let o := putNum v magic
  let o := putBytes t.grammar.toUTF8 o
  let o := putBytes t.pin.toUTF8 o
  let o := putNum t.length (putNum t.base (putNum t.kindCount (putNum t.abi o)))
  t.items.foldl (putItem (formBits v)) o

/-- The encoding of a decoding map. -/
def encodeMap (segs : List Seg) : ByteArray :=
  segs.foldl (fun o s =>
    match s with
    | .plain n => putNum n (putNum 0 o)
    | .esc d host => putBytes host (putNum d (putNum 1 o)))
    (putNum segs.length ByteArray.empty)

/-- The body of a region item: the child's plugin, the range, the map and the child blob. -/
def regionBodyBytes (plugin : String) (lo hi : Nat) (map : List Seg) (child : ByteArray) : ByteArray :=
  putBytes child (putBytes (encodeMap map) (putNum hi (putNum lo (putBytes plugin.toUTF8 ByteArray.empty))))

/-! ## Printing -/

/-- Apply a decoding map to the decoded text: the host bytes it stands for.  The map must cover the text exactly. -/
def applyMapF : List Seg → ByteArray → Nat → ByteArray → Except String ByteArray
  | [], dec, p, o => if p == dec.size then .ok o else .error "decoding map does not cover the decoded text"
  | .plain n :: rest, dec, p, o =>
    if p + n ≤ dec.size then applyMapF rest dec (p + n) (o ++ dec.extract p (p + n))
    else .error "decoding map runs past the decoded text"
  | .esc d host :: rest, dec, p, o =>
    if p + d ≤ dec.size then applyMapF rest dec (p + d) (o ++ host)
    else .error "decoding map runs past the decoded text"

def applyMap (map : List Seg) (decoded : ByteArray) : Except String ByteArray := applyMapF map decoded 0 ByteArray.empty

/-- The bytes of a tree, a region printing its child's decoded text through its map (`fuel` bounds the nesting). -/
def printE : Nat → Tree → Except String ByteArray
  | 0, _ => .error "regions nested too deeply"
  | fuel + 1, t =>
    t.items.foldlM (fun (o : ByteArray) (it : Item) =>
      match it.form with
      | .token | .gap => .ok (o ++ it.text)
      | .region => do
        let rb ← parseRegionBody it.text
        let child ← decode rb.child
        let dec ← printE fuel child
        let host ← applyMap rb.map dec
        if host.size != rb.hi - rb.lo || rb.hi < rb.lo then .error s!"region {rb.lo}..{rb.hi} prints {host.size} bytes"
        else .ok (o ++ host)
      | _ => .ok o) ByteArray.empty

/-- The region's bytes: the text of every token and gap in source order, regions printed through their maps.  A tree
that cannot be printed gives the empty text (it then differs from any non-empty file, so it is not trusted). -/
def print (t : Tree) : ByteArray :=
  match printE 16 t with
  | .ok b => b
  | .error _ => ByteArray.empty

/-! ## Measures -/

structure Counts where
  nodes : Nat := 0
  tokens : Nat := 0
  branches : Nat := 0
  gaps : Nat := 0
  missing : Nat := 0
  regions : Nat := 0

def Tree.counts (t : Tree) : Counts :=
  t.items.foldl (fun c it =>
    let c := { c with nodes := c.nodes + 1 }
    match it.form with
    | .token => { c with tokens := c.tokens + 1 }
    | .branch => { c with branches := c.branches + 1 }
    | .gap => { c with gaps := c.gaps + 1 }
    | .missing => { c with missing := c.missing + 1 }
    | .region => { c with regions := c.regions + 1 }) {}

end Noema.Layer1
