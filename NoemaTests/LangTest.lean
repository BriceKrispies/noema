import Noema.Lang.Store
import Noema.Graph.Hash
import Noema.Lang.Gate
import Noema.Core.Machine
import Noema.Core.Check
import NoemaTests.Blake3Vectors
/-!
# Tests of the Noema language, Tier 0 (WG-6693)

Small, pure, no files and no store.  Four groups:

* every one of the 17 object kinds, and every variant of the object types they hold, round trips through the
  text (equal objects, equal content ids, canonical text a fixed point);
* malformed and ill-kinded clauses are refused with the exact `line:column`, and nothing is produced;
* the derivation: a test inductive and the same inductive with an added constructor, both derived, need no
  printer or reader code for the new constructor;
* `fmtText`: layout and clause order are normalised, comments are refused.
* the standard library sugar (WG-6706): `map`/`set`/`tuple`/`option`/`ordering` types, `eq(Ty)`/`cmp(Ty)`
  dictionaries and `derive`, with a phantom type parameter; they print back, type check against the library and
  run; the whole library prints as text that reads back to the same objects.

* seven input lengths of the official BLAKE3 test vectors in all three modes (`NoemaTests/Blake3Vectors.lean`); the
  whole file is `noema-blake3-vectors`, a heavy check.

Run: `.lake/build/bin/noema-lang-test.exe` (seconds, most of them the BLAKE3 vectors).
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


/-! ## Tier 1 (WG-6694) -/

def src (body : String) : String := "module t.\n" ++ body

def fileOf (text : String) : Except Err Prog := elabFile { checkSpec := false } text

def objsOf (text : String) : List (ObjId × SemObject) :=
  match fileOf text with
  | .ok p => p.objs.toList
  | .error _ => []

def tier1 (log : IO.Ref (Array String)) : IO Unit := do
  -- renaming a binder changes the names note and nothing else (the definition keeps its content id)
  let a := objsOf (src "def $f :: arrow(int, [], int).\n$f(X) := prim(intAdd, [X, lit(int(1))]).\n")
  let b := objsOf (src "def $f :: arrow(int, [], int).\n$f(Count) := prim(intAdd, [Count, lit(int(1))]).\n")
  let defOf (l : List (ObjId × SemObject)) := l.find? (·.1 == "t.f")
  let noteOf (l : List (ObjId × SemObject)) := (l.find? (·.1 == "t.f#names")).map fun (_, o) => (toTerm o).render
  check log "tier1: both files give a definition and a names note" (a.length == 2 && b.length == 2)
  check log "tier1: renaming a binder keeps the definition (same content id)"
    ((defOf a).map (fun (_, o) => (Noema.Hash.contentIdOf o).hex) == (defOf b).map (fun (_, o) => (Noema.Hash.contentIdOf o).hex) && (defOf a).isSome)
  check log "tier1: renaming a binder changes the names note" (noteOf a != noteOf b && (noteOf a).isSome)
  -- parse(print) identity
  match fileOf (src "def $f :: arrow(int, [], int).\n$f(X) := prim(intAdd, [X, lit(int(1))]).\n") with
  | .error e => log.modify (·.push s!"FAIL tier1 file: {e.render}")
  | .ok p =>
    let objs := p.objs.toList
    let ctx : Ctx := { home := p.home, snap := Snapshot.ofList objs }
    let (txt, sug, _) := printFile ctx objs
    check log "tier1: the definition prints in Tier 1 form" (sug == 1) txt
    match fileOf txt with
    | .error e => log.modify (·.push s!"FAIL tier1 reprint: {e.render}")
    | .ok p2 =>
      check log "tier1: parse(print) gives the same objects" (p2.objs.toList.map (fun (i, o) => (i, (toTerm o).render)) == objs.map (fun (i, o) => (i, (toTerm o).render)))
      check log "tier1: print is a fixed point" ((printFile { home := p2.home, snap := Snapshot.ofList p2.objs.toList } p2.objs.toList).1 == txt)
  -- refusals carry a position
  match fileOf (src "def $g :: int.\n") with
  | .ok _ => log.modify (·.push "FAIL tier1: a signature without an equation was accepted")
  | .error e => check log "tier1: no equation is refused with a position" (e.render.startsWith "2:" && (e.render.splitOn "lang.no_clause").length > 1) e.render
  match fileOf (src "# comment\n") with
  | .ok _ => log.modify (·.push "FAIL tier1: stray text accepted")
  | .error e => check log "tier1: stray text is refused" (e.render.startsWith "2:") e.render
  -- holes: a hole is reachable from a root that calls it; a hole-free root is emittable
  let hole := objsOf (src "def $h :: arrow(int, [], int).\n$h(X) := hole(int, \"later\").\ndef $r :: arrow(int, [], int).\n$r(X) := app(ref($h), X).\ndef $k :: arrow(int, [], int).\n$k(X) := X.\n")
  let snap := Snapshot.ofList hole
  check log "tier1: emission refuses a root that reaches a hole" ((reachableHoles snap ["t.r"]).map (·.1) == ["t.h"])
  check log "tier1: emission allows a root without holes" ((reachableHoles snap ["t.k"]).isEmpty)
  check log "tier1: a hole behind repeated roots is still reached" ((reachableHoles snap (List.replicate 20 "t.k" ++ ["t.r"])).map (·.1) == ["t.h"])
  check log "tier1: a root that is not in the store is reported missing" (reachableHoles snap ["t.absent"] == [("t.absent", ["missing:t.absent"])])
  check log "tier1: the hole leaves a marker note" (hole.any (·.1 == "t.h#holes"))
  -- gates: the claims of the ACs a gating test verifies become requiredProps; a test that verifies nothing is unresolved
  let gated := objsOf (src "def $c :: arrow(int, [], int).\n$c(X) := X.\ncontract AC-T-1.1 :: holds(lit(bool(true))).\nnote TEST-T-1 :: verifies([AC-T-1.1]).\nnote $c :: gate([TEST-T-1]).\n")
  let g := requiredPropsOf (Snapshot.ofList gated) ["t.c"]
  check log "tier1: requiredProps are the claims of the verified ACs" (g.required == ["eid.claim.ac-t-1.1"] && g.problems.isEmpty) (toString g.required)
  let bare := objsOf (src "def $c :: arrow(int, [], int).\n$c(X) := X.\nnote $c :: gate([TEST-T-2]).\n")
  let g2 := requiredPropsOf (Snapshot.ofList bare) ["t.c"]
  check log "tier1: a gating test that verifies nothing is unresolved" (!g2.problems.isEmpty && g2.required.isEmpty)
  let noClaim := objsOf (src "def $c :: arrow(int, [], int).\n$c(X) := X.\nnote TEST-T-3 :: verifies([AC-T-3.1]).\nnote $c :: gate([TEST-T-3]).\n")
  let g3 := requiredPropsOf (Snapshot.ofList noClaim) ["t.c"]
  check log "tier1: an AC without a claim is unresolved" (g3.problems.any fun s => (s.splitOn "has no claim").length > 1) (toString g3.problems)

