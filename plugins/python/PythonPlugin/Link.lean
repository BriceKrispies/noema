import Std.Data.HashMap
import Noema.Layer1.Nsyn
import PythonPlugin.Census
/-!
# Python layer 1 to layer 2: tree-sitter nodes and CPython constructs (WG-6551)

Layer 1 of a Python file is its tree-sitter tree (`plugins/syntax`, grammar `tree-sitter-python`); layer 2 is what CPython
3.10.6 made of the same bytes: the `ast` tree and the code objects (`Blob`).  This module links them, in both directions,
by source span, and names the reason for every node that has no construct of its own.

**Constructs** are the code objects: the module, each function, class body, lambda and comprehension.  Their key is the
module path and the qualified name CPython gives (`tools/seed.py:fee_quote`, `tests/acceptance/support.py:Api.get`), with
`#n` when one file holds several constructs of the same qualified name (n counts from 1 in source order).  The key is a name,
never a position.  A construct's link goes down to the tree-sitter node that defines it (the `function_definition`, the
`class_definition`, the `lambda`, the comprehension, the `module` root), how = exact.

**Nodes.**  Every tree-sitter node of the file is linked, by its span (line and byte column as `ast` reports them) and its
kind, to the `ast` nodes it produces (`kindClasses`: one tree-sitter kind to the `ast` classes it may be, the span must be
identical), or it is **part of** its parent's construct for a stated reason (`partReasons`: whitespace, a comment, the
keywords and punctuation, a block, a grouping parenthesis, the pieces `ast` has no node for).  A node that is neither is
`unmapped`, and the link command fails.  In the other direction every `ast` node with a position is matched by at least one
tree-sitter node, or has a stated reason (`astReasons`).
-/
namespace PythonPlugin

/-- A tree-sitter node with its byte span and parent (an index into the node array; the root is its own parent). -/
structure TsNode where
  kind : Nat
  isGap : Bool
  start : Nat
  stop : Nat
  parent : Nat

/-- The nodes of a decoded blob, in pre-order, with their byte spans.  A region (nested language) is refused: a Python file
holds none. -/
def collectTs (items : Array Noema.Layer1.Item) : Except String (Array TsNode) := Id.run do
  let mut out : Array TsNode := #[]
  let mut stack : Array (Nat × Nat) := #[]
  let mut pos := 0
  for it in items do
    let idx := out.size
    let parent := match stack.back? with | some (p, _) => p | none => 0
    let mut done := false
    match it.form with
    | .token =>
      out := out.push ⟨it.kind, false, pos, pos + it.text.size, parent⟩
      pos := pos + it.text.size
      done := true
    | .gap =>
      out := out.push ⟨0, true, pos, pos + it.text.size, parent⟩
      pos := pos + it.text.size
      done := true
    | .missing =>
      out := out.push ⟨it.kind, false, pos, pos, parent⟩
      done := true
    | .region => return .error "a region in a Python file"
    | .branch =>
      out := out.push ⟨it.kind, false, pos, pos, parent⟩
      if it.count == 0 then done := true
      else stack := stack.push (idx, it.count)
    if done then
      for _ in [0:items.size + 1] do
        match stack.back? with
        | none => break
        | some (p, r) =>
          if r == 1 then
            out := out.modify p fun n => { n with stop := pos }
            stack := stack.pop
          else
            stack := stack.pop.push (p, r - 1)
            break
  return .ok out

/-- The start offset of every line of a text. -/
def lineStarts (src : ByteArray) : Array Nat := Id.run do
  let mut ls : Array Nat := #[0]
  for i in [0:src.size] do
    if (src[i]?.getD 0) == 10 then ls := ls.push (i + 1)
  return ls

/-- Line (from 1) and byte column (from 0) of a byte offset: the last line starting at or before it. -/
def lineCol (ls : Array Nat) (off : Nat) : Nat × Nat := Id.run do
  let mut lo := 0
  let mut hi := ls.size
  for _ in [0:64] do
    if lo + 1 < hi then
      let mid := (lo + hi) / 2
      if (ls[mid]?.getD 0) ≤ off then lo := mid else hi := mid
  return (lo + 1, off - (ls[lo]?.getD 0))

