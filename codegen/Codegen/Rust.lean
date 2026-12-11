import Codegen.Code
import Codegen.Target
/-!
# `Codegen.Rust`: the Rust target printer (WG-6501, under WG-6291)

Prints a `Codegen.Module` as one safe-Rust source file (edition 2021, `#![forbid(unsafe_code)]`) and describes
the target as data (`spec`) for the contract of `Codegen.Target`.  `docs/design/rust-target.md` is the design
note: the construct table with the reason for every refusal, the integer and float semantics per operator, the
shapes of records, sums and arrays, and what the first Eidovra slice needs beyond this printer.

**What is printed.**  Value programs: fixed-width integers (8 to 128 bits), binary32 and binary64, records
(`agg`, a `struct`), sums (`sum`, an `enum` behind an `Arc`), arrays (`array`, an `Arc<Vec<T>>` that is copied
when it is updated while shared), function values (`fn` pointers), and every control-flow form of the model: a
function of several labelled blocks becomes `'__nm_d: loop { match __nm_bb { .. } }` (the dispatch loop, a
shim), a function of one block without a jump is printed straight, and `ite`, `sw`, `loop`, `brk`, `cont` and
`cases` are Rust's own `if`, `match` and labelled `loop`.

**What is refused (by name, in `spec`).**  Everything that needs byte-addressed memory (`ty.ptr`, `ex.load`,
`ex.offset`, `ex.addr`, `st.store`, `st.copyBytes`, `st.zeroBytes`, `decl.data`) because a pointer in safe Rust
is not an integer; foreign code (`decl.externFunc`, `decl.externData`); widths Rust has no type for; every
`host.*` and `prim.*` operation (no adapter and no Noema IR lowering to Rust exist yet).

**Meaning.**  Integer `add`, `sub`, `mul`, `shl` and `shr` are the `wrapping_*` methods (the model wraps), so the
printed program means the same under `-C overflow-checks=on` and `off`; `div` and `rem` are Rust's operators,
which trap (panic) on a zero divisor and on `MIN / -1`, where the model leaves them undefined; `conv` and `sat`
are `as`, which truncates, extends, rounds to nearest even and saturates (NaN to 0) exactly as the model says;
floats are IEEE and Rust never contracts a multiply and an add.  A trap, an `unreachable`, an out-of-range array
index and a failed division are one panic (exit code 101).

Names are printed as given; a Rust keyword is printed as a raw identifier (`r#fn`); `self`, `Self`, `super`,
`crate`, the entry name `main`, the names of the printer's prelude and any name beginning `__nm_` are refused.
-/
namespace Codegen.Rust

open Codegen Codegen.Text Codegen.Target

def s (x : String) : Text := .str x

def j (xs : List Text) : Text := Text.join xs

def sp (n : Nat) : Text := s (Nat.repr n)

/-! ## 1. Identifiers -/

/-- Keywords (strict, reserved and the 2018 reserved set) that a raw identifier can spell; `self`, `Self`,
`super` and `crate` cannot, and are refused instead (`reservedWords`). -/
def rawKeywords : List String :=
  ["as", "break", "const", "continue", "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let",
   "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "static", "struct", "trait", "true", "type",
   "unsafe", "use", "where", "while", "async", "await", "dyn", "abstract", "become", "box", "do", "final", "macro",
   "override", "priv", "typeof", "unsized", "virtual", "yield", "try"]

def ident (n : String) : String := if rawKeywords.contains n then String.append "r#" n else n

def id_ (n : String) : Text := s (ident n)

/-! ## 2. Declarations the printer reads -/

/-- The record and sum declarations of a module: what a printer needs to name a record's fields and to build the
zero value of a type. -/
structure Env where
  aggs : List (String × List (String × Ty))
  sums : List (String × List (String × List Ty))

def declAggs : List Decl → List (String × List (String × Ty))
  | [] => []
  | .aggregate n fs :: ds => (n, fs) :: declAggs ds
  | .func _ :: ds => declAggs ds
  | .externFunc _ _ _ _ :: ds => declAggs ds
  | .externData _ _ :: ds => declAggs ds
  | .data _ _ _ _ _ :: ds => declAggs ds
  | .note _ :: ds => declAggs ds
  | .sum _ _ :: ds => declAggs ds

def declSums : List Decl → List (String × List (String × List Ty))
  | [] => []
  | .sum n cs :: ds => (n, cs) :: declSums ds
  | .func _ :: ds => declSums ds
  | .externFunc _ _ _ _ :: ds => declSums ds
  | .externData _ _ :: ds => declSums ds
  | .data _ _ _ _ _ :: ds => declSums ds
  | .note _ :: ds => declSums ds
  | .aggregate _ _ :: ds => declSums ds

def envOf : Module → Env
  | .mk ds => { aggs := declAggs ds, sums := declSums ds }

