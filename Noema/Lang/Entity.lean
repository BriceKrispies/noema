import Noema.Lang.Elab
import Noema.Graph.Hash
/-!
# The `entity` clause: where an entity lives, and the family of definitions derived from it (WG-6797)

`entity $doc :: [of(adt($Doc, [])), in($project, [docs]), order([order]), unique(root)].` states an entity's type, its
home (a field path to a container of a parent entity or of the root type), its key and its refusal code.  The front end
derives from it a fixed family of ordinary definitions (`docs/design/entity-queries.md` section 4), exactly as
`derive T :: [eq, cmp].` derives `T#eq` and `T#cmp`: one total function of the declaration and the type declarations,
committed as `defn` objects and checked by the kernel like any definition.  Nothing here is a kernel change.

* `readEntity` reads the canonical right operand into an `EntityDecl`; `resolveEntity` resolves the home paths against
  the type declarations and the `T#names` notes (the field names) into an `EInfo`; `entityObjects` generates the note
  `m.w#entity` (the declaration, with a fingerprint of the types it read) and the members.
* A stored declaration is read back with `noteDecl` and re-derived with `rederiveNote`; `staleEntities` lists the
  members of a store that are not the derivation of their declaration (the emission gate and the audit use it).

Refusals: `lang.entity_home:` a path or home that does not resolve; `lang.entity_key:` a key that disagrees with its
container; `lang.entity_code:` a malformed refusal code; `lang.entity_cycle:` a parent chain that reaches itself or a key
path over the tuple bound; `lang.entity_unique:` a `unique` or `order` option that cannot be derived;
`lang.entity_stale:` a member that is not the derivation of its declaration (emission and the audit).
-/
namespace Noema.Lang
open Noema Noema.Stdlib Noema.Regex.Dsl

/-! ## The declaration -/

inductive EStep where
  | field (p : Pos) (f : String)
  | at (p : Pos) (v : Term)
  | as (p : Pos) (c : String)

inductive EHomeSpec where
  | inP (parent : Term) (path : List EStep)
  | viaR (def_ : String) (key : Ty) (keys : Option String)

inductive EKey where
  | none
  | ty (t : Ty)
  | index
  | field (f : String)

structure EHomeDecl where
  name : String
  spec : EHomeSpec
  code : Option String := none
  key : EKey := .none

structure EntityDecl where
  id : String
  params : Nat
  ofTy : Ty
  primary : EHomeDecl
  uniq : Option String := none
  order : Option (List EStep) := none
  homes : List EHomeDecl := []
  distinct : Bool := false
  except : List String := []
  pos : Pos := {}
  /-- The canonical right operand, as stored in the note. -/
  rhs : Term := .list {} []

def eErr {α : Type} (p : Pos) (code msg : String) : Except Err α := .error ⟨p, s!"{code}: {msg}"⟩

def str2 {α : Type} (p : Pos) (r : Except String α) : Except Err α :=
  match r with
  | .ok a => .ok a
  | .error m => .error ⟨p, m⟩

/-- The names a derived family uses for its members: a home name may not be one of them. -/
def memberNames : List String :=
  ["lookup", "exists", "get", "check", "ids", "all", "count", "has", "lookup_in", "get_in", "ids_in", "all_in",
   "count_in", "find", "known", "owner", "path", "ordered", "index"]

def wordOf (id : String) : String := (id.splitOn ".").getLast?.getD id

def readSteps (t : Term) : Except Err (List EStep) :=
  match t with
  | .list _ xs => xs.mapM fun x => match x with
    | .atom p f => .ok (.field p f)
    | .app p "at" [v] => .ok (.at p v)
    | .app p "as" [.atom _ c] => .ok (.as p c)
    | _ => eErr x.pos "lang.entity_home" "expected a field name, at(Value) or as('Ctor') as a path step"
  | _ => eErr t.pos "lang.entity_home" "expected a list of path steps"

def readKey (t : Term) : Except Err EKey :=
  match t with
  | .atom _ "index" => .ok .index
  | .app _ "field" [.atom _ f] => .ok (.field f)
  | _ => do
    let ty : Ty ← ofTerm t
    return .ty ty

def readHomeSpec (t : Term) : Except Err EHomeSpec :=
  match t with
  | .app _ "in" [par, path] => do return .inP par (← readSteps path)
  | .app _ "via" [.atom _ d, .app _ "key" [k]] => do
    let ty : Ty ← ofTerm k
    return .viaR d ty none
  | .app _ "via" [.atom _ d, .app _ "key" [k], .app _ "keys" [.atom _ d2]] => do
    let ty : Ty ← ofTerm k
    return .viaR d ty (some d2)
  | _ => eErr t.pos "lang.entity_home" "expected in(Parent, [Path]) or via(Def, key(Ty))"

/-- Read the canonical right operand of an `entity` clause. -/
def readEntity (id : String) (params : Nat) (p : Pos) (rhs : Term) : Except Err EntityDecl := do
  let .list _ items := rhs | eErr rhs.pos "lang.entity_home" "expected a list of options after `::`"
  let mut ofTy : Option Ty := none
  let mut prim : Option EHomeSpec := none
  let mut key : EKey := .none
  let mut code : Option String := none
  let mut uniq : Option String := none
  let mut order : Option (List EStep) := none
  let mut homes : Array EHomeDecl := #[]
  let mut distinct := false
  let mut exc : List String := []
  for it in items do
    match it with
    | .app _ "of" [t] =>
      let ty : Ty ← ofTerm t
      ofTy := some ty
    | .app q "in" [_, _] | .app q "via" _ =>
      if prim.isSome then eErr q "lang.entity_home" "an entity has one primary home; further homes are written home(Name, in(..))"
      prim := some (← readHomeSpec it)
    | .app _ "key" [k] => key := ← readKey k
    | .app _ "code" [.str _ c] => code := some c
    | .app _ "unique" [.atom _ a] => uniq := some a
    | .app _ "order" [path] => order := some (← readSteps path)
    | .app _ "home" (.atom _ n :: h :: rest) =>
      let spec ← readHomeSpec h
      let mut c : Option String := none
      let mut k : EKey := .none
      for o in rest do
        match o with
        | .app _ "code" [.str _ s] => c := some s
        | .app _ "key" [kt] => k := ← readKey kt
        | _ => eErr o.pos "lang.entity_home" "a further home takes code(..) and key(..) only"
      homes := homes.push { name := n, spec, code := c, key := k }
    | .atom _ "distinct" => distinct := true
    | .app _ "except" [.list _ xs] =>
      for x in xs do
        match x with
        | .atom _ s => exc := exc ++ [s]
        | _ => eErr x.pos "lang.entity_home" "except takes member names"
    | _ => eErr it.pos "lang.entity_home" s!"{it.describe} is not an entity option (of, in, via, key, code, unique, order, home, distinct, except)"
  let some pr := prim | eErr p "lang.entity_home" "an entity needs a home: in(Parent, [Path]) or via(Def, key(Ty))"
  let some ot := ofTy | eErr p "lang.entity_home" "an entity needs of(Type)"
  return { id, params, ofTy := ot, primary := { name := "", spec := pr, code, key }, uniq, order, homes := homes.toList,
           distinct, except := exc, pos := p, rhs }

