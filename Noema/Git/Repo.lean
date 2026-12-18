import Std.Data.HashMap
import Noema.Git.Pack
/-!
# Reading a git repository, pure (WG-6554)

A repository is read through a `Source`: immutable packs and read-only questions the shell answers from
the `.git` directory in the caller's monad `m`: a loose object file, a ref file, `packed-refs`, and optionally
a fresh pack list after a miss. The shell instantiates `m` with `IO` and needs only read
authority on the `.git` directory.

* `readObj` returns an object only if its content hashes to the requested name (loose objects, whole pack
  entries, and entries rebuilt through OFS_DELTA and REF_DELTA chains alike); anything else is refused by name.
* `resolveCommit` turns a revision (a commit id, a branch, a tag, `HEAD`, a ref name) into a commit id,
  following symbolic refs and `packed-refs` and peeling annotated tags.
* `listTree` walks a commit's tree recursively in stored order with git's modes, as `git ls-tree -r` does.

Reads are cached by pack and offset (a delta base is decoded once), up to a byte budget.
-/
namespace Noema.Git

structure Source (m : Type → Type) where
  /-- The raw file of the loose object with this name (`objects/xx/yyyy...`), if there is one. -/
  readLoose : String → m (Option ByteArray)
  /-- The file `<gitdir>/<name>` (`HEAD`, `refs/heads/main`, ...), if there is one. -/
  readRef : String → m (Option ByteArray)
  /-- `<gitdir>/packed-refs`, if there is one. -/
  packedRefs : m (Option ByteArray)
  packs : Array Pack
  /-- Git can publish a new pack and remove its loose copies after the original packs were loaded. -/
  refreshPacks : Option (String → m (Array Pack)) := none

/-- Decoded pack entries by (pack number, offset), within a byte budget. -/
structure Cache where
  entries : Std.HashMap (Nat × Nat) (Kind × ByteArray) := {}
  bytes : Nat := 0

def cacheBudget : Nat := 512 * 1024 * 1024

abbrev R (m : Type → Type) := StateT Cache (ExceptT String m)

def liftM {m : Type → Type} [Monad m] {α : Type} (x : m α) : R m α := StateT.lift (ExceptT.lift x)

def fromExcept {m : Type → Type} [Monad m] {α : Type} (x : Except String α) : R m α :=
  match x with
  | .ok a => pure a
  | .error e => throw e

/-- The pack and offset holding the object named `id`, if a pack does. -/
def findPacked (src : Source m) (id : String) : Option (Nat × Nat) :=
  match unhex? id with
  | none => none
  | some raw =>
    let rec go : Nat → Nat → Option (Nat × Nat)
      | 0, _ => none
      | f + 1, i =>
        match src.packs[i]? with
        | none => none
        | some p =>
          match p.find? raw with
          | some off => some (i, off)
          | none => go f (i + 1)
    go (src.packs.size + 1) 0

def chainFuel : Nat := 10000

/-- The kind and content of the entry at `off` of pack `pi`, rebuilding delta chains.  `resolveRef` reads the
base of a REF_DELTA entry by name (it may be a loose object or in another pack). -/
def readAt [Monad m] (src : Source m) (resolveRef : String → R m Obj) :
    Nat → Nat → Nat → R m (Kind × ByteArray)
  | 0, _, _ => throw "pack: delta chain too deep"
  | f + 1, pi, off => do
    match (← get).entries[(pi, off)]? with
    | some r => pure r
    | none =>
      let some p := src.packs[pi]? | throw s!"pack {pi}: no such pack"
      let r : Kind × ByteArray ← match ← fromExcept (p.entryAt off) with
        | .base k c => pure (k, c)
        | .ofsDelta dist delta =>
          if dist == 0 || dist > off then throw s!"pack entry at {off}: delta base offset out of range"
          else
            let (k, base) ← readAt src resolveRef f pi (off - dist)
            pure (k, ← fromExcept (applyDelta base delta))
        | .refDelta baseId delta =>
          let o ← resolveRef baseId
          pure (o.kind, ← fromExcept (applyDelta o.content delta))
      modify fun c =>
        if c.bytes + r.2.size ≤ cacheBudget then ⟨c.entries.insert (pi, off) r, c.bytes + r.2.size⟩ else c
      pure r

