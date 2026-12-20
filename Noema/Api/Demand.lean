import Noema.Api.Server
import Noema.Persist.Demand
/-!
# Answering read requests on demand (WG-6473, WG-6616)

`object.get`, `rev.get` and `branch.list` are answered from the revision headers and branches of a store
(`Heads`) and at most one read: one object of one revision, or the number of entries of one revision (`Ask`).
`demandJ` plans the read and gives the answer as a function of what is read (`Got`), so a shell that opens a
database lazily answers these requests without building the store: it checks the revision rows and branches,
does the one read through `Noema.Persist.demandObject` / `demandCount` (an object checked as `decodeStore`
checks every object row, an error when it does not pass), and applies the answer.

* `demandJ_eq`: with the headers of a store and the reads of that store, the answer is the server's
  (`Server.handleJ`), and the server's state is unchanged.
* `demandJ_rows`: on a database image that `decodeStore` accepts, the headers checked row by row and the reads
  made on demand from the rows give exactly that answer.
-/
namespace Noema.Api
open Noema.Json Noema.Persist

/-- What the agent interface needs of a store before reading any object: revision headers and branches. -/
structure Heads where
  revs : List RevHead
  branches : List (String × RevId)

def Heads.ofStore (s : Store) : Heads := ⟨s.revs.map headOf, s.branches⟩

/-- The one read a request needs. -/
inductive Ask where
  | nothing
  | object (rev : RevId) (id : ObjId)
  | count (rev : RevId)

/-- What the read gave. -/
inductive Got where
  | nothing
  | object (o : Option SemObject)
  | count (n : Nat)

/-- The revision header a request names. -/
def headIn (h : Heads) (p : J) : R (RevId × RevHead) := do
  let r ← revIdIn h.branches p
  match h.revs[r]? with
  | some hd => .ok (r, hd)
  | none => fail eNotFound s!"no revision {r}"

/-- The read a request needs; `none` when the method is not answered on demand. -/
def askOf (h : Heads) (m : String) (p : J) : Option Ask :=
  if m = "branch.list" then some .nothing
  else if m = "rev.get" then
    some (match headIn h p with | .ok (r, _) => .count r | .error _ => .nothing)
  else if m = "object.get" then
    some (match headIn h p, pStr p "id" with | .ok (r, _), .ok id => .object r id | _, _ => .nothing)
  else none

def Got.count? : Got → Nat | .count n => n | _ => 0
def Got.object? : Got → Option SemObject | .object o => o | _ => none

/-- The answer, from the headers and what was read. -/
def runOf (h : Heads) (m : String) (p : J) (g : Got) : R J :=
  if m = "branch.list" then .ok (branchListJ h.branches)
  else if m = "rev.get" then do
    let (_, hd) ← headIn h p
    .ok (encRevWith hd.id hd.parents hd.snapshotId hd.info g.count?)
  else do
    let (_, hd) ← headIn h p
    let id ← pStr p "id"
    objectGetJ hd.id id g.object?

/-- A request answered on demand: the read it needs and the response as a function of what was read. -/
def demandJ (h : Heads) (req : J) : Option (Ask × (Got → J)) :=
  let id := (req.get? "id").getD .null
  let params := (req.get? "params").getD (.obj [])
  match req.get? "method" with
  | some (.str m) =>
    match askOf h m params with
    | none => none
    | some a => some (a, fun g => match runOf h m params g with
        | .ok r => ok id r
        | .error (c, msg, d) => err id c msg d)
  | _ => none

/-- The reads of a store. -/
def storeGot (s : Store) : Ask → Got
  | .nothing => .nothing
  | .object r id => .object ((s.getRev r).bind fun rv => rv.snapshot.get? id)
  | .count r => .count (((s.getRev r).map fun rv => rv.snapshot.entries.length).getD 0)

/-- The headers of a database image: every revision row checked on its own, and the branch rows. -/
def headsOfRows (r : Rows) : Except PersistError Heads := do
  let revs ← decodeHeads 0 r.revisions
  let bs ← decodeBranches revs.length 0 r.branches
  pure ⟨revs, bs⟩