/-! ## Resolution -/

structure Anc where
  id : String
  args : List Ty
  nkeys : Nat
  code : String

inductive EKind where
  | map
  | arrIdx
  | arrField (f : String)
  | set
  | single (opt : Bool)
  | via (def_ : String) (keys : Option String)

structure StepR where
  part : Bool
  apply : B → B

structure HomeR where
  name : String
  ancs : List Anc
  parentTy : Ty
  parentKeys : List Ty
  steps : List StepR
  kind : EKind
  keyTy : Option Ty
  code : String
  cmpK : B
  eqK : B
  elemKey : B → B
  reads : List String

structure EInfo where
  d : EntityDecl
  rootTy : Ty
  ty : Ty
  keys : List Ty
  prim : HomeR
  others : List HomeR
  orderSteps : List StepR
  reads : List String

mutual
def tyAdts : Ty → List String
  | .adt n args => n :: tysAdts args
  | .array t => tyAdts t
  | .arrow a _ b => tyAdts a ++ tyAdts b
  | _ => []
def tysAdts : List Ty → List String
  | [] => []
  | t :: ts => tyAdts t ++ tysAdts ts
end

def tyHead : Ty → Option (String × List Ty)
  | .adt n a => some (n, a)
  | _ => none

def EStep.pos : EStep → Pos
  | .field p _ | .at p _ | .as p _ => p

