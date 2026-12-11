import Noema.Lang.File
/-!
# The Noema language, Tier 1: objects to text (WG-6694)

The inverse of `Noema.Lang.File`.  Every sugar has a stated inverse (`docs/design/noema-lang-tier1.md`):

| sugar | printed when | otherwise |
|---|---|---|
| binder names | always: from `<id>#names`, else `_` for an unused binder and `X<slot>` | a use that a nearer binder of the same name hides is `#i` |
| equation clauses with patterns | the body is a `fn` nest of the signature's arrows with unused self binders, then `case`s on those arguments (or on fields of earlier patterns) with one alternative per constructor | `f(X1, .., Xn) := Body` (all-variable patterns), else the explicit `D := fn(..)` |
| conditional chain, let sequence | an `ite` chain, a `letE` chain | the canonical `app`/`prim` forms never need either |
| holes, refusals | a `fail` whose message starts `hole:` or `refused:` | `fail(Ty, "msg")` |
| declarators, `$x`, spec ids | the object has the shape and the id has the form | quoted atoms and `object(Id, Term)` |

Each object is printed by its first candidate that **reads back to exactly that object and its derived notes**
(the printer reads its own output); if none does, the Tier 0 clause `object(Id, Term)` is printed, which every
object has.  So `parse(print(objects))` is the identity on every object, whatever the sugar covers, and the text is
canonical (a fixed point of `fmt`).
-/
namespace Noema.Lang
open Noema

/-! ## Rendering surface terms -/

structure OpFmt where
  sym : String
  prec : Nat
  lmax : Nat
  rmax : Nat

def opFmt? : String → Option OpFmt
  | "$:=" => some ⟨" := ", 1200, 1199, 1199⟩
  | "$;" => some ⟨" ; ", 1100, 1099, 1100⟩
  | "$::" => some ⟨" :: ", 1099, 1098, 1098⟩
  | "$|" => some ⟨" | ", 1090, 1089, 1090⟩
  | "$->" => some ⟨" -> ", 1050, 1049, 1050⟩
  | "$," => some ⟨", ", 1000, 999, 1000⟩
  | "$=>" => some ⟨" => ", 995, 994, 994⟩
  | "$is" => some ⟨" is ", 700, 699, 699⟩
  | "$:" => some ⟨": ", 200, 199, 200⟩
  | _ => none

def spaces (n : Nat) : String := String.ofList (List.replicate n ' ')

def isCapWord (s : String) : Bool :=
  match s.toList with
  | c :: cs => ('A' ≤ c && c ≤ 'Z') && cs.all isAlnumU
  | [] => false

def functorInto (f : String) (out : String) : String := if isCapWord f then out ++ f else atomInto f out

/-- Whether the term has a part that is always printed over several lines. -/
def forced : Nat → Term → Bool
  | 0, _ => false
  | f + 1, t =>
    match t with
    | .app _ "$;" _ => true
    | .app _ "$," _ => true
    | .app _ _ xs => xs.any (forced f)
    | .list _ xs => xs.any (forced f)
    | _ => false

/-- The text of a term on one line (no forced breaks inside). -/
def flat : Nat → Term → Nat → String
  | 0, _, _ => "…"
  | f + 1, t, maxP =>
    let go := fun (x : Term) (p : Nat) => flat f x p
    match t with
    | .atom _ s => atomInto s ""
    | .num _ v => toString v
    | .str _ s => (escapeInto '"' s "\"").push '"'
    | .list _ xs => "[" ++ ", ".intercalate (xs.map (go · 999)) ++ "]"
    | .app _ "$v" [.str _ n] => n
    | .app _ "$r" [.num _ i] => s!"#{i}"
    | .app _ "$s" [.str _ s] => s
    | .app _ "$rel" [.str _ s] => if bareAtom s then "$" ++ s else "$" ++ atomInto s ""
    | .app _ "$call" (h :: xs) => go h 0 ++ "(" ++ ", ".intercalate (xs.map (go · 999)) ++ ")"
    | .app _ g [x] =>
      if Term.reserved g && declarators.contains (dropS 1 g) then
        let s := dropS 1 g ++ " " ++ go x 1149
        if maxP < 1150 then "(" ++ s ++ ")" else s
      else functorInto g "" ++ "(" ++ go x 999 ++ ")"
    | .app _ g [l, r] =>
      match opFmt? g with
      | some o =>
        let s := go l o.lmax ++ o.sym ++ go r o.rmax
        if o.prec > maxP then "(" ++ s ++ ")" else s
      | none => functorInto g "" ++ "(" ++ go l 999 ++ ", " ++ go r 999 ++ ")"
    | .app _ g xs => functorInto g "" ++ "(" ++ ", ".intercalate (xs.map (go · 999)) ++ ")"

