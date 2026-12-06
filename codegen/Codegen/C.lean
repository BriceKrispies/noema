import Codegen.Code
/-!
# `Codegen.C`: the C target printer

Prints a `Codegen.Module` as one C translation unit for GCC (pinned MinGW gcc 13.2, x86-64,
Windows).  The meaning of every `Codegen.Code` operator is fixed by `Codegen.Code`; this printer
picks C spellings that have exactly that meaning when compiled with the documented flag set
`-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off` (design note §4.2):

* integer arithmetic is done on the declared type and cast back to it (`-fwrapv` makes the
  `int` promotion of narrow types wrap instead of being undefined);
* address arithmetic goes through `uintptr_t`, so it wraps and never leaves a C object;
* loads and stores are byte copies (`__builtin_memcpy`, one `mov` after optimisation): no
  alignment or aliasing assumption;
* float comparisons use C's operators (`==` ordered, `!=` unordered-or-unequal), float
  conversions and the saturating float-to-integer conversion use the helpers of `prelude`;
* link names are `__asm__` labels, so any symbol name (dots included) is kept exactly.
-/
namespace Codegen.C

open Codegen Codegen.Text

def s (x : String) : Text := .str x

def intName (b : Nat) : String :=
  if b = 8 then "int8_t" else if b = 16 then "int16_t" else if b = 32 then "int32_t" else "int64_t"

def tyName : Ty → String
  | .sint b => intName b
  | .uint b => String.append "u" (intName b)
  | .float b => if b = 32 then "float" else "double"
  | .ptr => "uint8_t*"
  | .void => "void"
  | .agg n => n
  | .fn _ _ => "uint8_t*"

/-- The short name helpers are suffixed with (`u32`, `s8`, `f64`, `p`). -/
def tySuffix : Ty → String
  | .sint b => String.append "s" (Nat.repr b)
  | .uint b => String.append "u" (Nat.repr b)
  | .float b => String.append "f" (Nat.repr b)
  | .ptr => "p"
  | .void => "v"
  | .agg _ => "a"
  | .fn _ _ => "p"

def isPtr : Ty → Bool
  | .sint _ => false
  | .uint _ => false
  | .float _ => false
  | .ptr => true
  | .void => false
  | .agg _ => false
  | .fn _ _ => true

def litSuffix (ty : Ty) : String := if Ty.bits ty = 64 then "ull" else "u"

def binSym : BinOp → String
  | .add => " + " | .sub => " - " | .mul => " * " | .div => " / " | .rem => " % "
  | .band => " & " | .bor => " | " | .bxor => " ^ " | .shl => " << " | .shr => " >> "

def cmpSym : CmpOp → String
  | .eq => " == " | .ne => " != " | .lt => " < " | .le => " <= " | .gt => " > " | .ge => " >= "
  | .ord => " == " | .uno => " != "

/-- 0: an ordinary comparison operator; 1: `ord`; 2: `uno`. -/
def cmpKind : CmpOp → Nat
  | .eq => 0 | .ne => 0 | .lt => 0 | .le => 0 | .gt => 0 | .ge => 0 | .ord => 1 | .uno => 2

def paren (t : Text) : Text := .cat (s "(") (.cat t (s ")"))

def cast (ty : Ty) (t : Text) : Text := .cat (s "((") (.cat (s (tyName ty)) (.cat (s ")") (.cat (paren t) (s ")"))))

/-- `ord` (`k = "1"`) / `uno` (`k = "0"`): both operands are numbers, resp. not. -/
def cmpOrd (k : String) (a b : Text) : Text :=
  .cat (s "ecg_ord(") (.cat a (.cat (s ", ") (.cat b (.cat (s ", ") (.cat (s k) (s ")"))))))

/-- A conversion: through `uintptr_t` for pointers, else a cast to `from` then to `to`. -/
def cmpText (op : CmpOp) (a b : Text) : Text :=
  let k := cmpKind op
  if k = 1 then cmpOrd "1" a b
  else if k = 2 then cmpOrd "0" a b
  else cast (.uint 8) (.cat (paren a) (.cat (s (cmpSym op)) (paren b)))

def floatText (b v : Nat) : Text :=
  if b = 32 then .cat (s "ecg_f32_bits(") (.cat (s (Nat.repr v)) (s "u)"))
  else .cat (s "ecg_f64_bits(") (.cat (s (Nat.repr v)) (s "ull)"))

