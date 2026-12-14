import Noema.Lang.Print
/-!
# The Noema language, Tier 1: printing objects, verified (WG-6694)

`printFile ctx objs` prints each object by its first candidate that reads back (with `elabFile`) to exactly that
object and its derived notes; the Tier 0 clause `object(Id, Term)` is the candidate of last resort, so the text
always reads back to the same objects and the same content ids (`docs/design/noema-lang-tier1.md`, exactness).
-/
namespace Noema.Lang
open Noema

/-- What printing is done against: the module prefix and every visible object (the store under the file's own
objects), so that constructor names and types resolve. -/
structure Ctx where
  home : String := ""
  snap : Snapshot := Snapshot.empty

def Ctx.typeDecl? (c : Ctx) (id : String) : Option TypeDecl :=
  match c.snap.get? id with
  | some (.type d) => some d
  | _ => Noema.Stdlib.stdLook id

def Ctx.env (c : Ctx) : Env := { home := c.home, store := some c.snap, checkSpec := false }

def Ctx.header (c : Ctx) : String := if c.home.isEmpty then "" else s!"module {c.home}.\n"

/-- Do the clauses read back to exactly the expected objects? -/
def Ctx.verify (c : Ctx) (cand : String) (expect : List (ObjId × SemObject)) : Bool :=
  match elabFile c.env (c.header ++ cand) with
  | .error _ => false
  | .ok p =>
    let sort := fun (l : List (ObjId × SemObject)) => (l.toArray.qsort (fun a b => a.1 < b.1)).toList
    sort p.objs.toList == sort expect

