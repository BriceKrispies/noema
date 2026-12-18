import DataFormats.Cargo

/-!
# Active direct Cargo requirements (WG-7171)

The inputs describe one package, a closed set of positive target facts,
and the caller's root feature choices. Preserve the requested dependency
features and default-feature switch. This stage does not select a workspace,
build target or profile, find a lock row, or unify features across packages.
-/
namespace DataFormats.CargoRequirements

abbrev Facts := List (String × Option String)
abbrev Edges := List (String × String)

structure Requirement where
  name : String
  version : Option String
  manifest : Option String
  defaultFeatures : Bool
  features : List String
  deriving DecidableEq

/-- A condition on target facts, with conjunction and disjunction represented
by binary trees. The empty conjunction is unconditional. -/
inductive Condition where
  | always
  | fact (key : String) (value : Option String)
  | negate (x : Condition)
  | both (x y : Condition)
  | either (x y : Condition)

def Condition.holds (facts : Facts) : Condition → Bool
  | .always => true
  | .fact k v => facts.contains (k, v)
  | .negate x => !(x.holds facts)
  | .both x y => x.holds facts && y.holds facts
  | .either x y => x.holds facts || y.holds facts

private def spaces (xs : List Char) := xs.dropWhile (fun c => c == ' ' || c == '\t')

private def word (xs : List Char) : String × List Char :=
  let (name, rest) := (spaces xs).span (fun c => c.isAlphanum || c == '_')
  (String.ofList name, spaces rest)

/-- Accept only literal target facts. The fact set is supplied independently
of the package. A feature or test predicate is never a target fact. -/
private def atom (key : String) (xs : List Char) : Option (Condition × List Char) := do
  if ["unix", "windows"].contains key then return (.fact key none, xs)
  guard (["target_arch", "target_os", "target_vendor", "target_env", "target_abi",
          "target_family", "target_endian", "target_pointer_width", "target_feature",
          "target_has_atomic"].contains key)
  let '=' :: afterEq := xs | none
  let '"' :: quoted := spaces afterEq | none
  let (value, '"' :: rest) := quoted.span (fun c => c.isAlphanum || c == '_' || c == '-' || c == '.')
    | none
  return (.fact key (some (String.ofList value)), spaces rest)

mutual
private def condition : Nat → List Char → Option (Condition × List Char)
  | 0, _ => none
  | fuel + 1, xs => do
    let (key, rest) := word xs
    match key, rest with
    | "not", '(' :: tail =>
      let (x, ')' :: after) ← condition fuel tail | none
      return (.negate x, spaces after)
    | "all", '(' :: tail => conditions fuel true (spaces tail)
    | "any", '(' :: tail => conditions fuel false (spaces tail)
    | _, _ => atom key rest

private def conditions : Nat → Bool → List Char → Option (Condition × List Char)
  | 0, _, _ => none
  | fuel + 1, every, xs => do
    if let ')' :: rest := xs then
      return (if every then .always else .negate .always, spaces rest)
    let (x, rest) ← condition fuel xs
    match rest with
    | ')' :: after => return (x, spaces after)
    | ',' :: tail =>
      let (y, after) ← conditions fuel every (spaces tail)
      return (if every then .both x y else .either x y, after)
    | _ => none
end

/-- Parse the whole target table key. Inactive tables must parse too. -/
def parseTarget (s : String) : Option Condition := do
  let ('c' :: 'f' :: 'g' :: '(' :: xs) := s.toList | none
  let (x, [')']) ← condition (xs.length + 1) xs | none
  return x

structure Rule where
  target : Condition
  optional : Bool
  request : Requirement

structure Target where
  name : String
  kind : String
  path : String
  deriving DecidableEq

def Target.key (t : Target) := (t.kind, (t.name.replace "-" "_").toLower)

structure Plan where
  name : String
  version : String
  edition : String
  rules : List Rule
  features : List String
  edges : Edges
  library : Option Target
  binaries : List Target

private abbrev Fields := List (String × Value)

