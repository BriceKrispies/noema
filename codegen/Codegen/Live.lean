import Codegen.Code
import Std.Data.HashSet
/-!
# `Codegen.Live`: occurrences and liveness of variables in structured statements (WG-6867)

What a statement reads, and which variables (and record fields) some path from a point reads before assigning them, over
the structured statements of `Codegen.Code` (`ite`, `sw`, `cases`, `loop` with `brk` / `cont`).  The Rust printer moves a
value at its last use and declares a local in the narrowest block where it is dead at the head (`Codegen.Rust`); the
outlining of large branches into functions of their own reads which variables flow in and out of a branch
(`Codegen.Outline`).

The tokens are a variable `x` and a field `x.f` of a record variable (`fieldTok`): reading a field chain `x.f.g...` reads
the token `x.f`; reading the whole variable reads `x`; a record update `R { f: e, ..x }` reads the fields of `x` it keeps.
Assigning `x` kills `x` and every `x.f`.
-/
namespace Codegen.Live

open Codegen

/-- The token of field `f` of variable `x`. -/
def fieldTok (x f : String) : String := x ++ "." ++ f

/-- A variable-rooted chain of field reads `x.f.g...`: the variable and the fields, outermost last. -/
def fieldPath : Ex → Option (String × List String)
  | .var x => some (x, [])
  | .field e f => (fieldPath e).map fun (x, fs) => (x, fs ++ [f])
  | _ => none

/-- The token a field chain reads: `x.f` for `x.f.g...`. -/
def pathTok (x : String) (fs : List String) : String :=
  match fs with
  | [] => x
  | f :: _ => fieldTok x f

/-- The variable of a token (the part before its first `.`). -/
def tokVar (t : String) : String := (t.splitOn ".").headD t

abbrev VS := Std.HashSet String

/-- The records' fields, by record name (`Env.aggs`). -/
abbrev AggT := List (String × List (String × Ty))

mutual
/-- Every token occurrence in `e`, with repeats. -/
def exOcc (ag : AggT) : Ex → List String
  | .var x => [x]
  | .int _ _ => [] | .floatBits _ _ => [] | .addr _ => [] | .funcRef _ => [] | .strLit _ => []
  | .bin _ _ a b => exOcc ag a ++ exOcc ag b
  | .cmp _ _ a b => exOcc ag a ++ exOcc ag b
  | .bnot _ a => exOcc ag a | .conv _ _ a => exOcc ag a | .bitcast _ _ a => exOcc ag a | .sat _ _ a => exOcc ag a
  | .sqrt _ a => exOcc ag a | .load _ a => exOcc ag a
  | .offset a b => exOcc ag a ++ exOcc ag b
  | .call _ args => exsOcc ag args
  | .select a b d => exOcc ag a ++ exOcc ag b ++ exOcc ag d
  | .callInd _ f args => exOcc ag f ++ exsOcc ag args
  | .mkAgg _ fs => exsOcc ag fs
  | .field e f =>
    match fieldPath (.field e f) with
    | some (x, fs) => [pathTok x fs]
    | none => exOcc ag e
  | .mkSum _ _ fs => exsOcc ag fs
  | .mkArr _ es => exsOcc ag es
  | .arrLen a => exOcc ag a
  | .arrGet _ a i => exOcc ag a ++ exOcc ag i
  | .arrSet _ a i v => exOcc ag a ++ exOcc ag i ++ exOcc ag v
  | .arrPush _ a v => exOcc ag a ++ exOcc ag v
  | .arrMake _ n v => exOcc ag n ++ exOcc ag v
  | .arrSlice _ a o n => exOcc ag a ++ exOcc ag o ++ exOcc ag n
  | .arrConcat _ a b => exOcc ag a ++ exOcc ag b
  | .strOp _ args => exsOcc ag args
  | .bigOp _ args => exsOcc ag args
  | .recUpd n b fs =>
    (match b, ag.lookup n with
     | .var x, some fl => (fl.filter fun p => !(fs.any (·.1 == p.1))).map fun p => fieldTok x p.1
     | _, _ => exOcc ag b) ++ fieldsOcc ag fs
  | .mkClo _ _ caps => exsOcc ag caps
  | .callClo _ f args => exOcc ag f ++ exsOcc ag args
