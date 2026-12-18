import Noema.Ingest.TypePackage
import Noema.Meta.Quote
import Noema.Graph.DataEval

/-!
# The writable type syntax package (WG-6452)

The store uses the canonical tags of the existing reflection package.
Only the two declaration identifiers change. The expected snapshot is a
specification for the check. The live input comes from a separate revision.
-/
namespace Noema.KernelMirror.TypeSyntax
open Noema.Ingest

def ty : Ty := .adt "kernel.Ty" []
private def list (a : Ty) : Ty := .adt "kernel.List" [a]

def listDecl : TypeDecl :=
  ⟨1, [⟨"nil", []⟩, ⟨"cons", [.tvar 0, list (.tvar 0)]⟩]⟩

def tyDecl : TypeDecl :=
  ⟨0, [⟨"int", []⟩, ⟨"bool", []⟩, ⟨"str", []⟩, ⟨"unit", []⟩, ⟨"u64", []⟩,
       ⟨"tvar", [.int]⟩, ⟨"arrow", [ty, list .str, ty]⟩, ⟨"adt", [.str, list ty]⟩,
       ⟨"u8", []⟩, ⟨"u16", []⟩, ⟨"u32", []⟩, ⟨"i32", []⟩, ⟨"i64", []⟩,
       ⟨"f32", []⟩, ⟨"f64", []⟩, ⟨"bytes", []⟩, ⟨"array", [ty]⟩, ⟨"i8", []⟩,
       ⟨"i16", []⟩, ⟨"u128", []⟩, ⟨"i128", []⟩, ⟨"char", []⟩]⟩

mutual
private def mirrorField : Ty → Ty
  | .adt n args =>
    let id := if n = "meta.Ty" then "kernel.Ty" else if n = "meta.List" then "kernel.List" else n
    .adt id (mirrorFields args)
  | .array t => .array (mirrorField t)
  | .arrow a es b => .arrow (mirrorField a) es (mirrorField b)
  | t => t
private def mirrorFields : List Ty → List Ty
  | [] => []
  | t :: ts => mirrorField t :: mirrorFields ts
end

/-- Rename only references to the two reflected types inside constructor fields. -/
def mirrorDecl (d : TypeDecl) : TypeDecl :=
  { d with ctors := d.ctors.map fun c => { c with fields := mirrorFields c.fields } }

/-- Compare the complete declarations, including names that value typing cannot observe. -/
theorem decls_eq_meta :
    tyDecl = mirrorDecl Meta.tyDecl ∧ listDecl = mirrorDecl Meta.listDecl := ⟨rfl, rfl⟩

def expected : Snapshot :=
  (Snapshot.empty.insert "kernel.List" (.type listDecl)).insert "kernel.Ty" (.type tyDecl)

def check (live : Snapshot) : Bool := TypePackage.check expected live ["kernel.Ty"]

theorem check_expected : check expected = true := by decide

private def nilData : DataVal := .con "kernel.List" 0 []
private def consData (h t : DataVal) : DataVal := .con "kernel.List" 1 [h, t]

private def strings : List String → DataVal
  | [] => nilData
  | s :: ss => consData (.lit (.str s)) (strings ss)

mutual
/-- A first-order store value. Names inside the syntax (including type
identifiers and effect labels) are literal data and are never rewritten. -/
def encode : Ty → DataVal
  | .int => .con "kernel.Ty" 0 []
  | .bool => .con "kernel.Ty" 1 []
  | .str => .con "kernel.Ty" 2 []
  | .unit => .con "kernel.Ty" 3 []
  | .u64 => .con "kernel.Ty" 4 []
  | .tvar i => .con "kernel.Ty" 5 [.lit (.int i)]
  | .arrow a e b => .con "kernel.Ty" 6 [encode a, strings e, encode b]
  | .adt n as => .con "kernel.Ty" 7 [.lit (.str n), types as]
  | .u8 => .con "kernel.Ty" 8 []
  | .u16 => .con "kernel.Ty" 9 []
  | .u32 => .con "kernel.Ty" 10 []
  | .i32 => .con "kernel.Ty" 11 []
  | .i64 => .con "kernel.Ty" 12 []
  | .f32 => .con "kernel.Ty" 13 []
  | .f64 => .con "kernel.Ty" 14 []
  | .bytes => .con "kernel.Ty" 15 []
  | .array t => .con "kernel.Ty" 16 [encode t]
  | .i8 => .con "kernel.Ty" 17 []
  | .i16 => .con "kernel.Ty" 18 []
  | .u128 => .con "kernel.Ty" 19 []
  | .i128 => .con "kernel.Ty" 20 []
  | .char => .con "kernel.Ty" 21 []
private def types : List Ty → DataVal
  | [] => nilData
  | t :: ts => consData (encode t) (types ts)
end

mutual
private def reflectData : DataVal → Value
  | .lit l => .lit l
  | .con n k ds =>
    let name := if n = "kernel.Ty" then "meta.Ty" else if n = "kernel.List" then "meta.List" else n
    .con name k (reflectFields ds)
private def reflectFields : List DataVal → List Value
  | [] => []
  | d :: ds => reflectData d :: reflectFields ds
end

private theorem reflect_strings : (ss : List String) → reflectData (strings ss) = Meta.quoteStrs ss
  | [] => rfl
  | s :: ss => by
    change Meta.qCons (Meta.qStr s) (reflectData (strings ss)) = _
    rw [reflect_strings ss]; rfl

