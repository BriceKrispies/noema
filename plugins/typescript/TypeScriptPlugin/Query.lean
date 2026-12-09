import Noema.Query.Nodes
import TypeScriptPlugin.Export
import Std.Data.HashMap
import Noema.Query.Facts
/-!
# TypeScript constructs and facts for cross-language queries (WG-6596)

Read from the stored layer-1 trees (the `typescript` and `tsx` grammars), nothing else.

* **Constructs** (dialect `ts-syntax`, kind `fn`, key `<path>:<A.b.c>`): every `function` declaration, method, and
  arrow or function expression bound to a name (`const f = ...`, `name: () => ...`), named by the chain of names that
  enclose it (`rust.health` for the `health` property of the object `rust`).  Its span is the node's.
* **Facts**
  * `calls`: a call whose callee the checker resolved (the `TSX1` export of the project, WG-6541): the callee's symbol has a
    declaration, and the construct whose name is that declaration's name is the target; an imported name is followed through
    the export's `IMPORT` records to the exporting file.  A callee that is computed, or whose symbol is declared but is no
    function construct (a parameter, a variable), is an unknown `calls` with the reason; a callee declared in a library file
    makes no fact: only code in the store has constructs.  Without an export the callee's text is matched against the
    constructs' names (several matches make an unknown).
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
  /-- the line and column of the name's own node, how a declaration of the checker finds its construct -/
  nl : Nat
  nc : Nat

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

/-- Test registrars (`test`, `it`, `describe` and their modifiers) and the methods a server registers a route with. -/
def testRegistrars : List String := ["test", "it", "describe", "step", "only", "skip", "fixme", "serial", "parallel", "todo", "fail", "slow"]
def routeMethods : List String := ["get", "post", "put", "patch", "delete", "options", "head", "all"]

def lastSegment (callee : String) : String := (callee.splitOn ".").getLastD callee

/-- The call a function value is passed to, the callee's text, and the call's first argument when it is a literal. -/
def File.callbackSite (f : File) (i : Nat) : Option (Nat × String × String) := do
  let p ← (f.node i).parent
  if (f.node p).kind != "arguments" then none
  let call ← (f.node p).parent
  if (f.node call).kind != "call_expression" then none
  let ck ← (f.kids call)[0]?
  let first ← (f.kids p).find? fun c => !["(", ")", ","].contains (f.node c).kind
  if first == i then none
  let lit ← f.literal first
  some (call, (nodeText f.tree (f.node ck)).replace " " "", lit)

/-- The name of an anonymous function that a test registrar or a route registration takes: `test(title)`,
`GET /path`. Any other callback stays unnamed. -/
def File.callbackName (f : File) (i : Nat) : Option String := do
  let (_, callee, lit) ← f.callbackSite i
  let seg := lastSegment callee
  if testRegistrars.contains seg then some s!"{callee}({lit})"
  else if routeMethods.contains seg && lit.startsWith "/" then some s!"{seg.toUpper} {lit}"
  else none

/-- The name a node introduces, and whether it is a function. -/
def File.nameOf (f : File) (i : Nat) : Option (String × Bool) :=
  match (f.node i).kind with
  | "arrow_function" | "function_expression" | "function" => (f.callbackName i).map (·, true)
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
  let mut seen : Std.HashMap String Nat := {}
  for i in [0:f.ns.size] do
    match f.nameOf i with
    | some (n, true) =>
      -- a named callback has no name node of its own (its identifier child would be a parameter)
      let nm := if isFnValue (f.node i).kind then none else
        (f.kids i).find? fun c => ["identifier", "property_identifier", "type_identifier"].contains (f.node c).kind
      let nn := match nm with | some c => f.node c | none => f.node i
      -- anonymous callbacks add no name, so one chain can occur twice in a file: later ones get `#n`
      let base := f.path ++ ":" ++ ".".intercalate (f.chain i)
      let k := seen.getD base 0 + 1
      seen := seen.insert base k
      out := out.push ⟨if k == 1 then base else s!"{base}#{k}", f.path, i, n, nn.sl, nn.sc⟩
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


/-! ## The checker's resolution of a call -/

