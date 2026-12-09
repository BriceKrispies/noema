import TypeScriptPlugin.JsTranslate
import Noema.Layer2.Contract
/-!
# Census of the JavaScript layer-3 translation over the checked program (WG-6576)

Two reports over one export:

* the node census: every node of the checked program is either lexical or erased (no name), or it has a name from the
  closed list: `js.refused.<name>` (refused by owner-level decision) or `js.refused.<kind>` (outside the increment). A
  node that is a construct of the subset is named by its translation, below.
* the construct census: each top-level function declaration and class declaration of the checked program is a
  construct of dialect `ts-checked`. Its translation is `Defined` (a kernel definition) or `Refused` with the name of
  the refusal that stopped it. Each construct gets one `l2.up` object (`Noema.Layer2.Translation`), written as one row
  of the report file.
-/
namespace TypeScriptPlugin.JsCensus

open Noema Noema.Layer2 TypeScriptPlugin.Export TypeScriptPlugin.JsTree TypeScriptPlugin.JsTranslate
  TypeScriptPlugin.Census TypeScriptPlugin.JsModules

/-- The name of a node that a permanent refusal covers, by its structure (the owner-level decisions of the synthesis). -/
def permanentName (t : Tree) (n : NodeRec) : Option String :=
  let kids := t.children n.id
  match n.kind with
  | "CallExpression" =>
    match kids with
    | c :: args =>
      if c.kind == "Identifier" && t.symName c.sym == "eval" then some "js.refused.eval"
      else if c.kind == "ImportKeyword" then
        match args with
        | a :: _ => if a.kind == "StringLiteral" || a.kind == "NoSubstitutionTemplateLiteral" then none
          else some "js.refused.import-open"
        | [] => some "js.refused.import-open"
      else none
    | [] => none
  -- `import(specifier)`: loading a module is host-defined (the host answers, not the program), so it is refused by name;
  -- a computed specifier is the open case. The keyword itself is named with the call (see `censusName`).
  | "ImportKeyword" =>
    match t.node? n.parent with
    | some call =>
      if call.kind == "CallExpression" then
        match (t.children call.id).drop 1 with
        | a :: _ => if a.kind == "StringLiteral" || a.kind == "NoSubstitutionTemplateLiteral" then some "js.refused.dynamic-import" else none
        | [] => none
      else none
    | none => none
  -- `import.meta`: the module's URL is the host's, not the program's
  | "MetaProperty" => some "js.refused.import-meta"
  -- `export = e` is the CommonJS form; `export default e` for an expression other than a name is not modelled
  | "ExportAssignment" =>
    if kids.any (·.kind == "EqualsToken") then some "js.refused.export-equals"
    else match kids.filter (·.kind != "ExportKeyword") with
      | [x] => if x.kind == "Identifier" then none else some "js.refused.export-default-expression"
      | _ => some "js.refused.export-default-expression"
  | "NewExpression" =>
    match kids with
    | c :: _ =>
      if c.kind == "Identifier" then
        match t.symName c.sym with
        | "Function" => some "js.refused.function-ctor"
        | "WeakRef" | "FinalizationRegistry" => some "js.refused.gc-observable"
        | _ => none
      else none
    | [] => none
  | "Identifier" =>
    match t.symName n.sym with
    | "SharedArrayBuffer" | "Atomics" => some "js.refused.shared-memory"
    | "Intl" => some "js.refused.locale"
    | _ => none
  | "PropertyAccessExpression" =>
    match kids with
    | [o, m] =>
      if o.kind == "Identifier" && t.symName o.sym == "Date" && t.symName m.sym == "parse" then
        some "js.refused.date-parse"
      else if m.kind == "Identifier" && t.symName m.sym == "toLocaleString" then some "js.refused.locale"
      else none
    | _ => none
  | "WithStatement" => some "js.refused.with"
  | _ => none