/-- An `ast` node: class, span as `ast` reports it (all zero when it has none), the nearest enclosing `ast` node, and for the
nodes that CPython compiles into a code object: its qualified name, the `co_name` and `co_firstlineno` it will have. -/
structure AstN where
  cls : String
  hasPos : Bool
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  parent : Nat
  qual : String
  codeName : String
  firstLine : Nat

def posOf? (attrs : List (ByteArray × PVal)) : Option (Nat × Nat × Nat × Nat) :=
  match fieldV attrs "lineno", fieldV attrs "col_offset", fieldV attrs "end_lineno", fieldV attrs "end_col_offset" with
  | .int false _, .int false _, .int false _, .int false _ =>
    some (natV (fieldV attrs "lineno"), natV (fieldV attrs "col_offset"), natV (fieldV attrs "end_lineno"),
      natV (fieldV attrs "end_col_offset"))
  | _, _, _, _ => none

/-- The line of the first decorator of a definition, or its own line. -/
def firstLineOf (fs attrs : List (ByteArray × PVal)) : Nat :=
  let own := natV (fieldV attrs "lineno")
  match listV (fieldV fs "decorator_list") with
  | d :: _ =>
    match nodeParts d with
    | some (_, _, das) => let l := natV (fieldV das "lineno"); if l == 0 then own else min l own
    | none => own
  | [] => own

/-- Every `ast` node, pre-order.  `scope` is the qualified-name prefix of the code being defined. -/
def collectAst : Nat → PVal → Nat → String → Array AstN → Array AstN
  | 0, _, _, _, acc => acc
  | f + 1, v, parent, scope, acc =>
    match v with
    | .list xs | .tuple xs => xs.foldl (fun a x => collectAst f x parent scope a) acc
    | .node cls fs attrs =>
      let c := (String.fromUTF8? cls).getD "?"
      let idx := acc.size
      let nm := strV (fieldV fs "name")
      let (codeName, qual, inner) : String × String × String :=
        match c with
        | "FunctionDef" | "AsyncFunctionDef" => (nm, scope ++ nm, scope ++ nm ++ ".<locals>.")
        | "ClassDef" => (nm, scope ++ nm, scope ++ nm ++ ".")
        | "Lambda" => ("<lambda>", scope ++ "<lambda>", scope ++ "<lambda>.<locals>.")
        | "ListComp" => ("<listcomp>", scope ++ "<listcomp>", scope ++ "<listcomp>.<locals>.")
        | "SetComp" => ("<setcomp>", scope ++ "<setcomp>", scope ++ "<setcomp>.<locals>.")
        | "DictComp" => ("<dictcomp>", scope ++ "<dictcomp>", scope ++ "<dictcomp>.<locals>.")
        | "GeneratorExp" => ("<genexpr>", scope ++ "<genexpr>", scope ++ "<genexpr>.<locals>.")
        | _ => ("", "", scope)
      let firstLine := if codeName == "" then 0 else firstLineOf fs attrs
      let node : AstN :=
        match posOf? attrs with
        | some (a, b, d, e) => ⟨c, true, a, b, d, e, parent, qual, codeName, firstLine⟩
        | none => ⟨c, false, 0, 0, 0, 0, parent, qual, codeName, firstLine⟩
      let acc := acc.push node
      -- the body is compiled in the new scope; decorators, defaults and bases are evaluated in the enclosing one
      let bodyOnly := c == "FunctionDef" || c == "AsyncFunctionDef" || c == "ClassDef" || c == "Lambda"
      fs.foldl (fun a p =>
        let name := (String.fromUTF8? p.1).getD ""
        collectAst f p.2 idx (if bodyOnly && name != "body" then scope else inner) a) acc
    | _ => acc

/-- Every code object of a module's code, pre-order: `(co_name, co_firstlineno)`. -/
def collectCode : Nat → PVal → Array (String × Nat) → Array (String × Nat)
  | 0, _, acc => acc
  | f + 1, v, acc =>
    match v with
    | .code fs =>
      let acc := acc.push (strV (fs.getD 13 .none), natV (fs.getD 14 .none))
      match fs.getD 7 .none with
      | .tuple cs => cs.foldl (fun a x => collectCode f x a) acc
      | _ => acc
    | _ => acc