private def packedObj [Monad m] (src : Source m) (resolveRef : String → R m Obj)
    (id : String) (pi off : Nat) : R m Obj := do
  let (k, c) ← tryCatch (readAt src resolveRef chainFuel pi off) fun e => throw s!"object {id}: refused ({e})"
  fromExcept (checked id k c)

/-- The object named `id`, checked against its name. A miss permits one fresh pack lookup.
Pack numbers are local to a listing, so even delta bases must use a separate cache (WG-7178). -/
def readObj [Monad m] (src : Source m) : Nat → String → R m Obj
  | 0, id => throw s!"object {id}: delta chain too deep"
  | f + 1, id => do
    match findPacked src id with
    | some (pi, off) => packedObj src (readObj src f) id pi off
    | none =>
      match ← liftM (src.readLoose id) with
      | some raw => fromExcept (readLoose id raw)
      | none =>
        let some refresh := src.refreshPacks | throw s!"object {id}: not found"
        let fresh := { src with packs := ← liftM (refresh id), refreshPacks := none }
        let some (pi, off) := findPacked fresh id | throw s!"object {id}: not found"
        fun cache => do
          let (obj, _) ← (packedObj fresh (readObj fresh f) id pi off).run {}
          pure (obj, cache)

/-! Name verification uses the final comparison in each executable decoding path.
No invariant on cached data or injectivity of SHA-1 is needed. -/

private theorem checked_name {id : String} {k : Kind} {b : ByteArray} {obj : Obj}
    (h : checked id k b = .ok obj) : objectName obj.kind obj.content = id := by
  simp only [checked] at h
  split at h
  · rename_i eq
    cases h
    exact eq_of_beq eq
  · cases h

private theorem loose_name {id : String} {raw : ByteArray} {obj : Obj}
    (h : readLoose id raw = .ok obj) : objectName obj.kind obj.content = id := by
  simp only [readLoose] at h
  generalize Inflate.zlibUpTo raw 0 (Inflate.maxExpansion raw.size) = stream at h
  repeat' split at h
  case h_1.isFalse => exact checked_name h
  all_goals cases h

private theorem fromExcept_ok {α : Type} {x : Except String α} {a : α} {c d : Cache}
    (h : ((fromExcept (m := Id) x).run c).run = Except.ok (a, d)) :
    x = .ok a ∧ d = c := by
  cases x with
  | error e => change Except.error e = Except.ok (a, d) at h; contradiction
  | ok v =>
    change Except.ok (ε := String) (v, c) = Except.ok (a, d) at h
    cases h
    exact ⟨rfl, rfl⟩

/-- A successful bind returned through its continuation, even when the preceding read hit the cache. -/
private theorem bind_ok {α β : Type} {x : R Id α} {f : α → R Id β}
    {a : β} {c d : Cache} (h : ((x >>= f).run c).run = Except.ok (a, d)) :
    ∃ b c', ((f b).run c').run = Except.ok (a, d) := by
  change ExceptT.bindCont (m := Id) (fun v : α × Cache => f v.1 v.2) (x.run c).run = Except.ok (a, d) at h
  cases hx : (x.run c).run with
  | error e => rw [hx] at h; contradiction
  | ok v => rw [hx] at h; exact ⟨_, _, h⟩

private theorem packed_name {src : Source Id} {resolveRef : String → R Id Obj}
    {id : String} {pi off : Nat} {c d : Cache} {obj : Obj}
    (h : ((packedObj src resolveRef id pi off).run c).run = Except.ok (obj, d)) :
    objectName obj.kind obj.content = id := by
  unfold packedObj at h
  obtain ⟨⟨k, b⟩, _, ok⟩ := bind_ok h
  exact checked_name (fromExcept_ok ok).1

