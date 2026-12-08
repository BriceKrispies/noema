import RustStd.Elab
import Noema.Authority.Host
import Noema.Core.Machine
import Noema.Graph.Object
/-!
# Loading the models (WG-6442)

`load` takes the forms of every model file and produces the types and definitions they declare, as kernel
objects:

* `(type "census path" Short (T..) (Ctor field..)..)` declares an algebraic type; `(type Helper (T..) ..)`
  declares a helper type that belongs to no census item.
* `(def "census path" [short] (T..) TYPE BODY)` defines the model of a standard-library item; the type
  parameters of the item are the `(T..)`.  `(def helper (T..) TYPE BODY)` defines a helper.
* `(same "path" "other path")` and `(sames ("p1" "p2"..) "other path")` model items whose behaviour is
  exactly that of another model (the items of a family that differ only in the Rust type they are written for).
* `(refuse "path" "reason")` records a named refusal: the item is not modelled, and why.

Identities: a census path `P` becomes the definition (or type) `rust.std:P`; a helper `h` becomes `rust.std.h.h`.
-/
namespace RustStd
open Noema

structure Loaded where
  reg : Reg
  types : List (TypeId × TypeDecl)
  defs : List (DefId × DefDecl)
  /-- Source names of the definitions that model census items (census path), or the helper's name. -/
  census : List String
  refusals : List (String × String)

/-- The kernel name of a census item: `rust.std.` and the census def path (so the translation of a call
finds the model by the path of the item it calls); items outside the census are `rust.std.extra:` and their path. -/
partial def idOf (ids : Std.HashMap String String) (p : String) : String :=
  -- `(same ..)` and `(sames ..)` name the `@heap` variants of items too; `@thr` and `@main` are the variants of the
  -- thread models (WG-6544): inside a thread of a scope, and called from code outside every scope
  if p.endsWith "@heap" then idOf ids (p.dropEnd 5).toString ++ "@heap" else
  if p.endsWith "@eff" then idOf ids (p.dropEnd 4).toString ++ "@eff" else
  if p.endsWith "@thr" then idOf ids (p.dropEnd 4).toString ++ "@thr" else
  if p.endsWith "@main" then idOf ids (p.dropEnd 5).toString ++ "@main" else
  match ids.get? p with
  | some id => "rust.std." ++ id
  | none => "rust.std.extra:" ++ p

def itemId (ids : Std.HashMap String String) (nameSx : Sx) : Except String (String × Bool) :=
  match nameSx with
  | .str p =>
    if p.startsWith "rust.std." then .ok (p, false)
    -- the host's types keep their identity (`Noema.Authority.hostTypes`; WG-6519)
    else if p.startsWith "host." then .ok (p, false)
    -- the variants: `@heap`, `@eff` (WG-6519), `@thr` and `@main` (WG-6544), and their combinations (`idOf`)
    else if p.endsWith "@heap" || p.endsWith "@eff" || p.endsWith "@thr" || p.endsWith "@main" then .ok (idOf ids p, false)
    else .ok (idOf ids p, true)
  | .atom a =>
    -- the tuple types are the translation's `rust.tuple.<n>` (NAMING.md)
    if a.startsWith "Tuple" && (a.drop 5).all Char.isDigit && a.length > 5 then .ok ("rust.tuple." ++ a.drop 5, false)
    else .ok ("rust.std.h." ++ a, false)
  | _ => .error "a model name is a quoted census path or an atom"

def tparamNames (sx : Sx) : Except String (List String) :=
  match sx with
  | .list xs =>
    xs.mapM fun x => match x with
      | .atom a => .ok a
      | _ => .error "type parameters are atoms"
  | _ => .error "expected a list of type parameters"

structure TypeForm where
  name : Sx
  short : String
  params : List String
  ctors : List (String × List Sx)

