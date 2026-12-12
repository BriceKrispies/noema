import Noema.Lang.Surface
import Noema.Lang.Store
import Noema.Lib.Stdlib
/-!
# The Noema language, Tier 1: elaboration to objects (WG-6694)

The reader (`Noema.Lang.Surface`) gives terms; this module turns the clauses of a file into the layer-3 objects
they denote.  Only binder structure is needed (no type inference): everything the kernel needs is written in the
canonical Tier 0 forms, and the sugar is exactly this:

* **Binder names.**  A variable is a name; the elaborator turns it into a de Bruijn index and records the names
  in the sidecar note `<id>#names` (the text is the names in binder pre-order, a binder never referenced is `_`,
  then `|` and the number of fields of every `case` alternative).  The note exists iff a name differs from the
  default (`X<slot>`) or the body has a `case` alternative.  The definition never contains a name, so renaming a
  binder changes the note only.
* **Equation clauses with pattern heads.**  `f(P1, .., Pn) := Body.` after `def f :: Ty.`; the arguments' types
  are read from `Ty`.  A pattern is a variable, `_` or a constructor `C(Q..)` (constructor names are resolved in
  the argument's type).  Clauses compile to nested `fn` and `case` (leftmost constructor column first, one
  alternative per constructor, in constructor order).
* **Conditional chains** `( C1 -> T1 ; C2 -> T2 ; E )` are right-nested `ite`; **lets** `X is V, Body` are `letE`.
* **Declarators** `type`, `def`, `contract`, `property`, `note`, `module`.
* **Holes and refusals**: `hole(Ty, "reason")` is `fail Ty "hole:reason"` plus the marker note `<id>#holes`;
  `refused(Ty, "code")` is `fail Ty "refused:code"`; a refusal of a spec unit is a coded note.
* **Spec vocabulary**: see `Noema.Lang.Gate`.
* **Standard library types** (WG-6706): in a canonical term `map(K, V)`, `set(K)`, `option(A)`, `tuple(A1, .., An)`
  (`n` in `2 ..= 8`) and `ordering` are the types `adt(std.Map, [K, V])`, `adt(std.Set, [K])`, `adt(std.Option, [A])`,
  `adt(std.TupleN, [..])` and `adt(std.Ordering, [])` of `Noema.Stdlib`, whose declarations are always visible.
* **Dictionaries** (WG-6706): the expressions `eq(Ty)` and `cmp(Ty)` are the structural equality
  (`Ty -> Ty -> bool`) and order (`Ty -> Ty -> std.Ordering`) of a closed type, built by `Noema.Stdlib.dictOf` from
  `std.eq.<base>`, `std.eq.array` and the derived `T#eq` (a `derive T :: [eq, cmp].` clause).

Every sugar has an inverse in `Noema.Lang.Print` and the fallback `object(Id, Term)` (Tier 0), which this reader
accepts too.  Reading is all or nothing: the first problem is returned with its position.
-/
namespace Noema.Lang
open Noema

/-! ## Ids and spec ids -/

/-- The slug of a spec id: lower case, `_` to `-`, `:` to `.` (the rule of the WG-6671 spec store). -/
def slugOf (s : String) : String :=
  String.map (fun c => if c == '_' then '-' else if c == ':' then '.' else c.toLower) s

def isImplTok (tok : String) : Bool := specKinds.any fun k => tok.startsWith (k ++ ":")

/-- `kind:name` is the object `eid.kind.name` (the implementation of a spec id). -/
def implId (tok : String) : String :=
  let cs := tok.toList
  let kind := String.ofList (cs.takeWhile (· != ':'))
  s!"eid.{kind}.{String.ofList (cs.drop (kind.length + 1))}"

/-- The spec record of a spec id (a note of the WG-6671 store). -/
def specNoteId (tok : String) : String := "eid.spec." ++ slugOf tok

/-- The claim (a `prop` object) written for an AC or INV id. -/
def claimId (tok : String) : String := "eid.claim." ++ slugOf tok

def claimOfSpecNote (id : String) : String := "eid.claim." ++ String.ofList (id.toList.drop "eid.spec.".length)