def sqrtText (ty : Ty) (a : Text) : Text :=
  if Ty.bits ty = 32 then .cat (s "__builtin_sqrtf") (paren a) else .cat (s "__builtin_sqrt") (paren a)

def conv (to fr : Ty) (a : Text) : Text :=
  if isPtr to then
    .cat (s "((uint8_t*)(uintptr_t)(") (.cat (cast fr a) (s "))"))
  else if isPtr fr then
    cast to (.cat (s "(uintptr_t)") (paren a))
  else cast to (cast fr a)

/-- The parameter list of a function type (`void` when empty). -/
def fnParams : List Ty → Text
  | [] => s "void"
  | t :: ts => sepBy (s ", ") (List.map (fun (x : Ty) => s (tyName x)) (t :: ts))

/-- The name of an aggregate type, if it is one. -/
def aggOpt : Ty → Option String
  | .sint _ => none
  | .uint _ => none
  | .float _ => none
  | .ptr => none
  | .void => none
  | .agg n => some n
  | .fn _ _ => none

/-- The parameters and result of a function type, if it is one. -/
def fnOpt : Ty → Option (List Ty × Ty)
  | .sint _ => none
  | .uint _ => none
  | .float _ => none
  | .ptr => none
  | .void => none
  | .agg _ => none
  | .fn ps r => some (ps, r)

/-- A load of type `ty` from the address text `addr`: a byte copy for an aggregate, else the helper. -/
def loadText (o : Option String) (ty : Ty) (addr : Text) : Text :=
  match o with
  | some n =>
      .cat (s "({ ") (.cat (s n) (.cat (s " ecg_v_; __builtin_memcpy(&ecg_v_, ") (.cat (paren addr)
        (s ", sizeof ecg_v_); ecg_v_; })"))))
  | none => .cat (s "ecg_ld_") (.cat (s (tySuffix ty)) (paren addr))

/-- A call of the function value `f` at type `fo`; without a function type it is a refusal (see the note in `ex`). -/
def callIndText (fo : Option (List Ty × Ty)) (f args : Text) : Text :=
  match fo with
  | some (ps, r) =>
      .cat (s "((") (.cat (s (tyName r)) (.cat (s " (*)(") (.cat (fnParams ps) (.cat (s "))(") (.cat (paren f)
        (.cat (s "))(") (.cat args (s ")"))))))))
  | none => .cat (s "ECG_REFUSED_CALLIND(") (.cat f (.cat (s ", ") (.cat args (s ")"))))

mutual
def ex : Ex → Text
  | .var x => s x
  | .int ty v => cast ty (.cat (s (Nat.repr v)) (s (litSuffix ty)))
  | .floatBits b v => floatText b v
  | .bin op ty a b => cast ty (.cat (paren (ex a)) (.cat (s (binSym op)) (paren (ex b))))
  | .cmp op _ a b => cmpText op (ex a) (ex b)
  | .bnot ty a => cast ty (.cat (s "~") (paren (ex a)))
  | .conv to fr a => conv to fr (ex a)
  | .bitcast to fr a =>
      .cat (s "ecg_bc_") (.cat (s (tySuffix to)) (.cat (s "_") (.cat (s (tySuffix fr)) (paren (ex a)))))
  | .sat to fr a =>
      .cat (s "ecg_sat_") (.cat (s (tySuffix to)) (.cat (s "_") (.cat (s (tySuffix fr)) (paren (ex a)))))
  | .sqrt ty a => sqrtText ty (ex a)
  | .load ty a => loadText (aggOpt ty) ty (ex a)
  | .offset a b => .cat (s "ecg_off(") (.cat (ex a) (.cat (s ", ") (.cat (ex b) (s ")"))))
  | .addr x => .cat (s "((uint8_t*)&") (.cat (s x) (s ")"))
  | .call f args => .cat (s f) (paren (exList args))
  | .funcRef f => .cat (s "((uint8_t*)(") (.cat (s f) (s "))"))
  | .callInd t f args => callIndText (fnOpt t) (ex f) (exList args)
  | .mkAgg n fs =>
      (match fs with
       | [] => .cat (s "((") (.cat (s n) (s "){0})"))
       | _ :: _ => .cat (s "((") (.cat (s n) (.cat (s "){") (.cat (exList fs) (s "})")))))
  | .field e f => .cat (s "(") (.cat (paren (ex e)) (.cat (s ".") (.cat (s f) (s ")"))))
  | .select c a b =>
      paren (.cat (paren (ex c)) (.cat (s " ? ") (.cat (paren (ex a)) (.cat (s " : ") (paren (ex b))))))