/-- The number of fields of constructor `c` of sum `n` (0 when unknown). -/
def ctorArity (env : Env) (n c : String) : Nat :=
  match env.sums.lookup n with
  | none => 0
  | some cs => match cs.lookup c with
    | none => 0
    | some ts => ts.length

/-! ## 3. Types -/

def isCopyTy : Ty → Bool
  | .sint _ => true
  | .uint _ => true
  | .float _ => true
  | .ptr => true
  | .void => true
  | .agg _ => false
  | .fn _ _ => true
  | .sum _ => false
  | .array _ => false

mutual
def tyS : Ty → String
  | .sint b => String.append "i" (Nat.repr b)
  | .uint b => String.append "u" (Nat.repr b)
  | .float b => String.append "f" (Nat.repr b)
  | .ptr => "ECG_REFUSED_PTR"
  | .void => "()"
  | .agg n => ident n
  | .fn ps r => String.append "fn(" (String.append (tysS ps) (String.append ") -> " (tyS r)))
  | .sum n => ident n
  | .array t => String.append "Arc<Vec<" (String.append (tyS t) ">>")
def tysS : List Ty → String
  | [] => ""
  | t :: ts =>
    match ts with
    | [] => tyS t
    | _ :: _ => String.append (tyS t) (String.append ", " (tysS ts))
end

/-- The enum behind a sum: `__nm_<name>`. -/
def enumName (n : String) : String := String.append "__nm_" (ident n)

/-- `u<bits>` of an integer type: the unsigned type of the same width (a switch compares bit patterns). -/
def bitsTy (ty : Ty) : String := String.append "u" (Nat.repr (Ty.bits ty))

/-! ## 4. Zero values

Every local is declared at the top of its function (the model assigns before it reads); Rust needs a value to
declare it with.  `zeroOpt` builds one, down to `fuel` levels: numbers 0, a record of zeros, an empty array, a
function value that traps, and for a sum the first constructor whose fields all have a zero.  `none` is a type
with no zero (a sum with no constructor that does not contain itself). -/

def commaSep : List Text → Text
  | [] => Text.nil
  | t :: ts =>
    match ts with
    | [] => t
    | _ :: _ => .cat t (.cat (s ", ") (commaSep ts))

/-- `_p0: A, _p1: B`: parameters of the function that stands for a function value with no value. -/
def fnParams : Nat → List Ty → String
  | _, [] => ""
  | k, t :: ts =>
    String.append (String.append "_p" (String.append (Nat.repr k) (String.append ": " (tyS t))))
      (match ts with
       | [] => ""
       | _ :: _ => String.append ", " (fnParams (k + 1) ts))

def zeroOpt (env : Env) : Nat → Ty → Option Text
  | 0, _ => none
  | _ + 1, .sint b => some (j [s "0i", sp b])
  | _ + 1, .uint b => some (j [s "0u", sp b])
  | _ + 1, .float b => some (j [s "0.0f", sp b])
  | _ + 1, .void => some (s "()")
  | _ + 1, .ptr => none
  | f + 1, .agg n =>
      match env.aggs.lookup n with
      | none => none
      | some fs =>
        match fs.mapM (fun (p : String × Ty) => (zeroOpt env f p.2).map (fun z => j [id_ p.1, s ": ", z])) with
        | none => none
        | some ts => some (j [id_ n, s " { ", commaSep ts, s " }"])
  | _ + 1, .fn ps r =>
      some (j [s "{ fn __nm_z(", s (fnParams 0 ps), s ") -> ", s (tyS r), s " { __nm_trap() } __nm_z as ",
               s (tyS (.fn ps r)), s " }"])
  | f + 1, .sum n =>
      match env.sums.lookup n with
      | none => none
      | some cs =>
        match cs.findSome? (fun (p : String × List Ty) => (p.2.mapM (zeroOpt env f)).map (fun zs => (p.1, zs))) with
        | none => none
        | some (c, zs) =>
          some (j [id_ n, s " { v: Arc::new(", s (enumName n), s "::", id_ c,
                   (match zs with | [] => Text.nil | _ :: _ => j [s "(", commaSep zs, s ")"]), s ") }"])
  | _ + 1, .array _ => some (s "Arc::new(Vec::new())")

def zeroFuel : Nat := 8

/-- The zero value of a type; a type with none is a trap (it type checks as any type, and is reached only by a
function that declares a local of that type). -/
def zeroOf (env : Env) (t : Ty) : Text :=
  match zeroOpt env zeroFuel t with
  | some z => z
  | none => s "__nm_trap()"

/-! ## 5. Expressions -/

/-- What the printer reads about the function it is printing. -/
structure Fc where
  env : Env
  vars : List (String × Ty)
  labels : List String

def copyVar (c : Fc) (x : String) : Bool :=
  match c.vars.lookup x with
  | some t => isCopyTy t
  | none => false