def parseTypeForm (rest : List Sx) : Except String TypeForm := do
  let some name := rest.head? | throw "(type name ...)"
  let rest := rest.tail
  let (short, rest) ← match name, rest with
    | .str _, .atom s :: more => pure (s, more)
    | .atom a, _ => pure (a, rest)
    | _, _ => throw "(type \"path\" Short (params) ctors...)"
  let some ps := rest.head? | throw "(type ... (params) ctors...)"
  let params ← tparamNames ps
  let ctors ← rest.tail.mapM fun c => match c with
    | .list (.atom n :: fs) => .ok (n, fs)
    | _ => .error s!"bad constructor {c.fmt}"
  pure { name, short, params, ctors }

structure DefForm where
  name : Sx
  short : Option String
  params : List String
  ty : Sx
  body : Sx

def parseDefForm (rest : List Sx) : Except String DefForm := do
  let some name := rest.head? | throw "(def name ...)"
  match rest.tail with
  | .atom s :: ps :: ty :: body :: [] => do
    pure { name, short := some s, params := ← tparamNames ps, ty, body }
  | ps :: ty :: body :: [] => do
    pure { name, short := none, params := ← tparamNames ps, ty, body }
  | _ => throw s!"(def name [short] (params) type body): {name.fmt}"

/-- The registry after the types, then after the definition signatures. -/
def collectTypes (ids : Std.HashMap String String) (forms : List Sx) : Except String Reg := do
  -- pass one: names, arities and constructor names, so that field types may refer to any type
  let mut reg : Reg := {}
  let mut parsed : List (TypeForm × String) := []
  for f in forms do
    match f with
    | .list (.atom "type" :: rest) =>
      let tf ← parseTypeForm rest
      let (id, _) ← itemId ids tf.name
      let ti : TInfo := { id, decl := { arity := tf.params.length, ctors := tf.ctors.map fun (n, _) => { name := n, fields := [] } },
                          ctorNames := tf.ctors.map (·.1) }
      if reg.types.contains tf.short then throw s!"duplicate type name {tf.short}"
      reg := { reg with types := reg.types.insert tf.short ti, typeIds := reg.typeIds.insert id ti }
      parsed := parsed ++ [(tf, id)]
    | _ => pure ()
  -- pass two: the field types
  for (tf, id) in parsed do
    let mut ctors : List CtorDecl := []
    for (n, fs) in tf.ctors do
      let ftys ← fs.mapM (parseTy reg tf.params 64)
      ctors := ctors ++ [{ name := n, fields := ftys }]
    -- a host type is the host's own declaration, exactly (the models name its constructor for themselves)
    if id.startsWith "host." then
      match Noema.Authority.hostTypes.lookup id with
      | some d =>
        if d.arity != tf.params.length || d.ctors.map (·.fields) != ctors.map (·.fields) then
          throw s!"host type {id}: the fields differ from Noema.Authority.hostTypes"
        ctors := d.ctors
      | none => throw s!"{id} is not a host type"
    let ti : TInfo := { id, decl := { arity := tf.params.length, ctors }, ctorNames := tf.ctors.map (·.1) }
    reg := { reg with types := reg.types.insert tf.short ti, typeIds := reg.typeIds.insert id ti }
  -- constructor names
  let mut cs : Std.HashMap String (TInfo × Nat) := {}
  for (_, ti) in reg.types.toList do
    let mut k := 0
    for n in ti.ctorNames do
      if cs.contains n then throw s!"constructor name {n} is used by two types"
      cs := cs.insert n (ti, k)
      k := k + 1
  pure { reg with ctors := cs }

