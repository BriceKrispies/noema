import RustTranslate.Ty
/-!
# Cell keys (WG-6441)

A cell type is identified by its kind (`Cell`, `RefCell`, `Atomic`, `Mutex`, `Once`) and its content type; the heap
(`Heap.lean`) has one array per key, and the rules that call a cell operation name the definition of that key.
-/
namespace RustTranslate
open Noema

/-- A cell content type that occurs in the workspace: its key (`<kind>@<type>`), kind, the type stored in the heap
array and the type of the value of the cell. -/
structure CellKey where
  key : String
  kind : String
  content : NTy
  value : NTy

/-- `RefCell` and `Mutex` store the value with a borrow flag. -/
def CellKey.flagged (k : CellKey) : Bool := k.kind == "RefCell" || k.kind == "Mutex"

def cellKeyName (kind : String) (t : String) : String := kind ++ "@" ++ t

def tuple2 (a b : NTy) : NTy := .adt (tupleName 2) [a, b]

def optionName : TypeId := "rust.std.core::option::Option"

/-- The state of a `OnceLock`/`OnceCell` (`models/96_threads.nm`): not set, being initialised, set (WG-6545). -/
def onceStName : TypeId := "rust.std.h.OnceSt"

def contentOf (kind : String) (v : NTy) : NTy :=
  if kind == "RefCell" || kind == "Mutex" then tuple2 v .i64
  else if kind == "Once" then .adt onceStName [v]
  else v

/-- The key of a cell type from its kind and content type, if the content is closed and translatable. -/
def cellKeyOf (c : TCtx) (kind : String) (t : Nat) : Tr CellKey := do
  if !tyClosed c 16 t then refuse "type:cell-generic" (showTy c 6 t) else
  let v ← tyTr c 64 t
  pure { key := cellKeyName kind (showTy c 8 t), kind, content := contentOf kind v, value := v }

/-- The key of an atomic, from the name of its integer type (`Atomic::<u64>::load` has no type argument). -/
def atomicKeyOf (t : String) : Tr CellKey :=
  let v? : Option NTy := match t with
    | "bool" => some .bool
    | "u8" => some .u8 | "u16" => some .u16 | "u32" => some .u32 | "u64" | "usize" => some .u64
    | "i8" => some .i8 | "i16" => some .i16 | "i32" => some .i32 | "i64" | "isize" => some .i64
    | _ => none
  match v? with
  | some v => pure { key := cellKeyName "Atomic" t, kind := "Atomic", content := v, value := v }
  | none => refuse "type:cell-generic" t

def cellOpName (op : String) (key : String) : String := "rust.heap.op." ++ op ++ "@" ++ key

end RustTranslate
