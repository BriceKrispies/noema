import Noema.Lang.Elab
import Noema.Lang.Entity
/-!
# The Noema language, Tier 1: a file of clauses to objects (WG-6694)

`elabFile env text` reads the clauses of a file and returns the objects they denote (in the order they are
written, each primary object followed by its derived notes), or the first refusal with `line:column`.

| clause | objects |
|---|---|
| `module eid.impl.` | none: the prefix `$x` stands for (the one sugar that is only convenience) |
| `type T(A) :: c1(f: Ty, Ty) \| c2().` | `T` (`type`), `T#names` when a field is named |
| `def D(A) :: Ty.` and `D(P..) := Body.` | `D` (`defn`), `D#names`, `D#holes` |
| `contract AC-X :: Stmt.`, `property AC-X :: Stmt.` | `eid.claim.ac-x` (`prop`), `#names`, `#holes` |
| `evidence(TEST-X, AC-X, decide(N)).` / `evidence(AC-X, Ev).` | an `evidence` object on the claim |
| `note T :: satisfies([REQ-X])` and the other kinds | the note `T#kind` with target `T` |
| `object(Id, Term).` | the Tier 0 clause: any object of any kind |
| `derive T :: [eq, cmp].` | the definitions `T#eq`, `T#cmp`: the structural equality and order of `T` (WG-6706) |
| `entity w :: [of(Ty), in(Parent, Path), ..].` | the note `w#entity` and the members `w.lookup`, `w.exists`, `w.get`, ... (WG-6797) |

The note kinds (the schemas of `docs/design/noema-lang-tier1.md`): `satisfies`, `verifies`, `gate`, `surface`,
`assumes` (lists, merged and sorted when written twice), `emit`, `doc`, `refused(code, "why")` (one each).
-/
namespace Noema.Lang
open Noema

/-- The result of reading a file. -/
structure Prog where
  objs : Array (ObjId × SemObject) := #[]
  home : String := ""

/-- The id and the type parameters of a declaration head: `T`, `T(A, B)`, `$x(A)`, `kind:name(A)`. -/
def headOf (e : Env) (t : Term) : Except Err (String × List String) :=
  let params (xs : List Term) : Except Err (List String) :=
    xs.mapM fun x => match x.varName? with
      | some n => .ok n
      | none => x.fail "expected a type parameter (a variable)"
  match t with
  | .app _ "$call" (h :: xs) => do return (← e.idOf false h, ← params xs)
  | .app _ "$rel" _ | .app _ "$s" _ => do return (← e.idOf false t, [])
  | .app p n xs => if Term.reserved n then .error ⟨p, s!"expected an identifier, found {t.describe}"⟩ else do return (n, ← params xs)
  | _ => do return (← e.idOf false t, [])