def exsOcc (ag : AggT) : List Ex → List String
  | [] => []
  | e :: es => exOcc ag e ++ exsOcc ag es
def fieldsOcc (ag : AggT) : List (String × Ex) → List String
  | [] => []
  | (_, e) :: fs => exOcc ag e ++ fieldsOcc ag fs
end

def addAll (v : VS) (xs : List String) : VS := xs.foldl (fun a x => a.insert x) v

def unionVS (a b : VS) : VS := b.fold (fun acc x => acc.insert x) a

/-- `v` without the variable `y` and its fields: what an assignment of `y` kills. -/
def killVar (v : VS) (y : String) : VS :=
  let v := v.erase y
  let pre := y ++ "."
  if v.fold (fun b t => b || pre.isPrefixOf t) false then v.fold (fun acc t => if pre.isPrefixOf t then acc.erase t else acc) v
  else v

/-- What a statement evaluates itself (not its nested statements). -/
def headOcc (ag : AggT) : St → List String
  | .set _ e => exOcc ag e
  | .store _ a b => exOcc ag a ++ exOcc ag b
  | .eval e => exOcc ag e
  | .copyBytes a b _ => exOcc ag a ++ exOcc ag b
  | .zeroBytes a _ => exOcc ag a
  | .trap c e => exOcc ag c ++ exOcc ag e
  | .branch c _ _ => exOcc ag c
  | .switch _ e _ _ => exOcc ag e
  | .ret e => exOcc ag e
  | .ite c _ _ => exOcc ag c
  | .sw _ e _ _ => exOcc ag e
  | .cases _ e _ _ => exOcc ag e
  | .fail e => exOcc ag e
  | .goto _ => [] | .retVoid => [] | .unreachable => [] | .loop _ _ => [] | .brk _ => [] | .cont _ => []

/-- Live sets at the exit and at the head of the enclosing loops, by label, and the records' fields. -/
structure LCtx where
  brk : List (String × VS) := []
  cont : List (String × VS) := []
  ag : AggT := []

mutual
/-- Every token occurrence in `x`, nested statements included, with repeats. -/
def occSt (ag : AggT) : St → List String
  | .ite c t e => exOcc ag c ++ occSts ag t ++ occSts ag e
  | .sw _ e arms d => exOcc ag e ++ occSw ag arms ++ occSts ag d
  | .cases _ e arms d => exOcc ag e ++ occCases ag arms ++ occSts ag d
  | .loop _ body => occSts ag body
  | other => headOcc ag other
def occSts (ag : AggT) : List St → List String
  | [] => []
  | x :: xs => occSt ag x ++ occSts ag xs
def occSw (ag : AggT) : List (Nat × List St) → List String
  | [] => []
  | arm :: rest => occSts ag arm.2 ++ occSw ag rest
def occCases (ag : AggT) : List (String × List String × List St) → List String
  | [] => []
  | arm :: rest => occSts ag arm.2.2 ++ occCases ag rest
end

/-- Iterate `step` from `head` until the set stops growing, at most `fuel` times.  The sets only grow (`step` is
extensive) and stay inside a finite universe, so the fuel is a bound on the growth, not a cut-off. -/
def growFix (step : VS → VS) : Nat → VS → VS
  | 0, head => head
  | fuel + 1, head =>
    let next := step head
    if next.size == head.size then head else growFix step fuel next

mutual
/-- The tokens live before `x` given those live after it.  A loop is the fixpoint of its head's live set, which
holds only tokens that occur in the body, in `after` or in the live sets of the enclosing loops; the fuel is the
size of that universe plus one, so the iteration always reaches the fixpoint. -/
def liveSt (k : LCtx) (after : VS) (x : St) : VS :=
  match x with
  | .set y e => addAll (killVar after y) (exOcc k.ag e)
  | .ret e => addAll {} (exOcc k.ag e)
  | .fail e => addAll {} (exOcc k.ag e)
  | .retVoid => {}
  | .unreachable => {}
  | .ite c t e => addAll (unionVS (liveSts k after t) (liveSts k after e)) (exOcc k.ag c)
  | .sw _ e arms d => addAll (liveSw k after arms (liveSts k after d)) (exOcc k.ag e)
  | .cases _ e arms d => addAll (liveCases k after arms (liveSts k after d)) (exOcc k.ag e)
  | .loop l body =>
    let names := (occSts k.ag body).length + after.size + (k.brk.foldl (fun n p => n + p.2.size) 0)
      + (k.cont.foldl (fun n p => n + p.2.size) 0) + 1
    growFix (fun head =>
      unionVS head (liveSts { k with brk := (l, after) :: k.brk, cont := (l, head) :: k.cont } head body)) names {}
  | .brk l => match k.brk.lookup l with | some v => v | none => after
  | .cont l => match k.cont.lookup l with | some v => v | none => after
  | other => addAll after (headOcc k.ag other)