def paren (t : Text) : Text := .cat (s "(") (.cat t (s ")"))

def isFloat : Ty → Bool
  | .sint _ => false
  | .uint _ => false
  | .float _ => true
  | .ptr => false
  | .void => false
  | .agg _ => false
  | .fn _ _ => false
  | .sum _ => false
  | .array _ => false

def binSym : BinOp → String
  | .add => " + " | .sub => " - " | .mul => " * " | .div => " / " | .rem => " % "
  | .band => " & " | .bor => " | " | .bxor => " ^ " | .shl => " << " | .shr => " >> "

/-- The wrapping method of an integer operator, empty for those printed as Rust operators. -/
def wrapName : BinOp → String
  | .add => "wrapping_add" | .sub => "wrapping_sub" | .mul => "wrapping_mul"
  | .shl => "wrapping_shl" | .shr => "wrapping_shr"
  | .div => "" | .rem => "" | .band => "" | .bor => "" | .bxor => ""

def isShift : BinOp → Bool
  | .shl => true
  | .shr => true
  | .add => false | .sub => false | .mul => false | .div => false | .rem => false
  | .band => false | .bor => false | .bxor => false

def cmpSym : CmpOp → String
  | .eq => " == " | .ne => " != " | .lt => " < " | .le => " <= " | .gt => " > " | .ge => " >= "
  | .ord => " == " | .uno => " != "

def isOrd : CmpOp → Bool
  | .ord => true
  | .uno => true
  | .eq => false | .ne => false | .lt => false | .le => false | .gt => false | .ge => false

def bitsOfExpr (fr : Ty) (a : Text) : Text :=
  if isFloat fr then j [paren a, s ".to_bits()"] else j [paren a, s " as ", s (bitsTy fr)]

def intLit (ty : Ty) (v : Nat) : Text :=
  match ty with
  | .sint b => j [s "(", sp v, s "u", sp b, s " as i", sp b, s ")"]
  | .uint b => j [sp v, s "u", sp b]
  | .float b => j [sp v, s "f", sp b]
  | .ptr => s "ECG_REFUSED_PTR"
  | .void => s "()"
  | .agg _ => s "ECG_REFUSED_INT"
  | .fn _ _ => s "ECG_REFUSED_INT"
  | .sum _ => s "ECG_REFUSED_INT"
  | .array _ => s "ECG_REFUSED_INT"

def bitcastText (to fr : Ty) (a : Text) : Text :=
  let bits := bitsOfExpr fr a
  if isFloat to then j [s (tyS to), s "::from_bits(", bits, s ")"]
  else j [paren bits, s " as ", s (tyS to)]

def binText (op : BinOp) (ty : Ty) (a b : Text) : Text :=
  if isFloat ty then paren (j [paren a, s (binSym op), paren b])
  else if wrapName op != "" then
    (if isShift op then j [paren a, s ".", s (wrapName op), s "(", paren b, s " as u32)"]
     else j [paren a, s ".", s (wrapName op), s "(", b, s ")"])
  else paren (j [paren a, s (binSym op), paren b])

def cmpText (op : CmpOp) (a b : Text) : Text :=
  if isOrd op then
    j [s "{ let __a = ", a, s "; let __b = ", b, s "; ((((__a == __a) & (__b == __b)) as u8)",
       s (match op with | .uno => " ^ 1" | _ => ""), s ") }"]
  else j [s "((", paren a, s (cmpSym op), paren b, s ") as u8)"]

def aggInit : List (String × Ty) → List Text → Text
  | [], _ => Text.nil
  | _, [] => Text.nil
  | (x, _) :: fl, t :: ts =>
    match ts with
    | [] => j [id_ x, s ": ", t]
    | _ :: _ => j [id_ x, s ": ", t, s ", ", aggInit fl ts]

