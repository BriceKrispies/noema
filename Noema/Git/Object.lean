import Noema.Git.Sha1
import Noema.Git.Inflate
/-!
# Git objects, pure (WG-6554)

A git object is a kind and its content; its name is the SHA-1 of `"<kind> <size>\0" ++ content`.  This module
fixes the names, checks a content against a name, parses a loose object's file, and parses the three structured
kinds Noema walks: commits (the tree and parents), trees (entries with modes) and annotated tags (the object
they name).  Everything is a total function returning a named refusal on malformed input.
-/
namespace Noema.Git

inductive Kind where
  | commit
  | tree
  | blob
  | tag
  deriving DecidableEq, Repr, Inhabited

def Kind.name : Kind → String
  | .commit => "commit"
  | .tree => "tree"
  | .blob => "blob"
  | .tag => "tag"

def Kind.ofName? : String → Option Kind
  | "commit" => some .commit
  | "tree" => some .tree
  | "blob" => some .blob
  | "tag" => some .tag
  | _ => none

/-- A git object: its kind and its content (without the `"<kind> <size>\0"` header). -/
structure Obj where
  kind : Kind
  content : ByteArray

/-- The name git gives an object: the SHA-1 of the header and the content, in lower-case hexadecimal. -/
def objectName (k : Kind) (content : ByteArray) : String :=
  sha1Hex ((s!"{k.name} {content.size}".toUTF8.push 0) ++ content)

/-- The object of the given name, refused unless the content really hashes to that name. -/
def checked (id : String) (k : Kind) (content : ByteArray) : Except String Obj :=
  let n := objectName k content
  if n == id then .ok ⟨k, content⟩
  else .error s!"object {id}: refused, its {k.name} content hashes to {n}"

/-! ### Hexadecimal -/

def hexDigit? (c : Char) : Option Nat :=
  if c.toNat ≥ 48 && c.toNat ≤ 57 then some (c.toNat - 48)
  else if c.toNat ≥ 97 && c.toNat ≤ 102 then some (c.toNat - 87)
  else none

/-- The bytes of a lower-case hexadecimal string, or `none` for any other character or an odd length. -/
def unhex? (s : String) : Option ByteArray :=
  let cs := s.toList.toArray
  if cs.size % 2 != 0 then none
  else Id.run do
    let mut out := ByteArray.empty
    for i in [0:cs.size / 2] do
      match hexDigit? (cs[2 * i]?.getD '0'), hexDigit? (cs[2 * i + 1]?.getD '0') with
      | some a, some b => out := out.push (UInt8.ofNat (16 * a + b))
      | _, _ => return none
    return some out

/-- A full object name: exactly 40 lower-case hexadecimal digits. -/
def isId (s : String) : Bool := s.length == 40 && (s.toList.all fun c => (hexDigit? c).isSome)

def hexOf (b : ByteArray) : String := Canon.toHex b.bytes

/-! ### Lines and numbers over bytes -/

