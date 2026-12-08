import Noema.Query.Nodes
import Noema.Query.Facts
/-!
# TypeScript constructs and facts for cross-language queries (WG-6596)

Read from the stored layer-1 trees (the `typescript` and `tsx` grammars), nothing else.

* **Constructs** (dialect `ts-syntax`, kind `fn`, key `<path>:<A.b.c>`): every `function` declaration, method, and
  arrow or function expression bound to a name (`const f = ...`, `name: () => ...`), named by the chain of names that
  enclose it (`rust.health` for the `health` property of the object `rust`).  Its span is the node's.
* **Facts**
  * `calls`: a call whose callee text names exactly one construct (`rust.tools()` is `rust.tools`; a bare name is a
    construct of the same file, or the only one of the store).  Several candidates make an unknown `calls` that lists them;
    no candidate (a library, a DOM method) makes no fact: only code in the store has constructs.
  * `consumes` of an HTTP endpoint: a call of a function of the same file whose body calls `fetch` (a *fetch wrapper*)
    consumes the endpoint named by its URL argument: a string, a template (`${x}` is `{}`), or a call of a local path
    helper on one (`dn("/health")`).  The verb is a string argument naming one (`"POST"`), else `GET`.  The query string
    is cut.  A URL that is none of these is an unknown `consumes` of `http:*`, with the reason.
  * `effect`: `fetch` and the browser globals with an effect class.
-/
namespace TypeScriptPlugin.Query
open Noema Noema.Layer1 Noema.Query

def dialectName : String := "ts-syntax"
def tFn : TypeId := "ts.syntax.Fn"

def typeObjects : List (ObjId × SemObject) :=
  [(tFn, .type ⟨0, [⟨"Fn", [.str, .str, .int]⟩]⟩)]

/-- A construct: its key, the node, and the chain of its names. -/
structure Fn where
  key : String
  path : String
  node : Nat
  name : String

structure File where
  path : String
  tree : Tree
  ns : Array Node
  cs : Array (Array Nat)

def File.ofTree (kinds : Array String) (path : String) (t : Tree) : File :=
  let ns := nodes kinds t
  ⟨path, t, ns, children ns⟩

def File.kids (f : File) (i : Nat) : Array Nat := f.cs.getD i #[]

def File.node (f : File) (i : Nat) : Node := f.ns.getD i default

/-- The text of the first child of kind in `ks`. -/
def File.childText (f : File) (i : Nat) (ks : List String) : Option String :=
  (f.kids i).findSome? fun c => if ks.contains (f.node c).kind then some (nodeText f.tree (f.node c)) else none

def isFnValue (k : String) : Bool := k == "arrow_function" || k == "function_expression" || k == "function"

/-- The name a node introduces, and whether it is a function. -/
def File.nameOf (f : File) (i : Nat) : Option (String × Bool) :=
  match (f.node i).kind with
  | "function_declaration" => (f.childText i ["identifier"]).map (·, true)
  | "method_definition" => (f.childText i ["property_identifier"]).map (·, true)
  | "class_declaration" => (f.childText i ["type_identifier", "identifier"]).map (·, false)
  | "variable_declarator" =>
    (f.childText i ["identifier"]).map (·, (f.kids i).any fun c => isFnValue (f.node c).kind)
  | "pair" =>
    (f.childText i ["property_identifier"]).map (·, (f.kids i).any fun c => isFnValue (f.node c).kind)
  | _ => none

/-- The chain of names enclosing node `i`, outermost first, including its own. -/
def File.chain (f : File) (i : Nat) : List String := Id.run do
  let mut out : List String := []
  let mut cur : Option Nat := some i
  for _ in [0:64] do
    match cur with
    | none => pure ()
    | some c =>
      match f.nameOf c with
      | some (n, _) => out := n :: out
      | none => pure ()
      cur := (f.node c).parent
  return out

def File.fns (f : File) : Array Fn := Id.run do
  let mut out : Array Fn := #[]
  for i in [0:f.ns.size] do
    match f.nameOf i with
    | some (n, true) => out := out.push ⟨f.path ++ ":" ++ ".".intercalate (f.chain i), f.path, i, n⟩
    | _ => pure ()
  return out

/-- The innermost function node that holds node `i`. -/
def File.owner (f : File) (fnNodes : Std.HashSet Nat) (i : Nat) : Option Nat := Id.run do
  let mut cur : Option Nat := some i
  for _ in [0:256] do
    match cur with
    | none => pure ()
    | some c =>
      if fnNodes.contains c then return some c
      cur := (f.node c).parent
  return none

def File.within (f : File) (c i : Nat) : Bool :=
  let a := f.node c
  let b := f.node i
  a.first ≤ b.first && b.last ≤ a.last

def argNodes (f : File) (call : Nat) : List Nat :=
  match (f.kids call).find? fun c => (f.node c).kind == "arguments" with
  | none => []
  | some a => ((f.kids a).filter fun c => !["(", ")", ","].contains (f.node c).kind).toList

/-- The text of a string or template literal, `${...}` as `{}`. -/
def File.literal (f : File) (i : Nat) : Option String :=
  let n := f.node i
  if n.kind == "string" || n.kind == "template_string" then
    some ((f.kids i).foldl (fun acc c =>
      match (f.node c).kind with
      | "string_fragment" => acc ++ nodeText f.tree (f.node c)
      | "template_substitution" => acc ++ "{}"
      | _ => acc) "")
  else none

