import TypeScriptPlugin.JsTree
/-!
# ECMAScript module records and linking (ECMA-262 16.2, WG-6619)

Each project file is a module record: its root node (`SourceFile`) is the module, its import declarations are its
requested modules, and its exports are the declarations marked `export`, the `export { a as b }` specifiers, the
`export ... from` declarations, the `export * from` declarations (star exports) and the default export.

The checker's symbol of an identifier that names an import is the local alias, not the binding it refers to, so the
translation resolves an alias to the binding the exporting module provides, following the specification:

* `ResolveExport` (16.2.1.6.3): the module's own exports first; then, for a name other than `default`, the star
  exports, which must agree (two different bindings make the name ambiguous, and it is missing);
* a cycle of re-exports resolves to nothing (`missing`), as the specification says;
* a module outside the project (a package, a library file) gives an `external` binding, which the translation refuses.

A namespace import (`import * as N`) is the module's namespace object: `N.x` is the export `x` of that module, and a
bare `N` used as a value is refused by name.

The evaluation order of the project's modules (16.2.1.6.4, InnerModuleEvaluation, in its depth-first order over the
requested modules): each module after the modules it requests, a module still being evaluated skipped (a cycle).
The translation evaluates module constants in this order, so a constant read before its module has evaluated is
refused: a reference that would throw a ReferenceError at run time is not modelled.
-/
namespace TypeScriptPlugin.JsModules

open TypeScriptPlugin.Export TypeScriptPlugin.JsTree


/-- The kinds of node an identifier's symbol can declare when the symbol is an alias of another module's binding. -/
def aliasKinds : List String := ["ImportSpecifier", "ImportClause", "NamespaceImport", "NamespaceExport", "ExportSpecifier"]

def isAlias (kind : String) : Bool := aliasKinds.contains kind

/-- The identifier children of a node, as names, in source order. -/
def idents (t : Tree) (id : Nat) : List String :=
  (t.children id).filterMap fun c => if c.kind == "Identifier" then some (t.symName c.sym) else none

/-- A specifier `a` or `a as b`, as the pair `(a, b)`: an import specifier imports `a` and binds `b`; an export specifier
exports `b` and takes its value from the local `a`. -/
def specNames (t : Tree) (s : NodeRec) : Option (String × String) :=
  match idents t s.id with
  | [a] => some (a, a)
  | [a, b] => some (a, b)
  | _ => none

/-- The name a declaration binds, and the node that declares it, for the declarations of a top-level statement. -/
def boundDecls (t : Tree) (s : NodeRec) : List (String × Nat) :=
  let named (n : NodeRec) : List (String × Nat) := match t.nameSym? n.id with
    | some sym => [(t.symName sym, n.id)]
    | none => []
  match s.kind with
  | "FunctionDeclaration" | "ClassDeclaration" | "EnumDeclaration" | "ModuleDeclaration" => named s
  | "VariableStatement" =>
    (t.children s.id).filter (·.kind == "VariableDeclarationList") |>.flatMap fun dl =>
      (t.children dl.id).filter (·.kind == "VariableDeclaration") |>.flatMap named
  | _ => []

def hasKid (t : Tree) (id : Nat) (kind : String) : Bool := (t.children id).any (·.kind == kind)

/-- An export declaration `export ... from "m"` (it has a module specifier, a string literal child). -/
def hasSource (t : Tree) (s : NodeRec) : Bool := hasKid t s.id "StringLiteral"

/-- A star export: `export * from "m"` (not `export * as n from` and not `export {} from`). -/
def isStar (t : Tree) (s : NodeRec) : Bool :=
  s.kind == "ExportDeclaration" && hasSource t s && !hasKid t s.id "NamedExports" && !hasKid t s.id "NamespaceExport"

/-- The namespace object of the module a declaration names (`import * as N from`, `export * as N from`). -/
def nsFrom (t : Tree) (decl : Nat) : Res :=
  match t.targetOf.get? decl with
  | some f => match t.sfOf.get? f with
    | some sf => .ns sf
    | none => .missing
  | none => .external

mutual