/-- Compile a path of steps from the type `cur`: the steps, the type reached, the types read. -/
def stepsR (env : Env) : Nat → Ty → List EStep → Except Err (List StepR × Ty × List String)
  | 0, _, _ => eErr {} "lang.entity_home" "a path is nested too deeply"
  | _ + 1, cur, [] => .ok ([], cur, [])
  | f + 1, cur, .field p fld :: rest => do
    let some (t, args) := tyHead cur | eErr p "lang.entity_home" s!"the field {fld} of {cur.fmt}, which is not a record type"
    let some d := env.typeDecl? t | eErr p "lang.unknown_type" s!"{t} is not declared in the file, the store or the standard library"
    let [c] := d.ctors | eErr p "lang.entity_home" s!"{t} has {d.ctors.length} constructors: a path crosses it with as('Ctor'), not with the field {fld}"
    let some names := env.fieldNames? t | eErr p "lang.entity_home" s!"{t} has no field names (no {t}#names note), so the field {fld} cannot be resolved"
    let some i := names.findIdx? (· == fld) | eErr p "lang.entity_home" s!"{t} has no field {fld}"
    let some fty0 := c.fields[i]? | eErr p "lang.entity_home" s!"{t} has no field {fld}"
    let fty := Ty.subst args fty0
    let (rs, e, rd) ← stepsR env f fty rest
    return (⟨false, fun x => caseB x [(c.fields.length, fun fs => fs.getD i unitB)]⟩ :: rs, e, t :: rd)
  | f + 1, cur, .as p c :: rest => do
    let some (t, args) := tyHead cur | eErr p "lang.entity_home" s!"as('{c}') on {cur.fmt}, which is not a variant type"
    let some d := env.typeDecl? t | eErr p "lang.unknown_type" s!"{t} is not declared in the file, the store or the standard library"
    let some ci := d.ctors.findIdx? (·.name == c) | eErr p "lang.entity_home" s!"{t} has no constructor {c}"
    let some cc := d.ctors[ci]? | eErr p "lang.entity_home" s!"{t} has no constructor {c}"
    let nf := cc.fields.length
    let off := ((d.ctors.take ci).map (·.fields.length)).foldl (· + ·) 0
    let (fi, rest') ← match nf, rest with
      | 1, _ => pure (0, rest)
      | 0, _ => eErr p "lang.entity_home" s!"the constructor {c} of {t} has no field"
      | _, .field _ fld :: r => do
        let some names := env.fieldNames? t | eErr p "lang.entity_home" s!"{t} has no field names (no {t}#names note)"
        let some k := ((names.drop off).take nf).findIdx? (· == fld) | eErr p "lang.entity_home" s!"{c} has no field {fld}"
        pure (k, r)
      | _, _ => eErr p "lang.entity_home" s!"as('{c}') on a constructor with several fields must be followed by a field name"
    let some fty0 := cc.fields[fi]? | eErr p "lang.entity_home" s!"{c} has no such field"
    let out := Ty.subst args fty0
    let (rs, e, rd) ← stepsR env f out rest'
    let apply : B → B := fun x => caseB x ((List.range d.ctors.length).map fun j =>
      let nfj := (d.ctors[j]?.map (·.fields.length)).getD 0
      (nfj, fun fs => if j == ci then someB out (fs.getD fi unitB) else noneB out))
    return (⟨true, apply⟩ :: rs, e, t :: rd)
  | f + 1, cur, .at p v :: rest => do
    let (kx, _) ← (elabE { env := env } (v.size + 8) [] v).run {}
    let kb : B := fun _ => kx
    match cur with
    | .adt "std.Map" [k, vt] =>
      let cmp ← str2 p (dictOf .cmp env.typeDecl? (fun _ => none) 64 k)
      let (rs, e, rd) ← stepsR env f vt rest
      return (⟨true, fun x => callT "std.map.get" [k, vt] [cmp, x, kb]⟩ :: rs, e, rd)
    | .array et =>
      let (rs, e, rd) ← stepsR env f et rest
      let ap : B → B := fun x => letB kb fun i =>
        iteB (andB (leB (intB 0) i) (ltB i (arrLenB et x))) (someB et (arrGetB et x i)) (noneB et)
      return (⟨true, ap⟩ :: rs, e, rd)
    | _ => eErr p "lang.entity_home" s!"at(..) on {cur.fmt}: a container is crossed by at(..) only when it is a map or an array"

def validCode (p : Pos) (c : String) : Except Err Unit :=
  if c.isEmpty || c.startsWith "err:" || c.startsWith "hole:" || c.startsWith "refused:" || !c.contains '.'
      || c.startsWith "." || c.endsWith "." then
    eErr p "lang.entity_code" s!"the code {c.quote} must be <area>.<name>, without err:, hole: or refused:"
  else .ok ()

def isContainerKind : EKind → Bool
  | .map | .arrIdx | .arrField _ => true
  | _ => false

/-- Resolve one home of an entity. -/
def resolveHome (env : Env) (isEnt : String → Bool) (getInfo : String → Option EInfo) (d : EntityDecl) (h : EHomeDecl) :
    Except Err (HomeR × Ty) := do
  let p := d.pos
  let word := wordOf d.id
  let code := h.code.getD (if h.name == "" then s!"{word}.not_found" else s!"{word}.{h.name}_not_found")
  validCode p code
  match h.spec with
  | .viaR r kt keysDef =>
    let some rty := env.defTy? r | eErr p "lang.entity_home" s!"the resolver {r} is not declared in the file or the store"
    match rty with
    | .arrow rt _ (.arrow k _ (.adt "std.Option" [e])) =>
      if k != kt then eErr p "lang.entity_key" s!"the resolver {r} takes the key {k.fmt}, but key({kt.fmt}) is declared"
      else if e != d.ofTy then eErr p "lang.entity_home" s!"the resolver {r} returns option({e.fmt}), not of({d.ofTy.fmt})"
      else
        match keysDef with
        | some kd =>
          match env.defTy? kd with
          | some (.arrow rt2 _ (.array k2)) =>
            if rt2 != rt || k2 != kt then eErr p "lang.entity_key" s!"keys({kd}) must be {rt.fmt} -> array({kt.fmt})" else pure ()
          | _ => eErr p "lang.entity_home" s!"the key lister {kd} is not declared as R -> array(K)"
        | none => pure ()
        return (⟨h.name, [], rt, [], [], .via r keysDef, some kt, code, unitB, unitB, id, tyAdts rt ++ tyAdts kt⟩, rt)
    | _ => eErr p "lang.entity_home" s!"the resolver {r} must have the type R -> K -> option(E)"
  | .inP par path =>
    -- the parent: an entity, or a root type
    let (ancs, parentTy, pkeys, rootTy, prd) ← do
      let entHead : Option (String × List Term) := match par with
        | .atom _ n => if isEnt n then some (n, []) else none
        | .app _ n xs => if isEnt n then some (n, xs) else none
        | _ => none
      match entHead with
      | some (pid, argTs) =>
        let some pi := getInfo pid | eErr par.pos "lang.entity_cycle" s!"the parent entity {pid} is not resolved (the parent chain reaches {d.id} itself)"
        let args : List Ty ← argTs.mapM ofTerm
        if args.length != pi.d.params then
          eErr par.pos "lang.entity_home" s!"{pid} takes {pi.d.params} type argument(s), {args.length} given"
        else if (match pi.prim.kind with | .set => true | _ => false) then
          eErr par.pos "lang.entity_home" s!"{pid} is a set of keys and holds no value: it cannot be a parent"
        else
          let a : Anc := ⟨pid, args, pi.keys.length, pi.prim.code⟩
          pure (pi.prim.ancs ++ [a], Ty.subst args pi.ty, Ty.substList args pi.keys, Ty.subst args pi.rootTy, pi.reads)
      | none =>
        let ty : Ty ← ofTerm par
        pure ([], ty, [], ty, tyAdts ty)
    let (steps, endTy, srd) ← stepsR env (path.length * 2 + 4) parentTy path
    let asSingle : Except Err (EKind × Option Ty × B × B × (B → B)) :=
      match h.key with
      | .none =>
        if endTy == d.ofTy then pure (.single false, none, unitB, unitB, id)
        else match endTy with
          | .adt "std.Option" [o] =>
            if o == d.ofTy then pure (.single true, none, unitB, unitB, id)
            else eErr p "lang.entity_home" s!"the path ends on {endTy.fmt}, which does not match of({d.ofTy.fmt})"
          | _ => eErr p "lang.entity_home" s!"the path ends on {endTy.fmt}, which does not match of({d.ofTy.fmt})"
      | _ => eErr p "lang.entity_key" s!"the path ends on {endTy.fmt}, which is not a container of of({d.ofTy.fmt}): a singleton has no key"
    let cls ← match endTy with
      | .adt "std.Map" [k, v] =>
        if v == d.ofTy then do
          match h.key with
          | .none => pure ()
          | .ty t => if t == k then pure () else eErr p "lang.entity_key" s!"key({t.fmt}) disagrees with the map key {k.fmt}"
          | _ => eErr p "lang.entity_key" "a map is keyed by its own key type: key(Ty) or none"
          let cmp ← str2 p (dictOf .cmp env.typeDecl? (fun _ => none) 64 k)
          let eq : B := match dictOf .eq env.typeDecl? (fun _ => none) 64 k with | .ok b => b | .error _ => unitB
          pure (EKind.map, some k, cmp, eq, id)
        else asSingle
      | .array e =>
        if e == d.ofTy then do
          match h.key with
          | .index =>
            let eq : B := match dictOf .eq env.typeDecl? (fun _ => none) 64 .int with | .ok b => b | .error _ => unitB
            pure (EKind.arrIdx, some Ty.int, unitB, eq, id)
          | .field f =>
            let (sr, fty, _) ← stepsR env 4 e [.field p f]
            let some s0 := sr.head? | eErr p "lang.entity_key" s!"the element has no field {f}"
            let eq ← str2 p (dictOf .eq env.typeDecl? (fun _ => none) 64 fty)
            pure (EKind.arrField f, some fty, unitB, eq, s0.apply)
          | .ty _ => eErr p "lang.entity_key" "an array home is keyed by key(index) or key(field(f))"
          | .none => eErr p "lang.entity_key" "an array home needs key(index) or key(field(f))"
        else asSingle
      | .adt "std.Set" [k] =>
        if k == d.ofTy || h.name != "" then do
          match h.key with
          | .none => pure ()
          | .ty t => if t == k then pure () else eErr p "lang.entity_key" s!"key({t.fmt}) disagrees with the set key {k.fmt}"
          | _ => eErr p "lang.entity_key" "a set is keyed by its element type"
          let cmp ← str2 p (dictOf .cmp env.typeDecl? (fun _ => none) 64 k)
          let eq : B := match dictOf .eq env.typeDecl? (fun _ => none) 64 k with | .ok b => b | .error _ => unitB
          pure (EKind.set, some k, cmp, eq, id)
        else if endTy == d.ofTy then asSingle
        else eErr p "lang.entity_key" s!"a set home holds keys only: of({d.ofTy.fmt}) must be the key {k.fmt}"
      | _ => asSingle
    let (kind, keyTy, cmpK, eqK, elemKey) := cls
    return (⟨h.name, ancs, parentTy, pkeys, steps, kind, keyTy, code, cmpK, eqK, elemKey,
      prd ++ srd ++ tyAdts d.ofTy ++ tyAdts endTy ++ (keyTy.map tyAdts).getD []⟩, rootTy)

def dedup (xs : List String) : List String := ((xs.toArray.qsort (· < ·)).toList).eraseDups

/-- Resolve an entity: its homes, key path and order path. -/
def resolveEntity (env : Env) (isEnt : String → Bool) (getInfo : String → Option EInfo) (d : EntityDecl) : Except Err EInfo := do
  let p := d.pos
  if (wordOf d.id).isEmpty then eErr p "lang.entity_home" "an entity needs a word"
  let (prim, rootTy) ← resolveHome env isEnt getInfo d d.primary
  let mut others : Array HomeR := #[]
  let mut seen : List String := []
  for h in d.homes do
    if memberNames.contains h.name || h.name.isEmpty then
      eErr p "lang.entity_home" s!"the home name {h.name} is a member name or empty"
    if seen.contains h.name then eErr p "lang.entity_home" s!"the home name {h.name} is used twice"
    seen := h.name :: seen
    let (hr, rt) ← resolveHome env isEnt getInfo d h
    if rt != rootTy then eErr p "lang.entity_home" s!"the home {h.name} is rooted at {rt.fmt}, the primary home at {rootTy.fmt}"
    match hr.keyTy, prim.keyTy with
    | some a, some b => if a != b then eErr p "lang.entity_key" s!"the home {h.name} has the own key {a.fmt}, the primary home {b.fmt}" else pure ()
    | none, none => pure ()
    | _, _ => eErr p "lang.entity_key" s!"the home {h.name} and the primary home disagree on having an own key"
    others := others.push hr
  let keys := prim.parentKeys ++ prim.keyTy.toList
  if keys.length > Noema.Stdlib.maxTuple then
    eErr p "lang.entity_cycle" s!"the key path has {keys.length} keys, more than {Noema.Stdlib.maxTuple}"
  -- the order path
  let orderSteps ← match d.order with
    | none => pure []
    | some path =>
      match prim.kind, prim.keyTy with
      | .single _, _ | .via .., _ | _, none => eErr p "lang.entity_unique" "order(..) needs an entity with an own key in a stored container"
      | _, some k =>
        let (st, et, _) ← stepsR env (path.length * 2 + 4) prim.parentTy path
        if et == .array k then pure st
        else eErr p "lang.entity_unique" s!"order(..) must reach array({k.fmt}), it reaches {et.fmt}"
  if d.distinct then
    match prim.kind with
    | .arrField _ => pure ()
    | _ => eErr p "lang.entity_key" "distinct is for an array home keyed by field(f)"
  let reads := (prim.reads ++ (others.toList.flatMap (·.reads)) ++ tyAdts rootTy).filter fun t =>
    !t.startsWith "std." && (env.typeDecl? t).isSome
  return { d, rootTy, ty := d.ofTy, keys, prim, others := others.toList, orderSteps, reads := dedup reads }

/-! ## Generation -/

def targsOf (d : EntityDecl) : List Ty := (List.range d.params).map tv

def walkSteps : List StepR → B → B → (B → B) → B
  | [], x, _, k => k x
  | s :: rest, x, ab, k =>
    if s.part then caseB (s.apply x) [(0, fun _ => ab), (1, fun fs => walkSteps rest (fs.headD unitB) ab k)]
    else letB (s.apply x) fun y => walkSteps rest y ab k

def keyT (h : HomeR) : Ty := h.keyTy.getD .unit

def lookupInB (h : HomeR) (E : Ty) (p k : B) : B :=
  let K := keyT h
  match h.kind with
  | .map => walkSteps h.steps p (noneB E) fun c => callT "std.map.get" [K, E] [h.cmpK, c, k]
  | .arrIdx => walkSteps h.steps p (noneB E) fun c =>
      iteB (andB (leB (intB 0) k) (ltB k (arrLenB E c))) (someB E (arrGetB E c k)) (noneB E)
  | .arrField _ => walkSteps h.steps p (noneB E) fun c =>
      arrFoldB E (optT E) c (noneB E) (lam2 (optT E) E (optT E) fun acc x =>
        caseB acc [(0, fun _ => iteB (appsB h.eqK [h.elemKey x, k]) (someB E x) (noneB E)), (1, fun _ => acc)])
  | .single opt => walkSteps h.steps p (noneB E) fun c => if opt then c else someB E c
  | .set | .via .. => noneB E

def hasInB (h : HomeR) (E : Ty) (p k : B) : B :=
  match h.kind with
  | .set => walkSteps h.steps p falseB fun c => callT "std.set.has" [keyT h] [h.cmpK, c, k]
  | _ => caseB (lookupInB h E p k) [(0, fun _ => falseB), (1, fun _ => trueB)]

def idsInB (h : HomeR) (E : Ty) (p : B) : B :=
  let K := keyT h
  match h.kind with
  | .map => walkSteps h.steps p (arrEmptyB K) fun c => callT "std.map.keys" [K, E] [c]
  | .arrIdx => walkSteps h.steps p (arrEmptyB K) fun c => callT "std.array.range" [] [intB 0, arrLenB E c]
  | .arrField _ => walkSteps h.steps p (arrEmptyB K) fun c => arrMapB E K c (fnB E K h.elemKey)
  | .set => walkSteps h.steps p (arrEmptyB K) fun c => callT "std.set.elements" [K] [c]
  | _ => arrEmptyB K

def allInB (h : HomeR) (E : Ty) (p : B) : B :=
  let K := keyT h
  match h.kind with
  | .map => walkSteps h.steps p (arrEmptyB E) fun c => callT "std.map.values" [K, E] [c]
  | .arrIdx | .arrField _ => walkSteps h.steps p (arrEmptyB E) fun c => c
  | _ => arrEmptyB E

/-- The local members of the primary `in` home (4.2). -/
def localFor (info : EInfo) (h : HomeR) (pfx : String) : List (String × DefDecl) :=
  let d := info.d
  let E := info.ty
  let P := h.parentTy
  let K := keyT h
  let n := d.params
  match h.kind with
  | .via .. => []
  | .single _ =>
    [(pfx ++ ".lookup_in", gdef n [P] (optT E) (a1 fun p => lookupInB h E p unitB)),
     (pfx ++ ".get_in", gdef n [P] E (a1 fun p => caseB (lookupInB h E p unitB) [(0, fun _ => failB E h.code), (1, fun fs => fs.headD unitB)]))]
  | .set =>
    [(pfx ++ ".has", gdef n [P, K] .bool (a2 fun p k => hasInB h E p k)),
     (pfx ++ ".ids_in", gdef n [P] (.array K) (a1 fun p => idsInB h E p)),
     (pfx ++ ".count_in", gdef n [P] .int (a1 fun p => arrLenB K (idsInB h E p)))]
  | _ =>
    [(pfx ++ ".has", gdef n [P, K] .bool (a2 fun p k => hasInB h E p k)),
     (pfx ++ ".lookup_in", gdef n [P, K] (optT E) (a2 fun p k => lookupInB h E p k)),
     (pfx ++ ".get_in", gdef n [P, K] E (a2 fun p k =>
        caseB (lookupInB h E p k) [(0, fun _ => failB E h.code), (1, fun fs => fs.headD unitB)])),
     (pfx ++ ".ids_in", gdef n [P] (.array K) (a1 fun p => idsInB h E p)),
     (pfx ++ ".all_in", gdef n [P] (.array E) (a1 fun p => allInB h E p)),
     (pfx ++ ".count_in", gdef n [P] .int (a1 fun p => arrLenB K (idsInB h E p)))]

/-- The rooted members of a home (4.1); `primary` homes call their own local members, named homes inline them. -/
def rootedFor (info : EInfo) (h : HomeR) (pfx : String) (primary : Bool) : List (String × DefDecl) :=
  let d := info.d
  let nT := targsOf d
  let R := info.rootTy
  let E := info.ty
  let K := keyT h
  let n := d.params
  let ownK : List Ty := match h.kind with | .single _ => [] | _ => h.keyTy.toList
  let allK := h.parentKeys ++ ownK
  let localLookup (pv : B) (ks : List B) : B :=
    if primary then callT (pfx ++ ".lookup_in") nT (pv :: ks) else lookupInB h E pv (ks.headD unitB)
  let localHas (pv : B) (ks : List B) : B :=
    if primary then callT (pfx ++ ".has") nT (pv :: ks) else hasInB h E pv (ks.headD unitB)
  let localIds (pv : B) : B := if primary then callT (pfx ++ ".ids_in") nT [pv] else idsInB h E pv
  let localAll (pv : B) : B := if primary then callT (pfx ++ ".all_in") nT [pv] else allInB h E pv
  let lookupBody (xs : List B) : B :=
    let R0 := xs.headD unitB
    let ks := xs.drop 1
    match h.kind with
    | .via r _ => appsB (refT r []) [R0, ks.getD 0 unitB]
    | _ =>
      match h.ancs.getLast? with
      | none => localLookup R0 ks
      | some a =>
        caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys))
          [(0, fun _ => noneB E), (1, fun fs => localLookup (fs.headD unitB) (ks.drop a.nkeys))]
  let chainB (xs : List B) (leaf : String → B) : B :=
    let R0 := xs.headD unitB
    let ks := xs.drop 1
    let rec goChain : List Anc → B
      | [] => leaf h.code
      | a :: rest => caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys)) [(0, fun _ => leaf a.code), (1, fun _ => goChain rest)]
    goChain h.ancs
  let withParent (xs : List B) (absent : String → B) (k : B → B) : B :=
    let R0 := xs.headD unitB
    let ks := xs.drop 1
    let rec goPar : List Anc → B
      | [] => k R0
      | [a] => caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys)) [(0, fun _ => absent a.code), (1, fun fs => k (fs.headD unitB))]
      | a :: rest => caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys)) [(0, fun _ => absent a.code), (1, fun _ => goPar rest)]
    goPar h.ancs
  let existsBody (xs : List B) : B :=
    match h.kind with
    | .set =>
      let R0 := xs.headD unitB
      let ks := xs.drop 1
      match h.ancs.getLast? with
      | none => localHas R0 ks
      | some a =>
        caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys))
          [(0, fun _ => falseB), (1, fun fs => localHas (fs.headD unitB) (ks.drop a.nkeys))]
    | _ => caseB (callT (pfx ++ ".lookup") nT xs) [(0, fun _ => falseB), (1, fun _ => trueB)]
  let getBody (xs : List B) : B :=
    caseB (callT (pfx ++ ".lookup") nT xs) [(0, fun _ => chainB xs (failB E ·)), (1, fun fs => fs.headD unitB)]
  let checkBody (xs : List B) : B :=
    match h.kind with
    | .set => iteB (callT (pfx ++ ".exists") nT xs) (noneB .str) (chainB xs fun c => someB .str (strB c))
    | _ => caseB (callT (pfx ++ ".lookup") nT xs)
        [(0, fun _ => chainB xs fun c => someB .str (strB c)), (1, fun _ => noneB .str)]
  let idsBody (xs : List B) : B :=
    match h.kind with
    | .via _ (some kd) => appsB (refT kd []) [xs.headD unitB]
    | _ => withParent xs (fun c => failB (.array K) c) localIds
  let allBody (xs : List B) : B := withParent xs (fun c => failB (.array E) c) localAll
  let countBody (xs : List B) : B := arrLenB K (callT (pfx ++ ".ids") nT xs)
  let sigAll := R :: allK
  let sigPar := R :: h.parentKeys
  let lookupD := (pfx ++ ".lookup", gdef n sigAll (optT E) lookupBody)
  let existsD := (pfx ++ ".exists", gdef n sigAll .bool existsBody)
  let getD := (pfx ++ ".get", gdef n sigAll E getBody)
  let checkD := (pfx ++ ".check", gdef n sigAll (optT .str) checkBody)
  let idsD := (pfx ++ ".ids", gdef n sigPar (.array K) idsBody)
  let allD := (pfx ++ ".all", gdef n sigPar (.array E) allBody)
  let countD := (pfx ++ ".count", gdef n sigPar .int countBody)
  match h.kind with
  | .set => [existsD, checkD, idsD, countD]
  | .single _ => [lookupD, existsD, getD, checkD]
  | .via _ (some _) => [lookupD, existsD, getD, checkD, idsD, countD]
  | .via _ none => [lookupD, existsD, getD, checkD]
  | _ => [lookupD, existsD, getD, checkD, idsD, allD, countD]

