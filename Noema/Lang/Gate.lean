import Noema.Lang.PrintObj
import Noema.Query.Datalog.Eval
import Noema.Api.Json
/-!
# The Noema language: the spec vocabulary, gates and the hole check (WG-6694)

The spec's ids are atoms that map to the WG-6671 object ids (`Noema.Lang.Elab`): `AC-RAS-020.4` is the spec record
`eid.spec.ac-ras-020.4` and, as a claim, the `prop` object `eid.claim.ac-ras-020.4`; `cmd:sprite.create` is the
object `eid.cmd.sprite.create`.  The link notes are `T#kind` notes whose text is the canonical clause of a fixed
schema (`satisfies`, `verifies`, `gate`, `surface`, `assumes`, `emit`, `doc`, `refused`); a note's target is a real
dependency edge.

**Gate enforcement (decision D7).**  `requiredProps` is a per-transaction field of the kernel; nothing stores it
on a definition.  So the front end computes it: for every definition the transaction writes, the `gate` note lists
tests, each test's `verifies` note lists ACs, and the transaction requires the claim `prop` of each of those ACs
(`requiredPropsOf`).  An AC without a claim, or a gating test that verifies nothing, is *unresolved*: the commit is
refused.  A bug here fails open, so the same facts are also read by a Datalog audit over the whole store
(`auditStore`), which lists every gated command with its ACs and status and the ACs the spec's `Gating` field
requires that the authored gate misses; the tool checks that the two agree.

**Holes.**  `reachableHoles` is the check the emitters call: a root is not emittable while a definition reachable
from it holds a `fail ty "hole:.."` (or a `refused:` body).
-/
namespace Noema.Lang
open Noema Noema.Query.Datalog

/-- The ids of a list note `kind([a, b])`. -/
def listOf (kind text : String) : List String :=
  match parseClauses (text ++ ".") with
  | .ok #[.app _ k [.list _ xs]] =>
    if k == kind then xs.filterMap (fun x => match x with | .atom _ s => some s | _ => none) else []
  | _ => []

/-- The code of a `refused(code, "why")` note. -/
def refusalOf (text : String) : Option (String × String) :=
  match parseClauses (text ++ ".") with
  | .ok #[.app _ "refused" [.atom _ c, .str _ w]] => some (c, w)
  | _ => none

/-- One gated AC of one definition. -/
structure GateRow where
  def_ : String
  test : String
  ac : String
  claim : String
  status : String
  deriving Repr

def kindOfNote (id : String) : String := (id.splitOn "#").getLast?.getD ""

/-- The status of a claim, from the objects. -/
def claimStatus (s : Snapshot) (claim : String) (evidenced : Std.HashSet String) : String :=
  match s.get? claim with
  | some (.prop _) =>
    if (s.get? (claim ++ "#holes")).isSome then "hole"
    else if evidenced.contains claim then "evidenced" else "claimed"
  | _ => "unresolved"

def evidencedClaims (s : Snapshot) : Std.HashSet String :=
  s.entries.foldl (fun acc (_, o) => match o with
    | .evidence e => if e.prop.startsWith "eid.claim." then acc.insert e.prop else acc
    | _ => acc) {}

/-- Gates of the given definitions, read from `s` (the snapshot the transaction would produce): the rows, and the
gating tests that verify nothing. -/
def gateRows (s : Snapshot) (defs : List String) : List GateRow × List (String × String) :=
  let ev := evidencedClaims s
  defs.foldl (fun (rows, bad) d =>
    match s.get? (d ++ "#gate") with
    | some (.note _ text) =>
      (listOf "gate" text).foldl (fun (rows, bad) t =>
        let acs := match s.get? (t ++ "#verifies") with
          | some (.note _ vt) => listOf "verifies" vt
          | _ => []
        if acs.isEmpty then (rows, bad ++ [(d, t)])
        else (rows ++ acs.map (fun a =>
          let c := claimOfSpecNote a
          { def_ := d, test := t, ac := a, claim := c, status := claimStatus s c ev }), bad)) (rows, bad)
    | _ => (rows, bad)) ([], [])

/-- The result of computing a transaction's gates. -/
structure Gates where
  rows : List GateRow
  unverified : List (String × String)
  required : List String

