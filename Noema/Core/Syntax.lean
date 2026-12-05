/-!
# Noema kernel syntax

The smallest vocabulary from which every Noema program is built.  These
definitions *are* the formal specification: the reference machine
(`Noema.Core.Machine`), the type system (`Noema.Core.Typing`) and every later
layer use exactly these types.

* Variables are de Bruijn indices, so alpha-equivalent terms are *equal*
  (`Noema.Core.Binding` states this formally).
* Type parameters of definitions and algebraic types are de Bruijn indices
  `Ty.tvar i`; instantiation is parallel substitution `Ty.subst`.
* Every binder carries its type annotation, so type checking is syntax
  directed and needs no inference.
-/
namespace Noema

/-- Logical identities of semantic objects.  Stable across revisions. -/
abbrev TypeId := String
abbrev DefId := String
abbrev EffId := String

/-- Types.  `arrow dom eff cod` is a function whose body may perform the
effect operations listed in `eff` (its *latent* effects). -/
inductive Ty where
  | int
  | bool
  | str
  | unit
  | u64
  | tvar (i : Nat)
  | arrow (dom : Ty) (eff : List EffId) (cod : Ty)
  | adt (name : TypeId) (args : List Ty)
  deriving Inhabited

mutual
/-- Structural rendering (derived `Repr` would be `partial` for nested types). -/
def Ty.fmt : Ty → String
  | .int => "int" | .bool => "bool" | .str => "str" | .unit => "unit" | .u64 => "u64"
  | .tvar i => s!"'{i}"
  | .arrow a e b => "(" ++ Ty.fmt a ++ " -" ++ toString e ++ "-> " ++ Ty.fmt b ++ ")"
  | .adt n args => n ++ "[" ++ Ty.fmtList args ++ "]"
def Ty.fmtList : List Ty → String
  | [] => ""
  | [t] => Ty.fmt t
  | t :: ts => Ty.fmt t ++ ", " ++ Ty.fmtList ts
end

instance : Repr Ty := ⟨fun t _ => Std.Format.text t.fmt⟩
instance : ToString Ty := ⟨Ty.fmt⟩

mutual
/-- Structural equality test on types (Lean cannot derive it for nested types). -/
def Ty.beq : Ty → Ty → Bool
  | .int, .int | .bool, .bool | .str, .str | .unit, .unit | .u64, .u64 => true
  | .tvar i, .tvar j => i == j
  | .arrow a e b, .arrow a' e' b' => Ty.beq a a' && e == e' && Ty.beq b b'
  | .adt n as, .adt n' as' => n == n' && Ty.beqList as as'
  | _, _ => false
def Ty.beqList : List Ty → List Ty → Bool
  | [], [] => true
  | a :: as, b :: bs => Ty.beq a b && Ty.beqList as bs
  | _, _ => false
end

mutual
theorem Ty.eq_of_beq : (a b : Ty) → Ty.beq a b = true → a = b
  | .int, b, h | .bool, b, h | .str, b, h | .unit, b, h | .u64, b, h => by
      cases b <;> simp_all [Ty.beq]
  | .tvar i, b, h => by cases b <;> simp_all [Ty.beq]
  | .arrow x e y, b, h => by
      cases b <;> simp [Ty.beq] at h
      case arrow x' e' y' =>
        rw [Ty.eq_of_beq x x' h.1.1, h.1.2, Ty.eq_of_beq y y' h.2]
  | .adt n as, b, h => by
      cases b <;> simp [Ty.beq] at h
      case adt n' as' => rw [h.1, Ty.eq_of_beqList as as' h.2]
theorem Ty.eq_of_beqList : (a b : List Ty) → Ty.beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [Ty.beqList]
  | x :: xs, b, h => by
      cases b <;> simp [Ty.beqList] at h
      case cons y ys => rw [Ty.eq_of_beq x y h.1, Ty.eq_of_beqList xs ys h.2]
end

mutual
theorem Ty.beq_refl : (a : Ty) → Ty.beq a a = true
  | .int | .bool | .str | .unit | .u64 => rfl
  | .tvar i => by simp [Ty.beq]
  | .arrow x e y => by simp [Ty.beq, Ty.beq_refl x, Ty.beq_refl y]
  | .adt n as => by simp [Ty.beq, Ty.beqList_refl as]
theorem Ty.beqList_refl : (a : List Ty) → Ty.beqList a a = true
  | [] => rfl
  | x :: xs => by simp [Ty.beqList, Ty.beq_refl x, Ty.beqList_refl xs]
end

instance : DecidableEq Ty := fun a b =>
  if h : Ty.beq a b = true then isTrue (Ty.eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ Ty.beq_refl a))

