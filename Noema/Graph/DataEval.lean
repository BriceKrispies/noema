import Noema.Graph.DataVal
import Noema.Core.Safety
import Noema.Compile.IR
/-!
# Data values as run-time inputs (WG-6261)

* `DataVal.toValue`: a data value is a reference-machine `Value` (no closures);
  `DataVal.ofValue?` is its partial inverse (`ofValue?_toValue`).
* `DataVal.check P ty d`: a structural type check of a data value against a closed type and the
  program's type declarations.  **Soundness** (`DataVal.check_sound`): an accepted value is
  well typed for the kernel (`ValTy`), so type safety (`run_safe`) applies to programs run on it.
* `applyConfig e v`: the machine configuration that applies a closed function expression `e` to
  the value `v` (evaluate `e`, then the argument, read from the environment `[v]`).
  `applyConfig_typed`: it is well typed when `e : A -[L]-> B` and `v : A`, so `run_safe` covers
  `expr.eval` with a run-time argument.
* `DataVal.toIR`: the native backend's runtime value of a data value (used by generated
  programs that read their input at start, `NoemaShell.Rt.runMainInput`).
-/
namespace Noema
namespace DataVal

mutual
def toValue : DataVal → Value
  | .lit l => .lit l
  | .con t k as => .con t k (toValueList as)
def toValueList : List DataVal → List Value
  | [] => []
  | a :: as => toValue a :: toValueList as
end

mutual
/-- The data value of a closure-free machine value. -/
def ofValue? : Value → Option DataVal
  | .lit l => some (.lit l)
  | .clo _ _ => none
  | .arr _ => none
  | .con t k as => (ofValueList? as).map (.con t k)
def ofValueList? : List Value → Option (List DataVal)
  | [] => some []
  | a :: as => match ofValue? a, ofValueList? as with
    | some d, some ds => some (d :: ds)
    | _, _ => none
end

mutual
theorem ofValue?_toValue : (d : DataVal) → ofValue? d.toValue = some d
  | .lit _ => rfl
  | .con t k as => by simp [toValue, ofValue?, ofValueList?_toValueList as]
theorem ofValueList?_toValueList : (ds : List DataVal) → ofValueList? (toValueList ds) = some ds
  | [] => rfl
  | d :: ds => by simp [toValueList, ofValueList?, ofValue?_toValue d, ofValueList?_toValueList ds]
end

mutual
def toIR : DataVal → Compile.IRValue
  | .lit l => .lit l
  | .con t k as => .con t k (toIRList as)
def toIRList : List DataVal → List Compile.IRValue
  | [] => []
  | a :: as => toIR a :: toIRList as
end

/-! ## Type check -/

mutual
/-- Check `d` against `ty`, looking type declarations up with `tl`. -/
def checkWith (tl : TypeId → Option TypeDecl) : Ty → DataVal → Bool
  | ty, .lit l => decide (l.ty = ty)
  | .adt t targs, .con t' k as =>
    t' == t && (match tl t with
      | some td => match td.ctors[k]? with
        | some c => checkListWith tl (c.inst targs) as
        | none => false
      | none => false)
  | _, .con _ _ _ => false
def checkListWith (tl : TypeId → Option TypeDecl) : List Ty → List DataVal → Bool
  | [], [] => true
  | ty :: tys, d :: ds => checkWith tl ty d && checkListWith tl tys ds
  | _, _ => false
end