/-- `requiredProps`: the claims of the ACs the gating tests of every written definition verify, sorted and
without duplicates. -/
def requiredPropsOf (s : Snapshot) (defs : List String) : Gates :=
  let (rows, bad) := gateRows s defs
  { rows, unverified := bad, required := ((rows.map (·.claim)).toArray.qsort (· < ·)).toList.eraseDups }

def Gates.problems (g : Gates) : List String :=
  (g.unverified.map fun (d, t) => s!"{d}: the gating test {t} has no `verifies` note, so no AC is gated by it") ++
  (g.rows.filter (·.status == "unresolved")).map fun r =>
    s!"{r.def_}: gated by {r.test} on {r.ac}, which has no claim ({r.claim} is not a prop)"

/-! ## Holes -/

mutual
/-- The holes and refusals in a body. -/
def holeMsgs : Expr → List String
  | .fail _ m => if m.startsWith "hole:" || m.startsWith "refused:" then [m] else []
  | .fn _ _ _ b => holeMsgs b
  | .app f a => holeMsgs f ++ holeMsgs a
  | .letE v b => holeMsgs v ++ holeMsgs b
  | .con _ _ _ args => holeMsgsL args
  | .case s alts => holeMsgs s ++ holeMsgsL alts
  | .prim _ args => holeMsgsL args
  | .ite c t e => holeMsgs c ++ holeMsgs t ++ holeMsgs e
  | .perform _ a => holeMsgs a
  | .var _ | .lit _ | .ref .. => []
def holeMsgsL : List Expr → List String
  | [] => []
  | e :: es => holeMsgs e ++ holeMsgsL es
end

/-- The holes and refusals reachable from the roots through definitions: `(definition, messages)`.  An emitter
calls this before emitting a root and refuses when the list is not empty.  A root or dependency that is not in
the snapshot is reported as `(id, ["missing:" ++ id])`: there is nothing to emit for it. -/
def reachableHoles (s : Snapshot) (roots : List String) : List (String × List String) := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut todo := roots
  let mut out : Array (String × List String) := #[]
  -- the members of an entity declaration that are not its derivation (WG-6797): emission refuses them like holes
  let stale := staleEntities s
  -- each step pops one id; an object pushes its dependencies once, when it is first visited, so the pops are at
  -- most the roots plus every dependency edge of the snapshot, and the walk always ends before the fuel does
  let fuel := roots.length + s.entries.foldl (fun n (_, o) => n + o.deps.length) 0 + 1
  for _ in [0:fuel] do
    match todo with
    | [] => break
    | x :: rest =>
      todo := rest
      if seen.contains x then continue
      seen := seen.insert x
      match s.get? x with
      | some o =>
        match o with
        | .defn d =>
          let ms := holeMsgs d.body ++ (stale.filter (·.1 == x)).map (·.2)
          if !ms.isEmpty then out := out.push (x, ms)
        | _ => pure ()
        todo := o.deps.filter (fun d => !seen.contains d) ++ todo
      | none => out := out.push (x, ["missing:" ++ x])
  return out.toList

/-! ## The Datalog audit of the whole store -/

def sv (s : String) : Val := .str s

def reqOfAc (ac : String) : String :=
  -- eid.spec.ac-ase-498.1  ->  eid.spec.req-ase-498
  let rest := String.ofList (ac.toList.drop "eid.spec.ac-".length)
  let base := match rest.splitOn "." with
    | [] => rest
    | parts => ".".intercalate (parts.take (parts.length - 1))
  "eid.spec.req-" ++ base

def splitComma (s : String) : List String :=
  ((s.splitOn ",").map String.trimAscii).map (·.toString) |>.filter (· != "")

def jsonField (text field : String) : Option String :=
  match Json.parse text with
  | .ok j => (j.get? "fields").bind (·.get? field) |>.bind (·.getStr?)
  | .error _ => none

