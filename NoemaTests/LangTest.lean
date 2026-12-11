import Noema.Lang.Store
import Noema.Graph.Hash
/-!
# Tests of the Noema language, Tier 0 (WG-6693)

Small, pure, no files and no store.  Four groups:

* every one of the 17 object kinds, and every variant of the object types they hold, round trips through the
  text (equal objects, equal content ids, canonical text a fixed point);
* malformed and ill-kinded clauses are refused with the exact `line:column`, and nothing is produced;
* the derivation: a test inductive and the same inductive with an added constructor, both derived, need no
  printer or reader code for the new constructor;
* `fmtText`: layout and clause order are normalised, comments are refused.

Run: `.lake/build/bin/noema-lang-test.exe` (milliseconds).
-/
open Noema Noema.Lang

namespace LangTest

/-! ## The derivation fixture: a constructor is added and nothing else changes -/

inductive Shape where
  | dot
  | circle (r : Nat)
  | poly (pts : List Shape)
  | named (id : ObjId) (s : Shape)
  deriving Inhabited

/-- The same type after a constructor `star` is added (with a nested option and a list of identifiers). -/
inductive Shape2 where
  | dot
  | circle (r : Nat)
  | poly (pts : List Shape2)
  | named (id : ObjId) (s : Shape2)
  | star (arms : Nat) (tip : Option Shape2) (ids : List ObjId)
  deriving Inhabited

structure Rec where
  name : String
  sizes : List Int
  shape : Shape2
  deriving Inhabited

deriving instance NmTerm for Shape, Shape2, Rec

/-! ## Fixtures: one object of every kind -/

def tUnit : Ty := .unit