private def table (v : Value) : Option Fields := do
  let .obj xs := v | none
  let fs ← xs.mapM fun (k, val) => do
    let .str key := k | none
    return (key, val)
  guard (fs.map Prod.fst).Nodup
  return fs

private def fields (v : Value) (keys : List String) : Option Fields := do
  let fs ← table v
  guard (fs.all fun (key, _) => keys.contains key)
  return fs

def named (s : String) : Bool :=
  s.toList.head?.any (fun c => c.isAlpha || c == '_') && s != "_" &&
    s.toList.all (fun c => c.isAlphanum || c == '_' || c == '-')

private def release (s : String) : Bool :=
  let parts := s.splitOn "."
  parts.length == 3 && parts.all fun x =>
    x.length ≤ 20 && x.toNat?.any (fun n => n < 2^64 && toString n == x)

private def flag (fs : Fields) (key : String) (fallback : Bool) : Option Bool :=
  match fs.lookup key with
  | none => some fallback
  | some (.bool b) => some b
  | _ => none

private def strings (v : Value) : Option (List String) := do
  let .arr xs := v | none
  let ss ← xs.mapM fun x => do
    let .str s := x | none
    return s
  guard ss.Nodup
  return ss

private def dependency (manifest : String) (target : Condition) (item : String × Value) :
    Option Rule := do
  let (name, v) := item
  guard (named name)
  let fs ← match v with
    | .str pin => some [("version", Value.str pin)]
    | _ => fields v ["version", "path", "optional", "features", "default-features"]
  let optional ← flag fs "optional" false
  let defaultFeatures ← flag fs "default-features" true
  let features ← strings ((fs.lookup "features").getD (.arr []))
  guard (features.all named)
  let (version, path) ← match fs.lookup "version", fs.lookup "path" with
    | some (.str pin), none => do
      let ver := (pin.drop 1).toString
      guard (pin.startsWith "=" && release ver)
      pure (some ver, none)
    | none, some (.str path) => do
      let to ← Cargo.resolve manifest (path ++ "/Cargo.toml")
      guard (to != manifest)
      pure (none, some to)
    | _, _ => none
  return ⟨target, optional, ⟨name, version, path, defaultFeatures, features⟩⟩

private def rules (manifest : String) (root : Fields) : Option (List Rule) := do
  let direct ← table ((root.lookup "dependencies").getD (.obj []))
  let plain ← direct.mapM (dependency manifest .always)
  let targets ← table ((root.lookup "target").getD (.obj []))
  let groups ← targets.mapM fun (name, val) => do
    let condition ← parseTarget name
    let fs ← fields val ["dependencies"]
    let ds ← table (← fs.lookup "dependencies")
    ds.mapM (dependency manifest condition)
  let allRules := plain ++ groups.flatten
  guard (allRules.map fun r => r.request.name.replace "-" "_").Nodup
  return allRules

/-- Explicit dep: references suppress that optional dependency's implicit
feature everywhere, including when the declaring feature is inactive. -/
private def featureGraph (root : Fields) (rs : List Rule) : Option (List String × Edges) := do
  let defs ← table ((root.lookup "features").getD (.obj []))
  let explicit := defs.map Prod.fst
  guard (explicit.all named)
  let groups ← defs.mapM fun (name, v) => do
    let values ← strings v
    return values.map fun to => (name, to)
  let arcs := groups.flatten
  let optional := (rs.filter Rule.optional).map (fun r => r.request.name)
  let terminals := optional.map ("dep:" ++ ·)
  let implicitNames := optional.filter fun name => !arcs.any (fun e => e.2 == "dep:" ++ name)
  let names := explicit ++ implicitNames
  guard names.Nodup
  guard (arcs.all fun e => names.contains e.2 || terminals.contains e.2)
  return (names, arcs ++ implicitNames.map fun name => (name, "dep:" ++ name))

private def readLibrary (manifest name : String) (v : Value) : Option Target := do
  let lib ← fields v ["name", "path", "crate-type"]
  let .str label := (lib.lookup "name").getD (.str (name.replace "-" "_")) | none
  guard (named label && !label.contains '-')
  let .str raw := (lib.lookup "path").getD (.str "src/lib.rs") | none
  guard (raw.endsWith ".rs")
  let path ← Cargo.resolve manifest raw
  let [kind] ← strings ((lib.lookup "crate-type").getD (.arr [.str "lib"])) | none
  guard (["lib", "rlib"].contains kind)
  return ⟨label, kind, path⟩