mutual
def ex (c : Fc) : Ex → Text
  | .var x => if copyVar c x then id_ x else j [id_ x, s ".clone()"]
  | .int ty v => intLit ty v
  | .floatBits b v => j [s "f", sp b, s "::from_bits(", sp v, s "u", sp b, s ")"]
  | .bin op ty a b => binText op ty (ex c a) (ex c b)
  | .cmp op _ a b => cmpText op (ex c a) (ex c b)
  | .bnot _ a => j [s "(!", paren (ex c a), s ")"]
  | .conv to _ a => j [s "(", paren (ex c a), s " as ", s (tyS to), s ")"]
  | .bitcast to fr a => bitcastText to fr (ex c a)
  | .sat to _ a => j [s "(", paren (ex c a), s " as ", s (tyS to), s ")"]
  | .sqrt _ a => j [paren (ex c a), s ".sqrt()"]
  | .load _ _ => s "ECG_REFUSED_LOAD"
  | .offset _ _ => s "ECG_REFUSED_OFFSET"
  | .addr _ => s "ECG_REFUSED_ADDR"
  | .call f args => j [id_ f, s "(", exList c args, s ")"]
  | .select cnd a b => j [s "(if ", paren (ex c cnd), s " != 0 { ", ex c a, s " } else { ", ex c b, s " })"]
  | .funcRef f => id_ f
  | .callInd _ f args => j [paren (ex c f), s "(", exList c args, s ")"]
  | .mkAgg n fs =>
      (match fs with
       | [] => zeroOf c.env (.agg n)
       | _ :: _ =>
         j [id_ n, s " { ", aggInit (match c.env.aggs.lookup n with | some fl => fl | none => []) (exTexts c fs), s " }"])
  | .field e f => j [(match e with | .var x => id_ x | _ => paren (ex c e)), s ".", id_ f, s ".clone()"]
  | .mkSum n k fs =>
      if k == "" then zeroOf c.env (.sum n)
      else
        j [id_ n, s " { v: Arc::new(", s (enumName n), s "::", id_ k,
           (match fs with | [] => Text.nil | _ :: _ => j [s "(", exList c fs, s ")"]), s ") }"]
  | .mkArr t es =>
      (match es with
       | [] => j [s "Arc::new(Vec::<", s (tyS t), s ">::new())"]
       | _ :: _ => j [s "Arc::new(vec![", exList c es, s "])"])
  | .arrLen a => j [s "(", (match a with | .var x => id_ x | _ => paren (ex c a)), s ".len() as u64)"]
  | .arrGet _ a i =>
      j [(match a with | .var x => id_ x | _ => paren (ex c a)), s "[__nm_ix(", ex c i, s ")].clone()"]
  | .arrSet _ a i v =>
      j [s "{ let mut __t = ", ex c a, s "; let __i = __nm_ix(", ex c i, s "); let __v = ", ex c v,
         s "; Arc::make_mut(&mut __t)[__i] = __v; __t }"]
  | .arrPush _ a v =>
      j [s "{ let mut __t = ", ex c a, s "; let __v = ", ex c v, s "; Arc::make_mut(&mut __t).push(__v); __t }"]
def exList (c : Fc) : List Ex → Text
  | [] => Text.nil
  | e :: es =>
    match es with
    | [] => ex c e
    | _ :: _ => .cat (ex c e) (.cat (s ", ") (exList c es))
def exTexts (c : Fc) : List Ex → List Text
  | [] => []
  | e :: es => ex c e :: exTexts c es
end

/-! ## 6. Statements and functions -/

def labelIdx (ls : List String) (l : String) : Nat :=
  match ls with
  | [] => 0
  | x :: xs => if x == l then 0 else Nat.succ (labelIdx xs l)

def jumpTo (c : Fc) (l : String) : Text := j [s "__nm_bb = ", sp (labelIdx c.labels l), s "; "]

def loopLabel (l : String) : Text := j [s "'l_", s l]

def arrowGo : Text := s "continue '__nm_d;\n"

def condText (c : Fc) (e : Ex) : Text := j [paren (ex c e), s " != 0"]

def isVarNamed (x : String) : Ex → Bool
  | .var y => x == y
  | .int _ _ => false | .floatBits _ _ => false | .bin _ _ _ _ => false | .cmp _ _ _ _ => false
  | .bnot _ _ => false | .conv _ _ _ => false | .bitcast _ _ _ => false | .sat _ _ _ => false
  | .sqrt _ _ => false | .load _ _ => false | .offset _ _ => false | .addr _ => false | .call _ _ => false
  | .select _ _ _ => false | .funcRef _ => false | .callInd _ _ _ => false | .mkAgg _ _ => false
  | .field _ _ => false | .mkSum _ _ _ => false | .mkArr _ _ => false | .arrLen _ => false
  | .arrGet _ _ _ => false | .arrSet _ _ _ _ => false | .arrPush _ _ _ => false

/-- `x = arrSet x i v` and `x = arrPush x v` update the array in place (the array is copied only if it is shared). -/
def setText (c : Fc) (x : String) (e : Ex) : Text :=
  let plain := j [id_ x, s " = ", ex c e, s ";\n"]
  match e with
  | .arrSet _ (.var y) i v =>
      if y == x then
        j [s "{ let __i = __nm_ix(", ex c i, s "); let __v = ", ex c v, s "; Arc::make_mut(&mut ", id_ x,
           s ")[__i] = __v; }\n"]
      else plain
  | .arrPush _ (.var y) v =>
      if y == x then j [s "{ let __v = ", ex c v, s "; Arc::make_mut(&mut ", id_ x, s ").push(__v); }\n"]
      else plain
  | _ => plain

def binderAssign (c : Fc) (k : Nat) : List String → Text
  | [] => Text.nil
  | x :: xs =>
    .cat (if x == "" then Text.nil else j [id_ x, s " = __f", sp k, s ".clone();\n"]) (binderAssign c (k + 1) xs)