/-- Index of the first `c` at or after `i`, or `b.size`.  `fuel` bounds the scan. -/
def findByte (b : ByteArray) (c : UInt8) : Nat → Nat → Nat
  | 0, i => i
  | f + 1, i => if h : i < b.size then (if b[i]'h == c then i else findByte b c f (i + 1)) else b.size

def findFrom (b : ByteArray) (c : UInt8) (i : Nat) : Nat := findByte b c (b.size + 1) i

def utf8? (b : ByteArray) : Option String := String.fromUTF8? b

/-- A canonical decimal number: no sign, no leading zero. -/
def decimal? (s : String) : Option Nat :=
  match s.toNat? with
  | some n => if toString n == s then some n else none
  | none => none

/-! ### Loose objects -/

/-- A loose object's file (zlib of `"<kind> <size>\0" ++ content`) read as the object named `id`.  The size
in the header, the end of the zlib stream and the SHA-1 name are all checked. -/
def readLoose (id : String) (raw : ByteArray) : Except String Obj :=
  match Inflate.zlibUpTo raw 0 (Inflate.maxExpansion raw.size) with
  | .error e => .error s!"object {id}: {e}"
  | .ok (full, p) =>
    if p != raw.size then .error s!"object {id}: refused, {raw.size - p} bytes follow the zlib stream"
    else
      let nul := findFrom full 0 0
      if nul ≥ full.size then .error s!"object {id}: refused, no header terminator"
      else
        match utf8? (full.extract 0 nul) with
        | none => .error s!"object {id}: refused, header is not UTF-8"
        | some h =>
          match h.splitOn " " with
          | [kn, sz] =>
            match Kind.ofName? kn, decimal? sz with
            | some k, some n =>
              if full.size - (nul + 1) != n then
                .error s!"object {id}: refused, header says {n} bytes, the object has {full.size - (nul + 1)}"
              else checked id k (full.extract (nul + 1) full.size)
            | none, _ => .error s!"object {id}: refused, unknown kind '{kn}'"
            | _, none => .error s!"object {id}: refused, malformed size '{sz}'"
          | _ => .error s!"object {id}: refused, malformed header"

/-! ### Commits and tags -/

/-- The header lines of a commit or tag (up to the first empty line), as text. -/
def headerLines (b : ByteArray) : List String :=
  Id.run do
    let mut lines : List String := []
    let mut i := 0
    for _ in [0:b.size + 1] do
      if i < b.size then
        let e := findFrom b 10 i
        if e == i then
          i := b.size
        else
          lines := (String.fromUTF8? (b.extract i e)).getD "\u0000bad" :: lines
          i := e + 1
    return lines.reverse

structure Commit where
  tree : String
  parents : List String

def parseCommit (id : String) (b : ByteArray) : Except String Commit :=
  let ls := headerLines b
  let trees := ls.filterMap fun l => if l.startsWith "tree " then some (l.drop 5).toString else none
  let parents := ls.filterMap fun l => if l.startsWith "parent " then some (l.drop 7).toString else none
  match trees with
  | [t] =>
    if !isId t then .error s!"commit {id}: refused, malformed tree id"
    else if parents.any (fun p => !isId p) then .error s!"commit {id}: refused, malformed parent id"
    else .ok ⟨t, parents⟩
  | _ => .error s!"commit {id}: refused, it does not have exactly one tree line"

/-- The object an annotated tag names, with its kind. -/
def parseTag (id : String) (b : ByteArray) : Except String (String × Kind) :=
  let ls := headerLines b
  let obj := ls.filterMap fun l => if l.startsWith "object " then some (l.drop 7).toString else none
  let ty := ls.filterMap fun l => if l.startsWith "type " then some (l.drop 5).toString else none
  match obj, ty with
  | [o], [t] =>
    match Kind.ofName? t with
    | some k => if isId o then .ok (o, k) else .error s!"tag {id}: refused, malformed object id"
    | none => .error s!"tag {id}: refused, unknown kind '{t}'"
  | _, _ => .error s!"tag {id}: refused, it does not have exactly one object line and one type line"

/-! ### Trees -/

/-- A tree entry as git stores it: the octal mode, the name and the object id. -/
structure TreeEntry where
  /-- Git's `ls-tree` form, six digits: `040000`, `100644`, `100755`, `120000` or `160000`. -/
  mode : String
  name : String
  id : String

def TreeEntry.isTree (e : TreeEntry) : Bool := e.mode == "040000"

/-- The kind `git ls-tree` prints for a mode: a gitlink names a commit of another repository. -/
def modeKind (mode : String) : String :=
  if mode == "040000" then "tree" else if mode == "160000" then "commit" else "blob"

def modeOfRaw? : String → Option String
  | "40000" => some "040000"
  | "100644" => some "100644"
  | "100755" => some "100755"
  | "120000" => some "120000"
  | "160000" => some "160000"
  | _ => none

/-- Parse a tree's content: `<octal mode> <name>\0<20 byte id>` repeated. -/
def parseTree (id : String) (b : ByteArray) : Except String (List TreeEntry) :=
  let rec go : Nat → Nat → List TreeEntry → Except String (List TreeEntry)
    | 0, _, _ => .error s!"tree {id}: refused, too many entries"
    | f + 1, i, acc =>
      if i ≥ b.size then .ok acc.reverse
      else
        let sp := findFrom b 32 i
        let nul := findFrom b 0 (sp + 1)
        if nul + 21 > b.size || sp ≥ b.size then .error s!"tree {id}: refused, truncated entry"
        else
          match utf8? (b.extract i sp), utf8? (b.extract (sp + 1) nul) with
          | some m, some name =>
            match modeOfRaw? m with
            | none => .error s!"tree {id}: refused, unsupported mode '{m}'"
            | some mode =>
              if name.isEmpty || name == "." || name == ".." || name.contains '/' then
                .error s!"tree {id}: refused, unsafe entry name '{name}'"
              else go f (nul + 21) ({ mode, name, id := hexOf (b.extract (nul + 1) (nul + 21)) } :: acc)
          | _, _ => .error s!"tree {id}: refused, entry name or mode is not UTF-8"
  go (b.size + 1) 0 []

end Noema.Git
