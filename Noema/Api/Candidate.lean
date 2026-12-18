import Noema.Api.Handle
import Noema.Persist.Codec

/-!
An installed rule can construct one new body for one existing definition.
The API owns all policy, branch, transaction and persistence decisions. The
draft and the isolated revision are returned together or neither is returned.
-/
namespace Noema.Api.Candidate
open Noema.Json

/-- Compare the entire preview report, including obligations and the two
separate impact sets that are projected together in the public JSON. The
caller checks the result snapshot against the staged revision separately. -/
def report (p : Preview) : Preview := {p with result := Snapshot.empty}

def checkReport (base : Snapshot) (t : Txn) (stored : Preview) : Bool :=
  Persist.encPreview (report stored) == Persist.encPreview (report (Txn.preview verifier base t))

/-- Equality uses the lossless persistence encoding, not a digest or the
abbreviated rendering of a proposal returned by the RPC interface. -/
theorem checkReport_sound {base : Snapshot} {t : Txn} {stored : Preview}
    (h : checkReport base t stored = true) :
    report stored = report (Txn.preview verifier base t) := by
  unfold checkReport at h
  have eq := eq_of_beq h
  have decoded := Persist.decPreview_enc (report stored) []
  rw [eq, Persist.decPreview_enc] at decoded
  exact (congrArg Prod.fst (Option.some.inj decoded)).symm

/-- The revision stores a second view of the verdicts. Match every key and
status, in commit order, against the draft whose metadata we replay. -/
def checkStagedReport (base : Snapshot) (pr : Proposal) (info : RevInfo) : Bool :=
  checkReport base pr.txn pr.preview && decide (info.summary = Txn.summaryOf pr.preview.verified)

theorem checkStagedReport_sound {base : Snapshot} {pr : Proposal} {info : RevInfo}
    (h : checkStagedReport base pr info = true) :
    info.summary = Txn.summaryOf (Txn.preview verifier base pr.txn).verified := by
  obtain ⟨replayed, matched⟩ := Bool.and_eq_true_iff.mp h
  have verdicts := congrArg Preview.verified (checkReport_sound replayed)
  exact (of_decide_eq_true matched).trans (congrArg Txn.summaryOf verdicts)

structure Intent where
  base : RevId
  snapshot : String
  root : ObjId
  rootContent : String
  target : ObjId
  targetContent : String
  branch : String
  intent : String
  rule : J

/-- The installed rule authenticates the target's membership in its root.
It can supply neither arbitrary operations nor a role, approvals or evidence. -/
structure Rule where
  name : String
  summary : String
  construct : Snapshot → Intent → DefDecl → Except String (Expr × J)

def fields (p : J) (allowed : List String) : Except String Unit := do
  let .obj kvs := p | throw "expected an object"
  let keys := kvs.map Prod.fst
  unless keys.length == allowed.length && keys.eraseDups.length == keys.length &&
      keys.all allowed.contains do throw "missing, duplicate or unknown field"

private def read (p : J) : R (Intent × Bool) := do
  liftD (fields p ["mode","base","snapshot","root","rootContent","target","targetContent",
    "branch","intent","authorizedChanges","rule"])
  let mode ← pStr p "mode"
  unless mode == "preview" || mode == "stage" do fail eParams "expected preview or stage"
  let some base := (← param p "base").getNat? | fail eParams "expected a base revision"
  let target ← pStr p "target"
  let .arr [.str only] ← param p "authorizedChanges" | fail eRejected "authorize exactly one target"
  unless only == target do fail eRejected "target outside isolated edit scope"
  let intent ← pStr p "intent"
  let branch ← pStr p "branch"
  unless !intent.trimAscii.isEmpty && branch.startsWith "candidate/" &&
      !(branch.drop "candidate/".length).isEmpty && !branch.contains '\x00' do
    fail eParams "expected an intent and a fresh candidate/ branch"
  return (⟨base, ← pStr p "snapshot", ← pStr p "root", ← pStr p "rootContent", target,
    ← pStr p "targetContent", branch, intent, ← param p "rule"⟩, mode == "stage")

private def checked (x : Except Rejection α) : R α :=
  x.mapError fun why => (eRejected, "isolated edit rejected", encRejection why)