/-- The `ast` classes a tree-sitter kind may be.  The span must be identical to the `ast` node's. -/
def kindClasses : List (String × List String) :=
  [("expression_statement", ["Expr", "Assign", "AugAssign", "AnnAssign"]), ("assignment", ["Assign", "AnnAssign"]),
   ("augmented_assignment", ["AugAssign"]), ("return_statement", ["Return"]), ("raise_statement", ["Raise"]),
   ("assert_statement", ["Assert"]), ("pass_statement", ["Pass"]), ("break_statement", ["Break"]),
   ("continue_statement", ["Continue"]), ("delete_statement", ["Delete"]), ("global_statement", ["Global"]),
   ("nonlocal_statement", ["Nonlocal"]), ("import_statement", ["Import"]), ("import_from_statement", ["ImportFrom"]),
   ("aliased_import", ["alias"]), ("dotted_name", ["alias", "Name", "Attribute"]), ("if_statement", ["If"]),
   ("elif_clause", ["If"]), ("for_statement", ["For", "AsyncFor"]), ("while_statement", ["While"]),
   ("try_statement", ["Try", "TryStar"]), ("except_clause", ["ExceptHandler"]), ("with_statement", ["With", "AsyncWith"]),
   ("function_definition", ["FunctionDef", "AsyncFunctionDef"]), ("class_definition", ["ClassDef"]),
   ("call", ["Call"]), ("attribute", ["Attribute"]), ("subscript", ["Subscript"]), ("slice", ["Slice"]),
   ("binary_operator", ["BinOp"]), ("unary_operator", ["UnaryOp"]), ("not_operator", ["UnaryOp"]),
   ("boolean_operator", ["BoolOp"]), ("comparison_operator", ["Compare"]), ("conditional_expression", ["IfExp"]),
   ("lambda", ["Lambda"]), ("list", ["List"]), ("tuple", ["Tuple"]), ("set", ["Set"]), ("dictionary", ["Dict"]),
   ("expression_list", ["Tuple"]), ("pattern_list", ["Tuple"]), ("tuple_pattern", ["Tuple"]), ("list_pattern", ["List"]),
   ("list_comprehension", ["ListComp"]), ("set_comprehension", ["SetComp"]), ("dictionary_comprehension", ["DictComp"]),
   ("generator_expression", ["GeneratorExp"]), ("named_expression", ["NamedExpr"]), ("await", ["Await"]),
   ("yield", ["Yield", "YieldFrom"]), ("list_splat", ["Starred"]), ("list_splat_pattern", ["Starred", "arg"]),
   ("dictionary_splat", ["keyword"]), ("keyword_argument", ["keyword"]), ("string", ["Constant", "JoinedStr"]),
   ("concatenated_string", ["Constant", "JoinedStr"]), ("integer", ["Constant"]), ("float", ["Constant"]),
   ("true", ["Constant"]), ("false", ["Constant"]), ("none", ["Constant"]), ("ellipsis", ["Constant"]),
   ("identifier", ["Name", "arg"]), ("typed_parameter", ["arg"]), ("typed_default_parameter", ["arg"]),
   ("default_parameter", ["arg"]), ("dictionary_splat_pattern", ["arg"]),    ("match_statement", ["Match"]), ("case_clause", ["match_case"])]

/-- Kinds that have no `ast` node of their own at their span, each with the reason (what the node is part of). -/
def partReasons : List (String × String) :=
  [("comment", "trivia:comment"), ("block", "block-of-parent"), ("parenthesized_expression", "grouping-parentheses"),
   ("argument_list", "call-arguments"), ("parameters", "parameter-list"), ("lambda_parameters", "parameter-list"),
   ("else_clause", "else-of-parent"), ("finally_clause", "finally-of-parent"), ("pair", "dictionary-entry"),
   ("with_clause", "with-items"), ("with_item", "with-item"), ("for_in_clause", "comprehension-clause"),
   ("if_clause", "comprehension-clause"), ("decorator", "decorator-of-definition"),
   ("decorated_definition", "decorator-wrapper"), ("dotted_name", "name-field"), ("identifier", "name-field"),
   ("relative_import", "import-field"), ("wildcard_import", "import-field"), ("string_start", "string-part"),
   ("string_content", "string-part"), ("string_end", "string-part"), ("escape_sequence", "string-part"),
   ("escape_interpolation", "string-part"), ("format_specifier", "string-part"), ("format_expression", "string-part"),
   ("type", "annotation"), ("type_conversion", "string-part"), ("keyword_identifier", "name-field"),
   ("print_statement", "py2-construct"), ("exec_statement", "py2-construct"), ("pattern_list", "target-list"),
   ("parenthesized_list_splat", "grouping-parentheses"), ("as_pattern", "pattern-part"), ("case_pattern", "pattern-part"),
   ("module", "module-root"), ("interpolation", "fstring-interpolation"),
   ("string", "piece-of-concatenated-string"), ("boolean_operator", "nested-in-flattened-boolean-chain"),
   ("default_parameter", "parameter-with-default"), ("as_pattern_target", "as-target"),
   ("elif_clause", "elif-with-following-clauses")]

