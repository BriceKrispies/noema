import Std.Data.HashMap
import Std.Data.HashSet
import TypeScriptPlugin.JsTree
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

/-- The boundary of a program. -/
structure Boundary where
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
      let host := match t.origins.get? r.idx with
        | some o => !ecmaOrigin o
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
  { syms := syms, imports := imports }

/-- The checker's flags of a symbol. -/
def flagsOf (t : Tree) (sym : Nat) : Nat := ((t.syms[sym - 1]?).map (·.flags)).getD 0

/-- What a reference to a host global is: a variable, whose every read is a request, or a function or class, a constant
handle named by the global's name. -/
inductive GlobalKind where
  | var
  | const
  deriving BEq, Inhabited

/-- The host global an identifier names, if it names one (the caller has checked it is not a local). -/
def globalKind? (t : Tree) (b : Boundary) (n : NodeRec) : Option GlobalKind :=
  if n.kind != "Identifier" || n.sym == 0 || !b.syms.contains n.sym then none
  else
    let f := flagsOf t n.sym
    -- SymbolFlags: Function 16, Class 32; FunctionScopedVariable 1, BlockScopedVariable 2
    if f % 64 / 16 != 0 then some .const
    else if f % 4 != 0 then some .var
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

/-! ## The listing the recording stub host is generated from -/

/-- A string as four hex digits per UTF-16 unit (the agreement's text form). -/
def hexOf (s : String) : String := printU16 (utf16Units s)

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
  (globals ++ mods).eraseDups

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
  def1 vTy vTy fun a => valueCase a [(16, 2, fun _ => failB vTy "js.refused.host-callback-without-function")] a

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

/-! ### With the heap -/

/-- An operand as it is sent to the host: an object of the program as its value; a function as its reference. -/
def sendB (v h : B) : B := callN "js.heap.demote" [v, h, il 64]

/-- After a request: the answer, or, for a call-back, the call of the program's function `args[i]` and the request that
reports its result, whose answer continues the original request. -/
def afterDef : DefDecl := defE [vTy, vTy, heapTy] resTy fun xs => match xs with
  | [a, args, h] =>
    valueCase a
      [ (16, 2, fun fs =>
          letB (call2 "js.lib.idxGet" args (numVB (fofIntB (fld fs 0)))) fun f =>
            resCase (callN "js.heap.invoke" [f, undefB, arrVB (fld fs 1), h]) fun r h2 =>
              letB (iteB (thrownB r) (reqB "thrown" [sendB (call1 "js.lib.thrownVal" r) h2]) (reqB "ret" [sendB r h2]))
                fun rep => callN "js.host.after" [performB rep, args, h2]) ]
      (resB a h)
  | _ => failB resTy "js.refused.internal-arity"

def reqHDef : DefDecl := defE [vTy, vTy, heapTy] resTy fun xs => match xs with
  | [req, args, h] => callN "js.host.after" [performB req, args, h]
  | _ => failB resTy "js.refused.internal-arity"

/-- `f.call(this, ...args)`: a host function is a request; a function of the program is invoked. -/
def applyHDef : DefDecl := defE [vTy, vTy, vTy, heapTy] resTy fun xs => match xs with
  | [f, th, args, h] =>
    iteB (isHostB f) (callN "js.host.reqH" [reqArgsB "apply" [f, sendB th h] args (fun x => sendB x h), args, h])
      (refCase f (fun _ => callN "js.heap.invoke" [f, th, args, h]) (failB resTy "js.refused.host-call-of-program-value"))
  | _ => failB resTy "js.refused.internal-arity"

def noArgsB : B := arrVB (arrEmptyB vTy)

def getHDef : DefDecl := defE [vTy, .bytes, heapTy] resTy fun xs => match xs with
  | [o, key, h] =>
    iteB (isHostB o) (callN "js.host.reqH" [reqB "get" [o, strVB key], noArgsB, h])
      (resB (callN "js.heap.getV" [o, key, h]) h)
  | _ => failB resTy "js.refused.internal-arity"

def methodHDef : DefDecl := defE [vTy, .bytes, vTy, heapTy] resTy fun xs => match xs with
  | [o, key, args, h] =>
    resCase (callN "js.host.getH" [o, key, h]) fun f h1 =>
      iteB (thrownB f) (resB f h1) (callN "js.host.applyH" [f, o, args, h1])
  | _ => failB resTy "js.refused.internal-arity"

def setHDef : DefDecl := defE [vTy, .bytes, vTy, heapTy] resTy fun xs => match xs with
  | [o, key, v, h] =>
    iteB (isHostB o)
      (resCase (callN "js.host.reqH" [reqB "set" [o, strVB key, sendB v h], arrVB (arrPushB vTy (arrEmptyB vTy) v), h])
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

/-- The library definitions of the boundary. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.host.settle", settleDef), ("js.host.reqV", reqVDef), ("js.host.applyV", applyVDef), ("js.host.getV", getVDef),
    ("js.host.methodV", methodVDef), ("js.host.setV", setVDef), ("js.host.newV", newVDef), ("js.host.globalV", globalVDef),
    ("js.host.after", afterDef), ("js.host.reqH", reqHDef), ("js.host.applyH", applyHDef), ("js.host.getH", getHDef),
    ("js.host.methodH", methodHDef), ("js.host.setH", setHDef), ("js.host.newH", newHDef), ("js.host.globalH", globalHDef) ]

end TypeScriptPlugin.JsHost