def width : Nat := 100

/-- The arms of a right-nested `;` chain. -/
def chainArms : Nat → Term → List Term
  | 0, t => [t]
  | f + 1, t => match t.op2? ";" with
    | some (l, r) => l :: chainArms f r
    | none => [t]

/-- The elements of a right-nested `,` sequence. -/
def seqItems : Nat → Term → List Term
  | 0, t => [t]
  | f + 1, t => match t.op2? "," with
    | some (l, r) => l :: seqItems f r
    | none => [t]

/-- Layout: `ind` is the indentation of the current line, `col` the column where this term starts.  One line when it
fits and has no forced break; a conditional chain is one arm per line; a let sequence one item per line; a
compound that does not fit puts each argument on its own line, four columns in. -/
def rend : Nat → Term → Nat → Nat → Nat → String
  | 0, t, _, _, _ => flat 1000 t 0
  | f + 1, t, maxP, ind, col =>
    let sz := t.size + 1
    if !forced sz t && col + (flat (sz + 1) t maxP).length ≤ width then flat (sz + 1) t maxP
    else
      match t with
      | .app _ "$;" _ =>
        let arms := chainArms sz t
        let one (a : Term) (c : Nat) : String :=
          match a.op2? "->" with
          | some (cnd, th) => rend f cnd 1049 (ind + 4) c ++ " -> " ++ rend f th 1050 (ind + 4) (c + 4)
          | none => rend f a 1100 (ind + 4) c
        let lines := (arms.map fun a => one a (ind + 4))
        "(   " ++ ("\n" ++ spaces ind ++ ";   ").intercalate lines ++ " )"
      | .app _ "$," _ =>
        let items := seqItems sz t
        let s := ("," ++ "\n" ++ spaces ind).intercalate (items.map fun a => rend f a (if a.op2? "is" |>.isSome then 700 else 999) ind ind)
        if 1000 > maxP then "(" ++ s ++ ")" else s
      | .app _ "$:=" [l, r] =>
        let ls := rend f l 1199 ind col
        "" ++ ls ++ " :=\n" ++ spaces (ind + 4) ++ rend f r 1199 (ind + 4) (ind + 4)
      | .app _ g [l, r] =>
        match opFmt? g with
        | some o =>
          let s := rend f l o.lmax ind col ++ o.sym ++ rend f r o.rmax ind (col + 4)
          if o.prec > maxP then "(" ++ s ++ ")" else s
        | none => "(" ++ flat (sz + 1) t 0 ++ ")"
      | .app _ "$call" (h :: xs) =>
        flat (sz + 1) h 0 ++ "(\n" ++ spaces (ind + 4) ++ (",\n" ++ spaces (ind + 4)).intercalate (xs.map fun x => rend f x 999 (ind + 4) (ind + 4)) ++ ")"
      | .app _ g xs =>
        functorInto g "" ++ "(\n" ++ spaces (ind + 4) ++ (",\n" ++ spaces (ind + 4)).intercalate (xs.map fun x => rend f x 999 (ind + 4) (ind + 4)) ++ ")"
      | .list _ xs =>
        "[\n" ++ spaces (ind + 4) ++ (",\n" ++ spaces (ind + 4)).intercalate (xs.map fun x => rend f x 999 (ind + 4) (ind + 4)) ++ "]"
      | _ => flat (sz + 1) t maxP

/-- One clause. -/
def renderClause (t : Term) : String := rend (t.size + 2) t 1200 0 0 ++ ".\n"

/-! ## Ids as surface terms -/

def bareRest (s : String) : Bool :=
  match s.toList with
  | c :: _ => (isAlnumU c) && !s.endsWith "." && !(s.splitOn ".").any (·.isEmpty)
      && s.toList.all fun d => isAlnumU d || d == '.'
  | [] => false