def lits : List Lit :=
  [.int (-3), .int 0, .bool true, .str "a \"q\" \\ b\n\t\x01 é ☃", .unit, .u64 18446744073709551615, .u8 255,
   .u16 65535, .u32 4294967295, .i32 4294967295, .i64 1, .i8 128, .i16 7, .u128 1 2, .i128 3 4, .char 'é',
   .f32 0x7FC00000, .f64 0x3FF0000000000000, .bytes (ByteArray.mk #[0, 1, 254, 255])]

def body : Expr :=
  .con "t.T" [.int, .adt "t.T" []] 3
    ([.var 0, .fn (.arrow .int ["e.op"] .bool) ["e.op"] .bool (.var 1), .app (.var 0) (.var 1), .letE (.var 0) (.var 1),
      .ref "d.f" [.u8], .case (.var 0) [.var 0, .var 1], .prim .intAdd [.var 0, .var 1],
      .prim (.iBin .addChecked .u128) [], .prim (.fToIntSat .f32 .i8) [], .prim (.bytesGet (.float .f64)) [],
      .prim (.arrFold .int (.array .str)) [], .prim (.callForeign "sym" [.int, .bytes] .char) [],
      .ite (.var 0) (.var 1) (.var 2), .perform "e.op" (.var 0), .fail .str "boom"] ++ lits.map .lit)

def toolDecl : ToolDecl :=
  { name := "t", sha256 := "ab", paths := ["p/q"]
    args := [[ArgPiece.lit "-o", ArgPiece.outPath], [ArgPiece.str ArgCharset.dashed 12, ArgPiece.inPath]]
    inputs := ["in"], outputs := ["out"], env := [("A", "b")], readRoots := ["r"], staged := [("f", "cd")]
    limits := ⟨1, 2, 3, 4⟩, maxProcs := 3, children := [("a", "b")], tier := ToolTier.container "img" "dd"
    tree := some ⟨"bin/x", [⟨"bin/x", 5, "ee"⟩], [("p", "q")], true⟩ }

def allKinds : List (ObjId × SemObject) :=
  [("k.type", .type ⟨1, [⟨"None", []⟩, ⟨"Some", [.tvar 0]⟩, ⟨"Fn", [.arrow (.tvar 0) ["a", "b"] .f64, .adt "k.type" [.i128]]⟩]⟩),
   ("k.effect", .effect ⟨.str, .array .u16⟩),
   ("k.defn", .defn ⟨2, .arrow .int [] .int, body⟩),
   ("k.machine", .machine ⟨.int, .lit (.int 0), [⟨"inc", .int, ["e.op"], .lit (.bool true), .var 0⟩], [.lit (.bool true)]⟩),
   ("k.prop.contract", .prop ⟨.contract, .holds (.lit (.bool true))⟩),
   ("k.prop.inv", .prop ⟨.invariant "k.machine", .all .int (.imp (.holds (.var 0)) (.and (.obsEq (.var 0) (.var 0)) (.holds (.var 0))))⟩),
   ("k.prop.property", .prop ⟨.property, .holds (.lit .unit)⟩),
   ("k.ev.decide", .evidence ⟨"k.prop.contract", .decide 1000000⟩),
   ("k.ev.bounded", .evidence ⟨"k.prop.contract", .bounded [[.int 1, .bool false], []] 9⟩),
   ("k.ev.lean", .evidence ⟨"k.prop.contract", .leanTerm "theorem x : True := trivial"⟩),
   ("k.ev.assume", .evidence ⟨"k.prop.contract", .assume "because"⟩),
   ("k.ev.rewrite", .evidence ⟨"k.prop.contract", .rewrite [("rule.a", [0, 1]), ("rule.b", [])]⟩),
   ("k.resource", .resource ⟨"k.defn", .effectCalls "e.op" 3, .measured⟩),
   ("k.resource2", .resource ⟨"k.defn", .stackDepth 9, .assumed⟩),
   ("k.note", .note "k.defn" "documentation: \"quoted\" and a line\nbreak"),
   ("k.foreign", .foreign ⟨[.int, .bytes], .f64, "c_sym", "vetted"⟩),
   ("k.mir", .mir 2 [1, 2, 3, 250]),
   ("k.spirv", .spirv []),
   ("k.tool", .tool toolDecl),
   ("k.primitive", .primitive ⟨⟨0, .arrow .int [] .int, .var 0⟩, some (.intrinsic "fast"),
        some ⟨.boundedVerified, .decide 5, [("x", "int")], "f", "r"⟩⟩),
   ("k.primitive2", .primitive ⟨⟨0, .int, .lit (.int 0)⟩, some (.foreign "k.foreign"), none⟩),
   ("k.primitive3", .primitive ⟨⟨0, .int, .lit (.int 0)⟩, some (.prim .intAdd), none⟩),
   ("k.cmdschema", .cmdschema ⟨[⟨"timer.wake_at", [⟨"at", .int⟩, ⟨"name", .str⟩, ⟨"to", .path⟩]⟩, ⟨"timer.cancel", []⟩]⟩),
   ("k.value", .value ⟨.adt "k.type" [.int], .con "k.type" 1 [.lit (.int 7), .con "k.type" 0 []]⟩),
   ("k.source", .source ⟨"repo", "c0ffee", "a/b.rs", "100644", "blob", "sha", [0, 255, 16]⟩),
   ("k.census", .census ⟨"repo", "c0ffee", [⟨"a/b.rs", "k.source", "syntax", ""⟩, ⟨"c.bin", "k.source", "bytes", "refused: x"⟩]⟩),
   ("odd id with spaces: and 'quotes'", .note "k.defn" ""),
   ("Capital.start", .note "k.defn" "x"),
   ("a..b", .note "k.defn" "y"),
   ("u1", .type ⟨0, []⟩)]

def sorted (l : List (ObjId × SemObject)) : List (ObjId × SemObject) := (Snapshot.ofList l).entries

/-- Errors collected by the checks. -/
abbrev Log := IO.Ref (Array String)

def check (log : Log) (name : String) (ok : Bool) (detail : String := "") : IO Unit :=
  unless ok do log.modify (·.push s!"FAIL {name}{if detail.isEmpty then "" else ": " ++ detail}")

def roundTrip (log : Log) : IO Unit := do
  let es := sorted allKinds
  let text := printObjects es
  match parseObjects text with
  | .error e => log.modify (·.push s!"FAIL roundtrip: refused at {e.render}")
  | .ok objs =>
    check log "kinds: count" (objs.size == es.length) s!"{objs.size} vs {es.length}"
    for ((i1, o1), (i2, o2)) in es.zip objs.toList do
      check log s!"kinds: id {i1}" (i1 == i2)
      check log s!"kinds: object {i1}" (o1 == o2)
      check log s!"kinds: content id {i1}" ((Noema.Hash.contentIdOf o1).hex == (Noema.Hash.contentIdOf o2).hex)
    check log "kinds: snapshot id" ((Noema.Hash.snapshotId (Snapshot.ofList es)).hex == (Noema.Hash.snapshotId (Snapshot.ofList objs.toList)).hex)
    check log "kinds: print(parse(text)) = text" (printObjects (sorted objs.toList) == text)
    let kinds := (es.map (·.2.kind)).eraseDups
    check log "kinds: all 17 kinds covered" (kinds.length == 17) s!"{kinds}"
  -- fmt: a fixed point on canonical text, and it normalises layout and order
  check log "fmt: fixed point" ((fmtText text).toOption == some text)
  let shuffled := "  " ++ (String.intercalate "\n\n  " ((text.splitOn "\n").filter (· != "")).reverse) ++ "\n\n"
  check log "fmt: normalises order and layout" ((fmtText shuffled).toOption == some text)

/-- A refusal with the exact position and a fragment of the message. -/
def refused (log : Log) (name text : String) (pos : String) (frag : String) : IO Unit :=
  match parseObjects text with
  | .ok _ => log.modify (·.push s!"FAIL refusal {name}: accepted")
  | .error e =>
    let r := e.render
    unless r.startsWith (pos ++ ":") && (r.splitOn frag).length > 1 do
      log.modify (·.push s!"FAIL refusal {name}: got '{r}', wanted {pos} and '{frag}'")

def negatives (log : Log) : IO Unit := do
  refused log "unterminated compound" "object(a, note(a, \"x\"" "1:22" "unexpected end of input in the arguments"
  refused log "comment" "% hello\nobject(a, note(a, \"x\")).\n" "1:1" "comments are not part"
  refused log "variable" "object(A, note(a, \"x\")).\n" "1:8" "variables are not part"
  refused log "arity" "object(a, note(a)).\n" "1:11" "note takes 2 argument(s), found 1"
  refused log "unknown constructor" "object(a, frob(1)).\n" "1:11" "frob/1 is not a constructor of Noema.SemObject"
  refused log "number out of range" "object(a, defn(defDecl(0, int, lit(u8(300))))).\n" "1:39" "300 is out of range for a 8-bit"
  refused log "wrong field kind" "object(a, note(a, 5)).\n" "1:19" "expected a string"
  refused log "negative nat" "object(a, type(typeDecl(-1, []))).\n" "1:25" "expected a natural number"
  refused log "missing end mark" "object(a, note(a, \"x\"))\n" "2:1" "no end mark"
  refused log "bad escape" "object(a, note(a, \"x\\q\")).\n" "1:21" "unknown escape"
  refused log "unterminated string" "object(a, note(a, \"x)).\n" "1:24" "raw line break"
  refused log "empty arguments" "object(a, note()).\n" "1:16" "unexpected ')'"
  refused log "atom where compound needed" "object(a, note).\n" "1:11" "note takes 2 argument(s), found 0"
  refused log "compound for nullary" "object(a, type(typeDecl(0, [ctorDecl(\"c\", [int()])]))).\n" "1:48" "unexpected ')'"
  refused log "duplicate id" "object(a, note(a, \"x\")).\nobject(a, note(a, \"y\")).\n" "2:1" "written twice"
  refused log "not an object clause" "note(a, \"x\").\n" "1:1" "expected an object(Id, Term) clause"
  refused log "id must be an atom" "object(\"a\", note(a, \"x\")).\n" "1:8" "expected an identifier"
  refused log "valid then invalid refuses all" "object(a, note(a, \"x\")).\nobject(b, note(b)).\n" "2:11" "note takes 2"
  refused log "two clauses on a line without end mark" "object(a, note(a, \"x\")) object(b, note(b, \"y\")).\n" "1:25" "expected '.'"
  refused log "fraction" "object(a, type(typeDecl(1.5, []))).\n" "1:26" "decimal integer"

/-- A constructor was added to `Shape`: the old values print the same, the new one round trips, and nothing in the
printer or the reader mentions it. -/
def derivation (log : Log) : IO Unit := do
  let old : Shape := .poly [.dot, .circle 3, .named "x.y" (.circle 1)]
  let neu : Shape2 := .poly [.dot, .circle 3, .named "x.y" (.circle 1)]
  check log "derive: old constructors print the same" ((toTerm old).render == (toTerm neu).render)
  let star : Shape2 := .star 5 (some (.star 2 none ["a.b", "Quoted Id"])) ["p.q"]
  let r : Rec := ⟨"n", [-1, 2], .poly [star, .dot]⟩
  for (name, t) in [("star", toTerm star), ("rec", toTerm r)] do
    match parseClauses (t.render ++ ".") with
    | .error e => log.modify (·.push s!"FAIL derive {name}: {e.render}")
    | .ok #[t'] =>
      if name == "star" then
        check log "derive: star round trips" (match ofTerm t' with | .ok (v : Shape2) => (toTerm v).render == (toTerm star).render | .error _ => false)
      else
        check log "derive: structure round trips" (match ofTerm t' with | .ok (v : Rec) => (toTerm v).render == (toTerm r).render | .error _ => false)
    | .ok _ => log.modify (·.push s!"FAIL derive {name}: clause count")
  check log "derive: text of the new constructor" ((toTerm star).render == "star(5, some(star(2, none, [a.b, 'Quoted Id'])), [p.q])") (toTerm star).render
  -- the old type refuses the new constructor, with a position and the constructor list
  match parseClauses "star(1, none, []).\n" with
  | .ok #[t] =>
    match (ofTerm t : Except Err Shape) with
    | .ok _ => log.modify (·.push "FAIL derive: old type accepted star")
    | .error e => check log "derive: old type refuses star" (e.render.startsWith "1:1:" && (e.render.splitOn "not a constructor of").length > 1) e.render
  | _ => log.modify (·.push "FAIL derive: parse")

def main : IO UInt32 := do
  let log ← IO.mkRef #[]
  roundTrip log
  negatives log
  derivation log
  let fails ← log.get
  if fails.isEmpty then
    IO.println s!"noema-lang-test: all passed ({allKinds.length} objects of 17 kinds, 20 refusals, derivation fixture)"
    return 0
  else
    for f in fails do IO.eprintln f
    return 1

end LangTest

def main : IO UInt32 := LangTest.main