/-- `__f0, __f1, ..` for the fields from `i` on, `k` of them. -/
def patFrom : Nat → Nat → Text
  | _, 0 => Text.nil
  | i, k + 1 =>
    match k with
    | 0 => j [s "__f", sp i]
    | _ + 1 => j [s "__f", sp i, s ", ", patFrom (i + 1) k]

/-- The pattern of a constructor of the given arity: `C`, `C(__f0, __f1)`. -/
def ctorPat (n k : String) (arity : Nat) : Text :=
  match arity with
  | 0 => j [s (enumName n), s "::", id_ k]
  | m + 1 => j [s (enumName n), s "::", id_ k, s "(", patFrom 0 (m + 1), s ")"]

def jumpArms (c : Fc) (ty : Ty) : List Arm → Text
  | [] => Text.nil
  | .mk v l :: rest => .cat (j [sp v, s (bitsTy ty), s " => { ", jumpTo c l, s "}\n"]) (jumpArms c ty rest)

mutual
def st (c : Fc) : St → Text
  | .set x e => setText c x e
  | .store _ _ _ => s "ECG_REFUSED_STORE;\n"
  | .eval e => j [s "let _ = ", ex c e, s ";\n"]
  | .copyBytes _ _ _ => s "ECG_REFUSED_COPYBYTES;\n"
  | .zeroBytes _ _ => s "ECG_REFUSED_ZEROBYTES;\n"
  | .trap cnd e => j [s "if ", condText c cnd, s " { let _ = ", ex c e, s "; __nm_trap(); }\n"]
  | .goto l => j [s "{ ", jumpTo c l, s "continue '__nm_d; }\n"]
  | .branch cnd t f =>
      j [s "if ", condText c cnd, s " { ", jumpTo c t, s "} else { ", jumpTo c f, s "}\ncontinue '__nm_d;\n"]
  | .switch ty e arms d =>
      j [s "match (", paren (ex c e), s " as ", s (bitsTy ty), s ") {\n", jumpArms c ty arms, s "_ => { ", jumpTo c d,
         s "}\n}\ncontinue '__nm_d;\n"]
  | .ret e => j [s "return ", ex c e, s ";\n"]
  | .retVoid => s "return;\n"
  | .unreachable => s "__nm_trap();\n"
  | .ite cnd t e => j [s "if ", condText c cnd, s " {\n", sts c t, s "} else {\n", sts c e, s "}\n"]
  | .sw ty e arms d =>
      j [s "match (", paren (ex c e), s " as ", s (bitsTy ty), s ") {\n", swArms c ty arms, s "_ => {\n", sts c d,
         s "}\n}\n"]
  | .loop l body => j [loopLabel l, s ": loop {\n", sts c body, s "}\n"]
  | .brk l => j [s "break ", loopLabel l, s ";\n"]
  | .cont l => j [s "continue ", loopLabel l, s ";\n"]
  | .cases n e arms d =>
      j [s "{ let __nm_s = ", ex c e, s ";\nmatch &*__nm_s.v {\n", caseArms c n arms, s "_ => {\n", sts c d, s "}\n}\n}\n"]
def sts (c : Fc) : List St → Text
  | [] => Text.nil
  | x :: xs => .cat (st c x) (sts c xs)
def swArms (c : Fc) (ty : Ty) : List (Nat × List St) → Text
  | [] => Text.nil
  | arm :: rest => .cat (j [sp arm.1, s (bitsTy ty), s " => {\n", sts c arm.2, s "}\n"]) (swArms c ty rest)
def caseArms (c : Fc) (n : String) : List (String × List String × List St) → Text
  | [] => Text.nil
  | arm :: rest =>
    .cat (j [ctorPat n arm.1 (ctorArity c.env n arm.1), s " => {\n", binderAssign c 0 arm.2.1, sts c arm.2.2, s "}\n"])
      (caseArms c n rest)
end

mutual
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
  | .unreachable => false | .brk _ => false | .cont _ => false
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

def blockLabels : List Block → List String
  | [] => []
  | .mk l _ :: bs => l :: blockLabels bs

def blockJumps : List Block → Bool
  | [] => false
  | .mk _ body :: bs => jumpsSts body || blockJumps bs

def dispatchArms (c : Fc) : Nat → List Block → Text
  | _, [] => Text.nil
  | k, .mk _ body :: bs => .cat (j [sp k, s " => {\n", sts c body, s "}\n"]) (dispatchArms c (k + 1) bs)

def paramText : Var → Text
  | .mk x ty => j [s "mut ", id_ x, s ": ", s (tyS ty)]

def paramsText : List Var → Text
  | [] => Text.nil
  | p :: ps =>
    match ps with
    | [] => paramText p
    | _ :: _ => .cat (paramText p) (.cat (s ", ") (paramsText ps))

