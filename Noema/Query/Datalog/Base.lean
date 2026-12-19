import Noema.Query.Datalog.Eval
import Noema.Query.Branches
import Noema.Query.Census
import Noema.Query.Relations
import Noema.Query.SynRel
import Noema.Query.Derived
import Noema.Graph.Hash
/-!
# Datalog over the query index: the base relations

The relations a program reads (`docs/design/query-datalog.md`, `docs/design/extractors-as-rules.md`), taken from one
snapshot: its index (constructs, facts, files), the tokens and trees of its layer-1 files, the resolver rows
(`q.Rows`, `Noema.Query.Relations`), the rows of the last derivation (`q.Derived`) and, for a program run after a
derivation, the typed rows of its declared heads (`q.DRows`), each under its relation's name. Every one of them is
reserved: a program cannot define it.

Relations are materialised on demand: a program gets the rows of the relations it names, and those its built-ins read
(`eval_string` reads `const_value`, `literal`, the template texts, `child`, `text`, `resolves`, `assign` and `arg`, and
the program's own `fold_member`; `inside` reads `node`). When every `node` literal of a program names its kind, only nodes of those kinds are made, and `langs`
keeps the syntax relations to the files of those grammars. The index of a relation on the positions a literal binds
(`node` by kind, `child` by parent and by child) is built when first asked for (`Db.index`). Pure: the caller gives
the tokens and the walked trees of a file.
-/
namespace Noema.Query.Datalog
open Noema.Query Noema.Hash Noema.Layer1

/-- The last part of a construct key: its name as written in the source, without a `#n` duplicate mark. -/
def shortName (key : String) : String :=
  let k := (key.splitOn "#").headD key
  let a := (k.splitOn ":").getLastD k
  (a.splitOn ".").getLastD a

/-- The SHA-256 of a construct's tokens (comments and layout are not tokens), with every token equal to its own short
name left out, so two copies under different names, recursive ones included, agree. -/
def bodyHash (c : Construct) (toks : Array Tok) : String :=
  let sn := shortName c.key
  let kept := toks.filter fun t =>
    posLe (c.sl, c.sc) (t.sl, t.sc) && posLe (t.el, t.ec) (c.el, c.ec) && t.text != sn
  sha256HexBA ("\n".intercalate (kept.toList.map (·.text))).toUTF8

def s (x : String) : Val := .str x

/-- The syntax relations, each made from the layer-1 trees. -/
def syntaxNames : List String := ["node", "child", "text", "literal", "region", "encloses"]

/-- The hashes of declarations (NM-34), made from the `decl` rows' nodes and their trees. -/
def hashNames : List String := ["decl_hash", "decl_part"]

private def branchNames := ["native_branch", "native_guard", "native_conflict"]

/-- Every reserved base relation. -/
def reservedNames : List String :=
  ["construct", "fact", "fact_span", "unknown", "body", "file", "derived", "derived_unknown", "fired"] ++ syntaxNames ++
    hashNames ++ branchNames ++ Relations.names

/-- A leaf a grammar marks as a comment. -/
def isCommentKind (k : String) : Bool := (k.splitOn "comment").length > 1

/-- The SHA-256 of the tokens of node `i`'s subtree (layout and comments left out, one token per line) and of its exact
bytes. -/
def nodeHashes (t : SynRel.STree) (i : Nat) : String × String := Id.run do
  let n := t.ns.getD i default
  let mut toks : Array String := #[]
  let mut bytes : ByteArray := ByteArray.empty
  for j in [i:n.last] do
    let m := t.ns.getD j default
    if m.form == 0 && !isCommentKind m.kind then toks := toks.push ((String.fromUTF8? m.text).getD "")
    bytes := bytes ++ m.text
  return (sha256HexBA ("\n".intercalate toks.toList).toUTF8, sha256HexBA bytes)

/-- `decl_hash(Sym, Tokens, Text)` and `decl_part(Sym, Index, Kind, Tokens)` of the `decl` rows: the hashes of each
declaration's node, and the token hash of each of its syntax children (comments left out) with its kind. A declaration
whose node is in no tree has no row. -/
def declHashes (treesOf : String → Except String (List SynRel.STree)) (decls : Rel) : Rel × Rel := Id.run do
  let byFile : Std.HashMap String (Array (String × String)) := decls.foldl (fun m t => match t with
    | [.str sym, _, _, _, .str node] =>
      let path := (node.splitOn "#").headD node
      m.insert path ((m.getD path #[]).push (sym, node))
    | _ => m) {}
  let mut hs : Rel := #[]
  let mut ps : Rel := #[]
  for (path, ds) in byFile.toArray.qsort (fun a b => a.1 < b.1) do
    match treesOf path with
    | .error _ => pure ()
    | .ok ts =>
      for (sym, node) in ds do
        match ts.findSome? (fun t => if node.startsWith t.pre then ((node.drop t.pre.length).toString.toNat?).map (t, ·) else none) with
        | none => pure ()
        | some (t, i) =>
          let (tk, tx) := nodeHashes t i
          hs := hs.push [s sym, s tk, s tx]
          let n := t.ns.getD i default
          let mut k := 0
          for j in [i + 1:n.last] do
            let c := t.ns.getD j default
            if c.parent == some i && c.isSyntax && !isCommentKind c.kind then
              ps := ps.push [s sym, .nat k, s c.kind, s (nodeHashes t j).1]
              k := k + 1
  return (hs, ps)

private def hashTree (gap : String) : SynRel.STree := ⟨"a.cs#", "a.cs", "csharp", #[
  ⟨"method_declaration", 1, none, 5, 0, 0, 0, 0, 0, 0, ByteArray.empty, none⟩,
  ⟨"identifier", 0, some 0, 2, 0, 0, 0, 0, 0, 0, "f".toUTF8, none⟩,
  ⟨"", 2, some 0, 3, 0, 0, 0, 0, 0, 0, gap.toUTF8, none⟩,
  ⟨"comment", 0, some 0, 4, 0, 0, 0, 0, 0, 0, "// x".toUTF8, none⟩,
  ⟨"block", 0, some 0, 5, 0, 0, 0, 0, 0, 0, "{}".toUTF8, none⟩]⟩
private def hashOf (gap : String) : Rel × Rel :=
  declHashes (fun _ => .ok [hashTree gap]) #[[s "M", s "method", s "f", s "", s "a.cs#0"]]
-- layout and comments change the text hash only; the parts are the identifier and the block
#guard (hashOf " ").1.map (·.take 2) == (hashOf "\n  ").1.map (·.take 2) && (hashOf " ").1 != (hashOf "\n  ").1
#guard (hashOf " ").2.map (·.take 3) == #[[s "M", .nat 0, s "identifier"], [s "M", .nat 1, s "block"]]

/-- Where the base relations come from. -/
structure Source where
  ix : Index
  toksOf : String → Option (Array Tok)
  /-- the walked trees of a layer-1 file, its own first (`SynRel.fileTrees`); `[]` for a file kept as bytes -/
  treesOf : String → Except String (List SynRel.STree) := fun _ => .ok []
  /-- a grammar's literal form -/
  literalForm : String → LiteralForm := fun _ => {}
  /-- a grammar's data form (`data_key`) -/
  dataForm : String → DataForm := fun _ => {}
  rowSets : List Relations.RowSet := []
  derived : List DFact := []
  /-- the stored `fired` counts of the last derivation -/
  fired : List (String × Nat) := []
  /-- keep the syntax relations to files of these grammars -/
  langs : Option (List String) := none
  /-- the typed rows of the last derivation's declared heads; empty for `derive` itself, whose rules never read their
  own output -/
  wide : List DRowSet := []
  native : Option Snapshot := none

/-- The predicates a program names, and those its built-ins read. -/
def namedPreds (rules : List Rule) : List String :=
  let lits := rules.flatMap fun r => r.body
  let atoms := lits.flatMap fun
    | .simple (.pos a) => [a.pred]
    | .simple (.neg a) => [a.pred]
    | .simple (.cmp ..) => []
    | .agg _ _ _ body => body.filterMap fun | .pos a => some a.pred | .neg a => some a.pred | .cmp .. => none
  let extra := (if atoms.contains "eval_string" then
      ["const_value", "literal", "@template", "child", "text", "resolves", "assign", "arg", "node"] else []) ++
    (if atoms.contains "inside" then ["node"] else []) ++
    (if atoms.contains "data_key" then ["@datapath"] else [])
  (atoms ++ extra).eraseDups

/-- The kinds every `node` literal names, `none` when one leaves the kind open (or a built-in needs every node). -/
def nodeKinds (rules : List Rule) : Option (List String) := Id.run do
  let lits := rules.flatMap fun r => r.body
  let atoms : List Atom := lits.flatMap fun
    | .simple (.pos a) => [a]
    | .simple (.neg a) => [a]
    | .simple (.cmp ..) => []
    | .agg _ _ _ body => body.filterMap fun | .pos a => some a | .neg a => some a | .cmp .. => none
  if atoms.any (fun a => a.pred == "eval_string" || a.pred == "inside") then return none
  let mut ks : List String := []
  for a in atoms do
    if a.pred == "node" then
      match a.args[1]? with
      | some (Term.val (Val.str k)) => ks := ks ++ [k]
      | _ => return none
  return some ks.eraseDups

/-- The syntax rows a program needs, the grammar of each file, and the files whose trees could not be read. -/
def syntaxRows (src : Source) (w : SynRel.Want) : SynRel.Rows × Std.HashMap String String × List String := Id.run do
  let mut byFile : Std.HashMap String (Array SynRel.Span) := {}
  for c in src.ix.constructs do
    if !c.file.isEmpty && c.sl > 0 then
      byFile := byFile.insert c.file ((byFile.getD c.file #[]).push ⟨c.name, c.sl, c.sc, c.el, c.ec⟩)
  let mut rows : SynRel.Rows := {}
  let mut gs : Std.HashMap String String := {}
  let mut bad : List String := []
  for path in src.ix.files do
    match src.treesOf path with
    | .error e => bad := bad ++ [s!"{path}: {e}"]
    | .ok ts =>
      match ts.head? with
      | some h => gs := gs.insert path h.grammar
      | none => pure ()
      for t in ts do
        if (src.langs.map (·.contains t.grammar)).getD true then
          -- an embedded tree is held where its region node is in the host
          let at_ := if t.file == path then none else
            (SynRel.spanOf ts (SynRel.topId t.file)).map fun n => (n.sl, n.sc, n.el, n.ec)
          rows := rows.add w (src.literalForm t.grammar) (byFile.getD path #[]) path at_ t (src.dataForm t.grammar)
  return (rows, gs, bad)

/-- Static, definition-local arm evidence. No evaluation or trace sampling.
The same path extractor and contradiction checker serve the JSON command.
Only build these relations when a query asks for them. -/
private def branchRows (snap : Snapshot) (has : String → Bool) : List (String × Rel) := Id.run do
  let p := (Incr.SnapIndex.of snap).toProgram
  let mut arms := #[]
  let mut guards := #[]
  let mut conflicts := #[]
  for (name,obj) in snap.entries do
    unless obj.kind == "defn" || obj.kind == "primitive" do continue
    let .ok pl := Branches.plan p name | continue
    for path in pl.paths do
      let some g := path.head? | continue
      let proof := Branches.contradiction path
      if has "native_branch" then
        let status := if proof.isSome then "proven-unreachable" else "unknown"
        arms := arms.push [s name,s g.id,s g.arm,s status]
      if has "native_guard" then
        for guard in path do
          guards := guards.push [s name,s g.id,s guard.id,s guard.arm,s guard.test]
      if has "native_conflict" then
        if let some (a,b) := proof then
          conflicts := conflicts.push [s name,s g.id,s a.binding,s (Branches.describe a.bound),s (Branches.describe b.bound)]
  return [("native_branch",arms),("native_guard",guards),("native_conflict",conflicts)]

/-- The base relations a program needs from a source, every other reserved relation empty; and the files whose trees
could not be read. -/
def baseFor (src : Source) (rules : List Rule) : List (String × Rel) × List String := Id.run do
  let ix := src.ix
  let want := namedPreds rules
  let has (p : String) := want.contains p
  let mut out : List (String × Rel) := []
  if branchNames.any has then
    if let some snapshot := src.native then out := branchRows snapshot has
  if has "construct" then
    out := out ++ [("construct", ix.constructs.map fun c => [s c.name, s c.kind, s c.file, .nat c.sl, .nat c.el])]
  if has "fact" then
    out := out ++ [("fact", ix.facts.filterMap fun
      | .edge rel src dst how a => some [s rel, s src, s dst, s how, s a.file, .nat a.sl]
      | .unknown .. => none)]
  if has "fact_span" then
    let sites := ix.facts.map fun f =>
      let a := f.site
      let (target, evidence, status) := match f with
        | .edge _ _ dst how _ => (dst, how, "resolved")
        | .unknown _ _ hint reason _ => (hint, reason, "unknown")
      [s f.rel, s f.src, s target, s evidence, s status, s a.file, .nat a.sl, .nat a.sc, .nat a.el, .nat a.ec]
    out := out ++ [("fact_span", sites)]
  if has "unknown" then
    out := out ++ [("unknown", ix.facts.filterMap fun
      | .unknown rel src hint reason a => some [s rel, s src, s hint, s reason, s a.file, .nat a.sl]
      | .edge .. => none)]
  if has "body" then
    let byFile : Std.HashMap String (Array Construct) := ix.constructs.foldl (fun m c =>
      if c.file.isEmpty || c.sl == 0 then m else m.insert c.file ((m.getD c.file #[]).push c)) {}
    out := out ++ [("body", byFile.fold (fun acc file cs =>
      match src.toksOf file with
      | none => acc
      | some toks => cs.foldl (fun acc c => acc.push [s c.name, s (bodyHash c toks)]) acc) #[])]
  if has "file" then out := out ++ [("file", ix.files.map fun f => [s f])]
  if has "derived" then
    out := out ++ [("derived", src.derived.toArray.filterMap fun
      | ⟨.edge rel a b how at_, _, _⟩ => some [s rel, s a, s b, s how, s at_.file, .nat at_.sl]
      | _ => none)]
  if has "derived_unknown" then
    out := out ++ [("derived_unknown", src.derived.toArray.filterMap fun
      | ⟨.unknown rel a h r at_, _, _⟩ => some [s rel, s a, s h, s r, s at_.file, .nat at_.sl]
      | _ => none)]
  if has "fired" then out := out ++ [("fired", src.fired.toArray.map fun (r, n) => [s r, .nat n])]
  -- declared heads of the last derivation: reserved by name, rows made when named
  for rel in (src.wide.map (·.schema.name)).eraseDups do
    out := out ++ [(rel, if has rel then src.wide.foldl (fun acc w => if w.schema.name == rel then acc ++ w.tuples else acc) #[] else #[])]
  -- resolver rows
  let rowsOf (rel : String) : Rel := match Relations.spec? rel with
    | none => #[]
    | some sp => src.rowSets.foldl (fun acc rs => if rs.rel == rel then
        rs.rows.foldl (fun acc cols => acc.push (Relations.tupleOf sp cols)) acc else acc) #[]
  for rel in Relations.names do
    if has rel && rel != "resolves" then out := out ++ [(rel, rowsOf rel)]
  if has "resolves" then
    let calls := (rowsOf "call").filterMap fun t => match t with | [site, _, target, _] => some [site, target] | _ => none
    out := out ++ [("resolves", rowsOf "resolves" ++ calls)]
  if hashNames.any has then
    let (hs, ps) := declHashes src.treesOf (rowsOf "decl")
    out := out ++ [("decl_hash", hs), ("decl_part", ps)]
  -- syntax rows
  -- literals the resolver cooks need the kinds of the nodes its constants sit on
  let fromResolver := has "literal" && src.rowSets.any (·.rel == "const_value")
  let w : SynRel.Want := {
    node := has "node" || fromResolver, kinds := (if has "node" then nodeKinds rules else some []),
    child := has "child", text := has "text", literal := has "literal", region := has "region",
    encloses := has "encloses", template := has "@template", datapath := has "@datapath" }
  let mut bad : List String := []
  if syntaxNames.any has || has "@template" || has "@datapath" then
    let (rows, gs, b) := syntaxRows src (if fromResolver && !has "node" then { w with kinds := none } else w)
    bad := b
    -- a literal the resolver cooks (`LiteralForm.fromResolver`) is its `const_value`
    let resolverLits : Rel := if !fromResolver then #[] else Id.run do
      let kinds : Std.HashMap String String := rows.node.foldl (fun m t => match t with
        | [.str id, .str k, _, _, _] => m.insert id k | _ => m) {}
      let mut ls : Rel := #[]
      for t in rowsOf "const_value" do
        match t with
        | [.str id, v] =>
          let lf := src.literalForm (gs.getD ((id.splitOn "#").headD id) "")
          let ok := lf.fromResolver && lf.strings.contains (kinds.getD id "")
          if ok then ls := ls.push [s id, v]
        | _ => pure ()
      return ls
    let nodes := if has "node" then
      (match w.kinds with | some ks => rows.node.filter (fun t => match t[1]? with | some (Val.str k) => ks.contains k | _ => false)
                          | none => rows.node) else #[]
    out := out ++ [("node", nodes), ("child", rows.child), ("text", rows.text), ("literal", rows.literal ++ resolverLits),
      ("region", rows.region), ("encloses", rows.encloses), ("@template", rows.template), ("@datapath", rows.datapath)]
  let named := out.map (·.1)
  return (out ++ (reservedNames.filter (!named.contains ·)).map (·, #[]), bad)

/-- Every base relation of an index and its tokens (no syntax, resolver or derived rows). -/
def baseRelations (ix : Index) (toksOf : String → Option (Array Tok)) : List (String × Rel) :=
  (baseFor { ix, toksOf } [{
    head := ⟨"q", []⟩, line := 0,
    body := ["construct", "fact", "fact_span", "unknown", "body", "file"].map (fun p => Lit.simple (.pos ⟨p, []⟩)) }]).1

/-- Rules every query program starts with: the link steps' facts and the derived ones together. -/
def prelude : String := "
calls(A, B) :- fact(\"calls\", A, B, _, _, _).
calls(A, B) :- derived(\"calls\", A, B, _, _, _).
effect(A, E) :- fact(\"effect\", A, E, _, _, _).
effect(A, E) :- derived(\"effect\", A, E, _, _, _).
consumes(A, E) :- fact(\"consumes\", A, E, _, _, _).
consumes(A, E) :- derived(\"consumes\", A, E, _, _, _).
provides(A, E) :- fact(\"provides\", A, E, _, _, _).
provides(A, E) :- derived(\"provides\", A, E, _, _, _).
reads(A, X) :- fact(\"reads\", A, X, _, _, _).
reads(A, X) :- derived(\"reads\", A, X, _, _, _).
writes(A, X) :- fact(\"writes\", A, X, _, _, _).
writes(A, X) :- derived(\"writes\", A, X, _, _, _).
lines(F, L) :- construct(F, _, _, S, E), S > 0, L = E - S + 1.
"

/-- Parse the prelude separately so user query lines remain relative to the input. -/
def prepareProgram (text : String) : Except String Program := do
  let pre ← parse prelude
  let p ← parse text
  return { rules := pre.rules ++ p.rules, queries := p.queries }

/-- Evaluate a prepared query against the caller's current facts. -/
def runProgram (base : List (String × Rel)) (prog : Program) : Except String (List (Query × List Tuple)) := do
  let d ← evaluate base prog
  return prog.queries.map fun q => (q, answer d q)

/-- Parse a program after the prelude, evaluate it over the base relations, and give each query's rows. -/
def run (base : List (String × Rel)) (text : String) : Except String (List (Query × List Tuple)) := do
  runProgram base (← prepareProgram text)

private def demo : List (String × Rel) :=
  [("construct", #[[s "f", s "fn", s "a.ts", .nat 1, .nat 3], [s "g", s "fn", s "b.ts", .nat 1, .nat 9],
                   [s "h", s "fn", s "b.ts", .nat 10, .nat 12]]),
   ("fact", #[[s "calls", s "g", s "f", s "", s "b.ts", .nat 2], [s "calls", s "h", s "f", s "", s "b.ts", .nat 11]]),
   ("derived", #[[s "calls", s "f", s "g", s "rule:x.dl:1@q.rule:0", s "a.ts", .nat 2]]),
   ("unknown", #[]), ("body", #[[s "f", s "x"], [s "h", s "x"]]), ("file", #[[s "a.ts"], [s "b.ts"]])]

#guard (run demo "hot(F, N) :- construct(F, _, _, _, _), N = count A : (calls(A, F)), N > 0. ? hot(F, N).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["f\t2", "g\t1"]]
#guard (run demo "dup(A, B) :- body(A, H), body(B, H), A < B. ? dup(A, B).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["f\th"]]
#guard (run demo "long(F, L) :- lines(F, L), L > 5. ? long(F, L).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["g\t9"]]
#guard shortName "ts:src/a.ts:Outer.inner#2" == "inner"
-- a resolver relation is reserved even when the program does not read it
#guard (match evaluate (baseFor { ix := {}, toksOf := fun _ => none } []).1 (({ rules := [{ head := ⟨"call", []⟩, body := [], line := 1 }] } : Program)) with
  | .error e => e.startsWith "datalog.reserved" | .ok _ => false)
#guard nodeKinds [{ head := ⟨"p", [.var "X"]⟩, line := 1, body := [.simple (.pos ⟨"node", [.var "X", .val (.str "call_expression"), .var "_", .var "_", .var "_"]⟩)] }] == some ["call_expression"]

-- a declared head of the last derivation is a base relation of a later program, by its name, and reserved
private def wideBase : List (String × Rel) :=
  let w : DRowSet := ⟨⟨"route", [("H", .str), ("V", .str), ("S", .node)]⟩, "a.cs", "q.ruleset:0",
    [⟨"route", ["cs:M", "GET", "a.cs#4"], "q.ruleset:0", "rule:r.dl:3@q.rule:0", ⟨"syn.file:r:a.cs", "a.cs", 3, 1, 3, 9⟩⟩]⟩
  (baseFor { ix := {}, toksOf := fun _ => none, wide := [w] }
    [{ head := ⟨"q", []⟩, line := 0, body := [.simple (.pos ⟨"route", [.var "H", .var "V", .var "S"]⟩)] }]).1
#guard (run wideBase "x(H) :- route(H, \"GET\", _). ? x(H).").toOption.map (·.map fun (_, rows) => rows.map Tuple.line) ==
  some [["cs:M"]]
#guard (match run wideBase "route(\"a\", \"b\", \"c\")." with | .error e => e.startsWith "datalog.reserved" | .ok _ => false)

end Noema.Query.Datalog