/-- Across the three store operations, every old revision and every
pre-existing branch is preserved. No assumption on the plugin is needed. -/
theorem isolation {s fork pending next : Store} {v : Verifier} {p : CommitPolicy}
    {t : Txn} {pid rev : Nat}
    (hf : s.createBranch t.branch t.base = .ok fork)
    (hp : fork.propose v { t with draft := true } = .ok (pending,pid))
    (hc : Txn.commit v p pending t = .ok (next,rev)) :
    (∀ id r, s.getRev id = some r → next.getRev id = some r) ∧
    (∀ b h, s.head b = some h → next.head b = some h) := by
  have fresh : (s.head t.branch).isSome = false := by
    unfold Store.createBranch at hf
    split at hf
    · contradiction
    · simp_all only [Bool.not_eq_true]
  unfold Store.propose at hp
  split at hp
  · contradiction
  · simp only [Except.ok.injEq, Prod.mk.injEq] at hp
    obtain ⟨rfl,_⟩ := hp
    constructor
    · intro id r hr
      apply Txn.commit_immutable hc
      change fork.getRev id = some r
      simpa only [Store.getRev, Store.createBranch_revs hf] using hr
    · intro b h hh
      have hb : b ≠ t.branch := by
        intro eq
        rw [← eq, hh] at fresh
        contradiction
      rw [Txn.branch_isolation hc hb]
      exact (Store.createBranch_other hf hb).trans hh

/-- Bind the proposal allocated by this stage to its immutable revision.
Preview predicts the next id without reserving it. -/
def record (rule : Rule) (pid : Nat) (i : Intent) (after : SemObject) (binding : J) : J :=
  .obj [("method",.str rule.name),("proposal",.num pid),("base",.num i.base),("snapshot",.str i.snapshot),
    ("root",.str i.root),("rootContent",.str i.rootContent),("target",.str i.target),
    ("targetContent",.str i.targetContent),("newContent",.str (Hash.contentIdOfBA after).hex),
    ("branch",.str i.branch),("intent",.str i.intent),("role",.str "agent"),
    ("authorizedChanges",strs [i.target]),("rule",i.rule),("binding",binding),
    ("promotionAuthorized",.bool false)]

/-- Use the existing agent role. Consent to change one definition only
applies to the fresh branch. The main head and every pre-existing branch
are outside the operation's write set. -/
def run (rule : Rule) (st : ApiState) (p : J) : R (ApiState × J) := do
  let (i,stage) ← read p
  let s := st.store
  unless s.head Store.mainBranch == some i.base && i.base > 1 do fail eRejected "stale or genesis base"
  let some parent := s.getRev i.base | fail eNotFound "unknown parent"
  unless parent.snapId.hex == i.snapshot do fail eRejected "stale snapshot identity"
  unless st.policy.writable "agent" i.target && (genesisSnapshot.get? i.target).isNone do
    fail eRejected "unauthorized definition"
  let fork ← checked (s.createBranch i.branch i.base)
  if (s.findProposal s.nextProposal).isSome then fail eRejected "ambiguous proposal id"
  let snap := parent.snapshot
  let some root := snap.get? i.root | fail eNotFound "unknown root"
  let some (.defn before) := snap.get? i.target | fail eRejected "expected a stored definition"
  unless (Hash.contentIdOfBA root).hex == i.rootContent &&
      (Hash.contentIdOfBA (.defn before)).hex == i.targetContent do
    fail eRejected "stale root or target identity"
  let (body,binding) ← (rule.construct snap i before).mapError fun msg => (eRejected,msg,.null)
  let after := SemObject.defn { before with body }
  if Hash.sameContent (.defn before) after then fail eRejected "unchanged definition"
  let record := record rule s.nextProposal i after binding
  let txn : Txn := {
    branch := i.branch, base := i.base, ops := [.put i.target after],
    author := "agent", role := "agent", time := s.clock, authorizedChanges := [i.target],
    message := candidateMarker s.revs.length ++ record.render }
  let (pending,pid) ← checked (fork.propose verifier { txn with draft := true })
  unless pid == s.nextProposal do fail eRejected "unexpected proposal identity"
  let some pr := pending.findProposal pid | fail eRejected "missing draft"
  let report := [("change",record),("preview",encPreview pr.preview)]
  if !stage then return (st,.obj (("state",.str "preview") :: report))
  let (next,rev) ← checked (Txn.commit verifier st.policy pending txn)
  return ({ st with store := next }, .obj ([("state",.str "pending"),("proposal",.num pid),
    ("rev",.num rev),("verified",.bool false)] ++ report))

end Noema.Api.Candidate