/-- The reads of a database image, made on demand. -/
def rowsGot (r : Rows) : Ask → Except PersistError Got
  | .nothing => .ok .nothing
  | .object i id => (demandObject r i id).map .object
  | .count i => .ok (.count (demandCount r i))

/-- A read that names an existing revision. -/
def Ask.InRange (n : Nat) : Ask → Prop
  | .nothing => True
  | .object r _ => r < n
  | .count r => r < n

/-! ## Agreement with the server -/

theorem headIn_ofStore (s : Store) (p : J) :
    headIn (Heads.ofStore s) p = (do
      let r ← revIdIn s.branches p
      match s.getRev r with
      | some rv => .ok (r, headOf rv)
      | none => fail eNotFound s!"no revision {r}") := by
  unfold headIn Heads.ofStore Store.getRev
  cases revIdIn s.branches p with
  | error e => rfl
  | ok r =>
    simp only [bind, Except.bind, List.getElem?_map]
    cases s.revs[r]? <;> rfl

theorem revOf_eq (st : ApiState) (p : J) :
    revOf st p = (do
      let r ← revIdIn st.store.branches p
      match st.store.getRev r with
      | some rv => .ok rv
      | none => fail eNotFound s!"no revision {r}") := rfl

/-- Read requests are not deployment, optimisation, cost or incremental methods. -/
theorem server_routes (sv : Server) (req : J) (extra : List (String × String)) (m : String)
    (hm : req.get? "method" = some (.str m))
    (hdemand : m = "branch.list" ∨ m = "rev.get" ∨ m = "object.get") :
    sv.handleJ req extra =
      let (a, r) := Api.handleJ (deployDescriptions ++ extra) sv.api req; ({ sv with api := a }, r) := by
  rcases hdemand with rfl | rfl | rfl <;>
  · simp only [Server.handleJ, hm]
    rfl

theorem api_run (ex : List (String × String)) (st : ApiState) (req : J) (m : String) (meth : Method)
    (hm : req.get? "method" = some (.str m)) (hne : m ≠ "noema.describe")
    (hf : methods.find? (·.name == m) = some meth) :
    Api.handleJ ex st req =
      match meth.run st ((req.get? "params").getD (.obj [])) with
      | .ok (st', r) => (st', ok ((req.get? "id").getD .null) r)
      | .error (c, msg, d) => (st, err ((req.get? "id").getD .null) c msg d) := by
  unfold Api.handleJ
  rw [hm]
  split
  · next h => cases h; exact absurd rfl hne
  · next heq => cases heq; rw [hf]; rfl
  · next h => exact absurd rfl (h m)

theorem find_revGet : methods.find? (·.name == "rev.get") = some mRevGet := rfl
theorem find_objectGet : methods.find? (·.name == "object.get") = some mObjectGet := rfl

