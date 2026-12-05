import Noema.Core.Syntax
/-!
# Facts about the machine-number primitives, for agreement proofs

Registered primitives (`Noema.PrimitiveDecl`) are admitted with evidence that a fast kernel
primitive agrees with a Noema reference definition.  A Lean proof of such an agreement
(`Noema.Evidence.Obligation.primAgree`, checked in the sandbox) may not introduce declarations,
and unfolding definitions with `simp [f]` realises their equation lemmas, which the checker
counts as extra declarations.  These lemmas are therefore stated and proved here once, in the
library, in the shape agreement proofs need: the result of each primitive on literals.
-/
namespace Noema

theorem Prim.eval_f32_neg (x : UInt32) :
    Prim.eval (.fUn .neg .f32) [.f32 x] = .ok (.f32 (x ^^^ 2147483648)) := by
  have h : x.toNat ^^^ 2147483648 < 4294967296 :=
    Nat.xor_lt_two_pow (n := 32) x.toNat_lt (by decide)
  simp [Prim.eval, litUn, FloatWidth.get, FloatWidth.lit, FloatWidth.unop, FloatWidth.fmt, FFmt.neg,
    FFmt.f32, FFmt.signBit, Except.map]

theorem Prim.eval_fToBits_f32 (x : UInt32) :
    Prim.eval (.fToBits .f32) [.f32 x] = .ok (.u32 x) := by
  simp [Prim.eval, litUn, FloatWidth.get, FloatWidth.bitsW, IntWidth.lit, Except.map]

theorem Prim.eval_fOfBits_f32 (x : UInt32) :
    Prim.eval (.fOfBits .f32) [.u32 x] = .ok (.f32 x) := by
  simp [Prim.eval, litUn, FloatWidth.bitsW, IntWidth.get, FloatWidth.lit, Except.map]

theorem Prim.eval_xor_u32 (a b : UInt32) :
    Prim.eval (.iBin .xor .u32) [.u32 a, .u32 b] = .ok (.u32 (a ^^^ b)) := by
  have h : a.toNat ^^^ b.toNat < 4294967296 := Nat.xor_lt_two_pow (n := 32) a.toNat_lt b.toNat_lt
  simp [Prim.eval, litBin, IntWidth.get, IntWidth.lit, IntWidth.binop, IntWidth.wrap, IntWidth.modulus,
    IntWidth.bits, Except.map]
  apply UInt32.toNat_inj.1
  simp [UInt32.toNat_xor]
  omega

end Noema