private theorem lift_bind {α β : Type} (x : Id α) (f : α → R Id β) (c : Cache) :
    ((liftM x >>= f).run c).run = ((f x).run c).run := rfl

private theorem isolated_ok {x : R Id Obj} {c d : Cache} {obj : Obj}
    (h : ((do let (v, _) ← x.run {}; pure (v, c)) : ExceptT String Id (Obj × Cache)).run =
      Except.ok (obj, d)) :
    (∃ c', (x.run {}).run = Except.ok (obj, c')) ∧ d = c := by
  change ExceptT.bindCont (m := Id)
    (fun v : Obj × Cache => pure (v.1, c)) (x.run {}).run = Except.ok (obj, d) at h
  cases hx : (x.run {}).run with
  | error e => rw [hx] at h; contradiction
  | ok pair =>
    obtain ⟨v, c'⟩ := pair
    rw [hx] at h
    change Except.ok (ε := String) (v, c) = Except.ok (obj, d) at h
    cases h
    exact ⟨⟨c', rfl⟩, rfl⟩

/-- For any pure source, fuel and initial cache, a successful read has the requested Git name.
A miss in the original pack list leaves that entire cache unchanged, including when the object
is recovered from a refreshed pack and its delta chain uses different pack ordinals. -/
theorem readObj_checked {src : Source Id} {fuel : Nat} {id : String} {obj : Obj} {c d : Cache}
    (h : ((readObj src fuel id).run c).run = Except.ok (obj, d)) :
    objectName obj.kind obj.content = id ∧ (findPacked src id = none → d = c) := by
  cases fuel with
  | zero =>
    rw [readObj] at h
    contradiction
  | succ f =>
    rw [readObj] at h
    split at h
    · rename_i pi off hit
      exact ⟨packed_name h, fun miss => by rw [hit] at miss; contradiction⟩
    · rw [lift_bind] at h
      split at h
      · obtain ⟨ok, eq⟩ := fromExcept_ok h
        exact ⟨loose_name ok, fun _ => eq⟩
      · split at h
        · rw [lift_bind] at h
          dsimp only at h
          split at h
          · obtain ⟨⟨_, ok⟩, eq⟩ := isolated_ok h
            exact ⟨packed_name ok, fun _ => eq⟩
          · contradiction
        · contradiction

/-- A ref name that cannot leave the `.git` directory or name something odd is refused. -/
def validRefName (n : String) : Bool :=
  !n.isEmpty && !n.startsWith "/" && !n.endsWith "/" && !n.contains '\\' && !n.contains ':' &&
    (n.splitOn "/").all fun c => !c.isEmpty && c != "." && c != ".." && !c.endsWith ".lock"

/-- The id a ref names: its loose file (a symbolic `ref: <name>` is followed) or its `packed-refs` line. -/
def refValue [Monad m] (src : Source m) : Nat → String → R m (Option String)
  | 0, n => throw s!"ref {n}: symbolic refs nest too deeply"
  | f + 1, n => do
    if !validRefName n then throw s!"ref '{n}': refused, not a valid ref name"
    match ← liftM (src.readRef n) with
    | some raw =>
      match String.fromUTF8? raw with
      | none => throw s!"ref {n}: not UTF-8"
      | some t =>
        let t := t.trimAscii.toString
        if t.startsWith "ref: " then refValue src f (t.drop 5).trimAscii.toString
        else if isId t then pure (some t)
        else throw s!"ref {n}: refused, content is neither an object id nor a symbolic ref"
    | none =>
      match ← liftM src.packedRefs with
      | none => pure none
      | some raw =>
        let some t := String.fromUTF8? raw | throw "packed-refs: not UTF-8"
        let hit := (t.splitOn "\n").filterMap fun l =>
          match l.splitOn " " with
          | [id, name] => if name.trimAscii.toString == n && isId id then some id else none
          | _ => none
        match hit with
        | [id] => pure (some id)
        | [] => pure none
        | _ => throw s!"packed-refs: {n} is listed more than once"

