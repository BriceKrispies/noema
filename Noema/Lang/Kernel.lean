import Noema.Lang.Derive
import Noema.Graph.Object
import Noema.Graph.DataVal
/-!
# The Noema language, Tier 0: the instances of the kernel's object model (WG-6693)

Every inductive type and structure that a layer-3 object (`SemObject`, all 17 kinds) is built from gets its
canonical term here, by `deriving instance NmTerm`; no constructor is mentioned by this file.  Adding a
constructor to any of these types (or a new kind to `SemObject`) needs no change here and none in the printer
or the reader: both are regenerated when the type is rebuilt.  The only edit that can be needed is a new type
that an existing type starts to use, which is one more name in the list below (in dependency order); the
derivation refuses a field whose type has no instance.
-/
namespace Noema
open Lang

deriving instance NmTerm for IntWidth, FloatWidth, IntOp, IntUnOp, NumCmp, FloatOp, FloatUnOp, MemScalar
deriving instance NmTerm for Ty, Lit, Prim, Expr
deriving instance NmTerm for CtorDecl, TypeDecl, EffDecl, DefDecl
deriving instance NmTerm for TransitionDecl, MachineDecl
deriving instance NmTerm for PropExpr, PropRole, PropDecl
deriving instance NmTerm for VStatus, Evidence, EvidenceDecl
deriving instance NmTerm for ResourceBound, ResourceBasis, ResourceDecl
deriving instance NmTerm for ForeignDecl
deriving instance NmTerm for ArgCharset, ArgPiece, ToolLimits, ToolTier, TreeFile, ToolTree, ToolDecl
deriving instance NmTerm for FastImpl, PrimAgreement, PrimitiveDecl
deriving instance NmTerm for FieldTy, CmdField, CmdDecl, CmdSchemaDecl
deriving instance NmTerm for SourceDecl, CensusEntry, CensusDecl
deriving instance NmTerm for DataVal, ValueDecl
deriving instance NmTerm for SemObject

end Noema
