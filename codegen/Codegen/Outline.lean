import Codegen.Code
import Codegen.Live
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# `Codegen.Outline`: large branches as functions of their own

The lowering (`Codegen.Kernel`) makes one function of a definition, and a `case` over every constructor of a type is one
statement whose arms hold the whole of each constructor's code.  A definition that does something different for each
of many constructors (a rule-language evaluator, a structural equality, a schema check) was one function of hundreds of
kilobytes with thousands of locals: a Rust compiler optimising it took more than twenty minutes, and its frame held
every local of every arm at once (Strata, `docs/design/noema-swap-in.md`).

`split` cuts such a function along its branches.  A function of more than `Cfg.maxNodes` statements (`stsNodes`) has
each of its branches (an arm of `ite`, `sw` or `cases`, or a default arm) of at least `Cfg.minNodes` statements that
can stand alone made a function of its own, outermost first, and the function so made is split the same way when it is
still too large.  A function still too large after that (many small arms) has its branches of at least
`Cfg.smallNodes` statements cut too.  A branch that cannot stand alone is entered, and its own branches are tried.

**A branch that can stand alone** leaves only by completing or by ending the program: it has no jump, no `ret`, and no
`brk` / `cont` of a loop outside it (`stsEscapes`).  What flows into it are the variables live at its head
(`liveSts`) that it names: they are the new function's parameters, in the order the branch first names them.  What
flows out is at most one variable: the one it assigns that is live after it (`stSets`), the new function's result.  So
the branch is replaced by `set w (call g ins)`; with no such variable, by `eval (call g ins)`; and a branch that never
completes (`stsDiverges`) by `eval (call g ins)` followed by `unreachable`, so what is live after the call is what was
live after the branch.  A branch that assigns two variables live after it is entered instead; so is one with no
parameter and a result, which the Rust printer would make a constant evaluated once (`Codegen.Rust.func`).

The new function `g` is named `<function>_o<n>`, numbered in the order the branches are met, from the function first
split; its link name is the definition's (`DEF#g`, the part before the first `#` of the function's own), so a failure in
it names the same definition and its loops charge the same fuel; it checks no depth and no stack at entry (the function
it was cut from did).  Its locals are the other variables the branch names, at the types the function gave them.

The meaning is unchanged: the branch runs on the same values, in the same order, and its result is assigned where it
was; a failure fails the same way.  Only the frames differ: one more per outlined branch entered.
-/
namespace Codegen.Outline

open Codegen Codegen.Live

structure Cfg where
  /-- a function of more statements than this is split -/
  maxNodes : Nat := 120
  /-- a branch of fewer statements than this is not made a function -/
  minNodes : Nat := 12
  /-- the same, in a function still too large once its branches of `minNodes` are cut -/
  smallNodes : Nat := 3

/-- What every function cut from one function shares. -/
structure Cx where
  cfg : Cfg
  /-- the functions cut from it are named `<root>_o<n>` -/
  root : String
  /-- the definition part of its link name (before the first `#`); `""` when it has none -/
  owner : String
  /-- the type of every parameter and local of the function -/
  types : Std.HashMap String Ty

structure OS where
  next : Nat := 0
  /-- the functions made so far, newest first -/
  out : List Func := []

abbrev OM := StateM OS

/-- What becomes of a branch that can stand alone: its parameters, its locals, its result variable (`none`: no
result), and whether it never completes. -/
structure Cut where
  ins : List String
  locals : List String
  out : Option String
  diverges : Bool

/-- Whether `b` (a branch, live set `after` after it) can stand alone, and how. -/
def cutOf (cx : Cx) (k : LCtx) (after : VS) (b : List St) : Option Cut :=
  if stsNodes b < cx.cfg.minNodes || stsEscapes [] b then none else
  let vs := dedup (stsVars b)
  if vs.any (fun v => !cx.types.contains v) then none else
  let live := liveVars (liveSts k after b)
  let ins := vs.filter live.contains
  let insS : Std.HashSet String := ins.foldl (fun a x => a.insert x) {}
  let locals := vs.filter (fun v => !insS.contains v)
  let afterV := liveVars after
  let outs := (dedup (stsSets b)).filter afterV.contains
  if stsDiverges b then some { ins, locals, out := none, diverges := true }
  else match outs with
    | [] => some { ins, locals, out := none, diverges := false }
    | [w] => if ins.isEmpty then none else some { ins, locals, out := some w, diverges := false }
    | _ => none

def tyOf (cx : Cx) (x : String) : Ty := cx.types.getD x .void