def localText (env : Env) : Var → Text
  | .mk x ty => j [s "let mut ", id_ x, s ": ", s (tyS ty), s " = ", zeroOf env ty, s ";\n"]

def localsText (env : Env) : List Var → Text
  | [] => Text.nil
  | v :: vs => .cat (localText env v) (localsText env vs)

def varEntries : List Var → List (String × Ty)
  | [] => []
  | .mk x t :: vs => (x, t) :: varEntries vs

def retText (r : Ty) : Text :=
  match r with
  | .void => Text.nil
  | _ => j [s " -> ", s (tyS r)]

def entryIdx (e : String) (bs : List Block) : Nat := labelIdx (blockLabels bs) e

def func (env : Env) : Func → Text
  | .mk name _ ret ps ls _ entry bs =>
    let c : Fc := { env := env, vars := varEntries ps ++ varEntries ls, labels := blockLabels bs }
    let head := j [s "pub fn ", id_ name, s "(", paramsText ps, s ")", retText ret, s " {\n", localsText env ls]
    match bs with
    | [.mk _ body] =>
        if jumpsSts body then
          j [head, s "let mut __nm_bb: u32 = 0;\n'__nm_d: loop {\nmatch __nm_bb {\n", dispatchArms c 0 bs,
             s "_ => { __nm_trap(); }\n}\n}\n}\n\n"]
        else j [head, sts c body, s "}\n\n"]
    | _ =>
        j [head, s "let mut __nm_bb: u32 = ", sp (entryIdx entry bs), s ";\n'__nm_d: loop {\nmatch __nm_bb {\n",
           dispatchArms c 0 bs, s "_ => { __nm_trap(); }\n}\n}\n}\n\n"]

def aggFieldsText : List (String × Ty) → Text
  | [] => Text.nil
  | (x, t) :: rest => .cat (j [s "pub ", id_ x, s ": ", s (tyS t), s ",\n"]) (aggFieldsText rest)

def ctorText : List (String × List Ty) → Text
  | [] => Text.nil
  | (k, ts) :: rest =>
    .cat (j [id_ k, (match ts with | [] => Text.nil | _ :: _ => j [s "(", s (tysS ts), s ")"]), s ",\n"]) (ctorText rest)

def decl (env : Env) : Decl → Text
  | .func f => func env f
  | .externFunc n _ _ _ => j [s "// ECG_REFUSED extern fn ", s n, s "\n"]
  | .externData n _ => j [s "// ECG_REFUSED extern data ", s n, s "\n"]
  | .data n _ _ _ _ => j [s "// ECG_REFUSED data ", s n, s "\n"]
  | .note n => j [s "/* ", s n, s " */\n"]
  | .aggregate n fs => j [s "#[derive(Clone)]\npub struct ", id_ n, s " {\n", aggFieldsText fs, s "}\n\n"]
  | .sum n cs =>
      j [s "#[derive(Clone)]\npub enum ", s (enumName n), s " {\n", ctorText cs, s "}\n#[derive(Clone)]\npub struct ",
         id_ n, s " { pub v: Arc<", s (enumName n), s "> }\n\n"]

def decls (env : Env) : List Decl → Text
  | [] => Text.nil
  | d :: ds => .cat (decl env d) (decls env ds)

/-- The text every unit starts with (fixed). -/
def prelude : String :=
  "#![forbid(unsafe_code)]\n" ++
  "#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, clippy::all)]\n" ++
  "use std::sync::Arc;\n" ++
  "#[inline(always)]\nfn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }\n" ++
  "#[cold]\n#[inline(never)]\nfn __nm_trap() -> ! { panic!(\"trap\") }\n\n"

/-- A whole Rust source file. -/
def unit : Module → Text
  | .mk ds => .cat (s prelude) (decls (envOf (.mk ds)) ds)

/-! ## 7. The target as data -/

/-- Rust's names a printed identifier must not be: the words a raw identifier cannot spell, the entry name a
driver owns, and the names the prelude relies on (a user item of the same name would shadow them). -/
def reservedWords : List String :=
  ["self", "Self", "super", "crate", "_", "main", "std", "core", "alloc", "Arc", "Vec", "Option", "Some", "None",
   "Result", "Ok", "Err", "Box", "String", "Clone", "Copy", "Default", "Drop", "Fn", "FnMut", "FnOnce", "Send",
   "Sync", "Sized", "bool", "char", "str", "usize", "isize", "i8", "i16", "i32", "i64", "i128", "u8", "u16", "u32",
   "u64", "u128", "f32", "f64"]

/-- The prefix of the printer's own items (`__nm_ix`, `__nm_trap`, `__nm_<sum>`, `__nm_bb`, ...): a module that
introduces a name with it is refused. -/
def printerPrefix : String := "__nm_"