/-- `ast` classes with a position that no tree-sitter node of their own matches, each with the reason. -/
def astReasons : List (String × String) :=
  [("Module", "no-span"), ("Expr", "statement-of-expression-statement"), ("BoolOp", "flattened-boolean-chain"),
   ("keyword", "keyword-argument"), ("arg", "parameter-name"), ("Name", "name-field"), ("Attribute", "dotted-name"),
   ("alias", "import-name"), ("Constant", "string-part-or-docstring"), ("Starred", "star-target"),
   ("Tuple", "unparenthesised-tuple"), ("FormattedValue", "fstring-3.10-positions-the-whole-string"),
   ("If", "elif-with-following-clauses"), ("comprehension", "no-span"), ("withitem", "no-span"), ("arguments", "no-span")]

/-- One line of the link report. -/
structure KindRow where
  kind : String
  exact : Nat := 0
  part : Nat := 0
  unmapped : Nat := 0

/-- The result of linking one file. -/
structure FileLink where
  path : String
  tsNodes : Nat
  astNodes : Nat
  exact : Nat
  part : Nat
  unmapped : List String
  astUnlinked : List String
  /-- Construct rows: `(key, kind, sl, sc, el, ec, ts kind)`. -/
  constructs : List (String × String × Nat × Nat × Nat × Nat × String)
  codeProblems : List String
  kindRows : List KindRow

def bump (rows : List KindRow) (k : String) (f : KindRow → KindRow) : List KindRow :=
  if rows.any (·.kind == k) then rows.map fun r => if r.kind == k then f r else r
  else rows ++ [f { kind := k }]

