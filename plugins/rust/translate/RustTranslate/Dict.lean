import RustTranslate.Build
import RustTranslate.Ty
import RustTranslate.IntRules
/-!
# Dictionaries for the standard-library models (WG-6441)

A trait bound of a modelled standard-library item is a leading dictionary argument (`NAMING.md`): the trait's method
at the concrete types.  A primitive's dictionary is a kernel operation, a workspace type's is the translated impl
method, and any other type's is the helper that the models provide, `rust.std.h.dict.<Trait>.<method>@<type>`.
-/
namespace RustTranslate
open RustMir Noema

def cmpOrderingName : String := "rust.std.core::cmp::Ordering"

def intWidthOfTy? (t : NTy) : Option IntWidth :=
  ([IntWidth.u8, .u16, .u32, .u64, .u128, .i8, .i16, .i32, .i64, .i128] : List IntWidth).find? (·.ty.fmt == t.fmt)

/-- The method `method` of the impl of the trait `traitPath` for the non-generic workspace type rendered `selfKey`. -/
def implMethodByKey (w : World) (traitPath method selfKey : String) : Option DefInfo := Id.run do
  let mut r : Option DefInfo := none
  for cv in w.crates do
    let c : TCtx := { w, cv }
    for im in cv.impls do
      match im.traitRef with
      | some tr =>
        if ((cv.def? tr.trait).map (·.path)) == some traitPath && im.generics.params.isEmpty && showTy c 8 im.selfTy == selfKey then
          for it in im.items do
            match cv.def? it.def_ with
            | some ii => if ii.path.endsWith ("::" ++ method) then r := some ii
            | none => pure ()
      | none => pure ()
  return r

/-- The traits whose bound is a dictionary argument of the models, with the method each dictionary is. -/
def dictMethod? : String → Option (String × String)
  | "core::clone::Clone" | "core::marker::Copy" => some ("core::clone::Clone", "clone")
  | "core::cmp::PartialEq" => some ("core::cmp::PartialEq", "eq")
  | "core::cmp::PartialOrd" => some ("core::cmp::PartialOrd", "partial_cmp")
  | "core::cmp::Ord" => some ("core::cmp::Ord", "cmp")
  | "core::default::Default" => some ("core::default::Default", "default")
  | "core::fmt::Display" => some ("core::fmt::Display", "fmt")
  | "core::fmt::Debug" => some ("core::fmt::Debug", "fmt")
  | "core::hash::Hash" => some ("core::hash::Hash", "hash")
  | "core::iter::traits::collect::IntoIterator" => some ("core::iter::traits::collect::IntoIterator", "into_iter")
  | "core::iter::traits::collect::FromIterator" => some ("core::iter::traits::collect::FromIterator", "from_iter")
  | "core::slice::index::SliceIndex" => some ("core::slice::index::SliceIndex", "index")
  | "core::str::pattern::Pattern" => some ("core::str::pattern::Pattern", "into_searcher")
  | "core::convert::From" => some ("core::convert::From", "from")
  | "core::ops::deref::Deref" => some ("core::ops::deref::Deref", "deref")
  | "alloc::slice::Join" => some ("alloc::slice::Join", "join")
  | "alloc::slice::Concat" => some ("alloc::slice::Concat", "concat")
  | "core::iter::traits::accum::Sum" => some ("core::iter::traits::accum::Sum", "sum")
  | "core::fmt::LowerHex" => some ("core::fmt::LowerHex", "fmt")
  | "core::fmt::UpperHex" => some ("core::fmt::UpperHex", "fmt")
  | "core::str::traits::FromStr" => some ("core::str::traits::FromStr", "from_str")
  | "core::ops::index::Index" => some ("core::ops::index::Index", "index")
  | "core::convert::AsRef" => some ("core::convert::AsRef", "as_ref")
  | _ => none

