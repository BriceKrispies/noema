import Noema.Rev.Store
import Noema.Persist.Hex
/-!
# Canonical encodings of the store's extra records

`Noema.Canon` encodes snapshots and objects.  A persisted store also holds
revision metadata, transactions, previews and proposals; this module gives
each of them a canonical byte encoding built from the same primitives
(`encNat`, `encStr`, `encList`), with a prefix decoder and a round-trip
theorem (`rt_*`).  Nothing here is hashed: these records are identified by
the revision or proposal that owns them.
-/
namespace Noema.Persist
open Noema.Canon

/-! ## Combinators -/

def encPair {α β : Type} (ea : α → Bytes) (eb : β → Bytes) (p : α × β) : Bytes := ea p.1 ++ eb p.2

def decPair {α β : Type} (da : Dec α) (db : Dec β) : Dec (α × β) := fun bs => do
  let (a, r) ← da bs
  let (b, r) ← db r
  some ((a, b), r)

@[simp] theorem decPair_enc {α β : Type} {ea : α → Bytes} {eb : β → Bytes} {da : Dec α} {db : Dec β}
    (ha : RT ea da) (hb : RT eb db) (p : α × β) (rest : Bytes) :
    decPair da db (encPair ea eb p ++ rest) = some (p, rest) := by
  have ha' : ∀ x r, da (ea x ++ r) = some (x, r) := ha
  have hb' : ∀ x r, db (eb x ++ r) = some (x, r) := hb
  cases p with
  | mk a b => simp [encPair, decPair, List.append_assoc, ha', hb']

@[simp] theorem rt_pair {α β : Type} {ea : α → Bytes} {eb : β → Bytes} {da : Dec α} {db : Dec β}
    (ha : RT ea da) (hb : RT eb db) : RT (encPair ea eb) (decPair da db) :=
  fun p rest => decPair_enc ha hb p rest

def encOpt {α : Type} (e : α → Bytes) : Option α → Bytes
  | none => encNat 0
  | some a => encNat 1 ++ e a

def decOpt {α : Type} (d : Dec α) : Dec (Option α) := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (none, r)
  | 1 => do let (a, r) ← d r; some (some a, r)
  | _ => none