/-- The code model's scan, plus the id `name.printer-prefix` for every place that introduces a name beginning
with the printer's prefix, and `model.bitcast.width`-style checks are the shared scan's. -/
def usesOf (m : Module) : List Use :=
  (moduleUses m).map fun u =>
    if u.names.any (fun n => String.isPrefixOf printerPrefix n) then { u with ids := Target.add u.ids "name.printer-prefix" }
    else u

/-- Integer widths Rust has types for. -/
def intWidths : List Nat := [8, 16, 32, 64, 128]

def memoryWhy : String :=
  "safe Rust has no byte-addressed memory: a pointer is not an integer, and the target prints value types only (record, sum, array)"

def supports : List (String × Support) :=
  [ ("ty.sint.8", .native), ("ty.sint.16", .native), ("ty.sint.32", .native), ("ty.sint.64", .native),
    ("ty.sint.128", .native),
    ("ty.sint.*", .refused "Rust has integer types of 8, 16, 32, 64 and 128 bits only"),
    ("ty.uint.8", .native), ("ty.uint.16", .native), ("ty.uint.32", .native), ("ty.uint.64", .native),
    ("ty.uint.128", .native),
    ("ty.uint.*", .refused "Rust has integer types of 8, 16, 32, 64 and 128 bits only"),
    ("ty.float.32", .native), ("ty.float.64", .native),
    ("ty.float.*", .refused "Rust has stable binary32 and binary64 only (f16 and f128 are unstable)"),
    ("ty.ptr", .refused memoryWhy),
    ("ty.void", .native), ("ty.agg", .native), ("ty.fn", .native), ("ty.sum", .native), ("ty.array", .native),
    ("ex.var", .native), ("ex.int", .native), ("ex.floatBits", .shim "f32/f64::from_bits"),
    ("ex.bin.add", .shim "wrapping_add"), ("ex.bin.sub", .shim "wrapping_sub"), ("ex.bin.mul", .shim "wrapping_mul"),
    ("ex.bin.shl", .shim "wrapping_shl"), ("ex.bin.shr", .shim "wrapping_shr"),
    ("ex.bin.div", .native), ("ex.bin.rem", .native), ("ex.bin.band", .native), ("ex.bin.bor", .native),
    ("ex.bin.bxor", .native),
    ("ex.cmp.ord", .shim "self-equality of both operands"), ("ex.cmp.uno", .shim "self-equality of both operands"),
    ("ex.cmp.eq", .native), ("ex.cmp.ne", .native), ("ex.cmp.lt", .native), ("ex.cmp.le", .native),
    ("ex.cmp.gt", .native), ("ex.cmp.ge", .native),
    ("ex.bnot", .native), ("ex.conv", .native), ("ex.bitcast", .shim "to_bits/from_bits"), ("ex.sat", .native),
    ("ex.sqrt", .native),
    ("ex.load", .refused memoryWhy), ("ex.offset", .refused memoryWhy), ("ex.addr", .refused memoryWhy),
    ("ex.call", .native), ("ex.select", .native), ("ex.funcRef", .native), ("ex.callInd", .native),
    ("ex.mkAgg", .native), ("ex.field", .native), ("ex.mkSum", .native), ("ex.mkArr", .native),
    ("ex.arrLen", .native), ("ex.arrGet", .native), ("ex.arrSet", .shim "Arc::make_mut"),
    ("ex.arrPush", .shim "Arc::make_mut"),
    ("st.set", .native), ("st.eval", .native), ("st.store", .refused memoryWhy),
    ("st.copyBytes", .refused memoryWhy), ("st.zeroBytes", .refused memoryWhy), ("st.trap", .shim "__nm_trap"),
    ("st.goto", .shim "dispatch loop"), ("st.branch", .shim "dispatch loop"), ("st.switch", .shim "dispatch loop"),
    ("st.ret", .native), ("st.retVoid", .native), ("st.unreachable", .shim "__nm_trap"), ("st.ite", .native),
    ("st.sw", .native), ("st.loop", .native), ("st.brk", .native), ("st.cont", .native), ("st.cases", .native),
    ("decl.func", .native), ("decl.note", .native), ("decl.aggregate", .native), ("decl.sum", .native),
    ("decl.externFunc", .refused "a call into foreign code is not safe Rust; the module's own functions are printed"),
    ("decl.externData", .refused "foreign data is not safe Rust"),
    ("decl.data", .refused memoryWhy),
    ("name.printer-prefix", .refused "identifiers beginning __nm_ are the printer's own"),
    ("host.*", .refused "the Rust target has no host adapter yet (docs/design/writers-and-translation.md)"),
    ("prim.*", .refused "there is no Noema IR lowering to the code model for Rust yet") ]

