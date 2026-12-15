import Noema.Query.Model
/-!
# Derived facts: the stored output of the extractor rules (NM-22)

`noema-query derive` evaluates every rule file of a snapshot and commits what their exported heads give, apart from the
facts of the link steps (`q.Fact`), so the rules never read their own output (`docs/design/extractors-as-rules.md`).

```
q.Derived = Edge    (rel src dst how ruleset site file : str) (sl sc el ec : int) (how : str)
          | Unknown (rel src hint reason ruleset site file : str) (sl sc el ec : int) (how : str)
q.Rule    = Rule (path text : str)                                  -- q.rule:<sha256 of the text>
q.Derivation = Derivation (ruleset input : str) (rows : int) (digest : str)   -- q.derivation
```

* `how` of a derived row is its provenance, `rule:<file>:<line>@<object id of the rule file>`; it is the last field
  of both forms, so a near miss names its rule too.
* `ruleset` is the rule set's id (`q.ruleset:<sha256>` over the sorted paths and object ids of the rule files), kept
  beside the snapshot's own id rather than in it (decision 2 of `docs/design/csharp-parity.md`): editing a rule gives a
  new derivation of the same snapshot.
* `q.Derivation` records the last run: the rule set, the id of the inputs it read (`input`), the number of rows and the
  SHA-256 of their sorted text, so two runs over one snapshot can be compared byte for byte.

Pure.
-/
namespace Noema.Query
open Noema Noema.Layer1

def tDerived : TypeId := "q.Derived"
def tRule : TypeId := "q.Rule"
def tDerivation : TypeId := "q.Derivation"

def derivedTypeObjects : List (ObjId × SemObject) :=
  let row := [.str, .str, .str, .str, .str, .str, .str, .int, .int, .int, .int, .str]
  [(tDerived, .type ⟨0, [⟨"Edge", row⟩, ⟨"Unknown", row⟩]⟩),
   (tRule, .type ⟨0, [⟨"Rule", [.str, .str]⟩]⟩),
   (tDerivation, .type ⟨0, [⟨"Derivation", [.str, .str, .int, .str]⟩]⟩)]

/-- A derived row: a fact as `q.Fact` has it, the rule that gave it and the rule set. -/
structure DFact where
  fact : Fact
  ruleset : String
  how : String
  deriving Repr, Inhabited, BEq

def DFact.toD (d : DFact) : DataVal :=
  match d.fact with
  | .edge rel src dst how a =>
    .con tDerived 0 [strD rel, strD src, strD dst, strD how, strD d.ruleset, strD a.site, strD a.file,
      natD a.sl, natD a.sc, natD a.el, natD a.ec, strD d.how]
  | .unknown rel src hint reason a =>
    .con tDerived 1 [strD rel, strD src, strD hint, strD reason, strD d.ruleset, strD a.site, strD a.file,
      natD a.sl, natD a.sc, natD a.el, natD a.ec, strD d.how]

def DFact.ofD : DataVal → Option DFact
  | .con t k [r, s, x, y, rs, si, f, sl, sc, el, ec, h] =>
    if t != tDerived then none else do
      let a : Site := ⟨← strOf? si, ← strOf? f, ← natOf? sl, ← natOf? sc, ← natOf? el, ← natOf? ec⟩
      let ruleset ← strOf? rs
      let how ← strOf? h
      match k with
      | 0 => some ⟨.edge (← strOf? r) (← strOf? s) (← strOf? x) (← strOf? y) a, ruleset, how⟩
      | 1 => some ⟨.unknown (← strOf? r) (← strOf? s) (← strOf? x) (← strOf? y) a, ruleset, how⟩
      | _ => none
  | _ => none

/-- The object id: the fact's own id and the rule that gave it, so two rules giving one fact are two rows. -/
def DFact.id (d : DFact) : ObjId := "q.derived:" ++ d.fact.id ++ "|" ++ d.how

def DFact.object (d : DFact) : ObjId × SemObject := (d.id, .value ⟨.adt tDerived [], d.toD⟩)

/-- One line of text per derived row (the fixture and digest form): kind, relation, ends, provenance, place. -/
def DFact.line : DFact → String
  | ⟨.edge rel src dst how a, _, _⟩ => "\t".intercalate ["derived", rel, src, dst, how, a.file ++ ":" ++ toString a.sl]
  | ⟨.unknown rel src hint reason a, _, how⟩ =>
    "\t".intercalate ["derived_unknown", rel, src, hint, reason, how, a.file ++ ":" ++ toString a.sl]

def ruleObjectId (sha : String) : ObjId := "q.rule:" ++ sha

def ruleObject (sha path text : String) : ObjId × SemObject :=
  (ruleObjectId sha, .value ⟨.adt tRule [], .con tRule 0 [strD path, strD text]⟩)

def derivationId : ObjId := "q.derivation"

def derivationObject (ruleset input digest : String) (rows : Nat) : ObjId × SemObject :=
  (derivationId, .value ⟨.adt tDerivation [], .con tDerivation 0 [strD ruleset, strD input, natD rows, strD digest]⟩)

/-- Whether an object belongs to a derivation (and is replaced whole by the next one). -/
def isDerivationObject (id : ObjId) : Bool :=
  id.startsWith "q.derived:" || id.startsWith "q.rule:" || id == derivationId || id.startsWith "q.row:derive:"

#guard (let d : DFact := ⟨.edge "calls" "a" "b" "rule:x.dl:1@q.rule:00" ⟨"syn.file:r:a.ts", "a.ts", 1, 1, 1, 4⟩, "q.ruleset:00", "rule:x.dl:1@q.rule:00"⟩
  DFact.ofD d.toD == some d)

end Noema.Query