/-- The base relations of a snapshot. -/
def auditBase (s : Snapshot) : List (String × Rel) := Id.run do
  let mut gate : Array Tuple := #[]
  let mut verifies : Array Tuple := #[]
  let mut claim : Array Tuple := #[]
  let mut hole : Array Tuple := #[]
  let mut evidence : Array Tuple := #[]
  let mut refused : Array Tuple := #[]
  let mut implSpec : Array Tuple := #[]
  let mut specGating : Array Tuple := #[]
  let mut reqAc : Array Tuple := #[]
  let mut specVerifies : Array Tuple := #[]
  for (id, o) in s.entries do
    match o with
    | .note target text =>
      if id.endsWith "#gate" then
        for t in listOf "gate" text do gate := gate.push [sv target, sv t]
        -- the spec record of this command, for the Gating comparison
        match implTokOfId target with
        | some spec => implSpec := implSpec.push [sv target, sv spec]
        | none => pure ()
      else if id.endsWith "#verifies" then
        for a in listOf "verifies" text do verifies := verifies.push [sv target, sv a]
      else if id.endsWith "#holes" && target.startsWith "eid.claim." then
        hole := hole.push [sv (specOfClaim target)]
      else if id.endsWith "#refused" then
        match refusalOf text with
        | some (c, _) => refused := refused.push [sv target, sv c]
        | none => pure ()
      else if id.startsWith "eid.spec.cmd." && !id.contains '#' then
        match jsonField text "Gating" with
        | some g => for r in splitComma g do specGating := specGating.push [sv id, sv ("eid.spec." ++ slugOf r)]
        | none => pure ()
      else if id.startsWith "eid.spec.test-" && !id.contains '#' then
        match jsonField text "Verifies" with
        | some v => for a in splitComma v do specVerifies := specVerifies.push [sv id, sv ("eid.spec." ++ slugOf a)]
        | none => pure ()
    | .prop _ =>
      if id.startsWith "eid.claim." then claim := claim.push [sv (specOfClaim id)]
    | .evidence e =>
      if e.prop.startsWith "eid.claim." then evidence := evidence.push [sv (specOfClaim e.prop)]
    | _ => pure ()
    if id.startsWith "eid.spec.ac-" && !id.contains '#' then reqAc := reqAc.push [sv (reqOfAc id), sv id]
  return [("gate", gate), ("verifies", verifies), ("claim", claim), ("hole", hole), ("evidence", evidence),
    ("refused", refused), ("impl_spec", implSpec), ("spec_gating", specGating), ("req_ac", reqAc),
    ("spec_verifies", specVerifies)]
where
  specOfClaim (c : String) : String := "eid.spec." ++ String.ofList (c.toList.drop "eid.claim.".length)
  implTokOfId (id : String) : Option String :=
    match id.splitOn "." with
    | "eid" :: kind :: rest => if specKinds.contains kind then some ("eid.spec." ++ slugOf (kind ++ ":" ++ ".".intercalate rest)) else none
    | _ => none

def auditProgram : String := "
tested(T) :- verifies(T, _).
gated(D, A) :- gate(D, T), verifies(T, A).
unverified(D, T) :- gate(D, T), !tested(T).
st(D, A, \"unresolved\") :- gated(D, A), !claim(A).
st(D, A, \"hole\") :- gated(D, A), claim(A), hole(A).
st(D, A, \"evidenced\") :- gated(D, A), claim(A), !hole(A), evidence(A).
st(D, A, \"claimed\") :- gated(D, A), claim(A), !hole(A), !evidence(A).
spec_required(D, A) :- impl_spec(D, S), spec_gating(S, R), req_ac(R, A).
missed(D, A) :- gate(D, _), spec_required(D, A), !gated(D, A).
? st(D, A, S).
? unverified(D, T).
? missed(D, A).
"

/-- The audit: every gated definition with its ACs and their status, the gating tests that verify nothing, and the
ACs the spec's `Gating` field requires of a gated definition that its authored gate does not reach. -/
structure Audit where
  rows : List (String × String × String)
  unverified : List (String × String)
  missed : List (String × String)
  /-- The members of entity declarations that are not their derivation (WG-6797): `(member, why)`. -/
  stale : List (String × String) := []

def auditStore (s : Snapshot) : Except String Audit := do
  let prog ← Noema.Query.Datalog.parse auditProgram
  let d ← evaluate (auditBase s) prog
  let ans := prog.queries.map (answer d)
  let two (t : Tuple) : Option (String × String) := match t with | [a, b] => some (a.show, b.show) | _ => none
  let three (t : Tuple) : Option (String × String × String) := match t with | [a, b, c] => some (a.show, b.show, c.show) | _ => none
  match ans with
  | [a, b, c] => return { rows := a.filterMap three, unverified := b.filterMap two, missed := c.filterMap two,
                           stale := staleEntities s }
  | _ => throw "the audit program has three queries"

end Noema.Lang
