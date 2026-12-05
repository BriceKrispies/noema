import Noema.Txn.Pipeline
/-!
# Proposals (pull-request replacement)

`propose` stores a transaction with its preview report as a pending proposal;
reviewers `approve` (never the author, at most once each) or `rejectProposal`;
`land` commits an open proposal through the ordinary pipeline with the
proposal's approvals, so a policy that requires approval is enforced by the
same acceptance gate as direct commits (`land_requires_approval`), and every
commit theorem applies to landing (`land_commit`).
-/
namespace Noema
namespace Store

def findProposal (s : Store) (pid : Nat) : Option Proposal := s.proposals.find? (·.id == pid)

def updateProposal (s : Store) (pid : Nat) (f : Proposal → Proposal) : Store :=
  { s with proposals := s.proposals.map fun p => if p.id = pid then f p else p }

theorem updateProposal_getRev (s : Store) (pid : Nat) (f : Proposal → Proposal) (i : RevId) :
    (s.updateProposal pid f).getRev i = s.getRev i := rfl

theorem updateProposal_head (s : Store) (pid : Nat) (f : Proposal → Proposal) (b : String) :
    (s.updateProposal pid f).head b = s.head b := rfl

/-- Store a transaction with its preview (against its base revision) as a pending proposal. -/
def propose (V : Verifier) (s : Store) (t : Txn) : Except Rejection (Store × Nat) :=
  match Txn.previewIn V s t with
  | .error r => .error r
  | .ok pv =>
    let p : Proposal := { id := s.nextProposal, txn := t, preview := pv, approvals := [], state := .pending }
    .ok ({ s with proposals := s.proposals ++ [p], nextProposal := s.nextProposal + 1 }, s.nextProposal)

def isClosed : PState → Bool
  | .rejected => true
  | .landed => true
  | _ => false

def approve (P : CommitPolicy) (s : Store) (pid : Nat) (approver : String) : Except Rejection Store :=
  match s.findProposal pid with
  | none => .error (.proposal "no such proposal")
  | some p =>
    if isClosed p.state then .error (.proposal "proposal is closed")
    else if approver = p.txn.author then .error (.proposal "authors cannot approve their own proposal")
    else if p.approvals.contains approver then .error (.proposal "already approved")
    else .ok (s.updateProposal pid fun q =>
      { q with approvals := p.approvals ++ [approver],
               state := if P.approvalsNeeded ≤ p.approvals.length + 1 then .approved else .pending })

def rejectProposal (s : Store) (pid : Nat) : Except Rejection Store :=
  match s.findProposal pid with
  | none => .error (.proposal "no such proposal")
  | some p =>
    if isClosed p.state then .error (.proposal "proposal is closed")
    else .ok (s.updateProposal pid fun q => { q with state := .rejected })

/-- Commit an open proposal with its approvals; mark it landed. -/
def land (V : Verifier) (P : CommitPolicy) (s : Store) (pid : Nat) : Except Rejection (Store × RevId) :=
  match s.findProposal pid with
  | none => .error (.proposal "no such proposal")
  | some p =>
    if isClosed p.state then .error (.proposal "proposal is closed")
    else
      match Txn.commitWith V P p.approvals s p.txn with
      | .error r => .error r
      | .ok (s', id) => .ok (s'.updateProposal pid (fun q => { q with state := .landed }), id)

/-- Landing is an ordinary commit of the proposal's transaction (so every
commit theorem applies), followed by a proposal-state update that changes no
revision or branch. -/
theorem land_commit {V : Verifier} {P : CommitPolicy} {s s'' : Store} {pid : Nat} {id : RevId}
    (h : s.land V P pid = .ok (s'', id)) :
    ∃ p s', s.findProposal pid = some p ∧ isClosed p.state = false ∧
      Txn.commitWith V P p.approvals s p.txn = .ok (s', id) ∧
      s'' = s'.updateProposal pid (fun q => { q with state := .landed }) := by
  unfold land at h
  split at h
  · simp at h
  · next p hp =>
    split at h
    · simp at h
    · next hcl =>
      split at h
      · simp at h
      · next s' id' hc =>
        simp only [Except.ok.injEq, Prod.mk.injEq] at h
        obtain ⟨h1, h2⟩ := h
        subst h2
        exact ⟨p, s', hp, by simpa using hcl, hc, h1.symm⟩

/-- **Approval is enforced**: a landed proposal had at least the number of
approvals the policy requires. -/
theorem land_requires_approval {V : Verifier} {P : CommitPolicy} {s s'' : Store} {pid : Nat} {id : RevId}
    (h : s.land V P pid = .ok (s'', id)) :
    ∃ p, s.findProposal pid = some p ∧ P.approvalsNeeded ≤ p.approvals.length := by
  obtain ⟨p, _, hp, _, hc, _⟩ := land_commit h
  obtain ⟨_, _, _, _, hg, _⟩ := Txn.commitWith_ok hc
  exact ⟨p, hp, hg.approved⟩

/-- Authors never approve their own proposals. -/
theorem approve_not_author {P : CommitPolicy} {s s' : Store} {pid : Nat} {approver : String}
    (h : s.approve P pid approver = .ok s') :
    ∃ p, s.findProposal pid = some p ∧ approver ≠ p.txn.author ∧ approver ∉ p.approvals := by
  unfold approve at h
  split at h
  · simp at h
  · next p hp =>
    split at h
    · simp at h
    · split at h
      · simp at h
      · next hne =>
        split at h
        · simp at h
        · next hnc => exact ⟨p, hp, hne, by simpa using hnc⟩

end Store
end Noema