/-- The URL path a call argument names: a literal, or a path helper called on a literal (`dn("/health")`). -/
def File.urlOf (f : File) (helpers : List String) (i : Nat) : Option String :=
  let path (s : String) : String :=
    let s := if s.startsWith "{}/" then (s.drop 2).toString else s
    (s.splitOn "?").headD s
  match f.literal i with
  | some s => some (path s)
  | none =>
    if (f.node i).kind == "call_expression" then
      match (f.kids i)[0]?, argNodes f i with
      | some c, a :: _ =>
        if helpers.contains (nodeText f.tree (f.node c)) then (f.literal a).map path else none
      | _, _ => none
    else none

def verbs : List String := ["GET", "POST", "PUT", "DELETE", "PATCH"]

/-- The effect class of a call or construction by its callee text. -/
def effectOf (callee : String) : Option String :=
  let table : List (String × String) :=
    [("fetch", "net"), ("XMLHttpRequest", "net"), ("WebSocket", "net"), ("localStorage.", "storage"),
     ("sessionStorage.", "storage"), ("indexedDB", "storage"), ("document.", "dom"), ("window.", "dom"),
     ("history.", "dom"), ("location.", "dom"), ("setTimeout", "timer"), ("setInterval", "timer"),
     ("requestAnimationFrame", "timer"), ("console.", "stdio"), ("Date.now", "clock"), ("Math.random", "random")]
  (table.find? fun (p, _) => if p.endsWith "." then callee.startsWith p else callee == p).map (·.2)

def clean (s : String) : String := (s.replace " " "").replace "?." "." |>.replace "\n" ""

def edgeLine (rel src dst how path : String) (n : Node) : String :=
  "\t".intercalate ["edge", rel, escape src, escape dst, how, escape path, s!"{n.sl}:{n.sc}-{n.el}:{n.ec}"]

def unknownLine (rel src hint reason path : String) (n : Node) : String :=
  "\t".intercalate ["unknown", rel, escape src, escape hint, escape reason, escape path, s!"{n.sl}:{n.sc}-{n.el}:{n.ec}"]

/-- Constructs and fact lines of a set of files. -/
def analyse (files : List File) : List Spec × List String := Id.run do
  let allFns : Array Fn := files.foldl (fun acc f => acc ++ f.fns) #[]
  let mut specs : List Spec := []
  for f in files do
    for fn in f.fns do
      let n := f.node fn.node
      specs := specs ++ [{ dialect := dialectName, kind := "fn", key := fn.key, objId := "ts.fn:" ++ fn.key, typeId := tFn
                           value := .con tFn 0 [strD fn.key, strD f.path, natD n.sl], path := f.path,
                           sl := n.sl, sc := n.sc, el := n.el, ec := n.ec }]
  let mut lines : List String := []
  for f in files do
    let mine := f.fns
    let fnNodes : Std.HashSet Nat := mine.foldl (fun s x => s.insert x.node) {}
    let keyOfNode (i : Nat) : Option String := (mine.find? fun x => x.node == i).map (dialectName ++ ":" ++ ·.key)
    let calls : List Nat := (List.range f.ns.size).filter fun i => (f.node i).kind == "call_expression" || (f.node i).kind == "new_expression"
    let calleeOf (c : Nat) : String := match (f.kids c)[0]? with | some k => clean (nodeText f.tree (f.node k)) | none => ""
    -- fetch wrappers of this file: functions whose body calls fetch
    let wrappers : List String := mine.toList.filter (fun x => calls.any fun c => f.within x.node c && calleeOf c == "fetch") |>.map (·.name)
    -- local path helpers: functions of this file that are not wrappers and return a template that begins with a substitution
    let helpers : List String := mine.toList.filter (fun x =>
        !wrappers.contains x.name && (List.range f.ns.size).any fun i =>
          f.within x.node i && (f.node i).kind == "template_string" &&
          match (f.kids i)[0]? with | some _ => (f.kids i).any (fun k => (f.node k).kind == "template_substitution") && ((f.literal i).getD "").startsWith "{}{}" | none => false) |>.map (·.name)
    for c in calls do
      let some own := f.owner fnNodes c | continue
      let some src := keyOfNode own | continue
      let n := f.node c
      let callee := calleeOf c
      match effectOf callee with
      | some eff => lines := lines ++ [edgeLine "effect" src s!"effect:{eff}:{callee}" "layer1-callee-name" f.path n]
      | none => pure ()
      if wrappers.contains callee then
        let args := argNodes f c
        let verb := (args.findSome? fun a => (f.literal a).bind fun s => if verbs.contains s then some s else none).getD "GET"
        match args.findSome? fun a => if (f.literal a).any verbs.contains then none else f.urlOf helpers a with
        | some u =>
          lines := lines ++ [edgeLine "consumes" src s!"http:{verb} {normRoute u}" "fetch-wrapper" f.path n]
        | none =>
          lines := lines ++ [unknownLine "consumes" src "http:*" s!"the URL of this call of the fetch wrapper `{callee}` is not a literal, a template or a path helper on one" f.path n]
      else
        let cands := allFns.toList.filter fun x =>
          let tail := (x.key.drop (x.path.length + 1)).toString
          (tail == callee || tail.endsWith ("." ++ callee)) && (callee.contains '.' || x.path == f.path || true)
        let same := cands.filter (·.path == f.path)
        let pick := if callee.contains '.' || same.isEmpty then cands else same
        match pick with
        | [x] => if x.key != (src.drop (dialectName.length + 1)).toString then
            lines := lines ++ [edgeLine "calls" src (dialectName ++ ":" ++ x.key) "layer1-callee-name" f.path n]
        | [] => pure ()
        | xs => lines := lines ++ [unknownLine "calls" src (";".intercalate (xs.map (dialectName ++ ":" ++ ·.key)))
                    s!"`{callee}` names {xs.length} constructs by name" f.path n]
  return (specs, lines)

end TypeScriptPlugin.Query