/-- The order members (4.4). -/
def orderedFor (info : EInfo) (h : HomeR) (pfx : String) : List (String × DefDecl) :=
  if info.d.order.isNone then [] else
  let d := info.d
  let nT := targsOf d
  let R := info.rootTy
  let K := keyT h
  let eqK := h.eqK
  let orderedBody (xs : List B) : B :=
    let R0 := xs.headD unitB
    let ks := xs.drop 1
    let inner (pv : B) : B := walkSteps info.orderSteps pv (arrEmptyB K) fun a => a
    match h.ancs.getLast? with
    | none => inner R0
    | some _ =>
      let rec goOrd : List Anc → B
        | [] => inner R0
        | [a] => caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys)) [(0, fun _ => failB (.array K) a.code), (1, fun fs => inner (fs.headD unitB))]
        | a :: rest => caseB (callT (a.id ++ ".lookup") a.args (R0 :: ks.take a.nkeys)) [(0, fun _ => failB (.array K) a.code), (1, fun _ => goOrd rest)]
      goOrd h.ancs
  let indexBody (xs : List B) : B :=
    let k := xs.getLast?.getD unitB
    let arr := callT (pfx ++ ".ordered") nT (xs.take (xs.length - 1))
    unpair (arrFoldB K (ixT (optT .int)) arr (pairB (optT .int) .int (noneB .int) (intB 0))
        (lam2 (ixT (optT .int)) K (ixT (optT .int)) fun acc x => unpair acc fun found i =>
          pairB (optT .int) .int
            (caseB found [(0, fun _ => iteB (appsB eqK [x, k]) (someB .int i) (noneB .int)), (1, fun _ => found)])
            (addB i (intB 1))))
      fun r _ => r
  [(pfx ++ ".ordered", gdef d.params (R :: h.parentKeys) (.array K) orderedBody),
   (pfx ++ ".index", gdef d.params (R :: h.parentKeys ++ [K]) (optT .int) indexBody)]

