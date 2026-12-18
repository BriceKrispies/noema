import Noema.KernelMirror.Literal

open Noema Noema.KernelMirror Noema.KernelMirror.LiteralSyntax

private def sample (declared : Ty) (d : DataVal) : Snapshot :=
  withTypeOf.insert "sample" (.value ⟨declared, d⟩)

-- These are independently written data trees. Detect a word swap, a signedness
-- change, or a conversion that quiets a signalling NaN.
private def wide : DataVal :=
  .con "kernel.Lit" 16 [.lit (.u64 7), .lit (.u64 0x8000000000000000)]

#guard read? (sample ty wide) "sample" == some (.i128 7 0x8000000000000000)
#guard decode (.con "kernel.Lit" 10 [.lit (.f32 0x7f800001)]) == some (.f32 0x7f800001)
#guard decode (.con "kernel.Lit" 17 [.lit (.char 'λ')]) == some (.char 'λ')
#guard decode (.con "kernel.Lit" 12 [.lit (.bytes ⟨#[0, 255]⟩)]) == some (.bytes ⟨#[0, 255]⟩)
#guard (decode (.con "meta.Lit" 3 [])).isNone
#guard (decode (.con "kernel.Lit" 3 [.lit .unit])).isNone
#guard (decode (.con "kernel.Lit" 15 [.lit (.u128 7 8)])).isNone
#guard (decode (.con "kernel.Lit" 10 [.lit (.u32 0x7f800001)])).isNone
#guard (decode (.con "kernel.Lit" 18 [])).isNone
#guard (read? (sample TypeSyntax.ty wide) "sample").isNone
#guard (read? withTypeOf "kernel.Lit").isNone
#guard (read? withTypeOf "missing").isNone

-- Even a rename that leaves all constructor types unchanged breaks the layout.
private def renamed : TypeDecl :=
  { litDecl with ctors := ⟨"integer", [.int]⟩ :: litDecl.ctors.drop 1 }

#guard (read? ((sample ty wide).insert "kernel.Lit" (.type renamed)) "sample").isNone
#guard !checkTypeOf (withTypeOf.erase "kernel.List")
#guard !checkTypeOf (withTypeOf.erase "kernel.Lit")
#guard !checkTypeOf (withTypeOf.erase "kernel.Lit.ty")

-- A type-correct constant body cannot stand in for the checked projection.
private def constant : DefDecl :=
  { typeOfDecl with body := .fn ty [] TypeSyntax.ty (.con "kernel.Ty" [] 0 []) }

#guard !checkTypeOf (withTypeOf.insert "kernel.Lit.ty" (.defn constant))
example : run (sample ty wide).toProgram 10 (applyConfig (.ref "kernel.Lit.ty" []) wide.toValue) =
    (.value (.con "kernel.Ty" 20 []), 10) :=
  run_typeOf (live := sample ty wide) (by decide) (.i128 7 0x8000000000000000)
