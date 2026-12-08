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
  TypeScriptPlugin.Census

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

/-- The census name of a node: a refusal, a todo, or `none` for lexical and erased syntax. -/
def censusName (t : Tree) (n : NodeRec) : Option String :=
  match permanentName t n with
  | some name => some name
  | none =>
    if n.kind == "RegularExpressionLiteral" then some "js.refused.regexp"
    else if n.kind == "Decorator" then some "js.refused.decorator"
    else if n.kind == "ExpressionWithTypeArguments" && (t.children n.id).any (fun c => c.kind == "Identifier" && t.symName c.sym == "HTMLElement") then
      some "js.refused.host-subclass"
    else
      match classOf n.kind with
      | .lexical => none
      | .erased => none
      | _ => some (todoOf n.kind)

/-- A construct of the checked program: a top-level named function or class declaration. -/
structure Construct where
  key : String
  node : NodeRec

def constructs (t : Tree) : List Construct :=
  t.nodes.toList.filterMap fun n =>
    if n.kind == "FunctionDeclaration" || n.kind == "ClassDeclaration" then
      match fnKey? t n with
      | some key => some ⟨key, n⟩
      | none => none
    else none

/-- The translation of a construct: its layer-3 definition, or the refusal that stopped it. -/
def translateConstruct (t : Tree) (c : Construct) : Except Refusal DefDecl :=
  if c.node.kind == "FunctionDeclaration" then translateFn t c.node
  else
    let kids := t.children c.node.id
    if kids.any (·.kind == "Decorator") then .error ⟨"js.refused.decorator", c.node.id⟩
    else if (t.children c.node.id).any (fun k => k.kind == "HeritageClause" && (t.children k.id).any (fun e => (t.children e.id).any (fun i => i.kind == "Identifier" && t.symName i.sym == "HTMLElement"))) then
      .error ⟨"js.refused.host-subclass", c.node.id⟩
    else .error ⟨"js.refused.class-declaration", c.node.id⟩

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

/-- The layer-1 location of a node as `file:line:column`. -/
def locate (t : Tree) (id : Nat) : String :=
  match t.node? id with
  | some n => s!"{t.fileName n.file}:{n.line}:{n.col}"
  | none => "?"

/-- Every construct of the program, translated. -/
def run (t : Tree) : List (Construct × Except Refusal DefDecl) :=
  (constructs t).map fun c => (c, translateConstruct t c)

/-- The translated definitions of a run, by definition id. -/
def defsOf (rows : List (Construct × Except Refusal DefDecl)) : List (DefId × DefDecl) :=
  rows.filterMap fun (p : Construct × Except Refusal DefDecl) =>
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