def liveSts (k : LCtx) (after : VS) : List St → VS
  | [] => after
  | x :: xs => liveSt k (liveSts k after xs) x
def liveSw (k : LCtx) (after : VS) : List (Nat × List St) → VS → VS
  | [], acc => acc
  | arm :: rest, acc => liveSw k after rest (unionVS acc (liveSts k after arm.2))
def liveCases (k : LCtx) (after : VS) : List (String × List String × List St) → VS → VS
  | [], acc => acc
  | arm :: rest, acc =>
    let inArm := arm.2.1.foldl (fun v b => killVar v b) (liveSts k after arm.2.2)
    liveCases k after rest (unionVS acc inArm)
end

mutual
/-- The number of statements in `x`, itself and everything nested in it. -/
def stNodes : St → Nat
  | .ite _ t e => 1 + stsNodes t + stsNodes e
  | .sw _ _ arms d => 1 + swNodes arms + stsNodes d
  | .cases _ _ arms d => 1 + caseNodes arms + stsNodes d
  | .loop _ b => 1 + stsNodes b
  | _ => 1
def stsNodes : List St → Nat
  | [] => 0
  | x :: xs => stNodes x + stsNodes xs
def swNodes : List (Nat × List St) → Nat
  | [] => 0
  | arm :: rest => stsNodes arm.2 + swNodes rest
def caseNodes : List (String × List String × List St) → Nat
  | [] => 0
  | arm :: rest => stsNodes arm.2.2 + caseNodes rest
end

mutual
/-- Whether a statement jumps between labelled blocks (`goto`, `branch`, `switch`): such a function is a dispatch over its
blocks, not structured statements. -/
def jumpsSt : St → Bool
  | .goto _ => true
  | .branch _ _ _ => true
  | .switch _ _ _ _ => true
  | .ite _ t e => jumpsSts t || jumpsSts e
  | .sw _ _ arms d => jumpsSw arms || jumpsSts d
  | .loop _ body => jumpsSts body
  | .cases _ _ arms d => jumpsCases arms || jumpsSts d
  | .set _ _ => false | .store _ _ _ => false | .eval _ => false | .copyBytes _ _ _ => false
  | .zeroBytes _ _ => false | .trap _ _ => false | .ret _ => false | .retVoid => false
  | .unreachable => false | .brk _ => false | .cont _ => false | .fail _ => false
def jumpsSts : List St → Bool
  | [] => false
  | x :: xs => jumpsSt x || jumpsSts xs
def jumpsSw : List (Nat × List St) → Bool
  | [] => false
  | arm :: rest => jumpsSts arm.2 || jumpsSw rest
def jumpsCases : List (String × List String × List St) → Bool
  | [] => false
  | arm :: rest => jumpsSts arm.2.2 || jumpsCases rest
end

/-! ## Variables named, and control that leaves a block -/

/-- The variables of tokens. -/
def tokVars (ts : List String) : List String := ts.map tokVar

/-- The variables some token of `v` names (`x` for `x` and for `x.f`). -/
def liveVars (v : VS) : Std.HashSet String := v.fold (fun acc t => acc.insert (tokVar t)) {}

/-- `xs` without repeats, in the order of first occurrence. -/
def dedup (xs : List String) : List String :=
  (xs.foldl (fun (acc : List String × Std.HashSet String) x =>
    if acc.2.contains x then acc else (x :: acc.1, acc.2.insert x)) ([], {})).1.reverse