/-- The id an equation defines (its head's functor). -/
def eqHeadId (e : Env) (t : Term) : Except Err String :=
  match t with
  | .app _ "$call" (h :: _) => e.idOf false h
  | .app _ "$rel" _ | .app _ "$s" _ => e.idOf false t
  | .app p n _ => if Term.reserved n then .error ⟨p, s!"expected an identifier, found {t.describe}"⟩ else .ok n
  | _ => e.idOf false t

/-- The right-nested `a | b | c` as a list. -/
def altsOf : Nat → Term → List Term
  | 0, t => [t]
  | f + 1, t => match t.op2? "|" with
    | some (l, r) => l :: altsOf f r
    | none => [t]

/-- A type declaration: its object and the field names (`_` for an unnamed field, in constructor order). -/
def elabType (ec : EC) (head rhs : Term) : Except Err (String × TypeDecl × List String) := do
  let (id, ps) ← headOf ec.env head
  let ec := { ec with tv := ps }
  let mut ctors : Array CtorDecl := #[]
  let mut fnames : Array String := #[]
  -- `type T :: .` has no constructors (WG-6720)
  let alts := match rhs with
    | .app _ "$empty" [] => []
    | _ => altsOf (rhs.size + 1) rhs
  for ct in alts do
    let (cn, fields) ← match ct with
      | .app _ "$v" [.str _ n] => pure (n, [])
      | .app _ n xs => if Term.reserved n then ct.fail "expected a constructor" else pure (n, xs)
      | .atom _ n => pure (n, [])
      | _ => ct.fail "expected a constructor `name(field: Ty, ..)`"
    let mut tys : Array Ty := #[]
    for f in fields do
      match f.op2? ":" with
      | some (nm, ty) =>
        let n ← match nm with
          | .atom _ n => pure n
          | _ => nm.fail "expected a field name"
        fnames := fnames.push n
        tys := tys.push (← decodeAs ec.env ec.tv ty)
      | none =>
        fnames := fnames.push "_"
        tys := tys.push (← decodeAs ec.env ec.tv f)
    ctors := ctors.push { name := cn, fields := tys.toList }
  return (id, { arity := ps.length, ctors := ctors.toList }, fnames.toList)

/-- The spec reference of a link list element: a spec record id (REQ, AC, TEST, kind:name ...). -/
def specRef (e : Env) (t : Term) : Except Err String :=
  match t with
  | .app p "$s" [.str _ tok] =>
    let id := specNoteId tok
    if !e.specExists id then .error ⟨p, s!"lang.dangling_id: {tok} is not in the spec store ({id} does not exist)"⟩ else .ok id
  | .atom _ s => .ok s
  | _ => t.fail s!"expected a spec id (REQ-.., AC-.., TEST-.., kind:name), found {t.describe}"

def listKinds : List String := ["satisfies", "verifies", "gate", "surface", "assumes"]

/-- The target of a note and the object a spec id or a definition stands for. -/
def noteTarget (e : Env) (t : Term) : Except Err String :=
  match t with
  | .app p "$s" [.str _ tok] =>
    if isImplTok tok then
      let id := implId tok
      if e.declared id then .ok id else .error ⟨p, s!"lang.unknown_target: {tok} ({id}) is not declared in the file or the store"⟩
    else specRef e t
  | _ => do
    let id ← e.idOf false t
    if e.declared id then pure id else .error ⟨t.pos, s!"lang.unknown_target: {id} is not declared in the file or the store"⟩

/-- A note's schema term: the canonical clause that is its text, and whether it is a merged list. -/
def noteSchema (e : Env) (t : Term) : Except Err (String × List String × Term) :=
  match t with
  | .app p k [.list _ xs] =>
    if listKinds.contains k then do
      let ids ← xs.mapM fun x => if k == "assumes" then (match x with
          | .str _ s => .ok s
          | .atom _ s => .ok s
          | _ => x.fail "expected an atom or a string") else specRef e x
      return (k, ids, .atom p k)
    else .error ⟨p, s!"lang.note_schema: {k} is not a list note"⟩
  | .app _ "emit" [a] => do return ("emit", [], .app {} "emit" [← canon e [] a])
  | .app _ "doc" [.str p s] => .ok ("doc", [], .app p "doc" [.str p s])
  | .app _ "refused" [c, .str p w] => do
    let code ← match c with
      | .atom _ s => pure s
      | _ => c.fail "expected a refusal code (an atom)"
    return ("refused", [], .app {} "refused" [.atom {} code, .str p w])
  -- the depth a recursion is declared to stay within (WG-6874); the check that reads it is not in this tree
  | .app _ "bounded" [.app _ "depth" [.num p n]] =>
    if 1 ≤ n && n ≤ 512 then .ok ("bounded", [], .app {} "bounded" [.app {} "depth" [.num {} n]])
    else .error ⟨p, s!"lang.note_schema: bounded(depth(N)) takes N from 1 to 512, not {n}"⟩
  | .app p k _ => .error ⟨p, s!"lang.note_schema: {k} is not a note kind (satisfies, verifies, gate, surface, assumes, emit, doc, refused, bounded)"⟩
  | _ => t.fail "expected a note schema such as satisfies([REQ-X])"

def dropS (n : Nat) (s : String) : String := String.ofList (s.toList.drop n)

def sortedUnion (a b : List String) : List String :=
  ((a ++ b).toArray.qsort (· < ·)).toList.eraseDups

/-- `$w(A, ..)` in the parent position of an entity home is the application `w(A, ..)` (WG-6797). -/
def callsToIds (e : Env) : Nat → Term → Except Err Term
  | 0, t => t.fail "terms nested too deeply"
  | f + 1, t =>
    match t with
    | .app p "$call" (h :: xs) => do return .app p (← e.idOf false h) (← xs.mapM (callsToIds e f))
    | .app p g xs => do return .app p g (← xs.mapM (callsToIds e f))
    | .list p xs => do return .list p (← xs.mapM (callsToIds e f))
    | _ => .ok t

/-- Read a file. -/
def elabFile (env0 : Env) (text : String) : Except Err Prog := do
  let clauses ← parseSurface text
  -- pass 1: modules, types, signatures, equations; everything else waits for the declared ids
  let mut env := { env0 with fileTypes := [], fileIds := [] }
  let mut objs : Array (ObjId × SemObject) := #[]
  let mut sigs : Array (String × List String × Ty × Env × Pos) := #[]
  let mut eqs : Array (String × Term × Term × Env) := #[]
  let mut pend : Array (Term × Env) := #[]
  let mut ders : Array (Pos × Term × Env) := #[]
  let mut ents : Array (Pos × Term × Env) := #[]
  for c in clauses do
    match c with
    | .app p "$module" [m] =>
      match m with
      | .atom _ h => env := { env with home := h }
      | _ => throw ⟨p, "module needs an atom: `module eid.impl.`"⟩
    | .app _ "$type" [d] =>
      match d.op2? "::" with
      | some (head, rhs) =>
        let (id, decl, fnames) ← elabType { env := env } head rhs
        env := { env with fileTypes := env.fileTypes ++ [(id, decl)], fileIds := id :: env.fileIds,
                          fileNames := (id, fnames) :: env.fileNames }
        objs := objs.push (id, .type decl)
        if fnames.any (· != "_") then
          objs := objs.push (id ++ "#names", .note id (" ".intercalate fnames))
      | none => throw ⟨c.pos, "expected `type Name(Params) :: constructors`"⟩
    | .app _ "$def" [d] =>
      match d.op2? "::" with
      | some (head, tyT) =>
        let (id, ps) ← headOf env head
        let ty : Ty ← decodeAs env ps tyT
        sigs := sigs.push (id, ps, ty, env, head.pos)
        env := { env with fileIds := id :: env.fileIds, fileDefTys := (id, ty) :: env.fileDefTys }
      | none => throw ⟨c.pos, "expected `def name(Params) :: Type`"⟩
    | .app p "$derive" [d] => ders := ders.push (p, d, env)
    | .app p "$entity" [d] => ents := ents.push (p, d, env)
    | .app _ "$:=" [head, body] =>
      eqs := eqs.push (← eqHeadId env head, head, body, env)
    | _ => pend := pend.push (c, env)
  -- derived equality and order: read after every type of the file is declared, so the order of the clauses in
  -- the file does not matter (a `derive` may name a type, or have a field of a type, declared further down)
  let mut derived : Array (Pos × String × DefDecl) := #[]
  for (p, d, e0) in ders do
    let e1 := { env with home := e0.home }
    match d.op2? "::" with
    | some (head, .list _ ks) =>
      let id ← e1.idOf false head
      let some decl := env.typeDecl? id
        | throw ⟨p, s!"lang.unknown_type: {id} is not declared in the file or the store"⟩
      for k in ks do
        let kind ← match k with
          | .atom _ "eq" => pure Noema.Stdlib.DictKind.eq
          | .atom _ "cmp" => pure Noema.Stdlib.DictKind.cmp
          | _ => k.fail "expected eq or cmp"
        match Noema.Stdlib.deriveDict kind env.typeDecl? id decl with
        | .ok dd =>
          let did := Noema.Stdlib.derivedId kind id
          objs := objs.push (did, .defn dd)
          derived := derived.push (k.pos, did, dd)
          env := { env with fileIds := did :: env.fileIds }
        | .error m => throw ⟨k.pos, m⟩
    | _ => throw ⟨p, "expected `derive Type :: [eq, cmp]`"⟩
  -- a derived dictionary calls the dictionaries of its field types: each must be derived in this file, be in the
  -- store or be in the standard library, else the commit would be rejected later with a dangling reference
  for (p, did, dd) in derived do
    for dep in (SemObject.defn dd).deps do
      if (dep.endsWith "#eq" || dep.endsWith "#cmp") && !env.declared dep && (Noema.Stdlib.snapshot.get? dep).isNone then
        throw ⟨p, s!"lang.no_structural_order: {did} needs {dep}, which is not derived in the file, the store or the standard library (add `derive {(dep.splitOn "#").headD dep} :: [eq, cmp].`)"⟩
  -- entity families (WG-6797): read after every type and signature of the file, so the clause order does not matter
  let mut edecls : Array EntityDecl := #[]
  for (p, d, e0) in ents do
    let e1 := { env with home := e0.home }
    match d.op2? "::" with
    | some (head, rhs) =>
      let (id, ps) ← headOf e1 head
      if (match head with | .app _ "$rel" [.str _ s] => s.contains '.' | _ => false) then
        throw ⟨p, s!"lang.entity_home: the word {id} must be one segment with no dot"⟩
      let rhs' ← callsToIds e1 (rhs.size + 8) rhs
      let canonRhs ← canon e1 ps rhs'
      edecls := edecls.push (← readEntity id ps.length p canonRhs)
    | none => throw ⟨p, "expected `entity word :: [of(Ty), in(Parent, Path), ..]`"⟩
  if !edecls.isEmpty then
    let p0 : Pos := (ents[0]?.map (·.1)).getD {}
    let eobjs ← deriveFile env edecls.toList
    for (id, o) in eobjs do
      objs := objs.push (id, o)
      env := { env with fileIds := id :: env.fileIds }
    -- a hand-written definition with a derived id is refused unless the declaration lists it in except (C6)
    for (id, _) in eobjs do
      if (sigs.any (·.1 == id)) || (eqs.any (·.1 == id)) then
        throw ⟨p0, s!"lang.duplicate: {id} is derived by an entity declaration and also written by hand; list it in except([..]) to use the hand-written one"⟩
      match env0.store.bind (·.get? id) with
      | some (.defn _) =>
        let owner := edecls.find? fun d => id.startsWith (d.id ++ ".")
        if !(owner.any fun d => storeIsEnt env0 d.id) then
          throw ⟨p0, s!"lang.duplicate: {id} is derived by an entity declaration but a hand-written definition of that id is in the store; list it in except([..])"⟩
      | _ => pure ()
  -- definitions
  for (id, ps, ty, e0, hp) in sigs do
    let cl := (eqs.filter (·.1 == id)).toList.map fun (_, h, b, _) => (h, b)
    if cl.isEmpty then throw ⟨hp, s!"lang.no_clause: {id} has a signature but no equation"⟩
    let ec : EC := { env := { env with home := e0.home }, tv := ps }
    match (elabEquations ec ty ps.length cl).run {} with
    | .error e => throw e
    | .ok (d, es) =>
      let w := walkDef d.body es.alts
      objs := objs.push (id, .defn d)
      for (nid, no) in derivedNotes id es w do objs := objs.push (nid, no)
  for (id, h, _, _) in eqs do
    if !(sigs.any (·.1 == id)) then throw ⟨h.pos, s!"lang.no_signature: {id} has equations but no `def {id} :: Type`"⟩
  -- claims, evidence, notes, tier 0 objects
  env := { env with fileIds := (objs.toList.map (·.1)) ++ env.fileIds }
  let mut notes : Array (String × SemObject) := #[]
  let mut listNotes : Array (String × String × List String) := #[]  -- id, target, merged ids
  let mut singles : Array (String × Pos) := #[]
  let isNote (c : Term) : Bool := match c with | .app _ "$note" _ => true | _ => false
  for round in [0, 1] do
   if round == 1 then
    env := { env with fileIds := (objs.toList.map (·.1)) ++ env.fileIds }
   for (c, e0) in pend do
    if isNote c != (round == 1) then continue
    let e1 := { env with home := e0.home }
    let ec : EC := { env := e1 }
    match c with
    | .app p k [d] =>
      if k == "$contract" || k == "$property" then
        match d.op2? "::" with
        | some (idT, stmt) =>
          let id ← e1.idOf true idT
          match (elabP ec (stmt.size + 1) [] stmt).run {} with
          | .error e => throw e
          | .ok (pe, es) =>
            let w := walkProp pe es.alts
            let role := if k == "$contract" then PropRole.contract else PropRole.property
            objs := objs.push (id, .prop { role, stmt := pe })
            for (nid, no) in derivedNotes id es w do objs := objs.push (nid, no)
        | none => throw ⟨p, "expected `contract Id :: Statement`"⟩
      else if k == "$note" then
        match d.op2? "::" with
        | some (tgt, schema) =>
          let target ← noteTarget e1 tgt
          let (kind, ids, term) ← noteSchema e1 schema
          let nid := target ++ "#" ++ kind
          if listKinds.contains kind then
            match listNotes.findIdx? (·.1 == nid) with
            | some i =>
              let (a, b, old) := listNotes.getD i ("", "", [])
              listNotes := listNotes.modify i fun _ => (a, b, sortedUnion old ids)
            | none => listNotes := listNotes.push (nid, target, sortedUnion [] ids)
          else
            if singles.any (·.1 == nid) then throw ⟨p, s!"lang.duplicate: {nid} is written twice"⟩
            singles := singles.push (nid, p)
            notes := notes.push (nid, .note target (Term.render term))
        | none => throw ⟨p, "expected `note Target :: kind(..)`"⟩
      else throw ⟨p, s!"{dropS 1 k} is not a clause (clauses: module, type, def, contract, property, note, evidence(..), object(..), `Head := Body`)"⟩
    | .app p "evidence" args =>
      let (oid, ac, evT) ← match args with
        | [test, ac, ev] => do
          let tn := (match test with | .app _ "$s" [.str _ tok] => slugOf tok | _ => "")
          let an := (match ac with | .app _ "$s" [.str _ tok] => slugOf tok | _ => "")
          if tn.isEmpty || an.isEmpty then throw ⟨p, "evidence(TEST-X, AC-X, Ev) takes spec ids"⟩
          let _ ← specRef e1 test
          pure (s!"eid.evidence.{tn}@{an}", ← e1.idOf true ac, ev)
        | [ac, ev] => do
          let cid ← e1.idOf true ac
          pure (cid ++ "#evidence", cid, ev)
        | _ => throw ⟨p, "evidence takes (Test, Claim, Evidence) or (Claim, Evidence)"⟩
      let ev : Evidence ← decodeAs e1 [] evT
      objs := objs.push (oid, .evidence { prop := ac, evidence := ev })
    | .app p "object" [i, o] =>
      let t ← canon e1 [] (.app p "object" [i, o])
      let (id, ob) ← decodeObject t
      objs := objs.push (id, ob)
    | _ => throw ⟨c.pos, s!"unexpected clause: {c.describe}"⟩
  for (nid, target, ids) in listNotes do
    let k := (nid.splitOn "#").getLast?.getD ""
    notes := notes.push (nid, .note target (Term.render (.app {} k [.list {} (ids.map (.atom {}))])))
  for (id, o) in notes do objs := objs.push (id, o)
  -- every id once
  let mut seen : Std.HashSet String := {}
  for (id, _) in objs do
    if seen.contains id then throw ⟨{}, s!"lang.duplicate: the object {id} is written twice"⟩
    seen := seen.insert id
  return { objs, home := env.home }

end Noema.Lang