/-- The standard library from the language (WG-6706). -/
def stdSrc : String := src ("type $pt(A) :: p(x: int, tag: A) | q().
" ++
  "type $id(A) :: mk(int).
" ++
  "derive $pt :: [eq, cmp].
" ++
  "derive $id :: [eq].
" ++
  "def $same :: arrow(adt($pt, [u8]), [], arrow(adt($pt, [u8]), [], bool)).
" ++
  "$same(A, B) := app(eq(adt($pt, [u8])), A, B).
" ++
  "def $order :: arrow(adt($pt, [u8]), [], arrow(adt($pt, [u8]), [], ordering)).
" ++
  "$order(A, B) := app(cmp(adt($pt, [u8])), A, B).
" ++
  "def $has :: arrow(map(str, tuple(int, option(u8))), [], bool).
" ++
  "$has(M) := app(ref(std.map.has, [str, tuple(int, option(u8))]), cmp(str), M, lit(str(\"k\"))).
" ++
  "def $ids :: arrow(adt($id, [str]), [], arrow(adt($id, [str]), [], bool)).
" ++
  "$ids(A, B) := app(eq(adt($id, [str])), A, B).
" ++
  "def $keys :: arrow(set(array(i64)), [], int).
" ++
  "$keys(S) := app(ref(std.set.size, [array(i64)]), S).
")

def runBool (prog : Program) (e : Expr) : Option String :=
  match (Noema.runFast prog 1000000 (.start e)).1 with
  | .value v => some v.fmt
  | .failed m => some ("failed " ++ m)
  | _ => none

def stdlib (log : Log) : IO Unit := do
  match fileOf stdSrc with
  | .error e => log.modify (·.push s!"FAIL std: the file is refused at {e.render}")
  | .ok p =>
    let objs := p.objs.toList
    check log "std: derive gives t.pt#eq, t.pt#cmp and t.id#eq" (["t.pt#eq", "t.pt#cmp", "t.id#eq"].all fun i => objs.any (·.1 == i))
    let hasTy := objs.find? (·.1 == "t.has")
    check log "std: map/tuple/option are the library types"
      (match hasTy with
        | some (_, .defn d) => d.ty == .arrow (.adt "std.Map" [.str, .adt "std.Tuple2" [.int, .adt "std.Option" [.u8]]]) [] .bool
        | _ => false)
    -- kernel check against the library
    let snap := Snapshot.ofList (Noema.Stdlib.objects ++ objs)
    check log "std: the file type checks against the library" (match Check.checkSnapshot snap with | .ok _ => true | .error _ => false)
    let prog := snap.toProgram
    let pt (k : Nat) (args : List Expr) : Expr := .con "t.pt" [.u8] k args
    let p1 := pt 0 [.lit (.int 1), .lit (.u8 2)]
    let p2 := pt 0 [.lit (.int 1), .lit (.u8 3)]
    check log "std: derived equality" (runBool prog (.app (.app (.ref "t.same" []) p1) p1) == some "Noema.Lit.bool true"
      && runBool prog (.app (.app (.ref "t.same" []) p1) p2) == some "Noema.Lit.bool false")
    check log "std: derived order is by constructor, then fields"
      (let lt := runBool prog (.con "std.Ordering" [] 0 [])
       runBool prog (.app (.app (.ref "t.order" []) p1) p2) == lt && runBool prog (.app (.app (.ref "t.order" []) p1) (pt 1 [])) == lt
        && runBool prog (.app (.app (.ref "t.order" []) (pt 1 [])) p1) == runBool prog (.con "std.Ordering" [] 2 []) && lt.isSome)
    check log "std: a phantom type parameter needs no dictionary"
      (runBool prog (.app (.app (.ref "t.ids" []) (.con "t.id" [.str] 0 [.lit (.int 4)])) (.con "t.id" [.str] 0 [.lit (.int 4)])) == some "Noema.Lit.bool true")
    -- printing: the sugar comes back, the text reads back to the same objects and is a fixed point
    let ctx : Ctx := { home := p.home, snap := Snapshot.ofList objs }
    let (txt, _, fb) := printFile ctx objs
    check log "std: printed with the sugar" (fb == 0 && ["map(str, tuple(int, option(u8)))", "eq(adt($pt, [u8]))", "derive $pt :: [eq]", "ordering", "set(array(i64))"].all fun f => (txt.splitOn f).length > 1) txt
    match fileOf txt with
    | .error e => log.modify (·.push s!"FAIL std: the printed text is refused at {e.render}")
    | .ok p2 =>
      check log "std: parse(print) gives the same objects" (sorted p2.objs.toList == sorted objs)
      check log "std: print is a fixed point" ((printFile { home := p2.home, snap := Snapshot.ofList p2.objs.toList } p2.objs.toList).1 == txt)
  match fileOf (src "def $bad :: arrow(int, [], bool).
$bad(X) := app(eq(arrow(int, [], int)), X, X).
") with
  | .ok _ => log.modify (·.push "FAIL std: equality on a function type was accepted")
  | .error e => check log "std: no structural equality on a function type" ((e.render.splitOn "lang.no_structural_order").length > 1) e.render
  -- clause order does not matter for `derive` (WG-6722): the derive comes before both types it needs
  match fileOf (src "derive $outer :: [eq, cmp].\ntype $outer :: o(v: adt($inner, [])).\ntype $inner :: i(int).\nderive $inner :: [eq, cmp].\n") with
  | .error e => log.modify (·.push s!"FAIL std: a derive before its types is refused at {e.render}")
  | .ok p => check log "std: a derive before its types reads" (["t.outer#eq", "t.outer#cmp", "t.inner#cmp"].all fun i => p.objs.toList.any (·.1 == i))
  -- a field type without a derived dictionary is refused by name when the file is read, not at commit
  match elabFile { store := some (Snapshot.ofList []), checkSpec := false }
      (src "type $inner :: i(int).\ntype $outer :: o(v: adt($inner, [])).\nderive $outer :: [eq].\n") with
  | .ok _ => log.modify (·.push "FAIL std: a derive over a field type with no equality was accepted")
  | .error e => check log "std: a missing field dictionary is refused by name" ((e.render.splitOn "needs t.inner#eq").length > 1) e.render
  -- a constructor of a library type outside the core resolves by name against a store that does not hold it yet
  match elabFile { store := some (Snapshot.ofList []), checkSpec := false }
      (src "def $red :: adt(std.ui.Color, []).\n$red := con(std.ui.Color, [], 'Mk', [lit(u8(255)), lit(u8(0)), lit(u8(0)), lit(u8(255))]).\n") with
  | .error e => log.modify (·.push s!"FAIL std: a std.ui constructor name did not resolve: {e.render}")
  | .ok p => check log "std: a std.ui constructor resolves by name" (p.objs.toList.any (·.1 == "t.red"))
  -- the whole library as text
  let lib := sorted Noema.Stdlib.objects
  let (ltxt, _, _) := printFile { snap := Noema.Stdlib.snapshot } lib
  check log "std: the library prints as text that reads back to the same objects"
    (match fileOf ltxt with | .ok p3 => sorted p3.objs.toList == lib | .error _ => false)

/-- A type with no constructors (WG-6720): `type T :: .`, its derived dictionaries, and a type that carries it. -/
def emptyType (log : Log) : IO Unit := do
  let text := src ("type $void :: .\n" ++ "derive $void :: [eq, cmp].\n" ++ "type $box :: wrap(v: adt($void, [])) | none().\n" ++
    "derive $box :: [eq, cmp].\n" ++ "def $same :: arrow(adt($void, []), [], arrow(adt($void, []), [], bool)).\n" ++
    "$same(A, B) := app(eq(adt($void, [])), A, B).\n")
  match fileOf text with
  | .error e => log.modify (·.push s!"FAIL empty type: the file is refused at {e.render}")
  | .ok p =>
    let objs := p.objs.toList
    check log "empty type: a type with zero constructors is declared"
      (objs.any fun (i, o) => i == "t.void" && match o with | .type d => d.ctors.isEmpty | _ => false)
    check log "empty type: derive gives t.void#eq, t.void#cmp, t.box#eq and t.box#cmp"
      (["t.void#eq", "t.void#cmp", "t.box#eq", "t.box#cmp"].all fun i => objs.any (·.1 == i))
    check log "empty type: derived equality and order are the vacuous bodies and type check"
      (match Check.checkSnapshot (Snapshot.ofList (Noema.Stdlib.objects ++ objs)) with | .ok _ => true | .error _ => false)
    let ctx : Ctx := { home := p.home, snap := Snapshot.ofList objs }
    let (txt, _, fb) := printFile ctx objs
    check log "empty type: printed as `type $void :: .`" (fb == 0 && (txt.splitOn "type $void :: .\n").length > 1) txt
    match fileOf txt with
    | .error e => log.modify (·.push s!"FAIL empty type: the printed text is refused at {e.render}")
    | .ok p2 =>
      check log "empty type: parse(print) gives the same objects" (sorted p2.objs.toList == sorted objs)
      check log "empty type: print is a fixed point" ((printFile { home := p2.home, snap := Snapshot.ofList p2.objs.toList } p2.objs.toList).1 == txt)
    -- the vacuous bodies
    let prog := (Snapshot.ofList (Noema.Stdlib.objects ++ objs)).toProgram
    check log "empty type: a function over it is total on the values that exist (a variant that carries it)"
      (runBool prog (.app (.app (.ref "t.box#eq" []) (.con "t.box" [] 1 [])) (.con "t.box" [] 1 [])) == some "Noema.Lit.bool true")
  -- `A :: .` is for a type only
  match fileOf (src "def $f :: .\n") with
  | .ok _ => log.modify (·.push "FAIL empty type: `def f :: .` was accepted")
  | .error e => check log "empty type: `def f :: .` is refused" (e.render.startsWith "2:") e.render

def main : IO UInt32 := do
  let log ← IO.mkRef #[]
  stdlib log
  roundTrip log
  negatives log
  derivation log
  tier1 log
  emptyType log
  let vectors ← NoemaTests.Blake3Vectors.run log "NoemaTests/fixtures/blake3/test_vectors.json" [0, 1, 64, 1024, 1025, 2049, 8193]
  let fails ← log.get
  if fails.isEmpty then
    IO.println s!"noema-lang-test: all passed ({allKinds.length} objects of 17 kinds, 20 refusals, derivation fixture, Tier 1 fixtures, empty type, standard library, {vectors} BLAKE3 official vectors of 7 input lengths)"
    return 0
  else
    for f in fails do IO.eprintln f
    return 1

end LangTest

def main : IO UInt32 := LangTest.main
