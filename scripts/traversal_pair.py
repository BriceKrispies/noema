"""Instantiate the traversal proof twice against one frozen Lean contract."""
from pathlib import Path


PAIRED_AXIOMS = [
    "ArrayRefCases.ev_refs",
    *("TermTraversal.Edited." + name for name in (
        "layouts", "reject_substitution", "complete", "linked", "inLargerStore", "verified",
    )),
    "TermTraversal.agreement_of_correct",
    "TraversalPair.original_exact",
    "TraversalPair.changed",
    "TraversalPair.dependencies",
    "TraversalPair.live_agreement",
    "TraversalPair.readback_agreement",
]


def paired_source() -> str:
    """Only the trusted proof template is spliced. Lean decodes both readbacks."""
    template = Path(__file__).with_name("CheckTermTraversal.lean").read_text(encoding="utf8")
    start = "def entries : List (ObjId × SemObject) := extractTerms%"
    end = "end TermTraversal"
    if template.count(start) != 1 or not template.rstrip().endswith(end):
        raise ValueError("unexpected traversal proof template")
    proof = template.split(start)[1].rstrip().removesuffix(end)
    return """import CheckTermTraversal
import ReadbackProgram

namespace TermTraversal.Edited
open Noema Noema.Ingest Noema.Parallel Noema.Ingest.RecursiveCalls
open Traversal (l ap stringVal out cod)

def entries : List (ObjId × SemObject) := readback%""" + proof + """end TermTraversal.Edited

namespace TraversalPair
open Noema TermTraversal

def original : List (ObjId × SemObject) := originalReadback%

theorem original_exact : original = TermTraversal.entries := rfl

-- The only changed object is the term entry point. Its type and calling
-- convention are checked for each revision by the traversal proof.
private def key := target (.term .unitLit)

set_option maxHeartbeats 1000000 in
theorem changed : original.lookup key ≠ Edited.entries.lookup key := by decide +kernel

theorem dependencies :
    original.filter (fun row => row.1 != key) =
    Edited.entries.filter (fun row => row.1 != key) := rfl

theorem live_agreement (before after : Snapshot)
    (oldLive : ∀ row ∈ original, before.get? row.1 = some row.2)
    (newLive : ∀ row ∈ Edited.entries, after.get? row.1 = some row.2)
    (i : Input) : Agreement before.toProgram after.toProgram i :=
  agreement_of_correct (TermTraversal.inLargerStore before (original_exact ▸ oldLive) i)
    (Edited.inLargerStore after newLive i)

theorem readback_agreement (i : Input) :
    Agreement (Snapshot.ofList original).toProgram (Snapshot.ofList Edited.entries).toProgram i := by
  rw [original_exact]
  exact agreement_of_correct (TermTraversal.verified i) (Edited.verified i)

#print axioms TermTraversal.agreement_of_correct
#print axioms original_exact
#print axioms changed
#print axioms dependencies
#print axioms live_agreement
#print axioms readback_agreement
end TraversalPair
"""