/-- Follow annotated tags to the commit they name (checked at every step). -/
def peelToCommit [Monad m] (src : Source m) : Nat → String → R m String
  | 0, id => throw s!"{id}: tags nest too deeply"
  | f + 1, id => do
    let o ← readObj src chainFuel id
    match o.kind with
    | .commit => pure id
    | .tag =>
      let (target, _) ← fromExcept (parseTag id o.content)
      peelToCommit src f target
    | k => throw s!"{id} is a {k.name}, not a commit"

/-- Resolve a revision to a commit id: a full object id, `HEAD`, or a ref by git's search order
(`<rev>`, `refs/<rev>`, `refs/tags/<rev>`, `refs/heads/<rev>`, `refs/remotes/<rev>`, `refs/remotes/<rev>/HEAD`).
Abbreviated object ids are refused. -/
def resolveCommit [Monad m] (src : Source m) (rev : String) : R m String := do
  let candidates :=
    [rev, s!"refs/{rev}", s!"refs/tags/{rev}", s!"refs/heads/{rev}", s!"refs/remotes/{rev}", s!"refs/remotes/{rev}/HEAD"]
  let mut found : Option String := none
  if isId rev then found := some rev
  else
    for c in candidates do
      if found.isNone && validRefName c then
        found := ← refValue src 8 c
  match found with
  | some id => peelToCommit src 16 id
  | none =>
    if rev.length ≥ 4 && rev.length < 40 && (rev.toList.all fun c => (hexDigit? c).isSome) then
      throw s!"revision '{rev}': abbreviated object ids are not supported, give the 40 hexadecimal digits"
    else throw s!"revision '{rev}': no such ref or commit"

/-- One path of a tree listing, as `git ls-tree -r` gives it: mode, kind (`blob`, or `commit` for a gitlink),
object id and path. -/
structure Listed where
  mode : String
  kind : String
  id : String
  path : String

def maxDepth : Nat := 4096

/-- Prune excluded paths before loading their subtrees. The predicate receives
the listing-relative path and whether this entry is a tree. -/
def listTreeWhere [Monad m] (src : Source m) (skip : String → Bool → Bool) :
    Nat → String → String → Array Listed → R m (Array Listed)
  | 0, id, _, _ => throw s!"tree {id}: directories nest too deeply"
  | f + 1, id, pre, acc => do
    let o ← readObj src chainFuel id
    if o.kind != .tree then throw s!"{id} is a {o.kind.name}, not a tree"
    let es ← fromExcept (parseTree id o.content)
    let mut acc := acc
    for e in es do
      let path := pre ++ e.name
      if skip path e.isTree then continue
      if e.isTree then acc ← listTreeWhere src skip f e.id (path ++ "/") acc
      else acc := acc.push ⟨e.mode, modeKind e.mode, e.id, path⟩
    pure acc

def listTree [Monad m] (src : Source m) : Nat → String → String → Array Listed → R m (Array Listed) :=
  listTreeWhere src (fun _ _ => false)

/-- The id of the tree at `path` (empty: the root) of a commit's tree. -/
def treeAt [Monad m] (src : Source m) (commit : String) (path : String) : R m String := do
  let c ← readObj src chainFuel commit
  let cm ← fromExcept (parseCommit commit c.content)
  let mut tree := cm.tree
  for comp in (path.splitOn "/").filter (· != "") do
    let o ← readObj src chainFuel tree
    let es ← fromExcept (parseTree tree o.content)
    match es.find? (fun e => e.name == comp && e.isTree) with
    | some e => tree := e.id
    | none => throw s!"commit {commit}: no directory '{path}'"
  pure tree

/-- The files (and gitlinks) of the commit's tree at `path`, as `git ls-tree -r` lists them. -/
def listCommit [Monad m] (src : Source m) (commit path : String) : R m (Array Listed) := do
  let t ← treeAt src commit path
  listTree src maxDepth t "" #[]

end Noema.Git