/-! ### Unique-key members (4.3) -/

def enumHome? (x : EInfo) : Option HomeR :=
  if isContainerKind x.prim.kind then some x.prim
  else match x.others.find? (fun h => isContainerKind h.kind) with
    | some h => some h
    | none => match x.prim.kind with
      | .via _ (some _) => some x.prim
      | _ => none

def enumHome (x : EInfo) : HomeR := (enumHome? x).getD x.prim

/-- The key types of the levels enumerated between `A` and the home `hx` (outermost first); `none` when a level cannot be
enumerated or `A` is never reached. -/
def levelTys (infos : String → Option EInfo) (A : String) : Nat → HomeR → Option (List Ty)
  | 0, _ => none
  | f + 1, hx =>
    match hx.ancs.getLast? with
    | none => if A == "root" then some [] else none
    | some a =>
      if a.id == A then some []
      else match infos a.id with
        | none => none
        | some ai =>
          match enumHome? ai with
          | none => none
          | some ha => (levelTys infos A f ha).map fun l => l ++ [ai.keys.getLast?.getD .unit]

def foldKeysB (Kt X : Ty) (keys : B) (f : B → B) : B :=
  arrFoldB Kt (optT X) keys (noneB X) (lam2 (optT X) Kt (optT X) fun acc kx =>
    caseB acc [(0, fun _ => f kx), (1, fun _ => acc)])

