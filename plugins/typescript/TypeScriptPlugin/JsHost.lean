import Std.Data.HashMap
import Std.Data.HashSet
import TypeScriptPlugin.JsTree
import TypeScriptPlugin.JsModules
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap
/-!
# The uninterpreted host boundary (WG-6643, owner decision D18)

Host APIs are not modelled. What is host is read from the declarations the project compiles against, never from a list
of names in Noema:

* a symbol declared outside the project's files whose declaration file is not part of the ECMAScript standard library
  (the export's `ORIGIN` record: a default library file other than `lib.es*.d.ts` and `lib.decorators*.d.ts`, such as
  `lib.dom.d.ts`, or a declaration file of an external package, such as `@types/node`);
* a symbol the project declares in an ambient context: a `.d.ts` file of the project, or under `declare` (`declare global`,
  `declare module "name"`, `declare var`, ...);
* a binding imported from a module that is not a project file (an ambient module or an external package).

The ECMAScript built-ins stay what they were: modelled exactly, or refused by name (D19 and the other owner-level
refusals). Only what the declarations give and the model does not hold is the host.

Every access across the boundary is the effect `js.host` on opaque handles. A host value is `js.Value.hostfn name`: a
handle, the same value exactly when it has the same name (`js.lib.seq`). Its operations are requests, each an array value
`[op, operands...]` whose first element is the operation's name:

| request | made by |
|---|---|
| `[global, name]` | a read of a host global variable (`declare var`) |
| `[get, handle, key]` | a property read on a handle |
| `[set, handle, key, value]` | a property write on a handle |
| `[apply, function, this, args...]` | a call of a host function (a method call is a `get` then an `apply`) |
| `[new, constructor, args...]` | a construction |
| `[clock]` | a read of the host clock (`new Date()` with no argument, `Date.now()` with no argument, WG-6978): answered by a number of milliseconds, turned into a Date where the read is |
| `[iter, handle]` | the recorded elements of a host collection, answered as an array value (`for (const x of h)`) |
| `[intrinsic, importer, contract]` | entry preflight. Only the exact contract string witnesses a stable, side-effect-free standard provider for that importer. Other answers refuse. |
| `[loadModule, specifier]` | a dynamic import `import(specifier)`: the host loads the recorded module source and answers the namespace promise |
| `[ret, value]`, `[thrown, value]` | the program's answer to a call the host made back into it (below) |

A host global function or class (`declare function`, `declare class`) and a binding of a host module are constants: the
handle named by the global's name, or by `<module>.<export>`; reading one is not a request. The host's answer to a request
is a value, a thrown completion (`js.Value.throw`, checked where the request is made, D9), or `js.Value.hostcb i args`: the
host calls the request's argument `i` (a function of the program) with `args`; the program's result is sent back as a `ret`
(or `thrown`) request, whose answer continues the original request. Operands that are objects of the program are sent as
their values (`js.heap.demote`); a function of the program is sent as its reference.

Evidence class `host-relative`: a translation that makes a request is exact given the host's answers, never counted as
exact (`TypeScriptPlugin.JsCensus`). Code that needs what the host really computes is refused by name.
-/
namespace TypeScriptPlugin.JsHost

open Noema TypeScriptPlugin.Export TypeScriptPlugin.JsTree TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild
  TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-- The host effect: its argument is a request, its answer a value. -/
def hostEff : EffId := "js.host"

/-! ## The boundary, from the declarations -/

/-- Whether a declaration file (an `ORIGIN`) belongs to the ECMAScript standard library: TypeScript names those default
library files `lib.es<edition>...d.ts` and `lib.decorators...d.ts`. Every other declaration file declares the host. -/
def ecmaOrigin (o : String) : Bool := o.startsWith "lib/lib.es" || o.startsWith "lib/lib.decorators"

/-- Whether a node is in an ambient context: under a node with a `declare` modifier. -/
def ambientUp : Nat → Tree → Nat → Bool
  | 0, _, _ => false
  | fuel + 1, t, id =>
    match t.node? id with
    | none => false
    | some n => (t.children id).any (·.kind == "DeclareKeyword") || (n.parent != 0 && ambientUp fuel t n.parent)

/-- Whether a project node is declared by the host: in a `.d.ts` file of the project, or in an ambient context. -/
def ambientNode (t : Tree) (n : NodeRec) : Bool :=
  (t.fileName n.file).endsWith ".d.ts" || ambientUp t.nodes.size t n.id

/-- The import declaration an import alias node belongs to (`import d, { a as b }, * as N from "m"`). -/
def importDeclOf (t : Tree) (a : NodeRec) : Option NodeRec :=
  let up (n : NodeRec) : Option NodeRec := t.node? n.parent
  match a.kind with
  | "ImportClause" => up a
  | "NamespaceImport" => (up a).bind up
  | "ImportSpecifier" => ((up a).bind up).bind up
  | _ => none

/-- The specifier text of an import declaration. -/
def specOf (t : Tree) (d : NodeRec) : Option String :=
  ((t.children d.id).find? (·.kind == "StringLiteral")).bind fun s => (t.literal? s.id).map unitsStr

/-- A library name is not sufficient evidence. Check the actual value
symbol, including the source of the declaration, before using an intrinsic. -/
def intrinsic (t : Tree) (n : NodeRec) (name : String) : Bool :=
  n.kind == "Identifier" && n.sym != 0 && t.symName n.sym == name &&
    (t.symbol? n.sym).any (fun s => s.declFile == 0 && s.flags &&& 3 != 0) &&
    (t.origins.get? n.sym).any ecmaOrigin