def varsOfNames (cx : Cx) (xs : List String) : List Var := xs.map fun x => Var.mk x (tyOf cx x)

mutual
/-- The function `f` split (`Cfg.maxNodes`); the functions cut from it are added to the state. -/
def splitFn (fuel : Nat) (cx : Cx) (f : Func) : OM Func :=
  match fuel with
  | 0 => pure f
  | fuel + 1 =>
    match f with
    | .mk name link ret ps ls slots entry [.mk lbl body] =>
      if jumpsSts body || stsNodes body ≤ cx.cfg.maxNodes then pure f
      else do
        let body' ← goL fuel cx {} {} body
        -- still too large: many small branches (a `case` over many constructors with a few statements each); cut
        -- those too, down to `Cfg.smallNodes`
        let body' ← if stsNodes body' ≤ cx.cfg.maxNodes || cx.cfg.smallNodes ≥ cx.cfg.minNodes then pure body'
          else goL fuel { cx with cfg := { cx.cfg with minNodes := cx.cfg.smallNodes } } {} {} body'
        pure (.mk name link ret ps ls slots entry [.mk lbl body'])
    | _ => pure f

/-- The statements `xs` (live set `after` after them), their branches cut where they can stand alone. -/
def goL (fuel : Nat) (cx : Cx) (k : LCtx) (after : VS) (xs : List St) : OM (List St) :=
  match fuel with
  | 0 => pure xs
  | fuel + 1 => (xs.zip (afters k after xs)).mapM fun (x, lv) => goSt fuel cx k lv x

def goSt (fuel : Nat) (cx : Cx) (k : LCtx) (after : VS) (x : St) : OM St :=
  match fuel with
  | 0 => pure x
  | fuel + 1 =>
    match x with
    | .ite c t e => do
      let t' ← branch fuel cx k after t
      let e' ← branch fuel cx k after e
      pure (.ite c t' e')
    | .sw ty e arms d => do
      let arms' ← arms.mapM fun (n, b) => do pure (n, ← branch fuel cx k after b)
      let d' ← branch fuel cx k after d
      pure (.sw ty e arms' d')
    | .cases n e arms d => do
      let arms' ← arms.mapM fun (c, bs, b) => do pure (c, bs, ← branch fuel cx k after b)
      let d' ← branch fuel cx k after d
      pure (.cases n e arms' d')
    | .loop l body => do
      let head := liveSt k after (.loop l body)
      let k' : LCtx := { k with brk := (l, after) :: k.brk, cont := (l, head) :: k.cont }
      pure (.loop l (← goL fuel cx k' head body))
    | other => pure other

/-- A branch `b` (live set `after` after it): a call of the function made of it when it can stand alone, else `b`
with its own branches cut. -/
def branch (fuel : Nat) (cx : Cx) (k : LCtx) (after : VS) (b : List St) : OM (List St) :=
  match fuel with
  | 0 => pure b
  | fuel + 1 =>
    match cutOf cx k after b with
    | none => goL fuel cx k after b
    | some cut => do
      let s ← get
      set { s with next := s.next + 1 }
      let name := cx.root ++ "_o" ++ toString s.next
      let link := if cx.owner.isEmpty then name else cx.owner ++ "#" ++ name
      let (res, body) := match cut.out with
        | some w => (tyOf cx w, b ++ [St.ret (.var w)])
        | none => (Ty.void, b)
      let g := Func.mk name link res (varsOfNames cx cut.ins) (varsOfNames cx cut.locals) [] "entry" [.mk "entry" body]
      let g' ← splitFn fuel cx g
      modify fun s => { s with out := g' :: s.out }
      let call : Ex := .call name (cut.ins.map Ex.var)
      pure (match cut.out, cut.diverges with
        | _, true => [St.eval call, St.unreachable]
        | some w, false => [St.set w call]
        | none, false => [St.eval call])
end

/-- `f` split, and the functions cut from it, in the order they were made: `f` first. -/
def split (cfg : Cfg) (f : Func) : List Func :=
  match f with
  | .mk name link _ ps ls _ _ bs =>
    let types : Std.HashMap String Ty :=
      (ps ++ ls).foldl (fun m (v : Var) => match v with | .mk x t => m.insert x t) {}
    let owner := if link.contains '#' then (link.splitOn "#").headD "" else ""
    let fuel := 4 * (bs.foldl (fun n (b : Block) => match b with | .mk _ xs => n + stsNodes xs) 0) + 8
    let (f', s) := (splitFn fuel { cfg, root := name, owner, types } f).run {}
    f' :: s.out.reverse


/-! ## Arms that are one computation

`Codegen.Kernel.lowerCase` lowers each arm of a `case` on its own, so arms that do the same thing (a `_ -> false` the
source wrote once, reaching the kernel as one arm per constructor) are as many copies under different fresh locals.
`armKey` is an arm's text with the variables it assigns itself (its own fresh locals) numbered in the order it names them
and every other variable by name: two arms with one key compute the same from the same values. -/

namespace Key

def n (k : Nat) : String := toString k

mutual
def ty : Ty → String
  | .sint b => "i" ++ n b
  | .uint b => "u" ++ n b
  | .float b => "f" ++ n b
  | .ptr => "p"
  | .void => "v"
  | .agg x => "A" ++ x ++ ";"
  | .fn ps r => "F(" ++ tys ps ++ ")" ++ ty r
  | .sum x => "S" ++ x ++ ";"
  | .array t => "[" ++ ty t ++ "]"
  | .str => "s"
  | .big => "B"
  | .clo ps r => "C(" ++ tys ps ++ ")" ++ ty r
def tys : List Ty → String
  | [] => ""
  | t :: ts => ty t ++ "," ++ tys ts
end

mutual
def ex (v : String → String) : Ex → String
  | .var x => v x
  | .int t k => "#" ++ ty t ++ ":" ++ n k
  | .floatBits b k => "f" ++ n b ++ ":" ++ n k
  | .bin o t a b => "(b" ++ n o.ctorIdx ++ ty t ++ " " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .cmp o t a b => "(c" ++ n o.ctorIdx ++ ty t ++ " " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .bnot t a => "(~" ++ ty t ++ " " ++ ex v a ++ ")"
  | .conv t f a => "(cv" ++ ty t ++ ty f ++ " " ++ ex v a ++ ")"
  | .bitcast t f a => "(bc" ++ ty t ++ ty f ++ " " ++ ex v a ++ ")"
  | .sat t f a => "(st" ++ ty t ++ ty f ++ " " ++ ex v a ++ ")"
  | .sqrt t a => "(sq" ++ ty t ++ " " ++ ex v a ++ ")"
  | .load t a => "(ld" ++ ty t ++ " " ++ ex v a ++ ")"
  | .offset a b => "(of " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .addr x => "(ad " ++ x ++ ")"
  | .call f as => "(call " ++ f ++ " " ++ exs v as ++ ")"
  | .select c a b => "(sel " ++ ex v c ++ " " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .funcRef f => "(fr " ++ f ++ ")"
  | .callInd t f as => "(ci" ++ ty t ++ " " ++ ex v f ++ " " ++ exs v as ++ ")"
  | .mkAgg x fs => "(agg " ++ x ++ " " ++ exs v fs ++ ")"
  | .field e f => "(fd " ++ ex v e ++ " " ++ f ++ ")"
  | .mkSum x k fs => "(sum " ++ x ++ " " ++ k ++ " " ++ exs v fs ++ ")"
  | .mkArr t es => "(arr" ++ ty t ++ " " ++ exs v es ++ ")"
  | .arrLen a => "(len " ++ ex v a ++ ")"
  | .arrGet t a i => "(get" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v i ++ ")"
  | .arrSet t a i x => "(set" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v i ++ " " ++ ex v x ++ ")"
  | .arrPush t a x => "(push" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v x ++ ")"
  | .arrMake t a x => "(make" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v x ++ ")"
  | .arrSlice t a o k => "(slice" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v o ++ " " ++ ex v k ++ ")"
  | .arrConcat t a b => "(concat" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .strLit x => "\"" ++ n x.length ++ ":" ++ x ++ "\""
  | .strOp o as => "(so" ++ n o.ctorIdx ++ " " ++ exs v as ++ ")"
  | .bigOp o as => "(bo" ++ n o.ctorIdx ++ " " ++ exs v as ++ ")"
  | .recUpd x b fs => "(upd " ++ x ++ " " ++ ex v b ++ " " ++ fields v fs ++ ")"
  | .mkClo t f cs => "(clo" ++ ty t ++ " " ++ f ++ " " ++ exs v cs ++ ")"
  | .callClo t f as => "(cc" ++ ty t ++ " " ++ ex v f ++ " " ++ exs v as ++ ")"
def exs (v : String → String) : List Ex → String
  | [] => ""
  | e :: es => ex v e ++ "," ++ exs v es
def fields (v : String → String) : List (String × Ex) → String
  | [] => ""
  | (f, e) :: fs => f ++ "=" ++ ex v e ++ "," ++ fields v fs
end

mutual
def st (v : String → String) : St → String
  | .set x e => "(= " ++ v x ++ " " ++ ex v e ++ ")"
  | .store t a b => "(store" ++ ty t ++ " " ++ ex v a ++ " " ++ ex v b ++ ")"
  | .eval e => "(ev " ++ ex v e ++ ")"
  | .copyBytes a b k => "(cpy " ++ ex v a ++ " " ++ ex v b ++ " " ++ n k ++ ")"
  | .zeroBytes a k => "(zero " ++ ex v a ++ " " ++ n k ++ ")"
  | .trap c e => "(trap " ++ ex v c ++ " " ++ ex v e ++ ")"
  | .goto l => "(goto " ++ l ++ ")"
  | .branch c a b => "(br " ++ ex v c ++ " " ++ a ++ " " ++ b ++ ")"
  | .switch t e arms d =>
    "(switch" ++ ty t ++ " " ++ ex v e ++ " " ++ String.join (arms.map fun (Arm.mk k l) => n k ++ ":" ++ l ++ ",") ++ d ++ ")"
  | .ret e => "(ret " ++ ex v e ++ ")"
  | .retVoid => "(ret)"
  | .unreachable => "(unreachable)"
  | .ite c a b => "(if " ++ ex v c ++ " " ++ sts v a ++ " " ++ sts v b ++ ")"
  | .sw t e arms d => "(sw" ++ ty t ++ " " ++ ex v e ++ " " ++ sw v arms ++ " " ++ sts v d ++ ")"
  | .loop l b => "(loop " ++ l ++ " " ++ sts v b ++ ")"
  | .brk l => "(brk " ++ l ++ ")"
  | .cont l => "(cont " ++ l ++ ")"
  | .cases x e arms d => "(cases " ++ x ++ " " ++ ex v e ++ " " ++ cs v arms ++ " " ++ sts v d ++ ")"
  | .fail e => "(fail " ++ ex v e ++ ")"
def sts (v : String → String) : List St → String
  | [] => "[]"
  | x :: xs => st v x ++ ";" ++ sts v xs
def sw (v : String → String) : List (Nat × List St) → String
  | [] => ""
  | (k, b) :: rest => n k ++ ":" ++ sts v b ++ "," ++ sw v rest
def cs (v : String → String) : List (String × List String × List St) → String
  | [] => ""
  | (k, bs, b) :: rest => k ++ "(" ++ String.join (bs.map fun x => v x ++ ",") ++ "):" ++ sts v b ++ "," ++ cs v rest
end

end Key

/-- The key of the statements `b` (an arm): its own variables (those it assigns) numbered by first mention, the others
by name.  Two arms with one key are the same computation on the same values. -/
def armKey (b : List St) : String :=
  let own : Std.HashSet String := (stsSets b).foldl (fun a x => a.insert x) {}
  let order : Std.HashMap String Nat :=
    (dedup ((stsVars b).filter own.contains)).foldl (fun (m : Std.HashMap String Nat) x => m.insert x m.size) {}
  Key.sts (fun x => match order.get? x with | some i => "$" ++ toString i | none => "%" ++ x) b

/-- The arms of a `cases` with no default (`[unreachable]`): the largest group (first on a tie) of at least two arms
that bind no field they read and are one computation (`armKey`) becomes the default, and leaves the arms.  The same
statements run for the same constructors. -/
def shareArms (arms : List (String × List String × List St)) (d : List St) :
    List (String × List String × List St) × List St :=
  match d with
  | [.unreachable] =>
    let keyed := arms.map fun (_, bs, b) =>
      let named : Std.HashSet String := (stsVars b).foldl (fun a x => a.insert x) {}
      if bs.any (fun x => x != "" && named.contains x) then none else some (armKey b)
    let counts : Std.HashMap String Nat :=
      keyed.foldl (fun m o => match o with | some key => m.insert key (m.getD key 0 + 1) | none => m) {}
    let best := keyed.foldl (fun (acc : Option (String × Nat)) o =>
      match o with
      | some key =>
        let c := counts.getD key 0
        if c ≥ 2 && c > (acc.map (·.2)).getD 1 then some (key, c) else acc
      | none => acc) none
    match best with
    | none => (arms, d)
    | some (key, _) =>
      let pairs := arms.zip keyed
      match pairs.find? (fun (_, o) => o == some key) with
      | some ((_, _, b), _) => ((pairs.filter (fun (_, o) => o != some key)).map (·.1), b)
      | none => (arms, d)
  | _ => (arms, d)

end Codegen.Outline