/-- Search every value of the levels between `A` and the home `hx`, in order; `leaf` gets the parent value of the entity
and the keys of the levels enumerated. -/
def enumPar (infos : String → Option EInfo) (A : String) (R : B) (Ak : List B) (X : Ty) :
    Nat → HomeR → (B → List B → B) → B
  | 0, _, _ => failB (optT X) "entity: enumeration too deep"
  | f + 1, hx, leaf =>
    match hx.ancs.getLast? with
    | none => leaf R []
    | some a =>
      if a.id == A then
        caseB (callT (a.id ++ ".lookup") a.args (R :: Ak)) [(0, fun _ => noneB X), (1, fun fs => leaf (fs.headD unitB) [])]
      else
        match infos a.id with
        | none => failB (optT X) "entity: unknown ancestor"
        | some ai =>
          let ha := enumHome ai
          enumPar infos A R Ak X f ha fun pv pkeys =>
            match ha.kind with
            | .via r (some kd) =>
              foldKeysB (keyT ha) X (appsB (refT kd []) [R]) fun kx =>
                caseB (appsB (refT r []) [R, kx]) [(0, fun _ => noneB X), (1, fun fs => leaf (fs.headD unitB) (pkeys ++ [kx]))]
            | _ =>
              foldKeysB (keyT ha) X (idsInB ha ai.ty pv) fun kx =>
                caseB (lookupInB ha ai.ty pv kx) [(0, fun _ => noneB X), (1, fun fs => leaf (fs.headD unitB) (pkeys ++ [kx]))]