/-- What a file is read against. -/
structure Env where
  /-- The module prefix `$x` stands for (without the trailing dot); empty: `$` is refused. -/
  home : String := ""
  /-- The store the text is checked against: spec ids and note targets must exist in it.  `none`: unchecked. -/
  store : Option Snapshot := none
  /-- The types declared in the file read so far. -/
  fileTypes : List (String × TypeDecl) := []
  /-- Every id declared by the file (set before the notes are read). -/
  fileIds : List String := []
  /-- The field names of the types declared in the file (`_` for an unnamed field), in constructor order (WG-6797). -/
  fileNames : List (String × List String) := []
  /-- The types of the definitions whose signature the file declares (WG-6797). -/
  fileDefTys : List (String × Ty) := []
  /-- The names that denote a spec id are checked against the store when `true`. -/
  checkSpec : Bool := true

def Env.typeDecl? (e : Env) (n : String) : Option TypeDecl :=
  match e.fileTypes.lookup n with
  | some d => some d
  | none => match e.store.bind (·.get? n) with
    | some (.type d) => some d
    | _ =>  -- every type of the standard library, not only the core ones (`std.ui.*` reaches a store by the std closure)
      match Noema.Stdlib.snapshot.get? n with
      | some (.type d) => some d
      | _ => none

/-- The field names of a type, constructor by constructor (`_` for an unnamed field), from the file or the store's
`T#names` note (WG-6797). -/
def Env.fieldNames? (e : Env) (id : String) : Option (List String) :=
  match e.fileNames.lookup id with
  | some ns => some ns
  | none =>
    if (e.fileTypes.lookup id).isSome then none
    else match e.store.bind (·.get? (id ++ "#names")) with
      | some (.note _ t) => some ((t.splitOn " ").filter (· != ""))
      | _ => none

/-- The type of a definition declared in the file or the store. -/
def Env.defTy? (e : Env) (id : String) : Option Ty :=
  match e.fileDefTys.lookup id with
  | some t => some t
  | none => match e.store.bind (·.get? id) with
    | some (.defn d) => some d.ty
    | _ => none

def Env.specExists (e : Env) (id : String) : Bool :=
  !e.checkSpec || (match e.store with | none => true | some s => (s.get? id).isSome)

def Env.declared (e : Env) (id : String) : Bool :=
  e.fileIds.contains id || (match e.store with | none => true | some s => (s.get? id).isSome)

/-- The object id a term in an identifier position denotes.  `claim` selects the claim object for an AC or INV id
(otherwise the spec record itself). -/
def Env.idOf (e : Env) (claim : Bool) (t : Term) : Except Err String :=
  match t with
  | .atom _ s => .ok s
  | .app p "$rel" [.str _ s] =>
    if e.home.isEmpty then .error ⟨p, "'$' needs a `module` directive (the module prefix) before it"⟩ else .ok (e.home ++ "." ++ s)
  | .app p "$s" [.str _ tok] =>
    let spec := specNoteId tok
    if !e.specExists spec then .error ⟨p, s!"lang.dangling_id: {tok} is not in the spec store ({spec} does not exist)"⟩
    else .ok (if isImplTok tok then implId tok else if claim then claimId tok else spec)
  | _ => t.fail s!"expected an identifier, found {t.describe}"

/-- The standard library type a sugared type term stands for (`map(K, V)` is `adt(std.Map, [K, V])`, ...). -/
def stdTySugar? : Term → Option Term
  | .app p "map" [k, v] => some (.app p "adt" [.atom p "std.Map", .list p [k, v]])
  | .app p "set" [k] => some (.app p "adt" [.atom p "std.Set", .list p [k]])
  | .app p "option" [a] => some (.app p "adt" [.atom p "std.Option", .list p [a]])
  | .app p "tuple" xs =>
    if 2 ≤ xs.length && xs.length ≤ Noema.Stdlib.maxTuple then
      some (.app p "adt" [.atom p (Noema.Stdlib.tupId xs.length), .list p xs])
    else none
  | .app p "ordering" [] => some (.app p "adt" [.atom p "std.Ordering", .list p []])
  | .atom p "ordering" => some (.app p "adt" [.atom p "std.Ordering", .list p []])
  | _ => none

