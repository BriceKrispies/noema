import Codegen.Code
import Codegen.Target
import Codegen.Partition
import Std.Data.HashSet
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
  /-- the module calls the `std.ui.lazy` cache (`__nm_lazyN`, WG-6874): every record and sum type gets `NmSame` -/
  lazy : Bool := false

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

/-- Whether a module calls the `std.ui.lazy` cache (`__nm_lazy1` ... `__nm_lazy6`, WG-6874). -/
def usesLazy (ds : List Decl) : Bool :=
  ds.any fun d => (Codegen.Partition.declRefs d).any (·.startsWith "__nm_lazy")

def envOf : Module → Env
  | .mk ds => { aggs := declAggs ds, sums := declSums ds, lazy := usesLazy ds }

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
  | .str => false
  | .big => false
  | .clo _ _ => false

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
  | .str => "Arc<String>"
  | .big => "Big"
  | .clo ps r => String.append "Arc<dyn Fn(" (String.append (tysS ps) (String.append ") -> " (String.append (tyS r) ">")))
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
function value that traps, for a sum the first constructor whose fields all have a zero, and for a sum with no
constructors (an uninhabited type) its filler variant `__Z`, which no program builds and every match traps on.  `none`
is a type with no zero within the fuel (a sum each of whose constructors contains itself). -/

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
      | some [] => some (j [id_ n, s " { v: Arc::new(", s (enumName n), s "::__Z) }"])  -- an uninhabited type: its filler (WG-6720)
      | some cs =>
        match cs.findSome? (fun (p : String × List Ty) => (p.2.mapM (zeroOpt env f)).map (fun zs => (p.1, zs))) with
        | none => none
        | some (c, zs) =>
          some (j [id_ n, s " { v: Arc::new(", s (enumName n), s "::", id_ c,
                   (match zs with | [] => Text.nil | _ :: _ => j [s "(", commaSep zs, s ")"]), s ") }"])
  | _ + 1, .array _ => some (s "Arc::new(Vec::new())")
  | _ + 1, .str => some (s "Arc::new(String::new())")
  | _ + 1, .big => some (s "Big::default()")
  | _ + 1, .clo ps r =>
      some (j [s "(Arc::new(|", s (fnParams 0 ps), s "| -> ", s (tyS r), s " { __nm_trap() }) as ", s (tyS (.clo ps r)), s ")"])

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
  /-- the definition that holds the function printed: the part of its link name before `#` (the Kernel lowering
  names a store definition's functions `DEF#NAME`, WG-6874) -/
  def_ : String := ""
  /-- the function is a store definition's (its link name has `#`): every loop it runs charges the fuel of the root
  call (`__nm_tick`, WG-6874, `docs/design/app-runtime.md` 7.2) -/
  guarded : Bool := false
  /-- the variables the statement being printed may move rather than clone: each occurs once in it and its value is
  not read afterwards (`moveSet`, WG-6867) -/
  mv : Std.HashSet String := {}
  /-- whether the function's statements are structured, so the liveness of `liveSts` holds (`func`) -/
  moves : Bool := false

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
  | .str => false
  | .big => false
  | .clo _ _ => false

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
  | .str => s "ECG_REFUSED_INT"
  | .big => s "ECG_REFUSED_INT"
  | .clo _ _ => s "ECG_REFUSED_INT"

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

/-! ### Text, closures and record update (WG-6697) -/

def hexOf (n : Nat) : String := String.ofList (Nat.toDigits 16 n)

/-- One character of a Rust string literal: printable ASCII as it is, everything else as `\u{..}`. -/
def rustChar (c : Char) : String :=
  let n := c.toNat
  if n = 34 then "\\\"" else if n = 92 then "\\\\"
  else if 32 ≤ n && n < 127 then c.toString
  else String.append "\\u{" (String.append (hexOf n) "}")

def rustStr (x : String) : String := String.join (x.toList.map rustChar)

def argAt (ts : List Text) (i : Nat) : Text := ts.getD i Text.nil

/-- A text operand that is only read: `&*{t}`.  The block moves a variable printed bare (its last use, `moveSet`) into a
temporary that is dropped at the end of the statement, so the variable stops holding a reference to the text there. -/
def strRef (t : Text) : Text := j [s "&*{", t, s "}"]

def strOpText (op : StrOp) (ts : List Text) : Text :=
  match op with
  | .cat => j [s "__nm_cat(", argAt ts 0, s ", ", strRef (argAt ts 1), s ")"]
  | .eq => j [s "__nm_seq(", strRef (argAt ts 0), s ", ", strRef (argAt ts 1), s ")"]
  | .lt => j [s "__nm_slt(", strRef (argAt ts 0), s ", ", strRef (argAt ts 1), s ")"]
  | .len => j [s "__nm_slen(", strRef (argAt ts 0), s ")"]
  | .byteLen => j [s "__nm_sblen(", strRef (argAt ts 0), s ")"]
  | .byteAt => j [s "__nm_sbat(", strRef (argAt ts 0), s ", ", argAt ts 1, s ")"]
  | .boundary => j [s "__nm_sbound(", strRef (argAt ts 0), s ", ", argAt ts 1, s ")"]
  | .slice => j [s "__nm_sslice(", strRef (argAt ts 0), s ", ", argAt ts 1, s ", ", argAt ts 2, s ")"]
  | .ofSint => j [s "__nm_sofs(", argAt ts 0, s ")"]
  | .ofUint => j [s "__nm_sofu(", argAt ts 0, s ")"]
  | .quote => j [s "__nm_squote(", strRef (argAt ts 0), s ")"]
  | .validUtf8 => j [s "(std::str::from_utf8(", strRef (argAt ts 0), s ").is_ok() as u8)"]
  | .ofBytes =>
      j [s "(match std::str::from_utf8(", strRef (argAt ts 0),
         s ") { Ok(__nm_s) => { __nm_alloc(__nm_s.len()); Arc::new(String::from(__nm_s)) }, Err(_) => __nm_trap() })"]
  | .hexBytes =>
      j [s "{ let __nm_bytes: Arc<Vec<u8>> = ", argAt ts 0,
         s "; let __nm_n = __nm_bytes.len().saturating_mul(2); __nm_alloc(__nm_n); ",
         s "let mut __nm_out = String::with_capacity(__nm_n); let __nm_hex = b\"0123456789abcdef\"; ",
         s "for &__nm_b in __nm_bytes.iter() { __nm_out.push(__nm_hex[(__nm_b >> 4) as usize] as char); ",
         s "__nm_out.push(__nm_hex[(__nm_b & 15) as usize] as char); } Arc::new(__nm_out) }"]

def bigOpText (op : BigOp) (ts : List Text) : Text :=
  let call (f : String) : Text := j [s f, s "(", commaSep ts, s ")"]
  match op with
  | .lit => j [s "__nm_blit(", strRef (argAt ts 0), s ")"]
  | .add => call "__nm_badd" | .sub => call "__nm_bsub" | .mul => call "__nm_bmul" | .neg => call "__nm_bneg"
  | .ediv => call "__nm_bediv" | .emod => call "__nm_bemod" | .lt => call "__nm_blt" | .le => call "__nm_ble"
  | .eq => call "__nm_beq" | .ofS => call "__nm_bofs" | .ofU => call "__nm_bofu" | .toS => call "__nm_btos"
  | .dec => call "__nm_bdec" | .ofFloat => call "__nm_boff" | .toF32 => call "__nm_btof32" | .toF64 => call "__nm_btof64"

/-- A literal integer: `Big::S` directly when it fits in an `i64` (WG-6874: the range checks of every narrowing
conversion compare with two literals, and parsing them from text on each call was most of the cost of a small
function), the parse of `__nm_blit` otherwise.  The same value either way. -/
def bigLitText (x : String) : Text :=
  match x.toInt? with
  | some v => if -9223372036854775808 ≤ v ∧ v ≤ 9223372036854775807 then j [s "Big::S(", s (toString v), s "i64)"]
              else j [s "__nm_blit(\"", s (rustStr x), s "\")"]
  | none => j [s "__nm_blit(\"", s (rustStr x), s "\")"]

/-- `let __c0 = ..; let __c1 = ..;` for the captured values. -/
def capLets : Nat → List Text → Text
  | _, [] => Text.nil
  | k, t :: ts => .cat (j [s "let __c", sp k, s " = ", t, s "; "]) (capLets (k + 1) ts)

/-- `__c0.clone(), __c1.clone(), ` for the captured values. -/
def capArgs : Nat → Nat → Text
  | _, 0 => Text.nil
  | k, n + 1 => .cat (j [s "__c", sp k, s ".clone(), "]) (capArgs (k + 1) n)

/-- `_a0: A, _a1: B` and `_a0, _a1`: the closure's own parameters. -/
def cloParams : Nat → List Ty → Text
  | _, [] => Text.nil
  | k, t :: ts =>
    .cat (j [s "_a", sp k, s ": ", s (tyS t), (match ts with | [] => Text.nil | _ :: _ => s ", ")]) (cloParams (k + 1) ts)

def cloArgs : Nat → Nat → Text
  | _, 0 => Text.nil
  | k, n + 1 => .cat (j [s "_a", sp k, (match n with | 0 => Text.nil | _ + 1 => s ", ")]) (cloArgs (k + 1) n)

def mkCloText (t : Ty) (f : String) (caps : List Text) : Text :=
  match t with
  | .clo ps r =>
      j [s "{ ", capLets 0 caps, s "(Arc::new(move |", cloParams 0 ps, s "| -> ", s (tyS r), s " { ", id_ f, s "(",
         capArgs 0 caps.length, cloArgs 0 ps.length, s ") }) as ", s (tyS t), s ") }"]
  | _ => s "ECG_REFUSED_MKCLO"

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

/-- A variable or a field chain of one, read in place (borrowed, not cloned); `none` for anything else. -/
def placeText (e : Ex) : Option Text :=
  (fieldPath e).map fun (x, fs) => j [id_ x, j (fs.map fun g => j [s ".", id_ g])]

/-- A place only read (its length, an element): borrowed where it is, or, at its last use (`moveSet`), moved into a
temporary (`{x}`) that the end of the statement drops, so the variable or field stops holding a reference to the
collection there and a later update of the collection finds it unshared. -/
def borrowPlace (c : Fc) (x : String) (fs : List String) : Text :=
  let p := j [id_ x, j (fs.map fun g => j [s ".", id_ g])]
  if c.mv.contains (pathTok x fs) && !(fs.isEmpty && copyVar c x) then j [s "{", p, s "}"] else p

mutual
def ex (c : Fc) : Ex → Text
  | .var x => if copyVar c x || c.mv.contains x then id_ x else j [id_ x, s ".clone()"]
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
  | .field e f =>
      -- a field chain of a variable is read in place, and moved when its token may move (`moveSet`); a field of
      -- any other expression is taken out of that expression's value, which is a temporary
      (match fieldPath (.field e f) with
       | some (x, fs) =>
         let p := j [id_ x, j (fs.map fun g => j [s ".", id_ g])]
         if c.mv.contains (pathTok x fs) then p else j [p, s ".clone()"]
       | none => j [paren (ex c e), s ".", id_ f])
  | .mkSum n k fs =>
      if k == "" then zeroOf c.env (.sum n)
      else
        j [id_ n, s " { v: Arc::new(", s (enumName n), s "::", id_ k,
           (match fs with | [] => Text.nil | _ :: _ => j [s "(", exList c fs, s ")"]), s ") }"]
  | .mkArr t es =>
      (match es with
       | [] => j [s "Arc::new(Vec::<", s (tyS t), s ">::new())"]
       | _ :: _ => j [s "Arc::new(vec![", exList c es, s "])"])
  | .arrLen a => j [s "(", (match fieldPath a with | some (x, fs) => borrowPlace c x fs | none => paren (ex c a)), s ".len() as u64)"]
  | .arrGet _ a i =>
      j [(match fieldPath a with | some (x, fs) => borrowPlace c x fs | none => paren (ex c a)), s "[__nm_ix(", ex c i, s ")].clone()"]
  | .arrSet _ a i v =>
      j [s "{ let mut __t = ", ex c a, s "; let __i = __nm_ix(", ex c i, s "); let __v = ", ex c v,
         s "; __nm_set(\"", s (rustStr c.def_), s "\", &mut __t, __i, __v); __t }"]
  | .arrPush _ a v =>
      j [s "{ let mut __t = ", ex c a, s "; let __v = ", ex c v, s "; __nm_push(\"", s (rustStr c.def_), s "\", &mut __t, __v); __t }"]
  | .arrMake _ n v =>
      j [s "__nm_arr_make(\"", s (rustStr c.def_), s "\", ", ex c n, s ", ", ex c v, s ")"]
  | .arrSlice _ a o n =>
      j [s "__nm_arr_slice(\"", s (rustStr c.def_), s "\", ", ex c a, s ", ", ex c o, s ", ", ex c n, s ")"]
  | .arrConcat _ a b =>
      j [s "__nm_arr_concat(\"", s (rustStr c.def_), s "\", ", ex c a, s ", ", ex c b, s ")"]
  | .strLit x => if x.isEmpty then s "Arc::new(String::new())" else j [s "Arc::new(String::from(\"", s (rustStr x), s "\"))"]
  | .strOp op args => strOpText op (exTexts c args)
  | .bigOp .lit [.strLit x] => bigLitText x
  | .bigOp op args => bigOpText op (exTexts c args)
  | .recUpd n b fs =>
      -- an update of a record variable names every field: a replaced one is its new value, a kept one is moved out
      -- of the variable when its token may move, else cloned (never the whole record, whose replaced fields would
      -- be cloned for nothing and whose moved-out fields could not be)
      (match b, c.env.aggs.lookup n with
       | .var x, some fl =>
         let ups := exNamed c fs
         j [id_ n, s " { ", commaSep (fl.map fun (g, _) =>
              match ups.lookup g with
              | some t => j [id_ g, s ": ", t]
              | none => j [id_ g, s ": ", id_ x, s ".", id_ g, if c.mv.contains (fieldTok x g) then Text.nil else s ".clone()"]),
            s " }"]
       | _, _ => j [id_ n, s " { ", exFields c fs, s "..", ex c b, s " }"])
  | .mkClo t fn caps => mkCloText t fn (exTexts c caps)
  | .callClo _ fv args => j [s "(&*(", ex c fv, s "))(", exList c args, s ")"]
def exList (c : Fc) : List Ex → Text
  | [] => Text.nil
  | e :: es =>
    match es with
    | [] => ex c e
    | _ :: _ => .cat (ex c e) (.cat (s ", ") (exList c es))
def exFields (c : Fc) : List (String × Ex) → Text
  | [] => Text.nil
  | f :: fs => .cat (j [id_ f.1, s ": ", ex c f.2, s ", "]) (exFields c fs)
def exTexts (c : Fc) : List Ex → List Text
  | [] => []
  | e :: es => ex c e :: exTexts c es
def exNamed (c : Fc) : List (String × Ex) → List (String × Text)
  | [] => []
  | (n, e) :: fs => (n, ex c e) :: exNamed c fs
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
  | .arrMake _ _ _ => false | .arrSlice _ _ _ _ => false | .arrConcat _ _ _ => false
  | .strLit _ => false | .strOp _ _ => false | .bigOp _ _ => false | .recUpd _ _ _ => false | .mkClo _ _ _ => false
  | .callClo _ _ _ => false

/-- `x = arrSet x i v` and `x = arrPush x v` update the array in place (the array is copied only if it is shared). -/
def setText (c : Fc) (x : String) (e : Ex) : Text :=
  let plain := j [id_ x, s " = ", ex c e, s ";\n"]
  match e with
  | .arrSet _ (.var y) i v =>
      if y == x then
        j [s "{ let __i = __nm_ix(", ex c i, s "); let __v = ", ex c v, s "; __nm_set(\"", s (rustStr c.def_),
           s "\", &mut ", id_ x, s ", __i, __v); }\n"]
      else plain
  | .arrPush _ (.var y) v =>
      if y == x then j [s "{ let __v = ", ex c v, s "; __nm_push(\"", s (rustStr c.def_), s "\", &mut ", id_ x,
        s ", __v); }\n"]
      else plain
  | _ => plain

/-- The arm's binders from the pattern's fields: moved when the match is by value, else cloned from the reference. -/
def binderAssign (byVal : Bool) (k : Nat) : List String → Text
  | [] => Text.nil
  | x :: xs =>
    .cat (if x == "" then Text.nil else j [id_ x, s " = __f", sp k, if byVal then s ";\n" else s ".clone();\n"]) (binderAssign byVal (k + 1) xs)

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

/-! ### Moves at last use (WG-6867), of variables and of record fields

A variable read by a statement is cloned, since the value stays in the variable.  When nothing reads that value
afterwards, the statement moves it instead: an array, a map or a text then has one owner and an update of it changes it
in place (`Arc::make_mut` / `Arc::get_mut` copy only a shared value), where a clone made every update copy the whole
collection.  Whether anything reads the value afterwards is liveness over the structured statements: `liveSts` gives
what some path from a point reads before assigning it; a loop is its fixpoint.

What liveness tracks are *tokens*: a variable `x`, and a field `x.f` of a record variable (`fieldTok`).  Reading a
field (`x.f`, or `x.f.g...`, whose token is `x.f`) reads only that token; reading the whole variable reads `x`; a
record update `R { f: e, ..x }` reads the fields of `x` it keeps (`x.g` for every field `g` it does not replace).
Assigning `x` kills `x` and every `x.f`.  So destructuring a fold's state record `(acc, n)` reads `x.f_0` and `x.f_1`
separately, and each can move at its last read while the other is still live: the array in the state then has one
owner when the step updates it (WG-7259).

A token may move in a statement when it is read once in what the statement itself evaluates (no other operand of the
same statement reads it or its whole variable) and neither it nor its variable (for a field) nor any field of it (for a
variable) is live after.  Rust's own initialisation check is the same flow-sensitive analysis over whole variables and
fields (a partially moved record may be reassigned, not read whole), so a wrong move cannot compile silently.
Functions printed as a jump dispatch (`blockJumps`) clone as before. -/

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

/-- The tokens statement `x` may move: those occurring once in what it evaluates itself, whose variable is not also
read whole by it (for a field), none of whose fields it also reads (for a variable), and that are not live after that
evaluation (`after` for a plain statement; the start of the branches for a branching one; for `set y e`, the old value
of `y` is dead once `e` is evaluated), nor is their variable (for a field) or any of their fields (for a variable). -/
def moveSet (moves : Bool) (k : LCtx) (after : VS) (x : St) : Std.HashSet String :=
  if !moves then {} else
  let occ := headOcc k.ag x
  if occ.isEmpty then {} else
  let liveAfterHead : VS := match x with
    | .set y _ => killVar after y
    | .ret _ => {}
    | .fail _ => {}
    | .ite _ t e => unionVS (liveSts k after t) (liveSts k after e)
    | .sw _ _ arms d => liveSw k after arms (liveSts k after d)
    | .cases _ _ arms d => liveCases k after arms (liveSts k after d)
    | _ => after
  -- the variables some field of which is live after, or read by the statement
  let liveFieldOf : VS := liveAfterHead.fold (fun acc t => if t.contains '.' then acc.insert (tokVar t) else acc) {}
  let occFieldOf : VS := occ.foldl (fun acc t => if t.contains '.' then acc.insert (tokVar t) else acc) {}
  occ.foldl (fun m v =>
    let ok :=
      if v.contains '.' then
        let x := tokVar v
        occ.count v == 1 && !occ.contains x && !liveAfterHead.contains v && !liveAfterHead.contains x
      else
        occ.count v == 1 && !occFieldOf.contains v && !liveAfterHead.contains v && !liveFieldOf.contains v
    if ok then m.insert v else m) {}

instance : Inhabited Text := ⟨.nil⟩

mutual
def st (c0 : Fc) (k : LCtx) (after : VS) (x : St) : Text :=
  let c : Fc := { c0 with mv := moveSet c0.moves k after x }
  match x with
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
  | .ite cnd t e => j [s "if ", condText c cnd, s " {\n", (stsL c0 k after t).1, s "} else {\n", (stsL c0 k after e).1, s "}\n"]
  | .sw ty e arms d =>
      j [s "match (", paren (ex c e), s " as ", s (bitsTy ty), s ") {\n", swArms c0 k after ty arms, s "_ => {\n", (stsL c0 k after d).1,
         s "}\n}\n"]
  | .loop l body =>
      let head : VS := if c0.moves then liveSt k after (.loop l body) else {}
      let k' : LCtx := { k with brk := (l, after) :: k.brk, cont := (l, head) :: k.cont }
      let tick := if c.guarded then j [s "__nm_tick(\"", s (rustStr c.def_), s "\");\n"] else s ""
      j [loopLabel l, s ": loop {\n", tick, (stsL c0 k' head body).1, s "}\n"]
  | .brk l => j [s "break ", loopLabel l, s ";\n"]
  | .cont l => j [s "continue ", loopLabel l, s ";\n"]
  | .fail e => j [s "__nm_fail(\"", s (rustStr c.def_), s "\", ", strRef (ex c e), s ");\n"]
  | .cases n e arms d =>
      -- a scrutinee the statement owns (moved, or a temporary) is matched by value: its fields are moved out when its
      -- node has one owner (`Arc::unwrap_or_clone`), so an array or text held in a constructor keeps one owner;
      -- any other is matched by reference and the fields its arms bind are cloned
      let owned := match fieldPath e with
        | some (x, fs) => c.mv.contains (pathTok x fs)
        | none => true
      if owned then
        j [s "{ let __nm_s = ", ex c e, s ";\nmatch Arc::unwrap_or_clone(__nm_s.v) {\n", caseArms c0 k after n true arms, s "_ => {\n", (stsL c0 k after d).1, s "}\n}\n}\n"]
      else
        j [s "{ let __nm_s = ", ex c e, s ";\nmatch &*__nm_s.v {\n", caseArms c0 k after n false arms, s "_ => {\n", (stsL c0 k after d).1, s "}\n}\n}\n"]
/-- The statements of a list and the variables live before them: each statement is printed with the variables live after
it (`after` for the last), found from the right. -/
def stsL (c : Fc) (k : LCtx) (after : VS) : List St → Text × VS
  | [] => (Text.nil, after)
  | x :: xs =>
    let (t, lv) := stsL c k after xs
    if c.moves then (.cat (st c k lv x) t, liveSt k lv x)
    else (.cat (st c k {} x) t, {})
def swArms (c : Fc) (k : LCtx) (after : VS) (ty : Ty) : List (Nat × List St) → Text
  | [] => Text.nil
  | arm :: rest => .cat (j [sp arm.1, s (bitsTy ty), s " => {\n", (stsL c k after arm.2).1, s "}\n"]) (swArms c k after ty rest)
def caseArms (c : Fc) (k : LCtx) (after : VS) (n : String) (byVal : Bool) : List (String × List String × List St) → Text
  | [] => Text.nil
  | arm :: rest =>
    .cat (j [ctorPat n arm.1 (ctorArity c.env n arm.1), s " => {\n", binderAssign byVal 0 arm.2.1, (stsL c k after arm.2.2).1, s "}\n"])
      (caseArms c k after n byVal rest)
end

/-- The statements of a list, each printed with the variables live after it. -/
def sts (c : Fc) (k : LCtx) (after : VS) (xs : List St) : Text := (stsL c k after xs).1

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

def blockLabels : List Block → List String
  | [] => []
  | .mk l _ :: bs => l :: blockLabels bs

def blockJumps : List Block → Bool
  | [] => false
  | .mk _ body :: bs => jumpsSts body || blockJumps bs

def dispatchArms (c : Fc) : Nat → List Block → Text
  | _, [] => Text.nil
  | k, .mk _ body :: bs => .cat (j [sp k, s " => {\n", sts c {} {} body, s "}\n"]) (dispatchArms c (k + 1) bs)

def paramText : Var → Text
  | .mk x ty => j [s "mut ", id_ x, s ": ", s (tyS ty)]

def paramsText : List Var → Text
  | [] => Text.nil
  | p :: ps =>
    match ps with
    | [] => paramText p
    | _ :: _ => .cat (paramText p) (.cat (s ", ") (paramsText ps))

/-- What a local is declared with.  A record or sum type with a zero calls the type's one zero function (`zeroImpl`),
so its zero text is printed once per type, not once per local (WG-6774); other types print their zero in place. -/
def localZero (env : Env) (ty : Ty) : Text :=
  match ty with
  | .agg n => match zeroOpt env zeroFuel ty with
    | some _ => j [id_ n, s "::__nm_zero()"]
    | none => zeroOf env ty
  | .sum n => match zeroOpt env zeroFuel ty with
    | some _ => j [id_ n, s "::__nm_zero()"]
    | none => zeroOf env ty
  | _ => zeroOf env ty

def localText (env : Env) : Var → Text
  | .mk x ty => j [s "let mut ", id_ x, s ": ", s (tyS ty), s " = ", localZero env ty, s ";\n"]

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

def funcAs (env : Env) (vis nm : String) : Func → Text
  | .mk _ link ret ps ls _ entry bs =>
    let owner := (link.splitOn "#").headD link
    let c : Fc := { env := env, vars := varEntries ps ++ varEntries ls, labels := blockLabels bs, def_ := owner,
                    guarded := link.contains '#' }
    -- a member of a bounded recursion (link `DEF#NAME#b#COMPONENT#N`): its depth and stack are checked at entry
    let guard := match link.splitOn "#" with
      | [_, _, "b", k, n] => j [s "let __nm_g = __nm_enter(\"", s (rustStr c.def_), s "\", ", s k, s ", ", s n, s ");\n"]
      -- a definition deep in the call graph (link `DEF#NAME#s`): the stack is checked at entry
      | [_, _, "s"] => j [s "__nm_stack(\"", s (rustStr c.def_), s "\");\n"]
      | _ => Text.nil
    let head := j [s vis, id_ nm, s "(", paramsText ps, s ")", retText ret, s " {\n", localsText env ls, guard]
    match bs with
    | [.mk _ body] =>
        if jumpsSts body then
          j [head, s "let mut __nm_bb: u32 = 0;\n'__nm_d: loop {\nmatch __nm_bb {\n", dispatchArms c 0 bs,
             s "_ => { __nm_trap(); }\n}\n}\n}\n\n"]
        else j [head, sts { c with moves := true } { ag := env.aggs } {} body, s "}\n\n"]
    | _ =>
        j [head, s "let mut __nm_bb: u32 = ", sp (entryIdx entry bs), s ";\n'__nm_d: loop {\nmatch __nm_bb {\n",
           dispatchArms c 0 bs, s "_ => { __nm_trap(); }\n}\n}\n}\n\n"]

/-- The key of a constant in the table of `__nm_konst`: the first 64 bits of the SHA-256 of its name. -/
def konstKey (name : String) : Nat :=
  (String.ofList ((Noema.Hash.sha256HexBA name.toUTF8).toList.take 16)).foldl
    (fun acc c => acc * 16 + (if c.isDigit then c.toNat - 48 else c.toNat - 87)) 0

/-- A function with no parameters and a result is a constant (WG-6865, WG-7259): this target has no memory, no extern
call and no clock, so its result is the same every time.  It is evaluated on first use and kept in the thread's table of
constants (`__nm_konst`, keyed by its name: one table, not a thread-local per constant, which would make every constant
cost the compiler a lazy cell); each call returns a clone.  A trap in its evaluation traps again at the next use, as a
fresh evaluation would.  Any other function is printed as it is. -/
def func (env : Env) : Func → Text
  | f@(.mk name _ ret [] _ _ _ _) =>
    match ret with
    | .void => funcAs env "pub fn " name f
    | _ =>
      j [funcAs env "fn " (String.append name "__nm_init") f,
         s "pub fn ", id_ name, s "()", retText ret, s " { __nm_konst(", sp (konstKey name), s "u64, \"", s (rustStr name),
         s "\", ", id_ (String.append name "__nm_init"), s ") }\n\n"]
  | f@(.mk name _ _ _ _ _ _ _) => funcAs env "pub fn " name f

def aggFieldsText : List (String × Ty) → Text
  | [] => Text.nil
  | (x, t) :: rest => .cat (j [s "pub ", id_ x, s ": ", s (tyS t), s ",\n"]) (aggFieldsText rest)

def ctorText : List (String × List Ty) → Text
  | [] => Text.nil
  | (k, ts) :: rest =>
    .cat (j [id_ k, (match ts with | [] => Text.nil | _ :: _ => j [s "(", s (tysS ts), s ")"]), s ",\n"]) (ctorText rest)

/-- `impl NmSame for T` (WG-6874, docs/design/app-runtime.md section 5.3): *same* field by field; a sum is the same
pointer, else the same constructor with *same* fields.  Each step spends one unit of the node budget and a sum one
unit of depth, so a comparison is bounded and never recurses deeper than the budget (beyond it the answer is "not
same", a cache miss).  Printed only into a module that uses the cache. -/
def sameAggImpl (n : String) (fs : List (String × Ty)) : Text :=
  j [s "impl NmSame for ", id_ n, s " { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if b.n == 0 { return false } b.n -= 1; true",
     j (fs.map fun (x, _) => j [s " && self.", id_ x, s ".same(&o.", id_ x, s ", b)"]), s " } }\n\n"]

def sameSumImpl (n : String) (cs : List (String × List Ty)) : Text :=
  let e := enumName n
  let vars (p : String) (k : Nat) : String := ", ".intercalate ((List.range k).map fun i => p ++ toString i)
  let arm (c : String × List Ty) : Text :=
    let (k, ts) := c
    if ts.isEmpty then j [s "(", s e, s "::", id_ k, s ", ", s e, s "::", id_ k, s ") => true, "]
    else j [s "(", s e, s "::", id_ k, s "(", s (vars "x" ts.length), s "), ", s e, s "::", id_ k, s "(", s (vars "y" ts.length),
            s ")) => true", j ((List.range ts.length).map fun i => s (" && x" ++ toString i ++ ".same(y" ++ toString i ++ ", b)")), s ", "]
  let arms := if cs.isEmpty then s ("(" ++ e ++ "::__Z, " ++ e ++ "::__Z) => true, ") else j (cs.map arm)
  j [s "impl NmSame for ", id_ n, s " { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(&self.v, &o.v) { return true } ",
     s "if b.n == 0 || b.d == 0 { return false } b.n -= 1; b.d -= 1; let r = match (&*self.v, &*o.v) { ", arms,
     s "_ => false }; b.d += 1; r } }\n\n"]

/-- `impl T { fn __nm_zero() -> Self { .. } }`: the zero a local of the record or sum type `n` is declared with
(`localZero`), the same text `zeroOpt` gives; nothing for a type with no zero. -/
def zeroImpl (env : Env) (n : String) (ty : Ty) : Text :=
  match zeroOpt env zeroFuel ty with
  | some z => j [s "impl ", id_ n, s " {\n#[inline(never)]\npub fn __nm_zero() -> Self { ", z, s " }\n}\n\n"]
  | none => Text.nil

def decl (env : Env) : Decl → Text
  | .func f => func env f
  | .externFunc n _ _ _ => j [s "// ECG_REFUSED extern fn ", s n, s "\n"]
  | .externData n _ => j [s "// ECG_REFUSED extern data ", s n, s "\n"]
  | .data n _ _ _ _ => j [s "// ECG_REFUSED data ", s n, s "\n"]
  | .note n => j [s "/* ", s n, s " */\n"]
  | .aggregate n fs => j [s "#[derive(Clone)]\npub struct ", id_ n, s " {\n", aggFieldsText fs, s "}\n\n", zeroImpl env n (.agg n),
                          if env.lazy then sameAggImpl n fs else Text.nil]
  | .sum n cs =>
      -- a type with no constructors gets one filler variant `__Z`: the zero a local of the type is declared with
      -- (`zeroOpt`); no program builds a value of the type, and every match on it ends in a trapping `_` arm (WG-6720)
      j [s "#[derive(Clone)]\npub enum ", s (enumName n), s " {\n", (if cs.isEmpty then s "__Z,\n" else ctorText cs), s "}\n#[derive(Clone)]\npub struct ",
         id_ n, s " { pub v: Arc<", s (enumName n), s "> }\n\n", zeroImpl env n (.sum n), if env.lazy then sameSumImpl n cs else Text.nil]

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

/-- The helpers of the text, closure and failure constructs (WG-6697); printed only into a unit that uses one of
them, so the units of the earlier constructs keep their text. -/
def kernelPrelude : String :=
  r#"fn __nm_cat(mut a: Arc<String>, b: &str) -> Arc<String> { if b.is_empty() { return a } let n = a.len().saturating_add(b.len()); if n > (1usize << 30) { __nm_fail("?", "alloc.size") } if let Some(m) = Arc::get_mut(&mut a) { __nm_alloc(b.len()); m.push_str(b); return a } __nm_alloc(n); let mut t = String::with_capacity(n); t.push_str(&a); t.push_str(b); Arc::new(t) }
fn __nm_seq(a: &str, b: &str) -> u8 { (a == b) as u8 }
fn __nm_slt(a: &str, b: &str) -> u8 { (a < b) as u8 }
fn __nm_slen(a: &str) -> u64 { a.chars().count() as u64 }
fn __nm_sblen(a: &str) -> u64 { a.len() as u64 }
fn __nm_sbat(a: &str, i: u64) -> u8 { let k = __nm_ix(i); if k < a.len() { a.as_bytes()[k] } else { __nm_trap() } }
fn __nm_sbound(a: &str, i: u64) -> u8 { let k = __nm_ix(i); (k <= a.len() && a.is_char_boundary(k)) as u8 }
fn __nm_sslice(a: &str, o: u64, n: u64) -> Arc<String> { let o = __nm_ix(o); let n = __nm_ix(n); match o.checked_add(n) { Some(e) if e <= a.len() && a.is_char_boundary(o) && a.is_char_boundary(e) => Arc::new(String::from(&a[o..e])), _ => __nm_trap() } }
fn __nm_sofs(x: i128) -> Arc<String> { Arc::new(x.to_string()) }
fn __nm_sofu(x: u128) -> Arc<String> { Arc::new(x.to_string()) }
fn __nm_squote(a: &str) -> Arc<String> { let mut t = String::with_capacity(a.len() + 2); t.push('"'); for c in a.chars() { match c { '"' => t.push_str("\\\""), '\\' => t.push_str("\\\\"), '\n' => t.push_str("\\n"), '\r' => t.push_str("\\r"), '\t' => t.push_str("\\t"), c if (c as u32) < 0x20 => t.push_str(&format!("\\u{:04x}", c as u32)), c => t.push(c) } } t.push('"'); Arc::new(t) }
#[derive(Clone, Default, PartialEq, Eq)]
struct Lg { neg: bool, mag: Vec<u32> }
fn __nm_lnorm(mut b: Lg) -> Lg { while b.mag.last() == Some(&0) { b.mag.pop(); } if b.mag.is_empty() { b.neg = false; } b }
fn __nm_mcmp(a: &[u32], b: &[u32]) -> std::cmp::Ordering { if a.len() != b.len() { return a.len().cmp(&b.len()); } for i in (0..a.len()).rev() { if a[i] != b[i] { return a[i].cmp(&b[i]); } } std::cmp::Ordering::Equal }
fn __nm_madd(a: &[u32], b: &[u32]) -> Vec<u32> { let n = a.len().max(b.len()); let mut r = Vec::with_capacity(n + 1); let mut c = 0u64; for i in 0..n { let s = c + *a.get(i).unwrap_or(&0) as u64 + *b.get(i).unwrap_or(&0) as u64; r.push(s as u32); c = s >> 32; } if c > 0 { r.push(c as u32); } r }
fn __nm_msub(a: &[u32], b: &[u32]) -> Vec<u32> { let mut r = Vec::with_capacity(a.len()); let mut br = 0i64; for i in 0..a.len() { let mut d = a[i] as i64 - br - *b.get(i).unwrap_or(&0) as i64; if d < 0 { d += 1i64 << 32; br = 1; } else { br = 0; } r.push(d as u32); } while r.last() == Some(&0) { r.pop(); } r }
fn __nm_mmul(a: &[u32], b: &[u32]) -> Vec<u32> { if a.is_empty() || b.is_empty() { return Vec::new(); } let mut r = vec![0u32; a.len() + b.len()]; for i in 0..a.len() { let mut c = 0u64; for j in 0..b.len() { let t = r[i + j] as u64 + a[i] as u64 * b[j] as u64 + c; r[i + j] = t as u32; c = t >> 32; } r[i + b.len()] = c as u32; } while r.last() == Some(&0) { r.pop(); } r }
fn __nm_mdivmod(a: &[u32], d: &[u32]) -> (Vec<u32>, Vec<u32>) { let mut q = vec![0u32; a.len()]; let mut r: Vec<u32> = Vec::new(); for i in (0..a.len() * 32).rev() { let mut c = (a[i / 32] >> (i % 32)) & 1; for w in r.iter_mut() { let nc = *w >> 31; *w = (*w << 1) | c; c = nc; } if c > 0 { r.push(c); } if __nm_mcmp(&r, d) != std::cmp::Ordering::Less { r = __nm_msub(&r, d); q[i / 32] |= 1u32 << (i % 32); } } while q.last() == Some(&0) { q.pop(); } (q, r) }
fn __nm_llit(s: &str) -> Lg { let (neg, d) = match s.strip_prefix('-') { Some(t) => (true, t), None => (false, s) }; let mut m: Vec<u32> = Vec::new(); for ch in d.bytes() { let mut c = (ch - b'0') as u64; for w in m.iter_mut() { let t = *w as u64 * 10 + c; *w = t as u32; c = t >> 32; } if c > 0 { m.push(c as u32); } } __nm_lnorm(Lg { neg, mag: m }) }
fn __nm_lofu(x: u128) -> Lg { __nm_lnorm(Lg { neg: false, mag: vec![x as u32, (x >> 32) as u32, (x >> 64) as u32, (x >> 96) as u32] }) }
fn __nm_lofs(x: i128) -> Lg { let mut b = __nm_lofu(x.unsigned_abs()); b.neg = x < 0 && !b.mag.is_empty(); b }
fn __nm_ltos(b: Lg) -> i128 { let mut m: u128 = 0; for (i, w) in b.mag.iter().take(4).enumerate() { m |= (*w as u128) << (32 * i); } if b.neg { (m as i128).wrapping_neg() } else { m as i128 } }
fn __nm_lneg(a: Lg) -> Lg { let n = !a.neg && !a.mag.is_empty(); Lg { neg: n, mag: a.mag } }
fn __nm_ladd(a: Lg, b: Lg) -> Lg { if a.neg == b.neg { return __nm_lnorm(Lg { neg: a.neg, mag: __nm_madd(&a.mag, &b.mag) }); } match __nm_mcmp(&a.mag, &b.mag) { std::cmp::Ordering::Equal => Lg::default(), std::cmp::Ordering::Greater => __nm_lnorm(Lg { neg: a.neg, mag: __nm_msub(&a.mag, &b.mag) }), std::cmp::Ordering::Less => __nm_lnorm(Lg { neg: b.neg, mag: __nm_msub(&b.mag, &a.mag) }) } }
fn __nm_lsub(a: Lg, b: Lg) -> Lg { __nm_ladd(a, __nm_lneg(b)) }
fn __nm_lmul(a: Lg, b: Lg) -> Lg { __nm_lnorm(Lg { neg: a.neg != b.neg, mag: __nm_mmul(&a.mag, &b.mag) }) }
fn __nm_ldm(a: &Lg, b: &Lg) -> (Lg, Lg) { let (qm, rm) = __nm_mdivmod(&a.mag, &b.mag); if !a.neg { return (__nm_lnorm(Lg { neg: b.neg, mag: qm }), __nm_lnorm(Lg { neg: false, mag: rm })); } if rm.is_empty() { return (__nm_lnorm(Lg { neg: !b.neg, mag: qm }), Lg::default()); } let q1 = __nm_madd(&qm, &[1]); (__nm_lnorm(Lg { neg: !b.neg, mag: q1 }), __nm_lnorm(Lg { neg: false, mag: __nm_msub(&b.mag, &rm) })) }
fn __nm_lediv(a: Lg, b: Lg) -> Lg { __nm_ldm(&a, &b).0 }
fn __nm_lemod(a: Lg, b: Lg) -> Lg { __nm_ldm(&a, &b).1 }
fn __nm_llt(a: Lg, b: Lg) -> u8 { (if a.neg != b.neg { a.neg } else { let o = __nm_mcmp(&a.mag, &b.mag); if a.neg { o == std::cmp::Ordering::Greater } else { o == std::cmp::Ordering::Less } }) as u8 }
fn __nm_leq(a: Lg, b: Lg) -> u8 { (a == b) as u8 }
fn __nm_lle(a: Lg, b: Lg) -> u8 { __nm_llt(a.clone(), b.clone()) | __nm_leq(a, b) }
fn __nm_ldec(a: Lg) -> Arc<String> { if a.mag.is_empty() { return Arc::new(String::from("0")); } let mut m = a.mag.clone(); let mut parts: Vec<u32> = Vec::new(); while !m.is_empty() { let mut rem = 0u64; for w in m.iter_mut().rev() { let t = (rem << 32) | *w as u64; *w = (t / 1_000_000_000) as u32; rem = t % 1_000_000_000; } while m.last() == Some(&0) { m.pop(); } parts.push(rem as u32); } let mut s = String::new(); if a.neg { s.push('-'); } s.push_str(&parts.last().unwrap().to_string()); for p in parts.iter().rev().skip(1) { s.push_str(&format!("{:09}", p)); } Arc::new(s) }
fn __nm_loff(x: f64) -> Lg { let bits = x.to_bits(); let e = ((bits >> 52) & 0x7ff) as i64; let f = bits & ((1u64 << 52) - 1); let (m, ex) = if e == 0 { (f, -1074i64) } else { (f | (1u64 << 52), e - 1075) }; let neg = (bits >> 63) != 0; if ex >= 0 { let mut mag = vec![m as u32, (m >> 32) as u32]; let mut sh = ex as usize; while sh >= 32 { mag.insert(0, 0); sh -= 32; } if sh > 0 { let mut c = 0u32; for w in mag.iter_mut() { let nc = *w >> (32 - sh); *w = (*w << sh) | c; c = nc; } if c > 0 { mag.push(c); } } __nm_lnorm(Lg { neg, mag }) } else { let sh = (-ex) as u32; let v = if sh >= 64 { 0 } else { m >> sh }; __nm_lnorm(Lg { neg, mag: vec![v as u32, (v >> 32) as u32] }) } }
fn __nm_ltof64(a: Lg) -> f64 { __nm_ldec(a).parse::<f64>().unwrap() }
fn __nm_ltof32(a: Lg) -> f32 { __nm_ldec(a).parse::<f32>().unwrap() }
#[derive(Clone, PartialEq, Eq)]
enum Big { S(i64), L(Lg) }
impl Default for Big { fn default() -> Big { Big::S(0) } }
fn __nm_lg(a: &Big) -> Lg { match a { Big::L(l) => l.clone(), Big::S(x) => { let m = x.unsigned_abs(); __nm_lnorm(Lg { neg: *x < 0, mag: vec![m as u32, (m >> 32) as u32] }) } } }
fn __nm_un(l: Lg) -> Big { let l = __nm_lnorm(l); if l.mag.len() <= 2 { let m = l.mag.first().copied().unwrap_or(0) as u64 | (l.mag.get(1).copied().unwrap_or(0) as u64) << 32; if !l.neg && m <= i64::MAX as u64 { return Big::S(m as i64); } if l.neg && m <= 1u64 << 63 { return Big::S((m as i64).wrapping_neg()); } } Big::L(l) }
fn __nm_blit(s: &str) -> Big { if s.len() <= 18 { if let Ok(v) = s.parse::<i64>() { return Big::S(v); } } __nm_un(__nm_llit(s)) }
fn __nm_bofu(x: u128) -> Big { if x <= i64::MAX as u128 { Big::S(x as i64) } else { __nm_un(__nm_lofu(x)) } }
fn __nm_bofs(x: i128) -> Big { if x >= i64::MIN as i128 && x <= i64::MAX as i128 { Big::S(x as i64) } else { __nm_un(__nm_lofs(x)) } }
fn __nm_btos(b: Big) -> i128 { match b { Big::S(x) => x as i128, Big::L(l) => __nm_ltos(l) } }
fn __nm_bneg(a: Big) -> Big { if let Big::S(x) = &a { if let Some(r) = x.checked_neg() { return Big::S(r); } } __nm_un(__nm_lneg(__nm_lg(&a))) }
fn __nm_badd(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_add(*y) { return Big::S(r); } } __nm_un(__nm_ladd(__nm_lg(&a), __nm_lg(&b))) }
fn __nm_bsub(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_sub(*y) { return Big::S(r); } } __nm_un(__nm_lsub(__nm_lg(&a), __nm_lg(&b))) }
fn __nm_bmul(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if let Some(r) = x.checked_mul(*y) { return Big::S(r); } } __nm_un(__nm_lmul(__nm_lg(&a), __nm_lg(&b))) }
fn __nm_bediv(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if *y != 0 { if let Some(r) = x.checked_div_euclid(*y) { return Big::S(r); } } } __nm_un(__nm_lediv(__nm_lg(&a), __nm_lg(&b))) }
fn __nm_bemod(a: Big, b: Big) -> Big { if let (Big::S(x), Big::S(y)) = (&a, &b) { if *y != 0 { if let Some(r) = x.checked_rem_euclid(*y) { return Big::S(r); } } } __nm_un(__nm_lemod(__nm_lg(&a), __nm_lg(&b))) }
fn __nm_blt(a: Big, b: Big) -> u8 { if let (Big::S(x), Big::S(y)) = (&a, &b) { return (x < y) as u8; } __nm_llt(__nm_lg(&a), __nm_lg(&b)) }
fn __nm_beq(a: Big, b: Big) -> u8 { (a == b) as u8 }
fn __nm_ble(a: Big, b: Big) -> u8 { if let (Big::S(x), Big::S(y)) = (&a, &b) { return (x <= y) as u8; } __nm_lle(__nm_lg(&a), __nm_lg(&b)) }
fn __nm_bdec(a: Big) -> Arc<String> { match a { Big::S(x) => Arc::new(x.to_string()), Big::L(l) => __nm_ldec(l) } }
fn __nm_boff(x: f64) -> Big { __nm_un(__nm_loff(x)) }
fn __nm_btof64(a: Big) -> f64 { match a { Big::S(x) => x as f64, Big::L(l) => __nm_ltof64(l) } }
fn __nm_btof32(a: Big) -> f32 { match a { Big::S(x) => x as f32, Big::L(l) => __nm_ltof32(l) } }
fn __nm_fail(d: &'static str, m: &str) -> ! { std::panic::panic_any::<(&'static str, String)>((d, m.to_string())) }
thread_local! { static __NM_FUEL: std::cell::Cell<u64> = const { std::cell::Cell::new(u64::MAX) }; }
#[inline(always)]
fn __nm_tick(d: &'static str) { __NM_FUEL.with(|f| { let v = f.get(); if v == 0 { __nm_fail(d, "loop.fuel") } f.set(v - 1) }) }
thread_local! { static __NM_ALLOC: std::cell::Cell<u64> = const { std::cell::Cell::new(0) }; }
fn __nm_alloc(n: usize) { __nm_grow("?", n) }
thread_local! { static __NM_DEPTH: std::cell::RefCell<Vec<u32>> = const { std::cell::RefCell::new(Vec::new()) }; static __NM_BASE: std::cell::Cell<usize> = const { std::cell::Cell::new(0) }; }
fn __nm_guard_begin(fuel: u64) { let here = 0u8; __NM_FUEL.with(|f| f.set(fuel)); __NM_DEPTH.with(|d| d.borrow_mut().clear()); __NM_ALLOC.with(|a| a.set(0)); __NM_BASE.with(|b| b.set(std::ptr::addr_of!(here) as usize)) }
struct __nm_Depth(usize);
impl Drop for __nm_Depth { fn drop(&mut self) { __NM_DEPTH.with(|d| { if let Some(v) = d.borrow_mut().get_mut(self.0) { *v = v.saturating_sub(1) } }) } }
fn __nm_enter(d: &'static str, k: usize, n: u32) -> __nm_Depth { let here = 0u8; let a = std::ptr::addr_of!(here) as usize; let base = __NM_BASE.with(|b| b.get()); if base != 0 && base.abs_diff(a) > (32usize << 20) { __nm_fail(d, "recursion.stack") } let over = __NM_DEPTH.with(|t| { let mut t = t.borrow_mut(); if t.len() <= k { t.resize(k + 1, 0) } t[k] += 1; t[k] > n }); let g = __nm_Depth(k); if over { __nm_fail(d, "recursion.depth") } g }
fn __nm_guard_left() -> u64 { __NM_FUEL.with(|f| f.get()) }
fn __nm_stack(d: &'static str) { let here = 0u8; let a = std::ptr::addr_of!(here) as usize; let base = __NM_BASE.with(|b| b.get()); if base != 0 && base.abs_diff(a) > (32usize << 20) { __nm_fail(d, "call.stack") } }
fn __nm_grow(d: &'static str, n: usize) { if n > (1usize << 30) { __nm_fail(d, "alloc.size") } let t = __NM_ALLOC.with(|a| { let t = a.get().saturating_add(n as u64); a.set(t); t }); if t > (1u64 << 32) { __nm_fail(d, "alloc.total") } let u = (n as u64) / 64; if u > 0 { __NM_FUEL.with(|f| { let v = f.get(); if v < u { __nm_fail(d, "loop.fuel") } f.set(v - u) }) } }
fn __nm_arr_make<T: Clone>(d: &'static str, n: u64, v: T) -> Arc<Vec<T>> {
    let n = __nm_ix(n);
    __nm_grow(d, n.saturating_mul(std::mem::size_of::<T>().max(1)));
    Arc::new(vec![v; n])
}
fn __nm_arr_slice<T: Clone>(d: &'static str, a: Arc<Vec<T>>, off: u64, n: u64) -> Arc<Vec<T>> {
    let (off, n) = (__nm_ix(off), __nm_ix(n));
    let part = off.checked_add(n).and_then(|end| a.get(off..end)).unwrap_or_else(|| __nm_trap());
    __nm_grow(d, n.saturating_mul(std::mem::size_of::<T>().max(1)));
    Arc::new(part.to_vec())
}
fn __nm_arr_concat<T: Clone>(d: &'static str, mut a: Arc<Vec<T>>, b: Arc<Vec<T>>) -> Arc<Vec<T>> {
    if b.is_empty() { return a }
    let sz = std::mem::size_of::<T>().max(1);
    let len = a.len().saturating_add(b.len());
    let bytes = len.saturating_mul(sz);
    if bytes > (1usize << 30) { __nm_fail(d, "alloc.size") }
    if Arc::strong_count(&a) > 1 {
        __nm_grow(d, bytes);
        let mut out = Vec::with_capacity(len);
        out.extend_from_slice(&a);
        out.extend_from_slice(&b);
        Arc::new(out)
    } else {
        __nm_grow(d, b.len() * sz);
        Arc::make_mut(&mut a).extend_from_slice(&b);
        a
    }
}
fn __nm_push<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, v: T) { let sz = std::mem::size_of::<T>().max(1); if (a.len() + 1).saturating_mul(sz) > (1usize << 30) { __nm_fail(d, "alloc.size") } __nm_grow(d, if Arc::strong_count(a) > 1 { (a.len() + 1) * sz } else { sz }); Arc::make_mut(a).push(v) }
fn __nm_set<T: Clone>(d: &'static str, a: &mut Arc<Vec<T>>, i: usize, v: T) { if Arc::strong_count(a) > 1 { __nm_grow(d, a.len() * std::mem::size_of::<T>().max(1)) } Arc::make_mut(a)[i] = v }
fn __nm_fault_line(m: &str) -> String { format!("\n{{\"outcome\":\"failed\",\"message\":{}}}\n", __nm_squote(m)) }

"#

/-- The `std.ui.lazy` cache (WG-6874, docs/design/app-runtime.md section 5): the *same* relation (`NmSame`, bounded
by a node and a depth budget), the entries (key, result, the fuel and allocation the miss used, the entries it
used), and `__nm_lazy1` ... `__nm_lazy6`.  A hit charges the recorded fuel and allocation (5.3 item 7) and marks the
entry and, transitively, the entries its evaluation used; `__nm_lazy_sweep` (the host, after each view) drops every
entry not marked since the last sweep.  Printed into a unit that uses the cache, and always into the runtime crate. -/
def lazyPrelude : String :=
  r#"pub struct __nm_SameB { pub n: u32, pub d: u32 }
pub trait NmSame { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool; }
macro_rules! __nm_same_eq { ($($t:ty),*) => { $(impl NmSame for $t { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { *self == *o } })* } }
__nm_same_eq!(u8, u16, u32, u64, u128, i8, i16, i32, i64, i128, (), Big);
impl NmSame for f32 { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { self.to_bits() == o.to_bits() } }
impl NmSame for f64 { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { self.to_bits() == o.to_bits() } }
impl NmSame for Arc<String> { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { Arc::ptr_eq(self, o) || **self == **o } }
impl<T: NmSame> NmSame for Arc<Vec<T>> { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { if Arc::ptr_eq(self, o) { return true } if self.len() != o.len() || b.d == 0 || (b.n as usize) < self.len() { return false } b.n -= self.len() as u32; b.d -= 1; let r = self.iter().zip(o.iter()).all(|(x, y)| x.same(y, b)); b.d += 1; r } }
macro_rules! __nm_same_clo { ($($a:ident),*) => { impl<$($a,)* R> NmSame for Arc<dyn Fn($($a),*) -> R> { #[inline] fn same(&self, o: &Self, _b: &mut __nm_SameB) -> bool { Arc::ptr_eq(self, o) } } } }
__nm_same_clo!(); __nm_same_clo!(A0); __nm_same_clo!(A0, A1); __nm_same_clo!(A0, A1, A2); __nm_same_clo!(A0, A1, A2, A3); __nm_same_clo!(A0, A1, A2, A3, A4); __nm_same_clo!(A0, A1, A2, A3, A4, A5);
macro_rules! __nm_same_tup { ($($a:ident $i:tt),*) => { impl<$($a: NmSame),*> NmSame for ($($a,)*) { fn same(&self, o: &Self, b: &mut __nm_SameB) -> bool { true $(&& self.$i.same(&o.$i, b))* } } } }
__nm_same_tup!(A 0); __nm_same_tup!(A 0, B 1); __nm_same_tup!(A 0, B 1, C 2); __nm_same_tup!(A 0, B 1, C 2, D 3); __nm_same_tup!(A 0, B 1, C 2, D 3, E 4); __nm_same_tup!(A 0, B 1, C 2, D 3, E 4, F 5);
pub struct __nm_LazyE { site: u64, key: Box<dyn std::any::Any>, val: Box<dyn std::any::Any>, fuel: u64, alloc: u64, kids: Vec<u64>, used: u64 }
#[derive(Default)]
pub struct __nm_Lazy { gen: u64, next: u64, map: std::collections::HashMap<u64, __nm_LazyE>, by_site: std::collections::HashMap<u64, Vec<u64>>, open: Vec<Vec<u64>>, hits: u64, misses: u64 }
thread_local! { static __NM_LAZY: std::cell::RefCell<__nm_Lazy> = std::cell::RefCell::new(__nm_Lazy::default()); }
fn __nm_lazy_mark(l: &mut __nm_Lazy, id: u64) { let g = l.gen; let mut st = vec![id]; while let Some(i) = st.pop() { if let Some(e) = l.map.get_mut(&i) { if e.used != g { e.used = g; st.extend(e.kids.iter().copied()); } } } }
fn __nm_lazy_get<K: NmSame + 'static, R: Clone + 'static>(site: u64, key: &K) -> Option<R> { let hit = __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); let ids = l.by_site.get(&site).cloned().unwrap_or_default(); let mut found = None; for id in ids { if let Some(e) = l.map.get(&id) { if let (Some(k), Some(v)) = (e.key.downcast_ref::<K>(), e.val.downcast_ref::<R>()) { let mut b = __nm_SameB { n: 65536, d: 256 }; if k.same(key, &mut b) { found = Some((id, v.clone(), e.fuel, e.alloc)); break; } } } } if let Some((id, _, _, _)) = &found { let id = *id; __nm_lazy_mark(&mut l, id); if let Some(p) = l.open.last_mut() { p.push(id) } l.hits += 1; } found }); let (_, r, fuel, alloc) = hit?; __NM_FUEL.with(|f| { let v = f.get(); if v < fuel { __nm_fail("std.ui.lazy", "loop.fuel") } f.set(v - fuel) }); let t = __NM_ALLOC.with(|a| { let t = a.get().saturating_add(alloc); a.set(t); t }); if t > (1u64 << 32) { __nm_fail("std.ui.lazy", "alloc.total") } Some(r) }
pub struct __nm_LazyOpen;
impl Drop for __nm_LazyOpen { fn drop(&mut self) { __NM_LAZY.with(|c| { c.borrow_mut().open.pop(); }) } }
fn __nm_lazy_run<K: NmSame + 'static, R: Clone + 'static>(site: u64, key: K, f: impl FnOnce(&K) -> R) -> R { if let Some(r) = __nm_lazy_get::<K, R>(site, &key) { return r } let f0 = __NM_FUEL.with(|f| f.get()); let a0 = __NM_ALLOC.with(|a| a.get()); __NM_LAZY.with(|c| c.borrow_mut().open.push(Vec::new())); let g = __nm_LazyOpen; let r = f(&key); let kids = __NM_LAZY.with(|c| c.borrow_mut().open.last_mut().map(std::mem::take).unwrap_or_default()); drop(g); let fuel = f0.saturating_sub(__NM_FUEL.with(|f| f.get())); let alloc = __NM_ALLOC.with(|a| a.get()).saturating_sub(a0); let v = r.clone(); __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); l.next += 1; let id = l.next; let used = l.gen; l.map.insert(id, __nm_LazyE { site, key: Box::new(key), val: Box::new(v), fuel, alloc, kids, used }); l.by_site.entry(site).or_default().push(id); if let Some(p) = l.open.last_mut() { p.push(id) } l.misses += 1; }); r }
fn __nm_lazy_sweep() -> (u64, u64, usize) { __NM_LAZY.with(|c| { let mut l = c.borrow_mut(); let g = l.gen; l.map.retain(|_, e| e.used == g); if l.map.len() > 65536 { let mut ids: Vec<u64> = l.map.keys().copied().collect(); ids.sort_unstable(); for id in ids.iter().take(l.map.len() - 65536) { l.map.remove(id); } } let keep: std::collections::HashSet<u64> = l.map.keys().copied().collect(); l.by_site.retain(|_, v| { v.retain(|i| keep.contains(i)); !v.is_empty() }); l.gen += 1; let r = (l.hits, l.misses, l.map.len()); l.hits = 0; l.misses = 0; r }) }
macro_rules! __nm_lazy_n { ($name:ident; $($a:ident $x:ident $i:tt),*) => { pub fn $name<$($a: NmSame + Clone + 'static,)* R: Clone + 'static>(site: u64, $($x: $a,)* f: Arc<dyn Fn($($a),*) -> R>) -> R { __nm_lazy_run(site, ($($x,)*), |k| f($(k.$i.clone()),*)) } } }
__nm_lazy_n!(__nm_lazy1; A a 0); __nm_lazy_n!(__nm_lazy2; A a 0, B b 1); __nm_lazy_n!(__nm_lazy3; A a 0, B b 1, C c 2);
__nm_lazy_n!(__nm_lazy4; A a 0, B b 1, C c 2, D d 3); __nm_lazy_n!(__nm_lazy5; A a 0, B b 1, C c 2, D d 3, E e 4); __nm_lazy_n!(__nm_lazy6; A a 0, B b 1, C c 2, D d 3, E e 4, F f5 5);

"#

/-- The table of constants (`func`): per thread, a map from a constant's key and name to its value, filled at the
constant's first evaluation.  The key's hash is the key itself (it is already a hash of the name), and two keys are
the same only with the same name, so two constants never share an entry.  The map is only looked up, never iterated.
A value is cloned out of the table; the table holds one reference, so a constant is never updated in place.  Printed
into a unit that has a constant, and always into the runtime crate. -/
def konstPrelude : String :=
  r#"#[derive(Default)]
struct __nm_KH(u64);
impl std::hash::Hasher for __nm_KH { fn finish(&self) -> u64 { self.0 } fn write(&mut self, b: &[u8]) { for &x in b { self.0 = self.0.rotate_left(8) ^ x as u64 } } fn write_u64(&mut self, n: u64) { self.0 = n } }
#[derive(PartialEq, Eq)]
struct __nm_KK(u64, &'static str);
impl std::hash::Hash for __nm_KK { fn hash<H: std::hash::Hasher>(&self, h: &mut H) { h.write_u64(self.0) } }
thread_local! { static __NM_KONST: std::cell::RefCell<std::collections::HashMap<__nm_KK, Box<dyn std::any::Any>, std::hash::BuildHasherDefault<__nm_KH>>> = std::cell::RefCell::new(std::collections::HashMap::default()); }
fn __nm_konst<T: Clone + 'static>(k: u64, n: &'static str, init: fn() -> T) -> T { if let Some(v) = __NM_KONST.with(|m| m.borrow().get(&__nm_KK(k, n)).and_then(|b| b.downcast_ref::<T>()).cloned()) { return v } let v = init(); __NM_KONST.with(|m| m.borrow_mut().insert(__nm_KK(k, n), Box::new(v.clone()))); v }

"#

/-- Whether a module has a constant (a function of no parameters with a result, `func`). -/
def usesKonst (ds : List Decl) : Bool :=
  ds.any fun d => match d with
    | .func (.mk _ _ ret [] _ _ _ _) => match ret with | .void => false | _ => true
    | _ => false

def usesKernelIds (m : Module) : Bool :=
  (moduleUses m).any fun u => u.ids.any fun i =>
    Target.kernelIds.contains i || ["ex.arrPush", "ex.arrSet", "ex.arrMake", "ex.arrSlice", "ex.arrConcat"].contains i

/-- A whole Rust source file. -/
def unit : Module → Text
  | .mk ds =>
    .cat (s prelude) (.cat (s (if usesKernelIds (.mk ds) then kernelPrelude else ""))
      (.cat (s (if usesLazy ds then lazyPrelude else "")) (.cat (s (if usesKonst ds then konstPrelude else ""))
        (decls (envOf (.mk ds)) ds))))

/-! ## 7. The target as data -/

/-- Rust's names a printed identifier must not be: the words a raw identifier cannot spell, the entry name a
driver owns, and the names the prelude relies on (a user item of the same name would shadow them). -/
def reservedWords : List String :=
  ["self", "Self", "super", "crate", "_", "main", "std", "core", "alloc", "Arc", "Vec", "Big", "Lg", "Option", "Some", "None",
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

/-- The kernel primitives the lowering of `Codegen.Kernel` prints (WG-6697), by their id (`Codegen.Kernel.primId`):
exact ids and families (`prim.iBin.*` is every integer operator at every width). -/
def primNative : List String :=
  ["prim.intAdd", "prim.intSub", "prim.intMul", "prim.intDiv", "prim.intMod", "prim.intNeg", "prim.intLt",
   "prim.intLe", "prim.intEq", "prim.boolNot", "prim.boolAnd", "prim.boolOr", "prim.boolEq", "prim.strAppend",
   "prim.strEq", "prim.strLen", "prim.strOfInt", "prim.strLt", "prim.strByteLen", "prim.strByteAt", "prim.strSlice",
   "prim.strOfBytes", "prim.bytesMake", "prim.bytesLen", "prim.bytesSlice", "prim.bytesConcat",
   "prim.u64Add", "prim.u64Sub", "prim.u64Mul", "prim.u64AddChecked", "prim.u64SubChecked", "prim.u64MulChecked",
   "prim.u64Lt", "prim.u64Eq", "prim.u64OfInt", "prim.u64ToInt", "prim.charOfU32", "prim.charToU32", "prim.fExt",
   "prim.fTrunc", "prim.arrMake", "prim.arrLen", "prim.arrGet", "prim.arrSet", "prim.arrPush", "prim.arrSlice",
   "prim.arrFold", "prim.arrMap", "prim.arrEmpty", "prim.iBin.*", "prim.iUn.*", "prim.iCmp.*", "prim.iConv.*",
   "prim.iOfInt.*", "prim.iToInt.*", "prim.charCmp.*", "prim.fBin.*", "prim.fUn.*", "prim.fCmp.*", "prim.fUno.*",
   "prim.fOfInt.*", "prim.fToInt.*", "prim.fToIntSat.*", "prim.fToBits.*", "prim.fOfBits.*"] ++
  (["u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128", "f32", "f64"].flatMap fun w =>
    ["prim.bytesGet." ++ w, "prim.bytesSet." ++ w])

def primTable : List (String × Support) :=
  (primNative.map fun p => (p, Support.native)) ++
  [ ("prim.fFma.*", .refused "the code model has no fused multiply-add: a multiply and an add are two roundings"),
    ("prim.arrFoldK", .refused "a resumption point of the reference machine, not a program operation"),
    ("prim.arrMapK", .refused "a resumption point of the reference machine, not a program operation"),
    ("prim.callForeign", .refused "foreign code is not safe Rust; the reference machine does not evaluate it either"),
    ("prim.*", .refused "this kernel primitive has no lowering to the code model yet") ]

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
    ("ty.str", .shim "Arc<String>"), ("ty.big", .shim "Big (sign and u32 limbs, in the prelude)"), ("ty.clo", .shim "Arc<dyn Fn>"),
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
    ("ex.arrMake", .shim "__nm_arr_make"), ("ex.arrSlice", .shim "__nm_arr_slice"),
    ("ex.arrConcat", .shim "__nm_arr_concat"),
    ("ex.strLit", .native), ("ex.strOp.cat", .shim "__nm_cat"), ("ex.strOp.eq", .shim "__nm_seq"),
    ("ex.strOp.lt", .shim "__nm_slt"), ("ex.strOp.len", .shim "__nm_slen"), ("ex.strOp.byteLen", .shim "__nm_sblen"),
    ("ex.strOp.byteAt", .shim "__nm_sbat"), ("ex.strOp.boundary", .shim "__nm_sbound"),
    ("ex.strOp.slice", .shim "__nm_sslice"), ("ex.strOp.ofSint", .shim "__nm_sofs"),
    ("ex.strOp.ofUint", .shim "__nm_sofu"), ("ex.strOp.quote", .shim "__nm_squote"),
    ("ex.strOp.validUtf8", .shim "std::str::from_utf8"), ("ex.strOp.ofBytes", .shim "std::str::from_utf8"),
    ("ex.strOp.hexBytes", .native),
    ("ex.bigOp.lit", .shim "__nm_blit"), ("ex.bigOp.add", .shim "__nm_badd"), ("ex.bigOp.sub", .shim "__nm_bsub"),
    ("ex.bigOp.mul", .shim "__nm_bmul"), ("ex.bigOp.neg", .shim "__nm_bneg"), ("ex.bigOp.ediv", .shim "__nm_bediv"),
    ("ex.bigOp.emod", .shim "__nm_bemod"), ("ex.bigOp.lt", .shim "__nm_blt"), ("ex.bigOp.le", .shim "__nm_ble"),
    ("ex.bigOp.eq", .shim "__nm_beq"), ("ex.bigOp.ofS", .shim "__nm_bofs"), ("ex.bigOp.ofU", .shim "__nm_bofu"),
    ("ex.bigOp.toS", .shim "__nm_btos"), ("ex.bigOp.dec", .shim "__nm_bdec"), ("ex.bigOp.ofFloat", .shim "__nm_boff"),
    ("ex.bigOp.toF32", .shim "__nm_btof32"), ("ex.bigOp.toF64", .shim "__nm_btof64"),
    ("ex.recUpd", .native), ("ex.mkClo", .shim "move closure over cloned captures"), ("ex.callClo", .native),
    ("st.set", .native), ("st.eval", .native), ("st.store", .refused memoryWhy),
    ("st.copyBytes", .refused memoryWhy), ("st.zeroBytes", .refused memoryWhy), ("st.trap", .shim "__nm_trap"),
    ("st.goto", .shim "dispatch loop"), ("st.branch", .shim "dispatch loop"), ("st.switch", .shim "dispatch loop"),
    ("st.ret", .native), ("st.retVoid", .native), ("st.unreachable", .shim "__nm_trap"), ("st.ite", .native),
    ("st.sw", .native), ("st.loop", .native), ("st.brk", .native), ("st.cont", .native), ("st.cases", .native),
    ("st.fail", .shim "__nm_fail"),
    ("decl.func", .native), ("decl.note", .native), ("decl.aggregate", .native), ("decl.sum", .native),
    ("decl.externFunc", .refused "a call into foreign code is not safe Rust; the module's own functions are printed"),
    ("decl.externData", .refused "foreign data is not safe Rust"),
    ("decl.data", .refused memoryWhy),
    ("name.printer-prefix", .refused "identifiers beginning __nm_ are the printer's own"),
    ("host.*", .refused "the Rust target has no host adapter yet (docs/design/writers-and-translation.md)"),
    ("kernel.ty.bytes", .shim "Arc<Vec<u8>>"),
    ("kernel.int", .shim "Big (i64 fast path, sign and u32 limbs for larger values)") ] ++ primTable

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
  { id := "rust", version := 3,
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
               ("bytes", "Arc<Vec<u8>> with copy-on-write updates and little-endian scalar access"),
               ("string", "Arc<String>: UTF-8 text, a clone is a count; an append to a text with one owner grows it in place"),
               ("ident", "the model's name verbatim, a raw identifier for a Rust keyword, one flat module")] }

/-- The Rust target: the table, the scan and the printer. -/
def target : Target Module := { spec := spec, uses := usesOf, print := unit }

/-- The refusals of a module under the Rust target (empty when it prints). -/
def check (m : Module) : List Refusal := target.check m

/-- The Rust of a module, or its named refusals: the contract's entry point for Rust. -/
def emit (m : Module) : Emission := target.emit m

end Codegen.Rust
