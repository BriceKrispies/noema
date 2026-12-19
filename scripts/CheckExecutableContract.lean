import Noema.Ingest.ExecutableContract
import Noema.Ingest.ScalarCoverage
import Noema.Ingest.Translation
import Noema.Graph.SnapshotFacts

/- Run with lake env lean -DwarningAsError=true scripts/CheckExecutableContract.lean.
   A one-byte source language has two spellings of identity and a constant
   zero instruction. All three translations are correct in isolation. -/
open Noema Noema.Ingest Noema.Ingest.FormalCoverage Noema.Ingest.PairedLedger
open Noema.Ingest.ExecutableContract Noema.Layer1 Noema.Parallel

namespace ExecutableControls

private inductive Op where
  | identity | copy | zero

private def token : Op → UInt8
  | .identity => 0
  | .copy => 1
  | .zero => 2

private def body : Op → Expr
  | .identity => .var 0
  | .copy => .letE (.var 0) (.var 0)
  | .zero => .lit (.int 0)

private def decl (i : Op) : DefDecl :=
  ⟨0, .arrow .int [] .int, .fn .int [] .int (body i)⟩

private def src (i : Op) : SourceDecl :=
  sourceOf "fixture" ⟨"code", "100644", blobIdOf ⟨#[token i]⟩, [token i]⟩

private def interpret (s : SourceDecl) (x : Int) := if s.bytes = [2] then 0 else x

private def contract : FunctionSpec where
  Input := Int
  Output := Int
  exampleInput := 0
  domains := [.int]
  codomain := .int
  arguments x := [.lit (.int x)]
  result x := .lit (.int x)
  source := interpret
  translation := decl .identity

private def spec (i : Op) := {contract with translation := decl i}

private def subject (i : Op) : Subject :=
  ⟨"code", "evaluate the instruction", .executable (spec i), []⟩

private def snapshot (i : Op) :=
  Snapshot.empty.insert (sourceKey (src i)) (.source (src i)) |>.insert "f" (.defn (decl i))

private def context (i : Op) : Reference :=
  ⟨⟨(Hash.snapshotId (snapshot i)).hex, "fixture", "none", "pure", "int", "value",
      "byte-v1", "kernel", "none"⟩,
    snapshot i, OMap.empty.insert "code" (src i), [("f", subject i)]⟩

private theorem file (i : Op) : (context i).files.get? (subject i).owner = some (src i) := by
  simp only [context, subject, OMap.get?_eq_lookup, OMap.toList_insert, lookup_insertL_self]

private theorem live (i : Op) : (snapshot i).get? "f" = some (.defn (decl i)) :=
  Snapshot.get?_insert_self ..

private theorem all (i : Op) (s : Snapshot) (source : SourceDecl)
    (bytes : source.bytes = [token i]) (hd : s.toProgram.def? "f" = some (decl i)) :
    AllInputs s "f" source (spec i) where
  monomorphic := rfl
  signature := rfl
  saturated := by simp [spec, contract]
  noCallbacks := by simp [spec, contract]
  argumentData := by
    intro x v mem
    obtain rfl := List.mem_singleton.mp mem
    rfl
  resultData := by intro y; rfl
  inputs := by simp [Function.Injective, spec, contract]
  outputs := by simp [Function.Injective, spec, contract]
  wellTyped x := intArgs_iff.mpr ⟨x, rfl⟩
  exhaustive _ := intArgs_iff.mp
  resultTyped y := .lit (l := .int y)
  agrees := by
    intro x
    change ∃ fuel, (run s.toProgram fuel (callConfig "f" [.lit (.int x)])).1 =
      .value (.lit (.int (interpret source x)))
    unfold interpret
    rw [bytes]
    refine unary_run (a := .int) (b := .int) (body := body i) hd ?_ ?_
    · cases i <;> rfl
    · cases i
      · exact ev_var rfl
      · exact ev_let (ev_var rfl) (ev_var rfl)
      · exact ev_lit

