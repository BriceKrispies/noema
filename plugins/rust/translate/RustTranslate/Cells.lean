import RustTranslate.Ty
/-!
# Cell keys (WG-6441)

A cell type is identified by its kind (`Cell`, `RefCell`) and its content type; the heap (`Heap.lean`) has one array per
key, and the rules that call a cell operation name the definition of that key.
-/
namespace RustTranslate
open Noema

/-- A cell content type that occurs in the workspace: its key (`Cell@T` or `RefCell@T`), kind and content type. -/
structure CellKey where
  key : String
  isRefCell : Bool
  content : NTy
  value : NTy

def cellKeyName (kind : String) (t : String) : String := kind ++ "@" ++ t

def tuple2 (a b : NTy) : NTy := .adt (tupleName 2) [a, b]

/-- The key of a cell type from its kind and content type, if the content is closed and translatable. -/
def cellKeyOf (c : TCtx) (isRefCell : Bool) (t : Nat) : Tr CellKey := do
  if !tyClosed c 16 t then refuse "type:cell-generic" (showTy c 6 t) else
  let v ← tyTr c 64 t
  pure { key := cellKeyName (if isRefCell then "RefCell" else "Cell") (showTy c 8 t), isRefCell,
         content := if isRefCell then tuple2 v .i64 else v, value := v }


def cellOpName (op : String) (key : String) : String := "rust.heap.op." ++ op ++ "@" ++ key

end RustTranslate