structure Checker where
  prefix_ : String
  fileIdx : Std.HashMap String Nat := {}
  filePath : Std.HashMap Nat String := {}
  syms : Std.HashMap Nat (String × Nat × Nat) := {}
  nodes : Std.HashMap Nat Export.NodeRec := {}
  kids : Std.HashMap Nat (Array Nat) := {}
  byStart : Std.HashMap (Nat × Nat) Nat := {}
  calls : Std.HashMap (Nat × Nat × Nat) Nat := {}
  imports : Std.HashMap (Nat × Nat) String := {}
  /-- per file, its `export ... from` declarations: `(exported, local)` names, or `none` for `export *`, and the target file -/
  reexports : Std.HashMap String (Array (Option (String × String) × String)) := {}

def jsStr (u : Export.JsStr) : String := String.ofList (u.toList.map fun x => Char.ofNat x.toNat)

def Checker.ofDoc (d : Export.Doc) (prefix_ : String) : Checker := Id.run do
  let mut c : Checker := { prefix_ }
  for f in d.files do
    let p := prefix_ ++ jsStr f.path
    c := { c with fileIdx := c.fileIdx.insert p f.idx, filePath := c.filePath.insert f.idx p }
  for s in d.syms do
    c := { c with syms := c.syms.insert s.idx (jsStr s.name, s.declFile, s.declPos) }
  for n in d.nodes do
    c := { c with nodes := c.nodes.insert n.id n }
    c := { c with kids := c.kids.insert n.parent ((c.kids.getD n.parent #[]).push n.id) }
    if !c.byStart.contains (n.file, n.start) then c := { c with byStart := c.byStart.insert (n.file, n.start) n.id }
    if n.kind == "CallExpression" then c := { c with calls := c.calls.insert (n.file, n.start, n.stop) n.id }
  for i in d.imports do
    if i.target.startsWith "F" then
      match (i.target.drop 1).toString.toNat? with
      | some t => c := { c with imports := c.imports.insert (i.file, i.node) (c.filePath.getD t "") }
      | none => pure ()
  let kindOf (i : Nat) : String := (c.nodes.get? i).map (·.kind) |>.getD ""
  let kidsOf (i : Nat) : Array Nat := c.kids.getD i #[]
  let symName (i : Nat) : String := ((c.nodes.get? i).bind fun n => c.syms.get? n.sym).map (·.1) |>.getD ""
  for i in d.imports do
    let some tp := c.imports.get? (i.file, i.node) | continue
    let some fp := c.filePath.get? i.file | continue
    if tp.isEmpty || kindOf i.node != "ExportDeclaration" then continue
    let entries : Array (Option (String × String) × String) :=
      match (kidsOf i.node).find? (kindOf · == "NamedExports") with
      | some ne => (kidsOf ne).filterMap fun s =>
          match ((kidsOf s).filter (kindOf · == "Identifier")).toList with
          | [a] => some (some (symName a, symName a), tp)
          | [a, b] => some (some (symName b, symName a), tp)
          | _ => none
      | none => if (kidsOf i.node).any (kindOf · == "NamespaceExport") then #[] else #[(none, tp)]
    c := { c with reexports := c.reexports.insert fp (c.reexports.getD fp #[] ++ entries) }
  return c

/-- The function construct a file exports under `nm`, following `export ... from` chains (barrel files). -/
def Checker.exported (c : Checker) (fns : Array Fn) (tp nm : String) : Nat → Option Fn
  | 0 => none
  | fuel + 1 =>
    match fns.find? fun x => x.key == tp ++ ":" ++ nm with
    | some x => some x
    | none => (c.reexports.getD tp #[]).findSome? fun (e, t) =>
        match e with
        | some (exp, loc) => if exp == nm then c.exported fns t loc fuel else none
        | none => c.exported fns t nm fuel

/-- What the checker says a call calls. -/
inductive Res where
  /-- a declaration with this name node (file path, line, column) -/
  | decl (path : String) (nl nc : Nat) (kind : String)
  /-- an imported name: the file it is imported from and the name -/
  | imported (path name : String)
  /-- declared in a library (no file of the project) -/
  | library
  /-- no symbol, or no call in the export, with the reason -/
  | unresolved (why : String)

def Checker.kidsOf (c : Checker) (i : Nat) : Array Nat := c.kids.getD i #[]

def Checker.kindOf (c : Checker) (i : Nat) : String := (c.nodes.get? i).map (·.kind) |>.getD ""

/-- The first child of kind `k`. -/
def Checker.firstKid (c : Checker) (i : Nat) (k : String) : Option Nat :=
  (c.kidsOf i).find? fun x => c.kindOf x == k

def Checker.lastKid (c : Checker) (i : Nat) (k : String) : Option Nat :=
  (c.kidsOf i).foldl (fun acc x => if c.kindOf x == k then some x else acc) none

def Checker.resolve (c : Checker) (file : Nat) (start stop : Nat) : Res :=
  match c.calls.get? (file, start, stop) with
  | none => .unresolved "the call is not in the checker's export"
  | some call =>
    match (c.kidsOf call)[0]? with
    | none => .unresolved "a call with no callee"
    | some callee =>
      let name? : Option Nat :=
        match c.kindOf callee with
        | "Identifier" => some callee
        | "PropertyAccessExpression" => c.lastKid callee "Identifier"
        | _ => none
      match name? with
      | none => .unresolved s!"the callee is a computed expression ({c.kindOf callee})"
      | some nm =>
        let sym := (c.nodes.get? nm).map (·.sym) |>.getD 0
        match c.syms.get? sym with
        | none => .unresolved "the checker has no symbol for the callee"
        | some (sname, df, dpos) =>
          match c.filePath.get? df with
          | none => .library
          | some dpath =>
            match c.byStart.get? (df, dpos) with
            | none => .unresolved s!"the declaration of `{sname}` is not a node of the export"
            | some d =>
              let kind := c.kindOf d
              if kind == "ImportSpecifier" then
                -- follow the import: its declaration holds the module specifier
                let decl? := (List.range 6).foldl (fun acc _ => match acc with
                  | some x => if c.kindOf x == "ImportDeclaration" then some x else (c.nodes.get? x).map (·.parent)
                  | none => none) (some d)
                match decl? with
                | some idecl =>
                  let spec? := c.firstKid idecl "StringLiteral"
                  match [some idecl, spec?].findSome? fun x => x.bind fun n => c.imports.get? (df, n) with
                  | some tp => if tp.isEmpty then .unresolved "an import of an unknown file" else .imported tp sname
                  | none => .library
                | none => .unresolved "an import specifier outside an import declaration"
              else
                match c.firstKid d "Identifier" with
                | some idn =>
                  match c.nodes.get? idn with
                  | some nn => .decl dpath nn.line nn.col kind
                  | none => .unresolved "no name node"
                | none => .decl dpath 0 0 kind

/-- Constructs and fact lines of a set of files. -/
def u16Offsets (t : Tree) : Array Nat := Id.run do
  let mut out : Array Nat := #[]
  let mut u := 0
  for it in t.items do
    for b in it.text.data do
      out := out.push u
      if b &&& 0xC0 != 0x80 then u := u + (if b ≥ 0xF0 then 2 else 1)
  return out.push u

def analyse (files0 : List File) (checker : Option Checker := none) : List Spec × List String := Id.run do
  -- with the checker's export, the files of the checked project only (not vendored libraries)
  let files := match checker with | some ck => files0.filter fun (f : File) => ck.fileIdx.contains f.path | none => files0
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
    let offs := u16Offsets f.tree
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
      let n := f.node c
      let callee := calleeOf c
      let seg := lastSegment callee
      let args := argNodes f c
      let pathArg : Option String := args.head?.bind (f.literal ·) |>.bind fun s => if s.startsWith "/" then some s else none
      -- a route registration `.get("/path", handler)`: the handler provides the endpoint
      -- (a client call's second argument is its options, never a function)
      let handler : Option String :=
        if !(routeMethods.contains seg && callee.contains '.' && pathArg.isSome) then none else
        match args[1]? with
        | some h =>
          if isFnValue (f.node h).kind then keyOfNode h
          else if (f.node h).kind == "identifier" then
            let nm := nodeText f.tree (f.node h)
            (mine.find? fun x => x.name == nm && !(isFnValue (f.node x.node).kind && (f.callbackName x.node).isSome)).map (dialectName ++ ":" ++ ·.key)
          else none
        | none => none
      if let some hk := handler then
        let verb := if seg == "all" then "*" else seg.toUpper
        let route := "/".intercalate ((pathArg.getD "").splitOn "/" |>.map fun s => if s.startsWith ":" then "{}" else s)
        lines := lines ++ [edgeLine "provides" hk s!"http:{verb} {normRoute route}" "route-registration" f.path n]
        continue
      let some own := f.owner fnNodes c | continue
      let some src := keyOfNode own | continue
      -- an HTTP client call on a path (`request.post(`${base}/x`)`): the base expression is kept in `how`
      let reqPath : Option String := args.head?.bind fun a => (f.literal a).bind fun s =>
        if s.startsWith "/" || s.startsWith "{}/" then f.urlOf [] a else none
      if callee.contains '.' && (seg == "fetch" || routeMethods.contains seg || seg == "goto") && reqPath.isSome then
        let base : String := (args.head?.bind fun a => (f.kids a).findSome? fun k =>
          if (f.node k).kind == "template_substitution" then some ((nodeText f.tree (f.node k)).replace "${" "" |>.replace "}" "") else none).getD ""
        let how := if base.isEmpty then "http-client" else s!"http-client {base}"
        let u := normRoute (reqPath.getD "")
        if seg == "goto" then
          lines := lines ++ [edgeLine "navigates" src s!"page:{u}" how f.path n]
        else
          let optVerb := (List.range f.ns.size).findSome? fun k =>
            if args.drop 1 |>.any (fun a => f.within a k) then (f.literal k).bind fun s => if verbs.contains s then some s else none else none
          let verb := if seg == "fetch" then optVerb.getD "GET" else if seg == "all" then "*" else seg.toUpper
          lines := lines ++ [edgeLine "consumes" src s!"http:{verb} {u}" how f.path n]
        continue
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
        match checker with
        | none =>
          let cands := allFns.toList.filter fun x =>
            let tail := (x.key.drop (x.path.length + 1)).toString
            tail == callee || tail.endsWith ("." ++ callee)
          let same := cands.filter (·.path == f.path)
          let pick := if callee.contains '.' || same.isEmpty then cands else same
          match pick with
          | [x] => if x.key != (src.drop (dialectName.length + 1)).toString then
              lines := lines ++ [edgeLine "calls" src (dialectName ++ ":" ++ x.key) "layer1-callee-name" f.path n]
          | [] => pure ()
          | xs => lines := lines ++ [unknownLine "calls" src (";".intercalate (xs.map (dialectName ++ ":" ++ ·.key)))
                      s!"`{callee}` names {xs.length} constructs by name" f.path n]
        | some ck =>
          if (f.node c).kind == "call_expression" then
            let r := match ck.fileIdx.get? f.path with
              | none => Res.unresolved "the file is not in the checker's export"
              | some fi => ck.resolve fi (offs.getD n.bs 0) (offs.getD n.be 0)
            let target? : Option Fn := match r with
              | .decl dp nl nc _ => allFns.find? fun x => x.path == dp && x.nl == nl && x.nc == nc
              | .imported tp nm => ck.exported allFns tp nm 16
              | _ => none
            match r, target? with
            | _, some x => lines := lines ++ [edgeLine "calls" src (dialectName ++ ":" ++ x.key) "checker-symbol" f.path n]
            | .library, none => pure ()
            | .decl dp nl nc k, none =>
              lines := lines ++ [unknownLine "calls" src "" s!"`{callee}` is declared at {dp}:{nl}:{nc} as a {k}, not a function construct (a parameter, a variable, a class)" f.path n]
            | .imported tp nm, none =>
              lines := lines ++ [unknownLine "calls" src "" s!"`{callee}` is imported as `{nm}` from {tp}, which holds no function construct of that name" f.path n]
            | .unresolved why, none => lines := lines ++ [unknownLine "calls" src "" s!"`{callee}`: {why}" f.path n]
  return (specs, lines)

end TypeScriptPlugin.Query