private theorem canonical (i : Op) :
    sourceObject "fixture" "100644" "code" ⟨#[token i]⟩ = .source (src i) := by
  have bytes : (ByteArray.mk #[token i]).toList = [token i] := by
    rw [ByteArray.toList, ByteArray.toList.loop, ite_eq_left (by change 0 < 1; decide),
      ByteArray.toList.loop, ite_eq_right (by change ¬ 1 < 1; decide)]
    rfl
  unfold sourceObject
  rw [bytes]
  rfl

private theorem stored (s : SourceDecl) (d : DefDecl) :
    ((Snapshot.empty.insert (sourceKey s) (.source s)).insert "f" (.defn d)).get?
      (sourceKey s) = some (.source s) := by
  have ne : sourceKey s ≠ "f" := by
    intro h
    have head := congrArg (fun k => k.toList.take 1) h
    simp [sourceKey, sourceId, String.toList_append, List.append_assoc] at head
    exact (by decide : ['s'] ≠ ['f']) head
  rw [Snapshot.get?_insert_ne _ _ ne, Snapshot.get?_insert_self]

private theorem proofAt (i : Op) (a : Reference) (s : SourceDecl)
    (atFile : a.files.get? (subject i).owner = some s)
    (path : s.path = "code") (repo : s.repo = "fixture") (mode : s.mode = "100644")
    (bytes : s.bytes = [token i])
    (original : sourceObject "fixture" "100644" "code" ⟨#[token i]⟩ = .source s)
    (sourceLive : a.snapshot.get? (sourceKey s) = some (.source s))
    (definition : a.snapshot.get? "f" = some (.defn (decl i))) :
    Accurate a "f" (subject i) := by
  have hd : a.snapshot.toProgram.def? "f" = some (decl i) := by
    simp only [Snapshot.toProgram, definition]
  refine ⟨s, .defn (decl i), atFile, path, ?_, sourceLive, definition, rfl,
    all i a.snapshot s bytes hd⟩
  rw [path, repo, mode, bytes]
  exact original

private theorem proof (i : Op) : Accurate (context i) "f" (subject i) :=
  proofAt i (context i) (src i) (file i) rfl rfl rfl rfl (canonical i)
    (stored (src i) (decl i)) (live i)

private theorem meaning (i : Op) (x : Int) :
    interpret (src i) x = if token i = 2 then 0 else x := by
  unfold interpret
  rw [show (src i).bytes = [token i] by rfl]
  simp

private theorem criterion (i : Op) :
    (∀ x, interpret (src .identity) x = interpret (src i) x) ↔
    SameCalls (snapshot .identity) (snapshot i) "f" "f" (src .identity) contract :=
  (equivalent_iff (f := contract) (d := decl i) (proof .identity) (proof i)
    rfl rfl (file .identity) (file i)).2.2

example : (decl .identity).body ≠ (decl .copy).body := by decide
example : (src .identity).bytes ≠ (src .copy).bytes := by decide

example : SameCalls (snapshot .identity) (snapshot .copy) "f" "f" (src .identity) contract :=
  (criterion .copy).mp fun x => by rw [meaning, meaning]; rfl

-- An agreeing example input and two valid all-input translation proofs
-- cannot justify a source change that drops the argument.
example : interpret (src .identity) 0 = interpret (src .zero) 0 := by
  rw [meaning, meaning]
  rfl
example : ¬ SameCalls (snapshot .identity) (snapshot .zero) "f" "f" (src .identity) contract := by
  intro h
  have wrong := (criterion .zero).mpr h 1
  rw [meaning, meaning] at wrong
  exact (by decide : (1 : Int) ≠ 0) wrong

end ExecutableControls

#print axioms Noema.Ingest.ExecutableContract.equivalent_iff
#print axioms Noema.Ingest.ExecutableContract.replay_equivalent
