import DataFormats.Value

/-!
# Exact local and registry edges in Cargo lock documents (WG-7171)

Preserve the order of packages and dependency strings. An edge points to a
zero-based package index. The lock describes versions and sources, without
locating a local crate on disk or authenticating the bytes of any package.
Unsupported source kinds and field shapes fail the entire projection.
-/
namespace DataFormats.CargoLock

structure Reference where
  name : String
  version : Option String
  source : Option String

structure Entry (α : Type) where
  name : String
  version : String
  source : Option String
  checksum : Option String
  dependencies : List α

abbrev Row := Entry Reference
abbrev Node := Entry Nat

def Entry.key (p : Entry α) := (p.name, p.version, p.source)

private def table (v : Value) (allowed : List String) : Option (List (String × Value)) := do
  let .obj fields := v | none
  let pairs ← fields.mapM fun (k, v) => do
    let .str key := k | none
    guard (allowed.contains key)
    return (key, v)
  guard (pairs.map Prod.fst).Nodup
  return pairs

private def validName (s : String) : Bool :=
  s != "_" && s.toList.head?.any (fun c => c.isAlpha || c == '_') &&
    s.toList.all (fun c => c.isAlphanum || c == '_' || c == '-')

private def decimal (s : String) : Bool :=
  s.length ≤ 20 && s.toNat?.any (fun n => n < 2^64 && toString n == s)

private def identifiers (pre : Bool) (s : String) : Bool :=
  (s.splitOn ".").all fun part =>
    !part.isEmpty && part.toList.all (fun c => c.isAlphanum || c == '-') &&
    !(pre && part.length > 1 && part.startsWith "0" && part.toList.all Char.isDigit)

private def validVersion (s : String) : Bool := Id.run do
  let core ← match s.splitOn "+" with
    | [v] => pure v
    | [v, build] =>
      if !identifiers false build then return false
      pure v
    | _ => return false
  let v :: pre := core.splitOn "-" | return false
  let [a, b, c] := v.splitOn "." | return false
  return decimal a && decimal b && decimal c &&
    (pre.isEmpty || identifiers true ("-".intercalate pre))

/-- A conservative URL fragment with literal, case-sensitive source identity. -/
private def registry (s : String) : Bool := Id.run do
  let scheme := "registry+https://"
  if !s.startsWith scheme then return false
  let host :: path := (s.drop scheme.length).toString.splitOn "/" | return false
  let validHost := (host.splitOn ".").all fun label =>
    !label.isEmpty && !label.startsWith "-" && !label.endsWith "-" &&
    label.toList.all (fun c => c.isLower || c.isDigit || c == '-')
  return validHost && path.all fun part =>
    !part.isEmpty && part != "." && part != ".." &&
      part.toList.all (fun c => c.isAlphanum || c == '-' || c == '.' || c == '_')

private def reference (v : Value) : Option Reference := do
  let .str text := v | none
  match text.splitOn " " with
  | [name] =>
    guard (validName name)
    return ⟨name, none, none⟩
  | [name, ver] =>
    guard (validName name && validVersion ver)
    return ⟨name, some ver, none⟩
  | [name, ver, src] =>
    guard (validName name && validVersion ver && src.startsWith "(" && src.endsWith ")")
    let url := ((src.drop 1).dropEnd 1).toString
    guard (registry url)
    return ⟨name, some ver, some url⟩
  | _ => none

