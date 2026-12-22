import TypeScriptPlugin.JsTranslate
import TypeScriptPlugin.JsClasses
import TypeScriptPlugin.JsAmbient
import Noema.Layer2.Contract
import Noema.Layer2.Blockers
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
  -- a computed specifier is the open case. The keyword itself is named with the call (see `permanentName`).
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
  | "MetaProperty" => if isNewTarget t n then none else some "js.refused.import-meta"
  -- An expression default is a cell initializer. The CommonJS form is outside this module model.
  | "ExportAssignment" =>
    if JsModules.defaultExpression t n then none else some "js.refused.export-equals"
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
    | [_, m] =>
      -- `Date.parse` is translated (WG-6651): a text outside the ISO forms is the runtime refusal `js.refused.date-parse-non-iso`
      if m.kind == "Identifier" && t.symName m.sym == "toLocaleString" then some "js.refused.locale"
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

/-- A construct of the checked program: a named function or class declaration at the top level or in a namespace. -/
structure Construct where
  key : String
  node : NodeRec
  deriving BEq

def constructs (t : Tree) : List Construct :=
  t.nodes.toList.filterMap fun n =>
    -- an overload signature of a function that has an implementation is not a construct of its own
    if n.kind == "FunctionDeclaration" && !t.hasBody n && (t.implOf n).id != n.id then none
    -- an ambient declaration (`declare`, a declaration file) declares a binding of the host (WG-6643), not a construct
    else if (n.kind == "FunctionDeclaration" || n.kind == "ClassDeclaration") && JsClasses.isAmbient t n then none
    else if n.kind == "FunctionDeclaration" || n.kind == "ClassDeclaration" then
      match fnKey? t n with
      | some key => some ⟨key, n⟩
      -- a class declared inside a function body is a construct of its own, keyed by its node (its methods are
      -- translated as its members, with a runtime lexical environment)
      | none =>
        if n.kind == "ClassDeclaration" then some ⟨t.fileName n.file ++ ":class#" ++ toString n.id, n⟩
        -- a function declared inside a function body (a generator too) is a construct of its own, as a module function
        -- (one that captures bindings of the functions around it is a closure instead: `JsTree.closureFnDecls`)
        else if n.kind == "FunctionDeclaration" && (t.node? n.parent).any (·.kind != "SourceFile") && !t.closureFns.contains n.id then
          some ⟨t.fileName n.file ++ ":fn#" ++ toString n.id, n⟩
        else none
    else none

/-- The index of the declarations of the program: `(file, start)` of a declaration to its node. -/
def declIndex (t : Tree) : Std.HashMap (Nat × Nat) Nat :=
  match t.indexes.semantics with
  | some ix => ix.get.byLocation
  | none => t.nodes.foldl (fun m n =>
      if bindingKind n.kind then m.insert (n.file, n.start) n.id else m) {}

/-- The names of the namespaces around a node (outermost first, joined by `.`), when every enclosing declaration up to the
source file is a namespace; `none` when something else (a function, a class) encloses it. -/
def nsPathF : Nat → Tree → Nat → Option String
  | 0, _, _ => none
  | fuel + 1, t, id =>
    match t.node? id with
    | none => none
    | some n =>
      if n.kind == "SourceFile" then some ""
      else if n.kind == "ModuleBlock" then nsPathF fuel t n.parent
      else if n.kind == "ModuleDeclaration" then
        match nsPathF fuel t n.parent, (t.children n.id).find? (·.kind == "Identifier") with
        | some outer, some nm => some (outer ++ t.symName nm.sym ++ ".")
        | _, _ => none
      else none

/-- Destructuring can call getters or iterators even when no bound name
is ever read. A pattern cannot be silently omitted or mistaken for its RHS. -/
private def patternDeclaration (t : Tree) (d : NodeRec) : Bool :=
  d.kind == "VariableDeclaration" && (t.children d.id).head?.any fun n =>
    n.kind == "ObjectBindingPattern" || n.kind == "ArrayBindingPattern"

/-- The module constants: variable declarations of a top-level `const` statement with an initializer, or of one directly in
a namespace (its key is qualified by the namespaces around it). -/
def moduleConsts (t : Tree) : List (NodeRec × String) :=
  t.nodes.toList.filterMap fun n =>
    if n.kind == "VariableDeclaration" then
      match t.node? n.parent with
      | some dl =>
        match t.node? dl.parent with
        | some st =>
          match nsPathF t.nodes.size t st.parent with
          | some ns =>
            if dl.kind == "VariableDeclarationList" && st.kind == "VariableStatement" && dl.flags % 4 == 2 && !patternDeclaration t n then
              match t.nameSym? n.id with
              | some sym => some (n, t.fileName n.file ++ ":" ++ ns ++ t.symName sym)
              | none => none
            else none
          | none => none
        | none => none
      | none => none
    else none

/-- A function as the translation sees it from a call: assumed pure until a round says otherwise. -/
def calleeOf (t : Tree) (key : String) (f : NodeRec) (fl : Flags) : Callee :=
  { defId := if declarationReceiver t f then unboundId key else defId key, arity := arityOf t f, isAsync := (t.children f.id).any (·.kind == "AsyncKeyword"),
    throws := fl.throws, host := fl.host, heap := fl.heap, restParam := hasRestParam t f }

/-- The members of the classes of the table as constructs: each method, accessor and static method, each explicit
constructor (`<class>#init`), and the decorator application of a decorated class (`<class>#dec`, its node the class's
first decorator node). -/
def memberConstructs (tb : JsClasses.Table) : List Construct :=
  tb.classes.toList.flatMap fun cls =>
    (cls.members.filter (fun m => m.kind != .field || m.isStatic)).map (fun m => ({ key := m.construct, node := m.node } : Construct)) ++
      (match cls.ctor with | some ct => [({ key := cls.key ++ "#init", node := ct } : Construct)] | none => []) ++
      (match cls.decNode with | some dn => [({ key := cls.key ++ "#dec", node := dn } : Construct)] | none => [])

/-- The closures of the program (arrow functions and function expressions) as constructs: each is lifted to a definition
taking its captured values, its parameters and the heap, and called through `js.heap.invoke`. -/
def closureConstructs (t : Tree) : List Construct :=
  t.nodes.toList.filterMap fun n => if isClosureT t n then some ({ key := closureKey n, node := n } : Construct) else none