mutual
/-- Parallel type substitution.  Out-of-range variables map to `unit`, which
makes substitution composition hold unconditionally (`Ty.subst_subst`). -/
def Ty.subst (σ : List Ty) : Ty → Ty
  | .int => .int
  | .bool => .bool
  | .str => .str
  | .unit => .unit
  | .u64 => .u64
  | .tvar i => σ.getD i .unit
  | .arrow a e b => .arrow (Ty.subst σ a) e (Ty.subst σ b)
  | .adt n args => .adt n (Ty.substList σ args)
def Ty.substList (σ : List Ty) : List Ty → List Ty
  | [] => []
  | t :: ts => Ty.subst σ t :: Ty.substList σ ts
end

mutual
/-- A type is closed when it mentions no type variable. -/
def Ty.closed : Ty → Bool
  | .tvar _ => false
  | .arrow a _ b => Ty.closed a && Ty.closed b
  | .adt _ args => Ty.closedList args
  | _ => true
def Ty.closedList : List Ty → Bool
  | [] => true
  | t :: ts => Ty.closed t && Ty.closedList ts
end

/-- Literal values. -/
inductive Lit where
  | int (v : Int)
  | bool (v : Bool)
  | str (v : String)
  | unit
  | u64 (v : UInt64)
  deriving Repr, Inhabited, DecidableEq

def Lit.ty : Lit → Ty
  | .int _ => .int
  | .bool _ => .bool
  | .str _ => .str
  | .unit => .unit
  | .u64 _ => .u64

/-- Primitive operations on literals.  Their meaning is `Prim.eval`. -/
inductive Prim where
  | intAdd | intSub | intMul | intDiv | intMod | intNeg | intLt | intLe | intEq
  | boolNot | boolAnd | boolOr | boolEq
  | strAppend | strEq | strLen | strOfInt
  | u64Add | u64Sub | u64Mul
  | u64AddChecked | u64SubChecked | u64MulChecked
  | u64Lt | u64Eq | u64OfInt | u64ToInt
  deriving Repr, Inhabited, DecidableEq

/-- Argument and result types of each primitive. -/
def Prim.sig : Prim → List Ty × Ty
  | .intAdd | .intSub | .intMul | .intDiv | .intMod => ([.int, .int], .int)
  | .intNeg => ([.int], .int)
  | .intLt | .intLe | .intEq => ([.int, .int], .bool)
  | .boolNot => ([.bool], .bool)
  | .boolAnd | .boolOr | .boolEq => ([.bool, .bool], .bool)
  | .strAppend => ([.str, .str], .str)
  | .strEq => ([.str, .str], .bool)
  | .strLen => ([.str], .int)
  | .strOfInt => ([.int], .str)
  | .u64Add | .u64Sub | .u64Mul | .u64AddChecked | .u64SubChecked | .u64MulChecked => ([.u64, .u64], .u64)
  | .u64Lt | .u64Eq => ([.u64, .u64], .bool)
  | .u64OfInt => ([.int], .u64)
  | .u64ToInt => ([.u64], .int)

def Lit.getInt : Lit → Option Int | .int v => some v | _ => none
def Lit.getBool : Lit → Option Bool | .bool v => some v | _ => none
def Lit.getStr : Lit → Option String | .str v => some v | _ => none
def Lit.getU64 : Lit → Option UInt64 | .u64 v => some v | _ => none

def illTypedPrim : String := "ill-typed primitive application"

/-- A unary primitive: decode the argument, compute, encode the result. -/
def litUn (inp : Lit → Option α) (out : γ → Lit) (f : α → Except String γ) : List Lit → Except String Lit
  | [a] => match inp a with
    | some x => (f x).map out
    | none => .error illTypedPrim
  | _ => .error illTypedPrim

/-- A binary primitive. -/
def litBin (inp₁ : Lit → Option α) (inp₂ : Lit → Option β) (out : γ → Lit) (f : α → β → Except String γ) :
    List Lit → Except String Lit
  | [a, b] => match inp₁ a, inp₂ b with
    | some x, some y => (f x y).map out
    | _, _ => .error illTypedPrim
  | _ => .error illTypedPrim