mutual
/-- Every variable a statement names (read, assigned, or bound by a `cases` arm), with repeats, in order. -/
def stVars : St → List String
  | .set y e => y :: tokVars (exOcc [] e)
  | .ite c t e => tokVars (exOcc [] c) ++ stsVars t ++ stsVars e
  | .sw _ e arms d => tokVars (exOcc [] e) ++ swVars arms ++ stsVars d
  | .cases _ e arms d => tokVars (exOcc [] e) ++ caseVars arms ++ stsVars d
  | .loop _ b => stsVars b
  | other => tokVars (headOcc [] other)
def stsVars : List St → List String
  | [] => []
  | x :: xs => stVars x ++ stsVars xs
def swVars : List (Nat × List St) → List String
  | [] => []
  | arm :: rest => stsVars arm.2 ++ swVars rest
def caseVars : List (String × List String × List St) → List String
  | [] => []
  | arm :: rest => arm.2.1.filter (· != "") ++ stsVars arm.2.2 ++ caseVars rest
end

mutual
/-- Every variable a statement assigns (`set`, or a `cases` arm's binder), with repeats. -/
def stSets : St → List String
  | .set y _ => [y]
  | .ite _ t e => stsSets t ++ stsSets e
  | .sw _ _ arms d => swSets arms ++ stsSets d
  | .cases _ _ arms d => caseSets arms ++ stsSets d
  | .loop _ b => stsSets b
  | _ => []
def stsSets : List St → List String
  | [] => []
  | x :: xs => stSets x ++ stsSets xs
def swSets : List (Nat × List St) → List String
  | [] => []
  | arm :: rest => stsSets arm.2 ++ swSets rest
def caseSets : List (String × List String × List St) → List String
  | [] => []
  | arm :: rest => arm.2.1.filter (· != "") ++ stsSets arm.2.2 ++ caseSets rest
end

mutual
/-- Whether control can leave a statement other than by completing it or ending the program: a jump, a return, or a
`brk` / `cont` of a loop not inside it (`inner` are the loops it is inside of, within the block asked about). -/
def stEscapes (inner : List String) : St → Bool
  | .goto _ => true
  | .branch _ _ _ => true
  | .switch _ _ _ _ => true
  | .ret _ => true
  | .retVoid => true
  | .brk l => !inner.contains l
  | .cont l => !inner.contains l
  | .ite _ t e => stsEscapes inner t || stsEscapes inner e
  | .sw _ _ arms d => swEscapes inner arms || stsEscapes inner d
  | .cases _ _ arms d => caseEscapes inner arms || stsEscapes inner d
  | .loop l b => stsEscapes (l :: inner) b
  | _ => false
def stsEscapes (inner : List String) : List St → Bool
  | [] => false
  | x :: xs => stEscapes inner x || stsEscapes inner xs
def swEscapes (inner : List String) : List (Nat × List St) → Bool
  | [] => false
  | arm :: rest => stsEscapes inner arm.2 || swEscapes inner rest
def caseEscapes (inner : List String) : List (String × List String × List St) → Bool
  | [] => false
  | arm :: rest => stsEscapes inner arm.2.2 || caseEscapes inner rest
end

mutual
/-- Whether a statement never completes: every path through it ends the program (`fail`, `unreachable`).  `false` when
unsure (a loop). -/
def stDiverges : St → Bool
  | .fail _ => true
  | .unreachable => true
  | .ite _ t e => stsDiverges t && stsDiverges e
  | .sw _ _ arms d => swDiverges arms && stsDiverges d
  | .cases _ _ arms d => caseDiverges arms && stsDiverges d
  | _ => false
def stsDiverges : List St → Bool
  | [] => false
  | x :: xs => stDiverges x || stsDiverges xs
def swDiverges : List (Nat × List St) → Bool
  | [] => true
  | arm :: rest => stsDiverges arm.2 && swDiverges rest
def caseDiverges : List (String × List String × List St) → Bool
  | [] => true
  | arm :: rest => stsDiverges arm.2.2 && caseDiverges rest
end

/-- The live set after each statement of `xs`, given the one after the last. -/
def afters (k : LCtx) (after : VS) : List St → List VS
  | [] => []
  | _ :: xs =>
    let rest := afters k after xs
    match xs, rest with
    | x' :: _, lv :: _ => liveSt k lv x' :: rest
    | _, _ => after :: rest

end Codegen.Live