/-- `ResolveExport` (16.2.1.6.3): the binding that module `sf` provides under `name`. `vis` holds the (module, name)
pairs being resolved, so a cycle of re-exports is `missing`. -/
def resolveExport (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (sf : Nat) (name : String) : Res :=
  match fuel with
  | 0 => .missing
  | fuel + 1 =>
    if vis.contains (sf, name) then .missing
    else
      let vis' := (sf, name) :: vis
      match (t.children sf).findSome? (explicitExport t fuel vis' sf name) with
      | some r => r
      | none => if name == "default" then .missing else starExport t fuel vis' sf name
termination_by structural fuel

/-- The explicit exports of one top-level statement under `name`: the default export, an exported declaration, an
`export { ... }` specifier (local or from a module). -/
def explicitExport (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (sf : Nat) (name : String) (s : NodeRec) : Option Res :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    if name == "default" then
      if (s.kind == "FunctionDeclaration" || s.kind == "ClassDeclaration") && hasKid t s.id "DefaultKeyword" then
        some (Res.decl s.id)
      else if s.kind == "ExportAssignment" && !hasKid t s.id "EqualsToken" then
        match idents t s.id with
        | [x] => some (localBinding t fuel vis sf x)
        | _ => none
      else none
    else if s.kind == "ExportDeclaration" then
      (t.children s.id).findSome? fun c =>
        if c.kind == "NamedExports" then
          (t.children c.id).findSome? fun e =>
            if e.kind != "ExportSpecifier" then none
            else match specNames t e with
              | some (loc, exp) =>
                if exp != name then none
                else if hasSource t s then some (importedFrom t fuel vis s.id loc)
                else some (localBinding t fuel vis sf loc)
              | none => none
        else if c.kind == "NamespaceExport" && idents t c.id == [name] then some (nsFrom t s.id)
        else none
    else if hasKid t s.id "ExportKeyword" && !hasKid t s.id "DefaultKeyword" then
      match (boundDecls t s).find? (fun p => p.1 == name) with
      | some p => some (Res.decl p.2)
      | none => none
    else none
termination_by structural fuel

/-- The binding a top-level name has inside module `sf`: an import, or a declaration. -/
def localBinding (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (sf : Nat) (name : String) : Res :=
  match fuel with
  | 0 => .missing
  | fuel + 1 =>
    match (t.children sf).findSome? (fun s => importBinding t fuel vis name s) with
    | some r => r
    | none =>
      match (t.children sf).findSome? (fun s => ((boundDecls t s).find? (fun p => p.1 == name)).map fun p => Res.decl p.2) with
      | some r => r
      | none => .missing
termination_by structural fuel

/-- The binding an import declaration gives to a local name. -/
def importBinding (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (name : String) (s : NodeRec) : Option Res :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    if s.kind != "ImportDeclaration" then none
    else
      (t.children s.id).findSome? fun cl =>
        if cl.kind != "ImportClause" then none
        else
          (t.children cl.id).findSome? fun c =>
            if c.kind == "Identifier" then
              if t.symName c.sym == name then some (importedFrom t fuel vis s.id "default") else none
            else if c.kind == "NamespaceImport" then
              if idents t c.id == [name] then some (nsFrom t s.id) else none
            else if c.kind == "NamedImports" then
              (t.children c.id).findSome? fun sp =>
                if sp.kind != "ImportSpecifier" then none
                else match specNames t sp with
                  | some (imp, loc) => if loc == name then some (importedFrom t fuel vis s.id imp) else none
                  | none => none
            else none
termination_by structural fuel

/-- The binding a declaration (an import or an export with a module specifier) provides under `name`. -/
def importedFrom (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (decl : Nat) (name : String) : Res :=
  match fuel with
  | 0 => .missing
  | fuel + 1 =>
    match t.targetOf.get? decl with
    | some f => match t.sfOf.get? f with
      | some sf => resolveExport t fuel vis sf name
      | none => .missing
    | none => .external
termination_by structural fuel

/-- The star exports of module `sf` under `name`: the one binding they all provide, or `missing` when none provides it
or two different bindings do (an ambiguous name is not exported). -/
def starExport (t : Tree) (fuel : Nat) (vis : List (Nat × String)) (sf : Nat) (name : String) : Res :=
  match fuel with
  | 0 => .missing
  | fuel + 1 =>
    let rs := (t.children sf).filter (isStar t) |>.map fun s => importedFrom t fuel vis s.id name
    let found := rs.filter fun r => r != .missing && r != .external
    match found with
    | r :: rest => if rest.all (· == r) then r else .missing
    | [] => .missing
termination_by structural fuel

end

/-- The binding of an alias node: the import or export specifier, namespace import, or namespace export that the checker
gives the local symbol of an identifier. -/
def resolveAlias (t : Tree) (fuel : Nat) (a : NodeRec) : Res :=
  match fuel with
  | 0 => .missing
  | fuel + 1 =>
    let parentOf (n : NodeRec) : Option NodeRec := t.node? n.parent
    match a.kind with
    | "ImportClause" =>
      match parentOf a with
      | some d => importedFrom t fuel [] d.id "default"
      | none => .missing
    | "NamespaceImport" =>
      match (parentOf a).bind parentOf with
      | some d => nsFrom t d.id
      | none => .missing
    | "ImportSpecifier" =>
      let decl := (parentOf a).bind parentOf |>.bind parentOf
      match decl, specNames t a with
      | some d, some (imp, _) => importedFrom t fuel [] d.id imp
      | _, _ => .missing
    | "NamespaceExport" =>
      match parentOf a with
      | some d => nsFrom t d.id
      | none => .missing
    | "ExportSpecifier" =>
      let decl := (parentOf a).bind parentOf
      match decl, specNames t a with
      | some d, some (loc, _) =>
        if hasSource t d then importedFrom t fuel [] d.id loc
        else match t.node? d.parent with
          | some sf => localBinding t fuel [] sf.id loc
          | none => .missing
      | _, _ => .missing
    | _ => .missing

/-- `resolveAlias t 256 a`, read from the tree's memo when it has one (`withAliasMemo`): every use of an imported name
resolved its alias again, walking the modules the name is re-exported through (a barrel of thousands of statements, once
per identifier), which made a program's translation grow with uses times barrel size (WG-6762). -/
def resolveAlias256 (t : Tree) (a : NodeRec) : Res :=
  match t.aliasMemo.get? a.id with
  | some th => th.get
  | none => resolveAlias t 256 a

/-- The tree with a lazily computed `resolveAlias t 256` for each alias node (an import or export specifier, a clause, a
namespace import or export): each is resolved at most once, on first use. -/
def withAliasMemo (t : Tree) : Tree :=
  let memo := t.nodes.foldl (fun (m : Std.HashMap Nat (Thunk Res)) n =>
    if isAlias n.kind then m.insert n.id (Thunk.mk fun _ => resolveAlias t 256 n) else m) {}
  { t with aliasMemo := memo }

/-- A type-only import contributes symbols to checking, but never evaluates
the referenced module. The clause starts at the `type` token, before its first
binding. A default binding named `type` starts at the binding itself. -/
def typeOnlyRequest (t : Tree) (s : NodeRec) : Bool :=
  if s.kind == "ImportDeclaration" then
    (t.children s.id).any fun cl => cl.kind == "ImportClause" &&
      (t.children cl.id).head?.any (fun b => cl.start < b.start) &&
      (t.srcText cl).startsWith "type"
  else s.kind == "ExportDeclaration" && ((t.srcText s).drop 6).trimAsciiStart.startsWith "type"

/-- The project modules a module requests at runtime, in source order. -/
def requested (t : Tree) (sf : Nat) : List Nat :=
  (t.children sf).filterMap fun s =>
    if (s.kind == "ImportDeclaration" || s.kind == "ExportDeclaration") && !typeOnlyRequest t s then
      t.targetOf.get? s.id else none

/-- The depth-first visit of InnerModuleEvaluation: a module is finished after the modules it requests; `seen` holds
the modules entered, so a module still being evaluated (a cycle) is not entered again. The output is reversed. -/
def visitFile (t : Tree) : Nat → Nat → List Nat × List Nat → List Nat × List Nat
  | 0, _, st => st
  | fuel + 1, f, (seen, out) =>
    if seen.contains f then (seen, out)
    else
      let deps := match t.sfOf.get? f with
        | some sf => requested t sf
        | none => []
      let (seen', out') := deps.foldl (fun st g => visitFile t fuel g st) (f :: seen, out)
      (seen', f :: out')

/-- The evaluation order of the import closure of one entry module `f` (InnerModuleEvaluation from `f`): each module
after the modules it requests, in the entry's requested order (WG-6979: a run of a function of `f` evaluates its
closure in this order, which the global file order does not reproduce). -/
def evalOrderFrom (t : Tree) (f : Nat) : List Nat :=
  let n := t.files.size
  let (_, out) := visitFile t (n + 1) f (([] : List Nat), ([] : List Nat))
  out.reverse

/-- The project modules (file indices) in evaluation order: each module after the modules it requests, the files taken in
index order. -/
def evalOrder (t : Tree) : List Nat :=
  let n := t.files.size
  let (_, out) := ((List.range n).map (· + 1)).foldl (fun st f => visitFile t (n + 1) f st) (([] : List Nat), ([] : List Nat))
  out.reverse

end TypeScriptPlugin.JsModules