/-- Replace the sugar of a canonical position: spec ids and `$` atoms become atoms, type variables `tvar(i)`. -/
def toCanon (e : Env) (tv : List String) : Nat → Term → Except Err Term
  | 0, t => t.fail "terms nested too deeply"
  | f + 1, t =>
    match stdTySugar? t with
    | some t' => toCanon e tv f t'
    | none =>
    match t with
    | .atom .. | .num .. | .str .. => .ok t
    | .list p xs => do return .list p (← xs.mapM (toCanon e tv f))
    | .app p "$v" [.str _ x] =>
      match tv.findIdx? (· == x) with
      | some i => .ok (.app p "tvar" [.num p i])
      | none => .error ⟨p, s!"unbound variable {x} in a canonical term (type variables are the parameters of the declaration head)"⟩
    | .app p "$s" _ => do return .atom p (← e.idOf false t)
    | .app p "$rel" _ => do return .atom p (← e.idOf false t)
    | .app p g args =>
      if Term.reserved g then .error ⟨p, s!"{g.drop 1} is not allowed in a canonical term"⟩
      else if args.isEmpty then .ok (.atom p g)
      else do return .app p g (← args.mapM (toCanon e tv f))

/-- The fuel covers the sugar: a sugared type adds at most three nodes (`adt`, its id and the list). -/
def canon (e : Env) (tv : List String) (t : Term) : Except Err Term := toCanon e tv (4 * t.size + 1) t

def decodeAs {α : Type} [NmTerm α] (e : Env) (tv : List String) (t : Term) : Except Err α := do
  ofTerm (← canon e tv t)

/-! ## The elaboration state -/

/-- Binder names as written (by slot, `""` for none) and the number of fields of each `case` alternative, both in
pre-order, and the holes met. -/
structure ES where
  names : Array String := #[]
  alts : Array Nat := #[]
  holes : Array String := #[]

abbrev M := StateT ES (Except Err)

def ex {α : Type} (x : Except Err α) : M α :=
  match x with
  | .ok a => pure a
  | .error e => throw e

def alloc (n : String) : M Nat :=
  modifyGet fun s => (s.names.size, { s with names := s.names.push n })

def thr {α : Type} (t : Term) (m : String) : M α := throw ⟨t.pos, m⟩

def binderName (t : Term) : M String :=
  match t.varName? with
  | some "_" => pure ""
  | some x => pure x
  | none => thr t s!"expected a variable, found {t.describe}"

structure EC where
  env : Env
  tv : List String := []

def idList (e : Env) (claim : Bool) : Term → Except Err (List String)
  | .list _ xs => xs.mapM (e.idOf claim)
  | t => t.fail s!"expected a list of identifiers, found {t.describe}"