def validSpecTok (tok : String) : Bool :=
  specPrefixes.any (fun p => tok.startsWith (p ++ "-")) &&
    (lexSpec tok.toUTF8 {}).1 == tok && !tok.endsWith "."

/-- The spec id token of a spec record id (`eid.spec.ac-ras-020.4` is `AC-RAS-020.4`), when it has one. -/
def specTokOf? (id : String) : Option String :=
  if id.startsWith "eid.spec." then
    let up := (String.ofList (id.toList.drop "eid.spec.".length)).toUpper
    if validSpecTok up && slugOf up == String.ofList (id.toList.drop "eid.spec.".length) then some up else none
  else none

/-- `eid.kind.name` is `kind:name`. -/
def implTokOf? (id : String) : Option String :=
  match id.splitOn "." with
  | "eid" :: kind :: rest =>
    let r := ".".intercalate rest
    if specKinds.contains kind && bareRest r && (r.toList.head?.map (fun c => !('0' ≤ c && c ≤ '9'))).getD false then some (kind ++ ":" ++ r) else none
  | _ => none

/-- An object id as a surface term. -/
def idTerm (home : String) (id : String) : Term :=
  match implTokOf? id with
  | some tok => mkSpec {} tok
  | none =>
    match specTokOf? id with
    | some tok => mkSpec {} tok
    | none =>
      if !home.isEmpty && id.startsWith (home ++ ".") && bareRest (String.ofList (id.toList.drop (home.length + 1))) then
        mkRel {} (String.ofList (id.toList.drop (home.length + 1)))
      else .atom {} id

/-- A claim id (`eid.claim.ac-x`) as the spec id of its AC or INV. -/
def claimTerm (home : String) (id : String) : Term :=
  if id.startsWith "eid.claim." then
    let slug := String.ofList (id.toList.drop "eid.claim.".length)
    let up := slug.toUpper
    if validSpecTok up && slugOf up == slug then mkSpec {} up else idTerm home id
  else idTerm home id

def tvLetters (n : Nat) : List String := (List.range n).map fun i => String.singleton (Char.ofNat (65 + i))

/-- A canonical term with its identifiers written as `$x`/spec ids and `tvar(i)` as the parameter names. -/
def nice (home : String) (tvs : List String) : Nat → Term → Term
  | 0, t => t
  | f + 1, t =>
    match t with
    | .atom _ s => if s.contains '.' then idTerm home s else t
    | .list p xs => .list p (xs.map (nice home tvs f))
    | .app p "tvar" [.num _ i] => match tvs[i.toNat]? with
      | some n => mkVar p n
      | none => t
    | .app p g xs => .app p g (xs.map (nice home tvs f))
    | _ => t

def niceTerm (home : String) (tvs : List String) (t : Term) : Term := nice home tvs (t.size + 1) t

def canonOf {α : Type} [NmTerm α] (home : String) (tvs : List String) (a : α) : Term :=
  niceTerm home tvs (toTerm a)

/-! ## Expressions -/

structure PC where
  names : Array String
  home : String
  tvs : List String := []
  /-- The declared type of an id, to print a constructor by name. -/
  typeDecl? : String → Option TypeDecl := fun _ => none

def PC.nameOf (pc : PC) (s : Nat) : String := pc.names.getD s "_"

def binderT (pc : PC) (s : Nat) : Term := mkVar {} (pc.nameOf s)

def PC.varT (pc : PC) (sc : List Nat) (i : Nat) : Term :=
  match sc[i]? with
  | none => mkRaw {} i
  | some s =>
    let n := pc.nameOf s
    if n == "_" then mkRaw {} i
    else if (sc.take i).any (fun s' => pc.nameOf s' == n) then mkRaw {} i
    else mkVar {} n

def mkApp' (f : String) (args : List Term) : Term := .app {} f args