/-- The node kinds that have a translation rule. A node of such a kind is not named by the node census: whether its
construct translates is the construct census (`STOP`). -/
def coveredKinds : List String :=
  ["Parameter", "Block", "ReturnStatement", "VariableStatement", "VariableDeclarationList", "VariableDeclaration",
   "ExpressionStatement", "IfStatement", "ForStatement", "ForOfStatement", "WhileStatement", "BreakStatement",
   "ContinueStatement", "ThrowStatement", "TryStatement", "CatchClause", "EmptyStatement", "FunctionDeclaration",
   "ArrowFunction", "BinaryExpression", "PrefixUnaryExpression", "PostfixUnaryExpression", "ConditionalExpression",
   "ParenthesizedExpression", "CallExpression", "PropertyAccessExpression", "ElementAccessExpression",
   "NewExpression", "TemplateExpression", "TemplateSpan", "ObjectLiteralExpression", "PropertyAssignment",
   "ShorthandPropertyAssignment", "SpreadAssignment", "ArrayLiteralExpression", "SpreadElement", "AwaitExpression",
   "TypeOfExpression", "VoidExpression", "ObjectBindingPattern", "ArrayBindingPattern", "BindingElement",
   "ComputedPropertyName", "EnumDeclaration", "EnumMember", "ModuleDeclaration", "ModuleBlock",
   -- module structure: the module records of `JsModules` resolve these (an import or export of a value)
   "ImportDeclaration", "ImportClause", "NamedImports", "ImportSpecifier", "NamespaceImport", "ExportDeclaration",
   "NamedExports", "ExportSpecifier", "NamespaceExport", "ExportKeyword", "DefaultKeyword", "ExportAssignment"]

/-- The census name of a node: a refusal, a todo, or `none` for lexical and erased syntax. -/
def censusName (t : Tree) (n : NodeRec) : Option String :=
  match permanentName t n with
  | some name => some name
  | none =>
    if n.kind == "ImportKeyword" then none  -- named by its call or by `import.meta` (see `permanentName`)
    else if n.kind == "RegularExpressionLiteral" then some "js.refused.regexp"
    else if n.kind == "Decorator" then some "js.refused.decorator"
    else if n.kind == "ExpressionWithTypeArguments" && (t.children n.id).any (fun c => c.kind == "Identifier" && t.symName c.sym == "HTMLElement") then
      some "js.refused.host-subclass"
    else
      match classOf n.kind with
      | .lexical => none
      | .erased => none
      | _ => if coveredKinds.contains n.kind then none else some (todoOf n.kind)

/-- A construct of the checked program: a named function or class declaration at the top level or in a namespace. -/
structure Construct where
  key : String
  node : NodeRec

def constructs (t : Tree) : List Construct :=
  t.nodes.toList.filterMap fun n =>
    -- an overload signature of a function that has an implementation is not a construct of its own
    if n.kind == "FunctionDeclaration" && !t.hasBody n && (t.implOf n).id != n.id then none
    else if n.kind == "FunctionDeclaration" || n.kind == "ClassDeclaration" then
      match fnKey? t n with
      | some key => some ⟨key, n⟩
      | none => none
    else none

/-- The index of the declarations of the program: `(file, start)` of a declaration to its node. -/
def declIndex (t : Tree) : Std.HashMap (Nat × Nat) Nat :=
  t.nodes.foldl (fun m n =>
    if n.kind == "FunctionDeclaration" || n.kind == "VariableDeclaration" || n.kind == "EnumDeclaration"
        || n.kind == "ClassDeclaration" || n.kind == "ModuleDeclaration"
        -- an import or export alias: the checker's symbol of an imported name declares here (JsModules.resolveAlias)
        || JsModules.isAlias n.kind then m.insert (n.file, n.start) n.id else m) {}

/-- The module constants: variable declarations of a top-level `const` statement with an initializer. -/
def moduleConsts (t : Tree) : List (NodeRec × String) :=
  t.nodes.toList.filterMap fun n =>
    if n.kind == "VariableDeclaration" then
      match t.node? n.parent with
      | some dl =>
        match t.node? dl.parent with
        | some st =>
          match t.node? st.parent with
          | some sf =>
            if dl.kind == "VariableDeclarationList" && st.kind == "VariableStatement" && sf.kind == "SourceFile" && dl.flags % 4 == 2 then
              match t.nameSym? n.id with
              | some sym => some (n, t.fileName n.file ++ ":" ++ t.symName sym)
              | none => none
            else none
          | none => none
        | none => none
      | none => none
    else none

/-- A function as the translation sees it from a call: assumed pure until a round says otherwise. -/
def calleeOf (t : Tree) (key : String) (f : NodeRec) (fl : Flags) : Callee :=
  { defId := defId key, arity := arityOf t f, isAsync := (t.children f.id).any (·.kind == "AsyncKeyword"),
    throws := fl.throws, host := fl.host }