/-- **On-demand answers are the server's**: given the headers of the server's store and the reads of that store,
`demandJ` answers a request exactly as `Server.handleJ` does, and the server is unchanged. -/
theorem demandJ_eq (sv : Server) (extra : List (String × String)) (req : J) {a : Ask} {k : Got → J}
    (hd : demandJ (Heads.ofStore sv.api.store) req = some (a, k)) :
    sv.handleJ req extra = (sv, k (storeGot sv.api.store a)) ∧ a.InRange sv.api.store.revs.length := by
  unfold demandJ at hd
  split at hd
  · next m hm =>
    dsimp only at hd
    split at hd
    · contradiction
    · next a' ha =>
      simp only [Option.some.injEq, Prod.mk.injEq] at hd
      obtain ⟨rfl, rfl⟩ := hd
      unfold askOf at ha
      by_cases h1 : m = "branch.list"
      · subst h1
        simp only [↓reduceIte, Option.some.injEq] at ha
        subst ha
        rw [server_routes sv req extra _ hm (.inl rfl)]
        simp only [Api.handleJ, hm]
        refine ⟨?_, trivial⟩
        rfl
      · have hp := server_routes sv req extra m hm
        by_cases h2 : m = "rev.get"
        · subst h2
          simp only [h1, ↓reduceIte, Option.some.injEq] at ha
          subst ha
          rw [hp (.inr (.inl rfl)), api_run _ _ _ _ _ hm (by decide) find_revGet]
          simp only [mRevGet, pure_, runOf, h1, ↓reduceIte, revOf_eq, headIn_ofStore]
          cases revIdIn sv.api.store.branches ((req.get? "params").getD (.obj [])) with
          | error e => simp [bind, Except.bind, Ask.InRange]
          | ok r =>
            cases hg : sv.api.store.getRev r with
            | none => simp [bind, Except.bind, hg, Ask.InRange, fail]
            | some rv =>
              have hlt := (List.getElem?_eq_some_iff.1 hg).1
              simp [bind, Except.bind, hg, storeGot, Got.count?, encRevision, Snapshot.size_eq, headOf, Ask.InRange, hlt]
        · by_cases h3 : m = "object.get"
          · subst h3
            simp only [h1, h2, ↓reduceIte, Option.some.injEq] at ha
            subst ha
            rw [hp (.inr (.inr rfl)), api_run _ _ _ _ _ hm (by decide) find_objectGet]
            simp only [mObjectGet, pure_, runOf, h1, h2, ↓reduceIte, revOf_eq, headIn_ofStore]
            cases revIdIn sv.api.store.branches ((req.get? "params").getD (.obj [])) with
            | error e => simp [bind, Except.bind, Ask.InRange]
            | ok r =>
              cases hg : sv.api.store.getRev r with
              | none => simp [bind, Except.bind, hg, Ask.InRange, fail]
              | some rv =>
                have hlt := (List.getElem?_eq_some_iff.1 hg).1
                cases hid : pStr ((req.get? "params").getD (.obj [])) "id" with
                | error e => simp [hg, bind, Except.bind, Ask.InRange]
                | ok id =>
                  simp [storeGot, hg, Got.object?, headOf, bind, Except.bind, Ask.InRange, hlt]
                  cases objectGetJ rv.id id (rv.snapshot.get? id) <;> exact ⟨rfl, rfl⟩
          · simp [h1, h2, h3] at ha
  · contradiction

/-! ## Agreement with the full decoder -/

/-- On an image `decodeStore` accepts, the headers checked row by row are the store's. -/
theorem headsOfRows_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) : headsOfRows r = .ok (Heads.ofStore s) := by
  have hb := decodeBranches_eq h
  simp only [headsOfRows, decodeHeads_eq h, bind, Except.bind, List.length_map, hb, pure, Except.pure]
  rfl

/-- On an image `decodeStore` accepts, a read made on demand from the rows is the read of the store. -/
theorem rowsGot_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) {a : Ask} (ha : a.InRange s.revs.length) :
    rowsGot r a = .ok (storeGot s a) := by
  cases a with
  | nothing => rfl
  | object i id =>
    have hrv : s.revs[i]? = some s.revs[i] := List.getElem?_eq_getElem ha
    simp [rowsGot, storeGot, Store.getRev, hrv, demandObject_eq h hrv, Except.map]
  | count i =>
    have hrv : s.revs[i]? = some s.revs[i] := List.getElem?_eq_getElem ha
    simp [rowsGot, storeGot, Store.getRev, hrv, demandCount_eq h hrv]

/-- **The on-demand path answers as the full decoder does**: on a database image that `decodeStore` accepts as
the server's store, a request answered from the headers checked row by row (`headsOfRows`) and the one read made
on demand from the rows (`rowsGot`) gets the server's answer, and the server is unchanged. -/
theorem demandJ_rows {r : Rows} {sv : Server} (h : decodeStore r = .ok sv.api.store) (extra : List (String × String))
    (req : J) {hd : Heads} {a : Ask} {k : Got → J} (hh : headsOfRows r = .ok hd)
    (hdm : demandJ hd req = some (a, k)) :
    (rowsGot r a).map k = .ok (sv.handleJ req extra).2 ∧ (sv.handleJ req extra).1 = sv := by
  rw [headsOfRows_eq h] at hh
  cases hh
  obtain ⟨hs, hr⟩ := demandJ_eq sv extra req hdm
  rw [hs, rowsGot_eq h hr]
  exact ⟨rfl, rfl⟩

end Noema.Api