def collectDefs (ids : Std.HashMap String String) (reg : Reg) (forms : List Sx) : Except String Reg := do
  let mut reg := reg
  for f in forms do
    match f with
    | .list (.atom "def" :: rest) =>
      let df ← parseDefForm rest
      let (id, _) ← itemId ids df.name
      let ty ← parseTy reg df.params 64 df.ty
      let info : DInfo := { id, params := df.params.length, ty, tparams := df.params }
      let key := match df.name with | .str p => "@" ++ p | .atom a => a | _ => ""
      if reg.defs.contains key then throw s!"duplicate definition {key}"
      reg := { reg with defs := reg.defs.insert key info }
      if let some s := df.short then
        if reg.defs.contains s then throw s!"duplicate short name {s}"
        reg := { reg with defs := reg.defs.insert s info }
    | .list (.atom "same" :: .str p :: .str q :: []) =>
      let some d := reg.defs.get? ("@" ++ q) | throw s!"(same \"{p}\" \"{q}\"): {q} is defined later or not at all"
      reg := { reg with defs := reg.defs.insert ("@" ++ p) { d with id := idOf ids p } }
    | .list (.atom "sames" :: .list ps :: .str q :: []) =>
      let some d := reg.defs.get? ("@" ++ q) | throw s!"(sames .. \"{q}\"): defined later or not at all"
      for p in ps do
        match p with
        | .str p => reg := { reg with defs := reg.defs.insert ("@" ++ p) { d with id := idOf ids p } }
        | _ => throw "sames: paths are strings"
    | _ => pure ()
  pure reg

/-- Elaborates one definition and re-checks nothing: the kernel check is done on the whole set. -/
def elabDef (reg : Reg) (df : DefForm) : Except String DefDecl := do
  let ty ← parseTy reg df.params 64 df.ty
  let reg := { reg with tps := df.params }
  let r := (elabE reg 4000 [] (some ty) df.body).run {}
  match r with
  | .error e => throw e
  | .ok ((e, t), st) =>
    let res := (do unify 64 ty t : M Unit).run st
    match res with
    | .error e => throw s!"the body has type {zonkPure st.sol t}, the declared type is {ty}: {e}"
    | .ok ((), st) =>
      let g := zonkPure st.sol
      let e := mapExprTy g e
      if exprHasMeta e then throw "a type argument could not be inferred; use (inst NAME (T..) args..) or (the T e)"
      pure { params := df.params.length, ty, body := e }

