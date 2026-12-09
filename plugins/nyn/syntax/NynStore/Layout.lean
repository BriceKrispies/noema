import NynSyntax.Lex
import Std.Data.HashMap
/-!
# Named fields of nyn types from layer-1 items (WG-6646)

The byte layout of a nyn type, read from the type's declaration item in the store (layer 1) by nyn's layout rule
(`crates/nyn-semantics/src/layout.rs`, spec §18, §21, §23): a `struct` places its members in declaration order
under `@layout(.c)`, otherwise in a stable order by descending alignment, each at the next multiple of its
alignment, the size rounded up to the largest alignment; an `enum` is its declared integral representation; `[N]T`
is `N` elements inline; a pointer or function value is one word, a slice two.  Offsets are reported per member in
declaration order.

A type name is resolved the way the module that names it sees it: an item of the same module, a name an `import`
brings in (`import a.b.{X, y};`, `import a.b.X;`), or a qualified `a.b.X`.  Anything else (a variant, an optional
that is not a pointer, a generic, an array whose extent is not a literal) is refused with its reason: the reader
never guesses a layout.

This gives named fields their bytes: `Genome.leaf_a` is the 12 bytes at the offset this computes inside a `Genome`,
and the layer-3 meaning of the function that builds the `Genome` (`NynPlugin.Nmir3`) gives those bytes' values.
-/
namespace NynStore.Layout

open NynSyntax

/-- A type with its layout. -/
inductive L where
  | prim (name : String) (size : Nat)
  | word (what : String)
  | slice
  | array (n : Nat) (elem : L)
  | enum (key : String) (repr : L)
  | struct (key : String) (fields : List (String × Nat × L)) (size align : Nat)
  deriving Inhabited

def roundUp (n a : Nat) : Nat := if a ≤ 1 then n else (n + a - 1) / a * a

def L.size : L → Nat
  | .prim _ s => s
  | .word _ => 8
  | .slice => 16
  | .array n e => n * e.size
  | .enum _ r => r.size
  | .struct _ _ s _ => s

def L.align : L → Nat
  | .prim _ s => s
  | .word _ => 8
  | .slice => 8
  | .array _ e => e.align
  | .enum _ r => r.align
  | .struct _ _ _ a => a

def primSize : String → Option Nat
  | "u8" | "i8" | "bool" => some 1
  | "u16" | "i16" | "f16" => some 2
  | "u32" | "i32" | "f32" | "rune" => some 4
  | "u64" | "i64" | "f64" | "usize" | "isize" => some 8
  | _ => none

/-- The significant tokens of some bytes (no whitespace or comments). -/
def sig (b : ByteArray) : Array String :=
  (lex b).filter (fun t => t.kind != kWs && t.kind != kLineComment && t.kind != kBlockComment)
    |>.map fun t => (String.fromUTF8? t.text).getD ""

/-- What the store holds for the reader: an item's kind and bytes by key, and a module's import items. -/
structure Src where
  item : String → Option (String × ByteArray)
  imports : String → List ByteArray

/-- The module part of a key `<module>#<name>`. -/
def moduleOfKey (key : String) : String := (key.splitOn "#").headD ""

/-- The key a module sees for a type name. -/
def resolve (src : Src) (mod : String) (name : String) : Option String :=
  if (src.item (mod ++ "#" ++ name)).isSome then some (mod ++ "#" ++ name)
  else
    let fromImport := (src.imports mod).findSome? fun b =>
      let ts := sig b
      -- `import a.b.{X, y};` or `import a.b.X;` (with an optional `pub`)
      let ts := ts.toList.dropWhile (· != "import") |>.drop 1
      let path := ts.takeWhile (fun t => t != "{" && t != ";") |>.filter (· != ".")
      if ts.contains "{" then
        let inner := ts.dropWhile (· != "{") |>.drop 1 |>.takeWhile (· != "}")
        if inner.contains name then some (".".intercalate path ++ "#" ++ name) else none
      else
        match path.getLast? with
        | some last => if last == name then some (".".intercalate path.dropLast ++ "#" ++ name) else none
        | none => none
    match fromImport with
    | some k => if (src.item k).isSome then some k else none
    | none =>
      -- a qualified name
      let parts := name.splitOn "."
      if parts.length > 1 then
        let k := ".".intercalate parts.dropLast ++ "#" ++ parts.getLastD ""
        if (src.item k).isSome then some k else none
      else none

mutual
/-- The layout of a type expression's tokens, as module `mod` sees the names. -/
def typeOf (src : Src) (mod : String) : Nat → List String → Except String L
  | 0, _ => .error "type nesting too deep"
  | fuel + 1, ts =>
  match ts with
  | [] => .error "empty type"
  | "*" :: _ => pure (.word "pointer")
  | "?" :: "*" :: _ => pure (.word "nullable pointer")
  | "fn" :: _ => pure (.word "function")
  | "[" :: "]" :: _ => pure .slice
  | "[" :: n :: "]" :: rest =>
    match n.replace "_" "" |>.toNat? with
    | some k => do let e ← typeOf src mod fuel rest; pure (.array k e)
    | none => .error s!"array extent {n} is not a literal"
  | "?" :: _ => .error "an optional that is not a pointer"
  | _ =>
    let name := "".intercalate (ts.takeWhile fun t => t != "<" && t != ";")
    if ts.contains "<" then .error s!"generic type {name}"
    else match primSize name with
      | some s => pure (.prim name s)
      | none =>
        match resolve src mod name with
        | some key => declOf src key fuel
        | none => .error s!"type {name} not found from {mod}"