/-- The place of a piece of module evaluation: its module and its offset (WG-6979 S2: judged against each
entry's evaluation order in `tdzName`, not the single global rank). -/
def pieceKeyOf (_t : Tree) (n : NodeRec) : Option (Nat × Nat) :=
  some (n.file, n.start)

/-- The expression of a class's `extends` clause. -/
def extendsExpr? (t : Tree) (cls : NodeRec) : Option NodeRec :=
  match (t.children cls.id).find? fun k => k.kind == "HeritageClause" && t.startUnit? k == some (UInt16.ofNat 101) with
  | some h =>
    match t.children h.id with
    | [e] => (t.children e.id).head?
    | _ => none
  | none => none

/-- Whether the class, or an ancestor in the table, extends a class imported from another program of the ingest
(`fromOtherProgram`, WG-6752). -/
def otherBaseDeep (c : Ctx) : Nat → JsClasses.ClassInfo → Bool
  | 0, _ => false
  | fuel + 1, k =>
    if k.extendsOther then (extendsExpr? c.t k.node).any (fromOtherProgram c)
    else match k.super?.bind c.cls.get? with
      | some s => otherBaseDeep c fuel s
      | none => false

/-- The name a class that is not carried is refused under: its base (or an ancestor's) is a class of another program
of the ingest (`js.refused.base-in-other-program`, which linking the programs would translate), something else outside
the table (`js.refused.class-extends`), or the class itself is not carried (`js.refused.class-declaration`). -/
def unusableClassName (c : Ctx) (cls : JsClasses.ClassInfo) : String :=
  if JsClasses.extendsOtherDeep c.cls 64 cls then
    if otherBaseDeep c 64 cls then "js.refused.base-in-other-program" else "js.refused.class-extends"
  else "js.refused.class-declaration"

/-- The translation binds a namespace's functions and literal constants directly.
Its emitted IIFE has no model for an executable statement, a mutable binding
or an arbitrary initializer. Keep the first such site as a failed evaluation
piece, including when no caller uses the namespace. -/
private def namespaceIssue? (t : Tree) (n : NodeRec) : Option NodeRec := do
  guard (n.kind == "ModuleDeclaration" && !JsClasses.isAmbient t n &&
    ![".d.mts", ".d.cts"].any ((t.fileName n.file).endsWith ·))
  let some block := t.childOfKind? n.id "ModuleBlock" | return n
  let simple (d : NodeRec) : Bool :=
    match valueKids t d.id with
    | [name, init] => name.kind == "Identifier" &&
        ["NumericLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral", "TrueKeyword",
         "FalseKeyword", "NullKeyword", "BigIntLiteral"].contains init.kind
    | _ => false
  (t.children block.id).find? fun s =>
    if ["FunctionDeclaration", "TypeAliasDeclaration", "InterfaceDeclaration", "EmptyStatement"].contains s.kind ||
        JsClasses.isAmbient t s then false
    else if s.kind == "VariableStatement" then
      !(t.childOfKind? s.id "VariableDeclarationList").any fun dl =>
        dl.flags % 4 == 2 && (t.children dl.id).all simple
    else true

/-- The translation of a construct: its layer-3 definition and what it used, or the refusal that stopped it. -/
def translateConstructR (c : Ctx) (cn : Construct) : Except Refusal (DefDecl × Flags) × Reads :=
  let t := c.t
  match cn.node.kind with
  | "ModuleDeclaration" =>
    let site := (namespaceIssue? t cn.node).getD cn.node
    (.error { name := "js.refused.namespace-initializer", node := site.id }, #[])
  | "FunctionDeclaration" =>
    -- a function declaration of a function body that captures bindings around it is a closure (`JsTree.closureFnDecls`)
    if t.closureFns.contains cn.node.id then (translateClosure { c with heap := true } cn.node).runR
    else translateFnR c cn.node
  | "ArrowFunction" | "FunctionExpression" =>
    (translateClosure { c with heap := true } cn.node).runR
  | "Decorator" =>
    -- the decorator-application construct of the enclosing class (`<class>#dec`, WG-6980)
    match JsClasses.enclosing t c.cls cn.node.id with
    | some cls =>
      -- A local class's application is called by its declaration statement with
      -- its fresh constructor. Only module-level applications run at module start.
      if cls.usable then (translateClassDec c cls).runR
      else if let some (reason, loc) := cls.unsupported then (.error ⟨reason, loc, none, none⟩, #[])
      else (.error ⟨(unusableClassName c cls), cls.node.id, none, none⟩, #[])
    | none => (.error ⟨"js.refused.decorator", cn.node.id, none, none⟩, #[])
  | "ClassDeclaration" =>
    if !((c.cls.byNode? cn.node.id).any (·.hostBase.isSome)) &&
        (t.children cn.node.id).any (fun k => k.kind == "HeritageClause" && t.startUnit? k == some (UInt16.ofNat 101) && (t.children k.id).any (fun e => (t.children e.id).any (fun i => hostish c [] i))) then
      -- a class that extends a host class (WG-6643): its instances are made by the host's constructor. Only the `extends`
      -- clause makes a base class: an `implements` clause names a type only and is erased (WG-6752)
      (.error ⟨"js.refused.host-subclass", cn.node.id, none, none⟩, #[])
    else
      match c.cls.byNode? cn.node.id with
      | some cls =>
        match cls.unsupported with
        | some (nm, node) => (.error ⟨nm, node, none, none⟩, #[])
        | none =>
          if cls.usable then (translateClassCtor c cls).runR
          else (.error ⟨(unusableClassName c cls), cn.node.id, none, none⟩, #[])
      | none => (.error ⟨"js.refused.class-declaration", cn.node.id, none, none⟩, #[])
  | "VariableDeclaration" | "ExportAssignment" =>
    if patternDeclaration t cn.node then
      (.error { name := "js.refused.module-binding-pattern", node := cn.node.id }, #[])
    else translateCellInitR { c with pieceKey := pieceKeyOf t cn.node } cn.node
  | k =>
    if isObjMember t cn.node then
      -- a method or an accessor of an object literal: a closure of the literal
      (translateClosure { c with heap := true } cn.node).runR
    else
    if moduleStmtKinds.contains k && (t.node? cn.node.parent).any (·.kind == "SourceFile") then
      translateModuleStmtR { c with pieceKey := pieceKeyOf t cn.node } cn.node
    else
    -- a member of a class of the table
    match JsClasses.enclosing t c.cls cn.node.id with
    | some cls =>
      if !cls.usable then (.error ⟨(cls.unsupported.map (·.1)).getD (unusableClassName c cls), cn.node.id, none, none⟩, #[])
      else
        let isCtor := cls.ctor.any (·.id == cn.node.id)
        let isStatic := (cls.members.find? (·.node.id == cn.node.id)).any (·.isStatic)
        -- Only module-owned static pieces run at this source position.
        -- Local classes execute at their declaration on each invocation.
        let piece := if !cls.isLocal && isStatic &&
            (cn.node.kind == "PropertyDeclaration" || cn.node.kind == "ClassStaticBlockDeclaration")
          then pieceKeyOf t cn.node else none
        let memberCtx := { c with heap := true, pieceKey := piece }
        if cn.node.kind == "PropertyDeclaration" then (translateStaticField memberCtx cls cn.node).runR
        else (translateFnBody memberCtx cn.node (some (!isStatic)) (if isCtor then some cls else none)).runR
    | none => (.error ⟨"js.refused.class-declaration", cn.node.id, none, none⟩, #[])

/-- The translation of a construct, without what it looked up. -/
def translateConstruct (c : Ctx) (cn : Construct) : Except Refusal (DefDecl × Flags) := (translateConstructR c cn).1

/-- The effects a function with these flags may perform. -/
def effOf (fl : Flags) : List EffId := if fl.host then [hostEff] else []

/-! ### Probes (WG-6711)

The translation is pure; a probe lets the shell time its phases without a second copy of the code. `run` uses the pure
probe (`Probe.none`, the identity in `Id`); `noema-ts` passes one that records a telemetry span per phase, per
construct of the first round and per row of the first settling pass, with the attributes given. -/

/-- An attribute of a timed piece: a string or a number. -/
inductive AttrV where
  | s (v : String)
  | n (v : Nat)

/-- Runs a pure piece of the translation, named and with attributes; the result is the piece's value. -/
private def sameOutcome (same : α → α → Bool) : Except Refusal α → Except Refusal α → Bool
  | .ok a, .ok b => same a b
  | .error a, .error b => a == b
  | _, _ => false

private def sameRound (a b : List (Construct × Except Refusal (DefDecl × Flags))) : Bool :=
  a.isEqv b fun x y => x.1 == y.1 &&
    sameOutcome (fun l r => decide (l.1 = r.1) && l.2 == r.2) x.2 y.2

structure Probe (m : Type → Type) where
  fullRounds : Bool := false
  span : {α : Type} → String → (Unit → List (String × AttrV)) → (Unit → α) → m α

/-- The probe of the pure translation: no timing. -/
def Probe.none : Probe Id := { span := fun _ _ f => f () }

/-- The attributes of a construct: its key, kind, file and source length. -/
def constructAttrs (t : Tree) (cn : Construct) : List (String × AttrV) :=
  [("key", .s cn.key), ("kind", .s cn.node.kind), ("file", .s (t.fileName cn.node.file)),
   ("chars", .n (cn.node.stop - cn.node.start)), ("line", .n cn.node.line)]

/-- One round of the translation: the shared context once, then each construct; with a probe, each construct is its own
piece when `each` (the first round). -/
def roundM {m : Type → Type} [Monad m] (P : Probe m) (each : Bool) (t : Tree) (cs : List Construct)
    (consts : Std.HashMap Nat ConstInfo) (tb : JsClasses.Table) (boxed : Std.HashSet Nat) (info : Std.HashMap Nat (Callee × Flags))
    (decls : Std.HashMap (Nat × Nat) Nat) (hb : JsHost.Boundary)
    : m (List ((Construct × Except Refusal (DefDecl × Flags)) × Reads)) := do
  let reach ← P.span "js.round.hostReach" (fun _ => []) fun _ =>
    JsHost.Reach.of t hb (info.fold (fun (acc : List Nat) k (v : Callee × Flags) => if v.2.host then k :: acc else acc) [])
  -- the callees a call can name by declaration: a function declaration that is a closure (`JsTree.closureFnDecls`) is
  -- not one, its binding is a local the call reads (its row stays in `info`, keyed by node like every closure)
  let callees := info.fold (fun (m : Std.HashMap Nat Callee) k (v : Callee × Flags) =>
    if t.closureFns.contains k then m else m.insert k v.1) {}
  let one (cn : Construct) : (Construct × Except Refusal (DefDecl × Flags)) × Reads :=
    let fl := (info.get? cn.node.id).map (·.2) |>.getD {}
    let c : Ctx := { t := t, eff := effOf fl, callees := callees, consts := consts, decls := decls, heap := fl.heap, cls := tb, boxed := boxed,
                     hostB := hb, reach := reach, closureBody := info.contains }
    let (r, reads) := translateConstructR c cn
    ((cn, r), reads)
  if each then cs.mapM fun cn => P.span "js.translate.construct" (fun _ => constructAttrs t cn) fun _ => one cn
  else P.span "js.round.translate" (fun _ => [("constructs", .n cs.length)]) fun _ => cs.map one

/-- Top-level statements that run when a module is evaluated, in files that are not declaration files. -/
def moduleStmts (t : Tree) : List NodeRec :=
  t.nodes.toList.filter fun n =>
    if patternDeclaration t n then
      (t.node? n.parent).any fun dl => dl.kind == "VariableDeclarationList" &&
        (t.node? dl.parent).any fun st => st.kind == "VariableStatement" &&
          (t.node? st.parent).any (·.kind == "SourceFile") && !JsClasses.isAmbient t n
    else (moduleStmtKinds.contains n.kind || n.kind == "ModuleDeclaration") &&
    (t.node? n.parent).any (·.kind == "SourceFile") &&
    (if n.kind == "ModuleDeclaration" then (namespaceIssue? t n).isSome else !JsClasses.isAmbient t n)

/-- Derivations shared across one tree's passes. All depend on the actual
immutable tree, never its path, node count or a revision counter. Dynamic
callee data and checks that change between rounds stay outside this record. -/
structure TreeAnalysis (t : Tree) where
  boundary : Analysis t JsHost.Boundary.of := Analysis.share t JsHost.Boundary.of
  declarations : Analysis t declIndex := Analysis.share t declIndex
  definitions : Analysis t constructs := Analysis.share t constructs
  order : Analysis t JsModules.evalOrder := Analysis.share t JsModules.evalOrder
  statements : Analysis t moduleStmts := Analysis.share t moduleStmts

/-- The translated module constants, by declaration node, in evaluation order: the modules in the order of
`JsModules.evalOrder`, a module's constants in source order. A constant is translated with the constants evaluated
before it, so a reference to a constant that is not yet evaluated (a later one, or one of a module still being
evaluated) is not in scope and is refused. -/
def constsOf (t : Tree) (excl : List Nat := []) (a : TreeAnalysis t := {}) (fresh := false) :
    List (NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) :=
  let decls := a.declarations.read fresh
  let hostB := a.boundary.read fresh
  -- the constants grouped by file once, in source order (WG-6731: scanning every node once per file was quadratic)
  let exclS : Std.HashSet Nat := excl.foldl (fun s i => s.insert i) {}
  let byFile : Std.HashMap Nat (Array (NodeRec × String)) := (moduleConsts t).foldl (fun m p =>
    if exclS.contains p.1.id then m else m.insert p.1.file ((m.getD p.1.file #[]).push p)) {}
  let ordered := (a.order.read fresh).flatMap fun f => (byFile.getD f #[]).toList
  (ordered.foldl (fun (acc : Array (NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) × Std.HashMap Nat ConstInfo)
      (p : NodeRec × String) =>
    let c : Ctx := { t := t, decls := decls, consts := acc.2, hostB }
    let r := translateConst c p.1
    let m' := match r with
      | .ok (_, sh, _) => acc.2.insert p.1.id { defId := defId p.2, sh := sh }
      | .error _ => acc.2
    (acc.1.push (p.1, p.2, r), m')) (#[], {})).1.toList

/-! ### Mutable module bindings (WG-6636) -/

/-- The declarations of the program whose object is changed in place somewhere (`x.k = v`, `x[i] = v`, `x.push(v)`): the
roots of those writes, resolved to their declaration (an import is followed to the binding it names). -/
def mutatedDecls (t : Tree) (a : TreeAnalysis t := {}) (fresh := false) : List Nat :=
  let c : Ctx := { t := t, decls := a.declarations.read fresh }
  (t.nodes.toList.filter (·.kind == "SourceFile")).flatMap (fun sf =>
    -- A default expression observes its operands at its evaluation point. Even a const
    -- must retain its TDZ and object identity when snapshotted into another binding.
    let observed := ((t.children sf.id).filter (JsModules.defaultExpression t)).flatMap fun s =>
      (descendants t s.id).filter (·.kind == "Identifier")
    (mutatedInPlace t sf.id ++ observed).filterMap fun r => (declOf c r).map (·.id)) |>.eraseDups

/-- The top-level variable declarations of the modules that are cells of the starting heap, in module evaluation order
and, within a module, in source order, with their keys. A `let` or `var`; a `const` whose object is changed in place
(`excl`) or whose initialiser is not a pure constant (`cr` refused it: it needs the heap, a host or a thrown completion, or is a form the
constant translation does not carry). A constant that stays refused keeps the behaviour of a refused constant: a table
read from its literal still translates. A binding of a pattern, an ambient declaration and a
declaration of a namespace are not. -/
def moduleCellDecls (t : Tree) (excl : List Nat) (cr : List (NodeRec × String × Except Refusal (DefDecl × Sh × Flags)))
    (a : TreeAnalysis t := {}) (fresh := false) :
    List (NodeRec × String) :=
  -- sets and a per-file grouping, built once (WG-6731): list lookups and a scan of every node per file were quadratic
  let exclS : Std.HashSet Nat := excl.foldl (fun s i => s.insert i) {}
  -- the first row of each constant, as `cr.find?` would find it: is it refused?
  let crRefused : Std.HashMap Nat Bool := cr.foldl (fun m p =>
    if m.contains p.1.id then m else m.insert p.1.id (match p.2.2 with | .error _ => true | .ok _ => false)) {}
  let varsByFile : Std.HashMap Nat (Array NodeRec) := t.nodes.foldl (fun m n =>
    if n.kind == "VariableDeclaration" || JsModules.defaultExpression t n then
      m.insert n.file ((m.getD n.file #[]).push n) else m) {}
  let isCell (n : NodeRec) : Bool :=
    if n.kind == "ExportAssignment" then
      (t.node? n.parent).any (·.kind == "SourceFile") && !JsClasses.isAmbient t n
    else
    match t.node? n.parent with
    | some dl =>
      match t.node? dl.parent with
      | some st =>
        dl.kind == "VariableDeclarationList" && st.kind == "VariableStatement" &&
          (t.node? st.parent).any (·.kind == "SourceFile") && !JsClasses.isAmbient t n &&
          !patternDeclaration t n && (t.children n.id).any (·.kind == "Identifier") && (t.nameSym? n.id).isSome &&
          (if dl.flags % 4 == 2 then
            exclS.contains n.id || (crRefused.getD n.id false)
           else true)
      | none => false
    | none => false
  (a.order.read fresh).flatMap fun f =>
    ((varsByFile.getD f #[]).toList.filter isCell).filterMap fun n =>
      if n.kind == "ExportAssignment" then some (n, t.fileName n.file ++ ":*default*#cell")
      else (t.nameSym? n.id).map fun sym => (n, t.fileName n.file ++ ":" ++ t.symName sym ++ "#cell")

/-- The files reachable from a file through imports and re-exports, the file included. -/
def reachFiles (t : Tree) (f : Nat) : List Nat :=
  -- `seen` as a set beside the list (WG-6731): a list lookup per step was quadratic in the closure
  let rec go : Nat → List Nat → List Nat × Std.HashSet Nat → List Nat
    | 0, _, (seen, _) => seen
    | _, [], (seen, _) => seen
    | fuel + 1, g :: rest, (seen, set) =>
      if set.contains g then go fuel rest (seen, set)
      else
        let deps := match t.sfOf.get? g with
          | some sf => JsModules.requested t sf
          | none => []
        go fuel (deps ++ rest) (g :: seen, set.insert g)
  go (t.nodes.size + t.files.size + 10) [f] ([], {})

/-- In a runtime import cycle a hoisted function can observe even a literal
`const` before its declaration executes. Check the retained graph before
folding constants, including self-imports. An erased edge cannot form a cycle. -/
private def cyclicFiles (t : Tree) (reach : Std.HashMap Nat (List Nat)) : Std.HashSet Nat :=
  t.sfOf.fold (fun (set : Std.HashSet Nat) f sf =>
    if (JsModules.requested t sf).any (fun dep => (reach.getD dep []).contains f) then set.insert f else set) {}

private def cyclicConsts (t : Tree) (cyclic : Std.HashSet Nat) : List Nat :=
  if cyclic.isEmpty then [] else
    (moduleConsts t).filterMap fun (d, _) => do
      guard (cyclic.contains d.file)
      let dl ← t.node? d.parent
      let st ← t.node? dl.parent
      guard ((t.node? st.parent).any (·.kind == "SourceFile"))
      return d.id

/-- The pieces of module evaluation that are constructs: the initialisers of the cells and the top-level statements. -/
def initConstructs (t : Tree) (cells : List (NodeRec × String)) (needInit : NodeRec → Bool)
    (a : TreeAnalysis t := {}) (fresh := false) : List Construct :=
  (cells.filter fun p => needInit p.1).map (fun p => ({ key := p.2, node := p.1 } : Construct)) ++
    (a.statements.read fresh).map fun n => ({ key := t.fileName n.file ++ ":#stmt" ++ toString n.start, node := n } : Construct)

/-- Distinguish primitive *results* from effect-free evaluation. A call, an
object asserted to be a string, or a typed identifier is never evidence. Even
a comparison can invoke user code, but on success its result has no aliases. -/
private def primitiveResult (t : Tree) : Nat → NodeRec → Bool
  | 0, _ => false
  | fuel + 1, n =>
    match n.kind with
    | "NumericLiteral" | "BigIntLiteral" | "StringLiteral" | "NoSubstitutionTemplateLiteral"
    | "NullKeyword" | "TrueKeyword" | "FalseKeyword" | "TemplateExpression"
    | "TypeOfExpression" | "VoidExpression" | "DeleteExpression"
    | "PrefixUnaryExpression" | "PostfixUnaryExpression" => true
    | "BinaryExpression" =>
      match t.children n.id with
      | [_, op, _] =>
        ["PlusToken", "MinusToken", "AsteriskToken", "AsteriskAsteriskToken", "SlashToken",
         "PercentToken", "AmpersandToken", "BarToken", "CaretToken", "LessThanLessThanToken",
         "GreaterThanGreaterThanToken", "GreaterThanGreaterThanGreaterThanToken",
         "LessThanToken", "GreaterThanToken", "LessThanEqualsToken", "GreaterThanEqualsToken",
         "EqualsEqualsToken", "EqualsEqualsEqualsToken", "ExclamationEqualsToken",
         "ExclamationEqualsEqualsToken", "InKeyword", "InstanceOfKeyword"].contains op.kind
      | _ => false
    | "ConditionalExpression" =>
      match t.children n.id with
      | [_, _, x, _, y] => primitiveResult t fuel x && primitiveResult t fuel y
      | _ => false
    | k =>
      if k == "ParenthesizedExpression" || wrapperKinds.contains k then
        match valueKids t n.id with
        | [inner] => primitiveResult t fuel inner
        | _ => false
      else false

private def fixedPrimitiveCell (t : Tree) (d : NodeRec) : Bool :=
  match d.kind, valueKids t d.id with
  | "VariableDeclaration", [name, init] =>
    name.kind == "Identifier" && (t.node? d.parent).any (·.flags % 4 == 2) && primitiveResult t 64 init
  | "ExportAssignment", [init] => primitiveResult t 64 init
  | _, _ => false

/-- A direct assignment to a local lexical slot with a literal RHS cannot
invoke a getter, proxy or conversion, nor mutate the previous referent. A
property write, compound operation, imported binding or shadow fails closed. -/
private def isolatedWrite (t : Tree) (decls : Std.HashMap (Nat × Nat) Nat)
    (cells : Std.HashSet Nat) (n : NodeRec) : Option Nat := do
  guard (n.kind == "ExpressionStatement")
  let [e] := t.children n.id | none
  guard (e.kind == "BinaryExpression")
  let [lhs, op, rhs] := t.children e.id | none
  guard (lhs.kind == "Identifier" && op.kind == "EqualsToken" &&
    ["NumericLiteral", "BigIntLiteral", "StringLiteral", "NoSubstitutionTemplateLiteral",
     "NullKeyword", "TrueKeyword", "FalseKeyword"].contains rhs.kind)
  let d ← declOf { t, decls } lhs
  guard (cells.contains d.id && d.file == n.file && t.nameSym? d.id == some lhs.sym &&
    d.stop ≤ n.start && (t.node? d.parent).any (·.flags % 4 == 1))
  return d.id

/-- Whether a node can change state other than its own binding. Property
reads and spreads can execute getters or iterator code. -/
def effectfulNode (t : Tree) (id : Nat) : Bool :=
  (descendants t id).any fun n =>
    match n.kind with
    | "CallExpression" | "NewExpression" | "PrefixUnaryExpression" | "PostfixUnaryExpression" | "TaggedTemplateExpression"
    | "AwaitExpression" | "DeleteExpression" | "YieldExpression"
    | "PropertyAccessExpression" | "ElementAccessExpression" | "SpreadElement" | "SpreadAssignment" => true
    | "BinaryExpression" =>
      match t.children n.id with
      | [_, op, _] => assignOps.contains op.kind
      | _ => false
    | _ => false

/-- Whether a construct is a piece of module evaluation (a cell initialiser or a top-level statement). -/
def isInitNode (n : NodeRec) : Bool :=
  n.kind == "VariableDeclaration" || n.kind == "ExportAssignment" || n.kind == "ModuleDeclaration" ||
    moduleStmtKinds.contains n.kind

/-- The functions and pieces whose translation changed between two rounds: a different outcome (translated or refused)
or different flags. -/
def changedIds (old new : Std.HashMap Nat (Callee × Flags)) : Std.HashSet Nat :=
  let s := new.fold (fun (s : Std.HashSet Nat) k (v : Callee × Flags) =>
    match old.get? k with
    | some w => if w == v then s else s.insert k
    | none => s.insert k) {}
  old.fold (fun (s : Std.HashSet Nat) k _ => if new.contains k then s else s.insert k) s

/-- After a deterministic transition, `inputs` contains the inputs so far in
order, including the round just executed. If its successor was seen before,
return the period and the input of the last scheduled round. Never infer
convergence from a cycle. The caller must still execute that last round. -/
private def cyclePhase? {α : Type} (same : α → α → Bool) (inputs : Array α)
    (next : α) (remaining : Nat) : Option (Nat × α) := do
  guard (remaining > 1)
  let start ← inputs.findIdx? (same next)
  let period := inputs.size - start
  let target ← inputs[start + (remaining - 1) % period]?
  return (period, target)

-- Transient prefix, fixed cycle, alternating and longer cycles with different
-- final phases. No early decision before the first exact repeat.
#guard cyclePhase? (· == ·) #[0,1,2] 3 10 == none
#guard cyclePhase? (· == ·) #[0,1,2] 2 10 == some (1,2)
#guard cyclePhase? (· == ·) #[0,1,2] 1 10 == some (2,2)
#guard cyclePhase? (· == ·) #[0,1,2] 1 9 == some (2,1)
#guard cyclePhase? (· == ·) #[0,1,2,3] 1 8 == some (3,2)
#guard cyclePhase? (· == ·) #[0,1] 0 1 == none

private abbrev RoundInfo := Std.HashMap Nat (Callee × Flags)

private structure SweepInput where
  before : RoundInfo
  after : RoundInfo
  reads : Std.HashMap Nat Reads

/-- The initial callee can have a different heap convention from the assumed
flags. Compare both, including all callee fields, for cycle detection. -/
private def sameState (a b : RoundInfo) : Bool :=
  a.size == b.size && a.fold (fun ok k v => ok && b.get? k == some v) true

/-- An implicit constructor inlines its fields into its caller, recursively.
An explicit constructor is a call boundary, recorded by calleeR. Bound a
malformed cycle by the number of entries in the immutable class table. -/
private def inheritedScopes (tb : JsClasses.Table) : Nat → JsClasses.ClassInfo → List NodeRec
  | 0, _ => []
  | fuel + 1, cls =>
    match cls.super?.bind tb.get? with
    | some parent => if parent.ctor.isSome then [] else parent.node :: inheritedScopes tb fuel parent
    | none => []

/-- Constructors bind fields and decorators apply to members across the
enclosing class. A lifted arrow can run super() on its constructor's behalf.
Track the same scope for names, declarations and module cells. Dynamic
reads, the definition and diagnostics still belong to the one construct. -/
private def readScopes (t : Tree) (tb : JsClasses.Table) (n : NodeRec) : List NodeRec :=
  if n.kind == "ClassDeclaration" then
    match tb.byNode? n.id with
    | some cls => if cls.ctor.isSome then [n] else n :: inheritedScopes tb tb.classes.size cls
    | none => [n]
  else if n.kind == "Constructor" || n.kind == "Decorator" ||
      (isClosureT t n && (descendants t n.id).any (·.kind == "SuperKeyword")) then
    match JsClasses.enclosing t tb n.id with
    | some cls => if n.kind == "Decorator" then [cls.node]
                  else cls.node :: inheritedScopes tb tb.classes.size cls
    | none => [n]
  else [n]

/-- A cell's usability depends on every piece of evaluation the table
consults, including decorator applications represented by other nodes. -/
private def initializerIds (tb : JsClasses.Table) (cs : List Construct) : Std.HashSet Nat :=
  tb.inits.foldl (fun s it => s.insert it.node)
    (cs.foldl (fun (s : Std.HashSet Nat) cn => if isInitNode cn.node then s.insert cn.node.id else s) {})

/-- The fixpoint of the rounds: the callable functions, with the flags of their translations.

The first round translates every construct. A later round re-translates only the constructs a change of the previous
round can reach (WG-6735, WG-6741): those that looked up a function or piece whose outcome or flags changed. A
translation records the callee entries it reads as it runs (`Reads`, kept through a refusal), and `js.fixpoint.deps`
adds what pure analyses of its nodes read without recording: its own nodes, the declarations its identifiers name, and
the class, constructor and members of a class among them. Also redone: those that name a property or symbol whose host
reach changed, readers of the global escape or nonempty-set flags when those flags change, and every reader of a
module cell when a piece of module evaluation was translated or refused. The other
constructs keep their translation. The host boundary and the declaration index are built once.

The round that reaches the fixpoint is then repeated in full, and that full round is the result. When it does not
reproduce the same outcomes and flags, a dependency was missed: `js.fixpoint.missed` is recorded and the rounds start
again in full from the beginning, as before WG-6735, so the result is always that of the full rounds. The span names
how many constructs differed and the first of them, which points at the lookup that went unrecorded.

Each round records what changed (`js.fixpoint.changed`: the count, and the first constructs with their flags before and
after and the refusal that removed one). A fixpoint not reached within the round limit is not used as one (WG-6745): the
rounds in full decide, and a construct still changing at the limit is refused (`js.refused.fixpoint-limit`). -/
def fixpointM {m : Type → Type} [Monad m] (P : Probe m) (t : Tree) (cs : List Construct) (consts : Std.HashMap Nat ConstInfo)
    (tb : JsClasses.Table) (boxed : Std.HashSet Nat) (a : TreeAnalysis t := {}) :
    m (List (Construct × Except Refusal DefDecl)) := do
  let t ← P.span "js.fixpoint.syntax" (fun _ => [("roots", .n cs.length)]) fun _ =>
    if P.fullRounds then t else indexWalks t (cs.map fun cn => cn.node.id)
  let init : Std.HashMap Nat (Callee × Flags) ←
    P.span "js.fixpoint.init" (fun _ => []) fun _ =>
      cs.foldl (fun m cn => m.insert cn.node.id (calleeOf t cn.key cn.node {}, if cn.node.kind == "FunctionDeclaration" && !t.closureFns.contains cn.node.id then {} else { heap := true })) {}
  -- what does not change between rounds, once
  let decls ← P.span "js.fixpoint.declIndex" (fun _ => []) fun _ => a.declarations.read P.fullRounds
  let hb ← P.span "js.fixpoint.hostBoundary" (fun _ => []) fun _ => a.boundary.read P.fullRounds
  let initIds := initializerIds tb cs
  let scopeNodes (roots : List NodeRec) : List NodeRec :=
    match roots with
    | [root] => root :: descendants t root.id
    | roots => roots.flatMap fun root => root :: descendants t root.id
  let csA := cs.toArray
  -- Share only roots. Descendant walks are indexed on t, so an inherited
  -- class subtree need not be retained once for each of its subclasses.
  -- The cold evaluator recomputes the roots for each scan.
  let scopes := Analysis.share csA (fun xs => xs.map fun cn => (cn, readScopes t tb cn.node))
  let infoOf (rs : List (Construct × Except Refusal (DefDecl × Flags))) : Std.HashMap Nat (Callee × Flags) :=
    rs.foldl (fun m (p : Construct × Except Refusal (DefDecl × Flags)) =>
      match p.2 with
      | .ok (_, fl) => m.insert p.1.node.id (calleeOf t p.1.key p.1.node fl, fl)
      | .error _ => m) {}
  let sameInfo (a b : Std.HashMap Nat (Callee × Flags)) : Bool :=
    a.size == b.size && a.fold (fun ok k (v : Callee × Flags) => ok && match b.get? k with | some w => w.2 == v.2 | none => false) true
  let hostIds (i : Std.HashMap Nat (Callee × Flags)) : Std.HashSet Nat :=
    i.fold (fun (s : Std.HashSet Nat) k (v : Callee × Flags) => if v.2.host then s.insert k else s) {}
  let fullR (k : Nat) (info : Std.HashMap Nat (Callee × Flags)) := roundM P (k == 0) t cs consts tb boxed info decls hb
  let full (k : Nat) (info : Std.HashMap Nat (Callee × Flags)) : m (List (Construct × Except Refusal (DefDecl × Flags))) := do
    pure ((← fullR k info).map (·.1))
  let readsOf (xs : List ((Construct × Except Refusal (DefDecl × Flags)) × Reads)) (into : Std.HashMap Nat Reads) :
      Std.HashMap Nat Reads :=
    xs.foldl (fun (m : Std.HashMap Nat Reads) p => m.insert p.1.1.node.id p.2) into
  -- the constructs a change from `old` to `new` can reach, or `none` for all of them
  let reachOf (i : Std.HashMap Nat (Callee × Flags)) : JsHost.Reach := JsHost.Reach.of t hb (hostIds i).toList
  -- the names and symbols each construct's nodes carry: a change of the host reach by property name or by symbol reaches
  -- the constructs that name it
  let named : Std.HashMap Nat (Std.HashSet String × Std.HashSet Nat) ←
    P.span "js.fixpoint.names" (fun _ => []) fun _ =>
      (scopes.read P.fullRounds).foldl (fun (m : Std.HashMap Nat (Std.HashSet String × Std.HashSet Nat)) (cn, roots) =>
        m.insert cn.node.id ((scopeNodes roots).foldl (fun (acc : Std.HashSet String × Std.HashSet Nat) n =>
          let acc := if n.sym != 0 then (acc.1, acc.2.insert n.sym) else acc
          if n.kind == "Identifier" || n.kind == "PrivateIdentifier" then (acc.1.insert (t.nameOf n), acc.2) else acc) ({}, {}))) {}
  -- what each construct's translation looks up in the callees (WG-6741): the lookups the translation records as it runs
  -- (`Reads`, from its last translation), and these, which pure analyses of its own nodes make without recording: its own
  -- nodes (the host reach of its closures and arguments), the declarations its identifiers name and, for a class among
  -- them, the class, its constructor and its members; plus, for a reader of a module cell, every piece of module
  -- evaluation (whether each is translated)
  let c0 : Ctx := { t := t, decls := decls, cls := tb }
  let cellDecls : Std.HashSet Nat := tb.cells.foldl (fun (s : Std.HashSet Nat) ci => s.insert ci.decl) {}
  let (statics, cellUsers) : Std.HashMap Nat (Array Nat) × Std.HashSet Nat ←
    P.span "js.fixpoint.deps" (fun _ => [("constructs", .n csA.size)]) fun _ =>
      (scopes.read P.fullRounds).foldl (fun (acc : Std.HashMap Nat (Array Nat) × Std.HashSet Nat) (cn, roots) =>
        let sub := scopeNodes roots
        let ds := sub.filterMap fun n => if n.kind == "Identifier" && n.sym != 0 then declOf c0 n else none
        let classKeys := (ds.filterMap fun d => tb.byNode? d.id).flatMap fun ci =>
          ci.node.id :: (ci.ctor.map (·.id)).toList ++ ci.members.map (·.node.id)
        -- its own nodes: whether a closure or an argument among them makes host requests (`JsHost.Reach.nodes`) changes
        -- how it is called
        let keys := (sub.map (·.id) ++ ds.map (·.id) ++ classKeys).toArray
        let readsCell := ds.any fun d => cellDecls.contains d.id
        (acc.1.insert cn.node.id keys, if readsCell then acc.2.insert cn.node.id else acc.2)) ({}, {})
  let symDiff {α : Type} [BEq α] [Hashable α] (a b : Std.HashSet α) : Std.HashSet α :=
    b.fold (fun s k => if a.contains k then s else s.insert k) (a.fold (fun s k => if b.contains k then s else s.insert k) {})
  -- Each observation routes changes to its consumers. No topological
  -- reordering: mutually dependent constructs see the same predecessor
  -- state as in the reference evaluator.
  let groups := fun (reads : Std.HashMap Nat Reads) => Id.run do
    let mut g : Noema.Layer2.Consumers Dependency := {}
    for cn in csA do
      let id := cn.node.id
      g := g.watch (.callee id) id
      if cellUsers.contains id then g := g.watch .moduleCells id
      for k in statics.getD id #[] do
        if init.contains k then g := g.watch (.callee k) id
      if let some (ns, ss) := named.get? id then
        for n in ns do g := g.watch (.property n) id
        for s in ss do g := g.watch (.symbol s) id
      for dep in reads.getD id #[] do g := g.watch dep id
    return g
  let notifyHost (g : Noema.Layer2.Consumers Dependency) (a b : JsHost.Reach)
      (dirty : Std.HashSet Nat) : Std.HashSet Nat := Id.run do
    let mut d := dirty
    if a.escapes != b.escapes then d := g.invalidate .escapes d
    if a.props.isEmpty != b.props.isEmpty then d := g.invalidate .anyProperty d
    if a.nodes.isEmpty != b.nodes.isEmpty then d := g.invalidate .anyHostNode d
    for k in symDiff a.props b.props do d := g.invalidate (.property k) d
    for k in symDiff a.syms b.syms do d := g.invalidate (.symbol k) d
    return d
  let dirtyOf (old new : RoundInfo) (reads : Std.HashMap Nat Reads) : String × Option (Std.HashSet Nat) :=
    let ch := changedIds old new
    let ro := reachOf old
    let rn := reachOf new
    let dp := symDiff ro.props rn.props
    let ds := symDiff ro.syms rn.syms
    let initMoved := ch.fold (fun any k => any || (initIds.contains k && (old.contains k != new.contains k))) false
    let affected : Dependency → Bool
      | .callee id => ch.contains id
      | .escapes => ro.escapes != rn.escapes
      | .property key => dp.contains key
      | .anyProperty => ro.props.isEmpty != rn.props.isEmpty
      | .anyHostNode => ro.nodes.isEmpty != rn.nodes.isEmpty
      | .symbol id => ds.contains id
      | .moduleCells => initMoved
    if reads.size != csA.size then ("incomplete-reads", none)
    else
      let hits (ks : Array Nat) : Bool := ks.any ch.contains
      ("partial", some (csA.foldl (fun (s : Std.HashSet Nat) cn =>
        if ch.contains cn.node.id || (initMoved && cellUsers.contains cn.node.id)
          || ((statics.get? cn.node.id).any hits) || ((reads.get? cn.node.id).all (fun rs => rs.any affected))
          || ((named.get? cn.node.id).any fun (ns, ss) => dp.fold (fun any k => any || ns.contains k) false ||
                ds.fold (fun any k => any || ss.contains k) false)
        then s.insert cn.node.id else s) {}))
  -- one sequential round (WG-6979): translate each construct under the information accumulated so far in the round
  -- itself, updating the callee entries as it goes. A module-evaluation piece and the function it calls depend on
  -- each other positively (the piece is translated only when the function is, and a cell's value is known only when
  -- the piece is); simultaneous (Jacobi) rounds oscillate forever on such a cycle once one member settles a round
  -- late under the initial guesses, where the sequential round settles at the greatest fixpoint the initial
  -- all-present information names. The round is confirmed by a full simultaneous round under its information.
  let referenceSeq (info : RoundInfo) : RoundInfo :=
    (cs.foldl (fun (acc : Std.HashMap Nat (Callee × Flags)) cn =>
      let callees := acc.fold (fun (m : Std.HashMap Nat Callee) k (v : Callee × Flags) =>
        if t.closureFns.contains k then m else m.insert k v.1) {}
      let fl := (acc.get? cn.node.id).map (·.2) |>.getD {}
      let c : Ctx := { t := t, eff := effOf fl, callees := callees, consts := consts, decls := decls, heap := fl.heap, cls := tb, boxed := boxed,
                       hostB := hb, reach := reachOf acc, closureBody := acc.contains }
      match (translateConstructR c cn).1 with
      | .ok (_, fl') => acc.insert cn.node.id (calleeOf t cn.key cn.node fl', fl')
      | .error _ => acc.erase cn.node.id) info)
  -- Project the callable entries once. A sequential step changes just its
  -- own entry. Reach depends only on the host set, including closures.
  -- Rebuild on membership changes so shared properties and escapes survive
  -- removal of one contributor. The cold path rebuilds both at every step.
  let seqInfo (info : RoundInfo) (seed : Option SweepInput) : RoundInfo × Nat := Id.run do
    if P.fullRounds then return (referenceSeq info, 0)
    -- Reuse only information from an actual simultaneous evaluation, never
    -- a projected state or a partial round. A missing record is a full miss.
    let reuse := seed.filter fun s =>
      s.reads.size == csA.size && init.size == csA.size && csA.all fun cn => s.reads.contains cn.node.id
    let g := (reuse.map fun s => groups s.reads).getD {}
    let mut dirty := (reuse.bind fun s => (dirtyOf s.before info s.reads).2).getD {}
    let mut reused := 0
    let mut acc := info
    let mut callees := info.fold (fun (m : Std.HashMap Nat Callee) k v =>
      if t.closureFns.contains k then m else m.insert k v.1) {}
    let mut reach := reachOf info
    for cn in cs do
      let id := cn.node.id
      let prior := acc.get? id
      if !dirty.contains id && reuse.any (fun s => s.after.get? id == prior) then
        reused := reused + 1
        continue
      let fl := prior.map (·.2) |>.getD {}
      let c : Ctx := { t := t, eff := effOf fl, callees := callees, consts := consts, decls := decls,
                       heap := fl.heap, cls := tb, boxed := boxed, hostB := hb, reach := reach, closureBody := acc.contains }
      let result := (translateConstructR c cn).1
      match result with
      | .ok (_, fl') =>
        let callee := calleeOf t cn.key cn.node fl'
        acc := acc.insert id (callee, fl')
        if !t.closureFns.contains id then callees := callees.insert id callee
        if fl.host != fl'.host then
          let next := reachOf acc
          dirty := notifyHost g reach next dirty
          reach := next
      | .error _ =>
        acc := acc.erase id
        callees := callees.erase id
        if fl.host then
          let next := reachOf acc
          dirty := notifyHost g reach next dirty
          reach := next
      let post := acc.get? id
      if prior != post then
        dirty := g.invalidate (.callee id) dirty
        if initIds.contains id && prior.isSome != post.isSome then
          dirty := g.invalidate .moduleCells dirty
    return (acc, reused)
  -- the rounds in full from `info` (the translation before WG-6735), used after a missed dependency
  -- each answers the rounds' translation, the information it was made under, and the constructs still changing when
  -- the round limit was reached (empty at a fixpoint)
  let rec goFull (k : Nat) (fuel : Nat) (info : RoundInfo) (history : Array RoundInfo)
      (seed : Option SweepInput) : m (List (Construct × Except Refusal (DefDecl × Flags)) × Std.HashMap Nat (Callee × Flags) × Std.HashSet Nat) := do
    let (infoS, reused) ← P.span "js.fixpoint.seqround" (fun _ => [("round", .n k)]) fun _ => seqInfo info seed
    let _ ← P.span "js.fixpoint.replay" (fun _ =>
      [("reused", .n reused), ("evaluated", .n (csA.size - reused))]) fun _ => ()
    -- Every sweep still gets a fresh, complete simultaneous check.
    let checked ← fullR 99 infoS
    let rs := checked.map (·.1)
    let (same, info') ← P.span "js.fixpoint.compare" (fun _ =>
      let info' := infoOf rs
      let ch := changedIds infoS info'
      let fl (v : Option (Callee × Flags)) : String := match v with
        | some (_, f) => s!"{if f.throws then "t" else "-"}{if f.host then "h" else "-"}{if f.heap then "p" else "-"}"
        | none => "absent"
      [("round", .n k), ("constructs", .n ch.size)] ++ ((cs.filter fun cn => ch.contains cn.node.id).take 6).map fun cn =>
        (cn.key, .s s!"{fl (infoS.get? cn.node.id)} -> {fl (info'.get? cn.node.id)}{
          match (rs.find? (·.1.node.id == cn.node.id)).map (·.2) with
          | some (.error e) => s!" ({e.name} at {e.node})"
          | _ => ""}")) fun _ =>
      let info' := infoOf rs
      (sameInfo info' infoS, info')
    if same then pure (rs, infoS, {})
    else match fuel with
      | 0 => pure (rs, infoS, changedIds infoS info')
      | fuel + 1 => do
        -- Only this fallback is a pure transition of the callee map. Partial
        -- rounds also depend on the previous results and read sets.
        if P.fullRounds then return ← goFull (k + 1) fuel info' #[] none
        let next := seed.map fun _ => SweepInput.mk infoS info' (readsOf checked {})
        let inputs := history.push info
        match cyclePhase? sameState inputs info' (fuel + 1) with
        | none => goFull (k + 1) fuel info' inputs next
        | some (period, target) =>
          let _ ← P.span "js.fixpoint.cycle" (fun _ =>
            [("round", .n k), ("period", .n period), ("skipped", .n fuel)]) fun _ => ()
          goFull (k + 1 + fuel) 0 target #[] none
  -- `rs` is the translation under `prev`; the next round is under `info`
  let rec go (k : Nat) (fuel : Nat) (prev info : Std.HashMap Nat (Callee × Flags))
      (rs : List (Construct × Except Refusal (DefDecl × Flags))) (reads : Std.HashMap Nat Reads)
      (recent : List SweepInput) : m (List (Construct × Except Refusal (DefDecl × Flags)) × Std.HashMap Nat (Callee × Flags) × Std.HashSet Nat) := do
    -- Only the input/output maps and complete read sets determine the
    -- next invalidations and flags. A repeated nonstationary transition
    -- must go through the full fallback. It cannot certify a result.
    if !P.fullRounds && !sameInfo prev info && recent.any (fun s =>
        sameState s.before prev && sameState s.after info && s.reads.size == reads.size &&
        s.reads.fold (fun ok id rs => ok && reads.get? id == some rs) true) then
      let _ ← P.span "js.fixpoint.partialCycle" (fun _ => [("round", .n k)]) fun _ => ()
      return (rs, prev, changedIds prev info)
    let (why, dirty?) := if P.fullRounds then ("reference", none) else dirtyOf prev info reads
    let (rs', reads') ← match dirty? with
      | none => do
        let _ ← P.span "js.fixpoint.full" (fun _ => [("round", .n k), ("reason", .s why)]) fun _ => ()
        let xs ← fullR k info
        pure (xs.map (·.1), readsOf xs {})
      | some dirty => do
        let sub := cs.filter fun cn => dirty.contains cn.node.id
        let part ← P.span "js.fixpoint.partial" (fun _ => [("round", .n k), ("constructs", .n sub.length), ("of", .n cs.length)])
          fun _ => ()
        let part ← (fun (_ : Unit) => roundM P false t sub consts tb boxed info decls hb) part
        let byId : Std.HashMap Nat (Except Refusal (DefDecl × Flags)) :=
          part.foldl (fun m (p : (Construct × Except Refusal (DefDecl × Flags)) × Reads) => m.insert p.1.1.node.id p.1.2) {}
        pure (rs.map (fun (p : Construct × Except Refusal (DefDecl × Flags)) =>
          match byId.get? p.1.node.id with
          | some r => (p.1, r)
          | none => p), readsOf part reads)
    do
      let (same, info') ← P.span "js.fixpoint.compare" (fun _ => [("round", .n k)]) fun _ =>
        let info' := infoOf rs'
        (sameInfo info' info, info')
      -- what changed in this round: how many constructs, and the first few with their flags before and after
      let _ ← P.span "js.fixpoint.changed" (fun _ =>
        let ch := changedIds info info'
        let fl (v : Option (Callee × Flags)) : String := match v with
          | some (_, f) => s!"{if f.throws then "t" else "-"}{if f.host then "h" else "-"}{if f.heap then "p" else "-"}"
          | none => "absent"
        [("round", .n k), ("constructs", .n ch.size)] ++ ((cs.filter fun cn => ch.contains cn.node.id).take 6).map fun cn =>
          (cn.key, .s s!"{fl (info.get? cn.node.id)} -> {fl (info'.get? cn.node.id)}{
            match (rs'.find? (·.1.node.id == cn.node.id)).map (·.2) with
            | some (.error e) => s!" ({e.name} at {e.node})"
            | _ => ""}")) fun _ => ()
      if same then pure (rs', info, {})
      else match fuel with
        | 0 => pure (rs', info, changedIds info info')
        | fuel + 1 => go (k + 1) fuel info info' rs' reads' (if P.fullRounds then [] else ⟨prev, info, reads⟩ :: recent.take 1)
  let xs0 ← fullR 0 init
  let rs0 := xs0.map (·.1)
  let info1 := infoOf rs0
  let (rs, usedInfo, unsettled) ← if sameInfo info1 init then pure (rs0, init, ({} : Std.HashSet Nat)) else do
    let (rsI, infoI, unsI) ← go 1 11 init info1 rs0 (readsOf xs0 {}) []
    if !unsI.isEmpty then
      -- the partial rounds reached the round limit: the rounds in full decide, and what still changes there is refused
      let _ ← P.span "js.fixpoint.limit" (fun _ => [("constructs", .n unsI.size)]) fun _ => ()
      goFull 0 12 init #[] (some ⟨init, info1, readsOf xs0 {}⟩)
    else
    -- the check: the fixpoint round in full must reproduce the same outcomes and flags
    let rsC ← full 99 infoI
    let ok ← P.span "js.fixpoint.check" (fun _ => []) fun _ => sameRound rsC rsI
    if ok then pure (rsC, infoI, {})
    else do
      -- the constructs the partial rounds left different: how many, and the first few, to name the missed dependency
      let diff := (rsI.zip rsC).foldl (fun (acc : Std.HashSet Nat) p =>
        if sameRound [p.1] [p.2] then acc else acc.insert p.1.1.node.id) {}
      let named := (cs.filter fun cn => diff.contains cn.node.id).take 8
      let _ ← P.span "js.fixpoint.missed" (fun _ => [("constructs", .n diff.size)] ++
        named.map fun cn => (cn.key, .s s!"{cn.node.kind} {t.fileName cn.node.file}:{cn.node.line}")) fun _ => ()
      goFull 0 12 init #[] none
  -- a construct still changing at the round limit has no settled translation: it is refused by name (WG-6745)
  let _ ← P.span "js.fixpoint.unsettled" (fun _ => [("constructs", .n unsettled.size)]) fun _ => ()
  pure <| rs.map fun (p : Construct × Except Refusal (DefDecl × Flags)) =>
    (p.1, if unsettled.contains p.1.node.id then .error ⟨"js.refused.fixpoint-limit", p.1.node.id, none, none⟩ else match p.2 with
      | .ok (d, fl) =>
        if fl.heap && !((usedInfo.get? p.1.node.id).map (·.2.heap) |>.getD false)
        then .error ⟨"js.refused.heap-unsettled", p.1.node.id, none, none⟩ else .ok d
      | .error e => .error e)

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
  /-- every module constant (a declaration node) with its outcome, refused or translated -/
  constRows : List (NodeRec × Except Refusal Unit)
  /-- the heap start and invoker of a program with classes -/
  extra : List (DefId × DefDecl) := []
  /-- Entry, phase, file, source offset and number of runnable predecessors.
  Produced from the same plan that generates the executable chain. -/
  barriers : List (Nat × String × Nat × Nat × Nat) := []
  /-- Starting heap slot, declaration node and role from the exact allocation
  table used by this run. A literal reference to a module cell is a dependency
  on the binding, not evidence that its initializer actually ran. -/
  slots : List (Nat × Nat × String) := []

/-- The definitions an expression names, with repeats (`fuel` bounds the depth of the expression). -/
def refDefsOf : Nat → Expr → List DefId
  | 0, _ => []
  | fuel + 1, e =>
    match e with
    | .var _ | .lit _ | .fail _ _ => []
    | .fn _ _ _ b => refDefsOf fuel b
    | .app f a => refDefsOf fuel f ++ refDefsOf fuel a
    | .letE v b => refDefsOf fuel v ++ refDefsOf fuel b
    | .ref d _ => [d]
    | .con _ _ _ args => args.flatMap (refDefsOf fuel)
    | .case s alts => refDefsOf fuel s ++ alts.flatMap (refDefsOf fuel)
    | .prim _ args => args.flatMap (refDefsOf fuel)
    | .ite c t f => refDefsOf fuel c ++ refDefsOf fuel t ++ refDefsOf fuel f
    | .perform _ a => refDefsOf fuel a

/-- The definitions that `d` needs, transitively, which `P` does not have: each named once, in the order found. A
translated definition must have none (WG-6628): a call to a definition the program lacks is stuck at run time. -/
def missingDefsOf (P : Program) (d : DefDecl) : List DefId :=
  let rec go : Nat → List DefId → List DefId → List DefId → List DefId
    | 0, _, _, miss => miss
    | _, [], _, miss => miss
    | fuel + 1, x :: rest, seen, miss =>
      if seen.contains x then go fuel rest seen miss
      else match P.def? x with
        | none => go fuel rest (x :: seen) (miss ++ [x])
        | some dd => go fuel (refDefsOf 100000000 dd.body ++ rest) (x :: seen) miss
  go 1000000 (refDefsOf 100000000 d.body) [] []

/-- The definitions that are missing from `P` or need, transitively, one that is (WG-6740): every definition reachable
from the bodies `ds` is visited once, and the missing ones are propagated back along the reversed references. A body
whose references meet this set needs a definition the program lacks, as `missingDefsOf` finds row by row; this answers
for every row of a pass in one walk, where `missingDefsOf` walks the shared closure again for each row. -/
private def danglingGraphFrom (P : Program) (starts : List (List DefId))
    (expand : DefId → Bool := fun _ => true) :
    Std.HashSet DefId × Std.HashMap DefId (List DefId) := Id.run do
  -- Only the declarations found through this pass's P.def? enter the map.
  -- A missing key in the reachable subgraph denotes a missing definition.
  let mut edges : Std.HashMap DefId (List DefId) := {}
  let mut seen : Std.HashSet DefId := {}
  -- Prepending shares the old tail even when many callers reference
  -- one helper. The reverse walk computes a set, never an ordered witness.
  let mut rev : Std.HashMap DefId (List DefId) := {}
  let mut bad : Array DefId := #[]
  let mut todo : Array DefId := #[]
  for refs in starts do
    for r in refs do
      todo := todo.push r
  while true do
    let some x := todo.back? | break
    todo := todo.pop
    if !seen.contains x then
      seen := seen.insert x
      match P.def? x with
      | none => bad := bad.push x
      | some dd =>
        let refs := if expand x then refDefsOf 100000000 dd.body else []
        edges := edges.insert x refs
        for r in refs do
          rev := rev.insert r (x :: rev.getD r [])
          todo := todo.push r
  let mut out : Std.HashSet DefId := {}
  while true do
    let some x := bad.back? | break
    bad := bad.pop
    if !out.contains x then
      out := out.insert x
      for u in rev.getD x [] do
        bad := bad.push u
  return (out, edges)

def danglingGraph (P : Program) (ds : List DefDecl) :
    Std.HashSet DefId × Std.HashMap DefId (List DefId) :=
  danglingGraphFrom P (ds.map fun d => refDefsOf 100000000 d.body)

def danglingDefs (P : Program) (ds : List DefDecl) : Std.HashSet DefId :=
  (danglingGraph P ds).1

/-- The definitions missing from `P` that take rows down, for the telemetry (WG-6752): each row of `ds` whose references
meet `dangling` is counted under the first missing definition found below it (walking only through `dangling`); the
count is the number of rows it takes down, the most first, at most `n` of them. -/
private def danglingRootsFrom (P : Program) (dangling : Std.HashSet DefId) (starts : List (List DefId)) (n : Nat)
    (edges : Option (Std.HashMap DefId (List DefId))) : List (DefId × Nat) := Id.run do
  -- A shared helper may have many children but just one failing route.
  -- Filter each reachable adjacency list once, preserving its exact order
  -- and distinguishing a present empty list from a missing definition.
  let pruned := edges.map fun graph =>
    graph.fold (fun (m : Std.HashMap DefId (List DefId)) k refs =>
      if dangling.contains k then m.insert k (refs.filter dangling.contains) else m) {}
  let mut cnt : Std.HashMap DefId Nat := {}
  for refs in starts do
    let start := refs.filter dangling.contains
    if start.isEmpty then continue
    let mut seen : Std.HashSet DefId := {}
    let mut todo : Array DefId := start.toArray
    let mut root : Option DefId := none
    while root.isNone do
      let some x := todo.back? | break
      todo := todo.pop
      if !seen.contains x then
        seen := seen.insert x
        -- Keep the original stack order and cycle guard. In a cycle the
        -- first missing descendant can depend on the walk's starting node.
        let refs := match pruned with
          | some graph => graph.get? x
          | none => (P.def? x).map fun (dd : DefDecl) => (refDefsOf 100000000 dd.body).filter dangling.contains
        match refs with
        | none => root := some x
        | some children =>
          for r in children do todo := todo.push r
    if let some r := root then cnt := cnt.insert r (cnt.getD r 0 + 1)
  return ((cnt.toArray.qsort (fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1))).toList.take n)

def danglingRoots (P : Program) (dangling : Std.HashSet DefId) (ds : List DefDecl) (n : Nat)
    (edges : Option (Std.HashMap DefId (List DefId)) := none) : List (DefId × Nat) :=
  danglingRootsFrom P dangling (ds.map fun d => refDefsOf 100000000 d.body) n edges

/-- Declarations generated from a set of rows may change when that set shrinks. For
example, a dispatch table replaces a refused method's arm with its named refusal.
First remove dependencies that are broken even without expanding these declarations,
including entire cycles with a missing outgoing edge. Never defer a missing key.

The restricted walk is used only if it forces a removal: every reference it starts
from is in an actual candidate row. A pass with no such removal always uses the
complete graph, including every generated body. Thus an independently broken
dispatcher cannot pass, and no tentative graph can certify the result. -/
private def settlementGraph (p : Program) (starts : List (List DefId)) (generated : Std.HashSet DefId) :
    Std.HashSet DefId × Std.HashMap DefId (List DefId) :=
  let full := danglingGraphFrom p starts
  if full.1.isEmpty || generated.isEmpty then full
  else
    let fixed := danglingGraphFrom p starts (fun k => !generated.contains k)
    if fixed.1.isEmpty then full else fixed

/-- The rows settled against the program they make: a translated row that needs a definition the program lacks is
refused by name (`js.refused.dangling-definition`), one that does not have its declared type is refused as ill typed.
A dropped row can take a definition away from the rows that call it, so the check repeats until no row changes. -/
def settleRowsM {m : Type → Type} [Monad m] (P : Probe m)
    (progOf : List (Construct × Except Refusal DefDecl) → Program × Std.HashSet DefId) (t : Tree) :
    Nat → Nat → List (Construct × Except Refusal DefDecl) → m (List (Construct × Except Refusal DefDecl))
  | _, 0, rs => pure rs
  | k, fuel + 1, rs => do
    let (P', generated) ← P.span "js.settle.program" (fun _ => [("pass", .n k)]) fun _ => progOf rs
    -- Tie references to the body, not its name. A pass may contain duplicate
    -- names, and the resolved declaration in P' may differ from a row.
    let rows := Analysis.share rs fun xs => xs.map fun p =>
      (p, match p.2 with | .ok d => refDefsOf 100000000 d.body | .error _ => [])
    let starts := fun (_ : Unit) => (rows.read P.fullRounds).map Prod.snd
    let (dangling, graph) ← P.span "js.settle.dangling" (fun _ => [("pass", .n k)]) fun _ =>
      settlementGraph P' (starts ()) generated
    -- which missing definitions take the rows down (telemetry only: the attributes are computed when a probe records them)
    P.span "js.settle.dangling-roots" (fun _ =>
      (danglingRootsFrom P' dangling (starts ()) 60 (if P.fullRounds then none else some graph)).map
        fun (r, k) => (r, AttrV.n k)) fun _ => ()
    let check (row : (Construct × Except Refusal DefDecl) × List DefId) : Construct × Except Refusal DefDecl :=
      let (p, refs) := row
      match p.2 with
      | .ok d =>
        if refs.any dangling.contains then (p.1, .error ⟨"js.refused.dangling-definition", p.1.node.id, none, none⟩)
        else if typeChecks P' d then p
        else (p.1, .error ⟨"js.refused.ill-typed-translation", p.1.node.id, none, none⟩)
      | .error _ => p
    let checkedRows := rows.read P.fullRounds
    let rs' ← if k == 0 then checkedRows.mapM fun p => P.span "js.settle.row" (fun _ => constructAttrs t p.1.1) fun _ => check p
      else P.span "js.settle.pass" (fun _ => [("pass", .n k), ("rows", .n rs.length)]) fun _ => checkedRows.map check
    let okCount (xs : List (Construct × Except Refusal DefDecl)) : Nat :=
      (xs.filter fun (p : Construct × Except Refusal DefDecl) => match p.2 with | .ok _ => true | .error _ => false).length
    if okCount rs' == okCount rs then pure rs else settleRowsM P progOf t (k + 1) fuel rs'

/-- Module instantiation creates a single object for a function declaration.
Only references that can observe the value need an object. Resolve each
such symbol once using the same alias and overload rules as translation.
An ordinary direct call uses the definition. A wrapped name, namespace
selection, argument or returned name can expose its identity. A function
inside another activation must never share an object across calls. -/
private def moduleFunctions (t : Tree) (decls : Std.HashMap (Nat × Nat) Nat)
    (defs : List Construct) : Array (NodeRec × String) := Id.run do
  let candidates := defs.filter fun cn => cn.node.kind == "FunctionDeclaration" &&
    (t.node? cn.node.parent).any (·.kind == "SourceFile") && t.hasBody cn.node
  if candidates.isEmpty then return #[]
  let c : Ctx := { t, decls }
  let mut seen : Std.HashSet Nat := {}
  let mut used : Std.HashSet Nat := {}
  for n in t.nodes do
    if n.kind != "Identifier" || n.sym == 0 || seen.contains n.sym then continue
    let some p := t.node? n.parent | continue
    if p.kind == "FunctionDeclaration" || JsModules.isAlias p.kind ||
        (p.kind == "CallExpression" && (t.childIds p.id)[0]? == some n.id &&
          !(t.children p.id).any (·.kind == "QuestionDotToken")) then continue
    seen := seen.insert n.sym
    if let some d := declOf c n then
      if d.kind == "FunctionDeclaration" then used := used.insert d.id
  return (candidates.filterMap fun cn => do
    guard (used.contains cn.node.id)
    let nm ← t.childOfKind? cn.node.id "Identifier"
    return (cn.node, t.nameOf nm)).toArray

/-- An external module can only use the host binding protocol if the source
provides an actual value binding. In verbatim mode both an empty list and
a list of inline type specifiers can leave an emitted empty request. -/
private def hasHostBinding (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "ImportDeclaration" && !typeOnlyRequest t n &&
    (t.children n.id).any fun cl => cl.kind == "ImportClause" && (t.children cl.id).any fun binding =>
      binding.kind == "Identifier" || binding.kind == "NamespaceImport" ||
        (binding.kind == "NamedImports" && (t.children binding.id).any fun spec =>
          spec.kind == "ImportSpecifier" && !typeOnlyAlias t spec)

private def unlinkedRequest (t : Tree) (n : NodeRec) : Bool :=
  match t.targetOf.get? n.id with
  | some target => [".d.ts", ".d.mts", ".d.cts"].any ((t.fileName target).endsWith ·)
  | none => t.otherProgOf.contains n.id || !hasHostBinding t n

/-- Every construct of the program, translated (the module constants first, then the functions to a fixpoint), with a
probe timing its phases (WG-6711). -/
def runM {m : Type → Type} [Monad m] (P : Probe m) (t : Tree) (a : TreeAnalysis t := {}) : m Run := do
  let reachMap : Std.HashMap Nat (List Nat) ← P.span "js.run.reachMap" (fun _ => [("files", .n t.files.size)]) fun _ =>
    (List.range (t.files.size + 1)).foldl (fun (m : Std.HashMap Nat (List Nat)) f => m.insert f (reachFiles t f)) {}
  let cyclic := cyclicFiles t reachMap
  let excl ← P.span "js.run.mutatedDecls" (fun _ => []) fun _ =>
    mutatedDecls t a P.fullRounds ++ cyclicConsts t cyclic
  let cr ← P.span "js.run.consts" (fun _ => []) fun _ => constsOf t excl a P.fullRounds
  let cellDs ← P.span "js.run.cells" (fun _ => []) fun _ => moduleCellDecls t excl cr a P.fullRounds
  let infos : Std.HashMap Nat ConstInfo := cr.foldl (fun m (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) =>
    match p.2.2 with
    | .ok (_, sh, _) => m.insert p.1.id { defId := defId p.2.1, sh := sh }
    | .error _ => m) {}
  let defs := cr.filterMap fun (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) =>
    match p.2.2 with
    | .ok (d, _, _) => some (defId p.2.1, d)
    | .error _ => none
  let declarations := a.definitions.read P.fullRounds
  let classCs := declarations.filter (·.node.kind == "ClassDeclaration")
  let boundary ← P.span "js.run.hostBoundary" (fun _ => []) fun _ => a.boundary.read P.fullRounds
  let tb0 ← P.span "js.run.classes" (fun _ => [("classes", .n classCs.length)]) fun _ =>
    JsClasses.build t (a.declarations.read P.fullRounds) (classCs.map fun cn => (cn.key, cn.node)) boundary.syms reachMap
  -- the temporal dead zone (ECMA-262 9.1.1.1.1): a `let` or `const` cell can be read before its declaration runs when a piece
  -- of module evaluation that can run code (it calls, constructs, assigns, ...) precedes the declaration, or is the
  -- declaration, in some entry module's evaluation order (WG-6979 S2), in a module that reaches the cell's module
  -- through imports. The global order below still ranks the cells and the starting-heap pieces.
  let order ← P.span "js.run.evalOrder" (fun _ => [("files", .n t.files.size)]) fun _ => a.order.read P.fullRounds
  -- Bind the data outside the function. Specialization can otherwise
  -- move index construction inside every lookup.
  let orderIx := if P.fullRounds then none else some (OrderIndex.ofList order)
  let rank (f : Nat) := match orderIx with
    | none => order.findIdx (· == f)
    | some ix => ix.rank f
  let hasInitializer (d : NodeRec) : Bool := d.kind == "ExportAssignment" || (valueKids t d.id).length == 2
  -- the pieces of module evaluation judged below against each entry's order, as (file, offset): an effectful
  -- piece (it calls, constructs, assigns, increments, awaits or tags a template -- it may read any cell), or a
  -- piece whose subtree references a module cell (a direct read in an initialiser, `const y2 = bv + 1`, reads
  -- nothing effectful yet is a TDZ read -- WG-6979 final fix). A piece doing neither cannot read a cell while
  -- it runs; judging it would mark a cell TDZ by its own initialiser (`let xs = []`) and refuse its readers.
  -- Over-marking within this set is safe: the runtime `cellHas` check decides, and an unsequenceable read is
  -- refused by name, never a silent `undefined`.
  let cellDeclIds : Std.HashSet Nat := cellDs.foldl (fun s p => s.insert p.1.id) {}
  let decls0 := a.declarations.read P.fullRounds
  let refsCell (excludeId : Nat) (id : Nat) : Bool :=
    (descendants t id).any fun n =>
      n.kind == "Identifier" && n.id != excludeId && n.sym != 0 &&
      (declOf { t := t, decls := decls0 } n).any (fun d => cellDeclIds.contains d.id)
  let judgePieces : List (Nat × Nat) ← P.span "js.run.pieces" (fun _ => []) fun _ =>
    ((a.statements.read P.fullRounds).filter (fun n => patternDeclaration t n || effectfulNode t n.id || refsCell 0 n.id)).map (fun n => (n.file, n.start)) ++
    (cellDs.filter (fun p => effectfulNode t p.1.id ||
      refsCell (if p.1.kind == "ExportAssignment" then 0 else
        (t.children p.1.id).find? (·.kind == "Identifier") |>.map (·.id) |>.getD 0) p.1.id)).map
      (fun p => (p.1.file, p.1.start)) ++
    (tb0.classes.toList.filter (fun cls => cls.usable && !cls.isLocal)).flatMap (fun cls =>
      (cls.members.filter fun m => m.isStatic && (m.kind == .field || m.kind == .block) &&
        (effectfulNode t m.node.id || refsCell 0 m.node.id)).map
        fun m => (m.node.file, m.node.start)) ++
    (tb0.classes.toList.filter (fun cls => cls.usable && !cls.isLocal && cls.decNode.isSome &&
      (t.legacyDecorators == some true || (cls.allDecorators t).any (fun d => effectfulNode t d.id)))).map
      fun cls => (cls.node.file, cls.node.start)
  -- the evaluation order of every entry module (WG-6979 S2): a run evaluates its closure in its entry's order,
  -- so a cell is in its temporal dead zone when in ANY entry's order a piece reaching its module
  -- precedes its declaration (the single global order judged some such cells defined and read them as undefined)
  let entryOrders : List (List Nat) ← P.span "js.run.entryOrders" (fun _ => [("files", .n t.files.size)]) fun _ =>
    (List.range t.files.size).map fun i => JsModules.evalOrderFrom t (i + 1)
  let evaluation ← P.span "js.run.evaluationIndex" (fun _ => [("entries", .n entryOrders.length)]) fun _ =>
    if P.fullRounds then none else some (EvaluationIndex.ofLists entryOrders reachMap)
  let isLetConst (d : NodeRec) : Bool :=
    d.kind == "ExportAssignment" || ((t.node? d.parent).map (·.flags % 4)).any (· != 0)
  let atRisk (d : NodeRec) : Bool :=
    match evaluation with
    | some ix =>
      -- First exclude pieces that cannot observe this module. For any
      -- remaining pair, only an order containing both can witness a read.
      judgePieces.any fun q => ix.reaches q.1 d.file &&
        ix.orders.any (fun ord => ord.before q.1 d.file (q.2 ≤ d.start))
    | none =>
      let before (ord : List Nat) (f : Nat) : Nat := ord.findIdx (· == f)
      entryOrders.any (fun ord =>
        ord.contains d.file && judgePieces.any (fun q =>
          ord.contains q.1 &&
          (before ord q.1 < before ord d.file || (before ord q.1 == before ord d.file && q.2 ≤ d.start)) &&
          ((reachMap.get? q.1).getD []).contains d.file))
  let tdzIds : List Nat ← P.span "js.run.tdz" (fun _ => [("cells", .n cellDs.length), ("entries", .n entryOrders.length)]) fun _ => cellDs.filterMap fun p =>
    if isLetConst p.1 && (cyclic.contains p.1.file || atRisk p.1) then some p.1.id else none
  -- A function can be invoked before its textual position, including by
  -- another module earlier in this entry's traversal of an import cycle.
  let earlyClasses : Std.HashSet Nat := tb0.classes.foldl (fun (ids : Std.HashSet Nat) cls =>
    if cls.usable && !cls.isLocal && (cyclic.contains cls.node.file || atRisk cls.node)
    then ids.insert cls.node.id else ids) {}
  -- every cell has its piece of module evaluation (WG-6979): a declaration without an initialiser defines the slot
  -- `undefined` at its place in the evaluation order (`let`/`const`; a `var` piece is an identity, S1 below), so
  -- the declaration node itself carries a translation outcome instead of being a leftover binding
  let inits ← P.span "js.run.inits" (fun _ => []) fun _ => initConstructs t cellDs (fun _ => true) a P.fullRounds
  let functions ← P.span "js.run.moduleFunctions" (fun _ => []) fun _ => moduleFunctions t decls0 declarations
  let tb : JsClasses.Table :=
    { tb0 with
      functions := functions
      earlyClasses := earlyClasses
      cells := (cellDs.zipIdx.map fun (p, i) =>
        ({ decl := p.1.id, idx := tb0.top + i, file := p.1.file, hasInit := hasInitializer p.1 || tdzIds.contains p.1.id,
           name := if p.1.kind == "ExportAssignment" then "default" else ((t.nameSym? p.1.id).map (t.symName ·)).getD "",
           fixedPrimitive := fixedPrimitiveCell t p.1,
           tdz := tdzIds.contains p.1.id, rank := rank p.1.file, start := p.1.start } : JsClasses.CellInfo)).toArray,
      inits := (inits.map fun cn =>
        ({ node := cn.node.id, file := cn.node.file, effectful := patternDeclaration t cn.node || effectfulNode t cn.node.id,
           onlyWrite := isolatedWrite t decls0 cellDeclIds cn.node } : JsClasses.InitInfo)).toArray ++
        (tb0.classes.toList.flatMap fun cls => if cls.isLocal then [] else cls.members.filterMap fun m =>
          if m.isStatic && (m.kind == .field || m.kind == .block) then
            some ({ node := m.node.id, file := m.node.file,
                    effectful := !t.defineFields || effectfulNode t m.node.id } : JsClasses.InitInfo)
          else none).toArray ++
        (tb0.classes.toList.filterMap fun cls => if cls.isLocal then none else (cls.decNode).map fun dn =>
          ({ node := dn.id, file := dn.file,
             effectful := (t.legacyDecorators == some true || (cls.allDecorators t).any (fun d => effectfulNode t d.id)) } : JsClasses.InitInfo)).toArray,
      reach := reachMap, entryOrd := entryOrders, evaluation := evaluation }
  -- the table is final here: index it, so the lookups of the translation do not scan it (WG-6734)
  let tb ← P.span "js.run.tableIndex" (fun _ => []) fun _ => if P.fullRounds then tb else tb.withIndex t
  let all ← P.span "js.run.constructs" (fun _ => []) fun _ => declarations ++ memberConstructs tb ++ closureConstructs t ++ inits
  let boxed ← P.span "js.run.boxedSyms" (fun _ => []) fun _ => boxedSyms t
  let rows0 ← fixpointM P t all infos tb boxed a
  -- An emitted request must not turn a declaration-only module, an
  -- unlinked project, or an unmodelled side effect into an empty module.
  -- Named external bindings still use the explicit host request protocol.
  let unlinked := t.runtimeRequests.fold (fun (s : Std.HashMap Nat Nat) id kept => Id.run do
    unless kept do return s
    let some n := t.node? id | return s
    return if unlinkedRequest t n then s.insert n.file (min n.start (s.getD n.file n.start)) else s) {}
  let extraOf (rs : List (Construct × Except Refusal DefDecl)) :
      List (DefId × DefDecl) × List (Nat × String × Nat × Nat × Nat) :=
    let hostDefs : Std.HashSet DefId := rs.foldl (fun (s : Std.HashSet DefId) (p : Construct × Except Refusal DefDecl) =>
      match p.2 with | .ok d => if JsHost.performsHost d.ty then s.insert (defId p.1.key) else s | .error _ => s) {}
    let isHostDef (d : DefId) : Bool := hostDefs.contains d
    -- Direct calls and the entry driver use strict-mode undefined. Calls through
    -- a function object bind the receiver carried by the callee reference.
    let unbound : List (DefId × DefDecl) := rs.filterMap fun (cn, result) =>
      if !declarationReceiver t cn.node then none else
        match result with
        | .ok d => match d.ty with
          | .arrow _ _ cod => some (unboundId cn.key, { params := 0, ty := cod, body := .app (.ref (defId cn.key) []) JsLib.undefV })
          | _ => none
        | _ => none
    -- Rows change after settling refusals. Rebuild the first-occurrence
    -- index for this pass only, including refusals and duplicate keys.
    let rows := if P.fullRounds then none else
      some (firstIndex (fun (p : Construct × Except Refusal DefDecl) => p.1.key) rs)
    let rowOf (key : String) : Option (Construct × Except Refusal DefDecl) := match rows with
      | none => rs.find? (fun (p : Construct × Except Refusal DefDecl) => p.1.key == key)
      | some ix => ix.get? key
    let outcomeOf (key : String) : Except String (DefId × Nat × Bool) :=
      match rowOf key with
      | some (cn, .ok _) => .ok (defId key, paramCount t cn.node, hasRestParam t cn.node)
      | some (_, .error e) => .error e.name
      | none => .error "js.refused.not-callable"
    -- the number of parameters of a definition, whether it threads the heap
    let shapeOf (d : DefDecl) : Nat × Bool :=
      let rec doms : Ty → List Ty
        | .arrow p _ r => p :: doms r
        | _ => []
      let ds := doms d.ty
      let isHeap := ds.getLast? == some JsHeap.heapTy
      (ds.length - (if isHeap then 1 else 0), isHeap)
    let cl : List (Nat × Except String (DefId × Nat × Nat × Bool)) :=
      rs.filterMap fun (p : Construct × Except Refusal DefDecl) =>
        if isClosureT t p.1.node ||
            (["MethodDeclaration", "GetAccessor", "SetAccessor"].contains p.1.node.kind &&
              (tb.byNode? p.1.node.parent).any (fun cls => cls.isLocal && cls.usable)) then
          -- Local class methods carry the defining constructor as their closure environment.
          -- kind 3/4: an object-literal setter/getter closure, called by [[Set]]/[[Get]] with the single written
          -- value / no argument (WG-6980 review S1); kind 0: any other closure, called with packed arguments
          let k := match p.1.node.kind with | "SetAccessor" => 3 | "GetAccessor" => 4 | _ => 0
          some (p.1.node.id, (outcomeOf p.1.key).map fun (d, n, r) => (d, n, k, r))
        else if p.1.node.kind == "FunctionDeclaration" then
          -- a function of the program used as a value: a function object holding its declaration's node
          match p.2 with
          | .ok d =>
            let (n, isHeap) := shapeOf d
            let recv := declarationReceiver t p.1.node
            some (p.1.node.id, .ok (defId p.1.key, if recv then n - 1 else n,
              if recv then 5 else if isHeap then 1 else 2, hasRestParam t p.1.node))
          | .error e => some (p.1.node.id, .error e.name)
        else none
    -- Legacy class decoration is emitted after the static fields and blocks.
    let decorationSite (cls : JsClasses.ClassInfo) :=
      if t.legacyDecorators == some true then cls.node.stop - 1 else cls.node.start
    -- every piece of module evaluation, with its definition when it was translated (WG-6642)
    let allPieces : List (Nat × Nat × Nat × Option DefId) :=

      (tb.classes.toList.flatMap fun cls =>
        cls.members.filterMap fun m =>
          -- Every local static piece runs once per class evaluation at the statement.
          if cls.isLocal then none
          else if m.isStatic && (m.kind == .field || m.kind == .block) then
            match rowOf m.construct with
            | some (_, .ok _) => some (rank m.node.file, m.node.start, m.node.file, if cls.usable then some (defId m.construct) else none)
            | _ => some (rank m.node.file, m.node.start, m.node.file, none)
          else none) ++
      (tb.classes.toList.filterMap fun cls =>
        match cls.decNode with
        | none => none
        | some _ =>
          if cls.isLocal then none
          else match rowOf (cls.key ++ "#dec") with
          | some (_, .ok _) => some (rank cls.node.file, decorationSite cls, cls.node.file, if cls.usable then some (defId (cls.key ++ "#dec")) else none)
          | _ => some (rank cls.node.file, decorationSite cls, cls.node.file, none)) ++
      (rs.filterMap fun (p : Construct × Except Refusal DefDecl) =>
        if isInitNode p.1.node then
          match p.2 with
          | .ok _ => some (rank p.1.node.file, p.1.node.start, p.1.node.file, some (defId p.1.key))
          | .error _ => some (rank p.1.node.file, p.1.node.start, p.1.node.file, none)
        else none) ++
      (cr.filterMap fun (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) =>
        match p.2.2 with
        | .error _ =>
          -- an ambient declaration is a binding of the host (WG-6643): nothing of it is evaluated
          if cellDs.any (·.1.id == p.1.id) || JsClasses.isAmbient t p.1 then none
          else some (rank p.1.file, p.1.start, p.1.file, none)
        | .ok _ => none)
    -- Even a program without module initializers or user-defined
    -- functions can dispatch through an intrinsic property. Install the
    -- same runtime selectors on both sides of the bootstrap shortcut.
    let declarations : List (DefId × DefDecl) := tb.classes.toList.filterMap fun cls =>
      if cls.usable && !cls.isLocal then
        some ("js.class:" ++ cls.key, {params := 0, ty := JsLib.valueTy, body := JsLib.refV (JsLib.intLit cls.classObjIdx)})
      else none
    let selectors := declarations ++
      [("js.heap.invoke", JsClasses.invokeWith tb outcomeOf cl false isHostDef),
       ("js.heap.invokeH", JsClasses.invokeWith tb outcomeOf cl true isHostDef),
       ("js.heap.construct", JsClasses.constructWith tb (fun k =>
         match outcomeOf k with | .ok (d, _, _) => !isHostDef d | _ => false) false),
       ("js.heap.constructH", JsClasses.constructWith tb (fun k => (outcomeOf k).toBool) true)]
    if !tb.anyUsable && cl.isEmpty && tb.cells.isEmpty && tb.functions.isEmpty && allPieces.isEmpty && t.intrinsics.isEmpty && !t.lockedRealm && unlinked.isEmpty then (selectors, [])
    else
      -- the static initialisers that were translated, in the order the classes are defined and in source order within one
      -- (WG-6636: and the initialisers of the module cells and the top-level statements, all in module evaluation order).
      -- A static initialiser that makes host requests is a piece of module evaluation like any other (WG-6732): it runs
      -- only in its module's evaluation, where the host answers; `js.heap.start` has no host, so it is left out of it
      let staticInits : List (Nat × Nat × DefId) := (tb.classes.toList.filter (fun cls => cls.usable && !cls.isLocal)).flatMap fun cls =>
        cls.members.filterMap fun m =>
          if m.isStatic && (m.kind == .field || m.kind == .block) then
            match rowOf m.construct with
            | some (_, .ok d) => if JsHost.performsHost d.ty then none else some (rank m.node.file, m.node.start, defId m.construct)
            | _ => none
          else none
      let decInits : List (Nat × Nat × DefId) := tb.classes.toList.filterMap fun cls =>
        if cls.decNode.isNone || cls.isLocal then none
        else match rowOf (cls.key ++ "#dec") with
          | some (_, .ok d) => if JsHost.performsHost d.ty then none else some (rank cls.node.file, decorationSite cls, defId (cls.key ++ "#dec"))
          | _ => none
      let staticInits := staticInits ++ decInits
      -- a piece that makes host requests runs only in its module's evaluation, where the host answers (WG-6643)
      let moduleInits : List (Nat × Nat × DefId) := rs.filterMap fun (p : Construct × Except Refusal DefDecl) =>
        if isInitNode p.1.node then
          match p.2 with
          | .ok d => if JsHost.performsHost d.ty then none else some (rank p.1.node.file, p.1.node.start, defId p.1.key)
          | .error _ => none
        else none
      let sorted := ((staticInits ++ moduleInits).toArray.qsort fun a b => a.1 < b.1 || (a.1 == b.1 && a.2.1 < b.2.1)).toList
      let inits : List DefId := sorted.map (·.2.2)
      -- a run of a function of module `f` first evaluates the import closure of `f` (WG-6642): `js.mod.eval:<file>`,
      -- in the evaluation order of `f` as entry (ECMA-262 16.2.1.6.4, WG-6979), not the global file order
      let unresolved := unlinked.toList.mergeSort (fun a b => a.1 ≤ b.1)
      let entries : List ((DefId × DefDecl) × Option (Nat × String × Nat × Nat × Nat)) :=
        (List.range t.files.size).map fun i =>
          let f := i + 1
          -- Use the same closure and per-entry order as the temporal checks.
          -- Keep the original sort and its tie behaviour for equal offsets.
          let (inClosure, eRank) : (Nat → Bool) × (Nat → Nat) :=
            match evaluation.bind (fun ix => ix.orders[i]?) with
            | some ord => (tb.reaches f, ord.rank)
            | none =>
              let closure := reachFiles t f
              let entryOrd := JsModules.evalOrderFrom t f
              (fun file => closure.contains file, fun file => entryOrd.findIdx (· == file))
          let key := "js.mod.eval:" ++ t.fileName f
          -- A missing module is a link failure. No body, even that of an
          -- earlier sibling, is entitled to run before linking succeeds.
          match unresolved.find? (fun p => inClosure p.1) with
          | some (file, offset) => ((key, JsClasses.evalChain [none]), some (f, "link", file, offset, 0))
          | none =>
            let ps := (allPieces.filter fun q => inClosure q.2.2.1).toArray.qsort
              (fun a b => eRank a.2.2.1 < eRank b.2.2.1 || (eRank a.2.2.1 == eRank b.2.2.1 && a.2.1 < b.2.1))
            let deps := (t.intrinsics.filter (fun p => inClosure p.1)).mergeSort
              (fun a b => eRank a.1 ≤ eRank b.1)
            let contracts := deps.map fun (file, name) => ((t.files[file - 1]?).map (·.path) |>.getD #[], name)
            let contracts := if t.lockedRealm then (#[], JsHost.lockedContract) :: contracts else contracts
            let stop := ps.findIdx fun p => p.2.2.2.isNone
            let barrier := ps[stop]?.map fun p => (f, "evaluation", p.2.2.1, p.2.1, stop)
            ((key, JsClasses.evalChain (ps.toList.map (·.2.2.2)) contracts), barrier)
      let modEvals := entries.map Prod.fst
      -- The legacy host-free bootstrap has no channel for a barrier,
      -- intrinsic request or host effect. Never construct a partial heap.
      let globalStart : DefDecl :=
        if t.lockedRealm || !unlinked.isEmpty || !t.intrinsics.isEmpty || inits.length != allPieces.length then
          { params := 0, ty := JsHeap.heapTy, body := .fail JsHeap.heapTy "js.refused.module-evaluation-refused" }
        else JsClasses.startChain inits
      ([("js.heap.start0", JsClasses.startWith t tb (functionLength t)), ("js.heap.start", globalStart)] ++ selectors ++ modEvals ++ unbound, entries.filterMap Prod.snd)
  -- "translated" implies well typed and closed: a definition the kernel's checker does not type at its declared type, or
  -- that names a definition the program lacks, is refused (the rows settle, see `settleRows`)
  let progOf (rs : List (Construct × Except Refusal DefDecl)) : Program × Std.HashSet DefId :=
    let extra := (extraOf rs).1
    let prog := program (defs ++ extra ++ rs.filterMap fun (p : Construct × Except Refusal DefDecl) =>
      match p.2 with | .ok d => some (defId p.1.key, d) | .error _ => none)
    (prog, extra.foldl (fun ids p => ids.insert p.1) {})
  let rows ← settleRowsM P progOf t 0 (rows0.length + 1) rows0
  let (extra, barriers) ← P.span "js.run.extra" (fun _ => []) fun _ => extraOf rows
  P.span "js.run.constRows" (fun _ => []) fun _ =>
  { rows := rows, consts := defs, extra := extra, barriers := barriers,
    slots := (tb.cells.toList.map fun ci => (ci.idx, ci.decl, "cell")) ++
      (tb.functions.toList.zipIdx.map fun (f, i) => (tb.top + tb.cells.size + i, f.1.id, "function")),
    constRows := (cr.filter fun (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) => !cellDs.any (·.1.id == p.1.id)).map
      fun (p : NodeRec × String × Except Refusal (DefDecl × Sh × Flags)) => (p.1, p.2.2.map fun _ => ()) }

/-- Every construct of the program, translated (the module constants first, then the functions to a fixpoint). -/
def run (t : Tree) (a : TreeAnalysis t := {}) : Run := Id.run (runM Probe.none t a)

/-- Use the same fuel and schedule but no dirty sets or carried lookup tables. -/
def referenceTree (t : Tree) : Tree := t.forScan

def runFresh (t : Tree) : Run := Id.run (runM { Probe.none with fullRounds := true } (referenceTree t))

def sameRun (a b : Run) : Bool :=
  a.rows.isEqv b.rows (fun x y => x.1 == y.1 && sameOutcome (fun l r => decide (l = r)) x.2 y.2) &&
  decide (a.consts = b.consts) && decide (a.extra = b.extra) && a.barriers == b.barriers && a.slots == b.slots &&
  a.constRows.isEqv b.constRows (fun x y => x.1 == y.1 && sameOutcome (fun _ _ => true) x.2 y.2)

#guard (let c : Construct := ⟨"a", ⟨1,2,0,"f",0,3,1,0,0,0,0⟩⟩
        let row := fun n => (c, Except.ok (({ params := 0, ty := .int, body := .var n } : DefDecl), ({} : Flags)))
        let err := fun n => (c, Except.error (⟨"refused", n, none, none⟩ : Refusal))
        sameRound [row 0] [row 0] && !sameRound [row 0] [row 1] &&
        !sameRound [err 0] [err 1] &&
        !sameRound [err 0] [(c, .error ⟨"different",0, none, none⟩)] &&
        !sameRound [row 0] [({ c with node := { c.node with sym := 3 } }, (row 0).2)] &&
        !sameRound [row 0] [(c, .ok (⟨0,.int,.var 0⟩,{host := true}))] && !sameRound [row 0, err 0] [err 0, row 0])

/-- The translated definitions of a run, by definition id. -/
def defsOf (r : Run) : List (DefId × DefDecl) :=
  r.consts ++ r.extra ++ r.rows.filterMap fun (p : Construct × Except Refusal DefDecl) =>
    match p.2 with
    | .ok d => some (defId p.1.key, d)
    | .error _ => none

/-- The layer-3 outcome of a construct or a module constant: translated, or refused with its name and the location of
the refusal. -/
def outcome {α : Type} (t : Tree) : Except Refusal α → Verdict
  | .ok _ => { cls := .translated }
  | .error e => { cls := .refused, name := e.name, loc := locate t e.node }

/-- The text of a node starts with the given string (the source units of its file). -/
def textStarts (t : Tree) (n : NodeRec) (prefix_ : String) : Bool :=
  match t.srcs[n.file - 1]? with
  | some src =>
    let cs := prefix_.toList.map fun (c : Char) => UInt16.ofNat c.toNat
    (List.range cs.length).all fun i => src[n.start + i]? == cs[i]?
  | none => false

/-- The import or export declaration that contains an alias. -/
def declOf (t : Tree) (a : NodeRec) : Option NodeRec :=
  let rec up : Nat → Nat → Option NodeRec
    | 0, _ => none
    | fuel + 1, id =>
      match t.node? id with
      | some n => if n.kind == "ImportDeclaration" || n.kind == "ExportDeclaration" then some n else up fuel n.parent
      | none => none
  up 6 a.parent

/-- The names the project declares as an interface or a type alias, once (WG-6741): `aliasVerdict` scanned every node
of the program for each import or export name that does not resolve to a value. -/
def typeNamesOf (t : Tree) : Std.HashSet String :=
  t.nodes.foldl (fun (s : Std.HashSet String) d =>
    if d.kind == "InterfaceDeclaration" || d.kind == "TypeAliasDeclaration" then
      match t.nameSym? d.id with
      | some y => s.insert (t.symName y)
      | none => s
    else s) {}

/-- Whether the project declares one of the names as an interface or a type alias (`typeNames`: `typeNamesOf t`). -/
def declaresType (typeNames : Std.HashSet String) (names : List String) : Bool :=
  names.any typeNames.contains

/-- Whether an alias is a binding of a host module in the boundary (`JsHost.Boundary.imports`): an import of a module
outside the project (a package, an ambient module declaration), whose uses the translation carries as host handles
(WG-6978). The alias is then a host-boundary declaration entry, linked; an external binding the boundary does not
carry keeps its refusal. -/
def hostAlias (t : Tree) (hb : JsHost.Boundary) (a : NodeRec) : Bool :=
  let ids := (t.children a.id).filter (·.kind == "Identifier")
  match a.kind, ids with
  | "ImportClause", [x] => hb.imports.contains x.sym
  | "NamespaceImport", [x] => hb.imports.contains x.sym
  | "ImportSpecifier", [x] => hb.imports.contains x.sym
  | "ImportSpecifier", [_x, y] => hb.imports.contains y.sym
  | _, _ => false

/-- The verdict of an alias (an import or export specifier, a namespace import or export, a default import): the binding
it resolves to (`JsModules.resolveAlias`) is linked, or it is refused by its module refusal name. -/
def aliasVerdict (t : Tree) (typeNames : Std.HashSet String) (hb : JsHost.Boundary) (a : NodeRec) : Verdict :=
  if JsModules.typeOnlyAlias t a then { cls := .erased } else
  -- an import clause with no default binding (`import { a }`, `import * as n`) binds nothing itself: its specifiers do
  if a.kind == "ImportClause" && !(t.children a.id).any (·.kind == "Identifier") then
    { cls := .translated }
  else
  match JsModules.resolveAlias t (t.nodes.size + 1) a with
  | .decl _ => { cls := .translated }
  | .ns _ => { cls := .translated }
  | r =>
    -- a name with no value binding is type-only when the statement says `import type` / `export type` or the name is an
    -- interface or a type alias of the project: TypeScript erases it, and a value use would not have checked
    if declaresType typeNames (idents t a.id) && r == .missing then
      { cls := .erased }
    else match r with
      | .external =>
        if hostAlias t hb a then { cls := .translated }
        else { cls := .refused, name := "js.refused.external-module", loc := locate t a.id }
      | _ => { cls := .refused, name := "js.refused.unresolved-import", loc := locate t a.id }

/-- The first refused alias below a node, in source order: a module record that does not link (`av`: the verdict of an
alias). -/
def refusedAlias (t : Tree) (av : NodeRec → Verdict) : Nat → Nat → Option Verdict
  | 0, _ => none
  | fuel + 1, id =>
    (t.children id).findSome? fun c =>
      if JsModules.isAlias c.kind then
        let v := av c
        if v.cls == .refused then some v else none
      else refusedAlias t av fuel c.id

/-- The module structure: a module record (WG-6619) links, or is refused by its module refusal name. `none` for a node
that is not module structure (`av`: the verdict of an alias, `aliasVerdict`). -/
def moduleVerdict (t : Tree) (av : NodeRec → Verdict) (n : NodeRec) : Option Verdict :=
  let linked : Verdict := { cls := .translated }
  if t.runtimeRequests.getD n.id false && unlinkedRequest t n then
    some { cls := .refused, name := "js.refused.external-module", loc := locate t n.id }
  else if JsModules.isAlias n.kind then some (av n)
  else if n.kind == "ImportDeclaration" || n.kind == "ExportDeclaration" || n.kind == "NamedImports" || n.kind == "NamedExports" then
    some ((refusedAlias t av (t.nodes.size + 1) n.id).getD linked)
  else if n.kind == "ExportAssignment" then
    some (match permanentName t n with
      | some nm => { cls := .refused, name := nm, loc := locate t n.id }
      | none => linked)
  else if n.kind == "ImportEqualsDeclaration" then some { cls := .refused, name := "js.refused.import-equals", loc := locate t n.id }
  else if n.kind == "ExternalModuleReference" then
    -- the specifier of an import type (`typeof import("m")`, `import("m").T`) is type-level syntax, erased with its
    -- type (WG-6978); a module reference elsewhere (`import X = require("m")`) is an external module binding
    if ((t.node? n.parent).map (·.kind)).getD "" == "ImportType" then some { cls := .erased }
    else some { cls := .refused, name := "js.refused.external-module", loc := locate t n.id }
  else if n.kind == "ExportKeyword" || n.kind == "DefaultKeyword" then some linked
  else none

/-- The refusal of a runtime node that no construct or module constant contains: a module-level statement or binding
that layer 3 does not translate, or a kind outside the increment. -/
def leftoverVerdict (t : Tree) (n : NodeRec) : Verdict :=
  let name :=
    match permanentName t n with
    | some nm => nm
    | none =>
      if n.kind == "Decorator" then "js.refused.decorator"
      else if n.kind == "RegularExpressionLiteral" then "js.refused.regular-expression-literal"
      else if n.kind == "VariableDeclaration" then "js.refused.module-binding"
      else if coveredKinds.contains n.kind then "js.refused.module-statement"
      else todoOf n.kind
  { cls := .refused, name := name, loc := locate t n.id }

/-- The construct or module constant that contains a node (the nearest one, walking up through the parents). -/
def ownerOf (t : Tree) (owners : Std.HashMap Nat Verdict) : Nat → Nat → Option Verdict
  | 0, _ => none
  | fuel + 1, id =>
    match owners.get? id with
    | some v => some v
    | none =>
      match t.node? id with
      | some p => if p.parent == 0 || p.parent == id then none else ownerOf t owners fuel p.parent
      | none => none

/-- Node kinds that occur only in type positions: a runtime-kind node below one of them (a parameter of a method
signature, a type-variable constraint) is type syntax TypeScript erases, never runtime code. -/
def typeOnlyKinds : List String :=
  ["InterfaceDeclaration", "TypeAliasDeclaration", "MethodSignature", "PropertySignature", "IndexSignature",
   "CallSignature", "ConstructSignature", "FunctionType", "ConstructorType", "TypeLiteral", "TypeParameter"]

/-- A function, method, constructor or accessor declaration with no body (an overload or ambient signature): it
contributes no runtime code; TypeScript emits only the implementation. -/
def sigOnlyKind (t : Tree) (n : NodeRec) : Bool :=
  ["FunctionDeclaration", "MethodDeclaration", "Constructor", "GetAccessor", "SetAccessor"].contains n.kind &&
    !(t.children n.id).any (·.kind == "Block")

/-- Whether a node sits in a type-only context (below a `typeOnlyKinds` node, a signature-only declaration, or an
ambient declaration): TypeScript erases it and the host boundary declares it, so no runtime verdict of its own. -/
def erasedContextF : Nat → Tree → Nat → Bool
  | 0, _, _ => false
  | fuel + 1, t, id =>
    match t.node? id with
    | none => false
    | some n =>
      if n.kind == "SourceFile" then false
      else if typeOnlyKinds.contains n.kind || sigOnlyKind t n then true
      else erasedContextF fuel t n.parent

def erasedContext (t : Tree) (n : NodeRec) : Bool :=
  JsClasses.isAmbient t n || erasedContextF (t.nodes.size + 1) t n.id

/-- The aggregate verdict of a declaration group (the declarations of one statement or namespace block): the first
refusal in source order when one is refused, else translated; `none` for an empty group. The group node counts
translated only when every declaration in it translated (WG-6979: census and translation agree). -/
def aggVerdict (vs : List Verdict) : Option Verdict :=
  match vs.find? (·.cls == .refused) with
  | some v => some v
  | none => if vs.isEmpty then none else some { cls := .translated }

/-- The verdict of every node of the checked program: the one classification both censuses report. A lexical or erased
node keeps its syntax class; a runtime node takes the layer-3 outcome of the construct or module constant that contains
it, else its module record, else it is a leftover (named).

The verdict of each alias is computed once (WG-6741): an alias is judged as itself and again from each of the
declaration and the named list that contain it.

A declaration group whose members are translated individually (a top-level `export const` statement and its list, a
namespace block and its declaration, an enum whose constant table the member reads compile from) carries that outcome
at the group node too (WG-6979): the statement or block is translated exactly when its declarations are, because the
initialisation pieces and constant definitions that carry them run in module evaluation. A runtime node in a
type-only or ambient context is erased, as TypeScript erases it. -/
def verdictMap (t : Tree) (r : Run) (a : TreeAnalysis t := {}) : Std.HashMap Nat Verdict :=
  let typeNames := typeNamesOf t
  let hb := a.boundary.read t.copyChildren
  -- the declaration files verified to hold declarations only (WG-6978, `JsAmbient`): their runtime nodes are
  -- host-boundary declaration entries, accounted below; a `.d.ts` file that fails the check keeps the ordinary
  -- verdicts, so a runtime statement in one still refuses by name
  let dtsFiles : Std.HashSet Nat :=
    t.files.foldl (fun (s : Std.HashSet Nat) f => if JsAmbient.declarationsOnly t f.idx then s.insert f.idx else s) {}
  -- the verified `declare module`/`declare global` subtrees (WG-6978): a runtime node is accounted as a
  -- host-boundary declaration entry when it is one of these declarations or a descendant of one (the block's
  -- members included), exactly as a verified declaration file's nodes are
  let declMods : Std.HashSet Nat :=
    t.nodes.foldl (fun (s : Std.HashSet Nat) n => if JsAmbient.declModule t n then s.insert n.id else s) {}
  let rec inDeclMod : Nat → NodeRec → Bool
    | 0, _ => false
    | fuel + 1, n =>
      declMods.contains n.id ||
        (n.parent != 0 && n.parent != n.id && ((t.node? n.parent).any fun p => inDeclMod fuel p))
  let aliasVs : Std.HashMap Nat Verdict := t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) n =>
    if JsModules.isAlias n.kind then m.insert n.id (aliasVerdict t typeNames hb n) else m) {}
  let av (n : NodeRec) : Verdict := match aliasVs.get? n.id with | some v => v | none => aliasVerdict t typeNames hb n
  let baseOwners : Std.HashMap Nat Verdict :=
    r.constRows.foldl (fun (m : Std.HashMap Nat Verdict) (p : NodeRec × Except Refusal Unit) => m.insert p.1.id (outcome t p.2))
      (r.rows.foldl (fun (m : Std.HashMap Nat Verdict) (p : Construct × Except Refusal DefDecl) =>
        m.insert p.1.node.id (outcome t p.2)) {})
  -- an enum declaration: its members' constant table is what every member read compiles from (`enumEntries`), so the
  -- declaration carries that translation's outcome
  let enumOwners : Std.HashMap Nat Verdict := t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) n =>
    if n.kind == "EnumDeclaration" && !JsClasses.isAmbient t n then
      let members := (t.children n.id).filter (·.kind == "EnumMember")
      let (r', _) := TM.runR (enumEntries t (t.nodes.size + 1) members [])
      m.insert n.id (outcome t r')
    else m) baseOwners
  -- a top-level variable statement and its lists: the aggregate of their declarations' outcomes
  let stmtOwners : Std.HashMap Nat Verdict := t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) n =>
    if n.kind == "VariableStatement" && ((t.node? n.parent).any (fun p => p.kind == "SourceFile" || p.kind == "ModuleBlock")) then
      let lists := (t.children n.id).filter (·.kind == "VariableDeclarationList")
      let declsOf (l : NodeRec) : List NodeRec := (t.children l.id).filter (·.kind == "VariableDeclaration")
      let withLists := lists.foldl (fun (m : Std.HashMap Nat Verdict) l =>
        let vs := (declsOf l).filterMap fun d => enumOwners.get? d.id
        if vs.length == (declsOf l).length then
          match aggVerdict vs with
          | some v => m.insert l.id v
          | none => m
        else m) m
      let allDecls := lists.flatMap declsOf
      let vsAll := allDecls.filterMap fun d => enumOwners.get? d.id
      if vsAll.length == allDecls.length && !allDecls.isEmpty then
        match aggVerdict vsAll with
        | some v => withLists.insert n.id v
        | none => withLists
      else withLists
    else m) enumOwners
  -- a namespace block: the aggregate of its runtime declarations' outcomes; the module declaration mirrors its block
  let blockOwners : Std.HashMap Nat Verdict := t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) n =>
    if n.kind == "ModuleBlock" && m.contains n.parent then
      match m.get? n.parent with
      | some v => m.insert n.id v
      | none => m
    else if n.kind == "ModuleBlock" then
      let considered := (t.children n.id).filter (fun k =>
        ["FunctionDeclaration", "ClassDeclaration", "VariableStatement", "EnumDeclaration"].contains k.kind)
      let vs := considered.filterMap fun k => m.get? k.id
      if !considered.isEmpty && vs.length == considered.length then
        match aggVerdict vs with
        | some v => m.insert n.id v
        | none => m
      else m
    else m) stmtOwners
  let owners : Std.HashMap Nat Verdict := t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) n =>
    if n.kind == "ModuleDeclaration" then
      match (t.children n.id).find? (·.kind == "ModuleBlock") with
      | some b => match m.get? b.id with
        | some v => m.insert n.id v
        | none => m
      | none => m
    else m) blockOwners
  t.nodes.foldl (fun (m : Std.HashMap Nat Verdict) (n : NodeRec) =>
    let parentKind := ((t.node? n.parent).map (·.kind)).getD ""
    let v : Verdict :=
      match synIn parentKind n.kind with
      | .lexical => { cls := .lexical }
      | .erased => { cls := .erased }
      | .runtime =>
        -- a node of a verified declaration file, or of a verified `declare module`/`declare global` subtree, is a
        -- host-boundary declaration entry (WG-6978): accounted one-for-one as translated, never erased silently.
        -- Runtime syntax in an UNVERIFIED ambient file keeps its leftover refusal (ambient-dts-bad): only
        -- type-only/signature-only contexts erase here (`erasedContextF`, without the blanket ambient arm).
        if dtsFiles.contains n.file || inDeclMod (t.nodes.size + 1) n then
          { cls := .translated }
        else
        match ownerOf t owners t.nodes.size n.id with
        | some v => v
        | none => if erasedContextF (t.nodes.size + 1) t n.id then { cls := .erased } else (moduleVerdict t av n).getD (leftoverVerdict t n)
    m.insert n.id v) {}

/-- The final failed edge per construct, plus grouped endpoints. Ids use
the same checked tree as the export. Preserve the immediate refusal and
its source node even when a transitive prerequisite is missing or cyclic. -/
def blockerReport (rows : List (Construct × Except Refusal DefDecl)) : List String := Id.run do
  let failures := rows.filterMap fun (cn, verdict) => match verdict with
    | .error e => some (cn, e)
    | .ok _ => none
  let graph := Blockers.index (failures.toArray.map fun (cn, e) => (cn.node.id, e.via))
  let tag : Blockers.EndKind → String
    | .terminal => "stop"
    | .missing => "missing"
    | .cycle => "cycle"
    | .ambiguous => "ambiguous"
  let ranked := graph.counts.toArray.qsort fun a b =>
    a.2 > b.2 || (a.2 == b.2 && a.1.id < b.1.id)
  let mut lines := #[]
  for (ep, count) in ranked do
    lines := lines.push s!"IMPACT {count} {tag ep.kind} {ep.id}"
  -- Preserve *all* potential effects for an ambiguous read. Share equal
  -- sets in this report only, since many readers can use the same cell.
  let mut sets : Std.HashMap (Array Nat) Nat := {}
  for (cn, e) in failures do
    if let some (decl, sites) := e.stateBlockers then
      let setId := sets.getD sites sets.size
      unless sets.contains sites do
        sets := sets.insert sites setId
        let ids := String.intercalate "," (sites.toList.map toString)
        lines := lines.push s!"EFFECTS {setId} {sites.size} {ids}"
      lines := lines.push s!"STATE {cn.node.id} {e.node} {decl} {setId}"
    let ep := graph.ends.getD cn.node.id ⟨.missing, cn.node.id⟩
    let target := e.via.map toString |>.getD "-"
    lines := lines.push s!"CAUSE {cn.node.id} {target} {tag ep.kind} {ep.id} {e.name} {e.node} {cn.key}"
  return lines.toList

/-- Static references in the settled native body. A reference is observable
evidence of representation, even on a dormant branch. It never certifies
that a call occurred, that a method was unchanged, or that a host answered. -/
private inductive Observation where
  | operation (kind : String)
  | named (id : DefId)
  | slot (idx : Nat)
  | closure (bits : UInt64)
  deriving BEq

private def observeRef (id : DefId) (acc : List Observation) : List Observation :=
  match id with
  | "js.regex.alloc" => .operation "regexp-literal" :: acc
  | "js.realm.getMethodValue" => .operation "regexp" :: acc
  | "js.regex.exec" | "js.regex.test" | "js.regex.matchAll" | "js.regex.replaceTpl"
  | "js.regex.replaceFn" | "js.regex.split" | "js.regex.search" => .operation "regexp-specialized" :: acc
  | "js.heap.symFor" | "js.heap.symNew" => .operation "symbol-specialized" :: acc
  | "js.host.reqH" | "js.host.reqV" | "js.host.clockH" | "js.host.clockV"
  | "js.host.globalH" | "js.host.globalV" | "js.host.loadModuleH" | "js.host.loadModuleV" =>
    .operation "external" :: acc
  | "js.host.applyH" | "js.host.applyV" | "js.host.getH" | "js.host.getV"
  | "js.host.setH" | "js.host.setV" | "js.host.methodH" | "js.host.methodV"
  | "js.host.newH" | "js.host.newV" | "js.host.iterElemsH" | "js.host.iterElemsV" =>
    .operation "external-maybe" :: acc
  | _ => if id.startsWith "js.def:" || id.startsWith "js.unbound:" then .named id :: acc else acc

private def observations : Nat → Expr → List Observation → List Observation
  | 0, _, acc => .operation "incomplete" :: acc
  | fuel + 1, e, acc =>
    match e with
    | .var _ | .lit _ | .fail _ _ => acc
    | .ref id _ => observeRef id acc
    | .fn _ _ _ b => observations fuel b acc
    | .app (.ref "js.realm.bindingAt" []) (.lit (.bytes key))
    | .app (.ref "js.realm.binding" []) (.lit (.bytes key)) =>
      if key == JsNum.unitsLE (asciiUnits "Symbol") then .operation "symbol" :: acc
      else if key == JsNum.unitsLE (asciiUnits "RegExp") then .operation "regexp-binding" :: acc
      else .operation "realm-binding" :: acc
    | .app (.ref "js.classes.allocFunction" []) (.lit (.f64 bits)) => .closure bits :: acc
    | .app f a | .letE f a => observations fuel a (observations fuel f acc)
    | .con ty [] 13 [.lit (.int i)] =>
      if ty == JsLib.valueId && i >= 0 then .slot i.toNat :: acc else acc
    | .con _ _ _ args | .prim _ args => args.foldl (fun s a => observations fuel a s) acc
    | .case s alts => alts.foldl (fun a b => observations fuel b a) (observations fuel s acc)
    | .ite c t f => observations fuel f (observations fuel t (observations fuel c acc))
    | .perform op a =>
      observations fuel a (if op == JsHost.hostEff then .operation "external-perform" :: .operation "external" :: acc else acc)

/-- Record only edges witnessed in the emitted kernel expressions. Module
cells and function slots come from the starting heap layout. Closure codes
are the exact binary64 code literals emitted at allocation. No source spelling
or previously failed edge is used to infer a dependency. -/
def dispatchReport (r : Run) : List String := Id.run do
  let mut ids : Std.HashMap DefId Nat := {}
  let mut codes : Std.HashMap UInt64 Nat := {}
  let mut admitted : Std.HashSet Nat := {}
  let mut lines := #[]
  for (cn, result) in r.rows do
    if result.isOk then
      let node := cn.node.id
      lines := lines.push s!"DEFINITION {node} {cn.key}"
      admitted := admitted.insert node
      codes := codes.insert (JsClasses.f64Of node) node
      let name := defId cn.key
      if !ids.contains name then ids := ids.insert name node
  for (name, d) in r.extra do
    if name.startsWith "js.unbound:" then
      if let .app (.ref target []) _ := d.body then
        if let some node := ids.get? target then ids := ids.insert name node
  let slots : Std.HashMap Nat (Nat × String) := r.slots.foldl (fun m p =>
    if admitted.contains p.2.1 then m.insert p.1 p.2 else m) {}
  for (cn, result) in r.rows do
    let .ok d := result | continue
    let node := cn.node.id
    for obs in (observations 100000000 d.body []).eraseDups do
      match obs with
      | .operation kind => lines := lines.push s!"DISPATCH {node} {kind} {cn.key}"
      | .named name =>
        if let some target := ids.get? name then lines := lines.push s!"DEF-EDGE {node} {target} reference"
      | .slot idx =>
        if let some (target, role) := slots.get? idx then lines := lines.push s!"DEF-EDGE {node} {target} {role}"
      | .closure bits =>
        if let some target := codes.get? bits then lines := lines.push s!"DEF-EDGE {node} {target} closure"
  return lines.toList

#guard (observations 12
  (libApp2 "js.realm.binding" (strLitE (asciiUnits "Symbol")) (.var 0)) [] == [.operation "symbol"])
#guard (observations 12
  (libApp2 "js.realm.binding" (strLitE (asciiUnits "RegExp")) (.var 0)) [] == [.operation "regexp-binding"])
#guard (observations 12 (JsLib.refV (JsLib.intLit 17)) [] == [.slot 17])

/-- Report link failures and runtime barriers even when an earlier throw
can prevent the barrier from being reached. Absence does not prove execution. -/
def entryBlockers (t : Tree) (r : Run) : List String :=
  dispatchReport r ++ r.barriers.flatMap fun (entry, phase, file, pos, prior) =>
    [s!"ENTRY-BLOCKED {entry} {t.fileName entry}",
     s!"ENTRY-BARRIER {entry} {phase} {file} {pos} {prior} {t.fileName file}"]

/-- The census report: refused node names (from the verdicts), then one line per construct, and the coverage. -/
def report (path : String) (t : Tree) (rows : List (Construct × Except Refusal DefDecl)) (vmap : Std.HashMap Nat Verdict) : List String :=
  let verdictOf (n : NodeRec) : Verdict := (vmap.get? n.id).getD { cls := .lexical }
  let refusedNames := t.nodes.toList.filterMap fun n => if (verdictOf n).cls == .refused then some (verdictOf n).name else none
  let nodeLines := (countsSorted refusedNames).map fun (p : String × Nat) => s!"NAME {p.2} {p.1}"
  let nodeCls (c : Cls) : Nat := (t.nodes.toList.filter fun n => (verdictOf n).cls == c).length
  let refused := rows.filterMap (fun (p : Construct × Except Refusal DefDecl) =>
    match p.2 with | .ok _ => none | .error e => if isClosureT t p.1.node then none else some (e.name))
  let isFn (p : Construct × Except Refusal DefDecl) : Bool := p.1.node.kind == "FunctionDeclaration" && !t.closureFns.contains p.1.node.id
  let isCls (p : Construct × Except Refusal DefDecl) : Bool := p.1.node.kind == "ClassDeclaration"
  let okc (xs : List (Construct × Except Refusal DefDecl)) : Nat :=
    (xs.filter (fun (p : Construct × Except Refusal DefDecl) => match p.2 with | .ok _ => true | .error _ => false)).length
  let fns := rows.filter isFn
  let clss := rows.filter isCls
  let isClo (p : Construct × Except Refusal DefDecl) : Bool := isClosureT t p.1.node
  let isIni (p : Construct × Except Refusal DefDecl) : Bool := isInitNode p.1.node
  let mems := rows.filter fun p => !isFn p && !isCls p && !isClo p && !isIni p
  let inis := rows.filter isIni
  let clos := rows.filter isClo
  let head := s!"CENSUS {path} files={t.files.size} nodes={t.nodes.size} constructs={rows.length} functions={fns.length} translated={okc fns} refused={fns.length - okc fns} classes={clss.length} classes-translated={okc clss} classes-refused={clss.length - okc clss} members={mems.length} members-translated={okc mems} members-refused={mems.length - okc mems} closures={clos.length} closures-translated={okc clos} closures-refused={clos.length - okc clos} inits={inis.length} inits-translated={okc inis}"
  let classes := s!"NODES translated={nodeCls .translated} refused={nodeCls .refused} erased={nodeCls .erased} lexical={nodeCls .lexical}"
  let stop := (countsSorted refused).map fun (p : String × Nat) => s!"STOP {p.2} {p.1}"
  -- the evidence class of a translated construct (WG-6643): exact, or host-relative when it may make a host request (its
  -- type has the host effect); a host-relative construct is exact only given the host's answers, never counted as exact
  let hostRel (p : Construct × Except Refusal DefDecl) : Bool :=
    match p.2 with | .ok d => JsHost.performsHost d.ty | .error _ => false
  let nHost := if t.lockedRealm then okc rows else (rows.filter hostRel).length
  let evidence := s!"EVIDENCE exact={okc rows - nHost} host-relative={nHost} refused={rows.length - okc rows}"
  let perConstruct := rows.map fun (p : Construct × Except Refusal DefDecl) =>
    match p.2 with
    | .ok d => if JsHost.performsHost d.ty then s!"HOST-RELATIVE {p.1.key}" else s!"TRANSLATED {p.1.key}"
    | .error e => s!"REFUSED {p.1.key} {e.name} at {t.fileName p.1.node.file}:{(t.node? e.node).map (·.line) |>.getD 0}:{(t.node? e.node).map (·.col) |>.getD 0}"
  [head, evidence, classes] ++ nodeLines ++ stop ++ perConstruct ++ blockerReport rows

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

-- Compare against the scan path on a hand-built tree. Two interfaces with
-- the same spelling contribute different members. A nested signature still
-- counts, but a property, an unnamed signature and a class method do not.
private def checkSemanticIndex : Bool := Id.run do
  let node := fun (id parent : Nat) (kind : String) (sym : Nat) =>
    (⟨1, id, parent, kind, id, id + 1, 1, id, 0, sym, 0⟩ : NodeRec)
  let ns := #[node 1 0 "SourceFile" 0, node 2 1 "InterfaceDeclaration" 0, node 3 2 "Identifier" 1,
    node 4 2 "TypeLiteral" 0, node 5 4 "MethodSignature" 0, node 6 5 "Identifier" 2,
    node 7 1 "InterfaceDeclaration" 0, node 8 7 "Identifier" 3, node 9 7 "MethodSignature" 0,
    node 10 9 "Identifier" 4, node 11 7 "PropertySignature" 0, node 12 11 "Identifier" 5,
    node 13 1 "ClassDeclaration" 0, node 14 13 "Identifier" 6, node 15 13 "MethodDeclaration" 0,
    node 16 15 "Identifier" 2, node 17 15 "Parameter" 0, node 18 17 "Identifier" 7,
    node 19 7 "MethodSignature" 0, node 20 19 "Identifier" 0, node 21 1 "ImportSpecifier" 0,
    { (node 22 1 "VariableDeclaration" 0) with start := 21 }]
  let symbols := #["A", "first", "A", "second", "prop", "B", "p"].mapIdx fun i s =>
    (⟨i+1, utf16Units s, 0, 1, 0⟩ : SymRec)
  let types := #["A", "B", "C", "A<T>"].mapIdx fun i s => (⟨i+1, utf16Units s, 0⟩ : TypeRec)
  let indexed := Tree.ofSource { records := ns, syms := symbols, types, files := #[], texts := {} }
  let scan := indexed.forScan
  let some th := indexed.indexes.semantics | return false
  let ix := th.get
  unless ix.named "InterfaceDeclaration" "A" == #[2,7] &&
      ix.membersOf 2 "MethodSignature" "first" == #[5] &&
      (ix.membersOf 7 "MethodSignature" "first").isEmpty &&
      ix.declarations 2 == #[5,15] do return false
  for ty in [0,1,2,3,4] do
    let recv := { (node 23 1 "Identifier" 0) with ty }
    for key in ["first", "second", "prop", "", "missing"] do
      let expected := ty == 1 && (key == "first" || key == "second")
      unless ifaceMethod { t := indexed } recv key == expected &&
          ifaceMethod { t := scan } recv key == expected do return false
  for name in ["A","B","C",""] do
    unless indexed.declaresTypeNamed name == scan.declaresTypeNamed name do return false
  for (f,p,s) in [(1,17,7),(1,17,2),(2,17,7),(1,18,7)] do
    unless indexed.hasParameter f p s == scan.hasParameter f p s do return false
  let prior := indexWalks (withAliasMemo indexed) [2]
  let changed := Tree.ofSource { prior.toTreeSource with
    syms := symbols.modify 1 fun s => { s with name := utf16Units "renamed" } }
  -- Reparent the method without changing its ID. Child lists, descendant
  -- walks and the membership index must all agree with the new parent.
  let moved := Tree.ofSource { prior.toTreeSource with
    records := ns.modify 4 fun n => { n with parent := 13 } }
  unless (descendants prior 2).any (·.id == 5) && !(descendants moved 2).any (·.id == 5) &&
      (moved.children 13).any (·.id == 5) &&
      !prior.indexes.aliasMemo.isEmpty && moved.indexes.aliasMemo.isEmpty &&
      moved.indexes.walks.isEmpty && moved.indexes.childLists.isNone do return false
  let recv := { (node 23 1 "Identifier" 0) with ty := 1 }
  return indexed.hasParameter 1 17 7 && (declIndex indexed).get? (1,21) == some 22 &&
    (declIndex scan).get? (1,21) == some 22 &&
    !ifaceMethod { t := moved } recv "first" && !ifaceMethod { t := moved.forScan } recv "first" &&
    !ifaceMethod { t := changed } recv "first" && ifaceMethod { t := changed } recv "renamed" &&
    ifaceMethod { t := changed.forScan } recv "renamed" && ifaceMethod { t := indexed } recv "first"

#guard checkSemanticIndex

-- Keep path, node ID, symbol ID and counts constant across an edit. Both
-- the host origin and binding position change. A stale shared result
-- would answer at least one query incorrectly in the second pass.
private def checkAnalysisInputs : Bool := Id.run do
  let n : NodeRec := ⟨1, 1, 0, "VariableDeclaration", 3, 5, 1, 1, 0, 1, 0⟩
  let t := indexWalks (Tree.ofSource
    { records := #[n], texts := {}, files := #[],
      syms := #[⟨1, utf16Units "binding", 0, 1, 3⟩], origins := ({} : Std.HashMap Nat String).insert 1 "lib/lib.es5.d.ts" }) [1]
  let t' := Tree.ofSource { t.toTreeSource with records := #[{ n with start := 4 }], origins := t.origins.insert 1 "lib/lib.dom.d.ts" }
  unless t'.indexes.walks.isEmpty && t'.indexes.childLists.isNone && t'.indexes.aliasMemo.isEmpty &&
      (declIndex t') == declIndex t'.forScan do return false
  let a : TreeAnalysis t := {}
  let b : TreeAnalysis t' := {}
  for fresh in [false, true, false] do
    unless !(a.boundary.read fresh).syms.contains 1 && (b.boundary.read fresh).syms.contains 1 &&
        (a.declarations.read fresh).get? (1,3) == some 1 && !(b.declarations.read fresh).contains (1,3) &&
        (b.declarations.read fresh).get? (1,4) == some 1 do return false
  return true

#guard checkAnalysisInputs

-- The symbol names an overload signature. Both value uses resolve to the
-- single implementation, after the cells, on both table lookup paths.
private def checkModuleFunctions : Bool := Id.run do
  let node := fun (id parent : Nat) (kind : String) (sym : Nat) =>
    (⟨1, id, parent, kind, id, id + 1, 1, id, 0, sym, 0⟩ : NodeRec)
  let impl := node 4 1 "FunctionDeclaration" 0
  let t := Tree.ofSource
    { records := #[node 1 0 "SourceFile" 0, node 2 1 "FunctionDeclaration" 0, node 3 2 "Identifier" 1,
        impl, node 5 4 "Identifier" 1, node 6 4 "Block" 0, node 7 1 "ArrayLiteralExpression" 0,
        node 8 7 "Identifier" 1, node 9 7 "Identifier" 1],
      texts := {}, syms := #[⟨1, utf16Units "pick", 16, 1, 2⟩], files := #[] }
  let fs := moduleFunctions t (declIndex t) (constructs t)
  unless fs == #[(impl, "pick")] do return false
  let tb : JsClasses.Table :=
    { cells := #[{ decl := 10, idx := JsHeap.intrinsicPrototypes.length, file := 1, hasInit := false }], functions := fs }
  return [tb, tb.withIndex t].all fun table =>
    table.functionIndex? 4 == some (JsHeap.intrinsicPrototypes.length + 1) && table.functionIndex? 2 == none

#guard checkModuleFunctions

-- The two starting points in a cycle need different first witnesses. The
-- shared graph must retain that order and distinguish a leaf from absence.
private def checkDanglingAnalysis : Bool := Id.run do
  let decl := fun (e : Expr) => ({ params := 0, ty := default, body := e } : DefDecl)
  let edge := fun (missing next : DefId) =>
    decl (.app (.ref missing []) (.app (.ref next []) (.ref "leaf" [])))
  let lookup := fun (k : DefId) =>
    if k == "a" then some (edge "x" "b")
    else if k == "b" then some (edge "y" "a")
    else if k == "leaf" then some (decl (.var 0)) else none
  let p : Program := { type? := fun _ => none, eff? := fun _ => none, def? := lookup }
  let ds := ["a", "b", "a", "leaf"].map fun k => decl (.ref k [])
  let (bad, graph) := danglingGraph p ds
  let cold := danglingRoots p bad ds 60
  return cold == [("y", 2), ("x", 1)] && !bad.contains "leaf" &&
    graph.get? "leaf" == some [] && danglingRoots p bad ds 60 (some graph) == cold

#guard checkDanglingAnalysis

-- A dispatcher can close over its own users as well as a broken cycle.
-- Rebuilding it must spare a valid user, while a permanent missing edge
-- inside the dispatcher itself must still refuse that same user.
private def checkSettlement : Bool := Id.run do
  let decl := fun (e : Expr) => ({ params := 0, ty := .bool, body := e } : DefDecl)
  let row := fun (id : Nat) (key : String) (body : Expr) =>
    ((⟨key, ⟨1, id, 0, "FunctionDeclaration", 0, 1, 1, 1, 0, 0, 0⟩⟩ : Construct),
      (.ok (decl body) : Except Refusal DefDecl))
  let dep := fun (key : String) => Expr.ref (defId key) []
  let rows := [row 1 "user" (.ref "dispatch" []), row 2 "a" (dep "b"),
    row 3 "b" (.ite (.lit (.bool true)) (dep "a") (dep "missing")),
    row 4 "invalid" (.lit .unit), row 5 "caller" (dep "invalid")]
  let t := Tree.ofSource { records := #[], texts := {}, syms := #[], files := #[] }
  let build (permanent : Bool) (rs : List (Construct × Except Refusal DefDecl)) : Program × Std.HashSet DefId :=
    let defs := rs.filterMap fun (cn, r) => r.toOption.map fun d => (defId cn.key, d)
    let arm := if permanent || defs.any (·.1 == defId "a") then dep "a"
               else Expr.fail .bool "js.refused.dangling-definition"
    let dispatch := decl (.ite (.lit (.bool true)) (dep "user") arm)
    ({ type? := fun _ => none, eff? := fun _ => none, def? := fun k =>
      if k == "dispatch" then some dispatch else (defs.find? (·.1 == k)).map Prod.snd },
      ({} : Std.HashSet DefId).insert "dispatch")
  for fresh in [false, true] do
    for permanent in [false, true] do
      let settled := Id.run (settleRowsM { Probe.none with fullRounds := fresh } (build permanent) t 0 (rows.length + 1) rows)
      let reasons := settled.map fun p => match p.2 with | .ok _ => "" | .error e => e.name
      let missing := "js.refused.dangling-definition"
      unless reasons == [if permanent then missing else "", missing, missing, "js.refused.ill-typed-translation", missing] do
        return false
  return true

#guard checkSettlement

-- A member decorator observes its class's other members. Its refusal
-- can invalidate readers even if no ordinary initializer changes.
private def checkReadScopes : Bool := Id.run do
  let node := fun (id parent : Nat) (kind : String) =>
    (⟨1, id, parent, kind, id, id + 1, 1, id, 0, 0, 0⟩ : NodeRec)
  let cls := node 1 0 "ClassDeclaration"
  let ctor := node 2 1 "Constructor"
  let field := node 3 1 "PropertyDeclaration"
  let dec := node 4 3 "Decorator"
  let mid := node 5 0 "ClassDeclaration"
  let base := node 6 0 "ClassDeclaration"
  let stop := node 7 0 "ClassDeclaration"
  let arrow := node 8 2 "ArrowFunction"
  let sup := node 9 8 "SuperKeyword"
  let t := Tree.ofSource
    { records := #[cls, ctor, field, dec, mid, base, stop, arrow, sup],
      texts := {}, syms := #[], files := #[] }
  let cl : JsClasses.ClassInfo :=
    { node := cls, key := "C", idx := 0, ctor := some ctor, decNode := some dec, super? := some 1 }
  let chain : Array JsClasses.ClassInfo :=
    #[cl, { node := mid, key := "M", idx := 1, super? := some 2 },
      { node := base, key := "B", idx := 2, super? := some 3 },
      { node := stop, key := "S", idx := 3, ctor := some (node 10 7 "Constructor") }]
  let tb : JsClasses.Table := { classes := chain, inits := #[{ node := 4, file := 1 }] }
  let scope := readScopes t (tb.withIndex t)
  return scope ctor == [cls, mid, base] && scope arrow == [cls, mid, base] &&
    scope mid == [mid, base] && scope dec == [cls] && scope field == [field] &&
    (initializerIds tb [⟨"C#dec", dec⟩]).contains dec.id

#guard checkReadScopes

-- Both orders matter in a cycle. Missing entries cannot witness a read,
-- repeated nodes retain their first rank and equal offsets use the tie rule.
#guard (let ix := OrderIndex.ofList [3, 1, 3, 2]
        ix.rank 3 == 0 && ix.rank 4 == 4 && ix.contains 1 && !ix.contains 4 &&
        ix.before 3 1 false && !(ix.before 1 3 true) && !(ix.before 4 2 true) &&
        ix.before 1 1 true && !(ix.before 1 1 false) &&
        (OrderIndex.ofList [1, 3]).before 1 3 false)

end TypeScriptPlugin.JsCensus

-- Every library definition is closed under the library program: each name it uses is defined (WG-6628). A library
-- definition that calls a missing one fails the build, as the typing guard in JsTranslate does for the types.
#guard ((TypeScriptPlugin.JsLib.defs ++ TypeScriptPlugin.JsLibStd.defs ++ TypeScriptPlugin.JsCompare.defs ++
    TypeScriptPlugin.JsStrings.defs ++ TypeScriptPlugin.JsArrays.defs ++ TypeScriptPlugin.JsHeap.defs ++ TypeScriptPlugin.JsCollections.defs ++ TypeScriptPlugin.JsSymbols.defs ++ TypeScriptPlugin.JsIter.defs ++ TypeScriptPlugin.JsHost.defs ++
      TypeScriptPlugin.JsHost.liftHost TypeScriptPlugin.JsTranslate.libraryDefs TypeScriptPlugin.JsHost.hofSeeds).filter
      fun p => !(TypeScriptPlugin.JsCensus.missingDefsOf (TypeScriptPlugin.JsTranslate.program []) p.2).isEmpty).isEmpty