/-- Meaning of primitives.  `.error` is a *structured failure* of the
authored program (division by zero, checked overflow); an argument list of the
wrong shape is reported as `illTypedPrim`, which the type system rules out
(`Noema.Core.Safety` shows well-typed primitive applications never get stuck). -/
def Prim.eval : Prim → List Lit → Except String Lit
  | .intAdd => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a + b)
  | .intSub => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a - b)
  | .intMul => litBin Lit.getInt Lit.getInt Lit.int fun a b => .ok (a * b)
  | .intDiv => litBin Lit.getInt Lit.getInt Lit.int fun a b =>
      if b = 0 then .error "division by zero" else .ok (a / b)
  | .intMod => litBin Lit.getInt Lit.getInt Lit.int fun a b =>
      if b = 0 then .error "division by zero" else .ok (a % b)
  | .intNeg => litUn Lit.getInt Lit.int fun a => .ok (-a)
  | .intLt => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a < b))
  | .intLe => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a ≤ b))
  | .intEq => litBin Lit.getInt Lit.getInt Lit.bool fun a b => .ok (decide (a = b))
  | .boolNot => litUn Lit.getBool Lit.bool fun a => .ok (!a)
  | .boolAnd => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a && b)
  | .boolOr => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a || b)
  | .boolEq => litBin Lit.getBool Lit.getBool Lit.bool fun a b => .ok (a == b)
  | .strAppend => litBin Lit.getStr Lit.getStr Lit.str fun a b => .ok (a ++ b)
  | .strEq => litBin Lit.getStr Lit.getStr Lit.bool fun a b => .ok (decide (a = b))
  | .strLen => litUn Lit.getStr Lit.int fun a => .ok a.length
  | .strOfInt => litUn Lit.getInt Lit.str fun a => .ok (toString a)
  | .u64Add => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a + b)
  | .u64Sub => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a - b)
  | .u64Mul => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b => .ok (a * b)
  | .u64AddChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if a.toNat + b.toNat < UInt64.size then .ok (a + b) else .error "u64 overflow"
  | .u64SubChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if b.toNat ≤ a.toNat then .ok (a - b) else .error "u64 underflow"
  | .u64MulChecked => litBin Lit.getU64 Lit.getU64 Lit.u64 fun a b =>
      if a.toNat * b.toNat < UInt64.size then .ok (a * b) else .error "u64 overflow"
  | .u64Lt => litBin Lit.getU64 Lit.getU64 Lit.bool fun a b => .ok (decide (a < b))
  | .u64Eq => litBin Lit.getU64 Lit.getU64 Lit.bool fun a b => .ok (decide (a = b))
  | .u64OfInt => litUn Lit.getInt Lit.u64 fun a =>
      if 0 ≤ a ∧ a < UInt64.size then .ok (UInt64.ofNat a.toNat) else .error "u64 out of range"
  | .u64ToInt => litUn Lit.getU64 Lit.int fun a => .ok a.toNat

/-- Expressions.

* `fn dom eff cod body` is a (possibly recursive) function: inside `body`,
  index 0 is the argument and index 1 is the function itself.
* `con t targs k args` builds constructor `k` of algebraic type `t`.
* `case s alts`: alternative `k` handles constructor `k`; its fields are bound
  with the *last* field at index 0.
* `perform op arg` requests the effect operation `op`; the request is answered
  by whoever interprets the machine (real host, simulator, test).
* `fail ty msg` is structured failure. -/
inductive Expr where
  | var (i : Nat)
  | lit (l : Lit)
  | fn (dom : Ty) (eff : List EffId) (cod : Ty) (body : Expr)
  | app (f a : Expr)
  | letE (v body : Expr)
  | ref (d : DefId) (targs : List Ty)
  | con (t : TypeId) (targs : List Ty) (ctor : Nat) (args : List Expr)
  | case (scrut : Expr) (alts : List Expr)
  | prim (p : Prim) (args : List Expr)
  | ite (c t e : Expr)
  | perform (op : EffId) (arg : Expr)
  | fail (ty : Ty) (msg : String)
  deriving Inhabited