/-- The layout of the type declared by item `key`. -/
def declOf (src : Src) (key : String) : Nat → Except String L
  | 0 => .error "type nesting too deep"
  | fuel + 1 => do
  let (kind, bytes) ← match src.item key with
    | some x => pure x
    | none => throw s!"no item {key}"
  let ts := (sig bytes).toList
  let mod := moduleOfKey key
  let after := ts.dropWhile (· != "::") |>.drop 1
  match kind, after with
  | "enum", "enum" :: repr :: _ =>
    match primSize repr with
    | some s => pure (.enum key (.prim repr s))
    | none => throw s!"enum {key} without an integral representation"
  | "struct", "struct" :: rest =>
    let cLayout := (ts.zip (ts.drop 1)).any (fun (a, b) => a == "@" && b == "layout") &&
      (ts.contains "c")
    let body := rest.dropWhile (· != "{") |>.drop 1
    -- members: `name : type ;` at depth 0
    let mut fields : Array (String × L) := #[]
    let mut cur : List String := []
    let mut depth := 0
    for t in body do
      if depth == 0 && (t == ";" || t == "}") then
        match cur.reverse with
        | n :: ":" :: ty =>
          let l ← (typeOf src mod fuel ty).mapError (fun e => s!"{key}.{n}: {e}")
          fields := fields.push (n, l)
        | [] => pure ()
        | other => throw s!"{key}: member not understood: {" ".intercalate other}"
        cur := []
        if t == "}" then break
      else
        if t == "(" || t == "[" || t == "{" then depth := depth + 1
        if (t == ")" || t == "]" || t == "}") && depth > 0 then depth := depth - 1
        cur := t :: cur
    -- the placement order: declaration order under @layout(.c), else stable by descending alignment
    let idx := (List.range fields.size)
    let order := if cLayout then idx else
      (idx.toArray.insertionSort fun a b =>
        ((fields[a]?.map (·.2.align)).getD 0) > ((fields[b]?.map (·.2.align)).getD 0)).toList
    let mut offs : Array Nat := Array.replicate fields.size 0
    let mut cursor := 0
    let mut align := 1
    for i in order do
      match fields[i]? with
      | some (_, l) =>
        let start := roundUp cursor l.align
        offs := offs.setIfInBounds i start
        cursor := start + l.size
        align := max align l.align
      | none => pure ()
    let fs := (fields.zip offs).toList.map fun ((n, l), o) => (n, o, l)
    pure (.struct key fs (roundUp cursor align) align)
  | k, _ => throw s!"{key}: a {k} has no layout this reader gives"
end

/-- The offset and layout of a member path (`["leaf_a"]`, `["leaf_a", "x"]`; an index `3` selects an element). -/
def at? (l : L) : List String → Except String (Nat × L)
  | [] => pure (0, l)
  | p :: rest =>
    match l, p.toNat? with
    | .array n e, some i =>
      if i < n then do let (o, l') ← at? e rest; pure (i * e.size + o, l')
      else .error s!"index {i} out of {n}"
    | .struct key fs _ _, _ =>
      match fs.find? (·.1 == p) with
      | some (_, off, fl) => do let (o, l') ← at? fl rest; pure (off + o, l')
      | none => .error s!"{key} has no member {p}"
    | _, _ => .error s!"{p}: not a member of a struct or an element of an array"

/-! ## Values of bytes at a layout -/

def le (b : ByteArray) (off n : Nat) : Nat :=
  (List.range n).foldr (fun i acc => acc * 256 + (b[off + i]?.getD 0).toNat) 0

def signed (v bits : Nat) : Int := if v ≥ 2 ^ (bits - 1) then (v : Int) - 2 ^ bits else v

/-- The value of the bytes at `off`, as text. -/
def render (b : ByteArray) (off : Nat) : Nat → L → String
  | 0, _ => "..."
  | _ + 1, .prim n s =>
    let v := le b off s
    match n with
    | "f32" => s!"{(Float32.ofBits (UInt32.ofNat v)).toString} (bits {v})"
    | "f64" => s!"{(Float.ofBits (UInt64.ofNat v)).toString} (bits {v})"
    | "bool" => if v == 0 then "false" else "true"
    | "i8" | "i16" | "i32" | "i64" | "isize" => toString (signed v (8 * s))
    | _ => toString v
  | _ + 1, .word w => s!"{w} {le b off 8}"
  | _ + 1, .slice => s!"slice ptr {le b off 8} len {le b (off + 8) 8}"
  | f + 1, .array n e => "[" ++ ", ".intercalate ((List.range n).map fun i => render b (off + i * e.size) f e) ++ "]"
  | f + 1, .enum k r => s!"{k} {render b off f r}"
  | f + 1, .struct k fs _ _ =>
    let name := (k.splitOn "#").getLastD k
    name ++ " { " ++ ", ".intercalate (fs.map fun (n, o, l) => s!"{n} = {render b (off + o) f l}") ++ " }"

end NynStore.Layout