mutual
/-- The surface term of an expression, binders numbered in pre-order. -/
def unE (pc : PC) : Expr → List Nat → StateM WS Term
  | .var i, sc => do
    -- a use marks the binder (the walker's marking is not needed here: names come from the note)
    pure (pc.varT sc i)
  | .lit l, _ => pure (mkApp' "lit" [canonOf pc.home pc.tvs l])
  | .fn d es c b, sc => do
    let s ← takeSlots 2
    let bT ← unE pc b ((s + 1) :: s :: sc)
    pure (mkApp' "fn" [binderT pc s, binderT pc (s + 1), canonOf pc.home pc.tvs d,
      .list {} (es.map (idTerm pc.home)), canonOf pc.home pc.tvs c, bT])
  | .app f a, sc => do
    let fT ← unE pc f sc
    let aT ← unE pc a sc
    match f, fT with
    | .app _ _, .app p "app" xs => pure (.app p "app" (xs ++ [aT]))
    | _, _ => pure (mkApp' "app" [fT, aT])
  | .letE v b, sc => do
    let s ← takeSlots 1
    let vT ← unE pc v sc
    let bT ← unE pc b (s :: sc)
    pure (mkOp {} "," (mkOp {} "is" (binderT pc s) vT) bT)
  | .ref d targs, _ =>
    pure (if targs.isEmpty then mkApp' "ref" [idTerm pc.home d]
      else mkApp' "ref" [idTerm pc.home d, canonOf pc.home pc.tvs targs])
  | .con t targs k args, sc => do
    let aTs ← unL pc args sc
    let kT : Term := match pc.typeDecl? t with
      | some d => match d.ctors[k]? with
        | some cd => if (d.ctors.filter (·.name == cd.name)).length == 1 then .atom {} cd.name else .num {} k
        | none => .num {} k
      | none => .num {} k
    pure (mkApp' "con" [idTerm pc.home t, canonOf pc.home pc.tvs targs, kT, .list {} aTs])
  | .case s alts, sc => do
    let sT ← unE pc s sc
    let altTs ← unAlts pc alts sc
    pure (mkApp' "case" [sT, .list {} altTs])
  | .prim p args, sc => do
    let aTs ← unL pc args sc
    pure (mkApp' "prim" [canonOf pc.home pc.tvs p, .list {} aTs])
  | .ite c t e, sc => do
    let cT ← unE pc c sc
    let tT ← unE pc t sc
    let eT ← unE pc e sc
    pure (mkOp {} ";" (mkOp {} "->" cT tT) eT)
  | .perform op a, sc => do
    let aT ← unE pc a sc
    pure (mkApp' "perform" [idTerm pc.home op, aT])
  | .fail ty m, _ =>
    let tT := canonOf pc.home pc.tvs ty
    pure (if m.startsWith "hole:" then
        (if m.length == 5 then mkApp' "hole" [tT] else mkApp' "hole" [tT, .str {} (String.ofList (m.toList.drop 5))])
      else if m.startsWith "refused:" then mkApp' "refused" [tT, .str {} (String.ofList (m.toList.drop 8))]
      else mkApp' "fail" [tT, .str {} m])
def unL (pc : PC) : List Expr → List Nat → StateM WS (List Term)
  | [], _ => pure []
  | e :: es, sc => do
    let t ← unE pc e sc
    let ts ← unL pc es sc
    pure (t :: ts)
def unAlts (pc : PC) : List Expr → List Nat → StateM WS (List Term)
  | [], _ => pure []
  | a :: as, sc => do
    let m ← takeAlt
    let s ← takeSlots m
    let fs := (List.range m).map (s + ·)
    let bT ← unE pc a (fs.reverse ++ sc)
    let rest ← unAlts pc as sc
    pure (mkOp {} "=>" (.list {} (fs.map (binderT pc))) bT :: rest)
end

def unP (pc : PC) : PropExpr → List Nat → StateM WS Term
  | .holds e, sc => do pure (mkApp' "holds" [← unE pc e sc])
  | .all ty p, sc => do
    let s ← takeSlots 1
    let pT ← unP pc p (s :: sc)
    pure (mkApp' "all" [binderT pc s, canonOf pc.home pc.tvs ty, pT])
  | .obsEq a b, sc => do pure (mkApp' "obsEq" [← unE pc a sc, ← unE pc b sc])
  | .imp a b, sc => do pure (mkApp' "imp" [← unP pc a sc, ← unP pc b sc])
  | .and a b, sc => do pure (mkApp' "and" [← unP pc a sc, ← unP pc b sc])

end Noema.Lang