/-- The binder structure of a body: names, field counts of the alternatives, and the walk (slots used). -/
def binderInfo (note? : Option SemObject) (walk : Array Nat → WS) : Option (Array String × Array Nat × WS) :=
  match note? with
  | some (.note _ t) =>
    match parseNamesText t with
    | some (names, counts) =>
      let w := walk counts
      if names.size == w.slot then some (names, counts, w) else none
    | _ => none
  | _ =>
    let w := walk #[]
    some ((List.range w.slot).toArray.map (fun i => defaultName (w.used.contains i) i), #[], w)

def leafT (s : Nat) : Term := .app {} "$leaf" [.num {} s]

/-- Replace the leaf `s` of a pattern by `new`. -/
def replaceLeaf (s : Nat) (new : Term) : Nat → Term → Term
  | 0, t => t
  | f + 1, t =>
    match t with
    | .app _ "$leaf" [.num _ i] => if i == s then new else t
    | .app p g xs => .app p g (xs.map (replaceLeaf s new f))
    | _ => t

def hasLeaf (s : Nat) : Nat → Term → Bool
  | 0, _ => false
  | f + 1, t =>
    match t with
    | .app _ "$leaf" [.num _ i] => i == s
    | .app _ _ xs => xs.any (hasLeaf s f)
    | _ => false

/-- Leaves become the variables of the names note. -/
def finishLeaves (pc : PC) : Nat → Term → Term
  | 0, t => t
  | f + 1, t =>
    match t with
    | .app _ "$leaf" [.num _ i] => mkVar {} (pc.nameOf i.toNat)
    | .app p g xs => .app p g (xs.map (finishLeaves pc f))
    | _ => t

/-- The clauses `(patterns, body)` of a definition by cases: split on `case`s of pattern leaves, one alternative per
constructor.  The state carries the binder pre-order counters; a split that does not fit the recorded structure
is undone and the expression is printed whole. -/
def splitRows (pc : PC) : Nat → Expr → List Nat → List Term → List (Nat × Ty) → StateM WS (List (List Term × Term))
  | 0, e, sc, pats, _ => do pure [(pats, ← unE pc e sc)]
  | f + 1, e, sc, pats, tys => do
    let leaf : StateM WS (List (List Term × Term)) := do pure [(pats, ← unE pc e sc)]
    match e with
    | .case (.var i) alts =>
      match sc[i]? with
      | none => leaf
      | some s =>
        match tys.lookup s with
        | some (.adt tn targs) =>
          match pc.typeDecl? tn with
          | none => leaf
          | some decl =>
            if decl.ctors.length != alts.length || !pats.any (hasLeaf s 1000) then leaf
            else do
              let st0 ← get
              let mut rows : List (List Term × Term) := []
              let mut ok := true
              for (cd, alt) in decl.ctors.zip alts do
                if !ok then break
                let m ← takeAlt
                if m != cd.fields.length then ok := false; break
                let s0 ← takeSlots m
                let fs := (List.range m).map (s0 + ·)
                let pat := Term.app {} cd.name (fs.map leafT)
                let pats' := pats.map (replaceLeaf s pat 1000)
                let sub ← splitRows pc f alt (fs.reverse ++ sc) pats' (tys ++ fs.zip (cd.inst targs))
                rows := rows ++ sub
              if ok then pure rows else do set st0; leaf
        | _ => leaf
    | _ => leaf

def peelFns : Nat → Expr → Option (List (Ty × List String × Ty) × Expr)
  | 0, e => some ([], e)
  | n + 1, .fn d es c b => (peelFns n b).map fun (l, e) => ((d, es, c) :: l, e)
  | _, _ => none

def levelsMatch : List (Ty × List String × Ty) → List (Ty × List String × Ty) → Bool
  | [], [] => true
  | (d, es, c) :: l, (d', es', c') :: l' => d.beq d' && es == es' && c.beq c' && levelsMatch l l'
  | _, _ => false

def arrowDepth : Ty → Nat
  | .arrow _ _ c => arrowDepth c + 1
  | _ => 0

def headT (home : String) (id : String) (ps : List String) : Term :=
  match idTerm home id with
  | .atom _ n => if ps.isEmpty then .atom {} n else .app {} n (ps.map (mkVar {}))
  | h => if ps.isEmpty then h else .app {} "$call" (h :: ps.map (mkVar {}))

def callT (home : String) (id : String) (pats : List Term) : Term :=
  match idTerm home id with
  | .atom _ n => if pats.isEmpty then .atom {} n else .app {} n pats
  | h => if pats.isEmpty then h else .app {} "$call" (h :: pats)

/-- Candidate texts of a definition, best first. -/
def defnCands (c : Ctx) (id : String) (d : DefDecl) (note? : Option SemObject) : List String :=
  match binderInfo note? (walkDef d.body) with
  | none => []
  | some (names, counts, w) =>
    let tvs := tvLetters d.params
    let pc : PC := { names, home := c.home, tvs, typeDecl? := c.typeDecl? }
    let sig := Term.app {} "$def" [mkOp {} "::" (headT c.home id tvs) (canonOf c.home tvs d.ty)]
    let clause (t : Term) := renderClause t
    let explicit : String :=
      let (bT, _) := ((unE pc d.body []).run { counts })
      clause sig ++ clause (mkOp {} ":=" (callT c.home id []) bT)
    let kMax := (List.range (arrowDepth d.ty + 1)).foldl (fun best k =>
      match peelFns k d.body, peelArrows k d.ty with
      | some (ls, _), some ls' => if levelsMatch ls ls' && (List.range k).all (fun j => !w.used.contains (2 * j)) then k else best
      | _, _ => best) 0
    let byPatterns : List String :=
      if kMax == 0 then [] else
      match peelFns kMax d.body with
      | none => []
      | some (levels, inner) =>
        let argSlots := (List.range kMax).map fun j => 2 * j + 1
        let sc := (List.range kMax).foldl (fun acc j => (2 * j + 1) :: (2 * j) :: acc) []
        let tys := argSlots.zip (levels.map (·.1))
        let st : WS := { counts, slot := 2 * kMax }
        let (rows, _) := (splitRows pc 1000 inner sc (argSlots.map leafT) tys).run st
        let cl := rows.map fun (pats, b) =>
          mkOp {} ":=" (callT c.home id (pats.map (finishLeaves pc 1000))) b
        [clause sig ++ String.join (cl.map clause)]
    let allVar : List String :=
      if kMax == 0 then [] else
      match peelFns kMax d.body with
      | none => []
      | some (_, inner) =>
        let sc := (List.range kMax).foldl (fun acc j => (2 * j + 1) :: (2 * j) :: acc) []
        let st : WS := { counts, slot := 2 * kMax }
        let (bT, _) := (unE pc inner sc).run st
        let pats := (List.range kMax).map fun j => binderT pc (2 * j + 1)
        [clause sig ++ clause (mkOp {} ":=" (callT c.home id pats) bT)]
    byPatterns ++ allVar ++ [explicit]

def typeCand (c : Ctx) (id : String) (d : TypeDecl) (note? : Option SemObject) : List String :=
  let tvs := tvLetters d.arity
  let fieldNames : List String :=
    match note? with
    | some (.note _ t) => (t.splitOn " ").filter (· != "")
    | _ => []
  let total := (d.ctors.map (·.fields.length)).foldl (· + ·) 0
  if !fieldNames.isEmpty && fieldNames.length != total then []
  else
    let (cts, _) := d.ctors.foldl (fun (acc, k) cd =>
      let fs := (cd.fields.zip (List.range cd.fields.length)).map (fun (ty, i) =>
        let tT := canonOf c.home tvs ty
        match fieldNames[k + i]? with
        | some n => if n == "_" then tT else mkOp {} ":" (.atom {} n) tT
        | none => tT)
      (acc ++ [Term.app {} cd.name fs], k + cd.fields.length)) ([], 0)
    match cts.reverse with
    | [] => [renderClause (.app {} "$type" [mkOp {} "::" (headT c.home id tvs) (.app {} "$empty" [])])]
    | last :: more =>
      let chain := more.foldl (fun acc a => mkOp {} "|" a acc) last
      [renderClause (.app {} "$type" [mkOp {} "::" (headT c.home id tvs) chain])]

def specElem (home : String) (id : String) : Term :=
  match specTokOf? id with
  | some tok => mkSpec {} tok
  | none => idTerm home id

def noteCand (c : Ctx) (id : String) (target text : String) : List String :=
  match id.splitOn "#" with
  | [t, kind] =>
    if t != target then []
    else
      match parseClauses (text ++ ".") with
      | .ok #[.app _ k args] =>
        if k != kind then [] else
        let schema : Option Term :=
          if listKinds.contains k then
            match args with
            | [.list _ xs] => some (.app {} k [.list {} (xs.map fun x => match x with
                | .atom _ s => if k == "assumes" then .atom {} s else specElem c.home s
                | o => o)])
            | _ => none
          else if k == "emit" then (match args with | [a] => some (.app {} k [niceTerm c.home [] a]) | _ => none)
          else if k == "doc" || k == "refused" || k == "bounded" then some (.app {} k args)
          else none
        match schema with
        | some sc =>
          let tgt : Term := match specTokOf? target with
            | some tok => mkSpec {} tok
            | none => idTerm c.home target
          [renderClause (.app {} "$note" [mkOp {} "::" tgt sc])]
        | none => []
      | _ => []
  | _ => []

def propCand (c : Ctx) (id : String) (p : PropDecl) (note? : Option SemObject) : List String :=
  let decl? : Option String := match p.role with | .contract => some "$contract" | .property => some "$property" | _ => none
  match decl?, binderInfo note? (walkProp p.stmt) with
  | some k, some (names, counts, _) =>
    let pc : PC := { names, home := c.home, typeDecl? := c.typeDecl? }
    let (sT, _) := (unP pc p.stmt []).run { counts }
    [renderClause (.app {} k [mkOp {} "::" (claimTerm c.home id) sT])]
  | _, _ => []

def evidenceCand (c : Ctx) (id : String) (e : EvidenceDecl) : List String :=
  let evT := canonOf c.home [] e.evidence
  let two := if id == e.prop ++ "#evidence" then [renderClause (.app {} "evidence" [claimTerm c.home e.prop, evT])] else []
  let three :=
    if id.startsWith "eid.evidence." && e.prop.startsWith "eid.claim." then
      match (String.ofList (id.toList.drop "eid.evidence.".length)).splitOn "@" with
      | [t, _] =>
        match specTokOf? ("eid.spec." ++ t) with
        | some tt => [renderClause (.app {} "evidence" [mkSpec {} tt, claimTerm c.home e.prop, evT])]
        | none => []
      | _ => []
    else []
  two ++ three

/-- `derive T :: [eq].` for a definition `T#eq` (and `cmp`), WG-6706: verified like every candidate, so it is printed
only when the derivation gives exactly this definition. -/
def deriveCand (c : Ctx) (id : String) : List String :=
  let k? : Option (String × String) :=
    if id.endsWith "#eq" then some ("eq", String.ofList (id.toList.take (id.length - 3)))
    else if id.endsWith "#cmp" then some ("cmp", String.ofList (id.toList.take (id.length - 4)))
    else none
  match k? with
  | some (w, t) => [renderClause (.app {} "$derive" [mkOp {} "::" (idTerm c.home t) (.list {} [.atom {} w])])]
  | none => []

/-- `entity $w :: [..].` for the note `w#entity` (WG-6797): verified like every candidate, together with every member it
derives, so it is printed only when the stored members are exactly the derivation. -/
def entityCand (c : Ctx) (id : String) (text : String) : List String :=
  let word := String.ofList (id.toList.take (id.length - 7))
  match parseNote text with
  | some (n, rhs, _) =>
    let tvs := tvLetters n
    [renderClause (.app {} "$entity" [mkOp {} "::" (headT c.home word tvs) (niceTerm c.home tvs rhs)])]
  | none => []

/-- The objects a verified `entity` candidate must read back to: the note and every derived object, as stored. -/
def entityExpect (c : Ctx) (present : Std.HashMap String SemObject) (id : String) : Option (List (ObjId × SemObject)) :=
  let word := String.ofList (id.toList.take (id.length - 7))
  match rederiveNote c.snap word with
  | .ok objs => objs.mapM fun (i, _) => (present.get? i).map fun o => (i, o)
  | .error _ => none

/-- The Tier 0 clause: the candidate of last resort. -/
def objectClause (id : ObjId) (o : SemObject) : String := Term.clauseInto (objectTerm id o) ""

/-- Print objects (ordered by the caller); returns the text, how many were printed in Tier 1 form and how many as
Tier 0 clauses. -/
def printFile (c : Ctx) (objs : List (ObjId × SemObject)) : String × Nat × Nat := Id.run do
  let present : Std.HashMap String SemObject := objs.foldl (fun m (i, o) => m.insert i o) {}
  let mut out := c.header
  let mut consumed : Std.HashSet String := {}
  let mut sugared := 0
  let mut fallback := 0
  for (id, o) in objs do
    if consumed.contains id then continue
    let nm := present.get? (id ++ "#names")
    let hl := present.get? (id ++ "#holes")
    let derived : List (ObjId × SemObject) :=
      (match nm with | some n => [(id ++ "#names", n)] | none => []) ++ (match hl with | some n => [(id ++ "#holes", n)] | none => [])
    let cands : List String :=
      match o with
      | .type d => typeCand c id d nm
      | .defn d => deriveCand c id ++ defnCands c id d nm
      | .prop p => propCand c id p nm
      | .evidence e => evidenceCand c id e
      | .note t txt => if id.endsWith "#entity" then (if (entityExpect c present id).isSome then entityCand c id txt else []) else noteCand c id t txt
      | _ => []
    let expect := match o with
      | .type _ | .defn _ | .prop _ => (id, o) :: derived
      | .note .. => if id.endsWith "#entity" then (entityExpect c present id).getD [(id, o)] else [(id, o)]
      | _ => [(id, o)]
    match cands.find? (fun s => c.verify s expect) with
    | some s =>
      out := out ++ s ++ "\n"
      sugared := sugared + 1
      for (i, _) in expect do consumed := consumed.insert i
    | none =>
      out := out ++ objectClause id o ++ "\n"
      fallback := fallback + 1
  return (out, sugared, fallback)

end Noema.Lang