mutual
theorem checkWith_sound (P : Program) (tl : TypeId → Option TypeDecl)
    (htl : ∀ t td, tl t = some td → P.type? t = some td) :
    (ty : Ty) → (d : DataVal) → checkWith tl ty d = true → ValTy P d.toValue ty
  | ty, .lit l, h => by
      simp only [checkWith, decide_eq_true_eq] at h
      subst h; exact .lit
  | .adt t targs, .con t' k as, h => by
      simp only [checkWith, Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨rfl, h⟩ := h
      split at h
      · next td htd =>
        split at h
        · next c hc =>
          exact .con (htl _ _ htd) hc (checkListWith_sound P tl htl _ as h)
        · cases h
      · cases h
  | .int, .con _ _ _, h | .bool, .con _ _ _, h | .str, .con _ _ _, h | .unit, .con _ _ _, h
  | .u64, .con _ _ _, h | .u8, .con _ _ _, h | .u16, .con _ _ _, h | .u32, .con _ _ _, h
  | .i32, .con _ _ _, h | .i64, .con _ _ _, h | .f32, .con _ _ _, h | .f64, .con _ _ _, h
  | .bytes, .con _ _ _, h | .tvar _, .con _ _ _, h | .arrow _ _ _, .con _ _ _, h => by
      simp [checkWith] at h
theorem checkListWith_sound (P : Program) (tl : TypeId → Option TypeDecl)
    (htl : ∀ t td, tl t = some td → P.type? t = some td) :
    (tys : List Ty) → (ds : List DataVal) → checkListWith tl tys ds = true →
      Forall2 (ValTy P) (toValueList ds) tys
  | [], [], _ => .nil
  | ty :: tys, d :: ds, h => by
      simp only [checkListWith, Bool.and_eq_true] at h
      exact .cons (checkWith_sound P tl htl ty d h.1) (checkListWith_sound P tl htl tys ds h.2)
  | [], _ :: _, h | _ :: _, [], h => by simp [checkListWith] at h
end

/-- The type declarations a value can need: those of the types in its constructor table.  Looking
types up in this short list instead of the whole snapshot keeps the check linear in the value. -/
def typeTable (P : Program) (d : DataVal) : List (TypeId × TypeDecl) :=
  (table d).filterMap fun s => (P.type? s.1).map fun td => (s.1, td)

theorem lookup_typeTable (P : Program) {t : TypeId} {td : TypeDecl} :
    (ss : List Sig) → (ss.filterMap fun s => (P.type? s.1).map fun td => (s.1, td)).lookup t = some td →
      P.type? t = some td
  | [], h => by simp at h
  | s :: ss, h => by
      simp only [List.filterMap_cons] at h
      cases hs : P.type? s.1 with
      | none => simp [hs] at h; exact lookup_typeTable P ss h
      | some td' =>
        simp only [hs, Option.map_some, List.lookup_cons] at h
        split at h
        · next he =>
          have : t = s.1 := by simpa using he
          subst this; rw [hs]; exact h
        · exact lookup_typeTable P ss h

/-- **Type check of a data value** against a type, under a program's type declarations. -/
def check (P : Program) (ty : Ty) (d : DataVal) : Bool :=
  let tt := typeTable P d
  checkWith (fun t => tt.lookup t) ty d

/-- **Soundness of the check**: an accepted value is a well-typed kernel value. -/
theorem check_sound {P : Program} {ty : Ty} {d : DataVal} (h : check P ty d = true) :
    ValTy P d.toValue ty :=
  checkWith_sound P _ (fun _ _ ht => lookup_typeTable P (table d) ht) ty d h

end DataVal

/-! ## Applying a program to a run-time value -/

/-- Apply the closed function expression `e` to the value `v`: evaluate `e` (in the empty
environment), then the argument `var 0` in the environment `[v]`, then apply. -/
def applyConfig (e : Expr) (v : Value) : Config := .eval e [] [.appArg [v] (.var 0)]

/-- The application configuration is well typed when `e : A -[L]-> B` (closed) and `v : A`, so
`run_safe` applies: the run is never stuck and its result has type `B`. -/
theorem applyConfig_typed {P : Program} {E L : List EffId} {e : Expr} {A B : Ty} {v : Value}
    (he : HasType P [] E e (.arrow A L B)) (hL : L ⊆ E) (hv : ValTy P v A) :
    ConfigTy P E (applyConfig e v) B :=
  .eval .nil he (.cons (.appArg (.cons hv .nil) (.var rfl) hL) .nil)

/-- A checked data value as the argument of a well-typed closed function is safe to run. -/
theorem applyData_safe {P : Program} (hP : P.WellTyped) {E L : List EffId} {e : Expr} {A B : Ty}
    {d : DataVal} (he : HasType P [] E e (.arrow A L B)) (hL : L ⊆ E) (hd : DataVal.check P A d = true)
    (fuel : Nat) : OutcomeOk P E B (run P fuel (applyConfig e d.toValue)).1 :=
  run_safe hP fuel (applyConfig_typed he hL (DataVal.check_sound hd))

end Noema
