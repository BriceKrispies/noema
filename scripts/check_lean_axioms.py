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
    # Q and R have identical terms in both wrappers. Only the original
    # owner of the imported caller exposes which P it was proved with.
    "AxiomOriginBad": "import Fixture.Untrusted\ntheorem nestedP : True := untrusted.elim\n",
    "AxiomOriginGood": "theorem nestedP : True := True.intro\n",
    "AxiomWrapperBad": (
        "import Fixture.AxiomOriginBad\n"
        "theorem nestedQ : True := nestedP\n"
        "theorem nestedR : True := nestedQ\n"
        "theorem nestedU : True := nestedQ\n"
        "theorem nestedV : True := nestedR\n"
    ),
    "AxiomWrapperGood": (
        "import Fixture.AxiomOriginGood\n"
        "theorem nestedQ : True := nestedP\n"
        "theorem nestedR : True := nestedQ\n"
    ),
    "AxiomNested": (
        "import Fixture.AxiomWrapperBad\nimport Fixture.AxiomWrapperGood\n"
        "theorem nestedDirect : True := nestedQ\n"
        "theorem nestedDirectDeep : True := nestedR\n"
        "theorem nestedVia : True := nestedU\n"
        "theorem nestedViaDeep : True := nestedV\n"
    ),
}


AXIOM_PROBE = r"""
run_meta do
  let knot := `Fixture.AxiomKnot
  let reverse := `Fixture.SharedReverse
  let nested := `Fixture.AxiomNested
  let pool ← LeanElab.ImportPool.load #[{module := knot},{module := reverse},{module := nested}]
  let cyclic ← pool.environment #[{module := knot}]
  for (n,other) in [(`knotX,`knotY),(`knotY,`knotX)] do
    let some (.thmInfo t) := cyclic.find? n (skipRealize := true)
      | throwError "missing cycle fixture {n}"
    unless t.value.getUsedConstants.contains other do throwError "fixture lost cycle edge {n}"
  let check (scope : Environment) (refused clean : Array Name) : CoreM Unit := do
    let batch ← LeanElab.Proof.axiomIndex scope (refused ++ clean)
    let .ok expanded := LeanElab.Proof.auditAxioms scope (clean ++ refused) (includeDependencies := true)
      | throwError "failed expanded audit"
    for n in refused do
      if (LeanElab.Proof.axiomDependencies scope n).toOption.isSome || (batch.find? n).isSome ||
          (expanded.find? n).isSome then
        throwError "accepted circular or changed proof {n}"
    for n in clean do
      unless (LeanElab.Proof.axiomDependencies scope n).toOption == some #[] &&
          batch.find? n == some #[] && expanded.find? n == some #[] do
        throwError "lost independent proof or inductive {n}"
  check cyclic #[`knotX,`knotY,`knotWitness] #[`knotClean,``Nat,``Nat.succ]
  -- Here there is no cycle. rightOnly used a denied realization before
  -- the consumer selected a different, clean proof of sharedDenied.
  let changed ← pool.environment #[{module := reverse}]
  check changed #[`rightOnly,`viaRight] #[`sharedDenied,`sharedReverseAllowed]
  let mixed ← pool.environment #[{module := nested}]
  let record (owner n : Name) : CoreM TheoremVal := do
    let some idx := mixed.getModuleIdx? owner | throwError "missing fixture owner {owner}"
    let some md := mixed.header.moduleData[idx.toNat]? | throwError "missing module {owner}"
    let some (.thmInfo t) := md.constants.find? (·.name == n) | throwError "missing proof {n}"
    return t
  for n in [`nestedQ,`nestedR] do
    let a ← record `Fixture.AxiomWrapperBad n
    let b ← record `Fixture.AxiomWrapperGood n
    unless a == b && a.value.equal b.value && a.type.equal b.type do
      throwError "nested fixture must have identical shared terms {n}"
  check mixed #[`nestedU,`nestedV,`nestedVia,`nestedViaDeep]
    #[`nestedQ,`nestedR,`nestedDirect,`nestedDirectDeep]
"""


def check_axiom_receipts(assumptions):
    knot = assumptions("AxiomKnot")
    assert knot["knotClean"] == [] and "knotWitness" not in knot, knot
    mixed = assumptions("AxiomNested")
    assert mixed["nestedDirect"] == mixed["nestedDirectDeep"] == [], mixed
    assert "nestedVia" not in mixed and "nestedViaDeep" not in mixed, mixed