/-- Does the model domain `dom` have the shape of the dictionary of trait `tr`? -/
def dictShape (tr : String) (dom : NTy) : Bool :=
  match tr, dom with
  | "core::clone::Clone", .arrow a [] b | "core::marker::Copy", .arrow a [] b => a.fmt == b.fmt
  | "core::cmp::PartialEq", .arrow _ [] (.arrow _ [] .bool) => true
  | "core::cmp::Ord", .arrow _ [] (.arrow _ [] (.adt n [])) => n == cmpOrderingName
  | "core::cmp::PartialOrd", .arrow _ [] (.arrow _ [] (.adt "rust.std.core::option::Option" _)) => true
  | "core::default::Default", .arrow _ _ _ => false
  | "core::default::Default", _ => true
  | "core::fmt::Display", .arrow _ [] (.arrow _ [] _) | "core::fmt::Debug", .arrow _ [] (.arrow _ [] _) => true
  | "core::hash::Hash", .arrow _ [] (.arrow _ [] _) => true
  | "core::iter::traits::collect::IntoIterator", .arrow _ [] (.adt "rust.std.h.Iter" _) => true
  | "core::iter::traits::collect::FromIterator", .arrow (.adt "rust.std.h.Iter" _) [] _ => true
  -- the same dictionaries in the heap-threading universe of the `@heap` models (an iterator dictionary is passed lifted)
  | "core::iter::traits::collect::IntoIterator", .arrow _ [] (.arrow _ [] (.adt "rust.tuple.2" (.adt "rust.std.h.IterH" _ :: _))) => true
  | "core::iter::traits::collect::FromIterator", .arrow (.adt "rust.std.h.IterH" _) [] _ => true
  -- and of the `@heap@eff` models (WG-6519)
  | "core::iter::traits::collect::IntoIterator", .arrow _ [] (.arrow _ [] (.adt "rust.tuple.2" (.adt "rust.std.h.IterHE" _ :: _))) => true
  | "core::iter::traits::collect::FromIterator", .arrow (.adt "rust.std.h.IterHE" _) [] _ => true
  | "core::iter::traits::collect::IntoIterator", .arrow _ [] (.adt "rust.std.h.IterE" _) => true
  | "core::iter::traits::collect::FromIterator", .arrow (.adt "rust.std.h.IterE" _) [] _ => true
  | "core::slice::index::SliceIndex", .arrow (.array _) [] (.arrow _ [] _) => true
  | "core::slice::index::SliceIndex", .arrow .str [] (.arrow _ [] _) => true
  | "core::str::pattern::Pattern", .arrow _ [] (.adt "rust.std.h.Pat" []) => true
  | "core::convert::From", .arrow _ [] _ => true
  | "core::ops::deref::Deref", .arrow _ [] _ => true
  | "alloc::slice::Join", .arrow (.array _) [] (.arrow _ [] _) => true
  | "alloc::slice::Concat", .arrow (.array _) [] _ => true
  | "core::iter::traits::accum::Sum", .arrow (.adt "rust.std.h.Iter" _) [] _ => true
  | "core::fmt::LowerHex", .arrow _ [] (.arrow _ [] _) | "core::fmt::UpperHex", .arrow _ [] (.arrow _ [] _) => true
  | "core::str::traits::FromStr", .arrow .str [] (.adt "rust.std.core::result::Result" _) => true
  | "core::ops::index::Index", .arrow (.array _) [] (.arrow _ [] _) => true
  | "core::convert::AsRef", .arrow _ [] _ => true
  | _, _ => false