/-- An expression.  `sc` are the names of the enclosing binders, innermost first (`""`: not referenceable). -/
def elabE (ec : EC) : Nat → List String → Term → M Expr
  | 0, _, t => thr t "expression nested too deeply"
  | f + 1, sc, t => do
    let go := elabE ec f
    let tyOf (x : Term) : M Ty := ex (decodeAs ec.env ec.tv x)
    match t with
    | .app _ "$v" [.str _ x] =>
      if x == "_" then thr t "'_' is a wildcard and cannot be used as a value"
      else match sc.findIdx? (· == x) with
        | some i => pure (.var i)
        | none => thr t s!"unbound variable {x}"
    | .app _ "$r" [.num _ i] => pure (.var i.toNat)
    | .app _ "lit" [l] => do return .lit (← ex (decodeAs ec.env ec.tv l))
    | .app _ "ref" [i] => do return .ref (← ex (ec.env.idOf false i)) []
    | .app _ "ref" [i, tys] => do return .ref (← ex (ec.env.idOf false i)) (← ex (decodeAs ec.env ec.tv tys))
    | .app _ "app" (fn :: a :: rest) => do
      let mut acc := Expr.app (← go sc fn) (← go sc a)
      for r in rest do acc := Expr.app acc (← go sc r)
      return acc
    | .app _ "con" [tt, targs, k, args] => do
      let tn ← ex (ec.env.idOf false tt)
      let ta : List Ty ← ex (decodeAs ec.env ec.tv targs)
      let ki ← match k with
        | .num _ v => pure v.toNat
        | .atom p c =>
          match ec.env.typeDecl? tn with
          | some d =>
            match d.ctors.findIdx? (·.name == c) with
            | some i => pure i
            | none => throw ⟨p, s!"{c} is not a constructor of {tn}"⟩
          | none => throw ⟨p, s!"the type {tn} is not declared, so the constructor name {c} cannot be resolved (write its index)"⟩
        | _ => thr k "expected a constructor index or name"
      match args with
      | .list _ xs => do
        let mut out : Array Expr := #[]
        for x in xs do out := out.push (← go sc x)
        return .con tn ta ki out.toList
      | _ => thr args "expected a list of arguments"
    | .app _ "prim" [pp, args] => do
      let pr : Prim ← ex (decodeAs ec.env ec.tv pp)
      match args with
      | .list _ xs => do
        let mut out : Array Expr := #[]
        for x in xs do out := out.push (← go sc x)
        return .prim pr out.toList
      | _ => thr args "expected a list of arguments"
    | .app _ "case" [s, alts] => do
      let s' ← go sc s
      match alts with
      | .list _ xs => do
        let mut out : Array Expr := #[]
        for alt in xs do
          match alt with
          | .app _ "$=>" [.list _ vs, body] =>
            let mut names : List String := []
            modify fun st => { st with alts := st.alts.push vs.length }
            for v in vs do
              let nm ← binderName v
              let _ ← alloc nm
              names := names ++ [nm]
            out := out.push (← go (names.reverse ++ sc) body)
          | _ => thr alt "expected `[X, Y] => Body` (one name per field of the constructor)"
        return .case s' out.toList
      | _ => thr alts "expected a list of alternatives"
    | .app _ "fn" [sv, av, dom, effs, cod, body] => do
      let sn ← binderName sv
      let _ ← alloc sn
      let an ← binderName av
      let _ ← alloc an
      let d ← tyOf dom
      let es : List String ← ex (decodeAs ec.env ec.tv effs)
      let c ← tyOf cod
      let b ← go (an :: sn :: sc) body
      return .fn d es c b
    | .app _ "perform" [op, a] => do
      let o ← ex (ec.env.idOf false op)
      return .perform o (← go sc a)
    | .app _ "fail" [ty, .str _ m] => do return .fail (← tyOf ty) m
    | .app _ "hole" [ty] => do
      modify fun st => { st with holes := st.holes.push "" }
      return .fail (← tyOf ty) "hole:"
    | .app _ "hole" [ty, .str _ r] => do
      modify fun st => { st with holes := st.holes.push r }
      return .fail (← tyOf ty) ("hole:" ++ r)
    | .app _ "refused" [ty, .str _ c] => do return .fail (← tyOf ty) ("refused:" ++ c)
    | .app _ "eq" [ty] => do
      match Noema.Stdlib.dictOf .eq ec.env.typeDecl? (fun _ => none) 64 (← tyOf ty) with
      | .ok b => return b.run
      | .error m => thr t m
    | .app _ "cmp" [ty] => do
      match Noema.Stdlib.dictOf .cmp ec.env.typeDecl? (fun _ => none) 64 (← tyOf ty) with
      | .ok b => return b.run
      | .error m => thr t m
    | .app _ "$," [a, body] =>
      match a with
      | .app _ "$is" [x, v] => do
        let nm ← binderName x
        let _ ← alloc nm
        let v' ← go sc v
        let b' ← go (nm :: sc) body
        return .letE v' b'
      | _ => thr a "expected `Var is Expression` before ','"
    | .app _ "$;" [c, rest] =>
      match c with
      | .app _ "$->" [cond, th] => do
        let c' ← go sc cond
        let t' ← go sc th
        let e' ← go sc rest
        return .ite c' t' e'
      | _ => thr c "expected `Condition -> Then` before ';'"
    | .app _ "$->" _ => thr t "a conditional needs an else: `( C -> T ; E )`"
    | .app _ "$is" _ => thr t "a binding `X is V` needs a body after ','"
    | _ => thr t s!"{t.describe} is not an expression (canonical forms: var, lit, ref, app, con, prim, case, fn, perform, fail, hole, refused, let, conditional chain)"

