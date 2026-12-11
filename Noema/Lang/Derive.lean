import Lean.Elab.Deriving.Basic
import Lean.Elab.Command
import Noema.Lang.Class
/-!
# `deriving NmTerm`: the printer and reader of a type, from its declaration (WG-6693)

One generic mechanism for the whole object model.  `deriving instance NmTerm for T` reads the constructors
of the inductive type (or the fields of the structure) `T` from the environment and generates

* `T.nmEnc : T → Term`, the canonical term of a value (a constructor `c f1 .. fn` is `c(F1, .., Fn)`, a
  structure `S` is `s(F1, ..)`, see `Noema.Lang.Class`);
* `T.nmDec : Nat → Term → Except Err T`, its total inverse, fuelled by the size of the term;
* the instance `NmTerm T`.

A field is encoded through its own `NmTerm` instance, except for the cases that need the declaration: the
type itself (recursion; `List T` and `Option T` of it, through auxiliary functions so that Lean accepts
the structural recursion of a nested inductive type), and an identifier type (an abbreviation of `String`
whose name ends in `Id`: `ObjId`, `DefId`, ... written as atoms).  Nothing is written per constructor, so a
constructor added to a derived type is printable and readable as soon as the type is rebuilt (fixture:
`NoemaTests.LangTest`).

Not supported, with a refusal at derivation time: type parameters, mutual inductives, and occurrences of
the type inside other type formers than `List` and `Option`.

This module runs in the Lean elaborator only (it registers a deriving handler); it is the one module of
the language the audit lists among the modules exempt from the `io` rule (`NoemaShell/Audit.lean`).
-/
namespace Noema.Lang.Derive
open Lean Elab Command Meta

/-- How a field is encoded. -/
inductive FieldKind where
  | other | id | self | listSelf | optSelf | listId | optId
  deriving Repr, BEq

/-- An identifier type: an abbreviation of `String` whose name ends in `Id`. -/
def isIdType (env : Environment) (e : Expr) : Bool :=
  match e with
  | .const n [] =>
    match env.find? n with
    | some (.defnInfo d) =>
      d.value.isConstOf ``String && (match n with | .str _ s => s.endsWith "Id" | _ => false)
    | _ => false
  | _ => false

def mentions (ind : Name) (e : Expr) : Bool := (e.find? fun s => s.isConstOf ind).isSome

def classify (env : Environment) (ind : Name) (ty : Expr) : Except String FieldKind :=
  if !mentions ind ty && !(ty.find? (isIdType env)).isSome then .ok .other
  else if ty.isConstOf ind then .ok .self
  else if isIdType env ty then .ok .id
  else if ty.isAppOfArity ``List 1 then
    let x := ty.getAppArgs.getD 0 ty
    if x.isConstOf ind then .ok .listSelf
    else if isIdType env x then .ok .listId
    else if mentions ind x then .error s!"an occurrence of {ind} inside {x} (only List {ind} and Option {ind} are supported)"
    else .ok .other
  else if ty.isAppOfArity ``Option 1 then
    let x := ty.getAppArgs.getD 0 ty
    if x.isConstOf ind then .ok .optSelf
    else if isIdType env x then .ok .optId
    else if mentions ind x then .error s!"an occurrence of {ind} inside {x} (only List {ind} and Option {ind} are supported)"
    else .ok .other
  else if mentions ind ty then .error s!"an occurrence of {ind} inside {ty} (only List {ind} and Option {ind} are supported)"
  else .ok .other

def lowerFirst (s : String) : String :=
  match s.toList with
  | [] => s
  | c :: cs => String.ofList (c.toLower :: cs)

structure CtorInfo where
  /-- the full name of the constructor -/
  name : Name
  /-- the functor it is written with -/
  functor : String
  kinds : Array FieldKind

def root (n : Name) : String := "_root_." ++ n.toString

def L : String := "_root_.Noema.Lang"

def encField (ind : Name) (k : FieldKind) (v : String) : String :=
  match k with
  | .other => s!"({L}.NmTerm.toTerm {v})"
  | .id => s!"({L}.encId {v})"
  | .self => s!"({ind}.nmEnc {v})"
  | .listSelf => s!"({L}.Term.list \{} ({ind}.nmEncList {v}))"
  | .optSelf => s!"({ind}.nmEncOpt {v})"
  | .listId => s!"({L}.encList {L}.encId {v})"
  | .optId => s!"({L}.encOpt {L}.encId {v})"

def decField (ind : Name) (k : FieldKind) (v : String) : String :=
  match k with
  | .other => s!"({L}.NmTerm.ofTerm {v})"
  | .id => s!"({L}.decId {v})"
  | .self => s!"({ind}.nmDec fuel {v})"
  | .listSelf => s!"({L}.decList ({ind}.nmDec fuel) {v})"
  | .optSelf => s!"({L}.decOpt ({ind}.nmDec fuel) {v})"
  | .listId => s!"({L}.decList {L}.decId {v})"
  | .optId => s!"({L}.decOpt {L}.decId {v})"

def vars (pre : String) (n : Nat) : List String := (List.range n).map fun i => s!"{pre}{i + 1}"