mutual
private theorem reflect_encode : (t : Ty) → reflectData (encode t) = Meta.quoteTy t
  | .int | .bool | .str | .unit | .u64 | .u8 | .u16 | .u32 | .i32 | .i64 | .f32 | .f64
  | .bytes | .i8 | .i16 | .u128 | .i128 | .char | .tvar _ => rfl
  | .array t => by
    change Value.con "meta.Ty" 16 [reflectData (encode t)] = _
    rw [reflect_encode t]; rfl
  | .arrow a e b => by
    change Value.con "meta.Ty" 6 [reflectData (encode a), reflectData (strings e), reflectData (encode b)] = _
    rw [reflect_encode a, reflect_strings e, reflect_encode b]; rfl
  | .adt n as => by
    change Value.con "meta.Ty" 7 [Meta.qStr n, reflectData (types as)] = _
    rw [reflect_types as]; rfl
private theorem reflect_types : (ts : List Ty) → reflectData (types ts) = Meta.quoteTyList ts
  | [] => rfl
  | t :: ts => by
    change Meta.qCons (reflectData (encode t)) (reflectData (types ts)) = _
    rw [reflect_encode t, reflect_types ts]; rfl
end

/-- Mixed namespaces and any noncanonical data are rejected, even when
reflection alone would read the same type. -/
def decode : DataVal → Option Ty :=
  TypePackage.decode encode (fun d => Meta.unquoteTy (reflectData d))

theorem decode_iff (d : DataVal) (t : Ty) : decode d = some t ↔ encode t = d :=
  TypePackage.decode_iff (read := fun v => Meta.unquoteTy (reflectData v))
    (fun a => by rw [reflect_encode, Meta.unquote_quoteTy]) d t

/-- Read by identity from the same snapshot whose type closure was checked. -/
def read? (live : Snapshot) (key : ObjId) : Option Ty :=
  if check live then
    match live.get? key with
    | some (.value v) => if v.ty = ty then decode v.val else none
    | _ => none
  else none

theorem read_iff (live : Snapshot) (key : ObjId) (t : Ty) :
    read? live key = some t ↔ check live = true ∧
      live.get? key = some (.value ⟨ty, encode t⟩) := by
  cases ok : check live with
  | false => simp [read?, ok]
  | true =>
    cases found : live.get? key with
    | none => simp [read?, ok, found]
    | some o =>
      cases o <;> simp [read?, ok, found]
      next v =>
        obtain ⟨a, d⟩ := v
        by_cases h : a = ty
        · simpa [h] using (decode_iff d t).trans eq_comm
        · simp [h]

private structure Layout (P : Program) : Prop where
  hasTy : P.type? "kernel.Ty" = some tyDecl
  hasList : P.type? "kernel.List" = some listDecl

variable {P : Program}

private theorem strings_typed (h : Layout P) :
    (ss : List String) → ValTy P (strings ss).toValue (list .str)
  | [] => .con h.hasList (k := 0) rfl .nil
  | _ :: ss => .con h.hasList (k := 1) rfl (.cons .lit (.cons (strings_typed h ss) .nil))

mutual
private theorem encode_typed (h : Layout P) : (t : Ty) → ValTy P (encode t).toValue ty
  | .int => .con h.hasTy (k := 0) rfl .nil
  | .bool => .con h.hasTy (k := 1) rfl .nil
  | .str => .con h.hasTy (k := 2) rfl .nil
  | .unit => .con h.hasTy (k := 3) rfl .nil
  | .u64 => .con h.hasTy (k := 4) rfl .nil
  | .tvar _ => .con h.hasTy (k := 5) rfl (.cons .lit .nil)
  | .arrow a e b => .con h.hasTy (k := 6) rfl
      (.cons (encode_typed h a) (.cons (strings_typed h e) (.cons (encode_typed h b) .nil)))
  | .adt _ as => .con h.hasTy (k := 7) rfl (.cons .lit (.cons (types_typed h as) .nil))
  | .u8 => .con h.hasTy (k := 8) rfl .nil
  | .u16 => .con h.hasTy (k := 9) rfl .nil
  | .u32 => .con h.hasTy (k := 10) rfl .nil
  | .i32 => .con h.hasTy (k := 11) rfl .nil
  | .i64 => .con h.hasTy (k := 12) rfl .nil
  | .f32 => .con h.hasTy (k := 13) rfl .nil
  | .f64 => .con h.hasTy (k := 14) rfl .nil
  | .bytes => .con h.hasTy (k := 15) rfl .nil
  | .array t => .con h.hasTy (k := 16) rfl (.cons (encode_typed h t) .nil)
  | .i8 => .con h.hasTy (k := 17) rfl .nil
  | .i16 => .con h.hasTy (k := 18) rfl .nil
  | .u128 => .con h.hasTy (k := 19) rfl .nil
  | .i128 => .con h.hasTy (k := 20) rfl .nil
  | .char => .con h.hasTy (k := 21) rfl .nil
private theorem types_typed (h : Layout P) : (ts : List Ty) → ValTy P (types ts).toValue (list ty)
  | [] => .con h.hasList (k := 0) rfl .nil
  | t :: ts => .con h.hasList (k := 1) rfl (.cons (encode_typed h t) (.cons (types_typed h ts) .nil))
end

/-- Every source type, including nested type arguments and latent effects,
has a well-typed representation under the checked live declarations. -/
theorem typed {live : Snapshot} (ok : check live = true) (t : Ty) :
    ValTy live.toProgram (encode t).toValue ty := by
  have hr : "kernel.Ty" ∈ ["kernel.Ty"] := .head _
  have dep : "kernel.List" ∈ expected.depsOf "kernel.Ty" := by decide
  exact encode_typed ⟨TypePackage.type_lookup ok hr .refl rfl,
    TypePackage.type_lookup ok hr (.step dep .refl) rfl⟩ t

end Noema.KernelMirror.TypeSyntax