def packKeys (tys : List Ty) (ks : List B) : B :=
  match ks with
  | [k] => k
  | _ => conT (tupId ks.length) tys 0 ks

def uniqueFor (infos : String → Option EInfo) (info : EInfo) : Except Err (List (String × DefDecl)) := do
  let d := info.d
  let some A := d.uniq | return []
  let p := d.pos
  let pfx := d.id
  let h := info.prim
  let E := info.ty
  let nT := targsOf d
  let R := info.rootTy
  unless isContainerKind h.kind do eErr p "lang.entity_unique" "unique(..) needs an entity with an own key in a stored container"
  let akeys : List Ty ← if A == "root" then pure [] else
    match h.ancs.find? (·.id == A) with
    | some a => pure (Ty.substList a.args (((infos a.id).map (·.keys)).getD []))
    | none => eErr p "lang.entity_unique" s!"unique({A}): {A} is not an ancestor of {d.id}"
  let some lvls := levelTys infos A 12 h
    | eErr p "lang.entity_unique" s!"unique({A}): an ancestor between {A} and {d.id} has no enumerable home (a via home needs a named in(..) home or keys(..))"
  let K := keyT h
  let sig := R :: akeys ++ [K]
  let na := akeys.length
  let search (X : Ty) (leafOf : B → B → List B → B) (xs : List B) : B :=
    let R0 := xs.headD unitB
    let ak := (xs.drop 1).take na
    let kn := xs.getLast?.getD unitB
    enumPar infos A R0 ak X 12 h (fun pv pkeys => leafOf kn pv pkeys)
  let findD := (pfx ++ ".find", gdef d.params sig (optT E) (search E fun kn pv _ => lookupInB h E pv kn))
  let knownD := (pfx ++ ".known", gdef d.params sig .bool fun xs =>
    caseB (callT (pfx ++ ".find") nT xs) [(0, fun _ => falseB), (1, fun _ => trueB)])
  let ownerTy := lvls.getLast?.getD .unit
  let pathTy : Ty := match lvls with | [k] => k | ks => .adt (tupId ks.length) ks
  let ownerD := (pfx ++ ".owner", gdef d.params sig (optT ownerTy) (search ownerTy fun kn pv pkeys =>
    caseB (lookupInB h E pv kn) [(0, fun _ => noneB ownerTy), (1, fun _ => someB ownerTy (pkeys.getLast?.getD unitB))]))
  let pathD := (pfx ++ ".path", gdef d.params sig (optT pathTy) (search pathTy fun kn pv pkeys =>
    caseB (lookupInB h E pv kn) [(0, fun _ => noneB pathTy), (1, fun _ => someB pathTy (packKeys lvls pkeys))]))
  if lvls.isEmpty then return [findD, knownD]
  if lvls.length > Noema.Stdlib.maxTuple then return [findD, knownD, ownerD]
  return [findD, knownD, ownerD, pathD]

/-! ## The note, the claims and the whole family -/

def fingerprintOf (env : Env) (reads : List String) : List String :=
  reads.filterMap fun t => match env.typeDecl? t with
    | some td => some (t ++ "=" ++ ((Noema.Hash.contentIdOf (.type td)).hex.take 16))
    | none => none

def entityNoteText (info : EInfo) (fp : List String) : String :=
  Term.render (.app {} "entity" [.num {} info.d.params, info.d.rhs, .app {} "fingerprint" [.list {} (fp.map (.str {}))]])

def holeClaim (id msg : String) : List (ObjId × SemObject) :=
  [(id, .prop { role := .property, stmt := .holds (.fail .bool ("hole:" ++ msg)) }),
   (id ++ "#holes", .note id (Term.render (.app {} "holes" [.list {} [.str {} msg]])))]

/-- The note and every member of an entity's family. -/
def entityObjects (env : Env) (infos : String → Option EInfo) (info : EInfo) : Except Err (List (ObjId × SemObject)) := do
  let d := info.d
  let id := d.id
  let some (rootId, _) := tyHead info.rootTy
    | eErr d.pos "lang.entity_home" s!"the root {info.rootTy.fmt} must be a declared algebraic type (the declaration note targets it)"
  let pfx := id
  let prim := info.prim
  let primMembers := (match prim.kind with | .via .. => [] | _ => localFor info prim pfx) ++ rootedFor info prim pfx true
  let named := info.others.flatMap fun h => rootedFor info h (pfx ++ "." ++ h.name) false
  let ord := match prim.kind with
    | .via .. | .single _ => []
    | _ => orderedFor info prim pfx
  let uniq ← uniqueFor infos info
  let members := (primMembers ++ named ++ ord ++ uniq).filter fun (m, _) =>
    !(d.except.contains (String.ofList (m.toList.drop (id.length + 1))))
  let claims : List (ObjId × SemObject) :=
    (if d.uniq.isSome then holeClaim (id ++ "#unique")
        s!"own keys are unique under {d.uniq.getD ""}: an invariant of the application's states, evidenced by it" else []) ++
    (if d.distinct then holeClaim (id ++ "#distinct")
        "the keys of the array home are distinct: an invariant of the application's states, evidenced by it" else [])
  let note : ObjId × SemObject := (id ++ "#entity", .note rootId (entityNoteText info (fingerprintOf env info.reads)))
  return note :: (members.map fun (m, dd) => (m, SemObject.defn dd)) ++ claims

/-! ## From a file -/

/-- The entity ids a store holds notes for. -/
def storeIsEnt (env : Env) (id : String) : Bool :=
  match env.store.bind (·.get? (id ++ "#entity")) with
  | some (.note ..) => true
  | _ => false