/-- The checker synthesizes this module symbol, with no file or origin.
Unresolved identifiers and a local variable of the same name do not qualify. -/
def globalObject (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "Identifier" && n.sym != 0 && t.symName n.sym == "globalThis" &&
    (t.symbol? n.sym).any (fun s => s.declFile == 0 && s.declPos == 0 && s.flags == 1536) &&
    (t.origins.get? n.sym).isNone

private def realmWrapper (kind : String) : Bool :=
  ["ParenthesizedExpression", "AsExpression", "TypeAssertionExpression",
   "SatisfiesExpression", "NonNullExpression"].contains kind

/-- An intrinsic constructor or its prototype cannot safely be folded
through an alias, write, or unknown reflective operation. Walk outward
through erased wrappers. A static method read does not expose its owner.
The refusal covers every entry that may observe the escape, independent of source order. -/
private def exposed : Nat → Tree → NodeRec → Bool → Bool
  | 0, _, _, _ => true
  | fuel + 1, t, n, owner => Id.run do
    let some p := t.node? n.parent | return true
    if realmWrapper p.kind then return exposed fuel t p owner
    let first := (t.children p.id).head?.any (·.id == n.id)
    match p.kind with
    | "PropertyAccessExpression" | "ElementAccessExpression" =>
      if !first then return false
      if !owner then return false
      let some key := (t.children p.id).getLast? | return true
      let nm := if p.kind == "PropertyAccessExpression" then t.nameOf key
        else ((t.literal? key.id).map unitsStr).getD ""
      if nm.isEmpty then return true
      return exposed fuel t p (["prototype", "__proto__", "constructor"].contains nm)
    | "CallExpression" | "NewExpression" => return owner && !first
    | "BinaryExpression" =>
      let [_, op, _] := t.children p.id | return true
      if ["EqualsEqualsToken", "EqualsEqualsEqualsToken", "ExclamationEqualsToken",
          "ExclamationEqualsEqualsToken", "InstanceOfKeyword", "InKeyword"].contains op.kind then return false
      return owner || (first && op.kind.endsWith "EqualsToken")
    | "TypeOfExpression" | "TypeQuery" | "TypeReference" | "QualifiedName" => return false
    | "DeleteExpression" | "PrefixUnaryExpression" | "PostfixUnaryExpression"
    | "ForInStatement" | "ForOfStatement" => return true
    | "PropertyAssignment" | "ArrayLiteralExpression" | "ObjectLiteralExpression"
    | "SpreadElement" | "SpreadAssignment" | "ShorthandPropertyAssignment" =>
      return owner || exposed fuel t p false
    | _ => return owner

/-- Look through transparent casts. Do not treat a cast from globalThis to
an application-specific type as evidence for a different realm. -/
private def unwrapUse : Nat → Tree → NodeRec → NodeRec
  | 0, _, n => n
  | fuel + 1, t, n => match t.node? n.parent with
    | some p => if realmWrapper p.kind then unwrapUse fuel t p else n
    | none => n

/-- The caller guarantees immutable standard global bindings, constructors
and prototypes for these built-ins for the entire evaluation and call.
This only discharges the possibility of replacement. Receiver, symbol,
origin, dispatch, heap and argument checks remain mandatory. -/
def lockedContract := "noema.locked-intrinsics.v1"

private def checkedConstructors := ["Object", "Function", "String", "RegExp", "WeakMap", "WeakSet", "Array", "Set", "Symbol"]

private abbrev Hazards := Std.HashSet (Nat × String)
private abbrev Edges := Std.HashMap Nat (List Nat)

private def exposeRealm (s : Hazards) (file : Nat) : Hazards :=
  checkedConstructors.foldl (fun acc name => acc.insert (file, name)) s

/-- Follow all incident edges until every discovered pair has been
processed. Each nonempty frontier discovers a new vertex for at least one
constructor. Even the longest simple path uses at most edges.size steps. -/
private def propagate (edges : Edges) (seeds : Hazards) : Hazards := Id.run do
  let mut seen := seeds
  let mut todo := seeds.toList
  for _ in [:edges.size + 1] do
    if todo.isEmpty then break
    let mut next := []
    for (file, name) in todo do
      for target in edges.getD file [] do
        if seen.contains (target, name) then continue
        seen := seen.insert (target, name)
        next := (target, name) :: next
    todo := next
  return seen

/-- Non-module scripts can introduce shared global values without an
explicit import. Only a syntactic module boundary can isolate a hazard. -/
private def moduleScope (t : Tree) (sf : Nat) : Bool :=
  (t.children sf).any fun s =>
    ["ImportDeclaration", "ExportDeclaration", "ExportAssignment"].contains s.kind ||
    (t.children s.id).any (·.kind == "ExportKeyword")

/-- A source file may be evaluated from any entry that loads it. An
exposure in a sibling dependency can precede the call, even when the
callee has no dependencies of its own. Find all exposing entries first,
then all files any such entry can use. Do not propagate backwards again:
sharing an inert dependency does not load a different entry's effects.
Both closures include cycles. Unknown dynamic loads and script-global
effects must not provide evidence of isolation. -/
private def realmHazards (t : Tree) (localHazards : Hazards) (dynamic : List (Nat × Nat)) : Hazards := Id.run do
  if localHazards.isEmpty then return {}
  let mut forward : Edges := {}
  let mut reverse : Edges := {}
  for (f, sf) in t.sfOf do
    let deps := JsModules.requested t sf
    forward := forward.insert f deps
    for g in deps do reverse := reverse.insert g (f :: reverse.getD g [])
  for (f, g) in dynamic do
    forward := forward.insert f (g :: forward.getD f [])
    reverse := reverse.insert g (f :: reverse.getD g [])
  let entries := propagate reverse localHazards
  let mut shared : Std.HashSet String := {}
  for (f, name) in entries do
    if !(t.sfOf.get? f).any (moduleScope t) then shared := shared.insert name
  let mut result := propagate forward entries
  for name in shared do
    for (f, _) in t.sfOf do result := result.insert (f, name)
  return result

/-- An indirect prototype lookup can expose a constructor and its
methods even when the constructor never occurs by name. Pure identity
tests on a prototype do not publish the receiver. -/
private def reflectsRealm (t : Tree) (n : NodeRec) (name : String) : Bool := Id.run do
  if name == "getPrototypeOf" then
    let some p := t.node? n.parent | return true
    if p.kind != "CallExpression" || (t.childIds p.id)[0]? != some n.id then return true
    return exposed t.nodes.size t p true
  if name == "constructor" || name == "__proto__" then return exposed t.nodes.size t n true
  if name.isEmpty && n.kind == "ElementAccessExpression" then
    -- A computed key can name an inherited constructor even on a
    -- strongly typed receiver. A type assertion is no runtime proof.
    return exposed t.nodes.size t n true
  return false

private def unstableBindings (t : Tree) : Hazards := Id.run do
  let names := checkedConstructors
  let mut unstable : Hazards := {}
  let mut dynamic : List (Nat × Nat) := []
  let mut roots : Std.HashSet Nat := {}
  for s in t.syms do
    if s.declFile == 0 && (t.symName s.idx == "globalThis" || names.contains (t.symName s.idx)) then
      roots := roots.insert s.idx
  -- Propagate immutable snapshots by symbol, including uses textually
  -- before the declaration. Escapes through other forms lack that proof.
  let mut aliases : Std.HashSet Nat := {}
  let mut uses : Array NodeRec := #[]
  for n in t.nodes do
    -- Only uncertain computed lookups and unresolved dynamic imports can
    -- use the locked-host guarantee. Keep explicit writes and named escapes
    -- as hazards even in that environment.
    let indirect := n.kind == "ElementAccessExpression" &&
      (t.children n.id).getLast?.any (fun key => (t.literal? key.id).isNone)
    if t.stringPrototypeExposure n && !(t.lockedRealm && indirect) then
      unstable := unstable.insert (n.file, "String")
    -- Reflect.get can extract an inherited constructor without spelling
    -- a direct access. Handle the member, an alias of get, and aliases
    -- of the Reflect object (including destructuring).
    if n.kind == "Identifier" && t.symName n.sym == "Reflect" &&
        (t.origins.get? n.sym).any ecmaOrigin then
      let base := unwrapUse t.nodes.size t n
      if let some parent := t.node? base.parent then
        if ["PropertyAccessExpression", "ElementAccessExpression"].contains parent.kind then
          if let some key := (t.children parent.id).getLast? then
            let method := if parent.kind == "PropertyAccessExpression" then t.nameOf key
              else ((t.literal? key.id).map unitsStr).getD ""
            if method == "get" || method.isEmpty then
              let indirectGet := method == "get" && (t.node? parent.parent).any fun call =>
                call.kind == "CallExpression" && (t.childIds call.id)[0]? == some parent.id &&
                  ((t.children call.id)[2]?).any (fun k => (t.literal? k.id).isNone)
              if !(t.lockedRealm && indirectGet) then unstable := exposeRealm unstable n.file
        else if exposed t.nodes.size t base true then unstable := exposeRealm unstable n.file
    if n.kind == "ImportKeyword" then
      if let some p := t.node? n.parent then
        if p.kind == "CallExpression" then
          if let some target := t.targetOf.get? p.id then
            dynamic := (n.file, target) :: dynamic
          else if !t.lockedRealm then unstable := exposeRealm unstable n.file
    -- An inherited constructor can be extracted without ever naming the
    -- library binding. Its static type cannot prove which realm object
    -- was returned, particularly after casts and prototype changes.
    if n.kind == "PropertyAccessExpression" || n.kind == "ElementAccessExpression" then
      if let some key := (t.children n.id).getLast? then
        let nm := if n.kind == "PropertyAccessExpression" then t.nameOf key
          else ((t.literal? key.id).map unitsStr).getD ""
        if reflectsRealm t n nm && !(t.lockedRealm && indirect) then unstable := exposeRealm unstable n.file
        if nm == "exec" && propertyWrite t.nodes.size t n then unstable := unstable.insert (n.file, "RegExp")
    if n.kind == "BindingElement" then
      if let some key := (t.children n.id).head? then
        if ["getPrototypeOf", "__proto__", "constructor"].contains
            ((t.literal? key.id).map unitsStr |>.getD (t.nameOf key)) then
          unstable := exposeRealm unstable n.file
    if n.kind == "ShorthandPropertyAssignment" then
      if let some child := (t.children n.id).head? then
        let name := t.nameOf child
        if name == "globalThis" then unstable := exposeRealm unstable n.file
        if names.contains name then unstable := unstable.insert (n.file, name)
    if n.kind != "Identifier" || !roots.contains n.sym then continue
    let name := t.symName n.sym
    if globalObject t n then uses := uses.push n
    else if intrinsic t n name && exposed t.nodes.size t n true then unstable := unstable.insert (n.file, name)
  for _ in [:t.syms.size + 1] do
    if uses.isEmpty then break
    let mut fresh : Std.HashSet Nat := {}
    for n in uses do
      let base := unwrapUse t.nodes.size t n
      let some p := t.node? base.parent | continue
      let kids := t.children p.id
      if p.kind == "VariableDeclaration" then
        let some id := kids.head? | continue
        if id.id == base.id then continue
        if id.kind == "Identifier" && id.sym != 0 && (kids.getLast?.any (·.id == base.id)) then
          -- An exported alias can be fetched through a namespace or a
          -- re-export, outside this symbol's local use list.
          if let some list := t.node? p.parent then
            if (t.children list.parent).any (·.kind == "ExportKeyword") then
              unstable := exposeRealm unstable n.file
          if !aliases.contains id.sym then fresh := fresh.insert id.sym
          continue
      if ["PropertyAccessExpression", "ElementAccessExpression"].contains p.kind then
        if !kids.head?.any (·.id == base.id) then continue
        let some m := kids.getLast? | continue
        let key := if p.kind == "PropertyAccessExpression" then t.nameOf m
          else ((t.literal? m.id).map unitsStr).getD ""
        if key == "globalThis" then unstable := exposeRealm unstable n.file
        if !key.isEmpty then
          if names.contains key && exposed t.nodes.size t p true then unstable := unstable.insert (n.file, key)
          continue
        if !exposed t.nodes.size t p true then continue
      else if !exposed t.nodes.size t base true then continue
      unstable := exposeRealm unstable n.file
    if fresh.isEmpty then break
    for sym in fresh do aliases := aliases.insert sym
    uses := t.nodes.filter (fun n => n.kind == "Identifier" && fresh.contains n.sym)
  return realmHazards t unstable dynamic

/-- The boundary of a program. -/
structure Boundary where
  unstable : Std.HashSet (Nat × String) := {}
  /-- The symbols the host declares. -/
  syms : Std.HashSet Nat := {}
  /-- The imported bindings of host modules, by the alias symbol of the binding: the module and the imported name (`none`
  for a namespace import). -/
  imports : Std.HashMap Nat (String × Option String) := {}
  deriving Inhabited

/-- The boundary of the program `t`, from its declarations. -/
def Boundary.of (t : Tree) : Boundary :=
  let ambPos : Std.HashSet (Nat × Nat) :=
    t.nodes.foldl (fun (s : Std.HashSet (Nat × Nat)) n => if ambientNode t n then s.insert (n.file, n.start) else s) {}
  let syms : Std.HashSet Nat :=
    t.syms.foldl (fun (s : Std.HashSet Nat) (r : SymRec) =>
      -- the `WebAssembly` namespace (ECMA-262 25, declared by the ECMAScript library) is a modelled host global
      -- (WG-6978): its operations are host requests here; the module semantics behind them are the Wasm family's.
      let host := match t.origins.get? r.idx with
        | some o => !ecmaOrigin o || t.symName r.idx == "WebAssembly"
        | none => r.declFile != 0 && ambPos.contains (r.declFile, r.declPos)
      if host then s.insert r.idx else s) {}
  -- an import declaration with no project file as its target names an ambient module or an external package: a module
  -- the program compiles against only through declarations
  let imports : Std.HashMap Nat (String × Option String) :=
    t.nodes.foldl (fun (m : Std.HashMap Nat (String × Option String)) a =>
      if a.kind == "ImportClause" || a.kind == "NamespaceImport" || a.kind == "ImportSpecifier" then
        match importDeclOf t a with
        | some d =>
          if d.kind != "ImportDeclaration" || (t.targetOf.get? d.id).isSome then m
          else
            match specOf t d with
            | none => m
            | some spec =>
              let ids := (t.children a.id).filter (·.kind == "Identifier")
              match a.kind, ids with
              | "ImportClause", [x] => m.insert x.sym (spec, some "default")
              | "NamespaceImport", [x] => m.insert x.sym (spec, none)
              | "ImportSpecifier", [x] => m.insert x.sym (spec, some (t.symName x.sym))
              | "ImportSpecifier", [x, y] => m.insert y.sym (spec, some (t.symName x.sym))
              | _, _ => m
        | none => m
      else m) {}
  { syms := syms, imports := imports, unstable := unstableBindings t }

def Boundary.unstableAt (b : Boundary) (file : Nat) (name : String) : Bool :=
  b.unstable.contains (file, name)

def stableIntrinsic (b : Boundary) (t : Tree) (n : NodeRec) (name : String) : Bool :=
  intrinsic t n name && !b.unstableAt n.file name

/-- The checker's flags of a symbol. -/
def flagsOf (t : Tree) (sym : Nat) : Nat := ((t.symbol? sym).map (·.flags)).getD 0

/-- What a reference to a host global is: a variable, whose every read is a request, or a function or class, a constant
handle named by the global's name. -/
inductive GlobalKind where
  | var
  | const
  deriving BEq, Inhabited

/-- Reading the writable global binding as a value is an observable host
operation, including an initializer that captures it. An immediate member
access must still have separate evidence for the member. Never turn a
library operation into a generic host call just because of its receiver. -/
private def globalObjectReceiver (t : Tree) (b : Boundary) (n : NodeRec) : Bool := Id.run do
  unless globalObject t n do return false
  let mut base := n
  let mut asserted := false
  for _ in [:t.nodes.size] do
    let some p := t.node? base.parent | return false
    if realmWrapper p.kind then
      if p.kind == "AsExpression" || p.kind == "TypeAssertionExpression" then asserted := true
      base := p
    else if p.kind == "PropertyAccessExpression" || p.kind == "ElementAccessExpression" then
      if asserted then return false
      let [o, member] := (t.children p.id).filter (·.kind != "QuestionDotToken") | return false
      if p.kind == "ElementAccessExpression" then
        unless ["StringLiteral", "NoSubstitutionTemplateLiteral"].contains member.kind &&
            (t.literal? member.id).any (· == utf16Units (t.symName member.sym)) do return false
      return o.id == base.id && member.sym != 0 && b.syms.contains member.sym
    else
      return ["VariableDeclaration", "ReturnStatement", "BinaryExpression",
        "ConditionalExpression", "TypeOfExpression", "ArrowFunction"].contains p.kind
  return false

/-- The host global an identifier names, if it names one (the caller has checked it is not a local). -/
def globalKind? (t : Tree) (b : Boundary) (n : NodeRec) : Option GlobalKind :=
  if n.kind != "Identifier" || n.sym == 0 then none
  else if !b.syms.contains n.sym then
    if globalObjectReceiver t b n then some .var else none
  else if t.symName n.sym == "WebAssembly" then some .const
  else
    let f := flagsOf t n.sym
    -- SymbolFlags: Function 16, Class 32; FunctionScopedVariable 1, BlockScopedVariable 2
    -- a variable that is also an interface is a constructor of the host (the declaration files' pattern
    -- `interface C {...}; declare var C: {prototype: C; new(): C}`): a constant, as a function or class is
    if f % 64 / 16 != 0 || (f % 128 / 64 != 0 && f % 4 != 0) then some .const
    -- ValueModule (512) has a run-time binding. A namespace alone is
    -- not a callable constant. Observe every read, including replacement
    -- between calls. NamespaceModule alone (1024) is type-only.
    else if f % 4 != 0 || (f &&& 512) != 0 then some .var
    else none

/-- The handle a binding of a host module denotes: `<module>.<export>`; `none` for a namespace import, which is not a value
the boundary hands out. -/
def importHandle? (b : Boundary) (n : NodeRec) : Option (Option String) :=
  if n.kind != "Identifier" || n.sym == 0 then none
  else (b.imports.get? n.sym).map fun (spec, nm) => nm.map fun x => spec ++ "." ++ x

/-- Whether a property name is a member the host declares. -/
def hostMember (b : Boundary) (m : NodeRec) : Bool := m.sym != 0 && b.syms.contains m.sym

/-- Whether a function type may make host requests. -/
def performsHost : Ty → Bool
  | .arrow _ eff cod => eff.contains hostEff || performsHost cod
  | _ => false

/-- Where a function that makes host requests can be called from (WG-6643, owner decision on the two invokers): the
property names it is the value of, the variables bound to it, and whether one escapes otherwise (passed as an argument,
returned). A call through the invoker whose callee may be one of them uses `js.heap.invokeH`, which carries the host
effect; every other call uses `js.heap.invoke`, which has no effect, so a function that never reaches the host stays
exact. -/
structure Reach where
  props : Std.HashSet String := {}
  syms : Std.HashSet Nat := {}
  escapes : Bool := false
  /-- the functions themselves, by node -/
  nodes : Std.HashSet Nat := {}
  deriving Inhabited

/-- The reach of the host-requesting functions `nodes` (closures, object-literal and class methods, functions). -/
def Reach.of (t : Tree) (b : Boundary) (nodes : List Nat) : Reach :=
  -- a function given as an argument to a function declared outside the program (the host, a built-in such as an array's
  -- `map`) is not received by a parameter of the program: the host calls it back through `js.host.after`, a built-in
  -- through its own invoker
  let outside (sym : Nat) : Bool := sym != 0 && (b.syms.contains sym || (t.symbol? sym).any (·.declFile == 0))
  let toHost (p : NodeRec) : Bool :=
    (p.kind == "CallExpression" || p.kind == "NewExpression") &&
      match (t.children p.id).head? with
      | some cal =>
        outside cal.sym ||
          (cal.kind == "PropertyAccessExpression" && ((t.children cal.id).getLast?).any fun m => outside m.sym)
      | none => false
  nodes.foldl (fun (r : Reach) id =>
    match t.node? id with
    | none => r
    | some n =>
      let r := { r with nodes := r.nodes.insert n.id }
      let nameKid : Option NodeRec := (t.children n.id).head?
      match n.kind with
      | "MethodDeclaration" | "GetAccessor" | "SetAccessor" =>
        match nameKid with
        | some k => { r with props := r.props.insert (t.nameOf k) }
        | none => { r with escapes := true }
      | "FunctionDeclaration" =>
        match t.nameSym? n.id with
        | some s => { r with syms := r.syms.insert s }
        | none => r
      | "ArrowFunction" | "FunctionExpression" =>
        match t.node? n.parent with
        | some p =>
          if p.kind == "VariableDeclaration" then
            match t.nameSym? p.id with
            | some s => { r with syms := r.syms.insert s }
            | none => { r with escapes := true }
          else if p.kind == "PropertyAssignment" then
            match (t.children p.id).head? with
            | some k => { r with props := r.props.insert (t.nameOf k) }
            | none => { r with escapes := true }
          else if toHost p then r
          else { r with escapes := true }
        | none => { r with escapes := true }
      -- a piece of module evaluation or a constructor is not called through the invoker
      | _ => r) {}

/-! ## Library functions that call back, lifted to the host effect

A built-in that calls a function value (`map`, `forEach`, `sort`, a promise reaction's handler, ...) does so through `js.heap.invoke`. Its lifted copy
`<name>.host` calls through `js.heap.invokeH` and carries the host effect; the translation uses it where the function
given may make host requests. The copy is made mechanically from the definition: every definition it reaches that calls
the invoker is lifted the same way. -/

/-- Whether an expression is the invoker passed as a value (a setter or getter call made through it by another
definition): that use is not a call, and keeps the invoker without effects. -/
def isInvokerValue : Expr → Bool
  | .ref d _ => d == "js.heap.invoke"
  | _ => false

/-- The definitions an expression names, the invoker passed as a value excepted (`fuel` bounds the depth). -/
def refsOf : Nat → Expr → List DefId
  | 0, _ => []
  | n + 1, e =>
    match e with
    | .fn _ _ _ b => refsOf n b
    | .app f a => refsOf n f ++ (if isInvokerValue a then [] else refsOf n a)
    | .letE v b => refsOf n v ++ refsOf n b
    | .ref d _ => [d]
    | .con _ _ _ args | .prim _ args => args.flatMap (refsOf n)
    | .case s alts => refsOf n s ++ alts.flatMap (refsOf n)
    | .ite x y z => refsOf n x ++ refsOf n y ++ refsOf n z
    | .perform _ a => refsOf n a
    | _ => []

/-- The expression with every reference renamed. -/
def renameRefs (f : DefId → DefId) : Nat → Expr → Expr
  | 0, e => e
  | n + 1, e =>
    match e with
    | .fn a ef c b => .fn a ef c (renameRefs f n b)
    | .app g a => .app (renameRefs f n g) (if isInvokerValue a then a else renameRefs f n a)
    | .letE v b => .letE (renameRefs f n v) (renameRefs f n b)
    | .ref d ts => .ref (f d) ts
    | .con t ts k args => .con t ts k (args.map (renameRefs f n))
    | .prim p args => .prim p (args.map (renameRefs f n))
    | .case s alts => .case (renameRefs f n s) (alts.map (renameRefs f n))
    | .ite x y z => .ite (renameRefs f n x) (renameRefs f n y) (renameRefs f n z)
    | .perform op a => .perform op (renameRefs f n a)
    | e => e

/-- A curried function type with the host effect on its last arrow. -/
def liftArrow : Ty → Ty
  | .arrow d e c =>
    match c with
    | .arrow _ _ _ => .arrow d e (liftArrow c)
    | _ => .arrow d [hostEff] c
  | t => t

/-- The parameter chain of a definition's body with the host effect on its last function. -/
def liftFn : Nat → Expr → Expr
  | 0, e => e
  | n + 1, e =>
    match e with
    | .fn d ef c b =>
      match c with
      | .arrow _ _ _ => .fn d ef (liftArrow c) (liftFn n b)
      | _ => .fn d [hostEff] c b
    | e => e

def liftedName (d : DefId) : DefId := if d == "js.heap.invoke" then "js.heap.invokeH" else d ++ ".host"

/-- The lifted copies of the library definitions `seeds` and of every definition they reach that reaches the invoker. -/
def liftHost (lib : List (DefId × DefDecl)) (seeds : List DefId) : List (DefId × DefDecl) :=
  let m : Std.HashMap DefId DefDecl := lib.foldl (fun acc p => acc.insert p.1 p.2) {}
  let refs (d : DefId) : List DefId := ((m.get? d).map fun dd => (refsOf 100000 dd.body).eraseDups).getD []
  -- the definitions reachable from the seeds
  let reach : List DefId := (List.range 8).foldl (fun acc _ =>
    (acc ++ acc.flatMap refs).eraseDups.filter (fun d => (m.get? d).isSome)) seeds
  -- those that reach the invoker: a fixpoint over the reachable ones
  let calls : List DefId := (List.range 8).foldl (fun acc _ =>
    (acc ++ reach.filter fun d => (refs d).any fun r => r == "js.heap.invoke" || acc.contains r).eraseDups) []
  calls.filterMap fun d =>
    (m.get? d).map fun dd =>
      let ren : DefId → DefId := fun r => if r == "js.heap.invoke" || calls.contains r then liftedName r else r
      let dd' : DefDecl := { dd with ty := liftArrow dd.ty, body := liftFn 64 (renameRefs ren 100000 dd.body) }
      (liftedName d, dd')

/-- The built-ins that call a function value, by their library names. -/
def hofSeeds : List DefId :=
  ["js.heap.mapF", "js.heap.filterF", "js.heap.forEachF", "js.heap.reduceF", "js.heap.sortF", "js.heap.collEachF",
   "js.heap.findF", "js.heap.promiseNew"]

/-! ## The listing the recording stub host is generated from -/

/-- A string as four hex digits per UTF-16 unit (the agreement's text form). -/
def hexOf (s : String) : String := printU16 (utf16Units s)

/-- An identifier of a symbol declared outside the project's files (an ambient global of the libraries). -/
def isAmbientSym (t : Tree) (n : NodeRec) : Bool :=
  n.kind == "Identifier" && n.sym != 0 && (t.symbol? n.sym).any (·.declFile == 0)

/-- The children of a node that are not tokens or type arguments. -/
def nonTokKids (t : Tree) (id : Nat) : List NodeRec :=
  (t.children id).filter fun c => !(c.kind.endsWith "Token") && c.kind != "TypeReference"

/-- A read of the host clock (WG-6978): `new Date()` (the ambient `Date` constructor with no argument) or
`Date.now()` with no argument. The clock is a recorded host input (the request `[clock]` in `TypeScriptPlugin.JsHost`),
modelled in `JsDate` from the ECMAScript rules for the one-argument constructor and for `Date.now`; no other form of
`Date` reads it. -/
def clockNode (t : Tree) (n : NodeRec) : Bool :=
  (n.kind == "NewExpression" && (match nonTokKids t n.id with
    | [cal] => isAmbientSym t cal && t.symName cal.sym == "Date"
    | _ => false)) ||
  (n.kind == "CallExpression" && (match nonTokKids t n.id with
    | [cal] => cal.kind == "PropertyAccessExpression" && (match nonTokKids t cal.id with
      | [o, m] => isAmbientSym t o && t.symName o.sym == "Date" && t.nameOf m == "now"
      | _ => false)
    | _ => false))

/-- The host globals and host module bindings the program refers to, one line each: `GLOBAL var|const <hex name>`,
`MODULE <hex module> <hex export>`. The Node driver generates its stub host from these lines, so both runs see the same
boundary. A namespace import lists the members the program reads from it. -/
def listing (t : Tree) (b : Boundary) : List String :=
  let globals : List String := t.nodes.toList.filterMap fun n =>
    match globalKind? t b n with
    | some k =>
      -- a member name (`o.x`) or a declaration's own name is not a reference to a global
      let parentKind := ((t.node? n.parent).map (·.kind)).getD ""
      let isMemberName := parentKind == "PropertyAccessExpression" &&
        ((t.children n.parent).getLast?.map (·.id)) == some n.id
      if isMemberName || ambientNode t n then none
      else some s!"GLOBAL {if k == .var then "var" else "const"} {hexOf (t.symName n.sym)}"
    | none => none
  let mods : List String := t.nodes.toList.filterMap fun n =>
    if n.kind != "Identifier" || n.sym == 0 then none
    else match b.imports.get? n.sym with
      | some (spec, some nm) => some s!"MODULE {hexOf spec} {hexOf nm}"
      | some (spec, none) =>
        -- `N.x` of a namespace import `N`
        match t.node? n.parent with
        | some p =>
          if p.kind == "PropertyAccessExpression" then
            match t.children p.id with
            | [o, m] => if o.id == n.id then some s!"MODULE {hexOf spec} {hexOf (t.nameOf m)}" else none
            | _ => none
          else none
        | none => none
      | none => none
  -- a program that reads the host clock lists it, so the Node driver answers its `new Date()`/`Date.now()` from the
  -- case's recorded answers instead of the machine clock (WG-6978)
  let clock : List String := if t.nodes.toList.any (clockNode t) then ["CLOCK"] else []
  (globals ++ mods ++ clock).eraseDups

/-! ## The requests, as kernel definitions

The `V` forms are for a function that does not thread the heap (a request's operands are values); the `H` forms take the
heap last and answer a `js.Res`, and can call back into the program (`js.heap.invoke`). Each answers a value that may be
a thrown completion, which the translation checks where the access is. -/

/-- A curried function type whose last arrow may perform the host effect. -/
def arrowE : List Ty → Ty → Ty
  | [], cod => cod
  | [t], cod => .arrow t [hostEff] cod
  | t :: ts, cod => .arrow t [] (arrowE ts cod)

/-- A curried function of `tys` whose body may perform the host effect once all arguments are given. -/
def lamE (tys : List Ty) (cod : Ty) (body : List B → B) : B :=
  go tys []
where
  go : List Ty → List B → B
    | [], acc => body acc
    | [t], acc => fnB t [hostEff] cod fun x _ => body (acc ++ [x])
    | t :: rest, acc => fnB t [] (arrowE rest cod) fun x _ => go rest (acc ++ [x])

def defE (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params := 0, ty := arrowE tys cod, body := (lamE tys cod body).run }

def performB (req : B) : B := fun d => .perform hostEff (req d)

/-- A request `[op, parts...]`. -/
def reqB (op : String) (parts : List B) : B :=
  arrVB (parts.foldl (fun acc p => arrPushB vTy acc p) (arrPushB vTy (arrEmptyB vTy) (strVB (strLit op))))

/-- The elements of an array value (the arguments of a call). -/
def elemsOf (v : B) : B := valueCase v [(5, 1, fun fs => fst fs)] (arrEmptyB vTy)

/-- A request `[op, parts..., elements of args...]` (each element through `each`). -/
def reqArgsB (op : String) (parts : List B) (args : B) (each : B → B) : B :=
  arrVB (arrFoldB vTy (.array vTy) (elemsOf args)
    (parts.foldl (fun acc p => arrPushB vTy acc p) (arrPushB vTy (arrEmptyB vTy) (strVB (strLit op))))
    (lam2 (.array vTy) vTy (.array vTy) fun acc x => arrPushB vTy acc (each x)))

def isHostB (v : B) : B := call1 "js.lib.isHostFn" v
def thrownB (v : B) : B := call1 "js.lib.isThrown" v

/-! ### Without the heap -/

/-- The answer to a request where no function of the program can be called back: a call-back is refused by name. -/
def settleDef : DefDecl :=
  def1 vTy vTy fun a => valueCase a [(16, 2, fun _ => failB vTy "js.refused.host-callback-without-function"),
    (17, 2, fun _ => failB vTy "js.refused.host-callback-without-function"),
    (18, 3, fun _ => failB vTy "js.refused.host-callback-without-function"),
    (20, 2, fun _ => failB vTy "js.refused.unexpected-host-event")] a

def reqVDef : DefDecl := defE [vTy] vTy fun xs => match xs with
  | [req] => call1 "js.host.settle" (performB req)
  | _ => failB vTy "js.refused.internal-arity"

/-- `f.call(this, ...args)` for a host function `f`. -/
def applyVDef : DefDecl := defE [vTy, vTy, vTy] vTy fun xs => match xs with
  | [f, th, args] =>
    iteB (isHostB f) (callN "js.host.reqV" [reqArgsB "apply" [f, th] args id])
      (failB vTy "js.refused.host-call-of-program-value")
  | _ => failB vTy "js.refused.internal-arity"

/-- `o.key` where `o` may be a handle (a request) or a value of the program (the value model's read). -/
def getVDef : DefDecl := defE [vTy, .bytes] vTy fun xs => match xs with
  | [o, key] => iteB (isHostB o) (callN "js.host.reqV" [reqB "get" [o, strVB key]]) (call2 "js.lib.getProp" o key)
  | _ => failB vTy "js.refused.internal-arity"

/-- `o.key(...args)`: on a handle, the member is read and called with `o` as `this`; on a value of the program, the
property must hold a host function. -/
def methodVDef : DefDecl := defE [vTy, .bytes, vTy] vTy fun xs => match xs with
  | [o, key, args] =>
    letB (iteB (isHostB o) (callN "js.host.reqV" [reqB "get" [o, strVB key]]) (call2 "js.lib.getProp" o key)) fun f =>
      iteB (thrownB f) f (callN "js.host.applyV" [f, o, args])
  | _ => failB vTy "js.refused.internal-arity"

/-- `o.key = v` on a handle; the value of the assignment is `v`. -/
def setVDef : DefDecl := defE [vTy, .bytes, vTy] vTy fun xs => match xs with
  | [o, key, v] =>
    iteB (isHostB o)
      (letB (callN "js.host.reqV" [reqB "set" [o, strVB key, v]]) fun a => iteB (thrownB a) a v)
      (failB vTy "js.refused.host-member-write-on-program-value")
  | _ => failB vTy "js.refused.internal-arity"

/-- `new f(...args)` for a host constructor. -/
def newVDef : DefDecl := defE [vTy, vTy] vTy fun xs => match xs with
  | [f, args] =>
    iteB (isHostB f) (callN "js.host.reqV" [reqArgsB "new" [f] args id]) (failB vTy "js.refused.host-new-of-program-value")
  | _ => failB vTy "js.refused.internal-arity"

/-- The read of a host global variable. -/
def globalVDef : DefDecl := defE [.bytes] vTy fun xs => match xs with
  | [name] => callN "js.host.reqV" [reqB "global" [strVB name]]
  | _ => failB vTy "js.refused.internal-arity"

/-- A dynamic import `import(specifier)` (ECMA-262 16.2.1.5.2): the request carries the evaluated specifier; the host
loads the recorded module source for it and answers its namespace promise. Arbitrary code the specifier denotes at run
time is never translated to definitions: loading is this modelled boundary effect, evidenced host-relative. -/
def loadModuleVDef : DefDecl := defE [vTy] vTy fun xs => match xs with
  | [spec] => callN "js.host.reqV" [reqB "loadModule" [spec]]
  | _ => failB vTy "js.refused.internal-arity"

/-! ### With the heap -/

/-- An operand as it is sent to the host: an object of the program as its value; a function as its reference. -/
def sendB (v h : B) : B := callN "js.host.send" [v, h]

/-! ### Instances of classes that extend a host class

`super(...)` in such a class is a host `new` (the class is the new target); the instance is an object of the program's heap
that holds the host's handle under a key no program can name. A member the host's declarations give is read, written and
called on that handle; every other member is the program object's own, exact. -/

/-- The key under which an instance holds its host handle (a well-known-symbol key of its own, never enumerated). -/
def hostKeyB : B := bcat (primB .bytesMake [il 1, litB (.u8 2)]) (strLit "noema.host")

/-- The host handle an instance holds, or `undefined`. -/
def linkOfDef : DefDecl := defN [vTy, heapTy] vTy fun xs => match xs with
  | [v, h] =>
    refCase v (fun id =>
      -- This is an internal association, never an ECMAScript [[Get]].
      letB (slotsOf (objAt id h)) fun slots =>
        letB (call3 "js.heap.find" slots hostKeyB (il 0)) fun ix =>
          iteB (ilt ix (il 0)) undefB (pdField (slotPd slots ix) 1)) undefB
  | _ => failB vTy "js.refused.internal-arity"

/-- The instance `this` holds the handle `hd` the host's constructor answered. -/
def linkDef : DefDecl := defN [vTy, vTy, heapTy] heapTy fun xs => match xs with
  | [this, hd, h] =>
    refCase this (fun id =>
      resCase (callN "js.heap.defineOwn" [id, hostKeyB, dataPd hd bFalse bFalse bFalse, h]) fun _ h2 => h2) h
  | _ => failB heapTy "js.refused.internal-arity"

/-- An operand as it is sent to the host: an instance holding a handle as that handle; an object of the program as its
value; a function as its reference. -/
def sendDef : DefDecl := defN [vTy, heapTy] vTy fun xs => match xs with
  | [v, h] =>
    letB (callN "js.host.linkOf" [v, h]) fun l =>
      iteB (call2 "js.lib.seq" l undefB) (callN "js.heap.demote" [v, h, il 64]) l
  | _ => failB vTy "js.refused.internal-arity"

/-- The instance of the program that holds the handle `hd`, from object `i` on, or `undefined`. -/
def findInstDef : DefDecl := defN [vTy, .int, heapTy] vTy fun xs => match xs with
  | [hd, i, h] =>
    iteB (ile (caseB h [(1, fun fs => arrLenB objTy (fld fs 0))]) i) undefB
      (letB (callN "js.host.linkOf" [refVB i, h]) fun l =>
        iteB (band (bnot (call2 "js.lib.seq" l undefB)) (call2 "js.lib.seq" l hd)) (refVB i)
          (callN "js.host.findInst" [hd, iadd i (il 1), h]))
  | _ => failB vTy "js.refused.internal-arity"

/-- The receiver a host member is read on: a handle, or the handle an instance holds; `undefined` for a value of the
program. -/
def hostRecvB (o h : B) : B := iteB (isHostB o) o (callN "js.host.linkOf" [o, h])

/-- After a request: the answer, or, for a call-back, the call of the program's function `args[i]` and the request that
reports its result, whose answer continues the original request. -/
def afterDef : DefDecl := defE [vTy, vTy, heapTy] resTy fun xs => match xs with
  | [a, args, h] =>
    valueCase a
      [ (16, 2, fun fs =>
          letB (call2 "js.lib.idxGet" args (numVB (fofIntB (fld fs 0)))) fun f =>
            resCase (callN "js.heap.invokeH" [f, undefB, arrVB (fld fs 1), h]) fun r h2 =>
              letB (iteB (thrownB r) (reqB "thrown" [sendB (call1 "js.lib.thrownVal" r) h2]) (reqB "ret" [sendB r h2]))
                fun rep => callN "js.host.after" [performB rep, args, h2]),
        -- `new:i(...)`: the host constructs the request's argument `i`
        (17, 2, fun fs =>
          letB (call2 "js.lib.idxGet" args (numVB (fofIntB (fld fs 0)))) fun f =>
            resCase (callN "js.heap.constructH" [f, arrVB (fld fs 1), f, h]) fun r h2 =>
              letB (iteB (thrownB r) (reqB "thrown" [sendB (call1 "js.lib.thrownVal" r) h2]) (reqB "ret" [sendB r h2]))
                fun rep => callN "js.host.after" [performB rep, args, h2]),
        -- `call:v.m(...)`: the host calls the method `m` of the instance it holds as `v`
        (18, 3, fun fs =>
          letB (callN "js.host.findInst" [fld fs 0, il 0, h]) fun inst =>
            iteB (call2 "js.lib.seq" inst undefB) (failB resTy "js.refused.host-call-of-unknown-instance")
              (letB (callN "js.heap.getV" [inst, fld fs 1, h]) fun f =>
                resCase (callN "js.heap.invokeH" [f, inst, arrVB (fld fs 2), h]) fun r h2 =>
                  letB (iteB (thrownB r) (reqB "thrown" [sendB (call1 "js.lib.thrownVal" r) h2]) (reqB "ret" [sendB r h2]))
                    fun rep => callN "js.host.after" [performB rep, args, h2])),
        (20, 2, fun _ => failB resTy "js.refused.unexpected-host-event") ]
      (resB a h)
  | _ => failB resTy "js.refused.internal-arity"

/-- The host-effecting invoker of a program with no functions to call. -/
def noCallHDef : DefDecl := defE [vTy, vTy, vTy, heapTy] resTy fun _ => failB resTy "js.refused.not-callable"

/-- The host-effecting constructor dispatcher of a program with no classes. -/
def noConstructHDef : DefDecl := defE [vTy, vTy, vTy, heapTy] resTy fun _ => failB resTy "js.refused.not-a-constructor"

def reqHDef : DefDecl := defE [vTy, vTy, heapTy] resTy fun xs => match xs with
  | [req, args, h] => callN "js.host.after" [performB req, args, h]
  | _ => failB resTy "js.refused.internal-arity"

/-- `f.call(this, ...args)`: a host function is a request; a function of the program is invoked. -/
def applyHDef : DefDecl := defE [vTy, vTy, vTy, heapTy] resTy fun xs => match xs with
  | [f, th, args, h] =>
    iteB (isHostB f) (callN "js.host.reqH" [reqArgsB "apply" [f, sendB th h] args (fun x => sendB x h), args, h])
      (refCase f (fun _ => callN "js.heap.invokeH" [f, th, args, h]) (failB resTy "js.refused.host-call-of-program-value"))
  | _ => failB resTy "js.refused.internal-arity"

def noArgsB : B := arrVB (arrEmptyB vTy)

/-- A provider returning the realm aliases its own global object. Reading
the same externally supplied binding through that reference performs a
new request. A replacement property or accessor takes the ordinary path. -/
def getHDef : DefDecl := defE [vTy, .bytes, heapTy] resTy fun xs => match xs with
  | [o, key, h] =>
    let ambient := band (refCase o (fun id => ieq id (il realmIndex)) bFalse) (call2 "js.lib.bytesEq" key (strLit "globalThis"))
    let provider := iteB ambient
      (withPd (call3 "js.heap.getOwnOrd" (il realmIndex) key h) fun fields =>
        band (fld fields 0) (refCase (fld fields 1) (fun id => ieq id (il realmIndex)) bFalse)) bFalse
    iteB provider (callN "js.host.globalH" [key, h]) <|
    letB (hostRecvB o h) fun r =>
      iteB (bnot (call2 "js.lib.seq" r undefB)) (callN "js.host.reqH" [reqB "get" [r, strVB key], noArgsB, h])
        -- A program receiver can have a getter. Preserve its effects
        -- before deciding whether an optional method is present.
        (callN "js.heap.getVH" [o, key, h])
  | _ => failB resTy "js.refused.internal-arity"

def methodHDef : DefDecl := defE [vTy, .bytes, vTy, heapTy] resTy fun xs => match xs with
  | [o, key, args, h] =>
    resCase (callN "js.host.getH" [o, key, h]) fun f h1 =>
      iteB (thrownB f) (resB f h1) (callN "js.host.applyH" [f, o, args, h1])
  | _ => failB resTy "js.refused.internal-arity"

def setHDef : DefDecl := defE [vTy, .bytes, vTy, heapTy] resTy fun xs => match xs with
  | [o, key, v, h] =>
    letB (hostRecvB o h) fun r =>
    iteB (bnot (call2 "js.lib.seq" r undefB))
      (resCase (callN "js.host.reqH" [reqB "set" [r, strVB key, sendB v h], arrVB (arrPushB vTy (arrEmptyB vTy) v), h])
        fun a h1 => resB (iteB (thrownB a) a v) h1)
      (resCase (callN "js.heap.putV" [o, key, v, h]) fun _ h1 => resB v h1)
  | _ => failB resTy "js.refused.internal-arity"

def newHDef : DefDecl := defE [vTy, vTy, heapTy] resTy fun xs => match xs with
  | [f, args, h] =>
    iteB (isHostB f) (callN "js.host.reqH" [reqArgsB "new" [f] args (fun x => sendB x h), args, h])
      (failB resTy "js.refused.host-new-of-program-value")
  | _ => failB resTy "js.refused.internal-arity"

def globalHDef : DefDecl := defE [.bytes, heapTy] resTy fun xs => match xs with
  | [name, h] => callN "js.host.reqH" [reqB "global" [strVB name], noArgsB, h]
  | _ => failB resTy "js.refused.internal-arity"

/-- The host clock (WG-6978): the request `[clock]`, answered by the case's recorded host input (a number of
milliseconds). The translation turns the answer into a Date (`js.date.fromValue`) or a time value (`js.date.clip` of
its `ToNumber`) where the read is, so the request itself carries no operand but the operation. -/
def clockVDef : DefDecl := defE [vTy] vTy fun xs => match xs with
  | [_] => callN "js.host.reqV" [reqB "clock" []]
  | _ => failB vTy "js.refused.internal-arity"

def clockHDef : DefDecl := defE [vTy, heapTy] resTy fun xs => match xs with
  | [_, h] => callN "js.host.reqH" [reqB "clock" [], noArgsB, h]
  | _ => failB resTy "js.refused.internal-arity"

/-- The recorded elements of a host collection (`for (const x of h)`, ECMA-262 14.7.5 `GetIterator` over a host value):
one request `[iter, h]`, answered with the collection's elements as an array value, which `js.lib.iterArr` reads (an
array as it is, a set or a string as its elements). A value of the program is walked as it is, with no request. -/
def iterElemsVDef : DefDecl := defE [vTy] vTy fun xs => match xs with
  | [v] => iteB (isHostB v)
      (letB (callN "js.host.reqV" [reqB "iter" [v]]) fun a =>
        iteB (thrownB a) a (call1 "js.lib.iterArr" a))
      (call1 "js.lib.iterArr" v)
  | _ => failB vTy "js.refused.internal-arity"

/-- `iterElemsV` with the heap: the receiver is the handle it holds when it is an instance of a class extending a host
class, a reference to a collection of the program is walked as it is. -/
def iterElemsHDef : DefDecl := defE [vTy, heapTy] resTy fun xs => match xs with
  | [v, h] =>
    letB (hostRecvB v h) fun r =>
      iteB (bnot (call2 "js.lib.seq" r undefB))
        (resCase (callN "js.host.reqH" [reqB "iter" [r], noArgsB, h]) fun a h1 =>
          resB (iteB (thrownB a) a (call1 "js.lib.iterArr" a)) h1)
        (refCase v (fun _ => resB v h) (resB (call1 "js.lib.iterArr" v) h))
  | _ => failB resTy "js.refused.internal-arity"

/-- A dynamic import in a heap-threading function (`js.host.loadModuleH`). -/
def loadModuleHDef : DefDecl := defE [vTy, heapTy] resTy fun xs => match xs with
  | [spec, h] => callN "js.host.reqH" [reqB "loadModule" [sendB spec h], noArgsB, h]
  | _ => failB vTy "js.refused.internal-arity"

/-- The library definitions of the boundary. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.host.linkOf", linkOfDef), ("js.host.link", linkDef), ("js.host.send", sendDef), ("js.host.findInst", findInstDef),
    ("js.heap.construct", defN [vTy, vTy, vTy, heapTy] resTy fun _ => failB resTy "js.refused.not-a-constructor"),
    ("js.heap.constructH", noConstructHDef),
    ("js.host.settle", settleDef), ("js.host.reqV", reqVDef), ("js.host.applyV", applyVDef), ("js.host.getV", getVDef),
    ("js.host.methodV", methodVDef), ("js.host.setV", setVDef), ("js.host.newV", newVDef), ("js.host.globalV", globalVDef), ("js.host.loadModuleV", loadModuleVDef),
    ("js.heap.invokeH", noCallHDef), ("js.host.after", afterDef), ("js.host.reqH", reqHDef), ("js.host.applyH", applyHDef), ("js.host.getH", getHDef),
    ("js.host.methodH", methodHDef), ("js.host.setH", setHDef), ("js.host.newH", newHDef), ("js.host.globalH", globalHDef),
    ("js.host.clockV", clockVDef), ("js.host.clockH", clockHDef),
    ("js.host.iterElemsV", iterElemsVDef), ("js.host.iterElemsH", iterElemsHDef), ("js.host.loadModuleH", loadModuleHDef) ]

end TypeScriptPlugin.JsHost