mutual
/-- Structural rendering in constructor notation. -/
def Expr.fmt : Expr → String
  | .var i => s!"#{i}"
  | .lit l => s!"{reprStr l}"
  | .fn a e c b => s!"(fn {a.fmt} {e} {c.fmt} " ++ Expr.fmt b ++ ")"
  | .app f a => "(app " ++ Expr.fmt f ++ " " ++ Expr.fmt a ++ ")"
  | .letE v b => "(let " ++ Expr.fmt v ++ " " ++ Expr.fmt b ++ ")"
  | .ref d ts => s!"(ref {d} [{Ty.fmtList ts}])"
  | .con t ts k args => s!"(con {t} [{Ty.fmtList ts}] {k} [" ++ Expr.fmtList args ++ "])"
  | .case s alts => "(case " ++ Expr.fmt s ++ " [" ++ Expr.fmtList alts ++ "])"
  | .prim p args => s!"(prim {reprStr p} [" ++ Expr.fmtList args ++ "])"
  | .ite c t e => "(if " ++ Expr.fmt c ++ " " ++ Expr.fmt t ++ " " ++ Expr.fmt e ++ ")"
  | .perform op a => s!"(perform {op} " ++ Expr.fmt a ++ ")"
  | .fail ty m => s!"(fail {ty.fmt} {reprStr m})"
def Expr.fmtList : List Expr → String
  | [] => ""
  | [e] => Expr.fmt e
  | e :: es => Expr.fmt e ++ ", " ++ Expr.fmtList es
end

instance : Repr Expr := ⟨fun e _ => Std.Format.text e.fmt⟩

mutual
/-- Structural equality test on expressions. -/
def Expr.beq : Expr → Expr → Bool
  | .var i, .var j => i == j
  | .lit l, .lit l' => l == l'
  | .fn a e b x, .fn a' e' b' x' => a == a' && e == e' && b == b' && Expr.beq x x'
  | .app f a, .app f' a' => Expr.beq f f' && Expr.beq a a'
  | .letE v b, .letE v' b' => Expr.beq v v' && Expr.beq b b'
  | .ref d ts, .ref d' ts' => d == d' && ts == ts'
  | .con t ts k as, .con t' ts' k' as' => t == t' && ts == ts' && k == k' && Expr.beqList as as'
  | .case s as, .case s' as' => Expr.beq s s' && Expr.beqList as as'
  | .prim p as, .prim p' as' => p == p' && Expr.beqList as as'
  | .ite c t e, .ite c' t' e' => Expr.beq c c' && Expr.beq t t' && Expr.beq e e'
  | .perform o a, .perform o' a' => o == o' && Expr.beq a a'
  | .fail t m, .fail t' m' => t == t' && m == m'
  | _, _ => false
def Expr.beqList : List Expr → List Expr → Bool
  | [], [] => true
  | a :: as, b :: bs => Expr.beq a b && Expr.beqList as bs
  | _, _ => false
end

