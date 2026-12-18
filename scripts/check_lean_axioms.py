"""Shared-proof controls for the compiled Lean ingestion fixture."""

# Each branch is well-founded in isolation. Private import order Y, X,
# FromX, FromY replaces both proofs, leaving a cycle with no axiom edge.
AXIOM_FIXTURES = {
    "AxiomMixedClaim": "axiom mixedFact : True\n",
    "AxiomMixedProof": "theorem mixedFact : True := True.intro\n",
    "AxiomMixed": (
        "import Fixture.AxiomMixedClaim\nimport Fixture.AxiomMixedProof\n"
        "theorem mixedUser : True := mixedFact\n"
        "theorem mixedClean : True := True.intro\n"
    ),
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
  let collision := `Fixture.AxiomMixed
  let pool ← LeanElab.ImportPool.load
    #[{module := knot},{module := reverse},{module := nested},{module := collision}]
  let cyclic ← pool.scopedEnvironment #[{module := knot}]
  for (n,other) in [(`knotX,`knotY),(`knotY,`knotX)] do
    let some (.thmInfo t) := cyclic.env.find? n (skipRealize := true)
      | throwError "missing cycle fixture {n}"
    unless t.value.getUsedConstants.contains other do throwError "fixture lost cycle edge {n}"
  let check (indexed : LeanElab.ImportPool.Scope) (refused clean : Array Name) : CoreM Unit := do
    let scope := indexed.env
    unless (indexed.records? {}).isSome do throwError "missing scoped owner index"
    let batch ← LeanElab.Proof.axiomIndex scope (refused ++ clean)
    let .ok expanded := LeanElab.Proof.auditAxioms scope (clean ++ refused) (includeDependencies := true)
      | throwError "failed expanded audit"
    let .ok fast := LeanElab.Proof.auditScope indexed (refused ++ clean)
      | throwError "failed indexed audit"
    let .ok allFast := LeanElab.Proof.auditScope indexed (clean ++ refused) (includeDependencies := true)
      | throwError "failed indexed dependency audit"
    unless fast.toList == batch.toList && allFast.toList == expanded.toList do
      throwError "indexed proof audit differs from full private tables"
    if (LeanElab.Proof.auditScope indexed #[`absentFixtureRoot]).toOption.isSome then
      throwError "accepted absent indexed root"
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
  let changed ← pool.scopedEnvironment #[{module := reverse}]
  check changed #[`rightOnly,`viaRight] #[`sharedDenied,`sharedReverseAllowed]
  let mixed ← pool.scopedEnvironment #[{module := nested}]
  let record (owner n : Name) : CoreM TheoremVal := do
    let some idx := mixed.env.getModuleIdx? owner | throwError "missing fixture owner {owner}"
    let some md := mixed.env.header.moduleData[idx.toNat]? | throwError "missing module {owner}"
    let some (.thmInfo t) := md.constants.find? (·.name == n) | throwError "missing proof {n}"
    return t
  for n in [`nestedQ,`nestedR] do
    let a ← record `Fixture.AxiomWrapperBad n
    let b ← record `Fixture.AxiomWrapperGood n
    unless a == b && a.value.equal b.value && a.type.equal b.type do
      throwError "nested fixture must have identical shared terms {n}"
    -- Duplicate slots in an earlier owner can sort differently in the
    -- index and reference scans. Even identical terms must be refused.
    let first := (1, ConstantInfo.thmInfo a)
    let last := (2, ConstantInfo.thmInfo b)
    unless LeanElab.Proof.validTheoremOwners [last,first] &&
        !LeanElab.Proof.validTheoremOwners [last,first,first] &&
        !LeanElab.Proof.validTheoremOwners [last,last,first] &&
        !LeanElab.Proof.validTheoremOwners [first,last] do
      throwError "accepted ambiguous theorem owner order {n}"
  check mixed #[`nestedU,`nestedV,`nestedVia,`nestedViaDeep]
    #[`nestedQ,`nestedR,`nestedDirect,`nestedDirectDeep]
  let ambiguous ← pool.scopedEnvironment #[{module := collision}]
  let some (.thmInfo _) := ambiguous.env.find? `mixedFact | throwError "missing mixed theorem"
  check ambiguous #[`mixedFact,`mixedUser] #[`mixedClean]
  -- The pool visited the bad wrapper before the good one. Reverse these
  -- roots, and verify the newly selected bad proof still reports its axiom.
  let swapped ← pool.scopedEnvironment #[{module := `Fixture.AxiomWrapperGood},
    {module := `Fixture.AxiomWrapperBad}]
  let .ok facts := LeanElab.Proof.auditScope swapped #[`nestedQ]
    | throwError "reordered owner lookup failed"
  unless facts.find? `nestedQ == some #[`untrusted] &&
      (LeanElab.Proof.axiomDependencies swapped.env `nestedQ).toOption == some #[`untrusted] do
    throwError "used pool order instead of the exact consumer order"
  -- Share successful loads only within one exact module header. Replay
  -- adds locals, which never acquire owners from other pooled modules.
  let some idx := mixed.env.getModuleIdx? nested | throwError "missing nested module"
  let some md := mixed.env.header.moduleData[idx.toNat]? | throwError "missing nested data"
  let count ← IO.mkRef 0
  let counted := {pool with scopedEnvironment := fun imports => do
    count.modify (· + 1)
    if (← count.get) == 1 then throw (IO.userError "deliberate load failure")
    pool.scopedEnvironment imports}
  let load ← counted.moduleLoader md.imports
  let refuse (fetch : Array Import → IO LeanElab.ImportPool.Scope) (imports : Array Import) : CoreM Unit := do
    let accepted ← try
        discard <| fetch imports
        pure true
      catch _ => pure false
    if accepted then throwError "accepted invalid module load"
  let stale := {pool with scopedEnvironment := fun _ => pure changed}
  refuse (← stale.moduleLoader md.imports) md.imports
  refuse load md.imports
  let base ← load md.imports
  discard <| load md.imports
  let some first := md.imports[0]? | throwError "no nested imports"
  refuse load md.imports.reverse
  refuse load (md.imports.drop 1)
  for altered in [{first with isMeta := !first.isMeta}, {first with importAll := !first.importAll},
                  {first with isExported := !first.isExported}, {first with module := knot}] do
    refuse load (md.imports.set! 0 altered)
  unless (← count.get) == 2 do throwError "reloaded or cached failed module imports"
  let localDecls := md.constants.foldl (fun rows c => rows.insert c.name c)
    ({} : Std.HashMap Name ConstantInfo)
  let checked ← base.replay localDecls
  check checked #[`nestedVia,`nestedViaDeep] #[`nestedDirect,`nestedDirectDeep]
"""


def check_axiom_receipts(assumptions):
    collision = assumptions("AxiomMixed")
    assert collision["mixedClean"] == [] and "mixedUser" not in collision, collision
    knot = assumptions("AxiomKnot")
    assert knot["knotClean"] == [] and "knotWitness" not in knot, knot
    mixed = assumptions("AxiomNested")
    assert mixed["nestedDirect"] == mixed["nestedDirectDeep"] == [], mixed
    assert "nestedVia" not in mixed and "nestedViaDeep" not in mixed, mixed
