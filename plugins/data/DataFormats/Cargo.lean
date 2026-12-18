import DataFormats.Value

/-!
# Local Cargo library selection (WG-7171)

Interpret a selected family of ordinary libraries against a repository's
regular-file inventory and one enclosing lock. Every selected dependency
must be another family member. Unrelated rows of the lock may describe
registry packages or the enclosing application. This is a statement about
the typed input documents and their local links, independent of compilation.
-/
namespace DataFormats.Cargo

structure Dependency where
  name : String
  path : String
  manifest : String
  deriving DecidableEq

structure Package where
  manifest : String
  name : String
  version : String
  edition : String
  libraryPath : String
  library : String
  dependencies : List Dependency
  deriving DecidableEq

structure Locked where
  name : String
  version : String
  source : Option String
  dependencies : List String
  deriving DecidableEq

private abbrev Fields := List (String × Value)

/-- Only string keys, with no shadowing. Each consumer whitelists its fields. -/
private def table (v : Value) : Option Fields := do
  let .obj pairs := v | none
  let fields ← pairs.mapM fun (k, v) => do
    let .str s := k | none
    return (s, v)
  guard (fields.map Prod.fst).Nodup
  return fields

private def fields (v : Value) (allowed : List String) : Option Fields := do
  let fs ← table v
  guard (fs.all fun (k, _) => allowed.contains k)
  return fs

private def string (v : Value) : Option String := do
  let .str s := v | none
  guard (!s.isEmpty)
  return s

private def nameChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '-'

private def validName (s : String) : Bool :=
  s.toList.head?.any (fun c => c.isAlpha || c == '_') && s != "_" && s.toList.all nameChar

private def versionPart (s : String) : Bool :=
  s.length ≤ 20 && s.toNat?.any (fun n => n < 2^64 && toString n == s)

private def validVersion (s : String) : Bool :=
  match s.splitOn "." with
  | [x, y, z] => versionPart x && versionPart y && versionPart z
  | _ => false

private def component (s : String) : Bool :=
  !s.isEmpty && !s.endsWith "." && s.toList.all (fun c => nameChar c || c == '.')

/-- Directory components, innermost first. No absolute paths, separators
inside components, empty segments or alternate spellings of the base. -/
private def base (manifest : String) : Option (List String) := do
  let "Cargo.toml" :: dirs := (manifest.splitOn "/").reverse | none
  guard (dirs.all component)
  return dirs

/-- Resolve using a stack of directory components. A parent at the
repository root fails instead of clamping or escaping the repository. -/
def resolve (manifest relative : String) : Option String := do
  let start ← base manifest
  let result ← (relative.splitOn "/").foldlM (fun dirs s =>
    match s, dirs with
    | ".", _ => some dirs
    | "..", _ :: rest => some rest
    | "..", [] => none
    | _, _ => if component s then some (s :: dirs) else none) start
  guard (!result.isEmpty)
  return "/".intercalate result.reverse

private def dependency (manifest : String) (pair : String × Value) : Option Dependency := do
  let (name, v) := pair
  guard (validName name)
  let fs ← fields v ["path"]
  let path ← string (← fs.lookup "path")
  return ⟨name, path, ← resolve manifest (path ++ "/Cargo.toml")⟩

/-- Explicit ordinary library, plain release version and path-only dependencies.
Reject conditional, optional, renamed, inherited and versioned dependencies,
other targets, build settings, feature tables and workspace overrides. -/
def readManifest (input : String × Value) : Option Package := do
  let (manifest, v) := input
  let root ← fields v ["package", "lib", "dependencies"]
  let pkg ← fields (← root.lookup "package") ["name", "version", "edition", "publish"]
  let name ← string (← pkg.lookup "name")
  let version ← string (← pkg.lookup "version")
  let edition ← string (← pkg.lookup "edition")
  guard (validName name && validVersion version && ["2018", "2021", "2024"].contains edition)
  match pkg.lookup "publish" with
  | none | some (.bool false) => pure ()
  | _ => none
  let lib ← fields (← root.lookup "lib") ["path"]
  let libraryPath ← string (← lib.lookup "path")
  guard (libraryPath.endsWith ".rs")
  let library ← resolve manifest libraryPath
  let deps ← table ((root.lookup "dependencies").getD (.obj []))
  let dependencies ← deps.mapM (dependency manifest)
  return {manifest, name, version, edition, libraryPath, library, dependencies}

