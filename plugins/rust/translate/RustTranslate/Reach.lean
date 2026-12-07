import RustTranslate.Census
/-!
# The bodies a program reaches from its entry (WG-6519)

What must translate for a program to run is what its entry reaches, not the whole workspace.  The MIR is generic
(nothing is monomorphised), so the reach is computed by rapid type analysis over the generic bodies:

* **Direct edges.** A call resolved to an item; a closure built (an aggregate of a closure); a function item used as a
  value; a constant or static read (an unevaluated constant, a promoted constant, a pointer into an allocation that
  names a function or a static).
* **Trait dispatch.** A call that rustc could not resolve to one item (a `virtual` call through a vtable, a `generic`
  call on a type parameter, a function item of a trait method) reaches the implementations of that trait item for the
  types that are **live**: the heads (algebraic type, primitive) of every type a reached body mentions in its locals
  or in the generic arguments of its calls and constructions.  A blanket implementation (`impl<T> Tr for T`) is always
  a candidate.  A trait item with a default body reaches the default as well.
* **Calls into the standard library.** A model's code is not in the export, but it calls back into the workspace
  through the bounds of the item it implements: calling `<[T]>::sort` with `T = Key` requires `Key: Ord`, so the
  implementations of `Ord` (and its supertraits) for the heads of `Key` are reached.  The bounds are those of the
  callee record (its own and every parent's).  A bound on a type parameter of the caller is resolved against the live
  heads.
* **Unsizing to `dyn`.** A cast of a concrete type to `dyn Tr` builds a vtable: the implementations of `Tr` and its
  supertraits for that type are reached.
* **Drops.** Dropping a value whose type mentions an algebraic type with a `Drop` implementation reaches that `drop`.

The answer is an upper bound of what one run can execute; it is exact for direct calls and for dispatch on the live
types.  Everything here is pure.
-/
namespace RustTranslate
open RustMir

/-- Known supertraits of standard traits (the export has no trait records for the standard library). -/
def stdSupers (t : String) : List String :=
  match t with
  | "core::cmp::Ord" => ["core::cmp::Eq", "core::cmp::PartialOrd", "core::cmp::PartialEq"]
  | "core::cmp::PartialOrd" => ["core::cmp::PartialEq"]
  | "core::cmp::Eq" => ["core::cmp::PartialEq"]
  | "core::error::Error" => ["core::fmt::Debug", "core::fmt::Display"]
  | "core::marker::Copy" => ["core::clone::Clone"]
  | "core::iter::traits::double_ended::DoubleEndedIterator" | "core::iter::traits::exact_size::ExactSizeIterator"
  | "core::iter::traits::marker::FusedIterator" => ["core::iter::traits::iterator::Iterator"]
  | "core::ops::function::Fn" => ["core::ops::function::FnMut", "core::ops::function::FnOnce"]
  | "core::ops::function::FnMut" => ["core::ops::function::FnOnce"]
  | "core::ops::deref::DerefMut" => ["core::ops::deref::Deref"]
  | _ => []

/-- The head of a type: what an implementation's self type is matched on. -/
def tyHead (cv : CV) (fuel : Nat) (ix : Nat) : String :=
  match fuel with
  | 0 => "?"
  | fuel + 1 =>
    match cv.tys[ix]? with
    | some (.adt d _) => ((cv.defs[d]?).map (·.path)).getD "?"
    | some (.foreignTy d) => ((cv.defs[d]?).map (·.path)).getD "?"
    | some .bool => "bool"
    | some .char => "char"
    | some (.sint k) => s!"i{k.val}"
    | some (.uint k) => s!"u{k.val}"
    | some (.float k) => s!"f{k.val}"
    | some .str => "str"
    | some (.array _ _) | some (.slice _) => "[]"
    | some (.ref _ t) | some (.rawPtr _ t) => tyHead cv fuel t
    | some (.tuple _) => "()"
    | some (.param _ _) => "*"
    | some (.closure d _) => "closure:" ++ (((cv.defs[d]?).map (·.path)).getD "?")
    | some (.fnPtr ..) | some (.fnItem ..) => "fn"
    | some (.dyn _) => "dyn"
    | some .never => "!"
    | _ => "?"

/-- Every head a type mentions (the type and its arguments, to any depth); `*` when it mentions a type parameter. -/
def tyHeads (cv : CV) : Nat → Nat → List String
  | 0, _ => []
  | fuel + 1, ix =>
    let args := fun (l : List GArg) => l.foldl (fun acc a => match a with | .ty t => acc ++ tyHeads cv fuel t | _ => acc) []
    match cv.tys[ix]? with
    | some (.adt d a) => (((cv.defs[d]?).map (·.path)).getD "?") :: args a
    | some (.array t _) | some (.slice t) => "[]" :: tyHeads cv fuel t
    | some (.ref _ t) | some (.rawPtr _ t) | some (.pattern t) => tyHeads cv fuel t
    | some (.tuple ts) => "()" :: ts.foldl (fun acc t => acc ++ tyHeads cv fuel t) []
    | some (.closure d a) => ("closure:" ++ (((cv.defs[d]?).map (·.path)).getD "?")) :: args a
    | some (.fnItem _ a) => "fn" :: args a
    | some (.fnPtr _ _ _ ts) => "fn" :: ts.foldl (fun acc t => acc ++ tyHeads cv fuel t) []
    | some (.alias _ _ a) => args a
    | some (.dyn ps) => "dyn" :: ps.foldl (fun acc p => match p with
        | .trait _ a | .proj _ a _ => acc ++ args a
        | .auto _ => acc) []
    | some _ => [tyHead cv 2 ix]
    | none => []

/-- The traits of a `dyn` type (principal and the others), by path. -/
def dynTraits (cv : CV) (fuel : Nat) (ix : Nat) : List String :=
  match fuel with
  | 0 => []
  | fuel + 1 =>
    match cv.tys[ix]? with
    | some (.dyn ps) => ps.filterMap fun p => match p with
        | .trait d _ => (cv.defs[d]?).map (·.path)
        | _ => none
    | some (.ref _ t) | some (.rawPtr _ t) | some (.slice t) | some (.array t _) => dynTraits cv fuel t
    | some (.adt _ a) => a.foldl (fun acc g => match g with | .ty t => acc ++ dynTraits cv fuel t | _ => acc) []
    | _ => []

/-- The workspace's implementations, indexed for dispatch. -/
structure Impls where
  /-- Trait item path to (self head, implementing item path). -/
  ofItem : Std.HashMap String (Array (String × String)) := {}
  /-- Trait path to (self head, its implementing item paths). -/
  ofTrait : Std.HashMap String (Array (String × List String)) := {}
  /-- Trait path to the paths of its items (with or without a default body). -/
  items : Std.HashMap String (List String) := {}
  /-- Trait item path to its trait. -/
  traitOf : Std.HashMap String String := {}
  /-- Workspace trait path to its supertraits. -/
  supers : Std.HashMap String (List String) := {}

def Impls.ofWorld (w : World) : Impls := Id.run do
  let mut r : Impls := {}
  for cv in w.crates do
    for tr in cv.traits do
      let tp := ((cv.defs[tr.def_]?).map (·.path)).getD ""
      let its := tr.items.filterMap fun it => (cv.defs[it.def_]?).map (·.path)
      r := { r with items := r.items.insert tp its }
      for ip in its do r := { r with traitOf := r.traitOf.insert ip tp }
      let sups := tr.generics.preds.filterMap fun p => match p with
        | .trait 0 d (.ty s :: _) =>
          match cv.tys[s]?, (cv.defs[d]?).map (·.path) with
          | some (.param 0 _), some sp => if sp != tp then some sp else none
          | _, _ => none
        | _ => none
      r := { r with supers := r.supers.insert tp sups }
    for im in cv.impls do
      match im.traitRef with
      | none => pure ()
      | some trf =>
        let tp := ((cv.defs[trf.trait]?).map (·.path)).getD ""
        let h := tyHead cv 8 im.selfTy
        let paths := im.items.filterMap fun it => (cv.defs[it.def_]?).map (·.path)
        r := { r with ofTrait := r.ofTrait.insert tp ((r.ofTrait.getD tp #[]).push (h, paths)) }
        for it in im.items do
          match it.traitItem.bind (cv.defs[·]?), cv.defs[it.def_]? with
          | some ti, some di =>
            r := { r with ofItem := r.ofItem.insert ti.path ((r.ofItem.getD ti.path #[]).push (h, di.path)),
                          traitOf := r.traitOf.insert ti.path tp }
          | _, _ => pure ()
  return r

/-- Supertraits, transitively. -/
def Impls.closure (ix : Impls) (t : String) : List String := Id.run do
  let mut out : List String := [t]
  let mut todo : List String := [t]
  for _ in [0:16] do
    match todo with
    | [] => break
    | x :: rest =>
      todo := rest
      for s in ix.supers.getD x [] ++ stdSupers x do
        if !out.contains s then
          out := out ++ [s]
          todo := todo ++ [s]
  return out

/-- What one body asks for. -/
structure Wants where
  bodies : List String := []
  heads : List String := []
  /-- Trait items called without a resolution to one item. -/
  items : List String := []
  /-- (trait, heads of the type it is required of); `*` among the heads means a type parameter. -/
  traits : List (String × List String) := []

def opConstTy : Operand → Option Nat
  | .const (.value t _) | .const (.unevaluated t _ _ _) | .const (.typeLevel t _) => some t
  | _ => none

/-- The defs named by an allocation, following its relocations. -/
def allocDefs (cv : CV) : Nat → Nat → List Nat
  | 0, _ => []
  | fuel + 1, a =>
    match cv.allocs[a]? with
    | some (.function d _) | some (.static d _) => [d]
    | some (.memory _ _ _ _ rs) => rs.foldl (fun acc (_, a2) => acc ++ allocDefs cv fuel a2) []
    | _ => []

def wantsOf (w : World) (cv : CV) (path : String) (generics : Generics) (locals : List Local) (blocks : List Block) :
    Wants := Id.run do
  let pathOf := fun (d : Nat) => ((cv.defs[d]?).map (·.path)).getD ""
  let isBody := fun (p : String) => w.body.contains p
  let mut out : Wants := {}
  for lc in locals do out := { out with heads := out.heads ++ tyHeads cv 12 lc.ty }
  let _ := generics
  -- a def named as a value: a body, or a trait item (dispatch)
  let named := fun (o : Wants) (d : Nat) (args : List GArg) =>
    let p := pathOf d
    let o := { o with heads := o.heads ++ args.foldl (fun acc g => match g with | .ty t => acc ++ tyHeads cv 8 t | _ => acc) [] }
    if isBody p then { o with bodies := p :: o.bodies } else
    match cv.defs[d]? with
    | some di => if di.kind == 16 || di.kind == 11 then { o with items := p :: o.items } else o
    | none => o
  let constant := fun (o : Wants) (c : Constant) =>
    match c with
    | .unevaluated _ d args (some k) => named { o with bodies := (pathOf d ++ "::{promoted#" ++ toString k ++ "}") :: o.bodies } d args
    | .unevaluated _ d args none => named o d args
    | .value t v =>
      let o := match cv.tys[t]? with
        | some (.fnItem d args) => named o d args
        | _ => o
      match v with
      | .scalarPtr a _ | .slice a _ | .indirect a _ => (allocDefs cv 16 a).foldl (fun o d => named o d []) o
      | _ => o
    | _ => o
  let operand := fun (o : Wants) (op : Operand) => match op with
    | .const c => constant o c
    | _ => o
  -- the bounds of a standard-library callee, instantiated by the call's arguments
  let stdBounds := fun (o : Wants) (d : Nat) (args : List GArg) =>
    let p := pathOf d
    match w.calleeRec.get? p with
    | none => o
    | some l =>
      match (w.crates[l.crate]?).bind fun c2 => (c2.callees[l.idx]?).map (c2, ·) with
      | none => o
      | some (c2, rec) =>
        rec.generics.preds.foldl (fun o pr => match pr with
          | .trait 0 td (.ty s :: _) =>
            match c2.tys[s]?, (c2.defs[td]?).map (·.path) with
            | some (.param i _), some tp =>
              let hs := match args[i]? with
                | some (.ty t) => tyHeads cv 8 t
                | _ => ["*"]
              if tp.startsWith "core::marker::" then o else { o with traits := (tp, hs) :: o.traits }
            | _, _ => o
          | _ => o) o
  for blk in blocks do
    for st in blk.stmts do
      match st.kind with
      | .assign _ rv =>
        match rv with
        | .use op | .repeat_ op _ | .unary _ op => out := operand out op
        | .binary _ a b => out := operand (operand out a) b
        | .aggregate k ops =>
          out := ops.foldl operand out
          match k with
          | .closure d args => out := named out d args
          | .adt d _ args _ => out := { out with heads := pathOf d :: out.heads ++ args.foldl (fun acc g => match g with | .ty t => acc ++ tyHeads cv 8 t | _ => acc) [] }
          | _ => pure ()
        | .cast (.ptrCoercion k _) op dst =>
          out := operand out op
          if k.val == 5 then
            let src : Option Nat := match op with
              | .copy p | .move p => if p.projs.isEmpty then (locals[p.loc]?).map (·.ty) else none
              | o => opConstTy o
            match src with
            | some s =>
              let hs := tyHeads cv 8 s
              for tp in dynTraits cv 8 dst do out := { out with traits := (tp, hs) :: out.traits }
              -- the drop of the value behind the vtable
              out := { out with traits := ("core::ops::drop::Drop", hs) :: out.traits }
            | none => pure ()
        | .cast _ op _ => out := operand out op
        | .threadLocalRef d => out := named out d []
        | _ => pure ()
      | _ => pure ()
    match blk.term.kind with
    | .call func args _ _ _ _ res | .tailCall func args res =>
      out := args.foldl operand out
      match res with
      | .item d targs =>
        let p := pathOf d
        out := named out d targs
        match cv.defs[d]? with
        | some di => if di.cls == 2 || di.cls == 3 then out := stdBounds out d targs
        | none => pure ()
        let _ := p
      | .virtual_ d _ targs | .generic d targs =>
        out := { out with items := pathOf d :: out.items,
                          heads := out.heads ++ targs.foldl (fun acc g => match g with | .ty t => acc ++ tyHeads cv 8 t | _ => acc) [] }
        -- a standard trait item called on a parameter: its bounds as well
        match cv.defs[d]? with
        | some di => if di.cls == 2 || di.cls == 3 then out := stdBounds out d targs
        | none => pure ()
      | .shim _ d targs => out := named out d targs
      | .closure | .fnPointer | .unknown => out := operand out func
      | .intrinsic _ _ => pure ()
    | .drop p _ _ _ =>
      match locals[p.loc]? with
      | some lc => if p.projs.isEmpty then out := { out with traits := ("core::ops::drop::Drop", tyHeads cv 12 lc.ty) :: out.traits }
      | none => pure ()
    | _ => pure ()
  let _ := path
  return out

/-- The result of a reach: the reached bodies in discovery order, and for each the bodies that first reached it. -/
structure Reached where
  order : Array String := #[]
  seen : Std.HashMap String String := {}
  heads : Std.HashMap String Unit := {}

/-- The body of a path (`::{promoted#k}` for a promoted constant), as the translation names it. -/
def bodyAt? (w : World) (p : String) : Option (CV × String × Generics × List Local × List Block) :=
  match w.body.get? p with
  | some l => (w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?).map fun b => (cv, p, b.generics, b.locals, b.blocks)
  | none =>
    match p.splitOn "::{promoted#" with
    | [owner, rest] =>
      let k := String.ofList rest.toList.dropLast
      match w.promotedAt.get? (owner ++ "#" ++ k), w.body.get? owner with
      | some l, some lo =>
        match (w.crates[l.crate]?).bind (fun cv => (cv.promoted[l.idx]?).map (cv, ·)),
              (w.crates[lo.crate]?).bind fun cv => cv.bodies[lo.idx]? with
        | some (cv, pb), some ob => some (cv, p, ob.generics, pb.locals, pb.blocks)
        | _, _ => none
      | _, _ => none
    | _ => none

def reach (w : World) (ix : Impls) (entries : List String) (skip : List String := []) : Reached := Id.run do
  let mut r : Reached := {}
  for s in skip do r := { r with seen := r.seen.insert s "<skipped>" }
  let mut todo : Array (String × String) := (entries.map (·, "<entry>")).toArray
  let mut items : Std.HashMap String Unit := {}
  let mut traits : Std.HashMap String (Std.HashMap String Unit) := {}
  let mut anyTraits : Std.HashMap String Unit := {}
  for _ in [0:64] do
    if todo.isEmpty then break
    -- the bodies reached directly
    for _ in [0:100000000] do
      match todo.back? with
      | none => break
      | some (p, from_) =>
        todo := todo.pop
        if !r.seen.contains p then
          match bodyAt? w p with
          | none => pure ()
          | some (cv, _, g, ls, bs) =>
            r := { r with seen := r.seen.insert p from_, order := r.order.push p }
            let wt := wantsOf w cv p g ls bs
            for h in wt.heads do r := { r with heads := r.heads.insert h () }
            for b in wt.bodies do if !r.seen.contains b then todo := todo.push (b, p)
            for it in wt.items do items := items.insert it ()
            for (tp, hs) in wt.traits do
              for t in ix.closure tp do
                if hs.contains "*" then anyTraits := anyTraits.insert t ()
                let cur := traits.getD t {}
                traits := traits.insert t (hs.foldl (fun m h => m.insert h ()) cur)
    -- dispatch on the live heads
    let live := fun (h : String) => h == "*" || r.heads.contains h
    for (it, _) in items.toList do
      if r.seen.contains it then pure () else if w.body.contains it then todo := todo.push (it, "<default>")
      for (h, ip) in ix.ofItem.getD it #[] do
        if live h && !r.seen.contains ip then todo := todo.push (ip, it)
    for (tp, hs) in traits.toList do
      let anyH := anyTraits.contains tp
      for (h, ips) in ix.ofTrait.getD tp #[] do
        if h == "*" || hs.contains h || (anyH && live h) then
          for ip in ips do if !r.seen.contains ip then todo := todo.push (ip, tp)
      for dp in ix.items.getD tp [] do
        if w.body.contains dp && !r.seen.contains dp then todo := todo.push (dp, tp)
  return r

end RustTranslate
