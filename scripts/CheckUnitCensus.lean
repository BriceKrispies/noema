import Noema.Ingest.UnitCensus

open Noema Noema.Ingest.FormalCoverage Noema.Ingest.FormalCoverage.Census

private def pins : Pins := ⟨"root","tools","imports","env","target","obs","models","checker","assumptions"⟩

private def occ (name role : String) (n : Nat) : Occurrence :=
  ⟨name, role, n, ⟨"file", .unsupported, "role", "same-object", []⟩⟩

private def mkRun (s : Scope) : Replayed :=
  let rows := s.required.map fun o =>
    (o.key s.configuration, Graph.Binding.mk o.claim.objectId
      ⟨o.claim.owner, o.claim.statement, .unsupported, []⟩ [])
  ⟨s.configuration, ⟨s.pins, Snapshot.empty, OMap.empty, rows⟩, []⟩

private def left : Scope :=
  ⟨"p", pins, [occ "a" "c" 0, occ "a" "c" 1, occ "a" "w" 0, occ "b" "w" 0]⟩
private def right : Scope := ⟨"q", pins, [occ "a" "c" 0, occ "c" "w" 0]⟩
private def both := [left, right]
private def runs := [mkRun left, mkRun right]

-- The same object may occur twice in calls and once as a writer.
-- A matching inventory gives no credit without live evidence.
#guard summarize both runs = some
  ⟨[⟨"p", ["a","b"], []⟩, ⟨"q", ["a","c"], []⟩], ["a","b","c"], ["a"]⟩
#guard (summarize [] []).isNone
#guard (summarize both runs.reverse).isNone
#guard (summarize both (runs.take 1)).isNone
#guard (summarize [left,left] [mkRun left,mkRun left]).isNone
#guard (summarize both [mkRun {left with required := left.required.tail}, mkRun right]).isNone
#guard (summarize both [mkRun left, mkRun {right with required := right.required.take 1}]).isNone
#guard (summarize both [mkRun left, mkRun {right with pins := {pins with target := "other"}}]).isNone
private def duplicate : Scope := ⟨"d", pins, [occ "a" "c" 0, occ "a" "c" 0]⟩
#guard (summarize [duplicate] [mkRun duplicate]).isNone
private def mutate (f : Obligation → Obligation) : Scope :=
  {left with required := left.required.map fun o => {o with claim := f o.claim}}
#guard (summarize both [mkRun (mutate fun o => {o with objectId := "other"}), mkRun right]).isNone
#guard (summarize both [mkRun (mutate fun o => {o with owner := "external"}), mkRun right]).isNone
#guard (summarize [mutate fun o => {o with deps := ["new"]}, right] runs).isNone