mutual
theorem Expr.eq_of_beq : (a b : Expr) → Expr.beq a b = true → a = b
  | .var _, b, h | .lit _, b, h | .ref _ _, b, h | .fail _ _, b, h => by
      cases b <;> simp_all [Expr.beq]
  | .fn a e c x, b, h => by
      cases b <;> simp [Expr.beq] at h
      case fn a' e' c' x' => rw [h.1.1.1, h.1.1.2, h.1.2, Expr.eq_of_beq x x' h.2]
  | .app f a, b, h => by
      cases b <;> simp [Expr.beq] at h
      case app f' a' => rw [Expr.eq_of_beq f f' h.1, Expr.eq_of_beq a a' h.2]
  | .letE v x, b, h => by
      cases b <;> simp [Expr.beq] at h
      case letE v' x' => rw [Expr.eq_of_beq v v' h.1, Expr.eq_of_beq x x' h.2]
  | .con t ts k as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case con t' ts' k' as' => rw [h.1.1.1, h.1.1.2, h.1.2, Expr.eq_of_beqList as as' h.2]
  | .case s as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case case s' as' => rw [Expr.eq_of_beq s s' h.1, Expr.eq_of_beqList as as' h.2]
  | .prim p as, b, h => by
      cases b <;> simp [Expr.beq] at h
      case prim p' as' => rw [h.1, Expr.eq_of_beqList as as' h.2]
  | .ite c t e, b, h => by
      cases b <;> simp [Expr.beq] at h
      case ite c' t' e' =>
        rw [Expr.eq_of_beq c c' h.1.1, Expr.eq_of_beq t t' h.1.2, Expr.eq_of_beq e e' h.2]
  | .perform o a, b, h => by
      cases b <;> simp [Expr.beq] at h
      case perform o' a' => rw [h.1, Expr.eq_of_beq a a' h.2]
theorem Expr.eq_of_beqList : (a b : List Expr) → Expr.beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [Expr.beqList]
  | x :: xs, b, h => by
      cases b <;> simp [Expr.beqList] at h
      case cons y ys => rw [Expr.eq_of_beq x y h.1, Expr.eq_of_beqList xs ys h.2]
end

mutual
theorem Expr.beq_refl : (a : Expr) → Expr.beq a a = true
  | .var _ | .lit _ | .ref _ _ | .fail _ _ => by simp [Expr.beq]
  | .fn _ _ _ x => by simp [Expr.beq, Expr.beq_refl x]
  | .app f a => by simp [Expr.beq, Expr.beq_refl f, Expr.beq_refl a]
  | .letE v x => by simp [Expr.beq, Expr.beq_refl v, Expr.beq_refl x]
  | .con _ _ _ as => by simp [Expr.beq, Expr.beqList_refl as]
  | .case s as => by simp [Expr.beq, Expr.beq_refl s, Expr.beqList_refl as]
  | .prim _ as => by simp [Expr.beq, Expr.beqList_refl as]
  | .ite c t e => by simp [Expr.beq, Expr.beq_refl c, Expr.beq_refl t, Expr.beq_refl e]
  | .perform _ a => by simp [Expr.beq, Expr.beq_refl a]
theorem Expr.beqList_refl : (a : List Expr) → Expr.beqList a a = true
  | [] => rfl
  | x :: xs => by simp [Expr.beqList, Expr.beq_refl x, Expr.beqList_refl xs]
end

instance : DecidableEq Expr := fun a b =>
  if h : Expr.beq a b = true then isTrue (Expr.eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ Expr.beq_refl a))

mutual
/-- Instantiate the type parameters of an expression. -/
def Expr.substTy (σ : List Ty) : Expr → Expr
  | .var i => .var i
  | .lit l => .lit l
  | .fn a e b body => .fn (a.subst σ) e (b.subst σ) (Expr.substTy σ body)
  | .app f a => .app (Expr.substTy σ f) (Expr.substTy σ a)
  | .letE v b => .letE (Expr.substTy σ v) (Expr.substTy σ b)
  | .ref d ts => .ref d (Ty.substList σ ts)
  | .con t ts k args => .con t (Ty.substList σ ts) k (Expr.substTyList σ args)
  | .case s alts => .case (Expr.substTy σ s) (Expr.substTyList σ alts)
  | .prim p args => .prim p (Expr.substTyList σ args)
  | .ite c t e => .ite (Expr.substTy σ c) (Expr.substTy σ t) (Expr.substTy σ e)
  | .perform op a => .perform op (Expr.substTy σ a)
  | .fail ty m => .fail (ty.subst σ) m
def Expr.substTyList (σ : List Ty) : List Expr → List Expr
  | [] => []
  | e :: es => Expr.substTy σ e :: Expr.substTyList σ es
end

/-- One constructor of an algebraic type; field types may mention the type's
parameters `tvar 0 .. tvar (arity-1)`. -/
structure CtorDecl where
  name : String
  fields : List Ty
  deriving Repr, Inhabited, DecidableEq

structure TypeDecl where
  arity : Nat
  ctors : List CtorDecl
  deriving Repr, Inhabited, DecidableEq

/-- Signature of an effect operation (closed types). -/
structure EffDecl where
  arg : Ty
  res : Ty
  deriving Repr, Inhabited, DecidableEq

/-- A top-level definition, generic in `params` type parameters.  Its body is
evaluated (purely) whenever it is referenced. -/
structure DefDecl where
  params : Nat
  ty : Ty
  body : Expr
  deriving Repr, Inhabited, DecidableEq

/-- The kernel's view of a program: lookups of declarations by logical
identity.  Snapshots of the semantic database provide these lookups
(`Noema.Graph.Snapshot.toProgram`); the kernel is agnostic of storage. -/
structure Program where
  type? : TypeId → Option TypeDecl
  eff? : EffId → Option EffDecl
  def? : DefId → Option DefDecl

/-- Instantiated field types of a constructor. -/
def CtorDecl.inst (c : CtorDecl) (targs : List Ty) : List Ty := Ty.substList targs c.fields

end Noema