def exList : List Ex → Text
  | [] => .nil
  | e :: es =>
    match es with
    | [] => ex e
    | _ :: _ => .cat (ex e) (.cat (s ", ") (exList es))
end

def ind : Text := s "  "

def armText : Arm → Text
  | .mk v l => .cat (s "    case ") (.cat (s (Nat.repr v)) (.cat (s "u: goto ") (.cat (s l) (s ";\n"))))

def arms : List Arm → Text
  | [] => .nil
  | a :: as => .cat (armText a) (arms as)

mutual
def st : St → Text
  | .set x e => .cat ind (.cat (s x) (.cat (s " = ") (.cat (ex e) (s ";\n"))))
  | .store ty a v =>
      (match aggOpt ty with
       | some n =>
           .cat ind (.cat (s "{ ") (.cat (s n) (.cat (s " ecg_v_ = ") (.cat (ex v)
             (.cat (s "; __builtin_memcpy(") (.cat (ex a) (s ", &ecg_v_, sizeof ecg_v_); }\n")))))))
       | none =>
           .cat ind (.cat (s "ecg_st_") (.cat (s (tySuffix ty)) (.cat (s "(") (.cat (ex a) (.cat (s ", ") (.cat (ex v) (s ");\n"))))))))
  | .eval e => .cat ind (.cat (ex e) (s ";\n"))
  | .copyBytes d a n =>
      .cat ind (.cat (s "__builtin_memcpy(") (.cat (ex d) (.cat (s ", ") (.cat (ex a) (.cat (s ", ") (.cat (s (Nat.repr n)) (s ");\n")))))))
  | .zeroBytes d n =>
      .cat ind (.cat (s "__builtin_memset(") (.cat (ex d) (.cat (s ", 0, ") (.cat (s (Nat.repr n)) (s ");\n")))))
  | .trap c e =>
      .cat ind (.cat (s "if (") (.cat (ex c) (.cat (s ") { ") (.cat (ex e) (s "; __builtin_unreachable(); }\n")))))
  | .goto l => .cat ind (.cat (s "goto ") (.cat (s l) (s ";\n")))
  | .branch c t f =>
      .cat ind (.cat (s "if (") (.cat (ex c) (.cat (s ") goto ") (.cat (s t) (.cat (s "; else goto ") (.cat (s f) (s ";\n")))))))
  | .switch _ e as d =>
      .cat ind (.cat (s "switch (") (.cat (ex e) (.cat (s ") {\n") (.cat (arms as)
        (.cat (s "    default: goto ") (.cat (s d) (s ";\n  }\n")))))))
  | .ret e => .cat ind (.cat (s "return ") (.cat (ex e) (s ";\n")))
  | .retVoid => .cat ind (s "return;\n")
  | .unreachable => .cat ind (s "__builtin_unreachable();\n")
  | .ite c t e =>
      .cat ind (.cat (s "if (") (.cat (ex c) (.cat (s ") {\n") (.cat (sts t)
        (.cat ind (.cat (s "} else {\n") (.cat (sts e) (.cat ind (s "}\n")))))))))
  | .sw ty e as d =>
      .cat ind (.cat (s "switch (((uint64_t)(") (.cat (ex e) (.cat (s ")) & ")
        (.cat (s (Nat.repr (pow2 (Ty.bits ty) - 1))) (.cat (s "ULL) {\n") (.cat (swArms as)
        (.cat (s "    default: {\n") (.cat (sts d) (s "    }\n  }\n")))))))))
  | .loop l body =>
      .cat ind (.cat (s "for (;;) {\n") (.cat (sts body) (.cat (s "  ") (.cat (s l)
        (.cat (s "__cont: ;\n") (.cat ind (.cat (s "}\n") (.cat (s l) (s "__brk: ;\n")))))))))
  | .brk l => .cat ind (.cat (s "goto ") (.cat (s l) (s "__brk;\n")))
  | .cont l => .cat ind (.cat (s "goto ") (.cat (s l) (s "__cont;\n")))