/-- The translation of a construct: its layer-3 definition and what it used, or the refusal that stopped it. -/
def translateConstruct (c : Ctx) (cn : Construct) : Except Refusal (DefDecl × Flags) :=
  let t := c.t
  if cn.node.kind == "FunctionDeclaration" then translateFn c cn.node
  else
    let kids := t.children cn.node.id
    if kids.any (·.kind == "Decorator") then .error ⟨"js.refused.decorator", cn.node.id⟩
    else if (t.children cn.node.id).any (fun k => k.kind == "HeritageClause" && (t.children k.id).any (fun e => (t.children e.id).any (fun i => i.kind == "Identifier" && t.symName i.sym == "HTMLElement"))) then
      .error ⟨"js.refused.host-subclass", cn.node.id⟩
    else .error ⟨"js.refused.class-declaration", cn.node.id⟩

/-- The effects a function with these flags may perform. -/
def effOf (fl : Flags) : List EffId := if fl.host then [hostEff] else []

/-- One round of the translation of every construct, given what the previous round learned about the functions. -/
def round (t : Tree) (cs : List Construct) (consts : Std.HashMap Nat ConstInfo) (info : Std.HashMap Nat (Callee × Flags))
    : List (Construct × Except Refusal (DefDecl × Flags)) :=
  let decls := declIndex t
  let callees := info.fold (fun (m : Std.HashMap Nat Callee) k (v : Callee × Flags) => m.insert k v.1) {}
  cs.map fun cn =>
    let fl := (info.get? cn.node.id).map (·.2) |>.getD {}
    let c : Ctx := { t := t, eff := effOf fl, callees := callees, consts := consts, decls := decls }
    (cn, translateConstruct c cn)