/-- The in-out convention (NAMING.md): a function with `&mut` parameters returns the declared result first and then the
final value of each `&mut` parameter.  `(inout "path" ...)` names the definitions written with the updated values first
and the result last (`Tuple2 updated result`, `Tuple3 updated1 updated2 result`); each is kept as a helper and the census
item becomes a wrapper that returns the components in the convention's order. -/
def expandInout (forms : List Sx) : Except String (List Sx) := do
  let mut names : List String := []
  for f in forms do
    match f with
    | .list (.atom "inout" :: ps) =>
      for p in ps do
        match p with
        | .str q => names := names ++ [q]
        | _ => throw "(inout \"path\" ...)"
    | _ => pure ()
  let mut out : List Sx := []
  let mut seen : List String := []
  for f in forms do
    match f with
    | .list (.atom "inout" :: _) => pure ()
    | .list (.atom "def" :: .str p :: rest) =>
      if names.contains p then
        seen := seen ++ [p]
        let (short, rest) := match rest with
          | .atom s :: more => (some s, more)
          | _ => (none, rest)
        match rest with
        | ps :: ty :: body :: [] =>
          let rawName := short.getD ("inout:" ++ p)
          let (ty', n, tup) ← match ty with
            | .list (.atom "->" :: parts) =>
              match parts.getLast? with
              | some (.list [.atom "Tuple2", a, b]) =>
                pure (Sx.list (.atom "->" :: parts.dropLast ++ [.list [.atom "Tuple2", b, a]]), parts.length - 1, 2)
              | some (.list [.atom "Tuple3", a, b, c]) =>
                pure (Sx.list (.atom "->" :: parts.dropLast ++ [.list [.atom "Tuple3", c, a, b]]), parts.length - 1, 3)
              | _ => throw s!"inout {p}: the result is not a Tuple2 or Tuple3"
            -- an effect-carrying variant (`->e`, WG-6519)
            | .list (.atom "->e" :: effs :: parts) =>
              match parts.getLast? with
              | some (.list [.atom "Tuple2", a, b]) =>
                pure (Sx.list (.atom "->e" :: effs :: parts.dropLast ++ [.list [.atom "Tuple2", b, a]]), parts.length - 1, 2)
              | some (.list [.atom "Tuple3", a, b, c]) =>
                pure (Sx.list (.atom "->e" :: effs :: parts.dropLast ++ [.list [.atom "Tuple3", c, a, b]]), parts.length - 1, 3)
              | _ => throw s!"inout {p}: the result is not a Tuple2 or Tuple3"
            | _ => throw s!"inout {p}: not a function type"
          let xs := (List.range n).map fun i => Sx.atom s!"x{i}"
          let call := Sx.list (Sx.atom rawName :: xs)
          let alt := if tup == 2 then Sx.list [.atom "T2", .list [.atom "a", .atom "b"], .list [.atom "T2", .atom "b", .atom "a"]]
            else Sx.list [.atom "T3", .list [.atom "a", .atom "b", .atom "c"], .list [.atom "T3", .atom "c", .atom "a", .atom "b"]]
          out := out ++ [.list [.atom "def", .atom rawName, ps, ty, body]]
          out := out ++ [.list [.atom "def", .str p, ps, ty', .list [.atom "lam", .list xs, .list [.atom "case", call, alt]]]]
        | _ => throw s!"inout {p}: bad definition"
      else out := out ++ [f]
    | _ => out := out ++ [f]
  for q in names do
    if !seen.contains q then throw s!"inout: no definition of {q}"
  pure out

/-- The pattern convention (NAMING.md): a `str` method generic over its pattern takes the pattern dictionary
`P -> Pat` first and then its arguments in MIR order, the `str` and the pattern `P`.  `(patfn "path" ...)` names the
definitions written with `Pat` in their signature (`Pat str ...` or `str Pat ...`); each is kept as a helper and the
census item becomes a wrapper with the dictionary and a type parameter `P`. -/
def expandPatfn (forms : List Sx) : Except String (List Sx) := do
  let mut names : List String := []
  for f in forms do
    match f with
    | .list (.atom "patfn" :: ps) =>
      for p in ps do
        match p with
        | .str q => names := names ++ [q]
        | _ => throw "(patfn \"path\" ...)"
    | _ => pure ()
  let mut out : List Sx := []
  let mut seen : List String := []
  for f in forms do
    match f with
    | .list (.atom "patfn" :: _) => pure ()
    | .list (.atom "def" :: .str p :: rest) =>
      if names.contains p then
        seen := seen ++ [p]
        let (short, rest) := match rest with
          | .atom s :: more => (some s, more)
          | _ => (none, rest)
        match rest with
        | .list ps :: .list (.atom "->" :: parts) :: body :: [] =>
          let rawName := short.getD ("patfn:" ++ p)
          let args := parts.dropLast
          let ret := parts.getLast!
          let isPat := fun (x : Sx) => match x with | .atom "Pat" => true | _ => false
          let isStr := fun (x : Sx) => match x with | .atom "str" => true | _ => false
          let ty0 := args.map fun a => if isPat a then Sx.atom "P" else a
          -- MIR order: the str first, then the pattern
          let swap := match args with | a :: b :: _ => isPat a && isStr b | _ => false
          let tyArgs := if swap then (match ty0 with | a :: b :: more => b :: a :: more | l => l) else ty0
          let xs := (List.range args.length).map fun i => Sx.atom s!"x{i}"
          let xsMir := if swap then (match xs with | a :: b :: more => b :: a :: more | l => l) else xs
          -- the lambda binds the arguments in MIR order; the call passes them in the helper's order
          let callArgs := (args.zip xs).map fun (a, x) => if isPat a then Sx.list [.atom "d", x] else x
          let dict := Sx.list [.atom "->", .atom "P", .atom "Pat"]
          let ty' := Sx.list (.atom "->" :: dict :: tyArgs ++ [ret])
          out := out ++ [.list [.atom "def", .atom rawName, .list ps, .list (.atom "->" :: parts), body]]
          out := out ++ [.list [.atom "def", .str p, .list (ps ++ [.atom "P"]), ty',
            .list [.atom "lam", .list (.atom "d" :: xsMir), .list (Sx.atom rawName :: callArgs)]]]
        | _ => throw s!"patfn {p}: bad definition"
      else out := out ++ [f]
    | _ => out := out ++ [f]
  for q in names do
    if !seen.contains q then throw s!"patfn: no definition of {q}"
  pure out

def load (ids : Std.HashMap String String) (forms : List Sx) : Except String Loaded := do
  let forms ← expandPatfn forms
  let forms ← expandInout forms
  let reg ← collectTypes ids forms
  let reg ← collectDefs ids reg forms
  let mut types : List (TypeId × TypeDecl) := []
  for (_, ti) in reg.types.toList do
    types := types ++ [(ti.id, ti.decl)]
  let mut defs : List (DefId × DefDecl) := []
  let mut census : List String := []
  let mut refusals : List (String × String) := []
  for f in forms do
    match f with
    | .list (.atom "def" :: rest) =>
      let df ← parseDefForm rest
      let (id, isCensus) ← itemId ids df.name
      match elabDef reg df with
      | .ok d =>
        defs := defs ++ [(id, d)]
        if isCensus then census := census ++ [match df.name with | .str p => p | _ => ""]
      | .error e => throw s!"{df.name.fmt}: {e}"
    | .list (.atom "same" :: .str p :: .str q :: []) =>
      let some d := reg.defs.get? ("@" ++ q) | throw "same: unknown"
      let targs := (List.range d.params).map Ty.tvar
      defs := defs ++ [(idOf ids p, { params := d.params, ty := d.ty, body := .ref d.id targs })]
      census := census ++ [p]
    | .list (.atom "sames" :: .list ps :: .str q :: []) =>
      let some d := reg.defs.get? ("@" ++ q) | throw "sames: unknown"
      let targs := (List.range d.params).map Ty.tvar
      for p in ps do
        match p with
        | .str p =>
          defs := defs ++ [(idOf ids p, { params := d.params, ty := d.ty, body := .ref d.id targs })]
          census := census ++ [p]
        | _ => pure ()
    | .list (.atom "refuse" :: .str p :: .str why :: []) => refusals := refusals ++ [(p, why)]
    | .list (.atom "refuse" :: .list ps :: .str why :: []) =>
      for p in ps do
        match p with
        | .str p => refusals := refusals ++ [(p, why)]
        | _ => pure ()
    | .list (.atom "type" :: _) => pure ()
    | other => throw s!"unknown top-level form {(other.fmt).take 60}"
  for f in forms do
    match f with
    | .list (.atom "type" :: .str p :: _) => census := census ++ [p]
    | _ => pure ()
  pure { reg, types, defs, census, refusals }

/-- The kernel program of a loaded model set (hash-map lookups). -/
def Loaded.program (l : Loaded) : Program :=
  let ts : Std.HashMap TypeId TypeDecl := l.types.foldl (fun m (i, d) => m.insert i d) {}
  let ds : Std.HashMap DefId DefDecl := l.defs.foldl (fun m (i, d) => m.insert i d) {}
  { type? := fun i => ts.get? i, eff? := fun op => Noema.Authority.hostEffects.lookup op, def? := fun i => ds.get? i }

def Loaded.snapshot (l : Loaded) : Snapshot :=
  let entries : List (ObjId × SemObject) :=
    (l.types.map fun (i, d) => (i, SemObject.type d)) ++ (l.defs.map fun (i, d) => (i, SemObject.defn d))
  Snapshot.ofList (entries.toArray.qsort (fun a b => a.1 < b.1) |>.toList)

end RustStd