/-- A statement: `holds(E)`, `all(X, Ty, P)`, `obsEq(A, B)`, `imp(P, Q)`, `and(P, Q)`. -/
def elabP (ec : EC) : Nat → List String → Term → M PropExpr
  | 0, _, t => thr t "statement nested too deeply"
  | f + 1, sc, t => do
    match t with
    | .app _ "holds" [e] => do return .holds (← elabE ec (f + 1) sc e)
    | .app _ "all" [x, ty, p] => do
      let nm ← binderName x
      let _ ← alloc nm
      let ty' : Ty ← ex (decodeAs ec.env ec.tv ty)
      return .all ty' (← elabP ec f (nm :: sc) p)
    | .app _ "obsEq" [a, b] => do return .obsEq (← elabE ec (f + 1) sc a) (← elabE ec (f + 1) sc b)
    | .app _ "imp" [a, b] => do return .imp (← elabP ec f sc a) (← elabP ec f sc b)
    | .app _ "and" [a, b] => do return .and (← elabP ec f sc a) (← elabP ec f sc b)
    | _ => thr t "expected a statement: holds(E), all(X, Ty, P), obsEq(A, B), imp(P, Q) or and(P, Q)"

/-! ## Binder structure of an expression (shared by the elaborator's note and the printer) -/

/-- The walk state: slots used, next slot, next alternative. -/
structure WS where
  used : Std.HashSet Nat := {}
  slot : Nat := 0
  alt : Nat := 0
  counts : Array Nat := #[]

def markUsed (s : Nat) : StateM WS Unit := modify fun w => { w with used := w.used.insert s }
def takeSlots (n : Nat) : StateM WS Nat := modifyGet fun w => (w.slot, { w with slot := w.slot + n })
def takeAlt : StateM WS Nat := modifyGet fun w => (w.counts.getD w.alt 0, { w with alt := w.alt + 1 })

mutual
/-- Walk an expression in binder pre-order. -/
def walkE : Expr → List Nat → StateM WS Unit
  | .var i, sc => do
    match sc[i]? with
    | some s => markUsed s
    | none => pure ()
  | .lit _, _ => pure ()
  | .fn _ _ _ b, sc => do
    let s ← takeSlots 2
    walkE b ((s + 1) :: s :: sc)
  | .app f a, sc => do walkE f sc; walkE a sc
  | .letE v b, sc => do
    let s ← takeSlots 1
    walkE v sc
    walkE b (s :: sc)
  | .ref .., _ => pure ()
  | .con _ _ _ args, sc => walkL args sc
  | .case s alts, sc => do
    walkE s sc
    walkAlts alts sc
  | .prim _ args, sc => walkL args sc
  | .ite c t e, sc => do walkE c sc; walkE t sc; walkE e sc
  | .perform _ a, sc => walkE a sc
  | .fail .., _ => pure ()
def walkL : List Expr → List Nat → StateM WS Unit
  | [], _ => pure ()
  | e :: es, sc => do walkE e sc; walkL es sc
def walkAlts : List Expr → List Nat → StateM WS Unit
  | [], _ => pure ()
  | a :: as, sc => do
    let m ← takeAlt
    let s ← takeSlots m
    walkE a (((List.range m).map (s + ·)).reverse ++ sc)
    walkAlts as sc
end

def walkP : PropExpr → List Nat → StateM WS Unit
  | .holds e, sc => walkE e sc
  | .all _ p, sc => do
    let s ← takeSlots 1
    walkP p (s :: sc)
  | .obsEq a b, sc => do walkE a sc; walkE b sc
  | .imp a b, sc => do walkP a sc; walkP b sc
  | .and a b, sc => do walkP a sc; walkP b sc

def walkDef (e : Expr) (counts : Array Nat) : WS := ((walkE e []).run { counts }).2
def walkProp (p : PropExpr) (counts : Array Nat) : WS := ((walkP p []).run { counts }).2

/-- The name of a binder when the note is absent: `_` if unused, else `X<slot>`. -/
def defaultName (used : Bool) (slot : Nat) : String := if used then s!"X{slot}" else "_"

/-- The names note text of a body: the binder names in pre-order, then `|` and the field counts of the `case`
alternatives.  `none` when every name is the default and there is no alternative. -/
def namesText (names : Array String) (used : Std.HashSet Nat) (alts : Array Nat) : Option String :=
  let finals := (List.range names.size).map fun i =>
    if !used.contains i then "_"
    else match names[i]? with
      | some n => if n.isEmpty then defaultName true i else n
      | none => defaultName true i
  let defaults := (List.range names.size).map fun i => defaultName (used.contains i) i
  if finals == defaults && alts.isEmpty then none
  else some (" ".intercalate finals ++ (if alts.isEmpty then "" else " | " ++ " ".intercalate (alts.toList.map toString)))