/-- The dictionary of the trait `tr` for the model domain `dom` (`NAMING.md`): a kernel operation for the primitive
types, the translated impl method for a type of the workspace, and for any other standard type the helper
`rust.std.h.dict.<Trait>.<method>@<type>` that the models provide. -/
def dictFor (x : TCtx) (tr : String) (dom : NTy) (method : Option String := none) : Tr B := do
  let (trait, m0) ← (dictMethod? tr).elim (refuse "call:model-dictionary" tr) pure
  let m := method.getD m0
  let self : NTy := match dom with | .arrow a _ _ => a | t => t
  let n1 := 3000200
  let n2 := 3000201
  let ord := fun (k : Nat) => B.con cmpOrderingName [] k []
  let ordTy := Noema.Ty.adt cmpOrderingName []
  let optOrd := Noema.Ty.adt "rust.std.core::option::Option" [ordTy]
  let lam2 := fun (cod : NTy) (body : B) => B.fnNamed n1 self (.arrow self [] cod) (B.fnNamed n2 self cod body)
  let cmpBody := fun (lt eq : B) (mk : Nat → B) => B.ite lt (mk 0) (B.ite eq (mk 1) (mk 2))
  let some_ := fun (e : B) => B.con "rust.std.core::option::Option" [ordTy] 1 [e]
  let key? : Option String := match self with
    | .adt n [] => if n.startsWith "rust." && !n.startsWith "rust.std." then some ((n.drop 5).toString ++ "<>") else none
    | _ => none
  -- the helper is named by the trait's own name and the type it is at (`NAMING.md`); `SliceIndex` is at the index type
  -- and generic over the element
  let short := ((trait.splitOn "::").getLast?).getD trait
  let helper : B :=
    match trait, dom with
    | "core::slice::index::SliceIndex", .arrow (.array e) [] (.arrow idx [] _) =>
      B.ref ("rust.std.h.dict." ++ short ++ "." ++ m ++ "@" ++ idx.fmt) [e]
    -- `SliceIndex<str>`: at `str`, then the index type
    | "core::slice::index::SliceIndex", .arrow .str [] (.arrow idx [] _) =>
      B.ref ("rust.std.h.dict." ++ short ++ "." ++ m ++ "@str@" ++ idx.fmt) []
    -- `Index<I> for [T]` is `I: SliceIndex<[T]>`'s `index`
    | "core::ops::index::Index", .arrow (.array e) [] (.arrow idx [] _) =>
      B.ref ("rust.std.h.dict.SliceIndex.index@" ++ idx.fmt) [e]
    -- `Sum` and `FromStr` are named by the type they produce, `Join` by the separator's relation to the elements
    | "core::iter::traits::accum::Sum", .arrow _ [] r => B.ref ("rust.std.h.dict.Sum.sum@" ++ r.fmt) []
    | "core::str::traits::FromStr", .arrow _ [] (.adt _ (t :: _)) => B.ref ("rust.std.h.dict.FromStr.from_str@" ++ t.fmt) []
    | "alloc::slice::Join", .arrow (.array .str) [] (.arrow .str [] .str) => B.ref "rust.std.h.dict.Join.join@str" []
    | "alloc::slice::Join", .arrow (.array (.array e)) [] (.arrow (.array _) [] _) => B.ref "rust.std.h.dict.Join.join@slice" [e]
    | "alloc::slice::Join", .arrow (.array (.array e)) [] (.arrow _ [] _) => B.ref "rust.std.h.dict.Join.join@elem" [e]
    | "alloc::slice::Concat", .arrow (.array .str) [] .str => B.ref "rust.std.h.dict.Concat.concat@str" []
    -- `AsRef<U>` is named by both types: `str` is `AsRef` of `str` (`OsStr`) and of the path type
    | "core::convert::AsRef", .arrow s [] t => B.ref ("rust.std.h.dict.AsRef.as_ref@" ++ s.fmt ++ "@" ++ t.fmt) []
    | "alloc::slice::Concat", .arrow (.array (.array e)) [] _ => B.ref "rust.std.h.dict.Concat.concat@slice" [e]
    | _, _ => B.ref ("rust.std.h.dict." ++ short ++ "." ++ m ++ "@" ++ self.fmt) []
  match key? with
  | some key =>
    match implMethodByKey x.w trait m key with
    | some ii =>
      if x.w.heapBodies.contains ii.path then refuse "call:model-dictionary" (trait ++ " threads the heap")
      -- `Default` is the value: the impl's `default` takes `unit`
      else if m == "default" then pure (B.app (B.ref (defName ii) []) (B.lit (.lit .unit)))
      else pure (B.ref (defName ii) [])
    | none => refuse "call:model-dictionary" (trait ++ " at " ++ self.fmt)
  | none =>
  match m, intWidthOfTy? self with
  | "clone", some _ => pure (B.fnNamed n1 self self (B.var n1))
  | "eq", some w => pure (lam2 .bool (B.prim (.iCmp .eq w) [B.var n1, B.var n2]))
  | "cmp", some w =>
    pure (lam2 ordTy (cmpBody (B.prim (.iCmp .lt w) [B.var n1, B.var n2]) (B.prim (.iCmp .eq w) [B.var n1, B.var n2]) ord))
  | "partial_cmp", some w =>
    pure (lam2 optOrd (cmpBody (B.prim (.iCmp .lt w) [B.var n1, B.var n2]) (B.prim (.iCmp .eq w) [B.var n1, B.var n2])
      (fun k => some_ (ord k))))
  | "default", some w => pure (B.lit (IntRules.lit w 0))
  | _, _ =>
    match m, self with
    | "clone", .str | "clone", .bool | "clone", .char | "clone", .unit => pure (B.fnNamed n1 self self (B.var n1))
    | "eq", .str => pure (lam2 .bool (B.prim .strEq [B.var n1, B.var n2]))
    | "cmp", .str =>
      pure (lam2 ordTy (cmpBody (B.prim .strLt [B.var n1, B.var n2]) (B.prim .strEq [B.var n1, B.var n2]) ord))
    | "partial_cmp", .str =>
      pure (lam2 optOrd (cmpBody (B.prim .strLt [B.var n1, B.var n2]) (B.prim .strEq [B.var n1, B.var n2])
        (fun k => some_ (ord k))))
    | "default", .str => pure (B.lit (.lit (.str "")))
    | "default", .bool => pure (B.lit (IntRules.bool false))
    | _, _ => pure helper

end RustTranslate