def swArms : List (Nat × List St) → Text
  | [] => .nil
  | arm :: rest =>
      .cat (s "    case ") (.cat (s (Nat.repr arm.1)) (.cat (s "u: {\n") (.cat (sts arm.2)
        (.cat (s "    break; }\n") (swArms rest)))))

def sts : List St → Text
  | [] => .nil
  | x :: xs => .cat (st x) (sts xs)
end

def block : Block → Text
  | .mk l body => .cat (s l) (.cat (s ":;\n") (sts body))

def blocks : List Block → Text
  | [] => .nil
  | b :: bs => .cat (block b) (blocks bs)

def param : Var → Text
  | .mk x ty => .cat (s (tyName ty)) (.cat (s " ") (s x))

def params : List Var → Text
  | [] => s "void"
  | p :: ps => sepBy (s ", ") (List.map param (p :: ps))

def local_ : Var → Text
  | .mk x ty => .cat ind (.cat (s (tyName ty)) (.cat (s " ") (.cat (s x) (s ";\n"))))

def locals : List Var → Text
  | [] => .nil
  | v :: vs => .cat (local_ v) (locals vs)

def slot : Slot → Text
  | .mk x size align =>
      .cat ind (.cat (s "_Alignas(") (.cat (s (Nat.repr align)) (.cat (s ") uint8_t ") (.cat (s x)
        (.cat (s "[") (.cat (s (Nat.repr size)) (s "];\n")))))))

def slots : List Slot → Text
  | [] => .nil
  | x :: xs => .cat (slot x) (slots xs)

def asmLabel (link : String) : Text := .cat (s " __asm__(\"") (.cat (s link) (s "\")"))

def tyText (t : Ty) : Text := s (tyName t)

def tyList : List Ty → Text
  | [] => s "void"
  | t :: ts => sepBy (s ", ") (List.map tyText (t :: ts))

def bytesText : List Nat → Text
  | [] => .nil
  | b :: bs =>
    match bs with
    | [] => s (Nat.repr b)
    | _ :: _ => .cat (s (Nat.repr b)) (.cat (s ",") (bytesText bs))

def func : Func → Text
  | .mk name link ret ps ls ss entry bs =>
    let head : Text := .cat (s (tyName ret)) (.cat (s " ") (.cat (s name) (paren (params ps))))
    join [head, asmLabel link, s ";\n", head, s " {\n", locals ls, slots ss,
      s "  goto ", s entry, s ";\n", blocks bs, s "}\n\n"]

def aggFields : List (String × Ty) → Text
  | [] => .nil
  | (f, t) :: rest => .cat ind (.cat (s (tyName t)) (.cat (s " ") (.cat (s f) (.cat (s ";\n") (aggFields rest)))))

def decl : Decl → Text
  | .func f => func f
  | .externFunc name link ret ps =>
      join [s "extern ", s (tyName ret), s " ", s name, paren (tyList ps), asmLabel link, s ";\n"]
  | .externData name link => join [s "extern uint8_t ", s name, s "[]", asmLabel link, s ";\n"]
  | .data name link bytes align isMut =>
      join [s "_Alignas(", s (Nat.repr align), s ") ", s (if isMut then "" else "const "), s "uint8_t ", s name,
        s "[", s (Nat.repr (List.length bytes)), s "]", asmLabel link, s " = {", bytesText bytes, s "};\n"]
  | .note n => join [s "/* ", s n, s " */\n"]
  | .aggregate n fs => join [s "typedef struct ", s n, s " {\n", aggFields fs, s "} ", s n, s ";\n"]

def decls : List Decl → Text
  | [] => .nil
  | d :: ds => .cat (decl d) (decls ds)

