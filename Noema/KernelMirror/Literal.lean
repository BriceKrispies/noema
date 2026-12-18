import Noema.KernelMirror.Type

/-!
# Writable literal syntax and its type projection (WG-6452)

The data reader needs only the literal declaration. Running the projection
also requires the type syntax package and the exact stored definition.
Neither check changes which definitions the kernel trusts.
-/
namespace Noema.KernelMirror.LiteralSyntax
open Noema.Ingest

def ty : Ty := .adt "kernel.Lit" []

/-- The field types are all base types. There are no recursive names to rename. -/
def litDecl : TypeDecl :=
  ⟨0, [⟨"int", [.int]⟩, ⟨"bool", [.bool]⟩, ⟨"str", [.str]⟩, ⟨"unit", []⟩,
       ⟨"u64", [.u64]⟩, ⟨"u8", [.u8]⟩, ⟨"u16", [.u16]⟩, ⟨"u32", [.u32]⟩,
       ⟨"i32", [.i32]⟩, ⟨"i64", [.i64]⟩, ⟨"f32", [.f32]⟩, ⟨"f64", [.f64]⟩,
       ⟨"bytes", [.bytes]⟩, ⟨"i8", [.i8]⟩, ⟨"i16", [.i16]⟩,
       ⟨"u128", [.u64, .u64]⟩, ⟨"i128", [.u64, .u64]⟩, ⟨"char", [.char]⟩]⟩

theorem decl_eq_meta : litDecl = Meta.litDecl := rfl

def expected : Snapshot := Snapshot.empty.insert "kernel.Lit" (.type litDecl)

def check (live : Snapshot) : Bool := TypePackage.check expected live ["kernel.Lit"]

theorem check_expected : check expected = true := by decide

/-- Keep the exact bit patterns. Both 128-bit forms store the low word first. -/
def encode : Lit → DataVal
  | .int v => .con "kernel.Lit" 0 [.lit (.int v)]
  | .bool b => .con "kernel.Lit" 1 [.lit (.bool b)]
  | .str s => .con "kernel.Lit" 2 [.lit (.str s)]
  | .unit => .con "kernel.Lit" 3 []
  | .u64 v => .con "kernel.Lit" 4 [.lit (.u64 v)]
  | .u8 v => .con "kernel.Lit" 5 [.lit (.u8 v)]
  | .u16 v => .con "kernel.Lit" 6 [.lit (.u16 v)]
  | .u32 v => .con "kernel.Lit" 7 [.lit (.u32 v)]
  | .i32 v => .con "kernel.Lit" 8 [.lit (.i32 v)]
  | .i64 v => .con "kernel.Lit" 9 [.lit (.i64 v)]
  | .f32 v => .con "kernel.Lit" 10 [.lit (.f32 v)]
  | .f64 v => .con "kernel.Lit" 11 [.lit (.f64 v)]
  | .bytes b => .con "kernel.Lit" 12 [.lit (.bytes b)]
  | .i8 v => .con "kernel.Lit" 13 [.lit (.i8 v)]
  | .i16 v => .con "kernel.Lit" 14 [.lit (.i16 v)]
  | .u128 lo hi => .con "kernel.Lit" 15 [.lit (.u64 lo), .lit (.u64 hi)]
  | .i128 lo hi => .con "kernel.Lit" 16 [.lit (.u64 lo), .lit (.u64 hi)]
  | .char c => .con "kernel.Lit" 17 [.lit (.char c)]

private def reflectData : DataVal → Value
  | .con "kernel.Lit" k fields => .con "meta.Lit" k (DataVal.toValueList fields)
  | d => d.toValue

private theorem reflect_encode (l : Lit) : reflectData (encode l) = Meta.quoteLit l := by
  cases l <;> rfl

def decode : DataVal → Option Lit :=
  TypePackage.decode encode (fun d => Meta.unquoteLit (reflectData d))

/-- Even a readable meta.Lit alias must re-encode to the original data. -/
theorem decode_iff (d : DataVal) (l : Lit) : decode d = some l ↔ encode l = d :=
  TypePackage.decode_iff (read := fun v => Meta.unquoteLit (reflectData v))
    (fun a => by rw [reflect_encode, Meta.unquote_quoteLit]) d l

def read? (live : Snapshot) (key : ObjId) : Option Lit :=
  if check live then
    match live.get? key with
    | some (.value v) => if v.ty = ty then decode v.val else none
    | _ => none
  else none

theorem read_iff (live : Snapshot) (key : ObjId) (l : Lit) :
    read? live key = some l ↔ check live = true ∧
      live.get? key = some (.value ⟨ty, encode l⟩) := by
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
        · simpa [h] using (decode_iff d l).trans eq_comm
        · simp [h]

theorem typed {live : Snapshot} (ok : check live = true) (l : Lit) :
    ValTy live.toProgram (encode l).toValue ty := by
  have hr : "kernel.Lit" ∈ ["kernel.Lit"] := .head _
  have h : live.toProgram.type? "kernel.Lit" = some litDecl :=
    TypePackage.type_lookup ok hr .refl rfl
  apply DataVal.checkWith_sound live.toProgram live.toProgram.type? (fun _ _ ht => ht)
  unfold ty
  cases l <;> rw [encode, DataVal.checkWith, h] <;> rfl

/-- The case alternatives follow literal tags. Their results use the distinct
type tags, which also have slots for type variables, arrows, ADTs and arrays. -/
def typeOfDecl : DefDecl :=
  ⟨0, .arrow ty [] TypeSyntax.ty, .fn ty [] TypeSyntax.ty (.case (.var 0)
    ([0, 1, 2, 3, 4, 8, 9, 10, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21].map
      fun k => .con "kernel.Ty" [] k []))⟩

def withTypeOf : Snapshot :=
  (TypeSyntax.expected.insert "kernel.Lit" (.type litDecl)).insert "kernel.Lit.ty" (.defn typeOfDecl)

def checkTypeOf (live : Snapshot) : Bool :=
  check live && TypeSyntax.check live &&
    decide (live.get? "kernel.Lit.ty" = some (.defn typeOfDecl))

theorem check_withTypeOf : checkTypeOf withTypeOf = true := by decide

/-- A concrete closed package passes the ordinary kernel checker as well. -/
theorem withTypeOf_wellTyped : withTypeOf.toProgram.WellTyped :=
  Check.checkSnapshot_ok rfl

/-- The reference machine resolves the definition in the checked snapshot.
Its result is the writable type representation of the source literal's type. -/
theorem run_typeOf {live : Snapshot} (ok : checkTypeOf live = true) (l : Lit) :
    run live.toProgram 10 (applyConfig (.ref "kernel.Lit.ty" []) (encode l).toValue) =
      (.value (TypeSyntax.encode l.ty).toValue, 10) := by
  have found := of_decide_eq_true (Bool.and_eq_true_iff.mp ok).2
  have lookup : live.toProgram.def? "kernel.Lit.ty" = some typeOfDecl := by
    simp only [Snapshot.toProgram, found]
  rw [applyConfig, run, step, lookup]
  cases l <;> rfl

end Noema.KernelMirror.LiteralSyntax
