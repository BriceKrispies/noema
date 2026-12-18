"""Shared-proof controls for the compiled Lean ingestion fixture."""

# Each branch is well-founded in isolation. Private import order Y, X,
# FromX, FromY replaces both proofs, leaving a cycle with no axiom edge.
AXIOM_FIXTURES = {
    "AxiomSeedY": "import Fixture.Untrusted\ntheorem knotY : False := untrusted\n",
    "AxiomSeedX": "import Fixture.Untrusted\ntheorem knotX : False := untrusted\n",
    "AxiomFromX": "import Fixture.AxiomSeedX\ntheorem knotY : False := knotX\n",
    "AxiomFromY": "import Fixture.AxiomSeedY\ntheorem knotX : False := knotY\n",
    "AxiomKnot": (
        "import Fixture.AxiomSeedY\nimport Fixture.AxiomFromX\nimport Fixture.AxiomFromY\n"
        "theorem knotWitness : False := knotX\n"
        "theorem knotClean : True := True.intro\n"
    ),
}


AXIOM_PROBE = r"""
run_meta do
  let knot := `Fixture.AxiomKnot
  let reverse := `Fixture.SharedReverse
  let pool ← LeanElab.ImportPool.load #[{module := knot},{module := reverse}]
  let cyclic ← pool.environment #[{module := knot}]
  for (n,other) in [(`knotX,`knotY),(`knotY,`knotX)] do
    let some (.thmInfo t) := cyclic.find? n (skipRealize := true)
      | throwError "missing cycle fixture {n}"
    unless t.value.getUsedConstants.contains other do throwError "fixture lost cycle edge {n}"
  let check (scope : Environment) (refused clean : Array Name) : CoreM Unit := do
    let batch ← LeanElab.Proof.axiomIndex scope (refused ++ clean)
    for n in refused do
      if (LeanElab.Proof.axiomDependencies scope n).toOption.isSome || (batch.find? n).isSome then
        throwError "accepted circular or changed proof {n}"
    for n in clean do
      unless (LeanElab.Proof.axiomDependencies scope n).toOption == some #[] &&
          batch.find? n == some #[] do throwError "lost independent proof or inductive {n}"
  check cyclic #[`knotX,`knotY,`knotWitness] #[`knotClean,``Nat,``Nat.succ]
  -- Here there is no cycle. rightOnly used a denied realization before
  -- the consumer selected a different, clean proof of sharedDenied.
  let changed ← pool.environment #[{module := reverse}]
  check changed #[`rightOnly,`viaRight] #[`sharedDenied,`sharedReverseAllowed]
"""


def check_axiom_receipts(assumptions):
    knot = assumptions("AxiomKnot")
    assert knot["knotClean"] == [] and "knotWitness" not in knot, knot