/-- Helpers every unit relies on (fixed text; see the module documentation). -/
def prelude : String :=
  "#include <stdint.h>\n" ++
  "#define ECG_LDST(T, N) \\\n" ++
  "  static inline T ecg_ld_##N(const uint8_t *p) { T v; __builtin_memcpy(&v, p, sizeof v); return v; } \\\n" ++
  "  static inline void ecg_st_##N(uint8_t *p, T v) { __builtin_memcpy(p, &v, sizeof v); }\n" ++
  "ECG_LDST(uint8_t, u8) ECG_LDST(uint16_t, u16) ECG_LDST(uint32_t, u32) ECG_LDST(uint64_t, u64)\n" ++
  "ECG_LDST(int8_t, s8) ECG_LDST(int16_t, s16) ECG_LDST(int32_t, s32) ECG_LDST(int64_t, s64)\n" ++
  "ECG_LDST(float, f32) ECG_LDST(double, f64) ECG_LDST(uint8_t*, p)\n" ++
  "#define ECG_BC(TO, NTO, FR, NFR) \\\n" ++
  "  static inline TO ecg_bc_##NTO##_##NFR(FR x) { TO y; __builtin_memcpy(&y, &x, sizeof y); return y; }\n" ++
  "ECG_BC(float, f32, uint32_t, u32) ECG_BC(uint32_t, u32, float, f32) ECG_BC(double, f64, uint64_t, u64)\n" ++
  "ECG_BC(uint64_t, u64, double, f64) ECG_BC(float, f32, int32_t, s32) ECG_BC(int32_t, s32, float, f32)\n" ++
  "ECG_BC(double, f64, int64_t, s64) ECG_BC(int64_t, s64, double, f64) ECG_BC(uint32_t, u32, uint32_t, u32)\n" ++
  "ECG_BC(uint64_t, u64, uint64_t, u64) ECG_BC(uint64_t, u64, uint8_t*, p) ECG_BC(uint8_t*, p, uint64_t, u64)\n" ++
  "ECG_BC(uint8_t*, p, uint8_t*, p)\n" ++
  "static inline float ecg_f32_bits(uint32_t b) { return ecg_bc_f32_u32(b); }\n" ++
  "static inline double ecg_f64_bits(uint64_t b) { return ecg_bc_f64_u64(b); }\n" ++
  "#define ecg_ord(a, b, k) ((uint8_t)((((a) == (a)) & ((b) == (b))) == (k)))\n" ++
  "static inline uint8_t *ecg_off(uint8_t *p, int64_t d) { return (uint8_t*)((uintptr_t)p + (uint64_t)d); }\n" ++
  "/* truncating, saturating float -> integer; NaN -> 0 (LLVM fpto[su]i.sat, nyn spec 37) */\n" ++
  "#define ECG_SAT(TO, NTO, LO, HI, FR, NFR) \\\n" ++
  "  static inline TO ecg_sat_##NTO##_##NFR(FR x) { \\\n" ++
  "    if (x != x) return 0; if (x <= (FR)(LO)) return (TO)(LO); if (x >= (FR)(HI)) return (TO)(HI); return (TO)x; }\n" ++
  "#define ECG_SATS(FR, NFR) \\\n" ++
  "  ECG_SAT(int8_t, s8, INT8_MIN, INT8_MAX, FR, NFR) ECG_SAT(int16_t, s16, INT16_MIN, INT16_MAX, FR, NFR) \\\n" ++
  "  ECG_SAT(int32_t, s32, INT32_MIN, INT32_MAX, FR, NFR) \\\n" ++
  "  ECG_SAT(uint8_t, u8, 0, UINT8_MAX, FR, NFR) ECG_SAT(uint16_t, u16, 0, UINT16_MAX, FR, NFR) \\\n" ++
  "  ECG_SAT(uint32_t, u32, 0, UINT32_MAX, FR, NFR)\n" ++
  "ECG_SATS(float, f32) ECG_SATS(double, f64)\n" ++
  "/* 64-bit bounds are not representable in the source format: compare against 2^63 / 2^64 exactly */\n" ++
  "#define ECG_SAT64(FR, NFR) \\\n" ++
  "  static inline int64_t ecg_sat_s64_##NFR(FR x) { if (x != x) return 0; \\\n" ++
  "    if (x < (FR)-9223372036854775808.0) return INT64_MIN; if (x >= (FR)9223372036854775808.0) return INT64_MAX; return (int64_t)x; } \\\n" ++
  "  static inline uint64_t ecg_sat_u64_##NFR(FR x) { if (x != x) return 0; \\\n" ++
  "    if (x <= (FR)0.0) return 0; if (x >= (FR)18446744073709551616.0) return UINT64_MAX; return (uint64_t)x; }\n" ++
  "ECG_SAT64(float, f32) ECG_SAT64(double, f64)\n\n"

/-- A whole translation unit. -/
def unit : Module → Text
  | .mk ds => .cat (s prelude) (decls ds)

end Codegen.C