def parseNote (text : String) : Option (Nat × Term × List String) :=
  match parseClauses (text ++ ".") with
  | .ok #[.app _ "entity" [.num _ n, rhs, .app _ "fingerprint" [.list _ fps]]] =>
    some (n.toNat, rhs, fps.filterMap fun x => match x with | .str _ s => some s | _ => none)
  | _ => none

/-- The declaration stored in a note. -/
def noteDecl (env : Env) (id : String) : Option (EntityDecl × List String) :=
  match env.store.bind (·.get? (id ++ "#entity")) with
  | some (.note _ text) =>
    match parseNote text with
    | some (n, rhs, fps) => (readEntity id n {} rhs).toOption.map fun d => (d, fps)
    | none => none
  | _ => none

/-- The resolved information of a stored entity (its parents are read from the store too). -/
def storeInfo (env : Env) : Nat → String → Option EInfo
  | 0, _ => none
  | f + 1, id =>
    match noteDecl env id with
    | some (d, _) => (resolveEntity env (storeIsEnt env) (storeInfo env f) d).toOption
    | none => none

/-- The parent entity ids a declaration names. -/
def parentIds (isEnt : String → Bool) (d : EntityDecl) : List String :=
  (d.primary :: d.homes).filterMap fun h => match h.spec with
    | .inP (.atom _ n) _ => if isEnt n then some n else none
    | .inP (.app _ n _) _ => if isEnt n then some n else none
    | _ => none

/-- Resolve the entities of a file together (a parent may be declared after its child) and generate every family. -/
def deriveFile (env : Env) (decls : List EntityDecl) : Except Err (List (ObjId × SemObject)) := do
  let fileIds := decls.map (·.id)
  let isEnt (id : String) : Bool := fileIds.contains id || storeIsEnt env id
  let mut dups : List String := []
  for d in decls do
    if dups.contains d.id then eErr d.pos "lang.duplicate" s!"the entity {d.id} is declared twice"
    dups := d.id :: dups
  let mut done : Array EInfo := #[]
  let mut pending := decls
  for _ in [0:decls.length + 1] do
    if pending.isEmpty then break
    let ready := pending.filter fun d => (parentIds isEnt d).all fun pid => !(pending.any (·.id == pid))
    if ready.isEmpty then
      let (pp, pid) := (pending.head?.map fun d => (d.pos, d.id)).getD ({}, "")
      eErr pp "lang.entity_cycle" s!"the parent chain of {pid} reaches {pid} itself"
    let ds := ready
    for d in ds do
      let getInfo (id : String) : Option EInfo := match done.find? (·.d.id == id) with
        | some i => some i
        | none => storeInfo env 8 id
      let info ← resolveEntity env isEnt getInfo d
      done := done.push info
    pending := pending.filter fun d => !(ds.any (·.id == d.id))
  let infos (id : String) : Option EInfo := match done.find? (·.d.id == id) with
    | some i => some i
    | none => storeInfo env 8 id
  let mut out : Array (ObjId × SemObject) := #[]
  for i in done.toList do
    out := out ++ (← entityObjects env infos i).toArray
  return out.toList

/-- Re-derive the family of a stored declaration against the types of `s`. -/
def rederiveNote (s : Snapshot) (id : String) : Except Err (List (ObjId × SemObject)) := do
  let env : Env := { store := some s, checkSpec := false }
  let some (d, _) := noteDecl env id | eErr {} "lang.entity_stale" s!"{id}#entity is not a readable entity declaration"
  let infos := storeInfo env 8
  let info ← resolveEntity env (storeIsEnt env) infos d
  entityObjects env infos info

def entityNoteIds (s : Snapshot) : List String :=
  s.entries.filterMap fun (i, o) => match o with
    | .note .. => if i.endsWith "#entity" then some (String.ofList (i.toList.take (i.length - 7))) else none
    | _ => none

/-- The members of a store that are not the re-derivation of their declaration: `(id, why)`. -/
def staleEntities (s : Snapshot) : List (String × String) := Id.run do
  let ids := entityNoteIds s
  if ids.isEmpty then return []
  let env : Env := { store := some s, checkSpec := false }
  let mut out : Array (String × String) := #[]
  for id in ids do
    let changed : List String :=
      match noteDecl env id with
      | some (_, fps) => fps.filterMap fun f =>
          match f.splitOn "=" with
          | [t, h] => if (fingerprintOf env [t]) == [t ++ "=" ++ h] then none else some t
          | _ => none
      | none => []
    let cause := if changed.isEmpty then "its stored body differs from the derivation" else s!"the type {", ".intercalate changed} changed"
    match rederiveNote s id with
    | .error e =>
      for (i, o) in s.entries do
        match o with
        | .defn _ => if i.startsWith (id ++ ".") then out := out.push (i, s!"lang.entity_stale: {i} belongs to {id}#entity, which no longer derives ({e.msg})") else pure ()
        | _ => pure ()
    | .ok objs =>
      for (i, o) in objs do
        if s.get? i != some o then
          out := out.push (i, s!"lang.entity_stale: {i} is not the derivation of {id}#entity ({cause})")
  return out.toList

/-- The families to re-derive in a transaction that changes types: the objects to put, the ids that change and the types
that caused it.  Entities whose note the transaction itself writes are left alone (they are derived by reading them). -/
def rederiveAffected (merged : Snapshot) (written : List ObjId) : List (ObjId × SemObject) × List String × List String := Id.run do
  let env : Env := { store := some merged, checkSpec := false }
  let mut objs : Array (ObjId × SemObject) := #[]
  let mut ids : Array String := #[]
  let mut causes : Array String := #[]
  for id in entityNoteIds merged do
    if written.contains (id ++ "#entity") then continue
    let some (_, fps) := noteDecl env id | continue
    let changed := fps.filterMap fun f =>
      match f.splitOn "=" with
      | [t, h] => if (fingerprintOf env [t]) == [t ++ "=" ++ h] then none else some t
      | _ => none
    if changed.isEmpty then continue
    match rederiveNote merged id with
    | .ok news =>
      for (i, o) in news do
        if merged.get? i != some o then
          objs := objs.push (i, o)
          ids := ids.push i
      causes := causes ++ changed.toArray
    | .error _ => pure ()
  return (objs.toList, ids.toList, causes.toList.eraseDups)

end Noema.Lang