private def readBinary (manifest : String) (v : Value) : Option Target := do
  let bin ← fields v ["name", "path"]
  let .str label ← bin.lookup "name" | none
  let .str raw ← bin.lookup "path" | none
  guard (named label && raw.endsWith ".rs")
  let path ← Cargo.resolve manifest raw
  return ⟨label, "bin", path⟩

/-- Validate ordinary target declarations here. Their existence and automatic
discovery require the package file inventory and are checked separately. -/
private def checkContext (manifest name : String) (root : Fields) :
    Option (Option Target × List Target) := do
  let ws ← fields ((root.lookup "workspace").getD (.obj [])) []
  guard ws.isEmpty
  let library ← match root.lookup "lib" with
    | none => some none
    | some v => some <$> readLibrary manifest name v
  let binaries ← match root.lookup "bin" with
    | none => some []
    | some (.arr (x :: xs)) => (x :: xs).mapM (readBinary manifest)
    | _ => none
  guard (binaries.map Target.key).Nodup
  guard ((library.toList ++ binaries).map (fun t => t.path.toLower)).Nodup
  let profile ← fields ((root.lookup "profile").getD (.obj [])) ["release"]
  let rel ← fields ((profile.lookup "release").getD (.obj [])) ["opt-level"]
  match rel.lookup "opt-level" with
  | none => pure ()
  | some (.num s) => guard (["0", "1", "2", "3"].contains s)
  | some (.str s) => guard (["s", "z"].contains s)
  | _ => none
  return (library, binaries)

/-- Read a manifest's direct dependency and feature language. No unsupported
field, version range or duplicate target-dependent declaration is discarded. -/
def read (manifest : String) (v : Value) : Option Plan := do
  guard (Cargo.resolve manifest "Cargo.toml" == some manifest)
  let root ← fields v ["package", "dependencies", "target", "features", "profile", "workspace",
    "lib", "bin"]
  let pkg ← fields (← root.lookup "package") ["name", "version", "edition", "description", "publish"]
  let .str name ← pkg.lookup "name" | none
  let .str version ← pkg.lookup "version" | none
  let .str edition ← pkg.lookup "edition" | none
  guard (named name && release version && ["2018", "2021", "2024"].contains edition)
  let _ ← flag pkg "publish" true
  if let some desc := pkg.lookup "description" then
    let .str _ := desc | none
  let (library, binaries) ← checkContext manifest name root
  let rs ← rules manifest root
  let (features, edges) ← featureGraph root rs
  return ⟨name, version, edition, rs, features, edges, library, binaries⟩

/-- A requested feature is a root even when the default set is disabled. -/
def roots (plan : Plan) (defaults : Bool) (requested : List String) :=
  if defaults && plan.features.contains "default" then "default" :: requested else requested

/-- Least activation relation. Dependency terminals have no outgoing edges. -/
inductive Active (seeds : List String) (edges : Edges) : String → Prop
  | seed {name} : name ∈ seeds → Active seeds edges name
  | follow {a b} : Active seeds edges a → (a, b) ∈ edges → Active seeds edges b

private def expand (seeds : List String) (edges : Edges) : Nat → List String
  | 0 => seeds
  | n + 1 =>
    let prior := expand seeds edges n
    prior ++ (edges.filter fun e => prior.contains e.1 && !prior.contains e.2).map Prod.snd

private def closed (edges : Edges) (seen : List String) : Bool :=
  edges.all fun e => !seen.contains e.1 || seen.contains e.2

