import Noema.Layer2.Contract
import NynPlugin.Nmir3
import NynPlugin.Nmir3Fx
import NynPlugin.Nmir3Eval
import NynPlugin.NmirObjects
/-!
# NMIR's layer 3 as store objects (WG-6646)

The objects `noema-nyn-syntax nmir3-commit` writes for one program, beside its layer-1 sources and its NMIR function
objects (`nmir-objects`):

```
nmir3.Region nmir3.Call nmir3.Ret nmir3.S nmir3.Req     -- kernel types of the layer-3 meaning (`NynPlugin.Nmir3`)
nmir3.host                                              -- the host effect
nmir3.find nmir3.get nmir3.put nmir3.ld* nmir3.st* ...  -- the runtime definitions
nmir3.fn:<program>:<symbol>                             -- a translated function: its kernel definition
l2.up:nmir:<program>:<symbol>                           -- Defined (nmir3.fn:..., nmir.lower) or Refused (nmir.<rule>, reason)
nmir3.fx:<program>:<symbol>                             -- its effect summary (`NynPlugin.Nmir3Fx`)
nmir3.image:<program>                                   -- the image: every static and external data symbol, in
                                                           index order, with its bytes and mutability
```

```
nmir3.Fx    = Fx (writes reads : nmir3.Strs) (sources : nmir3.Srcs)
nmir3.Strs  = Nil | Cons str nmir3.Strs
nmir3.Srcs  = Nil | Cons (class where : str) nmir3.Srcs
nmir3.Image = Image (program : str) (symbols : nmir3.Syms)
nmir3.Syms  = Nil | Cons (link : str) (bytes : bytes) (mutable : bool) (defined : bool) nmir3.Syms
```

An image symbol with `defined` false and no bytes is external data (the host's); one with `defined` true and no
bytes is the address of a function.
-/
namespace NynStore.L3

open Noema NynPlugin

def tFx : TypeId := "nmir3.Fx"
def tStrs : TypeId := "nmir3.Strs"
def tSrcs : TypeId := "nmir3.Srcs"
def tImage : TypeId := "nmir3.Image"
def tSyms : TypeId := "nmir3.Syms"

def fxId (program symbol : String) : ObjId := s!"nmir3.fx:{program}:{symbol}"
def imageId (program : String) : ObjId := s!"nmir3.image:{program}"

def storeTypes : List (ObjId × SemObject) :=
  [(tStrs, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, .adt tStrs []]⟩]⟩),
   (tSrcs, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, .str, .adt tSrcs []]⟩]⟩),
   (tFx, .type ⟨0, [⟨"Fx", [.adt tStrs [], .adt tStrs [], .adt tSrcs []]⟩]⟩),
   (tSyms, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, .bytes, .bool, .bool, .adt tSyms []]⟩]⟩),
   (tImage, .type ⟨0, [⟨"Image", [.str, .adt tSyms []]⟩]⟩)]

/-- The kernel types, the host effect and the runtime definitions. -/
def kernelObjects : List (ObjId × SemObject) :=
  Nmir3.typeDecls.map (fun (k, d) => (k, .type d)) ++ [(Nmir3.effHost, .effect Nmir3.hostDecl)] ++
  Nmir3.runtimeDefs.map (fun (k, d) => (k, .defn d)) ++ storeTypes

def strsD (xs : List String) : DataVal :=
  xs.foldr (fun x acc => .con tStrs 1 [.lit (.str x), acc]) (.con tStrs 0 [])

def srcsD (xs : List (String × String)) : DataVal :=
  xs.foldr (fun (a, b) acc => .con tSrcs 1 [.lit (.str a), .lit (.str b), acc]) (.con tSrcs 0 [])

def sorted (xs : List String) : List String := (xs.toArray.qsort (· < ·)).toList

def fxD (s : Nmir3Fx.Summary) : DataVal :=
  .con tFx 0 [strsD (sorted s.writes.toList), strsD (sorted s.reads.toList),
    srcsD ((s.sources.toList.toArray.qsort fun a b => a.1 < b.1 || (a.1 == b.1 && a.2 < b.2)).toList)]

def imageD (p : Nmir3.Prog) : DataVal :=
  let defined : Std.HashSet String := p.fns.foldl (fun h (s, _) => h.insert s) {}
  .con tImage 0 [.lit (.str p.program), p.image.foldr (fun l acc =>
    match p.statics.get? l with
    | some (bytes, _, m) => .con tSyms 1 [.lit (.str l), .lit (.bytes ⟨bytes.toArray.map (·.toUInt8)⟩), .lit (.bool m),
        .lit (.bool true), acc]
    | none => .con tSyms 1 [.lit (.str l), .lit (.bytes .empty), .lit (.bool false), .lit (.bool (defined.contains l)), acc])
    (.con tSyms 0 [])]

/-- The image read back: per symbol its link, bytes, mutability and whether the program defines it. -/
def imageOf (d : DataVal) : Option (Array (String × ByteArray × Bool × Bool)) := Id.run do
  let .con _ 0 [_, syms] := d | return none
  let mut out : Array (String × ByteArray × Bool × Bool) := #[]
  let mut cur := syms
  for _ in [0:d.size + 1] do
    match cur with
    | .con _ 1 [.lit (.str l), .lit (.bytes b), .lit (.bool m), .lit (.bool df), rest] =>
      out := out.push (l, b, m, df)
      cur := rest
    | .con _ 0 [] => return some out
    | _ => return none
  return none

/-- Every object of a program's layer 3: definitions, translations, effect summaries and the image. -/
def programObjects (p : Nmir3.Prog) (sums : Std.HashMap String Nmir3Fx.Summary) : Array (ObjId × SemObject) := Id.run do
  let mut objs : Array (ObjId × SemObject) := #[]
  for (s, r) in p.fns do
    let key := NmirObj.fnKey p.program s
    match r with
    | .ok d =>
      objs := objs.push (Nmir3.fnDefId p.program s, .defn d)
      objs := objs.push (Layer2.Translation.object ⟨"nmir", key, [.defined (Nmir3.fnDefId p.program s) "nmir.lower"]⟩)
      objs := objs.push (fxId p.program s, .value ⟨.adt tFx [], fxD ((sums.get? s).getD {})⟩)
    | .error e =>
      let (rule, why) := match e.splitOn "|" with
        | r :: rest => (r, "|".intercalate rest)
        | [] => ("nmir.form", e)
      objs := objs.push (Layer2.Translation.object ⟨"nmir", key, [.refused rule why]⟩)
  objs := objs.push (imageId p.program, .value ⟨.adt tImage [], imageD p⟩)
  return objs

end NynStore.L3
