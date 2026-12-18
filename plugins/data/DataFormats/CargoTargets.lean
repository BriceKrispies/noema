import DataFormats.CargoRequirements

/-!
# Ordinary package targets (WG-7171)

The caller supplies a complete authenticated inventory of repository-relative
regular paths. Selection concerns source roots, independently of which targets
a Cargo command would build or which features it would activate.
-/
namespace DataFormats.CargoTargets

open CargoRequirements

abbrev Target := CargoRequirements.Target

private def directory (manifest : String) := (manifest.dropEnd "Cargo.toml".length).toString

def defaultLibrary (manifest : String) (p : Plan) : Target :=
  ⟨p.name.replace "-" "_", "lib", directory manifest ++ "src/lib.rs"⟩

def defaultBinary (manifest : String) (p : Plan) : Target :=
  ⟨p.name, "bin", directory manifest ++ "src/main.rs"⟩

private def flat (dir kind file : String) : Option (Option Target) := do
  guard (file.startsWith dir && file.endsWith ".rs")
  let stem := ((file.drop dir.length).dropEnd 3).toString
  guard (named stem)
  return some ⟨stem, kind, file⟩

/-- A supported path is either unrelated to flat discovery or names one
ordinary source root. Reject nested layouts, build scripts, tests, benches
and alternate case spellings of the conventional paths. -/
def discover (manifest file : String) : Option (Option Target) := do
  let dir := directory manifest
  let lower := file.toLower
  let base := dir.toLower
  guard (lower != base ++ "build.rs" && !lower.startsWith (base ++ "tests/") &&
    !lower.startsWith (base ++ "benches/"))
  for relative in ["src/main.rs", "src/lib.rs"] do
    guard (lower != base ++ relative || file == dir ++ relative)
  if lower.startsWith (base ++ "src/bin/") then
    flat (dir ++ "src/bin/") "bin" file
  else if lower.startsWith (base ++ "examples/") then
    flat (dir ++ "examples/") "example" file
  else return none

private def preferred (files : List String) (declared : List Target) (fallback : Target) :=
  if declared = [] ∧ fallback.path ∈ files then [fallback] else declared

private def additional (p : Plan) (t : Target) : Bool :=
  t.kind != "bin" || !(p.binaries.map (·.path)).contains t.path

/-- Explicit binaries own their declared paths even when the inferred stem
differs from the declared name. Other automatic targets are ordered by kind
(binaries before examples) and then by repository-relative path. -/
private def assemble (files : List String) (manifest : String) (p : Plan) : List Target :=
  let extra := files.filterMap fun file =>
    (discover manifest file).join.filter (additional p)
  preferred files p.library.toList (defaultLibrary manifest p) ++
    preferred files p.binaries (defaultBinary manifest p) ++
    extra.mergeSort (fun a b =>
      if a.kind == b.kind then decide (a.path ≤ b.path) else a.kind == "bin")

/-- Membership specification, independent of the traversal and sorting in
assemble. Defaults are conditional on both absence of declarations and
presence of a corresponding regular path. -/
def Selected (files : List String) (manifest : String) (p : Plan) (t : Target) : Prop :=
  (t ∈ p.library.toList ∨
    (p.library.toList = [] ∧ (defaultLibrary manifest p).path ∈ files ∧
      t = defaultLibrary manifest p)) ∨
  (t ∈ p.binaries ∨
    (p.binaries = [] ∧ (defaultBinary manifest p).path ∈ files ∧
      t = defaultBinary manifest p)) ∨
  ∃ f ∈ files, discover manifest f = some (some t) ∧
    (t.kind ≠ "bin" ∨ t.path ∉ p.binaries.map (·.path))

private theorem mem_preferred (files : List String) (declared : List Target)
    (fallback t : Target) :
    t ∈ preferred files declared fallback ↔
      t ∈ declared ∨ (declared = [] ∧ fallback.path ∈ files ∧ t = fallback) := by
  unfold preferred
  split
  · next h => simp [h.1, h.2]
  · next h =>
      constructor
      · exact Or.inl
      · rintro (ht | ⟨hd, hf, _⟩)
        · exact ht
        · exact (h ⟨hd, hf⟩).elim

private theorem mem_assemble (files : List String) (manifest : String) (p : Plan) (t : Target) :
    t ∈ assemble files manifest p ↔ Selected files manifest p t := by
  simp only [assemble, List.mem_append, mem_preferred, List.mem_mergeSort, List.mem_filterMap,
    Option.filter_eq_some_iff, Option.join_eq_some_iff, Selected, or_assoc]
  simp [additional]

/-- Exact spelling and a single entry under ASCII case folding. -/
def UniqueFile (files : List String) (path : String) : Prop :=
  files.filter (fun f => f.toLower == path.toLower) = [path]

private theorem UniqueFile.mem {files : List String} {path : String}
    (h : UniqueFile files path) : path ∈ files := by
  have entry : path ∈ files.filter (fun f => f.toLower == path.toLower) := by
    rw [show files.filter (fun f => f.toLower == path.toLower) = [path] from h]
    exact List.mem_singleton_self _
  exact (List.mem_filter.mp entry).1

instance (files : List String) (path : String) : Decidable (UniqueFile files path) := by
  unfold UniqueFile
  infer_instance

/-- Reject ambiguous names, aliased or missing files, unsupported layouts
and declarations that would silently shadow conventional source roots. -/
def Valid (files : List String) (manifest : String) (p : Plan) (out : List Target) : Prop :=
  UniqueFile files manifest ∧ out ≠ [] ∧ (out.map CargoRequirements.Target.key).Nodup ∧
  (out.map fun t => t.path.toLower).Nodup ∧
  (∀ t ∈ out, UniqueFile files t.path) ∧
  (∀ f ∈ files, (discover manifest f).isSome = true) ∧
  ((defaultLibrary manifest p).path ∈ files →
    (defaultLibrary manifest p).path ∈
      (preferred files p.library.toList (defaultLibrary manifest p)).map (·.path)) ∧
  ((defaultBinary manifest p).path ∈ files →
    (defaultBinary manifest p).path ∈
      (preferred files p.binaries (defaultBinary manifest p)).map (·.path))

private instance (files : List String) (manifest : String) (p : Plan) (out : List Target) :
    Decidable (Valid files manifest p out) := by
  unfold Valid
  infer_instance

def check (files : List String) (manifest : String) (v : Value) : Option (List Target) := do
  let p ← CargoRequirements.read manifest v
  let out := assemble files manifest p
  if Valid files manifest p out then some out else none

theorem check_sound {files : List String} {manifest : String} {v : Value} {out : List Target}
    (h : check files manifest v = some out) :
    ∃ p, CargoRequirements.read manifest v = some p ∧ Valid files manifest p out ∧
      manifest ∈ files ∧ (∀ t ∈ out, t.path ∈ files) ∧
      ∀ t, t ∈ out ↔ Selected files manifest p t := by
  simp only [check, bind, Option.bind_eq_some_iff] at h
  obtain ⟨p, hp, ok⟩ := h
  split at ok
  · next hv =>
      cases ok
      exact ⟨p, hp, hv, hv.1.mem, fun t ht => (hv.2.2.2.2.1 t ht).mem,
        mem_assemble files manifest p⟩
  · contradiction

end DataFormats.CargoTargets