private theorem expansion (seeds : List String) (edges : Edges) (n : Nat) :
    (∀ x ∈ seeds, x ∈ expand seeds edges n) ∧
    ∀ x ∈ expand seeds edges n, Active seeds edges x := by
  induction n with
  | zero => exact ⟨fun _ h => h, fun _ h => .seed h⟩
  | succ m ih =>
    simp only [expand]
    refine ⟨fun x hx => List.mem_append_left _ (ih.1 x hx), ?_⟩
    intro x hx
    rcases List.mem_append.mp hx with prior | added
    · exact ih.2 x prior
    · obtain ⟨⟨a, b⟩, edge, rfl⟩ := List.mem_map.mp added
      have h := List.mem_filter.mp edge
      exact .follow (ih.2 a (by simpa using (Bool.and_eq_true_iff.mp h.2).1)) h.1

private theorem active_iff {seeds : List String} {edges : Edges} {n : Nat}
    (fixed : closed edges (expand seeds edges n) = true) (x : String) :
    x ∈ expand seeds edges n ↔ Active seeds edges x := by
  refine ⟨(expansion seeds edges n).2 x, ?_⟩
  intro h
  induction h with
  | seed given => exact (expansion seeds edges n).1 _ given
  | @follow a b _ step ih =>
    simpa [ih] using List.all_eq_true.mp fixed (a, b) step

/-- Activation includes both feature names and `dep:` terminals. Check
closure before interpreting an absent name as a negative decision. -/
def activation (plan : Plan) (defaults : Bool) (requested : List String) : Option (List String) :=
  let seen := expand (roots plan defaults requested) plan.edges plan.edges.length
  if requested.all plan.features.contains && closed plan.edges seen then some seen.eraseDups
  else none

/-- Roots and transitive feature edges explain all and only the active names. -/
theorem activation_sound {plan : Plan} {defaults : Bool} {requested seen : List String}
    (h : activation plan defaults requested = some seen) :
    (∀ f ∈ requested, f ∈ plan.features) ∧
    ∀ x, x ∈ seen ↔ Active (roots plan defaults requested) plan.edges x := by
  unfold activation at h
  dsimp only at h
  split at h
  · rename_i valid
    cases h
    obtain ⟨inputs, fixed⟩ := Bool.and_eq_true_iff.mp valid
    refine ⟨by simpa [List.all_eq_true] using inputs, fun x => ?_⟩
    rw [List.mem_eraseDups]
    exact active_iff fixed x
  · contradiction

/-- Only direct requirements under the supplied target facts and feature choices. -/
def check (manifest : String) (v : Value) (facts : Facts) (defaults : Bool)
    (requested : List String) : Option (List Requirement) := do
  let plan ← read manifest v
  let seen ← activation plan defaults requested
  return (plan.rules.filter (fun r => r.target.holds facts &&
    (!r.optional || seen.contains ("dep:" ++ r.request.name)))).map Rule.request

/-- Exact membership includes the dependency's own feature requests and
default switch. Every accepted requirement is justified and every active
matching declaration contributes its requirement. -/
theorem check_sound {manifest : String} {v : Value} {facts : Facts} {defaults : Bool}
    {requested : List String} {out : List Requirement}
    (h : check manifest v facts defaults requested = some out) :
    ∃ plan, read manifest v = some plan ∧ (∀ f ∈ requested, f ∈ plan.features) ∧
      ∀ q, q ∈ out ↔ ∃ r ∈ plan.rules, r.request = q ∧ r.target.holds facts = true ∧
        (r.optional = false ∨ Active (roots plan defaults requested) plan.edges ("dep:" ++ q.name)) := by
  simp only [check, bind, Option.bind_eq_some_iff, pure, Option.some.injEq] at h
  obtain ⟨plan, readOk, seen, selected, rfl⟩ := h
  obtain ⟨inputs, active⟩ := activation_sound selected
  refine ⟨plan, readOk, inputs, ?_⟩
  intro q
  simp only [List.mem_map, List.mem_filter, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true',
    List.contains_iff_mem, active]
  constructor
  · rintro ⟨r, ⟨mem, applicable, enabled⟩, rfl⟩
    exact ⟨r, mem, rfl, applicable, enabled⟩
  · rintro ⟨r, mem, rfl, applicable, enabled⟩
    exact ⟨r, ⟨mem, applicable, enabled⟩, rfl⟩

end DataFormats.CargoRequirements