def ctorEnc (ind : Name) (c : CtorInfo) : String :=
  let n := c.kinds.size
  let xs := vars "a" n
  let args := (c.kinds.toList.zip xs).map fun (k, x) => encField ind k x
  if n == 0 then s!"  | {root c.name} => {L}.Term.atom \{} \"{c.functor}\""
  else s!"  | {root c.name} {" ".intercalate xs} => {L}.Term.app \{} \"{c.functor}\" [{", ".intercalate args}]"

def ctorDec (ind : Name) (c : CtorInfo) : String :=
  let n := c.kinds.size
  let ts := vars "t" n
  if n == 0 then
    s!"    | {L}.Term.atom _ \"{c.functor}\" => pure {root c.name}\n" ++
    s!"    | {L}.Term.app p \"{c.functor}\" args => {L}.arityErr p \"{c.functor}\" 0 args.length\n"
  else
    let binds := ((c.kinds.toList.zip ts).zip (List.range n)).map fun ((k, t), i) =>
      s!"let a{i + 1} ← {decField ind k t}"
    let body := "do " ++ "; ".intercalate (binds ++ [s!"pure ({root c.name} {" ".intercalate (vars "a" n)})"])
    s!"    | {L}.Term.app _ \"{c.functor}\" [{", ".intercalate ts}] => {body}\n" ++
    s!"    | {L}.Term.app p \"{c.functor}\" args => {L}.arityErr p \"{c.functor}\" {n} args.length\n" ++
    s!"    | {L}.Term.atom p \"{c.functor}\" => {L}.arityErr p \"{c.functor}\" {n} 0\n"

def elabSource (src : String) : CommandElabM Unit := do
  match Parser.runParserCategory (← getEnv) `command src "<deriving NmTerm>" with
  | .ok stx => elabCommand stx
  | .error e => throwError "deriving NmTerm: the generated source does not parse: {e}\n{src}"

def deriveOne (ind : Name) : CommandElabM Unit := do
  let env ← getEnv
  let indVal ← getConstInfoInduct ind
  if indVal.numParams != 0 then throwError "deriving NmTerm: {ind} has type parameters (not supported)"
  if indVal.all.length != 1 then throwError "deriving NmTerm: {ind} is mutual (not supported)"
  if indVal.numIndices != 0 then throwError "deriving NmTerm: {ind} is an indexed family (not supported)"
  let isStruct := isStructure env ind
  let mut ctors : Array CtorInfo := #[]
  for cn in indVal.ctors do
    let ci ← getConstInfoCtor cn
    let kinds ← liftTermElabM <| forallTelescope ci.type fun xs _ => do
      let mut ks : Array FieldKind := #[]
      for x in xs do
        let ty ← instantiateMVars (← inferType x)
        match classify env ind ty with
        | .ok k => ks := ks.push k
        | .error e => throwError "deriving NmTerm: constructor {cn}: {e}"
      return ks
    let functor := lowerFirst (if isStruct then (match ind with | .str _ s => s | _ => "mk") else
      (match cn with | .str _ s => s | _ => "mk"))
    unless bareAtom functor do throwError "deriving NmTerm: {cn} is not writable as a bare atom ({functor})"
    if ctors.any (·.functor == functor) then throwError "deriving NmTerm: two constructors of {ind} are both written {functor}"
    ctors := ctors.push { name := cn, functor, kinds }
  let nested := ctors.any fun c => c.kinds.any fun k => k == .listSelf || k == .optSelf
  let i := root ind
  let encArms := "\n".intercalate (ctors.toList.map (ctorEnc ind))
  let needList := ctors.any fun c => c.kinds.any fun k => k == .listSelf
  let needOpt := ctors.any fun c => c.kinds.any fun k => k == .optSelf
  let encMain := s!"def {i}.nmEnc : {i} → {L}.Term\n{encArms}\n"
  let encAux :=
    (if needList then s!"def {i}.nmEncList : List {i} → List {L}.Term\n  | [] => []\n  | x :: xs => {ind}.nmEnc x :: {ind}.nmEncList xs\n" else "") ++
    (if needOpt then s!"def {i}.nmEncOpt : Option {i} → {L}.Term\n  | none => {L}.Term.atom \{} \"none\"\n  | some x => {L}.Term.app \{} \"some\" [{ind}.nmEnc x]\n" else "")
  if nested then elabSource ("mutual\n" ++ encMain ++ encAux ++ "end\n")
  else elabSource encMain
  let names := ", ".intercalate (ctors.toList.map fun c => s!"\"{c.functor}\"")
  let decArms := "".intercalate (ctors.toList.map (ctorDec ind))
  let dec :=
    s!"def {i}.nmDec : Nat → {L}.Term → Except {L}.Err {i}\n" ++
    s!"  | 0, t => Except.error ⟨t.pos, \"term nested too deeply\"⟩\n" ++
    s!"  | fuel + 1, t =>\n    match t with\n{decArms}    | t => {L}.unknownCtor \"{ind}\" [{names}] t\n"
  elabSource dec
  elabSource s!"instance : {L}.NmTerm {i} := ⟨{i}.nmEnc, fun t => {i}.nmDec ({L}.Term.size t) t⟩\n"

def deriveNmTerm (declNames : Array Name) : CommandElabM Bool := do
  for n in declNames do deriveOne n
  return true

initialize registerDerivingHandler ``NmTerm deriveNmTerm

end Noema.Lang.Derive