/-- The binder structure recorded in a names note: names and alternative counts. -/
def parseNamesText (s : String) : Option (Array String × Array Nat) :=
  let parts := s.splitOn " | "
  match parts with
  | [a] => some ((a.splitOn " ").filter (· != "") |>.toArray, #[])
  | [a, b] =>
    let ns := (b.splitOn " ").filter (· != "")
    let cs := ns.filterMap String.toNat?
    if cs.length == ns.length then some ((a.splitOn " ").filter (· != "") |>.toArray, cs.toArray) else none
  | _ => none

/-- The names note and the holes note of a body, given what elaboration recorded. -/
def derivedNotes (id : String) (es : ES) (w : WS) : List (String × SemObject) :=
  let nn := match namesText es.names w.used es.alts with
    | some t => [(id ++ "#names", SemObject.note id t)]
    | none => []
  let hn := if es.holes.isEmpty then []
    else [(id ++ "#holes", SemObject.note id (Term.render (.app {} "holes" [.list {} (es.holes.toList.map (.str {}))])))]
  nn ++ hn

/-! ## Equations -/

/-- One clause of an equation set: the argument patterns, the variables bound so far (slot, name), the body. -/
structure Row where
  pats : List Term
  binds : List (Nat × String)
  body : Term

def patCtor? : Term → Option (Pos × String × List Term)
  | .app p n subs => if Term.reserved n then none else some (p, n, subs)
  | .atom p n => some (p, n, [])
  | _ => none

def patVarName? (t : Term) : Option String :=
  match t.varName? with
  | some "_" => some ""
  | some x => some x
  | none => none

/-- The clauses compile to `case` (the leftmost column with a constructor pattern first, one alternative per
constructor in constructor order) and bodies.  `stack` holds the slots of the enclosing binders, innermost first;
`scruts` the pending scrutinees with their types. -/
def compileRows (ec : EC) : Nat → List Nat → List (Nat × Ty) → List Row → M Expr
  | 0, _, _, rows => thr (rows.head?.map (·.body) |>.getD (.atom {} "")) "patterns nested too deeply"
  | f + 1, stack, scruts, rows => do
    match (List.range scruts.length).find? (fun j => rows.any fun r => (r.pats[j]?.bind patCtor?).isSome) with
    | none =>
      match rows with
      | [] => throw ⟨{}, "lang.pattern_shape: no clause"⟩
      | r :: more =>
        if let some r2 := more.head? then
          thr r2.body "lang.pattern_shape: overlapping clauses (this clause can never be reached; one clause per constructor)"
        let mut binds := r.binds
        for (j, (slot, _)) in (List.range scruts.length).zip scruts do
          match r.pats[j]?.bind patVarName? with
          | some n =>
            if !n.isEmpty then
              if binds.any (·.2 == n) then thr (r.pats.getD j (.atom {} "")) s!"lang.pattern_shape: the variable {n} is bound twice in one clause"
              binds := binds ++ [(slot, n)]
          | none => pure ()
        let scNames := stack.map fun s => (binds.lookup s).getD ""
        elabE ec (r.body.size + 1) scNames r.body
    | some j =>
      let (slot, ty) := scruts.getD j (0, .unit)
      let some (tn, targs) := (match ty with | .adt n a => some (n, a) | _ => none)
        | thr (rows.head?.map (·.body) |>.getD (.atom {} "")) s!"lang.pattern_shape: a constructor pattern on a value of type {ty.fmt}, which is not an algebraic type"
      let some decl := ec.env.typeDecl? tn
        | thr (rows.head?.map (·.body) |>.getD (.atom {} "")) s!"lang.unknown_type: {tn} is not declared in the file or the store"
      let sIdx := (stack.findIdx? (· == slot)).getD 0
      -- every row has a constructor of this type in column j
      for r in rows do
        match r.pats[j]?.bind patCtor? with
        | some (p, n, subs) =>
          match decl.ctors.find? (·.name == n) with
          | some cd =>
            if cd.fields.length != subs.length then
              throw ⟨p, s!"lang.pattern_shape: {n} has {cd.fields.length} field(s), the pattern has {subs.length}"⟩
          | none => throw ⟨p, s!"lang.unknown_ctor: {n} is not a constructor of {tn} (constructors: {", ".intercalate (decl.ctors.map (·.name))})"⟩
        | none => throw ⟨(r.pats.getD j (.atom {} "")).pos, "lang.pattern_shape: a variable and a constructor pattern in one column (write one clause per constructor)"⟩
      let mut alts : Array Expr := #[]
      for cd in decl.ctors do
        let rowsC := rows.filter fun r => ((r.pats[j]?.bind patCtor?).map (·.2.1)) == some cd.name
        let some r0 := rowsC.head?
          | thr (rows.head?.map (·.body) |>.getD (.atom {} "")) s!"lang.pattern_shape: no clause for the constructor {cd.name} of {tn} (a definition by cases covers every constructor)"
        let m := cd.fields.length
        modify fun st => { st with alts := st.alts.push m }
        let mut fslots : List Nat := []
        for i in List.range m do
          let nm := (rowsC.filterMap fun r =>
              ((r.pats[j]?.bind patCtor?).bind fun (_, _, subs) => subs[i]?.bind patVarName?).filter (· != "")).head?.getD ""
          fslots := fslots ++ [← alloc nm]
        let ftys := cd.inst targs
        let stack' := fslots.reverse ++ stack
        let scruts' := scruts.take j ++ fslots.zip ftys ++ scruts.drop (j + 1)
        let rows' := rowsC.map fun r =>
          let subs := ((r.pats[j]?.bind patCtor?).map (·.2.2)).getD []
          { r with pats := r.pats.take j ++ subs ++ r.pats.drop (j + 1) }
        let _ := r0
        alts := alts.push (← compileRows ec f stack' scruts' rows')
      return .case (.var sIdx) alts.toList

/-- Peel `n` arrows off a type. -/
def peelArrows : Nat → Ty → Option (List (Ty × List String × Ty))
  | 0, _ => some []
  | n + 1, .arrow d es c => (peelArrows n c).map ((d, es, c) :: ·)
  | _, _ => none

/-- A definition by equations (one clause, or one per constructor): the `fn` nest, the `case`s and the bodies. -/
def elabEquations (ec : EC) (ty : Ty) (params : Nat) (clauses : List (Term × Term)) : M DefDecl := do
  let some (h0, _) := clauses.head? | throw ⟨{}, "lang.no_clause: a definition without equations"⟩
  let rows ← clauses.mapM fun (head, body) => do
    let pats : List Term := match head with
      | .app _ "$call" (_ :: ps) => ps
      | .app _ "$rel" _ => []
      | .app _ "$s" _ => []
      | .app _ _ ps => ps
      | _ => []
    pure ({ pats, binds := [], body } : Row)
  let k := (rows.head?.map (·.pats.length)).getD 0
  for (r, (hd, _)) in rows.zip clauses do
    if r.pats.length != k then
      throw ⟨hd.pos, s!"lang.pattern_shape: this clause has {r.pats.length} argument(s), the first has {k}"⟩
  let some levels := peelArrows k ty
    | throw ⟨h0.pos, s!"lang.pattern_shape: {k} argument(s) but the signature {ty.fmt} has fewer arrows"⟩
  let mut argSlots : List Nat := []
  let mut selfSlots : List Nat := []
  for j in List.range k do
    let sslot ← alloc ""
    let nm := (rows.filterMap fun r => (r.pats[j]?.bind patVarName?).filter (· != "")).head?.getD ""
    let aslot ← alloc nm
    selfSlots := selfSlots ++ [sslot]
    argSlots := argSlots ++ [aslot]
  let stack := ((selfSlots.zip argSlots).foldl (fun acc (s, a) => a :: s :: acc) [])
  let scruts := argSlots.zip (levels.map (·.1))
  let body ← compileRows ec (rows.foldl (fun n r => n + r.body.size + (r.pats.map Term.size).foldl (· + ·) 0 + 1) 1 + 8) stack scruts rows
  let e := levels.foldr (fun (d, es, c) inner => Expr.fn d es c inner) body
  return { params, ty, body := e }

end Noema.Lang