/-- The flags the printed meaning depends on: the language edition and unwinding panics (a trap is a panic and
exits with 101; `-C panic=abort` would change the exit code). -/
def requiredFlags : List String := ["--edition=2021", "-Cpanic=unwind"]

/-- Flags that would change what the printed Rust means or make a build depend on the machine. -/
def forbiddenFlags : List String :=
  ["-Cpanic=abort", "-Cllvm-args=-fp-contract=fast", "-Cllvm-args=-enable-unsafe-fp-math", "-Zunstable-options",
   "-Ctarget-cpu=native", "-Cno-prepopulate-passes"]

/-- Flags every build of the target carries besides the required ones: the pinned target, the linker the tree
brings (GNU `ld.exe` of the mingw-w64 binutils the C target pins, on the tool's `PATH`), one codegen unit and no debug information, so the output is a function
of the source. -/
def commonFlags : List String :=
  ["--edition=2021", "-Cpanic=unwind", "--crate-type=bin", "--target=x86_64-pc-windows-gnu", "-Clinker=ld.exe",
   "-Clinker-flavor=ld", "-Clink-self-contained=yes", "-Ccodegen-units=1", "-Cdebuginfo=0"]

def releaseFlags : List String := commonFlags ++ ["-Copt-level=2", "-Coverflow-checks=off"]

def debugFlags : List String := commonFlags ++ ["-Copt-level=0", "-Coverflow-checks=on", "-Cdebug-assertions=on"]

/-- The key of the pinned toolchain tree (SHA-256 of its manifest's canonical text, `docs/SECURITY.md`,
"Toolchain trees"): rustc 1.96.0 (ac68faa20 2026-05-25) of the `x86_64-pc-windows-gnu` host with the standard
library of that target and GNU `ld.exe` (rust-lld does not start inside the AppContainer). -/
def rustcTreeKey : String := "e884d42c6a0cdf8d14b255a9d773fa1d350653a4fedf87087a1fc54b38fef421"

/-- The pinned toolchain: the key of the whole tree, and the files that decide what is compiled and linked. -/
def rustcPin : ToolPin :=
  { object := "tool.rustc", tier := .tree rustcTreeKey,
    files := [("bin/rustc.exe", "07024ed18c6776f7b79757efa7a4c0fb0df2f03ca48b1efc4f4ce67a1576dcfa"),
              ("bin/rustc_driver-1ad2f2551216e8fb.dll", "8282bb5d854238fadb0756805c9780ae275ee56b11a5112d752c1c70f4798e5c"),
              ("bin/std-b0558c7fd7f3aef7.dll", "36e34a41c2f6004ef8956589806a22cff2488ea258b5d9440628396c497719f8"),
              ("lib/rustlib/x86_64-pc-windows-gnu/bin/gcc-ld/ld.exe", "908e752cb05a5f0e91af25bb2a5adb4a191701e36eee74c9e8f65bd77b04a4a3")] }

def spec : TargetSpec :=
  { id := "rust", version := 1,
    supports := supports, reserved := reservedWords,
    tools := [rustcPin],
    steps := [{ name := "build-release", object := "tool.rustc", flags := releaseFlags, consumes := "source",
                produces := "executable" },
              { name := "build-debug", object := "tool.rustc", flags := debugFlags, consumes := "source",
                produces := "executable" }],
    requiredFlags := requiredFlags, forbiddenFlags := forbiddenFlags,
    agreement :=
      { reference := "code-model-evaluator", corpus := "code-model", observables := ["outcome", "console", "exit"],
        projections := [], variants := [("release", []), ("debug", [])],
        memoryBytes := 8589934592, wallMs := 240000 },
    trusted :=
      ["rustc 1.96.0 (ac68faa20 2026-05-25), x86_64-pc-windows-gnu host, with its standard library (pinned tree)",
       "GNU ld (pinned tree)",
       "the Rust standard library linked into every output (std: allocation, panic, process exit)",
       "Windows system libraries std links: kernel32, ntdll, userenv, ws2_32, dbghelp, msvcrt, user32"],
    shapes := [("record", "struct, #[derive(Clone)], one field per aggregate field"),
               ("sum", "enum __nm_<name> (#[derive(Clone)]) behind struct <name> { v: Arc<__nm_<name>> }"),
               ("array", "Arc<Vec<T>>: a read shares, an update copies when shared"),
               ("string", "none: the code model has no string type"),
               ("ident", "the model's name verbatim, a raw identifier for a Rust keyword, one flat module")] }

/-- The Rust target: the table, the scan and the printer. -/
def target : Target Module := { spec := spec, uses := usesOf, print := unit }

/-- The refusals of a module under the Rust target (empty when it prints). -/
def check (m : Module) : List Refusal := target.check m

/-- The Rust of a module, or its named refusals: the contract's entry point for Rust. -/
def emit (m : Module) : Emission := target.emit m

end Codegen.Rust