/-- Link one file: its decoded tree-sitter blob, its kinds table (`code → (named, name)`), and its exported `ast` and code. -/
def linkFile (path : String) (tree : Noema.Layer1.Tree) (kinds : Array (Bool × String)) (blob : Blob) : FileLink := Id.run do
  let src := Noema.Layer1.print tree
  let ts := match collectTs tree.items with | .ok a => a | .error _ => #[]
  let ls := lineStarts src
  let ast := collectAst (blob.sourceLen + 1000000) blob.tree 0 "" #[]
  let codes := collectCode (blob.sourceLen + 1000000) blob.code #[]
  let mut problems : List String := []
  if src.size != blob.sourceLen then problems := problems ++ [s!"printed tree has {src.size} bytes, the export saw {blob.sourceLen}"]
  if ts.size != tree.items.size then problems := problems ++ ["the tree could not be walked"]
  -- code objects <-> code-bearing ast nodes
  let mut used : Array Bool := Array.replicate ast.size false
  let mut codeOf : Array (Option Nat) := Array.replicate ast.size none
  let mut order := 0
  for (nm, line) in codes do
    order := order + 1
    if nm == "<module>" then continue
    let mut found := false
    for i in [0:ast.size] do
      if !found && !(used[i]?.getD true) then
        match ast[i]? with
        | some a =>
          if a.codeName == nm && a.firstLine == line then
            used := used.modify i fun _ => true
            codeOf := codeOf.modify i fun _ => some order
            found := true
        | none => pure ()
    if !found then problems := problems ++ [s!"code object {nm} at line {line} has no definition in the ast"]
  for i in [0:ast.size] do
    match ast[i]? with
    | some a =>
      if a.codeName != "" && !(used[i]?.getD false) then
        problems := problems ++ [s!"{a.cls} {a.qual} at line {a.sl} has no code object"]
    | none => pure ()
  -- the ast by span
  let mut bySpan : Std.HashMap (Nat × Nat × Nat × Nat) (List Nat) := {}
  for i in [0:ast.size] do
    match ast[i]? with
    | some a => if a.hasPos then bySpan := bySpan.insert (a.sl, a.sc, a.el, a.ec) (i :: (bySpan.getD (a.sl, a.sc, a.el, a.ec) []))
    | none => pure ()
  let mut matchedAst : Array Bool := Array.replicate ast.size false
  let mut exact := 0
  let mut part := 0
  let mut unmapped : List String := []
  let mut rows : List KindRow := []
  let mut constructs : List (String × String × Nat × Nat × Nat × Nat × String) := []
  for i in [0:ts.size] do
    match ts[i]? with
    | none => pure ()
    | some n =>
      let (sl, sc) := lineCol ls n.start
      let (el, ec) := lineCol ls n.stop
      let kname := if n.isGap then "(whitespace)" else (kinds[n.kind]?.map (·.2)).getD "?"
      let named := if n.isGap then false else (kinds[n.kind]?.map (·.1)).getD false
      let cands := bySpan.getD (sl, sc, el, ec) []
      let classes := (kindClasses.find? (·.1 == kname)).map (·.2) |>.getD []
      let hits := cands.filter fun j => match ast[j]? with | some a => classes.contains a.cls | none => false
      if n.isGap then
        part := part + 1; rows := bump rows kname fun r => { r with part := r.part + 1 }
      else if !named then
        part := part + 1; rows := bump rows "(keyword or punctuation)" fun r => { r with part := r.part + 1 }
      else if kname == "module" then
        exact := exact + 1; rows := bump rows kname fun r => { r with exact := r.exact + 1 }
        constructs := constructs ++ [(path ++ ":<module>", "module", sl, sc, el, ec, kname)]
      else if !hits.isEmpty then
        exact := exact + 1; rows := bump rows kname fun r => { r with exact := r.exact + 1 }
        for j in hits do matchedAst := matchedAst.modify j fun _ => true
        -- a definition links its construct
        for j in hits do
          match ast[j]?, codeOf[j]? with
          | some a, some (some _) =>
            if a.cls == "FunctionDef" || a.cls == "AsyncFunctionDef" || a.cls == "ClassDef" || a.cls == "Lambda" ||
                a.cls.endsWith "Comp" || a.cls == "GeneratorExp" then
              if kname != "decorated_definition" then
                constructs := constructs ++ [(path ++ ":" ++ a.qual, a.cls, sl, sc, el, ec, kname)]
          | _, _ => pure ()
      else
        match partReasons.find? (·.1 == kname) with
        | some _ =>
          part := part + 1; rows := bump rows kname fun r => { r with part := r.part + 1 }
        | none =>
          unmapped := unmapped ++ [s!"{path}:{sl}:{sc} {kname} (no ast {classes} at its span)"]
          rows := bump rows kname fun r => { r with unmapped := r.unmapped + 1 }
  -- the other direction: positioned ast nodes no tree-sitter node matched
  let mut astUnlinked : List String := []
  for i in [0:ast.size] do
    match ast[i]? with
    | some a =>
      if a.hasPos && !(matchedAst[i]?.getD false) then
        match astReasons.find? (·.1 == a.cls) with
        | some (_, r) => astUnlinked := astUnlinked ++ [s!"{a.cls}\t{r}"]
        | none => astUnlinked := astUnlinked ++ [s!"{a.cls}\tUNREASONED at {a.sl}:{a.sc}"]
    | none => pure ()
  -- duplicate qualified names get `#n`
  let keys := constructs.map (·.1)
  let numbered := constructs.zipIdx.map fun (c, i) =>
    let same := (keys.take i).filter (· == c.1) |>.length
    let total := keys.filter (· == c.1) |>.length
    if total > 1 then (c.1 ++ "#" ++ toString (same + 1), c.2) else c
  return { path, tsNodes := ts.size, astNodes := ast.size, exact, part, unmapped, astUnlinked, constructs := numbered
           codeProblems := problems, kindRows := rows }

end PythonPlugin
