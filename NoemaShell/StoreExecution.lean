import NoemaShell.StoreProof

/-!
# Returned replies at the IO transaction boundary

Relate the observer to the actual IO actions, threading the same world tokens
through the operations that were reached. This describes returned replies,
including returned rollback failures. It does not assert that an external
database obeys any particular law, or turn an IO exception into a reply.
-/
namespace NoemaShell.StoreProof
open NoemaShell.Store NoemaShell.Sqlite

/-- Each edge is the result of the actual IO action at the token left by
its predecessor. Unused history fields are deliberately unconstrained. -/
inductive Follows (db : Db) (q : String) (body : M α) :
    History α → Void IO.RealWorld → Void IO.RealWorld → Prop where
  | startFailed {w v e b c r}
      (start : (sql db q).run w = .ok (.error e) v) :
      Follows db q body ⟨.error e, b, c, r⟩ w v
  | bodyFailed {w x y v a e c r}
      (start : (sql db q).run w = .ok (.ok a) x)
      (write : body.run x = .ok (.error e) y)
      (rollback : (sql db "ROLLBACK").run y = .ok r v) :
      Follows db q body ⟨.ok a, .error e, c, r⟩ w v
  | commitFailed {w x y z v a b e r}
      (start : (sql db q).run w = .ok (.ok a) x)
      (write : body.run x = .ok (.ok b) y)
      (commit : (sql db "COMMIT").run y = .ok (.error e) z)
      (rollback : (sql db "ROLLBACK").run z = .ok r v) :
      Follows db q body ⟨.ok a, .ok b, .error e, r⟩ w v
  | committed {w x y v a b c r}
      (start : (sql db q).run w = .ok (.ok a) x)
      (write : body.run x = .ok (.ok b) y)
      (commit : (sql db "COMMIT").run y = .ok (.ok c) v) :
      Follows db q body ⟨.ok a, .ok b, .ok c, r⟩ w v

private theorem bind_run (x : M α) (k : α → M β) (w : Void IO.RealWorld) :
    (x >>= k).run w = match x.run w with
      | .error e v => .error e v
      | .ok (.error e) v => .ok (.error e) v
      | .ok (.ok a) v => (k a).run v := by
  change EST.bind (x.run : IO _) (fun a => (ExceptT.bindCont k a : IO _)) w = _
  unfold EST.bind
  cases x.run w with
  | error => rfl
  | ok a v => cases a <;> rfl

private theorem attempt_run (x : M α) (w : Void IO.RealWorld) :
    (attempt x).run w = match x.run w with
      | .ok a v => .ok (.ok a) v
      | .error e v => .error e v := by
  change EST.bind (x.run : IO _) (fun a => EST.pure (Except.ok a : Reply (Reply α))) w = _
  unfold EST.bind
  cases x.run w <;> rfl

/-- For every sequence of returned replies to the reached commands, the
observer predicts the actual reply. The final IO token is exactly the one
returned by the last reached action. -/
theorem follows_result {db : Db} {q : String} {body : M α} {h : History α} {w v}
    (run : Follows db q body h w v) :
    (withTx db q body).run w = .ok (observe h (transaction q)).2 v := by
  cases run <;>
    simp only [withTx, bind_run, attempt_run, *, begin_error, body_error, commit_error, commit_trace] <;> rfl

private theorem bind_fault {x : M α} {k : α → M β} {w v e}
    (bad : x.run w = .error e v) : (x >>= k).run w = .error e v := by
  rw [bind_run, bad]

/-- Any completed invocation returning a store result supplies such a
history. No oracle for the replies, or assumption that rollback succeeded,
is required. An exception outside the store error type is not a result. -/
theorem returned_iff {db : Db} {q : String} {body : M α} {w v} {out : Reply α} :
    (withTx db q body).run w = .ok out v ↔
      ∃ h, Follows db q body h w v ∧ (observe h (transaction q)).2 = out := by
  constructor
  · intro done
    unfold withTx at done
    cases hs : (sql db q).run w with
    | error e x => rw [bind_fault hs] at done; contradiction
    | ok a x =>
      cases a with
      | error e =>
        rw [bind_run, hs] at done
        cases done
        exact ⟨_, .startFailed (b := .error e) (c := .ok #[]) (r := .ok #[]) hs, rfl⟩
      | ok a =>
        simp only [bind_run, hs, attempt_run] at done
        cases hb : body.run x with
        | error => rw [hb] at done; contradiction
        | ok b y =>
          cases b with
          | error e =>
            simp only [hb, bind_run, attempt_run] at done
            cases hr : (sql db "ROLLBACK").run y with
            | error => rw [hr] at done; contradiction
            | ok r z =>
              rw [hr] at done
              cases done
              exact ⟨_, .bodyFailed (c := .ok #[]) hs hb hr, rfl⟩
          | ok b =>
            simp only [hb, bind_run, attempt_run] at done
            cases hc : (sql db "COMMIT").run y with
            | error => rw [hc] at done; contradiction
            | ok c z =>
              cases c with
              | ok c =>
                rw [hc] at done
                cases done
                exact ⟨_, .committed (r := .ok #[]) hs hb hc, rfl⟩
              | error e =>
                simp only [hc, bind_run, attempt_run] at done
                cases hr : (sql db "ROLLBACK").run z with
                | error => rw [hr] at done; contradiction
                | ok r t =>
                  rw [hr] at done
                  cases done
                  exact ⟨_, .commitFailed hs hb hc hr, rfl⟩
  · rintro ⟨h, run, rfl⟩
    exact follows_result run

end NoemaShell.StoreProof
