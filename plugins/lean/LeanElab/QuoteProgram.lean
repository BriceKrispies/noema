import Lean
import Noema.Graph.Object

/-!
# Quote translated program entries as closed constructor terms (WG-7203)

Keep the entries in translation order, including their original ids. Quoting
constructors directly lets the kernel inspect a body without first reducing a
decoder. The caller still has to check the translation against its source.
-/
namespace LeanElab
open Lean Meta

namespace QuoteProgram

local instance : ToExpr ByteArray where
  toTypeExpr := mkConst ``ByteArray
  toExpr bs := mkApp (mkConst ``ByteArray.mk) (toExpr bs.data)

deriving instance ToExpr for Noema.Ty
deriving instance ToExpr for Noema.Lit
deriving instance ToExpr for Noema.CtorDecl
deriving instance ToExpr for Noema.TypeDecl
deriving instance ToExpr for Noema.IntWidth
deriving instance ToExpr for Noema.FloatWidth
deriving instance ToExpr for Noema.IntOp
deriving instance ToExpr for Noema.IntUnOp
deriving instance ToExpr for Noema.NumCmp
deriving instance ToExpr for Noema.FloatOp
deriving instance ToExpr for Noema.FloatUnOp
deriving instance ToExpr for Noema.MemScalar
deriving instance ToExpr for Noema.Prim
deriving instance ToExpr for Noema.Expr
deriving instance ToExpr for Noema.DefDecl

end QuoteProgram

/-- Reify exactly the object kinds produced by `Noema.Ingest.translate`.
Refuse any other entry instead of dropping it or filling in a default. -/
def quoteProgram (entries : List (Noema.ObjId × Noema.SemObject)) : MetaM Expr := do
  let pair := mkApp2 (mkConst ``Prod [.zero, .zero]) (mkConst ``Noema.ObjId) (mkConst ``Noema.SemObject)
  let terms ← entries.mapM fun (id, obj) => do
    let term ← match obj with
      | .type d => pure (mkApp (mkConst ``Noema.SemObject.type) (toExpr d))
      | .defn d => pure (mkApp (mkConst ``Noema.SemObject.defn) (toExpr d))
      | _ => throwError "quoteProgram: unsupported object {id} ({obj.kind})"
    mkAppM ``Prod.mk #[mkStrLit id, term]
  mkListLit pair terms

end LeanElab