/-- The translated module constants, by declaration node, in evaluation order: the modules in the order of
`JsModules.evalOrder`, a module's constants in source order. A constant is translated with the constants evaluated
before it, so a reference to a constant that is not yet evaluated (a later one, or one of a module still being
evaluated) is not in scope and is refused. -/
def constsOf (t : Tree) : List (NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) :=
  let decls := declIndex t
  let ordered := (JsModules.evalOrder t).flatMap fun f => (moduleConsts t).filter (·.1.file == f)
  (ordered.foldl (fun (acc : List (NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) × Std.HashMap Nat ConstInfo)
      (p : NodeRec × String) =>
    let c : Ctx := { t := t, decls := decls, consts := acc.2 }
    let r := translateConst c p.1
    let m' := match r with
      | .ok (_, sh, _) => acc.2.insert p.1.id { defId := defId p.2, sh := sh }
      | .error _ => acc.2
    (acc.1 ++ [(p.1, p.2, r)], m')) ([], {})).1

/-- The fixpoint of the rounds: the callable functions, with the flags of their translations. -/
def fixpoint (t : Tree) (cs : List Construct) (consts : Std.HashMap Nat ConstInfo) : List (Construct × Except Refusal DefDecl) :=
  let init : Std.HashMap Nat (Callee × Flags) :=
    cs.foldl (fun m cn => if cn.node.kind == "FunctionDeclaration" then m.insert cn.node.id (calleeOf t cn.key cn.node {}, {}) else m) {}
  let rec go (fuel : Nat) (info : Std.HashMap Nat (Callee × Flags)) : List (Construct × Except Refusal (DefDecl × Flags)) :=
    let rs := round t cs consts info
    match fuel with
    | 0 => rs
    | fuel + 1 =>
      let info' : Std.HashMap Nat (Callee × Flags) :=
        rs.foldl (fun m (p : Construct × Except Refusal (DefDecl × Flags)) =>
          match p.2 with
          | .ok (_, fl) => m.insert p.1.node.id (calleeOf t p.1.key p.1.node fl, fl)
          | .error _ => m) {}
      let same := info'.size == info.size && info'.fold (fun ok k (v : Callee × Flags) =>
        ok && match info.get? k with | some w => w.2 == v.2 | none => false) true
      if same then rs else go fuel info'
  let rs := go 12 init
  rs.map fun (p : Construct × Except Refusal (DefDecl × Flags)) =>
    (p.1, p.2.map (·.1))

/-- The `l2.up` value of a construct. -/
def upOf (c : Construct) (r : Except Refusal DefDecl) : Translation :=
  match r with
  | .ok _ => { dialect := "ts-checked", key := c.key, ups := [.defined (defId c.key) "ts-checked.function"] }
  | .error e => { dialect := "ts-checked", key := c.key, ups := [.refused "ts-checked.function" e.name] }

/-- A count table, most frequent first, ties by name. -/
def countsSorted (xs : List String) : List (String × Nat) :=
  let names := xs.eraseDups
  let pairs := names.map fun k => (k, xs.countP (· == k))
  (pairs.toArray.qsort fun (a b : String × Nat) => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)).toList

/-- The census report: node names, then one line per construct, and the coverage. -/
def report (path : String) (t : Tree) (rows : List (Construct × Except Refusal DefDecl)) : List String :=
  let names := t.nodes.toList.filterMap (censusName t)
  let nodeLines := (countsSorted names).map fun (p : String × Nat) => s!"NAME {p.2} {p.1}"
  let translated := rows.filter (fun (p : Construct × Except Refusal DefDecl) => match p.2 with | .ok _ => true | .error _ => false)
  let refused := rows.filterMap (fun (p : Construct × Except Refusal DefDecl) => match p.2 with | .ok _ => none | .error e => some (e.name))
  let fnCount := (rows.filter (fun (p : Construct × Except Refusal DefDecl) => p.1.node.kind == "FunctionDeclaration")).length
  let head := s!"CENSUS {path} files={t.files.size} nodes={t.nodes.size} constructs={rows.length} functions={fnCount} translated={translated.length} refused={refused.length}"
  let stop := (countsSorted refused).map fun (p : String × Nat) => s!"STOP {p.2} {p.1}"
  let perConstruct := rows.map fun (p : Construct × Except Refusal DefDecl) =>
    match p.2 with
    | .ok _ => s!"TRANSLATED {p.1.key}"
    | .error e => s!"REFUSED {p.1.key} {e.name} at {t.fileName p.1.node.file}:{(t.node? e.node).map (·.line) |>.getD 0}:{(t.node? e.node).map (·.col) |>.getD 0}"
  [head] ++ nodeLines ++ stop ++ perConstruct

/-- The subtree of a node, one line per node: indentation, kind, the name of its symbol and its literal value. -/
def dumpF : Nat → Tree → Nat → Nat → List String
  | 0, _, _, _ => []
  | fuel + 1, t, id, depth =>
    match t.node? id with
    | none => []
    | some n =>
      let lit := match t.literal? id with
        | some u => " \"" ++ unitsStr u ++ "\""
        | none => ""
      let nm := if n.kind == "Identifier" then " " ++ t.symName n.sym else ""
      (s!"{String.ofList (List.replicate (2 * depth) ' ')}{n.kind}{nm}{lit} #{id}") ::
        (t.children id).flatMap fun c => dumpF fuel t c.id (depth + 1)

def dump (t : Tree) (id : Nat) (depth : Nat) : List String := dumpF t.nodes.size t id depth

/-- The layer-1 location of a node as `file:line:column`. -/
def locate (t : Tree) (id : Nat) : String :=
  match t.node? id with
  | some n => s!"{t.fileName n.file}:{n.line}:{n.col}"
  | none => "?"

/-- A translation run: every construct with its translation, and the definitions of the module constants. -/
structure Run where
  rows : List (Construct × Except Refusal DefDecl)
  consts : List (DefId × DefDecl)

/-- Every construct of the program, translated (the module constants first, then the functions to a fixpoint). -/
def run (t : Tree) : Run :=
  let cr := constsOf t
  let infos : Std.HashMap Nat ConstInfo := cr.foldl (fun m (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) =>
    match p.2.2 with
    | .ok (_, sh, _) => m.insert p.1.id { defId := defId p.2.1, sh := sh }
    | .error _ => m) {}
  let defs := cr.filterMap fun (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) =>
    match p.2.2 with
    | .ok (d, _, _) => some (defId p.2.1, d)
    | .error _ => none
  { rows := fixpoint t (constructs t) infos, consts := defs }

/-- The translated definitions of a run, by definition id. -/
def defsOf (r : Run) : List (DefId × DefDecl) :=
  r.consts ++ r.rows.filterMap fun (p : Construct × Except Refusal DefDecl) =>
    match p.2 with
    | .ok d => some (defId p.1.key, d)
    | .error _ => none

/-- The `l2.up` rows: `l2.up` id, key, `defined` or `refused`, the rule, and the definition or the refusal name. -/
def upRows (rows : List (Construct × Except Refusal DefDecl)) : List String :=
  rows.map fun (p : Construct × Except Refusal DefDecl) =>
    let up := upOf p.1 p.2
    let (status, what) :=
      match up.ups with
      | [.defined d r] => ("defined", s!"{d}\t{r}")
      | [.refused r why] => ("refused", s!"{r}\t{why}")
      | _ => ("?", "?")
    s!"{(Translation.object up).1}\t{up.key}\t{status}\t{what}"

end TypeScriptPlugin.JsCensus