private def locked (v : Value) : Option Locked := do
  let fs ← fields v ["name", "version", "source", "checksum", "dependencies"]
  let name ← string (← fs.lookup "name")
  let version ← string (← fs.lookup "version")
  let source ← match fs.lookup "source" with
    | none => do
      guard (fs.lookup "checksum").isNone
      pure none
    | some v => do
      let s ← string v
      guard (s.startsWith "registry+" && s.length > 9)
      let checksum ← string (← fs.lookup "checksum")
      guard (checksum.length == 64 && checksum.toList.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f'))
      pure (some s)
  let .arr ds := (fs.lookup "dependencies").getD (.arr []) | none
  let dependencies ← ds.mapM string
  guard dependencies.Nodup
  return {name, version, source, dependencies}

/-- Read all rows before lookup. A registry homonym or a second version
must make the unqualified package name ambiguous. -/
def readLock (v : Value) : Option (List Locked) := do
  let fs ← fields v ["version", "package"]
  let .num ver ← fs.lookup "version" | none
  guard (ver == "3" || ver == "4")
  let .arr ps ← fs.lookup "package" | none
  ps.mapM locked

private def unsupportedTarget (manifest file : String) : Bool :=
  let dir := (manifest.dropEnd "Cargo.toml".length).toString.toLower
  let f := file.toLower
  f == dir ++ "build.rs" || f == dir ++ "src/main.rs" ||
    ["src/bin/", "tests/", "examples/", "benches/"].any (fun sub => f.startsWith (dir ++ sub))

/-- Extend the order only by packages whose dependencies are already in
the order. The checker verifies the resulting strict order independently. -/
private def schedule (ps : List Package) : Nat → List String
  | 0 => []
  | n + 1 =>
    let prior := schedule ps n
    prior ++ (ps.filter fun p => !prior.contains p.name &&
      p.dependencies.all (fun d => prior.contains d.name)).map Package.name

/-- Every selected manifest and library occurs exactly once. The lock's
unique matching row is local and has precisely the declared outgoing edges.
Both the name and the normalized path must select the same earlier package. -/
def Linked (files : List String) (locks : List Locked) (ps : List Package) (order : List String) : Prop :=
  ps ≠ [] ∧
  order.Perm (ps.map Package.name) ∧
  (ps.map fun p => p.name.replace "-" "_").Nodup ∧
  ∀ p ∈ ps,
    ps.filter (fun x => x.name == p.name) = [p] ∧
    ps.filter (fun x => x.manifest == p.manifest) = [p] ∧
    files.filter (fun f => f.toLower == p.manifest.toLower) = [p.manifest] ∧
    files.filter (fun f => f.toLower == p.library.toLower) = [p.library] ∧
    files.any (unsupportedTarget p.manifest) = false ∧
    resolve p.manifest p.libraryPath = some p.library ∧
    (∃ row ∈ locks, row.name = p.name ∧ row.version = p.version ∧ row.source = none ∧
      locks.filter (fun l => l.name == p.name) = [row] ∧
      row.dependencies.Perm (p.dependencies.map Dependency.name)) ∧
    ∀ d ∈ p.dependencies,
      resolve p.manifest (d.path ++ "/Cargo.toml") = some d.manifest ∧
      order.idxOf d.name < order.idxOf p.name ∧
      ∃ t ∈ ps, t.name = d.name ∧ t.manifest = d.manifest

private instance (files : List String) (locks : List Locked) (ps : List Package) (order : List String) :
    Decidable (Linked files locks ps order) := by
  unfold Linked
  infer_instance

/-- The caller supplies the regular files, selected manifests and enclosing
lock document from the same authenticated repository. No filesystem reads. -/
def check (files : List String) (manifests : List (String × Value)) (lock : Value) :
    Option (List Package) := do
  let ps ← manifests.mapM readManifest
  let locks ← readLock lock
  if Linked files locks ps (schedule ps ps.length) then some ps else none

/-- Reconstruct the complete selected family and its lock witnesses. -/
theorem check_sound {files : List String} {manifests : List (String × Value)}
    {lock : Value} {ps : List Package} (h : check files manifests lock = some ps) :
    manifests.mapM readManifest = some ps ∧
    ∃ locks order, readLock lock = some locks ∧ Linked files locks ps order := by
  simp only [check, bind, Option.bind_eq_some_iff] at h
  obtain ⟨packages, read, locks, parsed, ok⟩ := h
  split at ok
  · rename_i valid
    cases ok
    exact ⟨read, locks, _, parsed, valid⟩
  · contradiction

/-- A declared edge has a unique target by name and independently by path.
Its selected library exists, the owner's lock row names that target, and the
target's unique lock row has the selected local version. -/
theorem dependency_sound {files : List String} {manifests : List (String × Value)}
    {lock : Value} {ps : List Package} {p : Package} {d : Dependency}
    (h : check files manifests lock = some ps) (hp : p ∈ ps) (hd : d ∈ p.dependencies) :
    ∃ (t : Package) (locks : List Locked) (owner target : Locked),
      t ∈ ps ∧
      resolve p.manifest (d.path ++ "/Cargo.toml") = some t.manifest ∧
      ps.filter (fun x => x.name == d.name) = [t] ∧
      ps.filter (fun x => x.manifest == d.manifest) = [t] ∧
      resolve t.manifest t.libraryPath = some t.library ∧
      t.library ∈ files ∧
      readLock lock = some locks ∧
      locks.filter (fun l => l.name == p.name) = [owner] ∧
      d.name ∈ owner.dependencies ∧
      locks.filter (fun l => l.name == d.name) = [target] ∧
      target.version = t.version ∧ target.source = none := by
  obtain ⟨_, locks, _, parsed, _, _, _, linked⟩ := check_sound h
  obtain ⟨_, _, _, _, _, _, ⟨owner, _, _, _, _, ownerRow, exactDeps⟩, deps⟩ := linked p hp
  obtain ⟨path, _, t, ht, name, manifest⟩ := deps d hd
  obtain ⟨byName, byPath, _, library, _, resolved,
    ⟨target, _, _, version, localRow, targetRow, _⟩, _⟩ := linked t ht
  rw [name] at byName targetRow
  rw [manifest] at byPath
  have mem : t.library ∈ files.filter (fun f => f.toLower == t.library.toLower) := by
    rw [library]
    exact List.mem_singleton_self _
  exact ⟨t, locks, owner, target, ht, manifest.symm ▸ path, byName, byPath, resolved,
    (List.mem_filter.mp mem).1, parsed, ownerRow,
    exactDeps.mem_iff.mpr (List.mem_map.mpr ⟨d, hd, rfl⟩), targetRow, version, localRow⟩

end DataFormats.Cargo