@[simp] theorem decOpt_enc {α : Type} {e : α → Bytes} {d : Dec α} (h : RT e d) (x : Option α) (rest : Bytes) :
    decOpt d (encOpt e x ++ rest) = some (x, rest) := by
  cases x with
  | none => simp [encOpt, decOpt]
  | some a =>
    have h' : ∀ x r, d (e x ++ r) = some (x, r) := h
    simp [encOpt, decOpt, List.append_assoc, h']

@[simp] theorem rt_opt {α : Type} {e : α → Bytes} {d : Dec α} (h : RT e d) : RT (encOpt e) (decOpt d) :=
  fun x rest => decOpt_enc h x rest

/-! ## Revision metadata -/

abbrev encPropStatus : PropId × VStatus → Bytes := encPair encStr encVStatus
abbrev decPropStatus : Dec (PropId × VStatus) := decPair decStr decVStatus
@[simp] theorem rt_propStatus : RT encPropStatus decPropStatus := rt_pair rt_str rt_vstatus

def encRevInfo (i : RevInfo) : Bytes :=
  encStr i.author ++ encStr i.message ++ encNat i.time ++ encNat i.txnId ++
    encList encPropStatus i.summary

def decRevInfo : Dec RevInfo := fun bs => do
  let (a, r) ← decStr bs
  let (m, r) ← decStr r
  let (t, r) ← decNat r
  let (x, r) ← decNat r
  let (s, r) ← decList decPropStatus r
  some ({ author := a, message := m, time := t, txnId := x, summary := s }, r)

@[simp] theorem decRevInfo_enc (x : RevInfo) (rest : Bytes) :
    decRevInfo (encRevInfo x ++ rest) = some (x, rest) := by
  cases x
  simp [encRevInfo, decRevInfo, List.append_assoc]

@[simp] theorem rt_revInfo : RT encRevInfo decRevInfo := decRevInfo_enc

/-- Parent lists. -/
def encParents (ps : List RevId) : Bytes := encList encNat ps
def decParents : Dec (List RevId) := decList decNat
@[simp] theorem rt_parents : RT encParents decParents := by
  intro ps rest; simp [encParents, decParents]

/-! ## Operations and transactions -/

def encOp : Op → Bytes
  | .put id o => encNat 0 ++ encStr id ++ encObject o
  | .remove id => encNat 1 ++ encStr id

def decOp : Dec Op := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do
    let (id, r) ← decStr r
    let (o, r) ← decObject r
    some (.put id o, r)
  | 1 => do let (id, r) ← decStr r; some (.remove id, r)
  | _ => none

@[simp] theorem decOp_enc (x : Op) (rest : Bytes) :
    decOp (encOp x ++ rest) = some (x, rest) := by
  cases x <;> simp [encOp, decOp, List.append_assoc]

@[simp] theorem rt_op : RT encOp decOp := decOp_enc

abbrev encPropEv : PropId × Evidence → Bytes := encPair encStr encEvidence
abbrev decPropEv : Dec (PropId × Evidence) := decPair decStr decEvidence
@[simp] theorem rt_propEv : RT encPropEv decPropEv := rt_pair rt_str rt_evidence

def encTxn (t : Txn) : Bytes :=
  encStr t.branch ++ encNat t.base ++ encList encNat t.extraParents ++ encList encOp t.ops ++
    encStr t.author ++ encStr t.role ++ encStr t.message ++ encNat t.time ++
    encList encStr t.authorizedChanges ++ encList encStr t.protectedContracts ++
    encList encStr t.requiredProps ++ encList encPropEv t.evidence ++ encBool t.draft

def decTxn : Dec Txn := fun bs => do
  let (branch, r) ← decStr bs
  let (base, r) ← decNat r
  let (ep, r) ← decList decNat r
  let (ops, r) ← decList decOp r
  let (author, r) ← decStr r
  let (role, r) ← decStr r
  let (message, r) ← decStr r
  let (time, r) ← decNat r
  let (ac, r) ← decList decStr r
  let (pc, r) ← decList decStr r
  let (rp, r) ← decList decStr r
  let (ev, r) ← decList decPropEv r
  let (draft, r) ← decBool r
  some ({ branch, base, extraParents := ep, ops, author, role, message, time,
          authorizedChanges := ac, protectedContracts := pc, requiredProps := rp,
          evidence := ev, draft }, r)

@[simp] theorem decTxn_enc (x : Txn) (rest : Bytes) :
    decTxn (encTxn x ++ rest) = some (x, rest) := by
  cases x
  simp [encTxn, decTxn, List.append_assoc]

@[simp] theorem rt_txn : RT encTxn decTxn := decTxn_enc

/-! ## Previews -/

open Check in
def encDiag : Diag → Bytes
  | .unboundVar i n => encNat 0 ++ encNat i ++ encNat n
  | .mismatch e a p => encNat 1 ++ encTy e ++ encTy a ++ encStr p
  | .unknownDef d => encNat 2 ++ encStr d
  | .unknownType t => encNat 3 ++ encStr t
  | .unknownEffect o => encNat 4 ++ encStr o
  | .defArity d e a => encNat 5 ++ encStr d ++ encNat e ++ encNat a
  | .typeArity t e a => encNat 6 ++ encStr t ++ encNat e ++ encNat a
  | .argCount p e a => encNat 7 ++ encStr p ++ encNat e ++ encNat a
  | .ctorOutOfRange t c n => encNat 8 ++ encStr t ++ encNat c ++ encNat n
  | .altsCount e a => encNat 9 ++ encNat e ++ encNat a
  | .emptyCase => encNat 10
  | .effectNotPermitted o ps => encNat 11 ++ encStr o ++ encList encStr ps
  | .latentNotSubset l ps => encNat 12 ++ encList encStr l ++ encList encStr ps
  | .notFunction t => encNat 13 ++ encTy t
  | .notAdt t => encNat 14 ++ encTy t
  | .effSigNotClosed o => encNat 15 ++ encStr o
  | .tvarOutOfRange i b p => encNat 16 ++ encNat i ++ encNat b ++ encStr p
  | .foreignSig i w => encNat 17 ++ encStr i ++ encStr w
  | .toolDecl i w => encNat 18 ++ encStr i ++ encStr w
  | .primitiveDecl i w => encNat 19 ++ encStr i ++ encStr w
  | .cmdSchemaDecl i w => encNat 20 ++ encStr i ++ encStr w

open Check in
def decDiag : Dec Diag := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => do let (i, r) ← decNat r; let (n, r) ← decNat r; some (.unboundVar i n, r)
  | 1 => do
    let (e, r) ← decTy r; let (a, r) ← decTy r; let (p, r) ← decStr r
    some (.mismatch e a p, r)
  | 2 => do let (d, r) ← decStr r; some (.unknownDef d, r)
  | 3 => do let (d, r) ← decStr r; some (.unknownType d, r)
  | 4 => do let (d, r) ← decStr r; some (.unknownEffect d, r)
  | 5 => do
    let (d, r) ← decStr r; let (e, r) ← decNat r; let (a, r) ← decNat r
    some (.defArity d e a, r)
  | 6 => do
    let (d, r) ← decStr r; let (e, r) ← decNat r; let (a, r) ← decNat r
    some (.typeArity d e a, r)
  | 7 => do
    let (d, r) ← decStr r; let (e, r) ← decNat r; let (a, r) ← decNat r
    some (.argCount d e a, r)
  | 8 => do
    let (d, r) ← decStr r; let (e, r) ← decNat r; let (a, r) ← decNat r
    some (.ctorOutOfRange d e a, r)
  | 9 => do let (e, r) ← decNat r; let (a, r) ← decNat r; some (.altsCount e a, r)
  | 10 => some (.emptyCase, r)
  | 11 => do let (o, r) ← decStr r; let (ps, r) ← decList decStr r; some (.effectNotPermitted o ps, r)
  | 12 => do let (l, r) ← decList decStr r; let (ps, r) ← decList decStr r; some (.latentNotSubset l ps, r)
  | 13 => do let (x, r) ← decTy r; some (.notFunction x, r)
  | 14 => do let (x, r) ← decTy r; some (.notAdt x, r)
  | 15 => do let (x, r) ← decStr r; some (.effSigNotClosed x, r)
  | 16 => do
    let (i, r) ← decNat r; let (b, r) ← decNat r; let (p, r) ← decStr r
    some (.tvarOutOfRange i b p, r)
  | 17 => do let (i, r) ← decStr r; let (w, r) ← decStr r; some (.foreignSig i w, r)
  | 18 => do let (i, r) ← decStr r; let (w, r) ← decStr r; some (.toolDecl i w, r)
  | 19 => do let (i, r) ← decStr r; let (w, r) ← decStr r; some (.primitiveDecl i w, r)
  | 20 => do let (i, r) ← decStr r; let (w, r) ← decStr r; some (.cmdSchemaDecl i w, r)
  | _ => none

@[simp] theorem decDiag_enc (x : Check.Diag) (rest : Bytes) :
    decDiag (encDiag x ++ rest) = some (x, rest) := by
  cases x <;> simp [encDiag, decDiag, List.append_assoc]

@[simp] theorem rt_diag : RT encDiag decDiag := decDiag_enc

abbrev encObjDiag : ObjId × Check.Diag → Bytes := encPair encStr encDiag
abbrev decObjDiag : Dec (ObjId × Check.Diag) := decPair decStr decDiag
@[simp] theorem rt_objDiag : RT encObjDiag decObjDiag := rt_pair rt_str rt_diag

def encProblem : Problem → Bytes
  | .emptyId => encNat 0
  | .removeMissing id => encNat 1 ++ encStr id
  | .notWF => encNat 2
  | .danglingRef a b => encNat 3 ++ encStr a ++ encStr b
  | .typeErrors ds => encNat 4 ++ encList encObjDiag ds
  | .requiredMissing p => encNat 5 ++ encStr p

def decProblem : Dec Problem := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (.emptyId, r)
  | 1 => do let (x, r) ← decStr r; some (.removeMissing x, r)
  | 2 => some (.notWF, r)
  | 3 => do let (a, r) ← decStr r; let (b, r) ← decStr r; some (.danglingRef a b, r)
  | 4 => do let (ds, r) ← decList decObjDiag r; some (.typeErrors ds, r)
  | 5 => do let (x, r) ← decStr r; some (.requiredMissing x, r)
  | _ => none

@[simp] theorem decProblem_enc (x : Problem) (rest : Bytes) :
    decProblem (encProblem x ++ rest) = some (x, rest) := by
  cases x <;> simp [encProblem, decProblem, List.append_assoc]

@[simp] theorem rt_problem : RT encProblem decProblem := decProblem_enc

def changeClassToNat : ChangeClass → Nat
  | .added => 0 | .removed => 1 | .structural => 2 | .annotation => 3 | .behavioural => 4
def changeClassOfNat? : Nat → Option ChangeClass
  | 0 => some .added | 1 => some .removed | 2 => some .structural | 3 => some .annotation
  | 4 => some .behavioural | _ => none
def encChangeClass (c : ChangeClass) : Bytes := encNat (changeClassToNat c)
def decChangeClass : Dec ChangeClass := fun bs => do
  let (n, r) ← decNat bs
  let c ← changeClassOfNat? n
  some (c, r)
@[simp] theorem decChangeClass_enc (x : ChangeClass) (rest : Bytes) :
    decChangeClass (encChangeClass x ++ rest) = some (x, rest) := by
  cases x <;> simp [encChangeClass, decChangeClass, changeClassToNat, changeClassOfNat?]

@[simp] theorem rt_changeClass : RT encChangeClass decChangeClass := decChangeClass_enc

abbrev encClassEntry : ObjId × ChangeClass → Bytes := encPair encStr encChangeClass
abbrev decClassEntry : Dec (ObjId × ChangeClass) := decPair decStr decChangeClass
@[simp] theorem rt_classEntry : RT encClassEntry decClassEntry := rt_pair rt_str rt_changeClass

def encAnalysis (a : Analysis) : Bytes :=
  encList encClassEntry a.classes ++ encList encStr a.changed ++ encList encStr a.affectedOld ++
    encList encStr a.affectedNew ++ encList encStr a.newHostOps

def decAnalysis : Dec Analysis := fun bs => do
  let (c, r) ← decList decClassEntry bs
  let (ch, r) ← decList decStr r
  let (ao, r) ← decList decStr r
  let (an, r) ← decList decStr r
  let (nh, r) ← decList decStr r
  some ({ classes := c, changed := ch, affectedOld := ao, affectedNew := an, newHostOps := nh }, r)

@[simp] theorem decAnalysis_enc (x : Analysis) (rest : Bytes) :
    decAnalysis (encAnalysis x ++ rest) = some (x, rest) := by
  cases x
  simp [encAnalysis, decAnalysis, List.append_assoc]

@[simp] theorem rt_analysis : RT encAnalysis decAnalysis := decAnalysis_enc

def encObKind : ObKind → Bytes
  | .contract => encNat 0
  | .required => encNat 1
  | .reverify => encNat 2
  | .equivalence o => encNat 3 ++ encStr o

def decObKind : Dec ObKind := fun bs => do
  let (t, r) ← decNat bs
  match t with
  | 0 => some (.contract, r)
  | 1 => some (.required, r)
  | 2 => some (.reverify, r)
  | 3 => do let (o, r) ← decStr r; some (.equivalence o, r)
  | _ => none

@[simp] theorem decObKind_enc (x : ObKind) (rest : Bytes) :
    decObKind (encObKind x ++ rest) = some (x, rest) := by
  cases x <;> simp [encObKind, decObKind, List.append_assoc]

@[simp] theorem rt_obKind : RT encObKind decObKind := decObKind_enc

def encObligation (o : TxnObligation) : Bytes := encStr o.key ++ encObKind o.kind ++ encOpt encProp o.stmt
def decObligation : Dec TxnObligation := fun bs => do
  let (k, r) ← decStr bs
  let (kd, r) ← decObKind r
  let (s, r) ← decOpt decProp r
  some ({ key := k, kind := kd, stmt := s }, r)
@[simp] theorem decObligation_enc (x : TxnObligation) (rest : Bytes) :
    decObligation (encObligation x ++ rest) = some (x, rest) := by
  cases x
  simp [encObligation, decObligation, List.append_assoc]

@[simp] theorem rt_obligation : RT encObligation decObligation := decObligation_enc

def encVerified (v : Verified) : Bytes := encObligation v.ob ++ encVStatus v.status ++ encStr v.msg
def decVerified : Dec Verified := fun bs => do
  let (o, r) ← decObligation bs
  let (s, r) ← decVStatus r
  let (m, r) ← decStr r
  some ({ ob := o, status := s, msg := m }, r)
@[simp] theorem decVerified_enc (x : Verified) (rest : Bytes) :
    decVerified (encVerified x ++ rest) = some (x, rest) := by
  cases x
  simp [encVerified, decVerified, List.append_assoc]

@[simp] theorem rt_verified : RT encVerified decVerified := decVerified_enc

def encDiff (d : Diff) : Bytes :=
  encList encStr d.added ++ encList encStr d.removed ++ encList encStr d.changed
def decDiff : Dec Diff := fun bs => do
  let (a, r) ← decList decStr bs
  let (rm, r) ← decList decStr r
  let (c, r) ← decList decStr r
  some ({ added := a, removed := rm, changed := c }, r)
@[simp] theorem decDiff_enc (x : Diff) (rest : Bytes) :
    decDiff (encDiff x ++ rest) = some (x, rest) := by
  cases x
  simp [encDiff, decDiff, List.append_assoc]

@[simp] theorem rt_diff : RT encDiff decDiff := decDiff_enc

def encPreview (p : Preview) : Bytes :=
  encSnapshot p.result ++ encDiff p.diff ++ encList encProblem p.problems ++
    encAnalysis p.analysis ++ encList encObligation p.obligations ++ encList encVerified p.verified
def decPreview : Dec Preview := fun bs => do
  let (res, r) ← decSnapshot bs
  let (d, r) ← decDiff r
  let (ps, r) ← decList decProblem r
  let (a, r) ← decAnalysis r
  let (ob, r) ← decList decObligation r
  let (v, r) ← decList decVerified r
  some ({ result := res, diff := d, problems := ps, analysis := a, obligations := ob, verified := v }, r)
@[simp] theorem decPreview_enc (x : Preview) (rest : Bytes) :
    decPreview (encPreview x ++ rest) = some (x, rest) := by
  cases x
  simp [encPreview, decPreview, List.append_assoc]

@[simp] theorem rt_preview : RT encPreview decPreview := decPreview_enc

/-! ## Proposals -/

def pstateToNat : PState → Nat
  | .pending => 0 | .approved => 1 | .rejected => 2 | .landed => 3
def pstateOfNat? : Nat → Option PState
  | 0 => some .pending | 1 => some .approved | 2 => some .rejected | 3 => some .landed | _ => none
def encPState (c : PState) : Bytes := encNat (pstateToNat c)
def decPState : Dec PState := fun bs => do
  let (n, r) ← decNat bs
  let c ← pstateOfNat? n
  some (c, r)
@[simp] theorem decPState_enc (x : PState) (rest : Bytes) :
    decPState (encPState x ++ rest) = some (x, rest) := by
  cases x <;> simp [encPState, decPState, pstateToNat, pstateOfNat?]

@[simp] theorem rt_pstate : RT encPState decPState := decPState_enc

def encProposal (p : Proposal) : Bytes :=
  encNat p.id ++ encTxn p.txn ++ encPreview p.preview ++ encList encStr p.approvals ++ encPState p.state
def decProposal : Dec Proposal := fun bs => do
  let (i, r) ← decNat bs
  let (t, r) ← decTxn r
  let (pv, r) ← decPreview r
  let (ap, r) ← decList decStr r
  let (st, r) ← decPState r
  some ({ id := i, txn := t, preview := pv, approvals := ap, state := st }, r)
@[simp] theorem decProposal_enc (x : Proposal) (rest : Bytes) :
    decProposal (encProposal x ++ rest) = some (x, rest) := by
  cases x
  simp [encProposal, decProposal, List.append_assoc]

@[simp] theorem rt_proposal : RT encProposal decProposal := decProposal_enc

/-- Text of the state column of a proposal row. -/
def pstateName : PState → String
  | .pending => "pending" | .approved => "approved" | .rejected => "rejected" | .landed => "landed"

end Noema.Persist