/-- Local rows have neither source nor checksum. Registry rows have both. -/
def readRow (v : Value) : Option Row := do
  let fs ← table v ["name", "version", "source", "checksum", "dependencies"]
  let .str name ← fs.lookup "name" | none
  let .str version ← fs.lookup "version" | none
  guard (validName name && validVersion version)
  let .arr deps := (fs.lookup "dependencies").getD (.arr []) | none
  let refs ← deps.mapM reference
  match fs.lookup "source", fs.lookup "checksum" with
  | none, none => return ⟨name, version, none, none, refs⟩
  | some (.str src), some (.str hash) =>
    guard (registry src && hash.length == 64 &&
      hash.toList.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')))
    return ⟨name, version, some src, some hash, refs⟩
  | _, _ => none

/-- Retrieve the complete package array of a version 3 or 4 document. -/
def packages (v : Value) : Option (List Value) := do
  let fs ← table v ["version", "package"]
  let .num ver ← fs.lookup "version" | none
  guard (ver == "3" || ver == "4")
  let .arr xs ← fs.lookup "package" | none
  return xs

def matchesRef (r : Reference) (p : Row) : Bool :=
  p.name == r.name && r.version.all (· == p.version) &&
    r.source.all (fun src => p.source == some src)

/-- Cargo omits a version only for a single version. A local package has
no source qualifier even when a registry package has its name and version.
In this case an absent qualifier denotes the unique local row. -/
def candidates (rows : List Row) (r : Reference) : List (Row × Nat) :=
  let fits := rows.zipIdx.filter (fun x => matchesRef r x.1)
  let locals := fits.filter (fun x => x.1.source.isNone)
  if r.version.isNone && (fits.map (·.1.version)).eraseDups.length > 1 then []
  else if r.source.isNone && !locals.isEmpty then locals else fits

private def target (rows : List Row) (r : Reference) : Option Nat :=
  match candidates rows r with
  | [(_, j)] => some j
  | _ => none

private def link (rows : List Row) (p : Row) : Option Node := do
  let ds ← p.dependencies.mapM (target rows)
  if ds.Nodup then some ⟨p.name, p.version, p.source, p.checksum, ds⟩ else none

/-- Reject missing targets, ambiguous references, duplicate identities and
duplicate edges, including different spellings of the same dependency. -/
def check (v : Value) : Option (List Node) := do
  let xs ← packages v
  let rows ← xs.mapM readRow
  if rows ≠ [] ∧ (rows.map Entry.key).Nodup then rows.mapM (link rows) else none

private theorem mapped {α β : Type} {f : α → Option β} {xs : List α} {ys : List β}
    (h : xs.mapM f = some ys) : ys.length = xs.length ∧
      ∀ (i : Nat) (x : α), xs[i]? = some x → ∃ y, ys[i]? = some y ∧ f x = some y := by
  induction xs generalizing ys with
  | nil =>
    simp at h
    simp [h]
  | cons a xs ih =>
    simp only [List.mapM_cons, bind, Option.bind_eq_some_iff, pure, Option.some.injEq] at h
    obtain ⟨b, hb, bs, hbs, rfl⟩ := h
    obtain ⟨len, atIndex⟩ := ih hbs
    refine ⟨by simp [len], ?_⟩
    rintro (_ | i) x hx
    · simp only [List.getElem?_cons_zero, Option.some.injEq] at hx
      subst x
      exact ⟨b, rfl, hb⟩
    · exact atIndex i x hx

private theorem target_spec {rows : List Row} {r : Reference} {j : Nat}
    (h : target rows r = some j) :
    ∃ t, candidates rows r = [(t, j)] ∧ rows[j]? = some t ∧ matchesRef r t = true := by
  unfold target at h
  split at h
  · rename_i t k single
    cases h
    refine ⟨t, single, ?_⟩
    have mem : (t, j) ∈ candidates rows r := by rw [single]; simp
    have fits : (t, j) ∈ rows.zipIdx.filter (fun x => matchesRef r x.1) := by
      unfold candidates at mem
      dsimp only at mem
      split at mem
      · contradiction
      · split at mem
        · exact (List.mem_filter.mp mem).1
        · exact mem
    exact ⟨List.mem_zipIdx_iff_getElem?.mp (List.mem_filter.mp fits).1, (List.mem_filter.mp fits).2⟩
  · contradiction

/-- Every raw row and dependency position survives. The only candidate
for a dependency is at the resulting index in the input and the output. -/
structure Exact (v : Value) (graph : List Node) (xs : List Value) (rows : List Row) : Prop where
  input : packages v = some xs
  parsed : xs.mapM readRow = some rows
  nonempty : rows ≠ []
  unique : (rows.map Entry.key).Nodup
  count : graph.length = xs.length
  each : ∀ (i : Nat) (raw : Value), xs[i]? = some raw → ∃ (p : Row) (n : Node),
    readRow raw = some p ∧ rows[i]? = some p ∧ graph[i]? = some n ∧
    n.key = p.key ∧ n.checksum = p.checksum ∧ n.dependencies.Nodup ∧
    n.dependencies.length = p.dependencies.length ∧
    ∀ (k : Nat) (r : Reference), p.dependencies[k]? = some r → ∃ (j : Nat) (t : Row) (dest : Node),
      n.dependencies[k]? = some j ∧ candidates rows r = [(t, j)] ∧
      rows[j]? = some t ∧ matchesRef r t = true ∧
      graph[j]? = some dest ∧ dest.key = t.key ∧ dest.checksum = t.checksum

private theorem link_spec {rows : List Row} {p : Row} {n : Node} (h : link rows p = some n) :
    n.key = p.key ∧ n.checksum = p.checksum ∧ n.dependencies.Nodup ∧
    p.dependencies.mapM (target rows) = some n.dependencies := by
  simp only [link, bind, Option.bind_eq_some_iff] at h
  obtain ⟨ds, deps, eq⟩ := h
  split at eq
  · rename_i distinct
    cases eq
    exact ⟨rfl, rfl, distinct, deps⟩
  · contradiction

/-- Success proves the complete graph interpretation of the typed lock. -/
theorem check_sound {v : Value} {graph : List Node} (h : check v = some graph) :
    ∃ xs rows, Exact v graph xs rows := by
  simp only [check, bind, Option.bind_eq_some_iff] at h
  obtain ⟨xs, input, rows, parsed, linked⟩ := h
  split at linked
  · rename_i ok
    obtain ⟨size, read⟩ := mapped parsed
    obtain ⟨len, atIndex⟩ := mapped linked
    refine ⟨xs, rows, input, parsed, ok.1, ok.2, len.trans size, ?_⟩
    intro i raw hi
    obtain ⟨p, row, fromRaw⟩ := read i raw hi
    obtain ⟨n, node, assigned⟩ := atIndex i p row
    obtain ⟨key, hash, distinct, ds⟩ := link_spec assigned
    obtain ⟨degree, edge⟩ := mapped ds
    refine ⟨p, n, fromRaw, row, node, key, hash, distinct, degree, ?_⟩
    intro k r hk
    obtain ⟨j, emitted, selected⟩ := edge k r hk
    obtain ⟨t, only, pos, fits⟩ := target_spec selected
    obtain ⟨dest, found, assigns⟩ := atIndex j t pos
    exact ⟨j, t, dest, emitted, only, pos, fits, found, (link_spec assigns).1, (link_spec assigns).2.1⟩
  · contradiction

/-- No output edge can point outside the accepted graph. This direction
starts from the emitted indices, without assuming a source reference. -/
theorem no_dangling {v : Value} {graph : List Node} (h : check v = some graph)
    {n : Node} (mem : n ∈ graph) {j : Nat} (edge : j ∈ n.dependencies) :
    j < graph.length := by
  obtain ⟨xs, rows, exactGraph⟩ := check_sound h
  obtain ⟨i, atNode⟩ := List.mem_iff_getElem?.mp mem
  have hi : i < xs.length := exactGraph.count ▸ (List.getElem?_eq_some_iff.mp atNode).choose
  obtain ⟨p, n', _, _, found, _, _, _, degree, edges⟩ := exactGraph.each i xs[i] (by simp [hi])
  rw [atNode] at found
  cases found
  obtain ⟨k, atEdge⟩ := List.mem_iff_getElem?.mp edge
  have hk : k < p.dependencies.length := degree ▸ (List.getElem?_eq_some_iff.mp atEdge).choose
  obtain ⟨idx, _, _, emitted, _, _, _, dest, _⟩ := edges k p.dependencies[k] (by simp [hk])
  rw [atEdge] at emitted
  cases emitted
  exact (List.getElem?_eq_some_iff.mp dest).choose

end DataFormats.CargoLock
